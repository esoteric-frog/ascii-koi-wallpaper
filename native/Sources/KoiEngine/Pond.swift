import Foundation

// The pond: a line-for-line port of createPond in src/pond.js:164-336, 608-667, 729-736, 828-848.
// The cat paw is left out (app.js never calls it): no paws means no drops and no big rings.
// JavaScript typed arrays are kept as their element types (Float32Array -> [Float], Uint32Array -> [UInt32]),
// because a store into a Float32Array rounds the value, and the next read uses the rounded value.

let FLOAT = 16.0, SINKING = 2.5, STEP = 1.0 / 60, DROP_LIFE = 1.2, RING_LIFE = 2.6
let N = 10
let RAMP: [Character] = Array(" .:-=+*#%@")
let SUB: [Double] = [0.25, 0.25, 0.75, 0.25, 0.25, 0.75, 0.75, 0.75]

/// The title's box in pond (CSS) pixels: koi fade under it.
public struct Box: Equatable {
    public var left, top, right, bottom: Double
    public init(left: Double, top: Double, right: Double, bottom: Double) { self.left = left; self.top = top; self.right = right; self.bottom = bottom }
}

public final class Pellet {
    var x0, y0, x, y, born, land, seed: Double
    var landed = false, eaten = -1.0, claim = 0.0
    init(x0: Double, y0: Double, x: Double, y: Double, born: Double, land: Double, seed: Double) {
        self.x0 = x0; self.y0 = y0; self.x = x; self.y = y; self.born = born; self.land = land; self.seed = seed
    }
}
struct Ring { var x, y, born, k: Double; var small: Bool; var tiny: Bool }
struct Bubble { var x, y, born: Double }

public final class Fish {
    let variety: String, colour: String
    var seen = 1.0
    let seed: Double
    let marks: Marks
    var a: Double
    var nodes: [Float]
    let seg: Double, L0: Double
    var cruise: Double, nx: Double, ny: Double, depth: Double, phase: Double
    var beat = 0.5, turn = 0.0, flee = 0.0, fleeA = 0.0, seekX = 0.0, seekY = 0.0, seekFrom = 0.0, seekUntil = 0.0
    var appetite: Double, fullUntil = 0.0, rise = 0.0, kick = 0.0
    var meal: Pellet?
    // pond.js:182-197 makeFish, one koi
    init(_ i: Int) {
        variety = varietyOf(i)
        let r = seeded("koi\(i)")
        let right = i % 2 == 0
        a = right ? (r() - 0.5) * 0.3 : Double.pi + (r() - 0.5) * 0.3
        L0 = 128 + r() * 52
        seg = L0 / Double(N - 1)
        nodes = [Float](repeating: 0, count: N * 2)
        for j in 0..<N {
            nodes[j * 2] = Float(-jcos(a) * seg * Double(j))
            nodes[j * 2 + 1] = Float(-jsin(a) * seg * Double(j))
        }
        seed = Double(i * 97 + 13)
        colour = COLOURS[i % 4]
        marks = markings(variety, seed)
        cruise = 24 + r() * 12
        nx = (Double(i) * 0.38 + 0.15).truncatingRemainder(dividingBy: 1)
        ny = 0.22 + r() * 0.56
        depth = 0.35 + r() * 0.65
        phase = r() * 6.28
        appetite = h2(seed, 5)
    }
}

/// The canvas state a draw call reads: globalAlpha, fillStyle and font, with the canvas rule
/// that a globalAlpha outside 0...1 (or NaN) is ignored.
struct Canvas {
    var alpha = 1.0, fill: UInt32 = 0, font = ""
    var ops: DrawList = []
    @inline(__always) mutating func setAlpha(_ a: Double) { if a >= 0 && a <= 1 { alpha = a } }
    @inline(__always) mutating func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        ops.append(.rect(x: x, y: y, w: w, h: h, alpha: alpha, rgb: fill))
    }
    @inline(__always) mutating func text(_ g: String, _ x: Double, _ y: Double) {
        ops.append(.text(glyph: g, x: x, y: y, alpha: alpha, rgb: fill, font: font))
    }
}

