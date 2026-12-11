import AppKit
import CoreGraphics
import CoreText
import KoiEngine
import KoiRender
import Metal

enum NameDisplayMode: String, CaseIterable {
    case alwaysOn
    case onHover
    case alwaysOff

    static let defaultsKey = "nameDisplayMode"

    static var current: NameDisplayMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
                  let mode = NameDisplayMode(rawValue: raw) else {
                return .onHover
            }
            return mode
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    var menuTitle: String {
        switch self {
        case .alwaysOn: return "Names: Always On"
        case .onHover: return "Names: On Hover"
        case .alwaysOff: return "Names: Always Off"
        }
    }
}

/// Borderless floating translucent panel for naming or renaming a fish on double-click or rare catch.
final class NamePromptPanel: NSPanel, NSTextFieldDelegate, NSWindowDelegate {
    private static var activePanel: NamePromptPanel?

    private let textField = NSTextField(string: "")
    private var onCommit: ((String?) -> Void)?
    private var didFinish = false
    private var readyForResign = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    static func present(
        at screenPoint: NSPoint,
        currentName: String?,
        subtitle: String?,
        onCommit: @escaping (String?) -> Void
    ) {
        activePanel?.cancelAndClose()

        let panel = NamePromptPanel(
            screenPoint: screenPoint,
            currentName: currentName,
            subtitle: subtitle,
            onCommit: onCommit
        )
        activePanel = panel
        panel.showPrompt()
    }

    private init(
        screenPoint: NSPoint,
        currentName: String?,
        subtitle: String?,
        onCommit: @escaping (String?) -> Void
    ) {
        let hasSubtitle = subtitle != nil && !(subtitle?.isEmpty ?? true)
        let width: CGFloat = hasSubtitle ? 276 : 236
        let height: CGFloat = hasSubtitle ? 68 : 44

        let screen = NSScreen.screens.first(where: { $0.frame.contains(screenPoint) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let bounds = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)).insetBy(dx: 10, dy: 10)

        var origin = NSPoint(x: screenPoint.x - width * 0.5, y: screenPoint.y + 18)
        if origin.y + height > bounds.maxY {
            origin.y = screenPoint.y - height - 18
        }
        origin.x = min(max(origin.x, bounds.minX), max(bounds.minX, bounds.maxX - width))
        origin.y = min(max(origin.y, bounds.minY), max(bounds.minY, bounds.maxY - height))

        super.init(
            contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.onCommit = onCommit
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        delegate = self

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: NSSize(width: width, height: height)))
        effect.autoresizingMask = [.width, .height]
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 10
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1
        effect.layer?.borderColor = NSColor.separatorColor.cgColor

        let monoFont = KoiFonts.mono(weight: 500, size: 13) as NSFont
        textField.font = monoFont
        textField.stringValue = currentName ?? ""
        textField.placeholderString = "Fish name (Enter to save)"
        textField.isEditable = true
        textField.isSelectable = true
        textField.isBezeled = true
        textField.bezelStyle = .roundedBezel
        textField.focusRingType = .default
        textField.delegate = self

        if let subtitle, hasSubtitle {
            let subLabel = NSTextField(labelWithString: subtitle)
            subLabel.font = KoiFonts.mono(weight: 500, size: 10.5) as NSFont
            subLabel.textColor = .secondaryLabelColor
            subLabel.lineBreakMode = .byTruncatingTail
            subLabel.frame = NSRect(x: 12, y: height - 24, width: width - 24, height: 15)
            effect.addSubview(subLabel)
            textField.frame = NSRect(x: 10, y: 10, width: width - 20, height: 24)
        } else {
            textField.frame = NSRect(x: 10, y: 10, width: width - 20, height: 24)
        }

        effect.addSubview(textField)
        contentView = effect
    }

    private func showPrompt() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(textField)
        if !textField.stringValue.isEmpty {
            textField.selectText(nil)
        }
        DispatchQueue.main.async { [weak self] in
            self?.readyForResign = true
        }
    }

    private func commitAndClose() {
        guard !didFinish else { return }
        didFinish = true
        let trimmed = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let result: String? = trimmed.isEmpty ? nil : trimmed
        let cb = onCommit
        onCommit = nil
        closePanel()
        cb?(result)
    }

    private func cancelAndClose() {
        guard !didFinish else { return }
        didFinish = true
        onCommit = nil
        closePanel()
    }

    private func closePanel() {
        if NamePromptPanel.activePanel === self {
            NamePromptPanel.activePanel = nil
        }
        delegate = nil
        orderOut(nil)
        close()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitAndClose()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelAndClose()
            return true
        }
        return false
    }

    override func cancelOperation(_ sender: Any?) {
        cancelAndClose()
    }

    func windowDidResignKey(_ notification: Notification) {
        if readyForResign {
            cancelAndClose()
        }
    }
}

