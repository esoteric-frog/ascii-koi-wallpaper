import Foundation

public struct LilyPadSpec: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// Centre as a fraction of the screen, so a pad keeps its place on any screen size.
    public var x: Double
    public var y: Double
    /// Radius in cells.
    public var size: Double
    public var screen: Int

    public init(id: UUID = UUID(), x: Double, y: Double, size: Double, screen: Int) {
        self.id = id; self.x = x; self.y = y; self.size = size; self.screen = screen
    }
}

public struct FrogSpec: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var padId: UUID

    public init(id: UUID = UUID(), padId: UUID) {
        self.id = id; self.padId = padId
    }
}

public enum FrogState: String, Sendable { case sitting, hopping, swimming }

public enum PadStyle: String, CaseIterable, Sendable { case lit, glyphs, bloom, ripple }

public struct FrogSnapshot: Equatable, Sendable {
    public let id: UUID
    public let state: FrogState
    public let padId: UUID?
    public let isPadFrog: Bool
    public let x: Double
    public let y: Double
}

struct PadCellKey: Equatable {
    let pads: [LilyPadSpec]
    let vw: Double, vh: Double, cw: Double
    let style: PadStyle
}

/// A frog out of the water: sitting on `padId`, or in the air when `from` is set.
/// A leap back into the water has no `padId`; it ends at `dive`.
struct Perch {
    var padId: UUID?
    var heading: Double
    var until = 0.0
    var from: (x: Double, y: Double)?
    var dive = (x: 0.0, y: 0.0)
    var hopStart = 0.0
    var fromPad: UUID?
    var fromScale = 1.0
}

let HOP_TIME = 0.9
let FROG_LENGTH = 108.0
/// The middle of a sitting frog, and so half its length, as a fraction of its swimming length.
let FROG_MIDDLE = 0.31

func stableSeed(_ id: UUID) -> Double {
    withUnsafeBytes(of: id.uuid) { b in Double(b.reduce(0) { ($0 &* 31 &+ Int($1)) % 1_000_003 }) }
}

extension SavedPondState {
    public static let maxPadsPerScreen = 12

    /// Drops a pad at a random open spot on `screen`; each new pad has an even chance to bring a frog.
    @discardableResult
    public mutating func addLilyPad<R: RandomNumberGenerator>(screen: Int, using rng: inout R) -> LilyPadSpec? {
        guard let spot = openSpot(on: screen, using: &rng) else { return nil }
        let pad = LilyPadSpec(x: spot.x, y: spot.y, size: Double.random(in: 4.5...6.5, using: &rng), screen: screen)
        lilyPads.append(pad)
        if frogs.count < lilyPads.count, Double.random(in: 0..<1, using: &rng) < 0.5 {
            frogs.append(FrogSpec(padId: pad.id))
        }
        return pad
    }

    private func openSpot<R: RandomNumberGenerator>(on screen: Int, using rng: inout R) -> (x: Double, y: Double)? {
        let mine = lilyPads.filter { $0.screen == screen }
        guard mine.count < Self.maxPadsPerScreen else { return nil }
        for _ in 0..<80 {
            let x = Double.random(in: 0.1...0.9, using: &rng)
            let y = Double.random(in: 0.22...0.78, using: &rng)
            if mine.allSatisfy({ hypot($0.x - x, $0.y - y) >= 0.16 }) { return (x, y) }
        }
        return nil
    }

    /// The screen for the next pad: an empty one first, then the one with the most water for each pad.
    private static func roomiest(_ counts: [Int], _ areas: [Double]) -> Int? {
        areas.indices.filter { counts[$0] < maxPadsPerScreen }
            .max { a, b in
                if (counts[a] == 0) != (counts[b] == 0) { return counts[b] == 0 }
                return areas[a] / Double(counts[a] + 1) < areas[b] / Double(counts[b] + 1)
            }
    }

    private func padCounts(_ screens: Int) -> [Int] { (0..<screens).map { s in lilyPads.filter { $0.screen == s }.count } }