public final class Pond {
    let MOST: Int
    public private(set) var vw = 0.0, vh = 0.0, dpr = 1.0, cw = 10.0, ch = 13.0
    public private(set) var cols = 0, rows = 0
    var K = 1.85
    public private(set) var t = 0.0
    var simT = 0.0
    public var paused = false
    public private(set) var P: Palette
    // The cell buffers (the typed arrays of pond.js), as raw memory: the hot loops write them per cell,
    // and Swift arrays on a class would check uniqueness on every write.
    var nCells = 0
    var tileRGB = UnsafeMutablePointer<UInt32>.allocate(capacity: 1), tileA = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    var glyphRGB = UnsafeMutablePointer<UInt32>.allocate(capacity: 1), glyphA = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    var glyphCode = UnsafeMutablePointer<UInt16>.allocate(capacity: 1), shade = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    var wake = UnsafeMutablePointer<Float>.allocate(capacity: 1), wakeTmp = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    var tintRGB = UnsafeMutablePointer<UInt32>.allocate(capacity: 1), tintA = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    func freeCells() {
        tileRGB.deallocate(); tileA.deallocate(); glyphRGB.deallocate(); glyphA.deallocate(); glyphCode.deallocate()
        shade.deallocate(); wake.deallocate(); wakeTmp.deallocate(); tintRGB.deallocate(); tintA.deallocate()
    }
    deinit { freeCells() }
    static func zeros<T: Numeric>(_ n: Int) -> UnsafeMutablePointer<T> {
        let p = UnsafeMutablePointer<T>.allocate(capacity: max(1, n)); p.initialize(repeating: 0, count: max(1, n)); return p
    }
    var touched: [Int] = []
    /// When the GPU draws the cells, it also writes the tint; the marks read it from here (nCells long).
    public var tintSource: (UnsafePointer<UInt32>, UnsafePointer<Float>)?
    var fish: [Fish] = []
    var rings: [Ring] = [], food: [Pellet] = [], bubbles: [Bubble] = []
    var plan: [(at: Double, fn: () -> Void)] = []
    var planAt = 0

    public init(width: Double, height: Double, dpr: Double, water: Water, most: Int = 14) {
        MOST = max(3, Int(jsRound(Double(most))))
        P = Palette(water)
        size(width, height, dpr: dpr)
        reset()
    }

    /// pond.js:180 the caustic net
    @inline(__always) func caus(_ x: Double, _ y: Double) -> Double {
        1 - min(1, abs(noise(x / 46 + t * 0.21, y / 46 - t * 0.13, 7) - noise(x / 39 - t * 0.17, y / 52 + t * 0.19, 11)) * 5.5)
    }

    /// caus() with noise corner caches for cells visited in row order (same result).
    @inline(__always) func causC(_ x: Double, _ y: Double, _ n1: inout NoiseCache, _ n2: inout NoiseCache) -> Double {
        1 - min(1, abs(n1.noise(x / 46 + t * 0.21, y / 46 - t * 0.13, 7) - n2.noise(x / 39 - t * 0.17, y / 52 + t * 0.19, 11)) * 5.5)
    }

    // pond.js:200-211 (+ colors(), as the page's size() does)
    public func size(_ w: Double, _ h: Double, dpr: Double? = nil) {
        if let d = dpr { self.dpr = d }
        vw = w; vh = h
        cw = clamp(jsRound(vw / 150), 7, 14); ch = cw + 3; K = 1.85 * clamp(vw / 1000, 0.62, 1)
        cols = Int((vw / cw).rounded(.up)); rows = Int((vh / ch).rounded(.up))
        let n = cols * rows
        freeCells()
        nCells = n
        tileRGB = Pond.zeros(n); tileA = Pond.zeros(n); glyphRGB = Pond.zeros(n); glyphA = Pond.zeros(n)
        glyphCode = Pond.zeros(n); shade = Pond.zeros(n); wake = Pond.zeros(n); wakeTmp = Pond.zeros(n)
        tintRGB = Pond.zeros(n); tintA = Pond.zeros(n)
        touched.removeAll(keepingCapacity: true)
        tintSource = nil
    }
    public func setWater(_ w: Water) { P = Palette(w) }

    func count() -> Int { Int(jsRound(room(vw, vh, Double(MOST)))) }
    @inline(__always) func headX(_ f: Fish) -> Double { f.nx * vw }
    @inline(__always) func headY(_ f: Fish) -> Double { f.ny * vh }

    // pond.js:215-222
    func stamp(_ x: Double, _ y: Double, _ rad: Int, _ amt: Double) {
        let c = Int((x / cw).rounded(.down)), r = Int((y / ch).rounded(.down))
        for dr in -rad...rad {
            for dc in -rad...rad {
                let cc = c + dc, rr = r + dr, d = hypot(Double(dc), Double(dr) * ch / cw)
                if cc < 0 || rr < 0 || cc >= cols || rr >= rows || d > Double(rad) { continue }
                let i = rr * cols + cc
                wake[i] = Float(min(1, Double(wake[i]) + amt * (1 - d / Double(rad + 1))))
            }
        }
    }

