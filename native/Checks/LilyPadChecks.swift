import Foundation
import KoiEngine
import KoiRender

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func registerLilyPads() {
    check("pads-place-at-open-spots-with-cap") {
        var state = SavedPondState.empty()
        var rng = SeededRNG(state: 7)
        for _ in 0..<20 { state.addLilyPad(screen: 0, using: &rng) }
        let pads = state.lilyPads
        expect(pads.count == SavedPondState.maxPadsPerScreen, "pads capped at 12 per screen, got \(pads.count)")
        for (i, a) in pads.enumerated() {
            expect((0.1...0.9).contains(a.x) && (0.22...0.78).contains(a.y), "pad inside the pond")
            for b in pads[(i + 1)...] { expect(hypot(a.x - b.x, a.y - b.y) >= 0.16, "pads do not overlap") }
        }
        expect(state.addLilyPad(screen: 1, using: &rng) != nil, "another screen has its own cap")
    }

    check("frogs-come-with-pads-and-never-exceed-them") {
        var state = SavedPondState.empty()
        var rng = SeededRNG(state: 11)
        for _ in 0..<12 { state.addLilyPad(screen: 0, using: &rng) }
        expect(!state.frogs.isEmpty, "some pads bring a frog")
        expect(state.frogs.count <= state.lilyPads.count, "frogs never outnumber pads")
        let padIds = Set(state.lilyPads.map(\.id))
        expect(state.frogs.allSatisfy { padIds.contains($0.padId) }, "every frog sits on a real pad")
        state.clearLilyPads()
        expect(state.lilyPads.isEmpty && state.frogs.isEmpty, "clear removes pads and their frogs")
    }

    check("pads-and-frogs-roundtrip") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("koi-pads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PondStore(url: dir.appendingPathComponent("pond-state.json"))
        var state = SavedPondState.empty()
        var rng = SeededRNG(state: 3)
        for _ in 0..<4 { state.addLilyPad(screen: 0, using: &rng) }
        store.save(state)
        let loaded = store.load()
        expect(loaded.lilyPads == state.lilyPads && loaded.frogs == state.frogs, "pads and frogs survive a restart")
    }

    check("frog-hops-dives-swims-and-climbs-back") {
        let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [], care: [:])
        let pads = [
            LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!, x: 0.3, y: 0.4, size: 5, screen: 0),
            LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000a2")!, x: 0.6, y: 0.6, size: 5, screen: 0),
        ]
        let frog = FrogSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000f1")!, padId: pads[0].id)
        pond.setLilyPads(pads, frogs: [frog])
        var seen = Set<FrogState>(), padsVisited = Set<UUID>(), swimHeads = 0
        var sittingOffPad = 0, climbedBack = false, wasSwimming = false
        for _ in 0..<(240 * 30) {
            pond.advance(1.0 / 30)
            guard let s = pond.frogSnapshots().first(where: { $0.id == frog.id }) else { expect(false, "frog vanished"); return }
            seen.insert(s.state)
            if s.state == .sitting, let pad = s.padId {
                padsVisited.insert(pad)
                if let c = pond.padCenter(pad), let r = pond.padRadiusPx(pad), hypot(c.x - s.x, c.y - s.y) > r { sittingOffPad += 1 }
                if wasSwimming { climbedBack = true }
            }
            if s.state == .swimming, pond.fishSnapshots().contains(where: { $0.id == frog.id && $0.species == .frog }) { swimHeads += 1 }
            wasSwimming = s.state == .swimming
        }
        expect(seen == [.sitting, .hopping, .swimming], "frog sits, hops and swims, saw \(seen)")
        expect(padsVisited.count == 2, "frog sat on both pads")
        expect(sittingOffPad == 0, "a sitting frog is always on its pad")
        expect(swimHeads > 0, "a swimming frog swims as a frog in the pond")
        expect(climbedBack, "frog climbs back onto a pad after a swim")
    }

    check("wild-frog-climbs-on-and-off-pads") {
        let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [11], care: [:])
        var pads: [LilyPadSpec] = []
        for (i, x) in [0.15, 0.35, 0.55, 0.75].enumerated() {
            for (j, y) in [0.3, 0.6].enumerated() {
                pads.append(LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000001\(i)\(j)")!, x: x, y: y, size: 6, screen: 0))
            }
        }
        pond.setLilyPads(pads, frogs: [])
        guard pond.frogSnapshots().count == 1 else { expect(false, "slot 11 is the wild frog"); return }
        var climbed = false, leftAgain = false
        for _ in 0..<(600 * 30) where !leftAgain {
            pond.advance(1.0 / 30)
            let s = pond.frogSnapshots()[0]
            if s.state != .swimming { climbed = true } else if climbed { leftAgain = true }
        }
        expect(climbed, "the wild frog climbed onto a pad")
        expect(leftAgain, "the wild frog dove back into the water")
        expect(!pond.frogSnapshots()[0].isPadFrog, "it is still the wild frog")
    }

    check("frog-mid-hop-lands-safely-when-target-pad-goes") {
        let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [11], care: [:])
        var pads: [LilyPadSpec] = []
        for (i, x) in [0.2, 0.4, 0.6, 0.8].enumerated() {
            for (j, y) in [0.3, 0.6].enumerated() {
                pads.append(LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000002\(i)\(j)")!, x: x, y: y, size: 6, screen: 0))
            }
        }
        pond.setLilyPads(pads, frogs: [])
        var hop: FrogSnapshot?
        for _ in 0..<(900 * 30) where hop == nil {
            pond.advance(1.0 / 30)
            hop = pond.frogSnapshots().first { $0.state == .hopping }
        }
        guard let h = hop, let origin = h.padId else { expect(false, "wild frog never hopped"); return }
        pond.setLilyPads(pads.filter { $0.id == origin }, frogs: [])
        var stuck = true
        for _ in 0..<(30 * 30) where stuck {
            pond.advance(1.0 / 30)
            stuck = pond.frogSnapshots().first?.state == .hopping
        }
        expect(!stuck, "frog stops hopping after its target pad is removed")
    }

    check("perched-frog-hit-test-at-its-sprite") {
        let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
        let named = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000e1")!, name: "Kermit", species: .frog)
        pond.loadRoster(custom: [named], backgroundSlots: [], care: [:])
        pond.setLilyPads([LilyPadSpec(x: 0.5, y: 0.5, size: 6, screen: 0)], frogs: [])
        var perched: FrogSnapshot?
        for _ in 0..<(600 * 30) where perched == nil {
            pond.advance(1.0 / 30)
            perched = pond.frogSnapshots().first { $0.state == .sitting }
        }
        guard let p = perched else { expect(false, "named frog never climbed"); return }
        expect(pond.hitTest(x: p.x, y: p.y)?.id == named.id, "clicking the sitting frog hits it")
        expect(pond.fishSnapshots().first { $0.id == named.id }.map { abs($0.headX - p.x) < 20 && abs($0.headY - p.y) < 20 } == true, "name tag follows the sitting frog")
    }

    check("pads-draw-over-the-pond") {
        let pond = Pond(width: 1200, height: 800, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [], care: [:])
        let before = pond.render(dim: nil).count
        pond.setLilyPads([LilyPadSpec(x: 0.5, y: 0.5, size: 3, screen: 0)], frogs: [])
        let ops = pond.render(dim: nil)
        let tiles = ops.filter { if case .rect = $0 { return true }; return false }.count
        let leafTiles = ops.filter { if case let .rect(_, _, _, _, _, rgb) = $0 { return (rgb >> 8) & 255 > (rgb >> 16) & 255 + 30 }; return false }.count
        expect(leafTiles > 20, "a pad adds lit green tiles, got \(leafTiles) of \(tiles)")
    }

    check("pads-shot") {
        guard let dir = ProcessInfo.processInfo.environment["KOI_SHOT"], let r = Renderer() else { return }
        func shoot(_ name: String, water: String, pad: PadStyle, frog: FrogStyle) {
            let pond = Pond(width: 900, height: 560, dpr: 2, water: Water.named(water))
            pond.loadRoster(custom: [], backgroundSlots: [0, 3, 11], care: [:])
            pond.padStyle = pad
            pond.frogStyle = frog
            let pads = [
                LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-00000000b001")!, x: 0.3, y: 0.42, size: 6.2, screen: 0),
                LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-00000000b002")!, x: 0.68, y: 0.6, size: 5.0, screen: 0),
                LilyPadSpec(id: UUID(uuidString: "00000000-0000-0000-0000-00000000b004")!, x: 0.82, y: 0.25, size: 4.6, screen: 0),
            ]
            pond.setLilyPads(pads, frogs: [FrogSpec(id: UUID(uuidString: "00000000-0000-0000-0000-00000000f001")!, padId: pads[0].id),
                                           FrogSpec(id: UUID(uuidString: "00000000-0000-0000-0000-00000000f002")!, padId: pads[1].id)])
            for _ in 0..<(3 * 60) { pond.advance(1.0 / 60) }
            let tex = r.makeTarget(width: 1800, height: 1120)
            r.draw(pond.render(dim: nil), scale: 2, into: tex).waitUntilCompleted()
            savePNG(r.read(tex), 1800, 1120, URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(water).png"))
        }
        for water in ["pond", "black", "light"] {
            for pad in PadStyle.allCases { shoot("pad-\(pad.rawValue)", water: water, pad: pad, frog: .small) }
            for frog in FrogStyle.allCases { shoot("frog-\(frog.rawValue)", water: water, pad: .lit, frog: frog) }
        }
    }
}
