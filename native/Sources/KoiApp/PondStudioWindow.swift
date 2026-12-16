import AppKit
import KoiEngine
import SwiftUI

private extension FishRGB {
    var swiftColor: Color {
        Color(.sRGB, red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: 1.0)
    }

    init(color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        self.init(
            Double(ns.redComponent) * 255.0,
            Double(ns.greenComponent) * 255.0,
            Double(ns.blueComponent) * 255.0
        )
    }
}

final class PondStudioModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case designer = "Designer"
        case pond = "Pond"
        case tank = "Tank"
        case named = "Named Fish"
        case rare = "Rare Collection"
        var id: String { rawValue }
    }

    static let presetKeys = ["course", "vermilion", "gold", "sakura"]

    @Published var selectedTab: Tab = .designer
    @Published var water: Water = .pond
    @Published var state: SavedPondState = .empty()
    @Published var liveCare: [UUID: FishCareState] = [:]
    @Published var isVisible = false

    // Designer state
    @Published var editingFishId: UUID? = nil
    @Published var draft: FishSpec = FishSpec.defaultKoi(seed: 13)
    @Published var draftName: String = ""
    @Published var colorPreset: String = "course"
    @Published var backgroundCount: Int = 10

    var onSaveFish: ((FishSpec) -> Void)?
    var onRenameFish: ((UUID, String?) -> Void)?
    var onRemoveFish: ((UUID) -> Void)?
    var onFeedFish: ((UUID) -> Void)?
    var onSetTanked: ((UUID, Bool) -> Void)?
    var onTankBackground: ((Int) -> Void)?
    var onBackgroundCountChanged: ((Int) -> Void)?
    var onClearLilyPads: (() -> Void)?

    var editableCustomFish: [FishSpec] {
        state.customFish.filter { $0.rareId == nil }
    }

    var namedFish: [FishSpec] {
        state.customFish.filter {
            !($0.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    func update(state: SavedPondState, careByFishId: [UUID: FishCareState], water: Water) {
        self.state = state
        self.liveCare = careByFishId
        self.water = water
        self.backgroundCount = min(14, max(0, state.backgroundFishCount))
        if let editingId = editingFishId,
           !editableCustomFish.contains(where: { $0.id == editingId }) {
            selectTarget(nil)
        }
    }

    func care(for id: UUID) -> FishCareState {
        liveCare[id] ?? state.careByFishId[id] ?? FishCareState(lastFedAt: Date().timeIntervalSince1970)
    }

    func selectTarget(_ id: UUID?) {
        if let id, let existing = editableCustomFish.first(where: { $0.id == id }) {
            editingFishId = existing.id
            draft = existing
            draftName = existing.name ?? ""
            colorPreset = existing.palettePreset ?? "custom"
        } else {
            editingFishId = nil
            draft = FishSpec.defaultKoi(seed: Double(Int.random(in: 1...999_999)))
            draftName = ""
            colorPreset = "course"
        }
    }

    func selectSpecies(_ species: Species) {
        draft.species = species
        draft.translucent = species.defaultTranslucent
        if editingFishId == nil {
            draft.length = species.defaultLength
            draft.finStyle = species.defaultFinStyle
            draft.hasBarbels = species.defaultHasBarbels
            draft.swimSpeed = species.defaultSpeed
        }
    }

    func resolvedColors() -> (base: FishRGB, accent: FishRGB, spot: FishRGB) {
        let scheme = draft.resolvedScheme(in: Palette(water))
        return (
            FishRGB(scheme.white[0], scheme.white[1], scheme.white[2]),
            FishRGB(scheme.red[0], scheme.red[1], scheme.red[2]),
            FishRGB(scheme.black[0], scheme.black[1], scheme.black[2])
        )
    }

    func applyPreset(_ preset: String) {
        colorPreset = preset
        if preset == "custom" {
            let cur = resolvedColors()
            draft.palettePreset = nil
            draft.baseColor = cur.base
            draft.accentColor = cur.accent
            draft.spotColor = cur.spot
        } else {
            draft.palettePreset = preset
            draft.baseColor = nil
            draft.accentColor = nil
            draft.spotColor = nil
        }
    }

    func setCustomColor(base: Color? = nil, accent: Color? = nil, spot: Color? = nil) {
        let cur = resolvedColors()
        colorPreset = "custom"
        draft.palettePreset = nil
        draft.baseColor = base.map { FishRGB(color: $0) } ?? cur.base
        draft.accentColor = accent.map { FishRGB(color: $0) } ?? cur.accent
        draft.spotColor = spot.map { FishRGB(color: $0) } ?? cur.spot
    }

    func randomizeMarkings() {
        draft.seed = Double(Int.random(in: 1...999_999))
    }

    func randomizeColors() {
        let colors = FishColorHarmony.random(for: water)
        colorPreset = "custom"
        draft.palettePreset = nil
        draft.baseColor = colors.base
        draft.accentColor = colors.accent
        draft.spotColor = colors.spot
    }

    func randomizeAll() {
        let keepId = editingFishId ?? draft.id
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = FishSpec.randomized(keepingId: keepId, name: trimmed.isEmpty ? nil : trimmed, water: water)
        colorPreset = "custom"
    }

    func saveDraft() {
        var spec = draft
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        spec.name = trimmed.isEmpty ? nil : trimmed
        spec.rareId = nil
        spec.inPond = true
        editingFishId = spec.id
        onSaveFish?(spec)
    }

    func editFish(_ spec: FishSpec) {
        guard spec.rareId == nil else { return }
        selectTarget(spec.id)
        selectedTab = .designer
    }
}

final class PondStudioController: NSObject, NSWindowDelegate {
    let model = PondStudioModel()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 660, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Pond Studio"
            win.minSize = NSSize(width: 560, height: 580)
            win.isReleasedWhenClosed = false
            win.level = .floating
            win.collectionBehavior = [.canJoinAllSpaces]
            win.delegate = self
            win.contentViewController = NSHostingController(rootView: PondStudioView(model: model))
            win.center()
            window = win
        }
        model.isVisible = true
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh(state: SavedPondState, careByFishId: [UUID: FishCareState], water: Water) {
        model.update(state: state, careByFishId: careByFishId, water: water)
    }

    func windowWillClose(_ notification: Notification) {
        model.isVisible = false
    }
}

struct LiveFishPreview: NSViewRepresentable {
    let spec: FishSpec
    let water: Water
    let active: Bool
    var fps = 30

    func makeNSView(context: Context) -> PondView {
        let view = PondView(
            frame: NSRect(x: 0, y: 0, width: 520, height: 150),
            water: water,
            scale: PondView.prefScale,
            previewOnly: true
        )
        view.fps = fps
        view.setPreviewSpec(spec)
        view.covered = !active
        return view
    }

    func updateNSView(_ nsView: PondView, context: Context) {
        if nsView.water != water {
            nsView.setWater(water)
        }
        nsView.covered = !active
        nsView.setPreviewSpec(spec)
    }
}

private struct PondStudioView: View {
    @ObservedObject var model: PondStudioModel

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $model.selectedTab) {
                ForEach(PondStudioModel.Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            Divider()

            Group {
                switch model.selectedTab {
                case .designer:
                    DesignerTabView(model: model)
                case .pond:
                    StudioPondTabView(model: model)
                case .tank:
                    StudioTankTabView(model: model)
                case .named:
                    NamedFishTabView(model: model)
                case .rare:
                    RareCollectionTabView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.ultraThinMaterial)
    }
}

private struct DesignerTabView: View {
    @ObservedObject var model: PondStudioModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LiveFishPreview(spec: model.draft, water: model.water, active: model.isVisible)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(.quaternary, lineWidth: 1)
                    )

                // Target selector + New button
                HStack(spacing: 10) {
                    Picker("Editing", selection: Binding(
                        get: { model.editingFishId },
                        set: { model.selectTarget($0) }
                    )) {
                        Text("New Custom Fish").tag(UUID?.none)
                        ForEach(model.editableCustomFish) { fish in
                            let label = (fish.name?.isEmpty == false)
                                ? "\(fish.name!) (\(fish.species.displayName))"
                                : "Custom \(fish.species.displayName)"
                            Text(label).tag(Optional(fish.id))
                        }
                    }
                    .frame(maxWidth: .infinity)

                    if model.editingFishId != nil {
                        Button("New") {
                            model.selectTarget(nil)
                        }
                    }

                    Button {
                        model.randomizeAll()
                    } label: {
                        Label("Randomize All", systemImage: "dice")
                    }
                    .help("Randomize species, proportions, fins, pattern, and harmonious colors")
                }

                // Name + Species
                HStack(spacing: 12) {
                    TextField("Name (optional, enables hunger)", text: $model.draftName)
                        .textFieldStyle(.roundedBorder)

                    Picker("Species", selection: Binding(
                        get: { model.draft.species },
                        set: { model.selectSpecies($0) }
                    )) {
                        ForEach(Species.allCases, id: \.self) { sp in
                            Text(sp.displayName).tag(sp)
                        }
                    }
                    .frame(width: 210)
                }

                // Parametric geometry sliders
                GroupBox("Shape & Motion") {
                    VStack(spacing: 10) {
                        sliderRow(
                            "Length",
                            value: $model.draft.length,
                            range: 48...260,
                            formatted: "\(Int(model.draft.length.rounded())) px"
                        )
                        sliderRow(
                            "Body Width",
                            value: $model.draft.widthScale,
                            range: 0.65...1.65,
                            formatted: String(format: "%.2fx", model.draft.widthScale)
                        )
                        sliderRow(
                            "Tail Flare",
                            value: $model.draft.tailFlare,
                            range: 0.65...1.80,
                            formatted: String(format: "%.2fx", model.draft.tailFlare)
                        )
                        sliderRow(
                            "Swim Speed",
                            value: Binding(
                                get: { log(model.draft.swimSpeed / 0.5) / log(36) },
                                set: { model.draft.swimSpeed = 0.5 * pow(36, $0) }
                            ),
                            range: 0...1,
                            formatted: String(format: "%.1fx", model.draft.swimSpeed)
                        )

                        HStack(spacing: 16) {
                            Picker("Fin Length", selection: $model.draft.finStyle) {
                                ForEach(FinStyle.allCases, id: \.self) { style in
                                    Text(style.displayName).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)

                            Toggle("Barbels", isOn: $model.draft.hasBarbels)
                                .toggleStyle(.switch)
                                .fixedSize()
                        }
                    }
                    .padding(6)
                }

                // Markings & Colors
                GroupBox("Markings & Palette") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Picker("Pattern", selection: $model.draft.pattern) {
                                ForEach(PatternStyle.allCases, id: \.self) { pat in
                                    Text(pat.displayName).tag(pat)
                                }
                            }
                            Button("Randomize Markings") {
                                model.randomizeMarkings()
                            }
                        }

                        HStack(spacing: 12) {
                            Picker("Preset", selection: Binding(
                                get: { model.colorPreset },
                                set: { model.applyPreset($0) }
                            )) {
                                Text("Course").tag("course")
                                Text("Vermilion").tag("vermilion")
                                Text("Gold").tag("gold")
                                Text("Sakura").tag("sakura")
                                Text("Custom").tag("custom")
                            }
                            .frame(width: 190)

                            Spacer()

                            let cols = model.resolvedColors()
                            ColorPicker("Base", selection: Binding(
                                get: { cols.base.swiftColor },
                                set: { model.setCustomColor(base: $0) }
                            ), supportsOpacity: false)

                            ColorPicker("Accent", selection: Binding(
                                get: { cols.accent.swiftColor },
                                set: { model.setCustomColor(accent: $0) }
                            ), supportsOpacity: false)

                            ColorPicker("Spot", selection: Binding(
                                get: { cols.spot.swiftColor },
                                set: { model.setCustomColor(spot: $0) }
                            ), supportsOpacity: false)

                            Button {
                                model.randomizeColors()
                            } label: {
                                Label("Colors", systemImage: "paintpalette")
                            }
                            .help("Generate a harmonious Base, Accent, and Spot color palette")
                        }
                    }
                    .padding(6)
                }

                // Action bar + Background fish stepper
                HStack {
                    Stepper(
                        "Background Fish: \(model.backgroundCount)",
                        value: Binding(
                            get: { model.backgroundCount },
                            set: { val in
                                let clamped = min(14, max(0, val))
                                model.backgroundCount = clamped
                                model.onBackgroundCountChanged?(clamped)
                            }
                        ),
                        in: 0...14
                    )

                    Spacer()

                    Text("Lily pads: \(model.state.lilyPads.count) · Frogs: \(model.state.frogs.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Clear pads") { model.onClearLilyPads?() }
                        .disabled(model.state.lilyPads.isEmpty)

                    Button(model.editingFishId == nil ? "Add to Pond" : "Save Changes") {
                        model.saveDraft()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 2)
            }
            .padding(16)
        }
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        formatted: String
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .frame(width: 82, alignment: .leading)
                .font(.subheadline)
            Slider(value: value, in: range)
            Text(formatted)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
        }
    }
}

