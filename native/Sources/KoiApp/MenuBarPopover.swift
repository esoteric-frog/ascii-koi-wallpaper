import AppKit
import KoiEngine
import SwiftUI

/// Renders a crisp monochrome koi silhouette template image for the macOS menu bar.
enum KoiMenuBarIcon {
    static func makeImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Center and rotate -32 degrees to match app/icon.svg
            ctx.translateBy(x: rect.midX, y: rect.midY)
            ctx.rotate(by: -32.0 * .pi / 180.0)

            let path = CGMutablePath()

            // Teardrop koi body: snout at left (-6.6, 0), tail pinch at right (+3.0, 0)
            path.move(to: CGPoint(x: -6.6, y: 0.0))
            path.addCurve(
                to: CGPoint(x: 3.1, y: 0.65),
                control1: CGPoint(x: -5.4, y: 3.7),
                control2: CGPoint(x: -0.2, y: 3.1)
            )
            // Upper tail lobe
            path.addCurve(
                to: CGPoint(x: 7.4, y: 3.4),
                control1: CGPoint(x: 4.9, y: 1.8),
                control2: CGPoint(x: 6.4, y: 3.0)
            )
            // Tail fork notch
            path.addQuadCurve(
                to: CGPoint(x: 5.5, y: 0.0),
                control: CGPoint(x: 6.2, y: 1.2)
            )
            // Lower tail lobe
            path.addQuadCurve(
                to: CGPoint(x: 7.4, y: -3.4),
                control: CGPoint(x: 6.2, y: -1.2)
            )
            path.addCurve(
                to: CGPoint(x: 3.1, y: -0.65),
                control1: CGPoint(x: 6.4, y: -3.0),
                control2: CGPoint(x: 4.9, y: -1.8)
            )
            // Lower body back to snout
            path.addCurve(
                to: CGPoint(x: -6.6, y: 0.0),
                control1: CGPoint(x: -0.2, y: -3.1),
                control2: CGPoint(x: -5.4, y: -3.7)
            )
            path.closeSubpath()

            // Subtle top pectoral fin
            path.move(to: CGPoint(x: -2.0, y: 2.3))
            path.addQuadCurve(
                to: CGPoint(x: 1.1, y: 4.2),
                control: CGPoint(x: -0.6, y: 4.5)
            )
            path.addQuadCurve(
                to: CGPoint(x: 0.4, y: 1.8),
                control: CGPoint(x: 1.2, y: 2.8)
            )
            path.closeSubpath()

            // Subtle bottom pectoral fin
            path.move(to: CGPoint(x: -2.0, y: -2.3))
            path.addQuadCurve(
                to: CGPoint(x: 1.1, y: -4.2),
                control: CGPoint(x: -0.6, y: -4.5)
            )
            path.addQuadCurve(
                to: CGPoint(x: 0.4, y: -1.8),
                control: CGPoint(x: 1.2, y: -2.8)
            )
            path.closeSubpath()

            // Punched-out eye (even-odd fill creates a crisp transparent dot)
            path.addEllipse(in: CGRect(x: -4.55, y: 0.25, width: 1.45, height: 1.45))

            ctx.addPath(path)
            ctx.setFillColor(NSColor.labelColor.cgColor)
            ctx.fillPath(using: .evenOdd)

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }
}

final class MenuBarState: ObservableObject {
    @Published var water: String = "pond"
    @Published var browsing: Bool = false
    @Published var still: Bool = false
    @Published var nameDisplayMode: NameDisplayMode = .onHover
    @Published var fps: Int = 30
    @Published var swim: Int = 0
    @Published var openAtLogin: Bool = false
    @Published var namedFishCount: Int = 0
    @Published var padCount = 0
    @Published var padLimit = SavedPondState.maxPadsPerScreen
    @Published var anyPads = false
    @Published var removingPads = false

    var onOpenStudio: (() -> Void)?
    var onSelectWater: ((String) -> Void)?
    var onToggleBrowsing: (() -> Void)?
    var onToggleStill: (() -> Void)?
    var onSelectNameMode: ((NameDisplayMode) -> Void)?
    var onSelectFps: ((Int) -> Void)?
    var onSelectSwim: ((Int) -> Void)?
    var onAddLilyPad: (() -> Void)?
    var onToggleRemovePads: (() -> Void)?
    var onToggleLogin: (() -> Void)?
    var onReload: (() -> Void)?
    var onQuit: (() -> Void)?
}

final class MenuBarPopoverController: NSObject, NSPopoverDelegate {
    let state = MenuBarState()
    private let popover = NSPopover()
    private let hosting: NSHostingController<MenuBarPopoverView>
    private weak var anchorButton: NSStatusBarButton?
    private var outsideMonitor: Any?

