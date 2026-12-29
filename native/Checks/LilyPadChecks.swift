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

    check("pads-spread-over-every-screen") {
        let laptop = 1680.0 * 1050, wide = 3440.0 * 1440
        for seed in 1...20 {
            var rng = SeededRNG(state: UInt64(seed)), state = SavedPondState.empty()
            func on(_ s: Int) -> Int { state.lilyPads.filter { $0.screen == s }.count }
            state.addLilyPad(areas: [laptop, wide], using: &rng)
            state.addLilyPad(areas: [laptop, wide], using: &rng)
            expect(on(0) == 1 && on(1) == 1, "two pads go on two screens")
            for _ in 0..<11 { state.addLilyPad(areas: [laptop, wide], using: &rng) }
            expect(on(0) >= 3 && on(1) > on(0), "the bigger screen gets more: \(on(0)) and \(on(1))")
            for _ in 0..<20 { state.addLilyPad(areas: [laptop, wide], using: &rng) }
            expect(on(0) == 12 && on(1) == 12, "both screens fill up: \(on(0)) and \(on(1))")
        }
    }

    check("crowded-pads-spread-once-then-stay") {
        let areas = [1680.0 * 1050, 3440.0 * 1440]
        var rng = SeededRNG(state: 9), state = SavedPondState.empty()
        for _ in 0..<12 { state.addLilyPad(screen: 0, using: &rng) }
        state.addLilyPad(screen: 1, using: &rng)
        func on(_ s: Int) -> [LilyPadSpec] { state.lilyPads.filter { $0.screen == s } }
        let ids = state.lilyPads.map(\.id), frogs = state.frogs
        expect(!state.spreadLilyPads(areas: [areas[0]], using: &rng), "one screen changes nothing")
        expect(state.spreadLilyPads(areas: areas, using: &rng), "a second screen spreads the pads")
        expect(on(0).count >= 3 && on(1).count > on(0).count, "both screens have pads: \(on(0).count) and \(on(1).count)")
        expect(state.lilyPads.map(\.id) == ids && state.frogs == frogs, "no pad or frog is lost")
        for s in 0...1 {
            for (i, a) in on(s).enumerated() { for b in on(s)[(i + 1)...] { expect(hypot(a.x - b.x, a.y - b.y) >= 0.16, "moved pads do not overlap") } }
        }
        for pad in on(0) { state.removeLilyPad(pad.id) }
        let kept = state
        expect(!state.spreadLilyPads(areas: areas, using: &rng) && state == kept, "a screen cleared by hand stays clear")
        expect(!state.spreadLilyPads(areas: [areas[0]], using: &rng) && state == kept, "unplugging a screen moves no pads")
        let back = try JSONDecoder().decode(SavedPondState.self, from: JSONEncoder().encode(state))
        expect(back == state && back.padScreens == 2, "it remembers after a restart")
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
            if s.state == .swimming { wasSwimming = true }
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
        guard let h = hop, let target = h.padId else { expect(false, "wild frog never hopped"); return }
        for _ in 0..<12 { pond.advance(1.0 / 30) }
        let air = pond.frogSnapshots()[0]
        pond.setLilyPads(pads.filter { $0.id != target }, frogs: [])
        let wet = pond.frogSnapshots()[0]
        expect(air.state == .hopping && wet.state == .swimming, "a frog in the air drops in the water when its target pad goes")
        expect(hypot(air.x - wet.x, air.y - wet.y) < 1, "it drops where it was, not back at the start")
    }

    check("swimming-frog-leaps-onto-a-pad-in-an-arc") {
        for (w, h) in [(1680.0, 1050.0), (3440.0, 1440.0)] {
            let pond = Pond(width: w, height: h, dpr: 1, water: .black)
            let named = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000e2")!, name: "fih", species: .frog)
            pond.loadRoster(custom: [named], backgroundSlots: [], care: [:])
            pond.setLilyPads([(0.2, 0.35), (0.5, 0.65), (0.8, 0.35)].map { LilyPadSpec(x: $0.0, y: $0.1, size: 5, screen: 0) }, frogs: [])
            var was = pond.frogSnapshots()[0], climbs = 0, snaps = 0, worst = 0.0, first = -1.0
            for i in 0..<(180 * 30) {
                pond.advance(1.0 / 30)
                let s = pond.frogSnapshots()[0]
                if was.state == .swimming, s.state != .swimming { climbs += 1; if first < 0 { first = Double(i) / 30 } }
                if was.state == .swimming, s.state == .sitting { snaps += 1 }
                if was.state != .sitting || s.state != .hopping { worst = max(worst, hypot(s.x - was.x, s.y - was.y)) }
                was = s
            }
            expect(climbs >= 4, "a swimming frog keeps coming back to pads, got \(climbs) climbs in 3 min at \(w)")
            expect(snaps == 0, "every climb is a hop, got \(snaps) snaps at \(w)")
            expect((0...45).contains(first), "the first climb comes soon, got \(first) s at \(w)")
            expect(worst < w * 0.03, "the frog never teleports, worst step \(worst) px at \(w)")
        }
    }

    check("frog-on-a-pad-is-the-swimming-frog-with-its-legs-folded") {
        for (w, h) in [(1680.0, 1050.0), (3440.0, 1440.0)] {
            let pond = Pond(width: w, height: h, dpr: 1, water: .black)
            var pink = FishSpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000e3")!, name: "pink", species: .frog)
            pink.length = 108
            pink.pattern = .solid
            pink.palettePreset = nil
            pink.baseColor = FishRGB(250, 60, 200); pink.accentColor = FishRGB(250, 60, 200); pink.spotColor = FishRGB(250, 60, 200)
            pond.loadRoster(custom: [pink], backgroundSlots: [], care: [:])
            pond.setLilyPads([(0.3, 0.4, 4.5), (0.6, 0.6, 6.5)].map { LilyPadSpec(x: $0.0, y: $0.1, size: $0.2, screen: 0) }, frogs: [])
            func body() -> (n: Int, x: Double, y: Double, reach: Double) {
                let cells = pond.render(dim: nil).compactMap { op -> (x: Double, y: Double)? in
                    guard case let .rect(x, y, cw, ch, a, rgb) = op, a > 0.5, Int(rgb >> 16 & 255) > Int(rgb >> 8 & 255) + 60 else { return nil }
                    return (x + cw / 2, y + ch / 2)
                }
                guard !cells.isEmpty else { return (0, 0, 0, 0) }
                let x = cells.map(\.x).reduce(0, +) / Double(cells.count), y = cells.map(\.y).reduce(0, +) / Double(cells.count)
                return (cells.count, x, y, cells.map { hypot($0.x - x, $0.y - y) }.max()!)
            }
            var swam = 0, sat: [Int] = [], worst = 0.0, thinnest = 9.0, offCentre = 0.0, trips = 0
            var was = pond.frogSnapshots()[0].state, last: (n: Int, x: Double, y: Double, reach: Double)?
            for _ in 0..<(90 * 30) {
                pond.advance(1.0 / 30)
                let s = pond.frogSnapshots()[0], inside = s.x > 220 && s.x < w - 220
                guard inside, s.state != .swimming || was != .swimming || swam == 0 else { last = nil; was = s.state; continue }
                let b = body()
                if s.state == .swimming { swam = max(swam, b.n) }
                if s.state == .sitting, let pad = s.padId, let c = pond.padCenter(pad), let r = pond.padRadiusPx(pad) {
                    sat.append(b.n)
                    thinnest = min(thinnest, b.reach / r)
                    offCentre = max(offCentre, hypot(b.x - c.x, b.y - c.y) / r)
                }
                if let l = last { worst = max(worst, hypot(b.x - l.x, b.y - l.y)) }
                if was == .hopping, s.state == .swimming { trips += 1 }
                last = b; was = s.state
            }
            expect(!sat.isEmpty && trips > 0, "the frog sat and went back in the water at \(w)")
            expect(Double(sat.min() ?? 0) >= 0.9 * Double(swam), "it does not shrink on a pad: \(sat.min() ?? 0) tiles sitting, \(swam) swimming at \(w)")
            expect(thinnest > 0.8, "it reaches the rim of every pad, least \(thinnest) of the radius at \(w)")
            expect(offCentre < 0.3, "it sits in the middle, off by \(offCentre) of the radius at \(w)")
            expect(worst < w * 0.03, "the drawing never jumps between states, worst \(worst) px at \(w)")
        }
    }

    check("remove-one-pad-keeps-the-rest") {
        var rng = SeededRNG(state: 5)
        var state = SavedPondState.empty()
        for _ in 0..<8 { state.addLilyPad(screen: 0, using: &rng) }
        let pads = state.lilyPads
        state.frogs = [FrogSpec(padId: pads[0].id), FrogSpec(padId: pads[1].id)]
        let pond = Pond(width: 1600, height: 1000, dpr: 1, water: .pond)
        pond.loadRoster(custom: [], backgroundSlots: [0, 1], care: [:])
        pond.setLilyPads(state.lilyPads, frogs: state.frogs)
        for _ in 0..<60 { pond.advance(1.0 / 30) }
        let fishBefore = pond.fishSnapshots().filter { $0.species == .koi }
        guard let hit = pond.padHit(x: pads[0].x * 1600, y: pads[0].y * 1000) else { expect(false, "a click on a pad finds it"); return }
        expect(hit == pads[0].id, "the click finds the right pad")
        expect(pond.padHit(x: 2, y: 2) == nil, "a click on water finds no pad")
        state.removeLilyPad(hit)
        pond.setLilyPads(state.lilyPads, frogs: state.frogs)
        expect(state.lilyPads == Array(pads[1...]), "only that pad goes")
        expect(state.frogs.count == 2 && state.frogs.allSatisfy { f in state.lilyPads.contains { $0.id == f.padId } }, "its frog moves to a pad that is left")
        let byId = Dictionary(uniqueKeysWithValues: pond.frogSnapshots().map { ($0.id, $0) })
        expect(byId[state.frogs[0].id]?.state == .swimming, "the frog on the removed pad drops in the water")
        expect(byId[state.frogs[1].id]?.state == .sitting, "the other frog stays on its pad")
        expect(pond.frogHomes().allSatisfy { h in state.lilyPads.contains { $0.id == h.padId } }, "no frog is saved on a removed pad")
        expect(pond.fishSnapshots().filter { $0.species == .koi } == fishBefore && !fishBefore.isEmpty, "the fish do not move when a pad goes")
        for pad in state.lilyPads {
            state.removeLilyPad(pad.id)
            expect(state.frogs.count <= state.lilyPads.count, "frogs never outnumber pads")
        }
        pond.setLilyPads(state.lilyPads, frogs: state.frogs)
        expect(state.frogs.isEmpty && pond.frogSnapshots().isEmpty, "the frogs leave with the last pad")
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
        func shoot(_ name: String, water: String, pad: PadStyle) {
            let pond = Pond(width: 900, height: 560, dpr: 2, water: Water.named(water))
            pond.loadRoster(custom: [], backgroundSlots: [0, 3, 11], care: [:])
            pond.padStyle = pad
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
            for pad in PadStyle.allCases { shoot("pad-\(pad.rawValue)", water: water, pad: pad) }
        }
    }
}
