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

    check("crossing-or-reloading-does-not-double-hunger") {
        let start = 1_000_000.0, sixHours = 6.0 * 3600
        let named = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000d1")!, name: "Mochi")
        let care = [named.id: FishCareState(lastFedAt: start, hunger: 0, fatness: 0)]
        let a = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        a.loadRoster(custom: [named], backgroundSlots: [], care: care)
        a.applyWallClock(now: start + sixHours)
        let h0 = a.careByFishId()[named.id]?.hunger ?? -1
        a.loadRoster(custom: [named], backgroundSlots: [], care: a.careByFishId())
        a.applyWallClock(now: start + sixHours + 1)
        let hReload = a.careByFishId()[named.id]?.hunger ?? -1
        expect(abs(hReload - h0) < 0.01, "reload keeps hunger \(h0), got \(hReload)")
        let b = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        b.loadRoster(custom: [], backgroundSlots: [], care: [:])
        b.applyWallClock(now: start + sixHours + 1)
        b.arrive(Departure(spec: named, care: a.careByFishId()[named.id], isCustom: true, movingRight: true, ny: 0.5, angle: 0))
        b.applyWallClock(now: start + sixHours + 2)
        let hCross = b.careByFishId()[named.id]?.hunger ?? -1
        expect(abs(hCross - h0) < 0.01, "crossing keeps hunger \(h0), got \(hCross)")
    }

    check("wild-fish-stay-on-their-screen") {
        let pond = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [0, 1, 2, 3], care: [:])
        var asked = 0
        pond.onDepart = { _ in asked += 1; return true }
        for _ in 0..<(120 * 30) { pond.advance(1.0 / 30) }
        expect(asked == 0, "wild fish asked to leave \(asked) times")
        expect(pond.fishSnapshots().count == 4, "all 4 wild fish still here")
        expect(Pond.backgroundSpec(for: 2).id == Pond.backgroundSpec(for: 2).id, "a wild slot has a stable id")
    }

    check("fish-only-departs-the-way-it-swims") {
        let spec = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c7")!, name: "Lefty", swimSpeed: 1.6)
        let pond = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [], care: [:])
        var wrong = 0, asked = 0
        pond.onDepart = { d in
            asked += 1
            if (jcos(d.angle) > 0) != d.movingRight { wrong += 1 }
            return false
        }
        pond.arrive(Departure(spec: spec, care: nil, isCustom: true, movingRight: true, ny: 0.5, angle: 0))
        for _ in 0..<(120 * 30) { pond.advance(1.0 / 30) }
        expect(asked > 0, "the pond asked for a neighbour")
        expect(wrong == 0, "asked \(wrong) times to leave against the swim direction")
    }

    check("naming-a-fish-that-swam-to-the-next-screen-keeps-its-name") {
        let spec = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c9")!, name: "Rover", swimSpeed: 1.6)
        var state = SavedPondState.empty()
        state.addCustomFish(spec)
        state.careByFishId[spec.id] = FishCareState(lastFedAt: 1000, hunger: 0.4, fatness: 0.2)
        let left = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        let right = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        for p in [left, right] { p.loadRoster(custom: [], backgroundSlots: [], care: [:]) }
        var gone = false
        left.onDepart = { d in gone = true; right.arrive(d); return true }
        left.arrive(Departure(spec: spec, care: state.careByFishId[spec.id], isCustom: true, movingRight: true, ny: 0.5, angle: 0))
        for _ in 0..<(120 * 30) where !gone { left.advance(1.0 / 30) }
        expect(gone && left.fishSnapshots().isEmpty, "the fish left the clicked screen while the name was typed")
        state.nameFish(spec.id, "Bubbles", clickedIn: left, ponds: [left, right])
        expect(state.customFish.first?.name == "Bubbles", "the typed name is saved, got \(state.customFish.first?.name ?? "nil")")
        expect(state.careByFishId[spec.id]?.hunger == 0.4, "its care is kept")
        expect(right.fishSnapshots().first?.name == "Bubbles", "the fish shows the new name where it swims now")
        state.nameFish(spec.id, nil, clickedIn: right, ponds: [left, right])
        expect(state.customFish.first?.name == nil && state.careByFishId[spec.id] == nil, "an empty name still clears name and care")
    }

    check("naming-a-wild-fish-on-screen-saves-it") {
        let pond = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [0], care: [:])
        var state = SavedPondState.empty()
        let id = pond.fishSnapshots()[0].id
        state.nameFish(id, "  Pip ", clickedIn: pond, ponds: [pond])
        expect(state.customFish.map(\.id) == [id] && state.customFish.first?.name == "Pip", "the wild fish is saved under its name")
        state.nameFish(UUID(), "Ghost", clickedIn: pond, ponds: [pond])
        expect(state.customFish.count == 1 && state.careByFishId.isEmpty, "a wild fish that is gone adds nothing")
    }

    check("pond-fish-crosses-to-neighbor-screen") {
        let spec = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c5")!, name: "Rover", swimSpeed: 1.6)
        let left = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        let right = Pond(width: 1600, height: 900, dpr: 1, water: .pond)
        left.loadRoster(custom: [], backgroundSlots: [], care: [:])
        right.loadRoster(custom: [], backgroundSlots: [], care: [:])
        var handed: Departure?
        left.onDepart = { d in
            guard d.movingRight else { return false }
            handed = d
            right.arrive(d)
            return true
        }
        left.arrive(Departure(spec: spec, care: nil, isCustom: true, movingRight: true, ny: 0.5, angle: 0))
        expect(left.fishSnapshots().first.map { $0.headX < 5 } == true, "arrival puts the head on the entry edge")
        for _ in 0..<(120 * 30) where handed == nil { left.advance(1.0 / 30) }
        expect(handed?.spec.id == spec.id, "fish left the left screen through its right edge")
        expect(left.fishSnapshots().isEmpty, "fish is gone from the left screen")
        expect(right.fishSnapshots().map(\.id) == [spec.id], "fish now swims on the right screen")
        expect(right.fishSnapshots().first.map { $0.headX < 5 } == true, "fish enters at the right screen's left edge")
    }

    check("pond-fish-wraps-when-no-neighbor-takes-it") {
        let spec = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c6")!, name: "Homebody", swimSpeed: 1.6)
        let pond = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        pond.loadRoster(custom: [spec], backgroundSlots: [], care: [:])
        var asked = 0
        pond.onDepart = { _ in asked += 1; return false }
        for _ in 0..<(120 * 30) { pond.advance(1.0 / 30) }
        expect(asked > 0, "the pond asked for a neighbour")
        expect(pond.fishSnapshots().map(\.id) == [spec.id], "refused fish stays and wraps")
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