    static let popoverWidth: CGFloat = 312

    override init() {
        let state = self.state
        var dismissHandler: (() -> Void)?
        let root = MenuBarPopoverView(state: state, onDismiss: { dismissHandler?() })
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        self.hosting = hosting
        super.init()

        dismissHandler = { [weak self] in self?.close() }

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = hosting
        updateContentSize(for: nil)
    }

    var isShown: Bool { popover.isShown }
    var windowFrame: NSRect? { popover.contentViewController?.view.window?.frame }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            close()
        } else {
            show(relativeTo: button)
        }
    }

    func show(relativeTo button: NSStatusBarButton) {
        anchorButton = button
        updateContentSize(for: button.window?.screen)
        // NSStatusBarButton is flipped (y=0 is the top edge of the menu bar),
        // so the bottom edge of the menu bar button is .maxY when flipped.
        let edge: NSRectEdge = button.isFlipped ? .maxY : .minY
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: edge)
        popover.contentViewController?.view.window?.makeKey()
        installOutsideMonitor()
    }

    private func updateContentSize(for screen: NSScreen?) {
        let fitting = hosting.sizeThatFits(in: NSSize(width: Self.popoverWidth, height: .greatestFiniteMagnitude))
        let maxH = ((screen ?? NSScreen.main)?.visibleFrame.height ?? 720) - 24
        let height = min(max(200, ceil(fitting.height)), max(200, floor(maxH)))
        let size = NSSize(width: Self.popoverWidth, height: height)
        popover.contentSize = size
    }

    func close() {
        removeOutsideMonitor()
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideMonitor()
    }

    private func installOutsideMonitor() {
        removeOutsideMonitor()
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            let loc = NSEvent.mouseLocation
            // Let the status bar button handle its own toggle click cleanly.
            if let btnFrame = self.anchorButton?.window?.frame, btnFrame.contains(loc) {
                return
            }
            if let popFrame = self.popover.contentViewController?.view.window?.frame, popFrame.contains(loc) {
                return
            }
            self.close()
        }
    }

    private func removeOutsideMonitor() {
        if let monitor = outsideMonitor {
            NSEvent.removeMonitor(monitor)
            outsideMonitor = nil
        }
    }
}

private struct WaterOption: Identifiable {
    let id: String
    let label: String
    let base: Color
    let deep: Color
    let koiPrimary: Color
    let koiAccent: Color
    let isLight: Bool
    let key: KeyEquivalent
}

private let waterOptions: [WaterOption] = [
    WaterOption(
        id: "pond",
        label: "Pond",
        base: Color(red: 0.06, green: 0.19, blue: 0.22),
        deep: Color(red: 0.03, green: 0.11, blue: 0.14),
        koiPrimary: Color(red: 0.92, green: 0.90, blue: 0.86),
        koiAccent: Color(red: 0.91, green: 0.47, blue: 0.31),
        isLight: false,
        key: "1"
    ),
    WaterOption(
        id: "black",
        label: "Black",
        base: Color(red: 0.09, green: 0.11, blue: 0.13),
        deep: Color(red: 0.04, green: 0.05, blue: 0.06),
        koiPrimary: Color(red: 0.88, green: 0.88, blue: 0.90),
        koiAccent: Color(red: 0.91, green: 0.47, blue: 0.31),
        isLight: false,
        key: "2"
    ),
    WaterOption(
        id: "light",
        label: "Light",
        base: Color(red: 0.92, green: 0.90, blue: 0.86),
        deep: Color(red: 0.85, green: 0.82, blue: 0.77),
        koiPrimary: Color(red: 0.22, green: 0.21, blue: 0.20),
        koiAccent: Color(red: 0.85, green: 0.36, blue: 0.22),
        isLight: true,
        key: "3"
    ),
]

private struct MenuBarPopoverView: View {
    @ObservedObject var state: MenuBarState
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var studioHover = false
    @State private var reloadHover = false
    @State private var quitHover = false

    private var statusColor: Color {
        if state.browsing {
            return Color(red: 0.95, green: 0.62, blue: 0.22)
        }
        if state.still {
            return Color.secondary.opacity(0.6)
        }
        return Color(red: 0.20, green: 0.78, blue: 0.62)
    }

    private var statusSummary: String {
        var parts: [String] = []
        if state.still {
            parts.append("Low power")
        } else {
            parts.append("\(state.fps) fps")
        }
        if state.browsing {
            parts.append("Browsing")
        }
        if state.namedFishCount > 0 {
            parts.append("\(state.namedFishCount) named")
        }
        return parts.joined(separator: " · ")
    }

