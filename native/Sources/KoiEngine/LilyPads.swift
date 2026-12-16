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

public struct FrogSnapshot: Equatable, Sendable {
    public let id: UUID
    public let state: FrogState
    public let padId: UUID
    public let x: Double
    public let y: Double
}

final class PadFrog {
    let id: UUID
    var padId: UUID
    var state = FrogState.sitting
    var toPad: UUID?
    var t0 = 0.0, nextAt = 0.0, swimUntil = 0.0
    let seed: Double

    init(id: UUID, padId: UUID) {
        self.id = id
        self.padId = padId
        seed = stableSeed(id)
    }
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
        let swimming = Set(padFrogs.map(\.id))
        fish.removeAll { swimming.contains($0.id) }
        pads = newPads
        let ids = Set(newPads.map(\.id))
        padFrogs = specs.filter { ids.contains($0.padId) }.map { PadFrog(id: $0.id, padId: $0.padId) }
        for fr in padFrogs { fr.nextAt = t + 2 + 4 * h2(fr.seed, 3) }
    }

    public func frogSnapshots() -> [FrogSnapshot] {
        padFrogs.map { fr in
            let p = frogPoint(fr)
            return FrogSnapshot(id: fr.id, state: fr.state, padId: fr.padId, x: p.x, y: p.y)
        }
    }

    public func frogHomes() -> [FrogSpec] { padFrogs.map { FrogSpec(id: $0.id, padId: $0.padId) } }

    public func padCenter(_ id: UUID) -> (x: Double, y: Double)? {
        pads.first(where: { $0.id == id }).map { ($0.x * vw, $0.y * vh) }
    }

    func padRadius(_ p: LilyPadSpec) -> Double { p.size * cw }

    func frogPoint(_ fr: PadFrog) -> (x: Double, y: Double, lift: Double) {
        let home = padCenter(fr.padId) ?? (vw / 2, vh / 2)
        switch fr.state {
        case .sitting:
            return (home.x, home.y, 0)
        case .hopping:
            let to = fr.toPad.flatMap(padCenter) ?? home
            let u = clamp((t - fr.t0) / HOP_TIME, 0, 1)
            return (lerp(home.x, to.x, u), lerp(home.y, to.y, u), jsin(u * Double.pi))
        case .swimming:
            if let f = fish.first(where: { $0.id == fr.id }) { return (headX(f), headY(f), 0) }
            return (home.x, home.y, 0)
        }
    }

    func stepFrogs() {
        guard !padFrogs.isEmpty else { return }
        for fr in padFrogs {
            switch fr.state {
            case .sitting:
                guard t >= fr.nextAt else { continue }
                let others = pads.filter { $0.id != fr.padId }
                if !others.isEmpty, h2(fr.seed, jsRound(t * 10)) < 0.6 {
                    fr.toPad = others[Int(h2(fr.seed, jsRound(t * 7)) * Double(others.count)) % others.count].id
                    fr.state = .hopping
                    fr.t0 = t
                } else {
                    dive(fr)
                }
            case .hopping:
                guard t - fr.t0 >= HOP_TIME, let to = fr.toPad else { continue }
                fr.padId = to
                fr.toPad = nil
                fr.state = .sitting
                fr.nextAt = t + 3 + 5 * h2(fr.seed, jsRound(t * 3))
                splash(at: padCenter(to), small: true)
            case .swimming:
                guard let f = fish.first(where: { $0.id == fr.id }), let pad = nearestPad(headX(f), headY(f)) else {
                    climb(fr, onto: fr.padId)
                    continue
                }
                guard t > fr.swimUntil else { continue }
                let c = (pad.x * vw, pad.y * vh)
                if hypot(c.0 - headX(f), c.1 - headY(f)) < max(padRadius(pad), 30 * K) || t > fr.swimUntil + 20 {
                    climb(fr, onto: pad.id)
                } else {
                    f.seekX = c.0; f.seekY = c.1; f.seekFrom = t; f.seekUntil = t + 1
                }
            }
        }
    }

    private func nearestPad(_ x: Double, _ y: Double) -> LilyPadSpec? {
        pads.min { hypot($0.x * vw - x, $0.y * vh - y) < hypot($1.x * vw - x, $1.y * vh - y) }
    }

    private func dive(_ fr: PadFrog) {
        guard let home = padCenter(fr.padId) else { return }
        var spec = FishSpec.preset(.frog, pattern: .calico, seed: fr.seed)
        spec.id = fr.id
        spec.length = 74
        let f = Fish(spec: spec, index: fish.count, care: nil)
        f.isCustom = true
        f.isPadFrog = true
        f.seen = 1
        f.depth = 0.9
        f.a = h2(fr.seed, jsRound(t * 13)) * Double.pi * 2
        f.nx = home.x / max(1, vw)
        f.ny = home.y / max(1, vh)
        for j in 0..<N {
            f.nodes[j * 2] = Float(-jcos(f.a) * f.seg * Double(j))
            f.nodes[j * 2 + 1] = Float(-jsin(f.a) * f.seg * Double(j))
        }
        fish.append(f)
        fr.state = .swimming
        fr.swimUntil = t + 5 + 6 * h2(fr.seed, jsRound(t * 5))
        splash(at: home, small: false)
    }

    private func climb(_ fr: PadFrog, onto padId: UUID) {
        fish.removeAll { $0.id == fr.id }
        fr.padId = pads.contains(where: { $0.id == padId }) ? padId : (pads.first?.id ?? padId)
        fr.state = .sitting
        fr.nextAt = t + 3 + 5 * h2(fr.seed, jsRound(t * 3))
        splash(at: padCenter(fr.padId), small: true)
    }

    private func splash(at p: (x: Double, y: Double)?, small: Bool) {
        guard let p else { return }
        rings.append(Ring(x: p.x, y: p.y, born: t, k: K * (small ? 0.6 : 0.9), small: true, tiny: false))
        stamp(p.x, p.y, 2, 0.5)
    }

    /// Pads draw over the fish (fish swim under them); frogs draw on top of the pads.
    func drawPads(_ cx: inout Canvas) {
        guard !pads.isEmpty else { return }
        let dpr = self.dpr
        @inline(__always) func snap(_ v: Double) -> Double { jsRound(v * dpr) / dpr }
        let leaf: UInt32 = P.dark ? 0x4C8E56 : 0x3A7438
        let vein: UInt32 = P.dark ? 0x2E6238 : 0x25502A
        let under: UInt32 = P.dark ? 0x173A22 : 0x7DB070
        cx.font = "600 \(Int(jsRound(ch * 0.74)))px"
        for p in pads {
            let c0 = Int((p.x * vw / cw).rounded(.down)), r0 = Int((p.y * vh / ch).rounded(.down))
            let rc = p.size, rr = p.size * cw / ch
            let notch = h2(stableSeed(p.id), 1) * Double.pi * 2
            for dr in -Int(rr.rounded(.up))...Int(rr.rounded(.up)) {
                for dc in -Int(rc.rounded(.up))...Int(rc.rounded(.up)) {
                    let ex = Double(dc) / rc, ey = Double(dr) / rr, d = (ex * ex + ey * ey).squareRoot()
                    if d > 1 { continue }
                    let ang = atan2(ey, ex)
                    if d > 0.2, abs(atan2(jsin(ang - notch), jcos(ang - notch))) < 0.32 { continue }
                    let col = c0 + dc, row = r0 + dr
                    if col < 0 || row < 0 || col >= cols || row >= rows { continue }
                    let x = Double(col) * cw, y = Double(row) * ch
                    cx.fill = under
                    cx.setAlpha(0.94)
                    cx.rect(snap(x), snap(y), snap(x + cw) - snap(x), snap(y + ch) - snap(y))
                    let ribbed = abs(jsin((ang - notch) * 3)) < 0.18 && d > 0.25
                    let g = d > 0.82 ? "o" : ribbed ? "+" : (h2i(Int32(col), Int32(row)) < 0.5 ? "%" : "#")
                    cx.fill = ribbed ? vein : leaf
                    cx.setAlpha(1)
                    cx.text(g, x + cw / 2, y + ch / 2)
                }
            }
        }
        let skin: UInt32 = 0x9AD86A, eye: UInt32 = 0xF2E27E, back: UInt32 = 0x14301A
        for fr in padFrogs where fr.state != .swimming {
            let p = frogPoint(fr)
            let c = Int((p.x / cw).rounded(.down)), r = Int(((p.y - p.lift * ch * 1.6) / ch).rounded(.down))
            let top = ["@", " ", "@"], bottom = fr.state == .hopping ? ["/", "^", "\\"] : ["(", "_", ")"]
            for i in 0..<3 {
                let x = Double(c - 1 + i) * cw + cw / 2
                cx.fill = back
                cx.setAlpha(0.9)
                cx.rect(snap(x - cw / 2), snap(Double(r - 1) * ch), snap(x + cw / 2) - snap(x - cw / 2), snap(Double(r + 1) * ch) - snap(Double(r - 1) * ch))
                cx.setAlpha(1)
                if top[i] != " " { cx.fill = eye; cx.text(top[i], x, Double(r - 1) * ch + ch / 2) }
                cx.fill = skin
                cx.text(bottom[i], x, Double(r) * ch + ch / 2)
            }
        }
    }
}
