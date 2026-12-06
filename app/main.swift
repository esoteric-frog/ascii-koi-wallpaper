// Koi Wallpaper: the ASCII koi pond as the desktop on every screen.
// Browsing Mode off (default): the pond sits behind the desktop icons and a click
// on bare desktop feeds the koi. Browsing Mode on: the pond comes up over the
// icons and takes clicks directly, like Plash's Browsing Mode.
import AppKit
import ServiceManagement
import WebKit

/// Takes the first click even when the app is not active (Browsing Mode).
final class Pond: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class App: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    let waters = ["pond", "black", "light"]
    let prefs = UserDefaults.standard
    var windows: [(NSScreen, NSWindow, Pond)] = []
    var item: NSStatusItem!
    var lastFeed = Date.distantPast
    var shown: [String: Bool] = [:]  // per screen: is any bare desktop showing?
    var locked = false
    var browsing: Bool { prefs.bool(forKey: "browsing") }
    /// CPU savers: frame cap and canvas resolution (defaults write local.koi-wallpaper fps/dpr).
    /// Seconds a click keeps the fish swimming; 0 = until windows cover the desktop.
    var swim: Int { prefs.integer(forKey: "swim") }
    var swimUntil = Date.distantPast
    var fps: Int { prefs.integer(forKey: "fps") > 0 ? prefs.integer(forKey: "fps") : 20 }
    var still: Bool { prefs.bool(forKey: "still") }
    var dpr: Double { prefs.double(forKey: "dpr") > 0 ? prefs.double(forKey: "dpr") : 1 }
    var water: String { waters.contains(prefs.string(forKey: "water") ?? "") ? prefs.string(forKey: "water")! : "pond" }

    func applicationDidFinishLaunching(_ n: Notification) {
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(build),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Mouse-only global monitor: needs no Accessibility permission.
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in self?.click() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.title = "🐟"
        menu()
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
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                  NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.watch() }
        }
        if ProcessInfo.processInfo.environment["KOI_FPS"] != nil { measure() }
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

    func menu() {
        let m = NSMenu()
        func add(_ t: String, _ a: Selector, _ on: Bool? = nil, _ key: String = "") {
            let i = m.addItem(withTitle: t, action: a, keyEquivalent: key)
            i.target = self
            if let on { i.state = on ? .on : .off }
        }
        add("Browsing Mode", #selector(toggleBrowsing), browsing, "b")
        m.addItem(.separator())
        for (n, w) in waters.enumerated() {
            add(w.capitalized + " Water", #selector(pickWater(_:)), w == water, "\(n + 1)")
            m.items.last!.representedObject = w
        }
        m.addItem(.separator())
        add("Low Power (still until you click)", #selector(toggleStill), still)
        for (label, n) in [("Swim after a click: until covered", 0), ("Swim after a click: 20 s", 20), ("Swim after a click: 60 s", 60)] {
            add(label, #selector(pickSwim(_:)), n == swim)
            m.items.last!.representedObject = n
        }
        m.addItem(.separator())
        for (label, f) in [("Motion: 10 fps", 10), ("Motion: 20 fps", 20), ("Motion: 30 fps", 30)] {
            add(label, #selector(pickFps(_:)), f == fps)
            m.items.last!.representedObject = f
        }
        m.addItem(.separator())
        add("Reload", #selector(build), nil, "r")
        add("Open at Login", #selector(toggleLogin), SMAppService.mainApp.status == .enabled)
        m.addItem(.separator())
        m.addItem(withTitle: "Quit", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        item.menu = m
    }

    @objc func build() {
        for (_, w, _) in windows { w.close() }
        shown = [:]
        let page = Bundle.main.url(forResource: "index", withExtension: "html")!
        windows = NSScreen.screens.map { s in
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.setFrame(s.frame, display: false)
            let cfg = WKWebViewConfiguration()
            // Start in the chosen water (app.js reads this key before its default).
            cfg.userContentController.addUserScript(WKUserScript(
                source: "window.KOI_SWIM=\(swim);window.KOI_STILL=\(still);window.KOI_FPS=\(fps);window.KOI_DPR=\(dpr);try{localStorage.setItem('ascii-koi-theme','\(water)')}catch(e){}",
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
            let v = Pond(frame: NSRect(origin: .zero, size: s.frame.size), configuration: cfg)
            v.autoresizingMask = [.width, .height]
            v.navigationDelegate = self
            v.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
            w.contentView = v
            return (s, w, v)
        }
        applyBrowsing()
        fillDesktop()
    }

    func applyBrowsing() {
        let key: CGWindowLevelKey = browsing ? .desktopIconWindow : .desktopWindow
        for (_, w, _) in windows {
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(key)) + (browsing ? 1 : 0))
            w.ignoresMouseEvents = !browsing
            w.orderFront(nil)
        }
    }

    @objc func toggleStill() {
        prefs.set(!still, forKey: "still")
        for (_, _, v) in windows { v.evaluateJavaScript("window.KOI_STILL=\(still); window.KOI_RESUME&&KOI_RESUME()") }
        menu()
    }

    @objc func pickSwim(_ i: NSMenuItem) {
        guard let n = i.representedObject as? Int else { return }
        prefs.set(n, forKey: "swim")
        for (_, _, v) in windows { v.evaluateJavaScript("window.KOI_SWIM=\(n)") }
        menu()
    }

    @objc func pickFps(_ i: NSMenuItem) {
        guard let f = i.representedObject as? Int else { return }
        prefs.set(f, forKey: "fps")
        for (_, _, v) in windows { v.evaluateJavaScript("window.KOI_FPS=\(f); window.KOI_RESUME&&KOI_RESUME()") }
        menu()
    }

    @objc func toggleBrowsing() {
        prefs.set(!browsing, forKey: "browsing")
        applyBrowsing()
        menu()
    }

    @objc func pickWater(_ i: NSMenuItem) {
        guard let w = i.representedObject as? String else { return }
        prefs.set(w, forKey: "water")
        fillDesktop()
        // The page's own key (1 2 3) switches with its ripple and remembers the choice.
        let key = waters.firstIndex(of: w)! + 1
        for (_, _, v) in windows {
            v.evaluateJavaScript("dispatchEvent(new KeyboardEvent('keydown',{key:'\(key)'}))")
        }
        menu()
    }

    /// A page that just loaded has not heard the play/stop state yet: send it again.
    func webView(_ v: WKWebView, didFinish _: WKNavigation!) {
        if let sc = windows.first(where: { $0.2 === v })?.0 { shown[sc.localizedName] = nil }
        watch()
    }

    func watch() {
        let rects = covers()
        for (sc, _, v) in windows {
            let on = !locked && desktopShows(sc, rects)
            if shown[sc.localizedName] != on {
                shown[sc.localizedName] = on
                v.evaluateJavaScript("window.KOI_HIDDEN=\(!on); \(on ? "window.KOI_RESUME&&KOI_RESUME()" : "")")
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

    /// Browsing Mode off: a click on bare desktop feeds. (In Browsing Mode the page
    /// gets the click itself, and a global monitor never sees clicks on our own windows.)
    func click() {
        let p = NSEvent.mouseLocation
        log("click at \(p) browsing=\(browsing) onDesktop=\(onDesktop(p))")
        guard !browsing, Date().timeIntervalSince(lastFeed) > 0.4, onDesktop(p),
              let (s, _, v) = windows.first(where: { $0.0.frame.contains(p) }) else { return }
        lastFeed = Date()
        swimUntil = swim > 0 ? Date().addingTimeInterval(Double(swim)) : .distantFuture  // fast cover checks while swimming
        let x = p.x - s.frame.minX, y = s.frame.maxY - p.y
        v.evaluateJavaScript("window.AsciiKoi && AsciiKoi.pond.feed(\(x), \(y)); window.KOI_RESUME&&KOI_RESUME()") { r, e in self.log("feed \(x),\(y) -> \(String(describing: r)) \(e.map { "\($0)" } ?? "")") }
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
        menu()
    }

    /// KOI_FPS=1: print each screen's frame rate every 5 s (speed check from a terminal).
    func measure() {
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            for (s, _, v) in self.windows {
                v.callAsyncJavaScript("""
                    return await new Promise(r => { let n = 0; const t0 = performance.now();
                      const f = () => { n++; performance.now() - t0 < 2000 ? requestAnimationFrame(f) : r(n / 2); };
                      requestAnimationFrame(f); setTimeout(() => r(n / 2), 2500); })
                    """, arguments: [:], in: nil, in: .page) { r in
                    if case .success(let fps) = r {
                        print("\(s.localizedName) browsing=\(self.browsing) fps=\(fps)"); fflush(stdout)
                    }
                }
            }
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
