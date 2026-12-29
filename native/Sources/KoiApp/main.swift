// Koi Wallpaper: the ASCII koi pond as the desktop on every screen.
// Browsing Mode off (default): the pond sits behind the desktop icons and a click
// on bare desktop feeds the koi. Browsing Mode on: the pond comes up over the
// icons and takes clicks directly, like Plash's Browsing Mode.
// The pond is drawn natively (KoiEngine + Metal, see PondView), a port of the original web page.
import AppKit
import KoiEngine
import ServiceManagement


final class App: NSObject, NSApplicationDelegate {
    let waters = ["pond", "black", "light"]
    let prefs = UserDefaults.standard
    let store = PondStore()
    var pondState = SavedPondState.empty()
    let studio = PondStudioController()
    let menuBarPopover = MenuBarPopoverController()

    var windows: [(NSScreen, NSWindow, PondView)] = []
    var item: NSStatusItem!
    var lastFeed = Date.distantPast
    var shown: [String: Bool] = [:]  // per screen: is any bare desktop showing?
    var locked = false
    var browsing: Bool { prefs.bool(forKey: "browsing") }
    /// Frame cap (defaults write local.koi-wallpaper fps).
    /// Seconds a click keeps the fish swimming; 0 = until windows cover the desktop.
    var swim: Int { prefs.integer(forKey: "swim") }
    var swimUntil = Date.distantPast
    var fps: Int { prefs.integer(forKey: "fps") > 0 ? prefs.integer(forKey: "fps") : 30 }
    var still: Bool { prefs.bool(forKey: "still") }
    var water: String { waters.contains(prefs.string(forKey: "water") ?? "") ? prefs.string(forKey: "water")! : "pond" }
    var nameDisplayMode: NameDisplayMode { NameDisplayMode.current }