    /// Drops a pad on the screen with the most room; `areas` holds the size of each screen.
    @discardableResult
    public mutating func addLilyPad<R: RandomNumberGenerator>(areas: [Double], using rng: inout R) -> LilyPadSpec? {
        Self.roomiest(padCounts(areas.count), areas).flatMap { addLilyPad(screen: $0, using: &rng) }
    }

    /// Spreads the pads over the screens the first time there are this many. After that a pad stays on its screen,
    /// so a screen that was cleared by hand stays clear. Returns true when the state changed.
    public mutating func spreadLilyPads<R: RandomNumberGenerator>(areas: [Double], using rng: inout R) -> Bool {
        guard areas.count > padScreens else { return false }
        padScreens = areas.count
        var want = areas.map { _ in 0 }
        for _ in lilyPads { if let s = Self.roomiest(want, areas) { want[s] += 1 } }
        for i in lilyPads.indices.reversed() {
            let have = padCounts(areas.count), from = lilyPads[i].screen
            guard from >= areas.count || have[from] > want[from],
                  let to = areas.indices.first(where: { have[$0] < want[$0] }),
                  let spot = openSpot(on: to, using: &rng) else { continue }
            lilyPads[i].screen = to; lilyPads[i].x = spot.x; lilyPads[i].y = spot.y
        }
        return true
    }

    /// Takes one pad away. Its frogs move to the nearest pad left on that screen, or leave with the last pad.
    public mutating func removeLilyPad(_ id: UUID) {
        guard let gone = lilyPads.first(where: { $0.id == id }) else { return }
        lilyPads.removeAll { $0.id == id }
        let next = lilyPads.filter { $0.screen == gone.screen }
            .min { hypot($0.x - gone.x, $0.y - gone.y) < hypot($1.x - gone.x, $1.y - gone.y) }
        frogs = frogs.compactMap { f in f.padId != id ? f : next.map { FrogSpec(id: f.id, padId: $0.id) } }
        if frogs.count > lilyPads.count { frogs.removeLast(frogs.count - lilyPads.count) }
    }

    public mutating func clearLilyPads() {
        lilyPads.removeAll()
        frogs.removeAll()
    }
}

extension Pond {
    /// Shows these pads and pad frogs. Frogs already in the pond keep their place; one whose pad is gone drops into the water.
    public func setLilyPads(_ newPads: [LilyPadSpec], frogs specs: [FrogSpec]) {
        let ids = Set(newPads.map(\.id))
        let homes = specs.filter { ids.contains($0.padId) }
        fish.removeAll { f in f.isPadFrog && !homes.contains { $0.id == f.id } }
        for f in fish { if let pad = f.perch?.padId, !ids.contains(pad) { enterWater(f) } }
        pads = newPads
        for spec in homes {
            if let f = fish.first(where: { $0.isPadFrog && $0.id == spec.id }) {
                if f.lastPad.map(ids.contains) != true { f.lastPad = spec.padId }
                continue
            }
            var look = FishSpec.preset(.frog, pattern: .calico, seed: stableSeed(spec.id))
            look.id = spec.id
            look.length = FROG_LENGTH
            look.palettePreset = nil
            look.baseColor = FishRGB(122, 156, 98)
            look.accentColor = FishRGB(82, 114, 68)
            look.spotColor = FishRGB(38, 52, 32)
            let f = Fish(spec: look, index: fish.count, care: nil)
            f.isCustom = true
            f.isPadFrog = true
            f.seen = 1
            f.depth = 0.9
            f.rise = 1
            sit(f, on: spec.padId, heading: h2(f.seed, 7) * Double.pi * 2)
            stepPose(f, 1)
            fish.append(f)
        }
    }

    /// The pad under a point, the top one first.
    public func padHit(x: Double, y: Double) -> UUID? {
        pads.last { hypot($0.x * vw - x, $0.y * vh - y) <= padRadius($0) }?.id
    }

    public func frogSnapshots() -> [FrogSnapshot] {
        fish.filter { $0.spec.species == .frog }.map { f in
            let p = frogPoint(f)
            let state: FrogState = f.perch == nil ? .swimming : (f.perch?.from != nil ? .hopping : .sitting)
            return FrogSnapshot(id: f.id, state: state, padId: f.perch?.padId ?? f.lastPad, isPadFrog: f.isPadFrog, x: p.x, y: p.y)
        }
    }

