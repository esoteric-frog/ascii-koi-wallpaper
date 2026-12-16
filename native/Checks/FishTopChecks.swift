import Foundation
import KoiEngine

func registerFishTop() {
    check("spec-swim-speed-allows-18x") {
        expect(FishSpec(swimSpeed: 18).swimSpeed == 18, "18x kept")
        expect(FishSpec(swimSpeed: 40).swimSpeed == 18, "40x clamps to 18x")
        expect(FishSpec(swimSpeed: 0.1).swimSpeed == 0.45, "0.1x clamps to 0.45x")
    }

    check("store-swim-speed-sanitized-on-load") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("koi-speed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("pond-state.json")
        var state = SavedPondState.empty()
        state.customFish = [FishSpec(name: "Zip", swimSpeed: 18), FishSpec(name: "Nap", swimSpeed: 1)]
        PondStore(url: url).save(state)
        var json = try String(contentsOf: url, encoding: .utf8)
        json = json.replacingOccurrences(of: "\"swimSpeed\" : 18", with: "\"swimSpeed\" : 99")
        json = json.replacingOccurrences(of: "\"swimSpeed\" : 1,", with: "\"swimSpeed\" : 0.01,")
        try json.write(to: url, atomically: true, encoding: .utf8)
        let speeds = PondStore(url: url).load().customFish.map(\.swimSpeed).sorted()
        expect(speeds == [0.45, 18], "speeds clamped on load, got \(speeds)")
    }

    check("tank-and-release-roundtrip") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("koi-tank-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PondStore(url: dir.appendingPathComponent("pond-state.json"))
        var state = SavedPondState.empty()
        let mochi = FishSpec.defaultKoi(name: "Mochi", seed: 7)
        state.customFish = [mochi]
        state.setTanked(mochi.id, true)
        store.save(state)
        var loaded = store.load()
        expect(loaded.tankedFish.map(\.id) == [mochi.id], "Mochi is in the tank after reload")
        expect(PondStore.distribute(loaded.customFish, across: 2).allSatisfy(\.isEmpty), "tanked fish swims on no screen")
        loaded.setTanked(mochi.id, false)
        expect(loaded.tankedFish.isEmpty, "released fish leaves the tank")
        expect(PondStore.distribute(loaded.customFish, across: 1)[0].map(\.id) == [mochi.id], "released fish swims again")
    }

    check("tank-background-slot") {
        var state = SavedPondState.empty()
        state.backgroundFishCount = 10
        guard let spec = state.tankBackground(slot: 3) else { expect(false, "slot 3 tanks"); return }
        let look = Pond.backgroundSpec(for: 3)
        expect(spec.species == look.species && spec.pattern == look.pattern && spec.length == look.length
            && spec.seed == look.seed && spec.palettePreset == look.palettePreset && spec.baseColor == look.baseColor,
            "tanked background fish keeps its look")
        expect(spec.id != look.id, "tanked background fish gets its own id")
        expect(state.tankedFish.map(\.id) == [spec.id], "background fish lands in the tank")
        expect(state.tankedBackgroundSlots == [3], "slot 3 marked tanked")
        expect(state.visibleBackgroundSlots == [0, 1, 2, 4, 5, 6, 7, 8, 9], "visible background count drops by one")
        expect(state.tankBackground(slot: 3) == nil, "slot 3 cannot be tanked twice")
        expect(state.tankBackground(slot: 12) == nil, "slot past the count cannot be tanked")
    }

    check("pond-roster-skips-tanked-slots") {
        let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [0, 1, 2, 4], care: [:])
        let species = pond.fishSnapshots().map(\.species)
        expect(species.count == 4, "4 fish swim, got \(species.count)")
        expect(!species.contains(.minnow), "the tanked minnow in slot 3 is gone")
    }

    check("store-old-json-without-tank-fields-loads") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("koi-old-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("pond-state.json")
        let old = """
        {"version":1,"customFish":[],"caughtRare":{},"backgroundFishCount":7,"careByFishId":[],"activeSecondsSinceRare":3,"nextRareTargetSeconds":5400}
        """
        try Data(old.utf8).write(to: url)
        let loaded = PondStore(url: url).load()
        expect(loaded.backgroundFishCount == 7, "old file keeps its count, got \(loaded.backgroundFishCount)")
        expect(loaded.tankedBackgroundSlots.isEmpty, "old file has no tanked slots")
    }

    check("pond-fast-fish-stays-on-screen") {
        for speed in [9.0, 18.0] {
            let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
            let spec = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-000000000018")!, name: "Zoom", species: .koi, swimSpeed: speed)
            pond.loadRoster(custom: [spec], backgroundSlots: [], care: [:])
            var worst = 0.0
            for _ in 0..<(60 * 30) {
                pond.advance(1.0 / 30)
                guard let s = pond.fishSnapshots().first else { continue }
                worst = max(worst, -s.headY, s.headY - pond.vh)
            }
            expect(worst <= 0, "\(speed)x fish left the screen vertically by \(Int(worst)) px")
        }
    }
}
