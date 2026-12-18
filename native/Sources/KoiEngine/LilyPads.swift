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
public enum FrogStyle: String, CaseIterable, Sendable { case small, large, bright }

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

struct Perch {
    var padId: UUID
    var until: Double
    var hopTo: UUID?
    var hopStart = 0.0
}

let HOP_TIME = 0.9

func stableSeed(_ id: UUID) -> Double {
    withUnsafeBytes(of: id.uuid) { b in Double(b.reduce(0) { ($0 &* 31 &+ Int($1)) % 1_000_003 }) }
}

extension SavedPondState {
    public static let maxPadsPerScreen = 12

    /// Drops a pad at a random open spot on `screen`; each new pad has an even chance to bring a frog.
    @discardableResult
    public mutating func addLilyPad<R: RandomNumberGenerator>(screen: Int, using rng: inout R) -> LilyPadSpec? {
        let mine = lilyPads.filter { $0.screen == screen }
        guard mine.count < Self.maxPadsPerScreen else { return nil }
        for _ in 0..<80 {
            let x = Double.random(in: 0.1...0.9, using: &rng)
            let y = Double.random(in: 0.22...0.78, using: &rng)
            guard mine.allSatisfy({ hypot($0.x - x, $0.y - y) >= 0.16 }) else { continue }
            let pad = LilyPadSpec(x: x, y: y, size: Double.random(in: 4.5...6.5, using: &rng), screen: screen)
            lilyPads.append(pad)
            if frogs.count < lilyPads.count, Double.random(in: 0..<1, using: &rng) < 0.5 {
                frogs.append(FrogSpec(padId: pad.id))
            }
            return pad
        }
        return nil
    }

    public mutating func clearLilyPads() {
        lilyPads.removeAll()
        frogs.removeAll()
    }
}

extension Pond {
    public func setLilyPads(_ newPads: [LilyPadSpec], frogs specs: [FrogSpec]) {
        fish.removeAll(where: \.isPadFrog)
        pads = newPads
        let ids = Set(newPads.map(\.id))
        for f in fish where f.perch.map({ !ids.contains($0.padId) }) == true { leavePad(f) }
        for spec in specs where ids.contains(spec.padId) {
            var look = FishSpec.preset(.frog, pattern: .calico, seed: stableSeed(spec.id))
            look.id = spec.id
            look.length = 74
            look.palettePreset = nil
            look.baseColor = FishRGB(122, 156, 98)
            look.accentColor = FishRGB(82, 114, 68)
            look.spotColor = FishRGB(38, 52, 32)
            let f = Fish(spec: look, index: fish.count, care: nil)
            f.isCustom = true
            f.isPadFrog = true
            f.seen = 1
            f.depth = 0.9
            if let pad = newPads.first(where: { $0.id == spec.padId }) { perch(f, on: pad, splash: false) }
            fish.append(f)
        }
    }