    public func frogHomes() -> [FrogSpec] {
        fish.compactMap { f in
            guard f.isPadFrog, let pad = f.perch?.padId ?? f.lastPad else { return nil }
            return FrogSpec(id: f.id, padId: pad)
        }
    }

    public func padCenter(_ id: UUID) -> (x: Double, y: Double)? {
        pads.first(where: { $0.id == id }).map { ($0.x * vw, $0.y * vh) }
    }

    public func padRadiusPx(_ id: UUID) -> Double? { pads.first(where: { $0.id == id }).map(padRadius) }

    /// Never smaller than a sitting frog, so a frog keeps its swimming size on every pad.
    func padRadius(_ p: LilyPadSpec) -> Double { max(p.size * cw, FROG_LENGTH * K * FROG_MIDDLE * 1.2) }

    /// How much a frog spreads to fill `padId`: 1 or more, never smaller than when it swims.
    private func padFit(_ f: Fish, _ padId: UUID?) -> Double {
        guard let pad = pads.first(where: { $0.id == padId }) else { return 1 }
        return max(1, padRadius(pad) * 0.86 / (f.L0 * K * FROG_MIDDLE))
    }

    /// Where the snout goes, so that the middle of the frog is on the middle of the pad.
    private func landing(_ f: Fish, _ p: Perch) -> (x: Double, y: Double) {
        guard let id = p.padId, let c = padCenter(id) else { return p.dive }
        let d = f.L0 * K * padFit(f, id) * FROG_MIDDLE
        return (c.x + jcos(p.heading) * d, c.y + jsin(p.heading) * d)
    }

    private func hopProgress(_ p: Perch) -> Double { clamp((t - p.hopStart) / HOP_TIME, 0, 1) }

    func frogPoint(_ f: Fish) -> (x: Double, y: Double) {
        guard let p = f.perch else { return (headX(f), headY(f)) }
        let dest = landing(f, p)
        guard let from = p.from else { return dest }
        let u = hopProgress(p)
        return (lerp(from.x, dest.x, u), lerp(from.y, dest.y, u))
    }

    /// The one frog drawing in its states: `tuck` folds the legs, `scale` fits the pad, `lift` is the height of a hop.
    func frogPose(_ f: Fish) -> (tuck: Double, scale: Double, lift: Double) {
        guard let p = f.perch else { return (0, 1, 0) }
        let fit = padFit(f, p.padId)
        guard p.from != nil else { return (1, fit, 0) }
        let u = hopProgress(p), lift = jsin(u * Double.pi)
        return (max(weight(p, on: p.fromPad), weight(p, on: p.padId)), lerp(p.fromScale, fit, u) * (1 + 0.1 * lift), lift)
    }

    /// How much a frog rests on a pad: 1 sitting, 0 in the air, with a push at take-off and at landing.
    private func weight(_ p: Perch, on padId: UUID?) -> Double {
        guard let padId else { return 0 }
        if p.from == nil { return p.padId == padId ? 1 : 0 }
        let u = hopProgress(p)
        return max(p.fromPad == padId ? 1 - sstep(0, 0.25, u) : 0, p.padId == padId ? sstep(0.6, 1, u) : 0)
    }

    private func turnTo(_ to: Double, from: Double) -> Double { atan2(jsin(to - from), jcos(to - from)) }

    /// Turns a frog that is out of the water to its heading and straightens its back, a little each step.
    private func stepPose(_ f: Fish, _ dt: Double) {
        guard let p = f.perch else { return }
        let ease = min(1, dt * 9)
        f.a += turnTo(p.heading, from: f.a) * ease
        f.rise += (1 - f.rise) * ease
        f.kick *= exp(-3.5 * dt)
        f.turn = 0
        for j in 1..<N {
            let px = Double(f.nodes[j * 2 - 2]), py = Double(f.nodes[j * 2 - 1])
            var d = atan2(Double(f.nodes[j * 2 + 1]) - py, Double(f.nodes[j * 2]) - px)
            d += turnTo(f.a + Double.pi, from: d) * ease
            f.nodes[j * 2] = Float(px + jcos(d) * f.seg)
            f.nodes[j * 2 + 1] = Float(py + jsin(d) * f.seg)
        }
    }

