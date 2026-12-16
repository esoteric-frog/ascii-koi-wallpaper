import KoiEngine
import SwiftUI

struct StudioPondTabView: View {
    @ObservedObject var model: PondStudioModel

    var body: some View {
        let saved = model.state.customFish.filter(\.inPond)
        let wild = model.state.visibleBackgroundSlots
        if saved.isEmpty && wild.isEmpty {
            StudioEmptyState(symbol: "water.waves", title: "The pond is empty",
                             detail: "Release a fish from the Tank tab, or raise the background fish count in the Designer tab.")
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(saved) { fish in
                        PondFishRow(spec: fish, title: fish.name ?? "Unnamed \(fish.species.displayName)", model: model) {
                            model.onSetTanked?(fish.id, true)
                        }
                    }
                    ForEach(wild, id: \.self) { slot in
                        let spec = Pond.backgroundSpec(for: slot)
                        PondFishRow(spec: spec, title: "Wild \(spec.species.displayName.lowercased()) #\(slot + 1)", model: model) {
                            model.onTankBackground?(slot)
                        }
                    }
                }
                .padding(16)
            }
        }
    }
}

private struct PondFishRow: View {
    let spec: FishSpec
    let title: String
    @ObservedObject var model: PondStudioModel
    let onTank: () -> Void
    @State private var onScreen = false

    var body: some View {
        HStack(spacing: 12) {
            LiveFishPreview(spec: spec, water: model.water, active: onScreen && model.isVisible && model.selectedTab == .pond, fps: 15)
                .frame(width: 150, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(spec.species.displayName).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Tank", action: onTank)
                .controlSize(.small)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
    }
}

struct StudioTankTabView: View {
    @ObservedObject var model: PondStudioModel

    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 12)]

    var body: some View {
        let tanked = model.state.tankedFish
        if tanked.isEmpty {
            StudioEmptyState(symbol: "fish", title: "No fish in the tank",
                             detail: "Tank one from the Pond tab.")
        } else {
            let groups = Dictionary(grouping: tanked, by: \.species)
            let order = Species.allCases.filter { groups[$0] != nil }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(order, id: \.self) { species in
                        let fish = groups[species] ?? []
                        Text("\(species.displayName) (\(fish.count))")
                            .font(.headline)
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(fish) { spec in
                                TankCard(spec: spec, model: model)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }
}

private struct TankCard: View {
    let spec: FishSpec
    @ObservedObject var model: PondStudioModel
    @State private var onScreen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LiveFishPreview(spec: spec, water: model.water, active: onScreen && model.isVisible && model.selectedTab == .tank, fps: 15)
                .frame(height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(spec.name ?? "Wild \(spec.species.displayName.lowercased())")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if spec.rareId != nil {
                        Text("Rare").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Release to pond") { model.onSetTanked?(spec.id, false) }
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
    }
}

private struct StudioEmptyState: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}