    public func frogSnapshots() -> [FrogSnapshot] {
        fish.filter { $0.spec.species == .frog }.map { f in
            let p = frogPoint(f)
            let state: FrogState = f.perch == nil ? .swimming : (f.perch?.hopTo != nil ? .hopping : .sitting)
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

    func padRadius(_ p: LilyPadSpec) -> Double { p.size * cw }

    func sitPoint(_ f: Fish, on padId: UUID) -> (x: Double, y: Double) {
        guard let pad = pads.first(where: { $0.id == padId }) else { return (headX(f), headY(f)) }
        let r = padRadius(pad)
        return (pad.x * vw + (h2(f.seed, 7) - 0.5) * r * 0.7, pad.y * vh + (h2(f.seed, 8) - 0.5) * r * 0.45)
    }

    func frogPoint(_ f: Fish) -> (x: Double, y: Double, lift: Double) {
        guard let p = f.perch else { return (headX(f), headY(f), 0) }
        let home = sitPoint(f, on: p.padId)
        guard let to = p.hopTo else { return (home.x, home.y, 0) }
        let dest = sitPoint(f, on: to)
        let u = clamp((t - p.hopStart) / HOP_TIME, 0, 1)
        return (lerp(home.x, dest.x, u), lerp(home.y, dest.y, u), jsin(u * Double.pi))
    }

    /// Frogs in the water climb onto pads they pass; frogs on pads hop to another pad or dive back in.
    func stepPerches() {
        guard !pads.isEmpty || fish.contains(where: { $0.perch != nil }) else { return }
        for f in fish where f.spec.species == .frog {
            if var p = f.perch {
                guard pads.contains(where: { $0.id == p.padId }) else { leavePad(f); continue }
                if let to = p.hopTo {
                    guard let pad = pads.first(where: { $0.id == to }) else {
                        p.hopTo = nil
                        f.perch = p
                        continue
                    }
                    if t - p.hopStart >= HOP_TIME { perch(f, on: pad, splash: true) }
                    continue
                }
                guard t >= p.until else { continue }
                let here = padCenter(p.padId)!
                let reach = 0.45 * max(vw, vh)
                let others = pads.filter { $0.id != p.padId && hypot($0.x * vw - here.x, $0.y * vh - here.y) < reach }
                if !others.isEmpty, h2(f.seed, jsRound(t * 10)) < 0.5 {
                    p.hopTo = others[Int(h2(f.seed, jsRound(t * 7)) * Double(others.count)) % others.count].id
                    p.hopStart = t
                    f.perch = p
                } else {
                    leavePad(f)
                }
                continue
            }
            guard f.seen > 0.05, t > f.perchCooldown, let pad = nearestPad(headX(f), headY(f)) else { continue }
            let c = (x: pad.x * vw, y: pad.y * vh), r = padRadius(pad)
            let d = hypot(c.x - headX(f), c.y - headY(f))
            let homesick = f.isPadFrog && t > f.swimUntil
            if d < r * 0.8 || (f.isPadFrog && t > f.swimUntil + 25 && d < r * 1.5) {
                perch(f, on: pad, splash: true)
            } else if homesick || (d < r * 3 && h2(f.seed, jsRound(t)) < 0.5) {
                f.seekX = c.x; f.seekY = c.y; f.seekFrom = t; f.seekUntil = t + 1
            }
        }
    }

    private func nearestPad(_ x: Double, _ y: Double) -> LilyPadSpec? {
        pads.min { hypot($0.x * vw - x, $0.y * vh - y) < hypot($1.x * vw - x, $1.y * vh - y) }
    }

    private func perch(_ f: Fish, on pad: LilyPadSpec, splash doSplash: Bool) {
        f.perch = Perch(padId: pad.id, until: t + 4 + 6 * h2(f.seed, jsRound(t * 3)))
        f.lastPad = pad.id
        f.seekUntil = 0
        let s = sitPoint(f, on: pad.id)
        f.nx = s.x / max(1, vw)
        f.ny = s.y / max(1, vh)
        if doSplash { splash(at: (pad.x * vw, pad.y * vh), small: true) }
    }

    private func leavePad(_ f: Fish) {
        let from: (x: Double, y: Double) = f.perch.map { sitPoint(f, on: $0.padId) } ?? (headX(f), headY(f))
        f.perch = nil
        f.a = h2(f.seed, jsRound(t * 13)) * Double.pi * 2
        f.nx = from.x / max(1, vw)
        f.ny = from.y / max(1, vh)
        for j in 0..<N {
            f.nodes[j * 2] = Float(-jcos(f.a) * f.seg * Double(j))
            f.nodes[j * 2 + 1] = Float(-jsin(f.a) * f.seg * Double(j))
        }
        f.kick = max(f.kick, 1.4)
        f.perchCooldown = t + 6 + 8 * h2(f.seed, jsRound(t * 5))
        f.swimUntil = t + 5 + 6 * h2(f.seed, jsRound(t * 11))
        splash(at: from, small: false)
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
        guard !pads.isEmpty else { return }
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
        let leaf: RGB = P.dark ? [86, 146, 92] : [98, 146, 86]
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
            for c in cs {
                let x = Double(c.col) * cw + cw / 2, y = Double(c.row) * ch + ch / 2
                let nz = 1 - 0.35 * c.d * c.d
                let gl = sstep(0.62, 0.96, caus(x, y)) * nz
                let lit = clamp(0.8 + 0.22 * nz + 0.2 * (c.rx * c.d * 0.6 * lx + c.ry * c.d * 0.6 * ly) + 0.3 * gl, 0.62, 1.3)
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
        for f in fish where f.perch != nil && f.seen > 0.05 { drawFrog(f, tile: tile, glyph: glyph, shadow: shadow) }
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

    private func drawFrog(_ f: Fish, tile: (Int, Int, RGB, Double) -> Void, glyph: (Int, Int, String, RGB, Double) -> Void, shadow: (Int, Int, Double) -> Void) {
        let p = frogPoint(f)
        let Kc = f.spec.resolvedScheme(in: P)
        let c = Int((p.x / cw).rounded(.down)), groundR = Int((p.y / ch).rounded(.down))
        let r = Int(((p.y - p.lift * ch * 2.2) / ch).rounded(.down))
        let hop = f.perch?.hopTo != nil
        let big = frogStyle != .small
        let body: RGB = frogStyle == .bright ? [178, 216, 94] : mul(mixC(Kc.white, [214, 222, 120], 0.5), 1.12)
        let spot: RGB = frogStyle == .bright ? [58, 104, 50] : mul(Kc.black, 1.4)
        let rows: [String] = big
            ? (hop ? [" e e ", "lbsbl", "/   \\"] : [" ebe ", "lbsbl", " ^ ^ "])
            : (hop ? ["ebe", "/s\\"] : ["ebe", "lsl"])
        let w = rows[0].count, top = r - rows.count + 1
        for (dr, line) in rows.enumerated() {
            for (dc, k) in line.enumerated() where k != " " {
                shadow(c - w / 2 + dc + 1, groundR - rows.count + 2 + dr, P.dark ? 0.45 : 0.18)
            }
        }
        for (dr, line) in rows.enumerated() {
            for (dc, k) in line.enumerated() where k != " " {
                let col = c - w / 2 + dc
                switch k {
                case "e":
                    tile(col, top + dr, mul(P.eye, 1.0), 0.95)
                    glyph(col, top + dr, "o", Kc.white, 0.95)
                case "b", "s":
                    let base = k == "s" ? spot : body
                    tile(col, top + dr, base, 0.92)
                    glyph(col, top + dr, k == "s" ? "#" : "=", mul(base, P.dark ? 0.55 : 0.5), 0.62)
                case "l":
                    tile(col, top + dr, mul(body, 0.85), 0.9)
                    glyph(col, top + dr, dc < w / 2 ? "(" : ")", mul(Kc.fin, P.dark ? 1.1 : 0.8), 0.7)
                default:
                    glyph(col, top + dr, String(k), mul(Kc.fin, P.dark ? 1.2 : 0.7), 0.8)
                }
            }
        }
    }
}