    func applicationDidFinishLaunching(_ n: Notification) {
        pondState = store.load()
        wireStudio()
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(build),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Mouse-only global monitor: needs no Accessibility permission.
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in self?.click(event) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = KoiMenuBarIcon.makeImage()
            button.imagePosition = .imageOnly
            button.toolTip = "Koi Wallpaper"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        wireMenuBarPopover()
        syncMenuBarState()
        // Like Plash: draw nothing while the screen is locked.
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true; self?.watch() }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false; self?.watch() }
        // Play only while some bare desktop shows on that screen. Checked about 7 times a second,
        // and at once when the front app or Space changes, so it looks like it never stopped.
        // A still pond (Low Power) only needs a slow check; a moving one checks fast.
        var tick = 0
        Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self else { return }
            tick += 1
            if !self.still || Date() < self.swimUntil || tick % 7 == 0 { self.watch() }
        }
        // Periodic wall-clock hunger/fatness update and rare visitor scheduler (every 30s, or 2s in KOI_RARE_TEST).
        let rareTickInterval = ProcessInfo.processInfo.environment["KOI_RARE_TEST"] == "1" ? 2.0 : 30.0
        Timer.scheduledTimer(withTimeInterval: rareTickInterval, repeats: true) { [weak self] _ in
            self?.periodicCareAndRareTick(interval: rareTickInterval)
        }
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                  NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.watch() }
        }
        if ProcessInfo.processInfo.environment["KOI_FPS"] != nil { measure() }
        if ProcessInfo.processInfo.environment["KOI_POPOVER_PROBE"] != nil { probePopover(round: 0) }
    }

    private func probePopover(round: Int) {
        guard round < 4, let button = item.button else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.menuBarPopover.show(relativeTo: button)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                let pop = self.menuBarPopover.windowFrame ?? .zero
                let btn = button.window?.frame ?? .zero
                FileHandle.standardError.write("POPOVER round=\(round) pop=\(pop) popTop=\(pop.maxY) btnBottom=\(btn.minY)\n".data(using: .utf8)!)
                self.menuBarPopover.close()
                self.probePopover(round: round + 1)
            }
        }
    }

    // macOS tints the menu bar from the REAL desktop picture, not from our window:
    // a light picture shows as a light band at the top. So while the pond runs, the
    // real picture is a solid fill in the water's colour; the old one comes back on Quit.
    let colours = ["pond": (0x0e, 0x2a, 0x32), "black": (0x0d, 0x13, 0x15), "light": (0xe9, 0xe4, 0xda)]
    var support: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Koi Wallpaper")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func fillDesktop() {
        let (r, g, b) = colours[water]!
        let url = support.appendingPathComponent("water-\(water).png")
        if !FileManager.default.fileExists(atPath: url.path) {
            let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1).setFill()
                rect.fill(); return true
            }
            if let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
            }
        }
        var saved = prefs.dictionary(forKey: "originalDesktop") as? [String: String] ?? [:]
        for s in NSScreen.screens {
            let id = s.localizedName
            // Remember the owner's picture once; never remember our own fill as "original".
            if saved[id] == nil, let cur = NSWorkspace.shared.desktopImageURL(for: s),
               !cur.path.hasPrefix(support.path) { saved[id] = cur.path }
            try? NSWorkspace.shared.setDesktopImageURL(url, for: s, options: [.imageScaling: NSImageScaling.scaleAxesIndependently.rawValue])
        }
        prefs.set(saved, forKey: "originalDesktop")
    }

    func applicationWillTerminate(_ n: Notification) {
        syncCareFromPonds()
        store.save(pondState)
        let saved = prefs.dictionary(forKey: "originalDesktop") as? [String: String] ?? [:]
        var left = saved
        for s in NSScreen.screens {
            guard let p = saved[s.localizedName] else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: p), for: s, options: [:])
            left[s.localizedName] = nil
        }
        // A screen not plugged in now keeps its saved picture for the next Quit.
        prefs.set(left, forKey: "originalDesktop")
    }

    private func wireMenuBarPopover() {
        let s = menuBarPopover.state
        s.onOpenStudio = { [weak self] in self?.openStudio() }
        s.onSelectWater = { [weak self] w in self?.setWater(w) }
        s.onToggleBrowsing = { [weak self] in self?.toggleBrowsing() }
        s.onToggleStill = { [weak self] in self?.toggleStill() }
        s.onSelectNameMode = { [weak self] mode in self?.setNameMode(mode) }
        s.onSelectFps = { [weak self] f in self?.setFps(f) }
        s.onSelectSwim = { [weak self] n in self?.setSwim(n) }
        s.onAddLilyPad = { [weak self] in self?.addLilyPad() }
        s.onToggleRemovePads = { [weak self] in
            guard let self else { return }
            self.setRemovingPads(!self.removingPads)
        }
        s.onToggleLogin = { [weak self] in self?.toggleLogin() }
        s.onReload = { [weak self] in self?.build() }
        s.onQuit = { NSApp.terminate(nil) }
    }

    func syncMenuBarState() {
        let s = menuBarPopover.state
        s.water = water
        s.browsing = browsing
        s.still = still
        s.nameDisplayMode = nameDisplayMode
        s.fps = fps
        s.swim = swim
        s.padCount = pondState.lilyPads.filter { $0.screen < windows.count }.count
        s.padLimit = max(1, windows.count) * SavedPondState.maxPadsPerScreen
        s.anyPads = !pondState.lilyPads.isEmpty
        s.removingPads = removingPads
        s.openAtLogin = SMAppService.mainApp.status == .enabled
        s.namedFishCount = pondState.customFish.filter {
            !($0.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }.count
    }

    @objc func statusItemClicked(_ sender: NSStatusBarButton) {
        syncMenuBarState()
        if NSApp.currentEvent?.type == .rightMouseUp {
            menuBarPopover.close()
            let m = NSMenu()
            let studioItem = m.addItem(withTitle: "Pond Studio...", action: #selector(openStudio), keyEquivalent: ",")
            studioItem.target = self
            let reloadItem = m.addItem(withTitle: "Reload", action: #selector(build), keyEquivalent: "r")
            reloadItem.target = self
            m.addItem(.separator())
            m.addItem(withTitle: "Quit", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
            item.menu = m
            sender.performClick(nil)
            item.menu = nil
            return
        }
        menuBarPopover.toggle(relativeTo: sender)
    }

    @objc func build() {
        syncCareFromPonds()
        for (_, w, v) in windows { v.covered = true; w.close() }
        shown = [:]
        let currentWater = Water.named(water)
        let currentMode = nameDisplayMode
        windows = NSScreen.screens.map { s in
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.setFrame(s.frame, display: false)
            let v = PondView(frame: NSRect(origin: .zero, size: s.frame.size), water: currentWater, scale: PondView.prefScale)
            v.autoresizingMask = [.width, .height]
            v.swim = Double(swim); v.still = still; v.fps = fps
            v.nameDisplayMode = currentMode
            v.covered = true // the watcher shows it once it knows the desktop is visible
            wirePondCallbacks(v)
            v.pond.onDepart = { [weak self] d in self?.handOff(d, from: s) ?? false }
            w.contentView = v
            if ProcessInfo.processInfo.environment["KOI_FPS"] != nil { v.onFrame = { [weak self] in self?.count(s) } }
            return (s, w, v)
        }
        var rng = SystemRandomNumberGenerator()
        if pondState.spreadLilyPads(areas: screenAreas, using: &rng) { store.save(pondState) }
        syncRosters()
        applyBrowsing()
        for (_, _, v) in windows { v.start() }
        fillDesktop()
        watch()
        refreshStudio()
    }

    private func wirePondCallbacks(_ view: PondView) {
        view.onRequestName = { [weak self, weak view] fishId, currentName, subtitle, screenPoint in
            guard let self, let view else { return }
            NamePromptPanel.present(at: screenPoint, currentName: currentName, subtitle: subtitle) { [weak self, weak view] newName in
                guard let self, let view else { return }
                self.applyFishName(fishId: fishId, in: view, newName: newName)
            }
        }
        view.onCatchRare = { [weak self, weak view] rareFishId, screenPoint in
            guard let self, let view else { return }
            guard let trophy = view.pond.catchRareVisitor(id: rareFishId, state: &self.pondState) else { return }
            self.store.save(self.pondState)
            self.refreshStudio()
            let title = trophy.rareId.flatMap { RareCatalog.def(id: $0)?.title } ?? "Rare Fish"
            NamePromptPanel.present(
                at: screenPoint,
                currentName: title,
                subtitle: "Rare catch! Name your \(title)"
            ) { [weak self, weak view] newName in
                guard let self, let view else { return }
                self.applyFishName(fishId: trophy.id, in: view, newName: newName)
            }
        }
        view.onRemovePad = { [weak self] pad in
            guard let self else { return }
            self.syncCareFromPonds()
            self.pondState.removeLilyPad(pad)
            self.padsChanged()
        }
        view.onStopRemovingPads = { [weak self] in self?.setRemovingPads(false) }
        view.onCareChanged = { [weak self] in
            guard let self else { return }
            self.syncCareFromPonds()
            self.store.save(self.pondState)
            self.refreshStudio()
        }
    }

    private func wireStudio() {
        studio.model.onSaveFish = { [weak self] spec in
            guard let self else { return }
            var clean = spec
            clean.rareId = nil
            clean.inPond = true
            if let idx = self.pondState.customFish.firstIndex(where: { $0.id == clean.id && $0.rareId == nil }) {
                self.pondState.customFish[idx] = clean
            } else {
                self.pondState.addCustomFish(clean)
            }
            if let name = clean.name, !name.isEmpty {
                if self.pondState.careByFishId[clean.id] == nil {
                    self.pondState.careByFishId[clean.id] = FishCareState(lastFedAt: Date().timeIntervalSince1970)
                }
            } else {
                self.pondState.careByFishId[clean.id] = nil
            }
            self.store.save(self.pondState)
            self.syncRosters()
            self.refreshStudio()
        }
        studio.model.onRenameFish = { [weak self] fishId, newName in
            guard let self else { return }
            self.renameSavedFish(id: fishId, newName: newName)
        }
        studio.model.onRemoveFish = { [weak self] fishId in
            guard let self else { return }
            self.pondState.customFish.removeAll { $0.id == fishId && $0.rareId == nil }
            self.pondState.careByFishId[fishId] = nil
            self.store.save(self.pondState)
            self.syncRosters()
            self.refreshStudio()
        }
        studio.model.onFeedFish = { [weak self] fishId in
            guard let self else { return }
            for (_, _, v) in self.windows {
                if v.pond.fishSnapshots().contains(where: { $0.id == fishId }) {
                    v.pond.feedFishDirectly(id: fishId)
                    self.swimUntil = self.swim > 0 ? Date().addingTimeInterval(Double(self.swim)) : .distantFuture
                    v.wake(12)
                    v.dirty = true
                    break
                }
            }
        }
        studio.model.onSetTanked = { [weak self] fishId, tanked in
            guard let self else { return }
            self.syncCareFromPonds()
            self.pondState.setTanked(fishId, tanked)
            self.store.save(self.pondState)
            self.syncRosters()
            self.refreshStudio()
        }
        studio.model.onTankBackground = { [weak self] slot in
            guard let self else { return }
            self.syncCareFromPonds()
            self.pondState.tankBackground(slot: slot)
            self.store.save(self.pondState)
            self.syncRosters()
            self.refreshStudio()
        }
        studio.model.onClearLilyPads = { [weak self] in
            guard let self else { return }
            self.syncCareFromPonds()
            self.pondState.clearLilyPads()
            self.padsChanged()
        }
        studio.model.onBackgroundCountChanged = { [weak self] count in
            guard let self else { return }
            self.pondState.backgroundFishCount = max(0, min(14, count))
            self.store.save(self.pondState)
            self.syncRosters()
            self.refreshStudio()
        }
    }

    /// Moves a fish to the screen that touches the edge it swam out of, if that screen shows the pond.
    private func handOff(_ d: Departure, from screen: NSScreen) -> Bool {
        let src = screen.frame
        let globalY = src.maxY - d.ny * src.height
        let edgeX = d.movingRight ? src.maxX : src.minX
        guard let (dst, _, view) = windows.first(where: { s, _, v in
            s != screen && !v.covered
                && abs((d.movingRight ? s.frame.minX : s.frame.maxX) - edgeX) < 2
                && globalY >= s.frame.minY && globalY <= s.frame.maxY
        }) else { return false }
        var moved = d
        moved.ny = (dst.frame.maxY - globalY) / dst.frame.height
        view.pond.arrive(moved)
        view.dirty = true
        view.wake(2)
        log("fish \(d.spec.name ?? d.spec.species.rawValue) swam from \(screen.localizedName) to \(dst.localizedName)")
        return true
    }

    private func syncRosters() {
        guard !windows.isEmpty else { return }
        syncCareFromPonds()
        let buckets = PondStore.distribute(pondState.customFish, across: windows.count)
        let now = Date().timeIntervalSince1970
        for (idx, (_, _, v)) in windows.enumerated() {
            let bucket = idx < buckets.count ? buckets[idx] : []
            v.pond.loadRoster(custom: bucket, backgroundSlots: pondState.visibleBackgroundSlots, care: pondState.careByFishId)
            showPads(on: v, idx)
            v.pond.applyWallClock(now: now)
            v.dirty = true
            v.wake(2)
        }
        syncCareFromPonds()
    }

    private func syncCareFromPonds() {
        var homes: [UUID: UUID] = [:]
        for (_, _, v) in windows {
            for (id, care) in v.pond.careByFishId() {
                pondState.careByFishId[id] = care
            }
            for frog in v.pond.frogHomes() { homes[frog.id] = frog.padId }
        }
        for i in pondState.frogs.indices {
            if let pad = homes[pondState.frogs[i].id] { pondState.frogs[i].padId = pad }
        }
    }

    private func showPads(on v: PondView, _ idx: Int) {
        v.pond.setLilyPads(pondState.lilyPads.filter { $0.screen == idx }, frogs: pondState.frogs)
    }

    /// Saves and shows a pad change; every fish keeps swimming where it is.
    private func padsChanged() {
        store.save(pondState)
        for (idx, (_, _, v)) in windows.enumerated() {
            showPads(on: v, idx)
            v.dirty = true
            v.wake(4)
        }
        if pondState.lilyPads.isEmpty { setRemovingPads(false) }
        refreshStudio()
    }

    var removingPads: Bool { windows.contains { $0.2.removingPads } }

    func setRemovingPads(_ on: Bool) {
        for (_, _, v) in windows { v.removingPads = on }
        syncMenuBarState()
    }

    private var screenAreas: [Double] { windows.map { $0.0.frame.width * $0.0.frame.height } }

    func addLilyPad() {
        var rng = SystemRandomNumberGenerator()
        syncCareFromPonds()
        guard pondState.addLilyPad(areas: screenAreas, using: &rng) != nil else { return }
        padsChanged()
    }

    private func applyFishName(fishId: UUID, in view: PondView, newName: String?) {
        syncCareFromPonds()
        pondState.nameFish(fishId, newName, clickedIn: view.pond, ponds: windows.map { $0.2.pond })
        saveNames()
    }

    private func renameSavedFish(id: UUID, newName: String?) {
        pondState.renameFish(id, to: newName, in: windows.map { $0.2.pond })
        saveNames()
    }

    private func saveNames() {
        syncCareFromPonds()
        for (_, _, v) in windows {
            v.dirty = true
            v.wake(2)
        }
        store.save(pondState)
        refreshStudio()
    }

    private func refreshStudio() {
        studio.refresh(state: pondState, careByFishId: pondState.careByFishId, water: Water.named(water))
        syncMenuBarState()
    }

    private func periodicCareAndRareTick(interval: Double) {
        let now = Date().timeIntervalSince1970
        let prevCare = pondState.careByFishId
        let prevRareSec = pondState.activeSecondsSinceRare
        let prevTarget = pondState.nextRareTargetSeconds

        for (_, _, v) in windows {
            v.pond.applyWallClock(now: now)
        }
        syncCareFromPonds()

        let anyVisible = !locked && shown.values.contains(true)
        let hasActiveVisitor = windows.contains { _, _, v in
            v.pond.fishSnapshots().contains(where: \.isRareVisitor)
        }
        var spawnedRare = false
        if anyVisible && !hasActiveVisitor,
           let targetView = windows.first(where: { shown[$0.0.localizedName] == true })?.2 ?? windows.first?.2,
           let def = targetView.pond.tickRareSchedule(activeDt: interval, state: &pondState) {
            targetView.pond.spawnRareVisitor(def)
            targetView.wake(15)
            targetView.dirty = true
            spawnedRare = true
            log("spawned rare visitor \(def.id)")
        }

        if pondState.careByFishId != prevCare
            || spawnedRare
            || pondState.activeSecondsSinceRare != prevRareSec
            || pondState.nextRareTargetSeconds != prevTarget {
            store.save(pondState)
        }
        if pondState.careByFishId != prevCare || spawnedRare {
            refreshStudio()
        }
    }

    func applyBrowsing() {
        let key: CGWindowLevelKey = browsing ? .desktopIconWindow : .desktopWindow
        for (_, w, _) in windows {
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(key)) + (browsing ? 1 : 0))
            w.ignoresMouseEvents = !browsing
            w.orderFront(nil)
        }
    }

    @objc func openStudio() {
        refreshStudio()
        studio.show()
    }

    func setNameMode(_ mode: NameDisplayMode) {
        NameDisplayMode.current = mode
        for (_, _, v) in windows {
            v.nameDisplayMode = mode
            v.dirty = true
            v.wake(1)
        }
        syncMenuBarState()
    }

    @objc func toggleStill() {
        prefs.set(!still, forKey: "still")
        for (_, _, v) in windows { v.still = still }
        syncMenuBarState()
    }

    func setSwim(_ n: Int) {
        prefs.set(n, forKey: "swim")
        for (_, _, v) in windows { v.swim = Double(n) }
        syncMenuBarState()
    }

    func setFps(_ f: Int) {
        prefs.set(f, forKey: "fps")
        for (_, _, v) in windows { v.fps = f; v.resume() }
        syncMenuBarState()
    }

    @objc func toggleBrowsing() {
        prefs.set(!browsing, forKey: "browsing")
        applyBrowsing()
        syncMenuBarState()
    }

    func setWater(_ w: String) {
        guard waters.contains(w) else { return }
        prefs.set(w, forKey: "water")
        fillDesktop()
        // the colours switch in one frame (the web page's ripple is not ported)
        let waterObj = Water.named(w)
        for (_, _, v) in windows { v.setWater(waterObj) }
        refreshStudio()
        syncMenuBarState()
    }

    func watch() {
        let rects = covers()
        for (sc, _, v) in windows {
            let on = !locked && desktopShows(sc, rects)
            if shown[sc.localizedName] != on {
                shown[sc.localizedName] = on
                v.covered = ProcessInfo.processInfo.environment["KOI_FORCE"] != nil ? false : !on
                log("\(sc.localizedName) playing=\(on)")
                // a swim ends when its screen is covered; keep fast checks while any screen still shows
                if !on && swim == 0 && !shown.values.contains(true) { swimUntil = .distantPast }
            }
        }
    }

    /// Rects (CG space) of everything drawn over the desktop: app windows, Dock, menu bar.
    func covers() -> [CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int ?? 0) >= 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  info[kCGWindowOwnerName as String] as? String != "Notification Center",
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            let r = CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!)
            // The Dock draws Mission Control, App Expose and Show Desktop as one big
            // window over the screen; the desktop is still seen there, so keep playing.
            if info[kCGWindowOwnerName as String] as? String == "Dock", r.width > 900, r.height > 600 { return nil }
            return r
        }
    }

    /// True if any point of a 45 pt grid on this screen is not under a window.
    func desktopShows(_ sc: NSScreen, _ rects: [CGRect]) -> Bool {
        let h = NSScreen.screens[0].frame.maxY
        let f = sc.frame, cgf = CGRect(x: f.minX, y: h - f.maxY, width: f.width, height: f.height)
        let mine = rects.filter { $0.intersects(cgf) }
        // Fast answer for the usual cases: nothing over the screen, or one window over all of it.
        if mine.isEmpty { return true }
        let body = cgf.insetBy(dx: 0, dy: 40)  // menu bar and Dock strips do not count
        if mine.contains(where: { $0.contains(body) }) { return false }
        var y = cgf.minY + 15
        while y < cgf.maxY {
            var x = cgf.minX + 15
            while x < cgf.maxX {
                let p = CGPoint(x: x, y: y)
                if !mine.contains(where: { $0.contains(p) }) { return true }
                x += 45
            }
            y += 45
        }
        return false
    }

    /// True when the frontmost window under the pointer is the desktop itself
    /// (window layer below normal windows), not an app window, the Dock or the menu bar.
    func onDesktop(_ p: NSPoint) -> Bool {
        let h = NSScreen.screens[0].frame.maxY  // CG space: origin top-left of the main screen
        let cg = CGPoint(x: p.x, y: h - p.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list {
            guard let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!).contains(cg),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  // Notification Center keeps a clear full-screen window that takes no clicks.
                  info[kCGWindowOwnerName as String] as? String != "Notification Center" else { continue }
            return (info[kCGWindowLayer as String] as? Int ?? 0) < 0
        }
        return false
    }

    /// Browsing Mode off: a click on bare desktop feeds, names on double-click, or catches a rare visitor.
    /// (In Browsing Mode the page gets the click itself, and a global monitor never sees clicks on our own windows.)
    func click(_ event: NSEvent) {
        let p = NSEvent.mouseLocation
        log("click at \(p) count=\(event.clickCount) browsing=\(browsing) onDesktop=\(onDesktop(p))")
        guard !browsing, onDesktop(p),
              let (s, _, v) = windows.first(where: { $0.0.frame.contains(p) }) else { return }
        let x = p.x - s.frame.minX, y = s.frame.maxY - p.y
        let hit = v.pond.hitTest(x: x, y: y)
        let bypassThrottle = v.removingPads || (event.clickCount == 2) || (hit?.isRareVisitor == true)
        if !bypassThrottle && Date().timeIntervalSince(lastFeed) <= 0.4 { return }
        if bypassThrottle { v.fedAt = 0 }
        if v.handleClick(x: x, y: y, clickCount: event.clickCount, screenPoint: p) {
            if !bypassThrottle { lastFeed = Date() }
            swimUntil = swim > 0 ? Date().addingTimeInterval(Double(swim)) : .distantFuture
            log("handleClick \(x),\(y) count=\(event.clickCount)")
        }
    }

    /// One line per click in ~/Library/Logs/KoiWallpaper.log (to see why a click did or did not feed).
    func log(_ s: String) {
        let u = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/KoiWallpaper.log")
        let line = "\(Date()) \(s)\n"
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: u, atomically: true, encoding: .utf8) }
    }

    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch { NSSound.beep() }
        syncMenuBarState()
    }

    /// KOI_FPS=1: print each screen's frame rate every 5 s (speed check from a terminal).
    var frames: [String: Int] = [:]
    func count(_ s: NSScreen) { frames[s.localizedName, default: 0] += 1 }
    func measure() {
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            for (s, _, v) in self.windows {
                print("\(s.localizedName) browsing=\(self.browsing) covered=\(v.covered) fps=\(Double(self.frames[s.localizedName] ?? 0) / 5)"); fflush(stdout)
            }
            self.frames = [:]
        }
    }
}

let app = NSApplication.shared
// A plain `kill` (SIGTERM) also restores the desktop picture: route it to a normal Quit.
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
term.setEventHandler { NSApp.terminate(nil) }
term.resume()
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
