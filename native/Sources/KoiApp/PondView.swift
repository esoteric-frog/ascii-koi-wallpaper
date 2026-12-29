import AppKit
import KoiEngine
import KoiRender
import Metal
import QuartzCore

/// One screen's pond: the engine, the clock marks and the Metal layer, driven by a display link.
/// The loop is the native form of pond.js `frame` and app.js `frame`: it stops completely (no callbacks)
/// while covered or still, and a feed, a wake or an uncover starts it again.
final class PondView: NSView {
    let renderer: Renderer
    let gpu: GPUPond
    /// `defaults write local.koi-wallpaper exact -bool true`: draw with the exact CPU engine (much more CPU)
    let exact = UserDefaults.standard.bool(forKey: "exact")
    /// `defaults write local.koi-wallpaper noClock -bool true`: the pond only, no clock, day or date
    let noClock = UserDefaults.standard.bool(forKey: "noClock")
    let previewOnly: Bool
    var effectiveNoClock: Bool { previewOnly || noClock }

    let metal = CAMetalLayer()
    var pond: Pond
    var water: Water
    let title = Mark(raster: TextRaster.serif), dayMark = Mark(raster: TextRaster.serif)
    var layout: MarkLayout?
    var dateText = "", dateTex: MTLTexture?
    var titleTex: MTLTexture?, tagTex: MTLTexture?, titleGlow: MTLTexture?, tagGlow: MTLTexture?
    var glowBig: [MTLTexture] = []
    lazy var gpuMarks = [GPUMark(renderer: renderer), GPUMark(renderer: renderer)]
    /// the last glow pixels per mark: the blur runs again only when they change
    var lastGlow: [[UInt8]] = [], glowSmall: [MTLTexture] = [], glowChanged = true
    /// three standard deviations of the 14 px CSS blur, in device px
    var glowPad: Int { Int((3 * 14 * scale).rounded(.up)) }
    var current = (title: "", tag: "", date: "")
    var lastWords = 0.0
    var link: CADisplayLink?
    var last = 0.0
    var minuteTimer: Timer?
    /// pond.js wakeUntil, in CACurrentMediaTime seconds; .infinity = until covered
    var wakeUntil = 0.0
    var dirty = true

    // Name overlay + hover state
    var nameDisplayMode: NameDisplayMode = NameDisplayMode.current {
        didSet {
            if nameDisplayMode != oldValue {
                dirty = true
            }
        }
    }
    var hoverPoint: NSPoint?
    private let nameLabels = NameLabelCache()
    private var hoverTrackingArea: NSTrackingArea?

    // Callbacks into App / PondStore
    var onRequestName: ((_ fishId: UUID, _ currentName: String?, _ subtitle: String?, _ screenPoint: NSPoint) -> Void)?
    var onCatchRare: ((_ rareFishId: UUID, _ screenPoint: NSPoint) -> Void)?
    var onCareChanged: (() -> Void)?
    var onRemovePad: ((UUID) -> Void)?
    var onStopRemovingPads: (() -> Void)?
    var removingPads: Bool {
        get { pond.removingPads }
        set { pond.removingPads = newValue; dirty = true; wake(1) }
    }