    private var cardFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.038)
    }

    private var cardBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.08)
    }

    var body: some View {
        VStack(spacing: 12) {
            headerSection
            waterSection
            modeTilesSection
            lilyPadSection
            settingsCardSection
            footerSection
        }
        .padding(14)
        .frame(width: MenuBarPopoverController.popoverWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.clear)
    }

    // MARK: Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Koi Wallpaper")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)

                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                        .shadow(color: statusColor.opacity(0.45), radius: 3)

                    Text(statusSummary)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            Button {
                onDismiss()
                state.onOpenStudio?()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Pond Studio")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(studioHover
                              ? (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.09))
                              : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(cardBorder, lineWidth: 0.75)
                )
            }
            .buttonStyle(TactilePressStyle())
            .keyboardShortcut(",", modifiers: .command)
            .onHover { studioHover = $0 }
            .help("Open Pond Studio (⌘,)")
        }
    }

    // MARK: Water Swatches

    private var waterSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Water")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            HStack(spacing: 8) {
                ForEach(waterOptions) { option in
                    WaterSwatchButton(
                        option: option,
                        isSelected: state.water == option.id,
                        cardBorder: cardBorder
                    ) {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                            state.onSelectWater?(option.id)
                        }
                    }
                    .keyboardShortcut(option.key, modifiers: .command)
                }
            }
        }
    }

    // MARK: Mode Tiles

    private var modeTilesSection: some View {
        HStack(spacing: 8) {
            ModeTileButton(
                title: "Browsing mode",
                subtitle: "Click over icons",
                symbol: "cursorarrow.click.2",
                isOn: state.browsing,
                activeColor: Color(red: 0.90, green: 0.50, blue: 0.24),
                cardFill: cardFill,
                cardBorder: cardBorder
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    state.onToggleBrowsing?()
                }
            }
            .keyboardShortcut("b", modifiers: .command)

            ModeTileButton(
                title: "Low power",
                subtitle: "Still until clicked",
                symbol: "leaf.fill",
                isOn: state.still,
                activeColor: Color(red: 0.22, green: 0.68, blue: 0.54),
                cardFill: cardFill,
                cardBorder: cardBorder
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    state.onToggleStill?()
                }
            }
        }
    }

    private var lilyPadSection: some View {
        let full = state.padCount >= state.padLimit
        return HStack(spacing: 8) {
            Button {
                state.onAddLilyPad?()
            } label: {
                padCard {
                    Image(systemName: "leaf.circle.fill")
                        .foregroundStyle(Color(red: 0.36, green: 0.66, blue: 0.40))
                    Text("Drop a lily pad")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 4)
                    Text("\(state.padCount) of \(state.padLimit)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(TactilePressStyle())
            .disabled(full)
            .opacity(full ? 0.55 : 1)
            .help(full ? "The pond is full. Remove a pad first." : "Frogs may come with a new pad")

            Button {
                if !state.removingPads { onDismiss() }
                state.onToggleRemovePads?()
            } label: {
                padCard {
                    Text(state.removingPads ? "Done" : "Remove")
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .buttonStyle(TactilePressStyle())
            .disabled(!state.anyPads)
            .opacity(state.anyPads ? 1 : 0.55)
            .fixedSize(horizontal: true, vertical: false)
            .help("Pads turn red. Click a pad to remove it. Click the water to stop.")
            .accessibilityLabel(state.removingPads ? "Stop removing lily pads" : "Remove lily pads")
        }
    }

    private func padCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8, content: content)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
            .contentShape(Rectangle())
    }

    // MARK: Grouped Settings Card

    private var settingsCardSection: some View {
        VStack(spacing: 0) {
            SettingSegmentRow(
                label: "Fish names",
                options: [
                    SegmentItem(value: NameDisplayMode.alwaysOn, title: "Always"),
                    SegmentItem(value: NameDisplayMode.onHover, title: "Hover"),
                    SegmentItem(value: NameDisplayMode.alwaysOff, title: "Off"),
                ],
                selection: state.nameDisplayMode
            ) { mode in
                state.onSelectNameMode?(mode)
            }

            Divider()
                .opacity(0.45)
                .padding(.horizontal, 10)

            SettingSegmentRow(
                label: "Motion",
                options: [
                    SegmentItem(value: 15, title: "15 fps"),
                    SegmentItem(value: 30, title: "30 fps"),
                    SegmentItem(value: 60, title: "60 fps"),
                ],
                selection: state.fps
            ) { fps in
                state.onSelectFps?(fps)
            }

            Divider()
                .opacity(0.45)
                .padding(.horizontal, 10)

            SettingSegmentRow(
                label: "Swim after click",
                options: [
                    SegmentItem(value: 0, title: "Covered"),
                    SegmentItem(value: 20, title: "20 s"),
                    SegmentItem(value: 60, title: "60 s"),
                ],
                selection: state.swim
            ) { swim in
                state.onSelectSwim?(swim)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.75)
        )
    }

    // MARK: Footer

    private var footerSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.right.circle")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                Text("Open at login")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.primary)

                Spacer()

                Toggle("", isOn: Binding(
                    get: { state.openAtLogin },
                    set: { _ in state.onToggleLogin?() }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 0.75)
            )

            Divider()
                .opacity(0.45)

            HStack(spacing: 8) {
                Button {
                    state.onReload?()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                        Text("Reload")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(reloadHover ? cardFill : Color.clear)
                    )
                }
                .buttonStyle(TactilePressStyle())
                .keyboardShortcut("r", modifiers: .command)
                .onHover { reloadHover = $0 }
                .help("Reload pond windows (⌘R)")

                Spacer()

                Button {
                    onDismiss()
                    state.onQuit?()
                } label: {
                    Text("Quit")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(quitHover ? Color.red : Color.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(quitHover ? Color.red.opacity(0.11) : Color.clear)
                        )
                }
                .buttonStyle(TactilePressStyle())
                .keyboardShortcut("q", modifiers: .command)
                .onHover { quitHover = $0 }
                .help("Quit Koi Wallpaper (⌘Q)")
            }
        }
    }
}