    /// Frogs in the water swim to the nearest free pad and leap on; frogs on pads hop to another pad or leap back in.
    func stepPerches(_ dt: Double) {
        for f in fish where f.spec.species == .frog && (f.perch != nil || !pads.isEmpty) {
            let at = frogPoint(f)
            func far(_ p: LilyPadSpec) -> Double { hypot(p.x * vw - at.x, p.y * vh - at.y) }
            if let p = f.perch {
                stepPose(f, dt)
                if p.from != nil {
                    placeHead(f, at.x, at.y)
                    if t - p.hopStart >= HOP_TIME {
                        if let pad = p.padId {
                            sit(f, on: pad, heading: p.heading)
                            splash(at: padCenter(pad) ?? at, small: true)
                        } else {
                            enterWater(f)
                        }
                    }
                } else if t >= p.until {
                    let near = freePads().filter { far($0) < 0.45 * max(vw, vh) }
                    if !near.isEmpty, h2(f.seed, jsRound(t * 10)) < 0.5 {
                        leap(f, to: near[Int(h2(f.seed, jsRound(t * 7)) * Double(near.count)) % near.count])
                    } else {
                        dive(f)
                    }
                }
                continue
            }
            guard f.seen > 0.05, t > f.perchCooldown, f.meal == nil, let pad = freePads().min(by: { far($0) < far($1) }) else { continue }
            let facing = abs(turnTo(atan2(pad.y * vh - at.y, pad.x * vw - at.x), from: f.a)) < 1.4
            if facing, (0.9...2.4).contains(far(pad) / padRadius(pad)) {
                splash(at: at, small: false)
                leap(f, to: pad)
            } else {
                f.seekX = pad.x * vw; f.seekY = pad.y * vh; f.seekFrom = t; f.seekUntil = t + 1
            }
        }
    }

    private func freePads() -> [LilyPadSpec] {
        let taken = Set(fish.compactMap { $0.perch?.padId })
        return pads.filter { !taken.contains($0.id) }
    }

    private func placeHead(_ f: Fish, _ x: Double, _ y: Double) {
        f.nx = x / max(1, vw)
        f.ny = y / max(1, vh)
    }

    private func takeOff(_ f: Fish, padId: UUID?, heading: Double, dive: (x: Double, y: Double) = (0, 0)) {
        f.perch = Perch(padId: padId, heading: heading, from: frogPoint(f), dive: dive, hopStart: t,
                        fromPad: f.perch?.padId, fromScale: frogPose(f).scale)
        f.kick = 1.65
        f.seekUntil = 0
    }

    private func leap(_ f: Fish, to pad: LilyPadSpec) {
        let p = frogPoint(f)
        takeOff(f, padId: pad.id, heading: atan2(pad.y * vh - p.y, pad.x * vw - p.x))
        f.lastPad = pad.id
    }

    /// Leaps off the pad into open water, as straight ahead as the edges and the other pads allow.
    private func dive(_ f: Fish) {
        let L = f.L0 * K, c = f.perch?.padId.flatMap(padCenter) ?? frogPoint(f)
        var best = (cost: Double.infinity, heading: f.a, x: c.x, y: c.y)
        for j in 0..<16 {
            let turn = Double(j) / 16 * Double.pi * 2 - Double.pi, a = f.a + turn
            let x = c.x + jcos(a) * L * 1.35, y = c.y + jsin(a) * L * 1.35
            let mx = x - jcos(a) * L * 0.5, my = y - jsin(a) * L * 0.5
            let blocked = pads.filter { hypot($0.x * vw - mx, $0.y * vh - my) < padRadius($0) + L * 0.4 }.count
            let outside = x < 0.05 * vw || x > 0.95 * vw || y < 0.12 * vh || y > 0.88 * vh
            let cost = abs(turn) + Double(blocked) * 4 + (outside ? 20 : 0)
            if cost < best.cost { best = (cost, a, x, y) }
        }
        takeOff(f, padId: nil, heading: best.heading, dive: (best.x, best.y))
    }