private struct NamedFishTabView: View {
    @ObservedObject var model: PondStudioModel

    var body: some View {
        let list = model.namedFish
        if list.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "fish")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("No named fish yet")
                    .font(.headline)
                Text("Double-click any fish on your desktop, or name one in the Designer tab.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(list) { fish in
                        NamedFishRow(fish: fish, care: model.care(for: fish.id), model: model)
                    }
                }
                .padding(16)
            }
        }
    }
}

private struct NamedFishRow: View {
    let fish: FishSpec
    let care: FishCareState
    @ObservedObject var model: PondStudioModel

    @State private var isRenaming = false
    @State private var renameDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isRenaming {
                    TextField("Fish name", text: $renameDraft)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 200)
                        .onSubmit { commitRename() }
                    Button("Save") { commitRename() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Button("Cancel") { isRenaming = false }
                        .controlSize(.small)
                } else {
                    Text(fish.name ?? "Unnamed")
                        .font(.headline)
                    Text(fish.species.displayName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if fish.rareId != nil {
                        Text("Rare")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                    }
                    if !fish.inPond {
                        Text("Tanked")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button("Feed") {
                    model.onFeedFish?(fish.id)
                }
                .disabled(!fish.inPond)
                .controlSize(.small)

                if fish.rareId == nil {
                    Button("Edit") {
                        model.editFish(fish)
                    }
                    .controlSize(.small)
                }

                Button("Rename") {
                    renameDraft = fish.name ?? ""
                    isRenaming = true
                }
                .controlSize(.small)

                Button(fish.inPond ? "Tank" : "Release") {
                    model.onSetTanked?(fish.id, fish.inPond)
                }
                .controlSize(.small)

                if fish.rareId == nil {
                    Button("Remove", role: .destructive) {
                        model.onRemoveFish?(fish.id)
                    }
                    .controlSize(.small)
                }
            }

            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Text("Hunger")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView(value: care.hunger, total: 1.0)
                        .frame(width: 110)
                    Text(care.hungerLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(care.hunger >= 0.75 ? .orange : .secondary)
                }

                HStack(spacing: 6) {
                    Text("Build")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(care.fatnessLabel)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            (care.fatness >= 0.55 ? Color.orange : Color.secondary).opacity(0.14),
                            in: Capsule()
                        )
                }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
    }