    // pond.js:225-234
    func mealFor(_ f: Fish, _ list: [Pellet], _ hx: Double, _ hy: Double) -> Pellet? {
        if f.appetite < 0.18 || t < f.fullUntil { return nil }
        var best: Pellet? = nil, bd = (240 + 320 * f.appetite) * K
        for p in list {
            let d = hypot(p.x - hx, p.y - hy) + p.claim * 60 * K
            if d < bd { bd = d; best = p }
        }
        if let b = best { b.claim += 1 }
        return best
    }

    // pond.js:236-243
    func eat(_ p: Pellet, _ f: Fish) {
        p.eaten = t
        f.fullUntil = t + 0.3 + 0.5 * h2(f.seed, jsRound(t * 10))
        f.kick = 1
        rings.append(Ring(x: p.x, y: p.y, born: t, k: K * 0.7, small: true, tiny: false))
        stamp(p.x, p.y, 1, 0.6)
        for j in 0..<3 {
            let jd = Double(j)
            bubbles.append(Bubble(x: p.x + (h2(p.seed, jd) - 0.5) * 14 * K, y: p.y + (h2(p.seed, jd + 9) - 0.5) * 10 * K, born: t + jd * 0.09))
        }
    }

    @inline(__always) func sign(_ v: Double) -> Double { v > 0 ? 1 : v < 0 ? -1 : v }

    // pond.js:245-333
    func step(_ dt: Double) {
        let zw = max(1, vw), zh = max(1, vh), k = K
        let maxTilt = 1.0, yLo = 0.14, yHi = 1 - yLo
        let menu = food.filter { $0.eaten < 0 && t > $0.land - 0.25 && t - $0.land < FLOAT }
        for p in menu { p.claim = 0 }
        let n = count()
        for (i, f) in fish.enumerated() {
            let want: Double = i < n ? 1 : 0
            f.seen = clamp(f.seen + sign(want - f.seen) * dt * 2, min(f.seen, want), max(f.seen, want))
            let right = jcos(f.a) > 0, base = right ? 0 : Double.pi
            f.beat = 0.5 + 0.5 * jsin(t * 0.45 + f.seed)
            var turn = jsin(t * 0.29 + f.seed) * 0.32 + jsin(t * 0.11 + f.seed * 1.7) * 0.22
            if f.ny < yLo { turn += right ? 0.7 : -0.7 }
            if f.ny > yHi { turn += right ? -0.7 : 0.7 }
            let tilt = atan2(jsin(f.a - base), jcos(f.a - base))
            if abs(tilt) > maxTilt { turn -= sign(tilt) * 1.4 }
            f.turn = lerp(f.turn, turn, min(1, dt * 2))
            let hx = headX(f), hy = headY(f)
            var hurry = 1.0
            f.meal = nil
            if f.flee > 0.02 {
                let d = atan2(jsin(f.fleeA - f.a), jcos(f.fleeA - f.a))
                f.turn = lerp(f.turn, clamp(d * 5, -4, 4), min(1, dt * 8 * f.flee))
                hurry = 1 + 2.6 * f.flee
                f.flee *= exp(-1.3 * dt)
            } else if !menu.isEmpty, let p = { f.meal = mealFor(f, menu, hx, hy); return f.meal }() {
                let dist = hypot(p.x - hx, p.y - hy)
                let d = atan2(jsin(atan2(p.y - hy, p.x - hx) - f.a), jcos(atan2(p.y - hy, p.x - hx) - f.a))
                f.turn = lerp(f.turn, clamp(d * 3.6, -3.4, 3.4), min(1, dt * 7))
                hurry = 1.2 + 1.3 * clamp(dist / (150 * k), 0, 1) * (abs(d) < 1.1 ? 1 : 0.45)
                f.rise = min(1, f.rise + dt * 1.6)
            } else if t > f.seekFrom && t < f.seekUntil {
                if hypot(f.seekX - hx, f.seekY - hy) < 26 * k { f.seekUntil = 0 }
                else {
                    let d = atan2(jsin(atan2(f.seekY - hy, f.seekX - hx) - f.a), jcos(atan2(f.seekY - hy, f.seekX - hx) - f.a))
                    f.turn = lerp(f.turn, clamp(d * 2.6, -2.4, 2.4), min(1, dt * 3))
                    hurry = 1.4
                }
            }
            if f.meal == nil { f.rise = max(0, f.rise - dt * 0.3) }
            hurry *= 1 + 0.9 * f.kick
            f.kick *= exp(-3.5 * dt)
            f.a += f.turn * dt
            let speed = f.cruise * (0.65 + 0.7 * f.beat) * hurry
            let dx = jcos(f.a) * speed * dt, dy = jsin(f.a) * speed * dt
            f.nx += dx * k / zw
            f.ny += dy * k / zh
            for j in 1..<N {
                f.nodes[j * 2] = Float(Double(f.nodes[j * 2]) - dx)
                f.nodes[j * 2 + 1] = Float(Double(f.nodes[j * 2 + 1]) - dy)
            }
            var bx = -jcos(f.a), by = -jsin(f.a)
            for j in 1..<N {
                let px = Double(f.nodes[(j - 1) * 2]), py = Double(f.nodes[(j - 1) * 2 + 1])
                var vx = Double(f.nodes[j * 2]) - px, vy = Double(f.nodes[j * 2 + 1]) - py
                var d = hypot(vx, vy); if d == 0 { d = 1 }
                vx /= d; vy /= d
                let bend = atan2(bx * vy - by * vx, bx * vx + by * vy)
                if abs(bend) > BEND {
                    let r = sign(bend) * BEND, c = jcos(r), s = jsin(r)
                    vx = bx * c - by * s; vy = bx * s + by * c
                }
                f.nodes[j * 2] = Float(px + vx * f.seg); f.nodes[j * 2 + 1] = Float(py + vy * f.seg)
                bx = vx; by = vy
            }
            f.phase += dt * (2.6 + 5 * f.beat) * (1 + 0.6 * f.kick)
            let m = (f.L0 * k * 1.45) / zw
            if f.nx > 1 + m { f.nx = -m }
            if f.nx < -m { f.nx = 1 + m }
            if let meal = f.meal, hypot(meal.x - headX(f), meal.y - headY(f)) < 14 * k { eat(meal, f) }
            if f.seen > 0 {
                let tc = Int(((headX(f) + Double(f.nodes[(N - 1) * 2]) * k) / cw).rounded(.down))
                let tr = Int(((headY(f) + Double(f.nodes[(N - 1) * 2 + 1]) * k) / ch).rounded(.down))
                if tc >= 0 && tr >= 0 && tc < cols && tr < rows {
                    let i = tr * cols + tc
                    wake[i] = Float(min(1, Double(wake[i]) + 0.18 * f.beat * dt * 30))
                }
            }
        }
        let fade = exp(-dt * 1.4)
        do { let W = wake, T = wakeTmp
                for r in 0..<rows {
                    for c in 0..<cols {
                        let i = r * cols + c, w = Double(W[i])
                        let n = (c > 0 ? Double(W[i - 1]) : w) + (c < cols - 1 ? Double(W[i + 1]) : w) + (r > 0 ? Double(W[i - cols]) : w) + (r < rows - 1 ? Double(W[i + cols]) : w)
                        T[i] = Float((w * 0.84 + n * 0.04) * fade)
                    }
                }
        }
        swap(&wake, &wakeTmp)
    }