    private func sit(_ f: Fish, on padId: UUID, heading: Double) {
        f.perch = Perch(padId: padId, heading: heading, until: t + 4 + 6 * h2(f.seed, jsRound(t * 3)))
        f.lastPad = padId
        let s = frogPoint(f)
        placeHead(f, s.x, s.y)
    }

    private func enterWater(_ f: Fish) {
        let p = frogPoint(f)
        f.perch = nil
        f.kick = max(f.kick, 1.4)
        f.perchCooldown = t + 6 + 8 * h2(f.seed, jsRound(t * 5))
        splash(at: p, small: false)
    }

    private func splash(at p: (x: Double, y: Double), small: Bool) {
        rings.append(Ring(x: p.x, y: p.y, born: t, k: K * (small ? 0.6 : 0.9), small: true, tiny: false))
        stamp(p.x, p.y, 2, 0.5)
    }

    // MARK: Drawing, in the koi's own cell style: lit tiles, ramp glyphs, caustic glints and an offset shadow.

    struct PadCell { let col: Int; let row: Int; let cover: Double; let d: Double; let ang: Double; let rx: Double; let ry: Double }

    private func padCells(_ p: LilyPadSpec) -> [PadCell] {
        let cx0 = p.x * vw, cy0 = p.y * vh, R = padRadius(p)
        let notch = h2(stableSeed(p.id), 1) * Double.pi * 2 + (padStyle == .ripple ? t * 0.02 : 0)
        func inside(_ x: Double, _ y: Double) -> Bool {
            let dx = x - cx0, dy = y - cy0, d = hypot(dx, dy) / R
            if d > 1 { return false }
            let a = atan2(dy, dx)
            return d < 0.15 || abs(atan2(jsin(a - notch), jcos(a - notch))) > 0.3
        }
        let c0 = max(0, Int(((cx0 - R) / cw).rounded(.down))), c1 = min(cols - 1, Int(((cx0 + R) / cw).rounded(.down)))
        let r0 = max(0, Int(((cy0 - R) / ch).rounded(.down))), r1 = min(rows - 1, Int(((cy0 + R) / ch).rounded(.down)))
        guard c0 <= c1, r0 <= r1 else { return [] }
        var out: [PadCell] = []
        for row in r0...r1 {
            for col in c0...c1 {
                let x = Double(col) * cw, y = Double(row) * ch
                var hits = inside(x + cw / 2, y + ch / 2) ? 1 : 0
                var q = 0
                while q < SUB.count { if inside(x + SUB[q] * cw, y + SUB[q + 1] * ch) { hits += 1 }; q += 2 }
                if hits == 0 { continue }
                let dx = x + cw / 2 - cx0, dy = y + ch / 2 - cy0, d = hypot(dx, dy) / R
                out.append(PadCell(col: col, row: row, cover: Double(hits) / 5, d: d, ang: atan2(dy, dx) - notch, rx: d > 0 ? dx / (d * R) : 0, ry: d > 0 ? dy / (d * R) : 0))
            }
        }
        return out
    }