// MARK: Reusable Controls

private struct TactilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.9), value: configuration.isPressed)
    }
}

private struct WaterSwatchButton: View {
    let option: WaterOption
    let isSelected: Bool
    let cardBorder: Color
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [option.base, option.deep],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(height: 36)
                        .overlay(
                            // Miniature stylized koi swimming accents
                            ZStack {
                                Capsule()
                                    .fill(option.koiPrimary.opacity(0.88))
                                    .frame(width: 14, height: 5.5)
                                    .rotationEffect(.degrees(-24))
                                    .offset(x: -7, y: 2)
                                Circle()
                                    .fill(option.koiAccent)
                                    .frame(width: 4.5, height: 4.5)
                                    .offset(x: -9, y: 1.5)
                                Capsule()
                                    .fill(option.koiAccent.opacity(0.82))
                                    .frame(width: 9, height: 3.5)
                                    .rotationEffect(.degrees(18))
                                    .offset(x: 11, y: -5)
                            }
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    isSelected
                                        ? Color.accentColor
                                        : (hovered ? Color.primary.opacity(0.24) : cardBorder),
                                    lineWidth: isSelected ? 1.8 : 0.75
                                )
                        )
                        .shadow(
                            color: isSelected ? Color.accentColor.opacity(0.28) : Color.black.opacity(0.08),
                            radius: isSelected ? 5 : 2,
                            y: 1
                        )

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white, Color.accentColor)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .padding(4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }

                Text(option.label)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressStyle())
        .onHover { hovered = $0 }
    }
}

private struct ModeTileButton: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isOn: Bool
    let activeColor: Color
    let cardFill: Color
    let cardBorder: Color
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    ZStack {
                        Circle()
                            .fill(isOn ? activeColor : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)))
                            .frame(width: 26, height: 26)
                        Image(systemName: symbol)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isOn ? Color.white : Color.primary.opacity(0.8))
                    }
                    Spacer()
                    Text(isOn ? "On" : "Off")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isOn ? activeColor : .secondary)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isOn
                          ? activeColor.opacity(colorScheme == .dark ? 0.16 : 0.11)
                          : (hovered ? cardFill.opacity(1.5) : cardFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isOn ? activeColor.opacity(0.45) : (hovered ? Color.primary.opacity(0.16) : cardBorder),
                        lineWidth: isOn ? 1.0 : 0.75
                    )
            )
        }
        .buttonStyle(TactilePressStyle())
        .onHover { hovered = $0 }
    }
}

private struct SegmentItem<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }
}

private struct SettingSegmentRow<Value: Hashable>: View {
    let label: String
    let options: [SegmentItem<Value>]
    let selection: Value
    let onSelect: (Value) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var thumbNamespace

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 2) {
                ForEach(options) { option in
                    let selected = option.value == selection
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                            onSelect(option.value)
                        }
                    } label: {
                        Text(option.title)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .primary : .secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .fill(colorScheme == .dark
                                              ? Color.white.opacity(0.16)
                                              : Color(nsColor: .controlBackgroundColor))
                                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.10), radius: 2, y: 1)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                                        )
                                        .matchedGeometryEffect(id: "thumb", in: thumbNamespace)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2.5)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(colorScheme == .dark ? Color.black.opacity(0.22) : Color.black.opacity(0.055))
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }
}