    // the app's switches (main.swift sets them)
    var covered = false { didSet { if covered != oldValue { covered ? sleep() : resume() } } }
    var still = false { didSet { if !still { resume() } } }
    var swim = 0.0
    var fps = 30 { didSet { link?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(fps), maximum: Float(fps), preferred: Float(fps)) } }
    var onFrame: (() -> Void)?

    /// Canvas pixels per point. Default 1, as the WebKit app (KOI_DPR=1): the classic soft look.
    /// `defaults write local.koi-wallpaper dpr 2` gives the sharper retina pond.
    static var prefScale: Double { let p = UserDefaults.standard.double(forKey: "dpr"); return p > 0 ? p : 1 }
    var scale: Double { PondView.prefScale }

    init(frame: NSRect, water: Water, scale: Double, previewOnly: Bool = false) {
        self.previewOnly = previewOnly
        renderer = Renderer()!
        gpu = GPUPond(renderer: renderer)
        self.water = water
        pond = Pond(width: max(1, frame.width), height: max(1, frame.height), dpr: scale, water: water, most: previewOnly ? 3 : 14)
        if previewOnly {
            pond.previewCentered = true
        }
        super.init(frame: frame)
        wantsLayer = true
        metal.device = renderer.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.contentsScale = scale
        metal.isOpaque = true
        layer = metal
        title.dpr = scale; dayMark.dpr = scale
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && !covered {
            sizeToBounds()
            resume()
        } else if window == nil {
            link?.invalidate()
            link = nil
            minuteTimer?.invalidate()
            minuteTimer = nil
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
            self.hoverTrackingArea = nil
        }
        guard !previewOnly else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard !previewOnly else { return }
        hoverPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseEntered(with event: NSEvent) {
        guard !previewOnly else { return }
        hoverPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseExited(with event: NSEvent) {
        guard !previewOnly else { return }
        hoverPoint = nil
    }

    // MARK: words (app.js:53-112)

    static let timeF: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "HH:mm"; return f }()
    static let dayF: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEEE"; return f }()
    var wordsMinute = -1.0
    func words() -> (title: String, tag: String, date: String) {
        let now = Date()
        return (PondView.timeF.string(from: now), PondView.dayF.string(from: now), DateLine.text(now))
    }

    func buildWords() {
        if effectiveNoClock {
            layout = nil
            return
        }
        let now = CACurrentMediaTime()
        let vw = bounds.width
        title.dpr = scale; dayMark.dpr = scale
        title.build(.title(current.title, innerWidth: vw), now: now)
        dayMark.build(.tag(current.tag, innerWidth: vw), now: now + 0.35)
        let dateW = DateLine.width(current.date)
        layout = MarkLayout(viewport: vw, bounds.height, title: title.size, tag: dayMark.size, dateW: dateW, narrow: vw < 720)
        let img = DateLine.image(current.date, ink: rgb(water.ink), scale: scale)
        dateTex = renderer.makeImage(width: img.w, height: img.h, premultiplied: img.px)
        lastWords = 0
    }

    // MARK: life cycle

    func start() {
        if !effectiveNoClock {
            current = words()
        }
        sizeToBounds()
        wakeUntil = CACurrentMediaTime() + 5 // let the title draw itself in (pond.js start)
        resume()
    }

    func sizeToBounds() {
        let w = max(1.0, bounds.width)
        let h = max(1.0, bounds.height)
        let s = scale
        metal.contentsScale = s
        metal.drawableSize = CGSize(width: w * s, height: h * s)
        pond.size(w, h, dpr: s)
        buildWords()
        glowBig = []; glowChanged = true
        dirty = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed && link != nil || changed && pond.vw != 0 { sizeToBounds(); wake(3) }
    }

    func setWater(_ w: Water) {
        water = w
        pond.setWater(w)
        nameLabels.clear()
        if !effectiveNoClock {
            let img = DateLine.image(current.date, ink: rgb(water.ink), scale: scale)
            dateTex = renderer.makeImage(width: img.w, height: img.h, premultiplied: img.px)
        }
        lastWords = 0; dirty = true
        wake(3)
    }

    func setPreviewSpec(_ spec: FishSpec) {
        pond.setPreviewFish(spec)
        dirty = true
        wakeUntil = .infinity
        resume()
    }

    var awake: Bool { !still || CACurrentMediaTime() < wakeUntil }

    func wake(_ seconds: Double) { wakeUntil = max(wakeUntil, CACurrentMediaTime() + seconds); resume() }

    /// app.js feedAt + pond.js feed: a click wakes the pond for `swim` seconds (0 = until covered).
    func feed(_ x: Double, _ y: Double) {
        wakeUntil = swim > 0 ? CACurrentMediaTime() + swim : .infinity
        pond.feed(x, y)
        resume()
    }

    func resume() {
        guard !covered, window != nil else { return }
        // minutes may have passed while covered or locked (no minute timer runs then)
        if !effectiveNoClock, layout != nil, checkWords() { dirty = true }
        minuteTimer?.invalidate(); minuteTimer = nil
        if link == nil {
            let l = displayLink(target: self, selector: #selector(tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: Float(fps), maximum: Float(fps), preferred: Float(fps))
            l.add(to: .main, forMode: .common)
            link = l
            last = 0
        }
    }

    /// No callbacks at all while asleep. A still pond keeps one timer per minute for the clock.
    func sleep() {
        link?.invalidate(); link = nil
        if covered && wakeUntil == .infinity { wakeUntil = 0 } // an until-covered swim ends here
        minuteTimer?.invalidate(); minuteTimer = nil
        if !covered && !effectiveNoClock {
            let wait = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60) + 0.05
            minuteTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.minuteTimer = nil
                if self.checkWords() { self.dirty = true; self.drawFrame(CACurrentMediaTime(), marksToo: true) }
                if self.link == nil { self.sleep() }
            }
        }
    }

    /// Rebuilds the words when the minute or the day changed. True if they did.
    func checkWords() -> Bool {
        if effectiveNoClock { return false }
        // the words can only change when the minute does (or the time zone, which redraws on wake)
        let minute = (Date().timeIntervalSince1970 / 60).rounded(.down)
        if minute == wordsMinute { return false }
        wordsMinute = minute
        let w = words()
        if w != current { current = w; buildWords(); return true }
        return false
    }

    @objc func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        if !previewOnly, nameDisplayMode == .onHover, !covered, let screen = window?.screen {
            let p = NSEvent.mouseLocation
            if screen.frame.contains(p) {
                hoverPoint = NSPoint(x: p.x - screen.frame.minX, y: screen.frame.maxY - p.y)
            } else {
                hoverPoint = nil
            }
        }
        if covered || (!previewOnly && still && now > wakeUntil) {
            // asleep: draw once if something changed, then stop the link
            if dirty && !covered { drawFrame(now, marksToo: true) }
            sleep()
            return
        }
        let dt = last == 0 ? 0 : min(max(0.05, 1.5 / Double(fps)), now - last)
        last = now
        if dt > 0 {
            let careBefore = (!previewOnly && onCareChanged != nil) ? pond.careByFishId() : [:]
            pond.advance(dt)
            if !previewOnly, let onCareChanged, pond.careByFishId() != careBefore {
                onCareChanged()
            }
        }
        // the words redraw at about 15 fps, like a sign (app.js:104)
        let marks = !effectiveNoClock && ((now - lastWords) * 1000 >= max(66, 1000 / Double(fps) - 8))
        if marks { lastWords = now; _ = checkWords() }
        drawFrame(now, marksToo: marks)
        onFrame?()
    }

    // MARK: drawing

    func drawFrame(_ now: Double, marksToo: Bool) {
        guard bounds.width > 0, bounds.height > 0, let drawable = metal.nextDrawable() else { return }
        dirty = false
        let s = scale
        let cb = renderer.makeCommandBuffer()

        if previewOnly {
            if exact || s != s.rounded() {
                renderer.draw(pond.render(dim: nil), scale: s, into: drawable.texture, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1), commit: false, commandBuffer: cb)
            } else {
                gpu.encode(pond, dim: nil, into: drawable.texture, commandBuffer: cb)
            }
            cb.present(drawable)
            cb.commit()
            return
        }

        let nameLayers = nameLabels.layers(
            for: pond.fishSnapshots(),
            mode: nameDisplayMode,
            hoverPoint: hoverPoint,
            water: water,
            scale: s,
            viewportSize: bounds.size,
            renderer: renderer
        )

        if effectiveNoClock {
            if exact || s != s.rounded() {
                renderer.draw(pond.render(dim: nil), scale: s, into: drawable.texture, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1), commit: false, commandBuffer: cb)
                if !nameLayers.isEmpty {
                    renderer.composite(nameLayers, into: drawable.texture, commandBuffer: cb, load: true)
                }
            } else {
                gpu.encode(pond, dim: nil, into: drawable.texture, commandBuffer: cb, layers: nameLayers)
            }
            cb.present(drawable)
            cb.commit()
            return
        }

        guard let lay = layout else { return }
        if marksToo || titleTex == nil { drawMarks(now, lay, cb) }
        var layers: [Renderer.Layer] = []
        func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }
        // glow under the letters (z-index -1 inside the box), then the marks, then the date
        if glowBig.count == 4 {
            // the blur spreads past the mark: the glow textures carry glowPad device px on each side
            let p = Double(glowPad)
            layers.append(.init(texture: glowBig[0], rect: rect(lay.title.x, lay.title.y, title.size.w, title.size.h).insetBy(dx: -p, dy: -p)))
            layers.append(.init(texture: glowBig[1], rect: rect(lay.tag.x, lay.tag.y, dayMark.size.w, dayMark.size.h).insetBy(dx: -p, dy: -p)))
        }
        if let t = titleTex { layers.append(.init(texture: t, rect: rect(lay.title.x, lay.title.y, title.size.w, title.size.h))) }
        if let t = tagTex { layers.append(.init(texture: t, rect: rect(lay.tag.x, lay.tag.y, dayMark.size.w, dayMark.size.h))) }
        if let d = dateTex { layers.append(.init(texture: d, rect: CGRect(x: (lay.date.x * s).rounded(), y: (lay.date.y * s).rounded(), width: Double(d.width), height: Double(d.height)))) }
        layers.append(contentsOf: nameLayers)

        if exact || s != s.rounded() { // the GPU glyph table needs whole-pixel cell origins (scale 1, 2, 3)
            renderer.draw(pond.render(dim: lay.box), scale: s, into: drawable.texture, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1), commit: false, commandBuffer: cb)
            renderer.composite(layers, into: drawable.texture, commandBuffer: cb, load: true)
        } else {
            gpu.encode(pond, dim: lay.box, into: drawable.texture, commandBuffer: cb, layers: layers)
        }
        cb.present(drawable)
        cb.commit()
    }

    func drawMarks(_ now: Double, _ lay: MarkLayout, _ cb: MTLCommandBuffer) {
        let s = scale, look = Mark.Look(water)
        var glows: [MTLTexture] = []
        for (m, at, which) in [(title, lay.title, 0), (dayMark, lay.tag, 1)] {
            let w = Int((m.size.w * s).rounded()), h = Int((m.size.h * s).rounded())
            var tex = which == 0 ? titleTex : tagTex
            if tex == nil || tex!.width != w || tex!.height != h { tex = renderer.makeTarget(width: w, height: h) }
            if which == 0 { titleTex = tex } else { tagTex = tex }
            if !exact && s == s.rounded() && gpu.lastG.count >= 29 {
                // the GPU draws the mark cells and the glow cells (GPUMark); the glow changes every marks frame
                let gm = gpuMarks[which]
                gm.encode(m, look: look, origin: at, now: now, pond: gpu, pondValues: pond, scale: s, into: tex!, commandBuffer: cb)
                if let g = gm.glow { glows.append(g); glowChanged = true }
                continue
            }
            let (ops, G) = m.draw(now: now, look: look, origin: at, pond: pond)
            renderer.draw(ops, scale: s, into: tex!, commit: false, commandBuffer: cb)
            if let G {
                if which >= lastGlow.count { lastGlow.append([]) }
                if G != lastGlow[which] { lastGlow[which] = G; glowChanged = true }
                if which >= glowSmall.count || glowSmall[which].width != m.cols || glowSmall[which].height != m.rows {
                    let t = renderer.makeImage(width: m.cols, height: m.rows, rgba: G)
                    if which >= glowSmall.count { glowSmall.append(t) } else { glowSmall[which] = t }
                    glowChanged = true
                } else if glowChanged {
                    renderer.fill(glowSmall[which], rgba: G)
                }
                glows.append(glowSmall[which])
            }
        }
        // CSS: the cols x rows glow canvas is stretched (smoothly) over the mark, then blur(14px), times --title-glow is in G
        let rebuild = glowChanged
        glowChanged = false
        if glows.count == 2 && (rebuild || glowBig.count != 4) {
            let pad = glowPad
            if glowBig.count != 4 || glowBig[0].width != titleTex!.width + 2 * pad || glowBig[1].width != tagTex!.width + 2 * pad {
                glowBig = (0..<2).flatMap { _ in [titleTex!, tagTex!].map { renderer.makeTarget(width: $0.width + 2 * pad, height: $0.height + 2 * pad) } }
            }
            for k in 0..<2 {
                let big = glowBig[k + 2]
                let inner = CGRect(x: pad, y: pad, width: big.width - 2 * pad, height: big.height - 2 * pad)
                renderer.composite([.init(texture: glows[k], rect: inner)], into: big, commandBuffer: cb)
                renderer.blur(big, sigma: Float(14 * s), commandBuffer: cb, into: glowBig[k])
            }
        }
    }

    // MARK: input (Browsing Mode & Shared Click Routing)

    var fedAt = 0.0

    @discardableResult
    func handleClick(x: Double, y: Double, clickCount: Int, screenPoint: NSPoint) -> Bool {
        guard !previewOnly else { return false }
        if removingPads {
            guard clickCount == 1 else { return true }
            if let pad = pond.padHit(x: x, y: y) { onRemovePad?(pad) } else { onStopRemovingPads?() }
            return true
        }
        if let hit = pond.hitTest(x: x, y: y) {
            if hit.isRareVisitor {
                wake(10)
                onCatchRare?(hit.id, screenPoint)
                return true
            }
            if clickCount == 2 {
                wake(5)
                if let onRequestName {
                    onRequestName(hit.id, hit.name, nil, screenPoint)
                } else {
                    NamePromptPanel.present(at: screenPoint, currentName: hit.name, subtitle: nil) { [weak self] newName in
                        guard let self else { return }
                        _ = self.pond.nameFish(id: hit.id, name: newName)
                        self.dirty = true
                        self.wake(2)
                    }
                }
                return true
            }
        }
        let now = CACurrentMediaTime()
        if now - fedAt < 0.4 { return false }
        fedAt = now
        feed(x, y)
        return true
    }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let screenPoint = window?.convertPoint(toScreen: e.locationInWindow) ?? NSEvent.mouseLocation
        handleClick(x: p.x, y: p.y, clickCount: e.clickCount, screenPoint: screenPoint)
    }

    override func rightMouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let now = CACurrentMediaTime()
        if now - fedAt < 0.4 { return }
        fedAt = now
        feed(p.x, p.y)
    }
}