    private func commitRename() {
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        model.onRenameFish?(fish.id, trimmed.isEmpty ? nil : trimmed)
        isRenaming = false
    }
}

private struct RareCollectionTabView: View {
    @ObservedObject var model: PondStudioModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Rare Collection (\(model.state.caughtRare.count) / \(RareCatalog.all.count))")
                    .font(.headline)
                Spacer()
                Text("Click rare visitors in your pond to catch them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(RareCatalog.all) { def in
                        let record = model.state.caughtRare[def.id]
                        let trophy = record.flatMap { rec in
                            model.state.customFish.first(where: { $0.id == rec.fishId || $0.rareId == def.id })
                        }
                        RareSlotCard(def: def, record: record, trophy: trophy, model: model)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }
}

private struct RareSlotCard: View {
    let def: RareFishDef
    let record: CaughtRareRecord?
    let trophy: FishSpec?
    @ObservedObject var model: PondStudioModel

    @State private var nameText: String = ""

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                tierBadge(def.rarityTier, label: def.tierLabel)
                Spacer()
                if record != nil {
                    swatchDots(def.baseSpec)
                }
            }

            if let record {
                Text(def.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(Self.dateFormatter.string(from: Date(timeIntervalSince1970: record.caughtAt)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let trophy {
                    TextField("Name...", text: $nameText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption2)
                        .onAppear { nameText = trophy.name ?? "" }
                        .onChange(of: trophy.name) { _, next in
                            nameText = next ?? ""
                        }
                        .onSubmit {
                            let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                            model.onRenameFish?(trophy.id, trimmed.isEmpty ? nil : trimmed)
                        }

                    Button(trophy.inPond ? "Tank" : "Release") {
                        model.onSetTanked?(trophy.id, trophy.inPond)
                    }
                    .controlSize(.mini)
                    .font(.caption2)
                }
            } else {
                Spacer(minLength: 4)
                HStack {
                    Spacer()
                    Image(systemName: "fish.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary.opacity(0.28))
                    Spacer()
                }
                Text("???")
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer(minLength: 4)
            }
        }
        .padding(8)
        .frame(minHeight: 132, alignment: .topLeading)
        .background(
            record != nil ? Color.primary.opacity(0.05) : Color.primary.opacity(0.02),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(record != nil ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func tierBadge(_ tier: Int, label: String) -> some View {
        let color: Color = tier == 3 ? .orange : (tier == 2 ? .purple : .teal)
        return Text(label)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func swatchDots(_ spec: FishSpec) -> some View {
        HStack(spacing: 2) {
            if let b = spec.baseColor {
                Circle().fill(b.swiftColor).frame(width: 6, height: 6)
            }
            if let a = spec.accentColor {
                Circle().fill(a.swiftColor).frame(width: 6, height: 6)
            }
            if let s = spec.spotColor {
                Circle().fill(s.swiftColor).frame(width: 6, height: 6)
            }
        }
    }
}