/// Renders and caches pure-text monospace name textures (ONLY the fish name, never care metrics).
final class NameLabelCache {
    private struct Entry {
        let texture: MTLTexture
        let cssWidth: Double
        let cssHeight: Double
    }

    private var entries: [String: Entry] = [:]
    private var lastKeyPrefix = ""

    func clear() {
        entries.removeAll()
    }

    func layers(
        for snapshots: [FishSnapshot],
        mode: NameDisplayMode,
        hoverPoint: NSPoint?,
        water: Water,
        scale: Double,
        viewportSize: CGSize,
        renderer: Renderer
    ) -> [Renderer.Layer] {
        guard mode != .alwaysOff, viewportSize.width > 0, viewportSize.height > 0 else {
            return []
        }

        let keyPrefix = "\(water.ink)|\(scale)"
        if keyPrefix != lastKeyPrefix {
            entries.removeAll()
            lastKeyPrefix = keyPrefix
        }

        var out: [Renderer.Layer] = []
        let ink = rgb(water.ink)

        for snap in snapshots {
            guard let rawName = snap.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawName.isEmpty else {
                continue
            }

            if mode == .onHover {
                guard let hp = hoverPoint else { continue }
                let dCenter = hypot(hp.x - snap.centerX, hp.y - snap.centerY)
                let dHead = hypot(hp.x - snap.headX, hp.y - snap.headY)
                if min(dCenter, dHead) > 95.0 { continue }
            }

            let entry = textureEntry(for: rawName, keyPrefix: keyPrefix, ink: ink, scale: scale, renderer: renderer)
            let maxX = max(6.0, Double(viewportSize.width) - entry.cssWidth - 6.0)
            let maxY = max(6.0, Double(viewportSize.height) - entry.cssHeight - 6.0)
            let gap = 12.0
            let rightX = snap.sideMaxX + gap
            let leftX = snap.sideMinX - gap - entry.cssWidth
            let x: Double
            if rightX <= maxX {
                x = max(6.0, rightX)
            } else if leftX >= 6.0 {
                x = min(maxX, leftX)
            } else {
                x = min(max(6.0, rightX), maxX)
            }
            let y = min(max(6.0, snap.centerY - entry.cssHeight * 0.5), maxY)

            out.append(Renderer.Layer(
                texture: entry.texture,
                rect: CGRect(
                    x: (x * scale).rounded(),
                    y: (y * scale).rounded(),
                    width: Double(entry.texture.width),
                    height: Double(entry.texture.height)
                )
            ))
        }

        return out
    }

    private func textureEntry(
        for name: String,
        keyPrefix: String,
        ink: RGB,
        scale: Double,
        renderer: Renderer
    ) -> Entry {
        let key = "\(keyPrefix)|\(name)"
        if let cached = entries[key] {
            return cached
        }
        if entries.count > 64 {
            entries.removeAll()
        }

        let font = KoiFonts.mono(weight: 500, size: 11.0)
        let color = CGColor(srgbRed: ink.x / 255.0, green: ink.y / 255.0, blue: ink.z / 255.0, alpha: 0.68)
        let attr = NSAttributedString(
            string: name,
            attributes: [
                .init(kCTFontAttributeName as String): font,
                .init(kCTKernAttributeName as String): 0.3,
                .init(kCTForegroundColorAttributeName as String): color,
            ]
        )
        let line = CTLineCreateWithAttributedString(attr)
        let cssW = max(8.0, CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up) + 2.0)
        let cssH = 16.0
        let w = max(1, Int((cssW * scale).rounded(.up)))
        let h = max(1, Int((cssH * scale).rounded(.up)))

        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            let cg = CGContext(
                data: buf.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)
            cg.setAllowsFontSmoothing(true)
            cg.setShouldSmoothFonts(true)
            cg.scaleBy(x: scale, y: scale)
            let asc = CTFontGetAscent(font).rounded()
            let desc = CTFontGetDescent(font).rounded()
            let baselineFromTop = (cssH - (asc + desc)) * 0.5 + asc
            cg.textPosition = CGPoint(x: 1.0, y: cssH - baselineFromTop)
            CTLineDraw(line, cg)
        }

        let tex = renderer.makeImage(width: w, height: h, premultiplied: px)
        let entry = Entry(texture: tex, cssWidth: cssW, cssHeight: cssH)
        entries[key] = entry
        return entry
    }
}