    // pond.js:622-638
    func ringAt(_ px: Double, _ py: Double) -> (a: Double, g: String)? {
        var best: (a: Double, g: String)? = nil
        for g in rings {
            let age = t - g.born, life = 1 - age / (g.tiny ? 0.7 : g.small ? DROP_LIFE : RING_LIFE)
            if life <= 0 || age < 0 { continue }
            let dx = px - g.x, dy = py - g.y, d = hypot(dx, dy)
            for j in 0..<(g.small ? 1 : 2) {
                let ag = age - Double(j) * 0.38
                if ag <= 0 { continue }
                let R = (g.small ? ag * 34 + 4 : ag * 74 + 26) * g.k
                if abs(d - R) > cw * 0.62 { continue }
                let a = pow(life, 1.5) * (j != 0 ? 0.32 : g.tiny ? 0.28 : g.small ? 0.45 : 0.62)
                if best == nil || a > best!.a { best = (a, j != 0 || g.tiny ? "·" : lineGlyph(-dy, dx)) }
            }
        }
        return best
    }

    func water(_ x: Double, _ y: Double) -> Bool { !paused && x >= 0 && x <= vw && y >= 0 && y <= vh }

    // pond.js:642-654 A handful of food tossed at (x, y).
    @discardableResult public func feed(_ x: Double, _ y: Double) -> Bool {
        if !water(x, y) { return false }
        let k = K, seed = Double(toInt32(jsRound(t * 1000) * 7919) ^ toInt32(jsRound(x) * 31 + jsRound(y) * 17))
        let n = 10 + Int((h2(seed, 1) * 5).rounded(.down))
        for j in 0..<n {
            let jd = Double(j)
            let a = h2(seed, jd * 3 + 2) * Double.pi * 2, d = (12 + 46 * h2(seed, jd * 3 + 3).squareRoot()) * k
            let tx = clamp(x + jcos(a) * d, 6, vw - 6), ty = clamp(y + jsin(a) * d * 0.8, 6, vh - 6)
            let born = t + jd * 0.012, dur = 0.28 + 0.2 * h2(seed, jd * 3 + 4)
            food.append(Pellet(x0: x, y0: y, x: tx, y: ty, born: born, land: born + dur, seed: seed + jd * 131))
        }
        while food.count > 90 { food.removeFirst() }
        return true
    }