    func drawPads(_ cx: inout Canvas) {
        guard !pads.isEmpty || fish.contains(where: { $0.perch != nil }) else { return }
        let dpr = self.dpr
        @inline(__always) func snap(_ v: Double) -> Double { jsRound(v * dpr) / dpr }
        let gap = cw * 0.05
        func tile(_ col: Int, _ row: Int, _ rgb: RGB, _ a: Double) {
            let x = Double(col) * cw, y = Double(row) * ch, x0 = snap(x + gap), y0 = snap(y + gap)
            cx.fill = pack(rgb); cx.setAlpha(a)
            cx.rect(x0, y0, snap(x + cw - gap) - x0, snap(y + ch - gap) - y0)
        }
        func glyph(_ col: Int, _ row: Int, _ g: String, _ rgb: RGB, _ a: Double) {
            cx.fill = pack(rgb); cx.setAlpha(a)
            cx.text(g, Double(col) * cw + cw / 2, Double(row) * ch + ch / 2)
        }
        func shadow(_ col: Int, _ row: Int, _ a: Double) {
            guard col >= 0, row >= 0, col < cols, row < rows else { return }
            let x = Double(col) * cw, y = Double(row) * ch
            cx.fill = P.dark ? 0 : pack(mul(P.water, 0.55)); cx.setAlpha(a)
            cx.rect(snap(x), snap(y), snap(x + cw) - snap(x), snap(y + ch) - snap(y))
        }
        cx.font = "600 \(Int(jsRound(ch * 0.74)))px"
        let leaf: RGB = removingPads ? [196, 92, 78] : P.dark ? [86, 146, 92] : [98, 146, 86]
        let rim = mul(leaf, 0.8), white: RGB = [255, 255, 255]
        let alphaBase = P.dark ? 0.86 : 0.92
        let lx = -0.6, ly = -0.8
        let key = PadCellKey(pads: pads, vw: vw, vh: vh, cw: cw, style: padStyle)
        let cells: [(pad: LilyPadSpec, cells: [PadCell])]
        if padStyle != .ripple, let cached = padCellCache, cached.key == key {
            cells = cached.cells
        } else {
            cells = pads.map { (pad: $0, cells: padCells($0)) }
            padCellCache = (key, cells)
        }
        if padStyle != .glyphs {
            for (_, cs) in cells { for c in cs where c.cover >= 0.6 { shadow(c.col + 3, c.row + 2, P.dark ? 0.5 : 0.2) } }
        }
        for (pad, cs) in cells {
            let shaded = 1 - 0.38 * (fish.compactMap(\.perch).map { weight($0, on: pad.id) }.max() ?? 0)
            for c in cs {
                let x = Double(c.col) * cw + cw / 2, y = Double(c.row) * ch + ch / 2
                let nz = 1 - 0.35 * c.d * c.d
                let gl = sstep(0.62, 0.96, caus(x, y)) * nz
                let lit = shaded * clamp(0.8 + 0.22 * nz + 0.2 * (c.rx * c.d * 0.6 * lx + c.ry * c.d * 0.6 * ly) + 0.3 * gl, 0.62, 1.3)
                let vein = abs(jsin(c.ang * 3.5)) < 0.16 && c.d > 0.18 && c.d < 0.88
                let base = c.d > 0.86 ? rim : leaf
                let tA = (c.cover >= 0.6 ? 1 : c.cover * 1.4) * alphaBase
                if padStyle == .glyphs {
                    let idx = Int(clamp(1 + jsRound((1.08 - lit) / 0.46 * 6), 1, Double(RAMP.count - 1)))
                    glyph(c.col, c.row, vein ? lineGlyph(c.rx, c.ry) : String(RAMP[idx]), mul(base, lit), 0.9 * c.cover)
                    continue
                }
                if vein {
                    tile(c.col, c.row, mul(leaf, lit * 0.9), tA)
                    glyph(c.col, c.row, lineGlyph(c.rx, c.ry), mul(leaf, P.dark ? 1.25 : 0.55), 0.7 * alphaBase)
                    continue
                }
                tile(c.col, c.row, mul(base, lit), tA)
                if gl > 0.5 {
                    glyph(c.col, c.row, "*", mixC(base, white, 0.75), (0.45 + 0.4 * gl) * alphaBase)
                } else {
                    let idx = Int(clamp(1 + jsRound((1.08 - lit) / 0.46 * 6), 1, Double(RAMP.count - 1)))
                    glyph(c.col, c.row, String(RAMP[idx]), mul(base, P.dark ? 0.55 : 0.5), 0.62 * alphaBase)
                }
            }
            if padStyle == .bloom, Int(stableSeed(pad.id)) % 2 == 0 { drawBloom(pad, tile: tile, glyph: glyph) }
            if padStyle == .ripple { drawRipple(pad, glyph: glyph) }
        }
        var sm = Sampler()
        for f in fish where f.perch != nil && f.seen > 0.05 { drawPerched(f, &sm, &cx) }
    }

