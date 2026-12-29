import Foundation
import Metal
import KoiEngine
import KoiRender

func registerSpecAndStore() {
    check("spec-default-koi-profile") {
        let p = Species.koi.profile
        expect(abs(p.bodyEnd - 0.76) < 1e-9, "koi bodyEnd")
        expect(abs(p.barbelLen - 0.05) < 1e-9, "koi barbelLen")
        expect(p.hasRidge && p.hasPelvic, "koi features")
    }

    check("store-roundtrip-and-corrupt-fallback") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("koi-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("pond-state.json")
        let store = PondStore(url: url)

        var state = SavedPondState.empty()
        let fish = FishSpec.defaultKoi(name: "Mochi", seed: 42)
        state.customFish.append(fish)
        state.careByFishId[fish.id] = FishCareState(lastFedAt: 1000, hunger: 0.4, fatness: 0.25)
        store.save(state)

        let loaded = store.load()
        expect(loaded.customFish.count == 1, "loaded 1 fish")
        expect(loaded.customFish.first?.name == "Mochi", "name preserved")
        expect(abs((loaded.careByFishId[fish.id]?.fatness ?? -1) - 0.25) < 1e-9, "fatness preserved")

        // Corrupt JSON must not crash and must write a .bak file
        try Data("{not valid json".utf8).write(to: url)
        let recovered = store.load()
        expect(recovered.customFish.isEmpty, "recovered empty state")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        expect(files.contains { $0.hasSuffix(".bak") }, "backup written on corrupt json")
    }

    check("store-multi-screen-unique-distribution") {
        let specs = (0..<5).map { FishSpec.defaultKoi(name: "F\($0)", seed: Double($0)) }
        let buckets = PondStore.distribute(specs, across: 2)
        expect(buckets.count == 2, "two screens")
        let allIds = buckets.flatMap { $0.map(\.id) }
        expect(Set(allIds).count == 5 && allIds.count == 5, "every named fish unique across screens")
    }

    check("species-and-fatness-geometry") {
        let koi = Species.koi.profile
        for s in [0.05, 0.2, 0.4, 0.65] {
            expect(abs(halfW(s) - halfW(s, profile: koi, widthScale: 1, fatness: 0)) < 1e-12, "legacy koi parity at s=\(s)")
        }
        let slimMid = halfW(0.35, profile: koi, widthScale: 1, fatness: 0)
        let fatMid = halfW(0.35, profile: koi, widthScale: 1, fatness: 1.0)
        expect(fatMid > slimMid * 1.35, "fat koi widens midsection")
        let fantailW = halfW(0.3, profile: Species.fantail.profile, widthScale: 1, fatness: 0)
        let loachW = halfW(0.3, profile: Species.loach.profile, widthScale: 1, fatness: 0)
        expect(fantailW > loachW * 2.0, "fantail wider than loach")
        var hCat = Hit(), hMin = Hit()
        let catHit = classify(0, 0, 0, Fins(flare: 1, profile: Species.catfish.profile, finStyle: .standard, widthScale: 1, fatness: 0), 0.09, 0.042 + 0.09 * 0.75, profile: Species.catfish.profile, widthScale: 1, fatness: 0, tailFlare: 1, hasBarbels: true, &hCat)
        let minHit = classify(0, 0, 0, Fins(flare: 1, profile: Species.minnow.profile, finStyle: .short, widthScale: 1, fatness: 0), 0.02, 0.042 + 0.02 * 0.75, profile: Species.minnow.profile, widthScale: 1, fatness: 0, tailFlare: 1, hasBarbels: false, &hMin)
        expect(catHit && hCat.kind == 5, "catfish long barbel hit")
        expect(!minHit, "minnow has no barbels")
    }

    check("pattern-styles-skin") {
        let marks = markings("sanke", 13)
        expect(skin(seed: 13, marks: marks, pattern: .solid, 0.35, 0.0, 0.2) == 1, "solid body")
        let bandA = skin(seed: 13, marks: marks, pattern: .striped, 0.20, 0.0, 0.2)
        let bandB = skin(seed: 13, marks: marks, pattern: .striped, 0.27, 0.0, 0.2)
        expect(bandA != bandB, "striped alternates along spine")
    }

    check("gpu-parity-all-species-and-fatness") {
        guard let renderer = Renderer() else { expect(false, "metal renderer"); return }
        let gpu = GPUPond(renderer: renderer)
        let pond = Pond(width: 640, height: 400, dpr: 1, water: .pond, most: 6)
        let specs: [FishSpec] = [
            FishSpec.preset(.koi, pattern: .kohaku, seed: 11),
            FishSpec.preset(.minnow, pattern: .solid, seed: 22),
            FishSpec.preset(.fantail, pattern: .calico, seed: 33),
            FishSpec.preset(.loach, pattern: .striped, seed: 44),
            FishSpec.preset(.catfish, pattern: .sanke, seed: 55),
        ]
        pond.loadRoster(custom: specs, backgroundSlots: [], care: [specs[0].id: FishCareState(lastFedAt: 0, hunger: 0, fatness: 0.9)])
        pond.advance(0.1)
        _ = pond.render(dim: nil)
        let target = renderer.makeTarget(width: 640, height: 400)
        let cb = renderer.makeCommandBuffer()
        gpu.encode(pond, dim: nil, into: target, commandBuffer: cb)
        cb.commit(); cb.waitUntilCompleted()
        let cells = gpu.readCells()
        var mismatched = 0
        for i in 0..<pond.cellCount {
            let cpu = pond.cpuCell(i)
            let g = cells[i]
            if abs(cpu.tileA - g.tile.w) > 0.06 { mismatched += 1 }
        }
        expect(mismatched < max(5, pond.cellCount / 500), "GPU/CPU parity across 5 species + fatness (mismatched=\(mismatched))")
    }

    check("gpu-parity-translucent-shimmer-and-64-cap") {
        guard let renderer = Renderer() else { expect(false, "metal renderer"); return }
        let gpu = GPUPond(renderer: renderer)
        let pond = Pond(width: 800, height: 600, dpr: 1, water: .pond, most: 14)
        var ghost = RareCatalog.def(id: "ink-ghost")!.baseSpec
        ghost.inPond = true
        var specs = [ghost]
        for i in 0..<40 {
            specs.append(FishSpec.preset(.minnow, pattern: .solid, seed: Double(100 + i)))
        }
        pond.loadRoster(custom: specs, backgroundSlots: [], care: [:])
        pond.advance(0.1)
        let frame = pond.gpuFrame(dim: nil)
        expect(frame.nFish == 41, "gpuFrame packs more than 32 fish (got \(frame.nFish))")
        _ = pond.render(dim: nil)
        let target = renderer.makeTarget(width: 800, height: 600)
        let cb = renderer.makeCommandBuffer()
        gpu.encode(pond, dim: nil, into: target, commandBuffer: cb)
        cb.commit(); cb.waitUntilCompleted()
        let cells = gpu.readCells()
        var mismatched = 0
        for i in 0..<pond.cellCount {
            let cpu = pond.cpuCell(i)
            let g = cells[i]
            if abs(cpu.tileA - g.tile.w) > 0.06 || abs(cpu.shade - g.shade) > 0.06 { mismatched += 1 }
        }
        expect(mismatched < max(10, pond.cellCount / 400), "GPU/CPU parity with 41 fish + translucent/shimmer (mismatched=\(mismatched))")
    }

    check("hunger-and-overfeeding-fatness") {
        let pond = Pond(width: 800, height: 600, dpr: 1, water: .pond, most: 4)
        let named = FishSpec.defaultKoi(name: "Nori", seed: 7)
        let start: TimeInterval = 1_700_000_000
        pond.loadRoster(custom: [named], backgroundSlots: [0], care: [named.id: FishCareState(lastFedAt: start, hunger: 0.0, fatness: 0.0)])

        pond.applyWallClock(now: start + 12 * 3600)
        let s12 = pond.fishSnapshots().first { $0.id == named.id }!
        expect(s12.hunger >= 0.65 && s12.hunger <= 0.85, "hungry at 12h: \(s12.hunger)")

        pond.applyWallClock(now: start - 500)
        let sNeg = pond.fishSnapshots().first { $0.id == named.id }!
        expect(!sNeg.hunger.isNaN && sNeg.hunger >= 0 && sNeg.hunger <= 1, "clamped on negative dt")

        pond.loadRoster(custom: [named], backgroundSlots: [], care: [named.id: FishCareState(lastFedAt: start, hunger: 0.0, fatness: 0.0)])
        for _ in 0..<6 { pond.recordNamedMeal(id: named.id, now: start) }
        let sFat = pond.fishSnapshots().first { $0.id == named.id }!
        expect(sFat.fatness >= 0.6, "overfeeding increases fatness: \(sFat.fatness)")

        pond.applyWallClock(now: start + 18 * 3600)
        let sSlim = pond.fishSnapshots().first { $0.id == named.id }!
        expect(sSlim.fatness < 0.15, "fatness slims down over 18h: \(sSlim.fatness)")
    }

    check("pond-hit-test-named-fish") {
        let pond = Pond(width: 800, height: 600, dpr: 1, water: .pond, most: 4)
        let named = FishSpec.defaultKoi(name: "Yuzu", seed: 19)
        pond.loadRoster(custom: [named], backgroundSlots: [], care: [:])
        let snap = pond.fishSnapshots().first { $0.id == named.id }!
        let hit = pond.hitTest(x: snap.centerX, y: snap.centerY)
        expect(hit?.id == named.id, "hitTest finds fish at center")
        let miss = pond.hitTest(x: -500, y: -500)
        expect(miss == nil, "hitTest returns nil far away")
    }

    check("rare-catalog-25-unique") {
        expect(RareCatalog.all.count == 25, "exactly 25 rare fish")
        expect(Set(RareCatalog.all.map(\.id)).count == 25, "all rare IDs unique")
        for def in RareCatalog.all {
            expect(def.baseSpec.rareId == def.id, "rareId matches def id")
            expect(def.baseSpec.length >= 45 && def.baseSpec.length <= 270, "valid length for \(def.id)")
        }
    }

    check("rare-catch-and-no-duplicate") {
        let pond = Pond(width: 800, height: 600, dpr: 1, water: .pond, most: 4)
        var state = SavedPondState.empty()
        let def = RareCatalog.all[0]
        pond.spawnRareVisitor(def)
        let visitor = pond.fishSnapshots().first { $0.isRareVisitor }
        expect(visitor != nil, "rare visitor spawned")
        let caught = pond.catchRareVisitor(id: visitor!.id, state: &state)
        expect(caught != nil && state.caughtRare[def.id] != nil, "rare caught and recorded")
        expect(state.customFish.filter { $0.rareId == def.id }.count == 1, "exactly one trophy")
        let dupAdded = state.addCustomFish(def.baseSpec)
        expect(!dupAdded, "cannot spawn duplicate rare fish")
    }

    check("color-harmony-and-full-randomizer") {
        func hsl(_ c: FishRGB) -> (h: Double, s: Double, l: Double) {
            let r = c.r / 255.0, g = c.g / 255.0, b = c.b / 255.0
            let hi = max(r, max(g, b)), lo = min(r, min(g, b))
            let l = (hi + lo) * 0.5
            let d = hi - lo
            if d < 1e-6 { return (0, 0, l) }
            let s = d / (1.0 - abs(2.0 * l - 1.0))
            var h = 0.0
            if hi == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6.0) }
            else if hi == g { h = (b - r) / d + 2.0 }
            else { h = (r - g) / d + 4.0 }
            h *= 60.0
            if h < 0 { h += 360.0 }
            return (h, s, l)
        }

        var distinctBases = Set<String>()
        for water in Water.all {
            for _ in 0..<80 {
                let pal = FishColorHarmony.random(for: water)
                let b = hsl(pal.base), a = hsl(pal.accent), sp = hsl(pal.spot)
                expect(b.s <= 0.78 && a.s <= 0.78 && sp.s <= 0.60, "no harsh neon saturation: b=\(b.s) a=\(a.s) sp=\(sp.s)")
                expect(abs(b.l - a.l) >= 0.22, "base/accent lightness contrast >= 0.22: b=\(b.l) a=\(a.l)")
                expect(sp.l <= 0.30, "spot stays grounded dark: \(sp.l)")
                if water.dark {
                    expect(max(b.l, a.l) >= 0.55, "readable on dark water")
                } else {
                    expect(min(b.l, a.l) <= 0.68, "readable on light paper")
                }
                distinctBases.insert("\(Int(pal.base.r)),\(Int(pal.base.g)),\(Int(pal.base.b))")
            }
        }
        expect(distinctBases.count >= 25, "generates varied palettes")

        var seenSpecies = Set<Species>()
        var seenPatterns = Set<PatternStyle>()
        let keepId = UUID()
        for _ in 0..<120 {
            let f = FishSpec.randomized(keepingId: keepId, name: "Mochi", water: .pond)
            expect(f.id == keepId, "preserves id")
            expect(f.name == "Mochi", "preserves name")
            expect(f.rareId == nil, "never produces rare trophy")
            expect(f.length >= 48 && f.length <= 260, "length in designer bounds")
            expect(f.widthScale >= 0.65 && f.widthScale <= 1.65, "widthScale in designer bounds")
            expect(f.tailFlare >= 0.65 && f.tailFlare <= 1.80, "tailFlare in designer bounds")
            expect(f.swimSpeed >= 0.50 && f.swimSpeed <= 1.80, "swimSpeed in designer bounds")
            expect(f.baseColor != nil && f.accentColor != nil && f.spotColor != nil, "has custom harmonious colors")
            seenSpecies.insert(f.species)
            seenPatterns.insert(f.pattern)
        }
        expect(seenSpecies.count == Species.allCases.count, "covers all 10 species")
        expect(seenPatterns.count == PatternStyle.allCases.count, "covers all 6 patterns")
    }

    check("pond-creatures-gpu-parity-and-reactivity") {
        guard let renderer = Renderer() else { expect(false, "metal renderer"); return }
        let gpu = GPUPond(renderer: renderer)
        let pond = Pond(width: 640, height: 400, dpr: 1, water: .pond, most: 8)
        let creatures: [FishSpec] = [
            FishSpec.preset(.turtle, pattern: .striped, seed: 301),
            FishSpec.preset(.ray, pattern: .sanke, seed: 302),
            FishSpec.preset(.axolotl, pattern: .tancho, seed: 303),
            FishSpec.preset(.crayfish, pattern: .striped, seed: 304),
            FishSpec.preset(.frog, pattern: .calico, seed: 305),
        ]
        pond.loadRoster(custom: creatures, backgroundSlots: [], care: [:])
        pond.advance(0.1)
        // Trigger reactive response right next to the crayfish & frog
        let snap = pond.fishSnapshots().first { $0.species == .crayfish }!
        expect(pond.feed(snap.headX + 10, snap.headY + 10), "feed succeeds")
        pond.advance(0.05)

        _ = pond.render(dim: nil)
        let target = renderer.makeTarget(width: 640, height: 400)
        let cb = renderer.makeCommandBuffer()
        gpu.encode(pond, dim: nil, into: target, commandBuffer: cb)
        cb.commit(); cb.waitUntilCompleted()
        let cells = gpu.readCells()
        var mismatched = 0
        for i in 0..<pond.cellCount {
            let cpu = pond.cpuCell(i)
            let g = cells[i]
            if abs(cpu.tileA - g.tile.w) > 0.06 { mismatched += 1 }
        }
        expect(mismatched < max(6, pond.cellCount / 400), "GPU/CPU parity across 5 new creatures (mismatched=\(mismatched))")

        // Verify frog hops (bursts forward, then floats slowly between hops)
        let hopPond = Pond(width: 800, height: 600, dpr: 1, water: .pond, most: 4)
        hopPond.loadRoster(custom: [FishSpec.preset(.frog, pattern: .calico, seed: 77)], backgroundSlots: [], care: [:])
        var minStep = Double.infinity, maxStep = 0.0
        var prev = hopPond.fishSnapshots()[0]
        for _ in 0..<120 {
            hopPond.advance(1.0 / 30.0)
            let cur = hopPond.fishSnapshots()[0]
            let d = hypot(cur.headX - prev.headX, cur.headY - prev.headY)
            if d < 50 { minStep = min(minStep, d); maxStep = max(maxStep, d) }
            prev = cur
        }
        expect(maxStep > minStep * 4.0, "frog has clear hop burst vs float (min=\(minStep) max=\(maxStep))")
    }

    check("name-tag-side-bounds-clear-body") {
        let pond = Pond(width: 900, height: 600, dpr: 1, water: .pond, most: 4)
        var koi = FishSpec.defaultKoi(name: "Kiku", seed: 101)
        koi.finStyle = .flowing
        pond.loadRoster(custom: [koi], backgroundSlots: [], care: [koi.id: FishCareState(lastFedAt: 0, hunger: 0, fatness: 0.7)])
        for _ in 0..<24 {
            pond.advance(0.15)
            guard let snap = pond.fishSnapshots().first(where: { $0.id == koi.id }) else { continue }
            expect(snap.sideMinX < snap.centerX && snap.sideMaxX > snap.centerX, "side bounds bracket centerX")
            let rightTag = pond.hitTest(x: snap.sideMaxX + 12.0, y: snap.centerY, radiusPad: 0)
            let leftTag = pond.hitTest(x: snap.sideMinX - 12.0, y: snap.centerY, radiusPad: 0)
            expect(rightTag?.id != koi.id, "right side tag clears fish body")
            expect(leftTag?.id != koi.id, "left side tag clears fish body")
        }
    }
}