    // pond.js:655-666
    func stepFood(_ dt: Double) {
        for p in food {
            if !p.landed && t >= p.land {
                p.landed = true
                rings.append(Ring(x: p.x, y: p.y, born: t, k: K * 0.45, small: true, tiny: true))
                stamp(p.x, p.y, 1, 0.25)
            }
            if p.landed && p.eaten < 0 {
                p.x += jsin(t * 0.6 + p.seed) * 2.4 * K * dt
                p.y += jcos(t * 0.45 + p.seed * 1.3) * 1.6 * K * dt
            }
        }
        for j in stride(from: food.count - 1, through: 0, by: -1) {
            let p = food[j]
            if (p.eaten >= 0 && t - p.eaten > 0.05) || (p.landed && t - p.land > FLOAT + SINKING) { food.remove(at: j) }
        }
        for j in stride(from: bubbles.count - 1, through: 0, by: -1) where t - bubbles[j].born > 0.75 { bubbles.remove(at: j) }
    }

    // pond.js:725 (the part of stepPaws that still applies with no paws: rings age out)
    func stepRings() {
        for j in stride(from: rings.count - 1, through: 0, by: -1) {
            let g = rings[j]
            if t - g.born >= (g.tiny ? 0.7 : g.small ? DROP_LIFE : RING_LIFE) { rings.remove(at: j) }
        }
    }

    // pond.js:729-734 One fixed step of the whole pond.
    public func advance(_ dt: Double) {
        t += dt
        step(dt)
        stepRings()
        stepFood(dt)
    }

    // pond.js:828-837 From scratch: the shoal, then a few seconds of swimming.
    public func reset() {
        fish = (0..<MOST).map { Fish($0) }
        rings.removeAll(); food.removeAll(); bubbles.removeAll()
        for i in 0..<nCells { wake[i] = 0; wakeTmp[i] = 0 }
        t = 0
        let n = count()
        for (i, f) in fish.enumerated() { f.seen = i < n ? 1 : 0 }
        for _ in 0..<90 { t += 1.0 / 30; step(1.0 / 30) }
        simT = 0; planAt = 0
    }

    /// pond.js:898 film events: at simulation time `at`, run fn (kept in order, ties in insertion order)
    public func at(_ at: Double, _ fn: @escaping () -> Void) {
        let i = plan.firstIndex { $0.at > at } ?? plan.count
        plan.insert((at, fn), at: i)
    }

    // pond.js:840-848 The pond at film time T, in fixed steps.
    public func seek(_ T: Double) {
        if fish.isEmpty || T < simT - 1e-6 { reset() }
        while simT + STEP <= T + 1e-6 {
            simT += STEP
            while planAt < plan.count && plan[planAt].at <= simT + 1e-6 { planAt += 1; plan[planAt - 1].fn() }
            advance(STEP)
        }
    }

    /// pond.js:913-918 The koi colour under point (x, y) as [r, g, b, weight], or nil.
    public func tint(_ x: Double, _ y: Double) -> (Double, Double, Double, Double)? {
        let c = Int((x / cw).rounded(.down)), r = Int((y / ch).rounded(.down))
        if c < 0 || r < 0 || c >= cols || r >= rows { return nil }
        let i = r * cols + c
        let (rgbs, alphas) = tintSource ?? (UnsafePointer(tintRGB), UnsafePointer(tintA))
        if !(alphas[i] > 0) { return nil }
        let n = rgbs[i]
        return (Double(n >> 16), Double((n >> 8) & 255), Double(n & 255), Double(alphas[i]))
    }
    /// pond.js:920 The water's light at (x, y), 0 to 1.
    public func light(_ x: Double, _ y: Double) -> Double { caus(x, y) }
}

// pond.js:355
@inline(__always) func lineGlyph(_ dx: Double, _ dy: Double) -> String {
    var d = hypot(dx, dy); if d == 0 { d = 1 }
    return abs(dy) < 0.38 * d ? "-" : abs(dx) < 0.38 * d ? "|" : dx * dy > 0 ? "\\" : "/"
}