    private func drawBloom(_ pad: LilyPadSpec, tile: (Int, Int, RGB, Double) -> Void, glyph: (Int, Int, String, RGB, Double) -> Void) {
        let R = padRadius(pad)
        let c = Int(((pad.x * vw + R * 0.3) / cw).rounded(.down)), r = Int(((pad.y * vh - R * 0.25) / ch).rounded(.down))
        let petal: RGB = P.dark ? [236, 168, 190] : [226, 132, 160], heart: RGB = [240, 206, 112]
        for (dc, dr) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            tile(c + dc, r + dr, petal, 0.95)
            glyph(c + dc, r + dr, "%", mul(petal, 0.55), 0.6)
        }
        tile(c, r, heart, 1)
        glyph(c, r, "@", mul(heart, 0.5), 0.7)
    }

    private func drawRipple(_ pad: LilyPadSpec, glyph: (Int, Int, String, RGB, Double) -> Void) {
        let R = padRadius(pad) * 1.18, cx0 = pad.x * vw, cy0 = pad.y * vh
        let n = max(12, Int(R / cw * 5))
        for i in 0..<n {
            let a = Double(i) / Double(n) * Double.pi * 2
            let w = 0.5 + 0.5 * jsin(t * 1.4 + a * 4 + stableSeed(pad.id))
            if w < 0.55 { continue }
            let col = Int(((cx0 + jcos(a) * R) / cw).rounded(.down)), row = Int(((cy0 + jsin(a) * R) / ch).rounded(.down))
            glyph(col, row, "·", P.dot, 0.35 * w)
        }
    }

    /// Draws a frog that is out of the water over the pads, with the same cells `rasterize` makes for a swimming fish.
    private func drawPerched(_ f: Fish, _ sm: inout Sampler, _ cx: inout Canvas) {
        let water = touched
        for i in water { tileA[i] = 0; glyphA[i] = 0 }
        touched.removeAll(keepingCapacity: true)
        shade.update(repeating: 0, count: nCells)
        rasterize(f, &sm) { _, _ in 1 }
        let edge: Float = P.dark ? 0.6 : 0.34
        for i in touched {
            let c = i % cols, r = i / cols
            for (dc, dr) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where c + dc >= 0 && c + dc < cols && r + dr >= 0 && r + dr < rows {
                shade[i + dr * cols + dc] = max(shade[i + dr * cols + dc], edge)
            }
        }
        let dpr = self.dpr, gap = cw * 0.05
        @inline(__always) func snap(_ v: Double) -> Double { jsRound(v * dpr) / dpr }
        cx.fill = P.dark ? 0 : pack(mul(P.water, 0.55))
        for i in 0..<nCells where shade[i] > 0 {
            let x = Double(i % cols) * cw, y = Double(i / cols) * ch
            cx.setAlpha(Double(shade[i])); cx.rect(snap(x), snap(y), snap(x + cw) - snap(x), snap(y + ch) - snap(y))
        }
        for i in touched {
            let x = Double(i % cols) * cw, y = Double(i / cols) * ch, x0 = snap(x + gap), y0 = snap(y + gap)
            if tileA[i] > 0 {
                let a = Double(tileA[i]), solid = a > 0.5, c = tileRGB[i]
                let rgb: RGB = [Double(c >> 16 & 255), Double(c >> 8 & 255), Double(c & 255)]
                cx.fill = solid ? pack(mixC(P.water, rgb, a)) : c
                cx.setAlpha(solid ? 1 : a)
                cx.rect(x0, y0, snap(x + cw - gap) - x0, snap(y + ch - gap) - y0)
            }
            if glyphA[i] > 0, glyphCode[i] != 32 {
                cx.fill = glyphRGB[i]; cx.setAlpha(Double(glyphA[i]))
                cx.text(String(UnicodeScalar(glyphCode[i])!), x + cw / 2, y + ch / 2)
            }
            tileA[i] = 0; glyphA[i] = 0; tintA[i] = 0
        }
        touched = water
    }
}
