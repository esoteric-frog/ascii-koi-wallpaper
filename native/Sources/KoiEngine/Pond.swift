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

public struct FishSnapshot: Equatable, Sendable {
    public let id: UUID
    public let name: String?
    public let headX: Double
    public let headY: Double
    public let centerX: Double
    public let centerY: Double
    public let sideMinX: Double
    public let sideMaxX: Double
    public let isRareVisitor: Bool
    public let rareId: String?
    public let hunger: Double
    public let fatness: Double
    public let species: Species
}

public struct Departure: Sendable {
    public var spec: FishSpec
    public var care: FishCareState?
    public var isCustom: Bool
    public var movingRight: Bool
    public var ny: Double
    public var angle: Double

    public init(spec: FishSpec, care: FishCareState?, isCustom: Bool, movingRight: Bool, ny: Double, angle: Double) {
        self.spec = spec; self.care = care; self.isCustom = isCustom
        self.movingRight = movingRight; self.ny = ny; self.angle = angle
    }
}

public final class Fish {
    public let id: UUID
    public var spec: FishSpec
    public var care: FishCareState?
    public var isRareVisitor: Bool
    var isCustom = false
    var visitorDir = 1.0
    var lastSparkle = -1.0
    var nextHop = 0.0
    var departed = false
    var isPadFrog = false
    var perch: Perch?
    var perchCooldown = 0.0
    var lastPad: UUID?
    var fatness: Double { care?.fatness ?? 0.0 }

    var variety: String, colour: String
    var seen = 1.0
    var seed: Double
    var marks: Marks
    var a: Double
    var nodes: [Float]
    var seg: Double, L0: Double
    var cruise: Double, nx: Double, ny: Double, depth: Double, phase: Double
    var beat = 0.5, turn = 0.0, flee = 0.0, fleeA = 0.0, seekX = 0.0, seekY = 0.0, seekFrom = 0.0, seekUntil = 0.0
    var appetite: Double, fullUntil = 0.0, rise = 0.0, kick = 0.0
    var meal: Pellet?
    // pond.js:182-197 makeFish, one koi
    init(_ i: Int) {
        id = UUID()
        care = nil
        isRareVisitor = false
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
        spec = FishSpec(
            id: id,
            name: nil,
            species: .koi,
            pattern: PatternStyle(rawValue: variety) ?? .kohaku,
            finStyle: .standard,
            length: L0,
            widthScale: 1.0,
            tailFlare: 1.0,
            hasBarbels: true,
            swimSpeed: 1.0,
            palettePreset: colour,
            seed: seed
        )
        cruise = 24 + r() * 12
        nx = (Double(i) * 0.38 + 0.15).truncatingRemainder(dividingBy: 1)
        ny = 0.22 + r() * 0.56
        depth = 0.35 + r() * 0.65
        phase = r() * 6.28
        appetite = h2(seed, 5)
    }

    init(spec: FishSpec, index: Int, care: FishCareState?, isRareVisitor: Bool = false) {
        self.id = spec.id
        self.spec = spec
        self.care = care
        self.isRareVisitor = isRareVisitor
        self.variety = spec.pattern.rawValue
        self.colour = spec.palettePreset ?? "course"
        self.seed = spec.seed
        self.marks = markings(spec.pattern, seed)
        let r = seeded("spec-\(spec.id.uuidString)-\(index)")
        let right = index % 2 == 0
        a = right ? (r() - 0.5) * 0.3 : Double.pi + (r() - 0.5) * 0.3
        L0 = spec.length
        seg = L0 / Double(N - 1)
        nodes = [Float](repeating: 0, count: N * 2)
        for j in 0..<N {
            nodes[j * 2] = Float(-jcos(a) * seg * Double(j))
            nodes[j * 2 + 1] = Float(-jsin(a) * seg * Double(j))
        }
        cruise = (24 + r() * 12) * spec.swimSpeed
        nx = (Double(index) * 0.38 + 0.15).truncatingRemainder(dividingBy: 1)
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
    var pads: [LilyPadSpec] = []
    public var padStyle = PadStyle.lit
    /// Pads turn red while a click on one takes it away.
    public var removingPads = false
    var padCellCache: (key: PadCellKey, cells: [(pad: LilyPadSpec, cells: [PadCell])])?
    var rings: [Ring] = [], food: [Pellet] = [], bubbles: [Bubble] = []
    var plan: [(at: Double, fn: () -> Void)] = []
    var planAt = 0
    var rosterLoaded = false
    public var previewCentered = false
    var lastClockByFish: [UUID: TimeInterval] = [:]
    var currentWallNow: TimeInterval?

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
        let effAppetite = f.spec.name != nil ? max(f.appetite, 0.4 + 0.6 * (f.care?.hunger ?? 0)) : f.appetite
        if effAppetite < 0.18 || t < f.fullUntil { return nil }
        var best: Pellet? = nil, bd = (240 + 320 * effAppetite) * K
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
        var cooldown = 0.3 + 0.5 * h2(f.seed, jsRound(t * 10))
        if f.spec.name != nil {
            let hunger = f.care?.hunger ?? 0
            let fat = f.fatness
            cooldown *= clamp(1.0 - 0.35 * hunger + 0.6 * fat, 0.35, 2.0)
            recordNamedMeal(id: f.id, now: currentWallNow ?? Date().timeIntervalSince1970)
        }
        f.fullUntil = t + cooldown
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
        let menu = food.filter { $0.eaten < 0 && t > $0.land - 0.25 && t - $0.land < FLOAT }
        for p in menu { p.claim = 0 }
        let n = count()
        var bgIdx = 0
        var expiredVisitors: [UUID] = []
        for f in fish {
            let want: Double
            if f.isRareVisitor || f.isCustom {
                want = 1
            } else {
                want = rosterLoaded ? 1 : (bgIdx < n ? 1 : 0)
                bgIdx += 1
            }
            let subs = f.spec.swimSpeed > 2 ? Int((f.spec.swimSpeed / 2).rounded(.up)) : 1
            for s in 0..<subs where !f.departed {
                stepFish(f, dt / Double(subs), firstSub: s == 0, want: want, menu: menu, expired: &expiredVisitors)
            }
        }
        if !expiredVisitors.isEmpty {
            fish.removeAll { expiredVisitors.contains($0.id) }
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

    private func stepFish(_ f: Fish, _ dt: Double, firstSub: Bool, want: Double, menu: [Pellet], expired expiredVisitors: inout [UUID]) {
        let zw = max(1, vw), zh = max(1, vh), k = K
        let maxTilt = 1.0, yLo = 0.14, yHi = 1 - yLo
        f.seen = clamp(f.seen + sign(want - f.seen) * dt * 2, min(f.seen, want), max(f.seen, want))
        if f.perch != nil { return }
        let right = f.isRareVisitor ? (f.visitorDir > 0) : (jcos(f.a) > 0)
        let base = right ? 0 : Double.pi
        let rawBeat = 0.5 + 0.5 * jsin(t * 0.45 + f.seed)
        f.beat = rawBeat
        if f.spec.species == .frog {
            if f.nextHop == 0 {
                f.nextHop = t + 1.2 + 1.8 * h2(f.seed, 91)
            }
            if t >= f.nextHop {
                f.kick = max(f.kick, 1.65)
                f.rise = min(1.0, f.rise + 0.55)
                f.nextHop = t + 2.0 + 1.8 * h2(f.seed, jsRound(t * 10))
                if f.seen > 0.1 {
                    let hx = headX(f), hy = headY(f)
                    rings.append(Ring(x: hx, y: hy, born: t, k: k * 0.65, small: true, tiny: false))
                    stamp(hx, hy, 2, 0.5)
                }
            }
        }
        var turn = jsin(t * 0.29 + f.seed) * 0.32 + jsin(t * 0.11 + f.seed * 1.7) * 0.22
        let edgePull = 0.7 * max(1, f.spec.swimSpeed / 2)
        if f.ny < yLo { turn += right ? edgePull : -edgePull }
        if f.ny > yHi { turn += right ? -edgePull : edgePull }
        let tilt = atan2(jsin(f.a - base), jcos(f.a - base))
        let tiltCap = f.isRareVisitor ? 0.42 : maxTilt
        if abs(tilt) > tiltCap { turn -= sign(tilt) * 1.4 }
        f.turn = lerp(f.turn, turn, min(1, dt * 2))
        let hx = headX(f), hy = headY(f)
        var hurry = 1.0
        let carried = firstSub ? nil : f.meal.flatMap { $0.eaten < 0 ? $0 : nil }
        f.meal = nil
        if f.flee > 0.02 {
            let d = atan2(jsin(f.fleeA - f.a), jcos(f.fleeA - f.a))
            f.turn = lerp(f.turn, clamp(d * 5, -4, 4), min(1, dt * 8 * f.flee))
            hurry = 1 + 2.6 * f.flee
            f.flee *= exp(-1.3 * dt)
        } else if !f.isRareVisitor, !menu.isEmpty, let p = { f.meal = firstSub ? mealFor(f, menu, hx, hy) : carried; return f.meal }() {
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
        let baseSpeed: Double
        if f.spec.species == .frog {
            let hopMove = 0.12 + 2.15 * f.kick
            baseSpeed = f.cruise * hopMove * (f.meal != nil ? 1.35 : 1.0)
        } else {
            baseSpeed = f.cruise * (0.65 + 0.7 * f.beat) * hurry
        }
        let speed: Double
        if f.spec.name != nil || f.fatness > 0 {
            let hunger = f.care?.hunger ?? 0
            let hungerMod = f.meal == nil ? (1.0 - 0.18 * hunger) : (1.0 + 0.18 * hunger)
            let fatMod = 1.0 - 0.28 * f.fatness
            speed = baseSpeed * hungerMod * fatMod
        } else {
            speed = baseSpeed
        }
        let dx = jcos(f.a) * speed * dt, dy = jsin(f.a) * speed * dt
        if previewCentered {
            f.a = jsin(t * 0.65) * 0.14
            f.nx = clamp(0.5 + (f.L0 * k * 0.42) / zw, 0.25, 0.85)
            f.ny = 0.50
        } else {
            f.nx += dx * k / zw
            f.ny += dy * k / zh
            if f.spec.swimSpeed > 2 {
                if f.ny < 0.04 { f.ny = 0.04; f.a = -f.a } else if f.ny > 0.96 { f.ny = 0.96; f.a = -f.a }
            }
        }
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
        f.phase += dt * (2.6 + 5 * f.beat) * (1 + 0.6 * f.kick) * f.spec.species.profile.waveFreq
        let m = (f.L0 * k * 1.45) / zw
        if f.isRareVisitor {
            if (f.visitorDir > 0 && f.nx > 1 + m + 0.05) || (f.visitorDir < 0 && f.nx < -m - 0.05) {
                expiredVisitors.append(f.id)
            }
            if f.seen > 0 && t - f.lastSparkle > 0.35 && h2(f.seed, jsRound(t * 10)) < 0.35 {
                f.lastSparkle = t
                bubbles.append(Bubble(x: headX(f) + Double(f.nodes[6]) * k, y: headY(f) + Double(f.nodes[7]) * k, born: t))
            }
        } else {
            let gone = (f.L0 * k) / zw
            let heading = jcos(f.a)
            if f.nx > 1 + gone, heading > 0, depart(f, movingRight: true) { expiredVisitors.append(f.id); return }
            if f.nx < -gone, heading < 0, depart(f, movingRight: false) { expiredVisitors.append(f.id); return }
            if f.nx > 1 + m { f.nx = -m }
            if f.nx < -m { f.nx = 1 + m }
        }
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
        if rosterLoaded {
            reactCreatures(at: x, y)
        }
        return true
    }

    private func reactCreatures(at x: Double, _ y: Double) {
        let k = K
        for f in fish where f.seen > 0.1 {
            let hx = headX(f), hy = headY(f)
            let d = hypot(x - hx, y - hy)
            switch f.spec.species {
            case .crayfish where d < 230 * k:
                // Classic crayfish backward tail-flip dart + bubble burst
                f.kick = max(f.kick, 1.45)
                f.flee = max(f.flee, 0.75)
                f.fleeA = atan2(hy - y, hx - x)
                rings.append(Ring(x: hx, y: hy, born: t, k: k * 0.75, small: true, tiny: false))
                bubbles.append(Bubble(x: hx + 5 * k, y: hy, born: t + 0.02))
                bubbles.append(Bubble(x: hx - 4 * k, y: hy + 4 * k, born: t + 0.08))
                stamp(hx, hy, 2, 0.65)
            case .frog where d < 260 * k:
                f.kick = max(f.kick, 1.4)
                f.seekX = x; f.seekY = y; f.seekFrom = t + 0.06; f.seekUntil = t + 2.4
                rings.append(Ring(x: hx, y: hy, born: t, k: k * 0.85, small: true, tiny: false))
                stamp(hx, hy, 2, 0.6)
            case .turtle where d < 200 * k:
                f.kick = max(f.kick, 0.55)
                f.rise = min(1, f.rise + 0.45)
                rings.append(Ring(x: hx, y: hy, born: t, k: k * 0.75, small: true, tiny: false))
                stamp(hx, hy, 2, 0.55)
            case .axolotl where d < 260 * k:
                f.kick = max(f.kick, 0.9)
                f.seekX = x; f.seekY = y; f.seekFrom = t + 0.04; f.seekUntil = t + 3.0
                bubbles.append(Bubble(x: hx + 4 * k, y: hy - 3 * k, born: t + 0.03))
                bubbles.append(Bubble(x: hx - 5 * k, y: hy + 4 * k, born: t + 0.11))
            case .ray where d < 280 * k:
                f.rise = min(1, f.rise + 0.65)
                f.seekX = x; f.seekY = y; f.seekFrom = t + 0.08; f.seekUntil = t + 3.2
                stamp(hx, hy, 2, 0.45)
            default:
                break
            }
        }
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
        stepPerches(dt)
        stepRings()
        stepFood(dt)
    }

    // pond.js:828-837 From scratch: the shoal, then a few seconds of swimming.
    public func reset() {
        rosterLoaded = false
        lastClockByFish.removeAll()
        currentWallNow = nil
        fish = (0..<MOST).map { Fish($0) }
        rings.removeAll(); food.removeAll(); bubbles.removeAll()
        for i in 0..<nCells { wake[i] = 0; wakeTmp[i] = 0 }
        t = 0
        let n = count()
        for (i, f) in fish.enumerated() { f.seen = i < n ? 1 : 0 }
        for _ in 0..<90 { t += 1.0 / 30; step(1.0 / 30) }
        simT = 0; planAt = 0
    }

    // MARK: - Studio, Naming, Care & Rare Visitors

    /// Maps background pond slots to a cohesive natural mix of koi, small fish, and reactive pond creatures.
    private static func backgroundCreatureSpec(for index: Int) -> FishSpec? {
        let seed = Double(index * 97 + 13)
        switch index {
        case 3:
            return FishSpec(
                species: .minnow, pattern: .solid, finStyle: .short,
                length: 66, widthScale: 1.0, tailFlare: 1.0, hasBarbels: false, swimSpeed: 1.38,
                palettePreset: nil, baseColor: FishRGB(220, 226, 230), accentColor: FishRGB(198, 210, 216), spotColor: FishRGB(70, 76, 82),
                seed: seed
            )
        case 5:
            return FishSpec(
                species: .turtle, pattern: .striped, finStyle: .standard,
                length: 136, widthScale: 1.0, tailFlare: 1.0, hasBarbels: false, swimSpeed: 0.62,
                palettePreset: nil, baseColor: FishRGB(118, 134, 96), accentColor: FishRGB(74, 92, 62), spotColor: FishRGB(36, 44, 30),
                seed: seed
            )
        case 7:
            return FishSpec(
                species: .fantail, pattern: .kohaku, finStyle: .flowing,
                length: 102, widthScale: 1.0, tailFlare: 1.15, hasBarbels: false, swimSpeed: 0.84,
                palettePreset: "vermilion", seed: seed
            )
        case 8:
            return FishSpec(
                species: .axolotl, pattern: .tancho, finStyle: .standard,
                length: 148, widthScale: 1.0, tailFlare: 1.0, hasBarbels: true, swimSpeed: 1.04,
                palettePreset: nil, baseColor: FishRGB(246, 224, 224), accentColor: FishRGB(232, 126, 136), spotColor: FishRGB(92, 54, 64),
                seed: seed
            )
        case 9:
            return FishSpec(
                species: .crayfish, pattern: .striped, finStyle: .standard,
                length: 136, widthScale: 1.0, tailFlare: 1.08, hasBarbels: true, swimSpeed: 0.78,
                palettePreset: nil, baseColor: FishRGB(186, 86, 56), accentColor: FishRGB(132, 48, 32), spotColor: FishRGB(48, 22, 18),
                seed: seed
            )
        case 11:
            return FishSpec(
                species: .frog, pattern: .calico, finStyle: .standard,
                length: 108, widthScale: 1.0, tailFlare: 1.0, hasBarbels: false, swimSpeed: 1.18,
                palettePreset: nil, baseColor: FishRGB(122, 156, 98), accentColor: FishRGB(82, 114, 68), spotColor: FishRGB(38, 52, 32),
                seed: seed
            )
        case 12:
            return FishSpec(
                species: .ray, pattern: .sanke, finStyle: .flowing,
                length: 178, widthScale: 1.0, tailFlare: 1.0, hasBarbels: false, swimSpeed: 0.86,
                palettePreset: nil, baseColor: FishRGB(116, 136, 152), accentColor: FishRGB(78, 98, 118), spotColor: FishRGB(32, 42, 54),
                seed: seed
            )
        case 13:
            return FishSpec(
                species: .loach, pattern: .striped, finStyle: .short,
                length: 204, widthScale: 1.0, tailFlare: 1.0, hasBarbels: true, swimSpeed: 1.12,
                palettePreset: nil, baseColor: FishRGB(204, 194, 168), accentColor: FishRGB(116, 96, 68), spotColor: FishRGB(46, 38, 28),
                seed: seed
            )
        default:
            return nil
        }
    }

    /// Asked when a fish's tail leaves the left or right edge. Return true when another screen takes it.
    public var onDepart: ((Departure) -> Bool)?

    private func depart(_ f: Fish, movingRight: Bool) -> Bool {
        guard f.isCustom, !f.isPadFrog, let onDepart, onDepart(Departure(spec: f.spec, care: f.care, isCustom: f.isCustom, movingRight: movingRight, ny: f.ny, angle: f.a)) else { return false }
        f.departed = true
        return true
    }

    /// Places a fish that swam in from a neighbouring screen, head on the entry edge.
    public func arrive(_ d: Departure) {
        guard !fish.contains(where: { $0.id == d.spec.id }) else { return }
        let f = Fish(spec: d.spec, index: fish.count, care: d.care)
        f.isCustom = d.isCustom
        f.seen = 1
        f.a = d.angle
        f.nx = d.movingRight ? 0 : 1
        f.ny = clamp(d.ny, 0.04, 0.96)
        for j in 0..<N {
            f.nodes[j * 2] = Float(-jcos(f.a) * f.seg * Double(j))
            f.nodes[j * 2 + 1] = Float(-jsin(f.a) * f.seg * Double(j))
        }
        if let c = d.care { lastClockByFish[f.id] = currentWallNow ?? c.lastFedAt }
        fish.append(f)
    }

    public static func backgroundSpec(for slot: Int) -> FishSpec {
        var spec = backgroundCreatureSpec(for: slot) ?? Fish(slot).spec
        spec.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xB6, UInt8(clamping: slot)))
        return spec
    }

    public func loadRoster(custom: [FishSpec], backgroundSlots: [Int], care: [UUID: FishCareState]) {
        rosterLoaded = true
        lastClockByFish.removeAll()
        let activeVisitors = fish.filter(\.isRareVisitor)
        var next: [Fish] = []
        var idx = 0
        for spec in custom where spec.inPond {
            let c = care[spec.id] ?? (spec.name != nil ? FishCareState(lastFedAt: currentWallNow ?? Date().timeIntervalSince1970) : nil)
            let f = Fish(spec: spec, index: idx, care: c, isRareVisitor: false)
            f.isCustom = true
            f.seen = 1
            if let c { lastClockByFish[f.id] = currentWallNow ?? c.lastFedAt }
            next.append(f)
            idx += 1
        }
        for i in backgroundSlots where i >= 0 {
            let f: Fish
            if let bgSpec = Pond.backgroundCreatureSpec(for: i) {
                f = Fish(spec: bgSpec, index: i, care: nil, isRareVisitor: false)
            } else {
                f = Fish(i)
            }
            f.seen = 1
            next.append(f)
        }
        for v in activeVisitors {
            next.append(v)
        }
        fish = next
    }

    public func setPreviewFish(_ spec: FishSpec) {
        previewCentered = true
        rosterLoaded = true
        if fish.count == 1 && fish[0].isCustom && fish[0].id == spec.id {
            let f = fish[0]
            f.spec = spec
            f.variety = spec.pattern.rawValue
            f.colour = spec.palettePreset ?? "course"
            f.seed = spec.seed
            f.marks = markings(spec.pattern, spec.seed)
            f.L0 = spec.length
            f.seg = f.L0 / Double(N - 1)
            f.cruise = 28 * spec.swimSpeed
            f.depth = 0.88
            f.seen = 1
            return
        }
        loadRoster(custom: [spec], backgroundSlots: [], care: [:])
        if let f = fish.first {
            f.a = 0
            f.depth = 0.88
            f.cruise = 28 * spec.swimSpeed
            f.nx = clamp(0.5 + (f.L0 * K * 0.42) / max(1, vw), 0.25, 0.85)
            f.ny = 0.50
            for j in 0..<N {
                f.nodes[j * 2] = Float(-f.seg * Double(j))
                f.nodes[j * 2 + 1] = 0
            }
        }
    }

    public func careByFishId() -> [UUID: FishCareState] {
        var out: [UUID: FishCareState] = [:]
        for f in fish where f.spec.name != nil {
            if let c = f.care { out[f.id] = c }
        }
        return out
    }

    private func snapshot(for f: Fish) -> FishSnapshot {
        let hx = headX(f), hy = headY(f)
        let cx = hx + (Double(f.nodes[6]) + Double(f.nodes[8])) * 0.5 * K
        let cy = hy + (Double(f.nodes[7]) + Double(f.nodes[9])) * 0.5 * K
        let L = f.L0 * K
        let profile = f.spec.species.profile
        let bandHalfH = 14.0
        var sideMinX = cx - 18.0
        var sideMaxX = cx + 18.0
        for n in 0..<N {
            let nx = hx + Double(f.nodes[n * 2]) * K
            let ny = hy + Double(f.nodes[n * 2 + 1]) * K
            let s = Double(n) / Double(N - 1)
            let rBody = s <= profile.bodyEnd
                ? halfW(s, profile: profile, widthScale: f.spec.widthScale, fatness: f.fatness)
                : tailW(s, profile: profile, tailFlare: f.spec.tailFlare)
            let finAllowance = (s >= 0.15 && s <= 0.48)
                ? (profile.pecReach * f.spec.finStyle.reachMultiplier * 0.72)
                : 0.0
            let rNode = max(rBody, finAllowance) * L + 4.0
            if abs(ny - cy) <= rNode + bandHalfH {
                sideMinX = min(sideMinX, nx - rNode)
                sideMaxX = max(sideMaxX, nx + rNode)
            }
        }
        return FishSnapshot(
            id: f.id,
            name: f.spec.name,
            headX: hx,
            headY: hy,
            centerX: cx,
            centerY: cy,
            sideMinX: sideMinX,
            sideMaxX: sideMaxX,
            isRareVisitor: f.isRareVisitor,
            rareId: f.spec.rareId,
            hunger: f.care?.hunger ?? 0.0,
            fatness: f.fatness,
            species: f.spec.species
        )
    }

    public func fishSnapshots() -> [FishSnapshot] {
        fish.filter { $0.seen > 0.05 }.map { snapshot(for: $0) }
    }

    public func hitTest(x: Double, y: Double, radiusPad: Double = 18) -> FishSnapshot? {
        let visible = fish.filter { $0.seen > 0.05 && !$0.isPadFrog }
        let ordered = visible.sorted { a, b in
            if a.isRareVisitor != b.isRareVisitor { return a.isRareVisitor && !b.isRareVisitor }
            return a.depth > b.depth
        }
        let k = K
        for f in ordered {
            let hx = headX(f), hy = headY(f), L = f.L0 * k
            let profile = f.spec.species.profile
            for n in 0..<(N - 1) {
                let ax = hx + Double(f.nodes[n * 2]) * k
                let ay = hy + Double(f.nodes[n * 2 + 1]) * k
                let bx = hx + Double(f.nodes[(n + 1) * 2]) * k
                let by = hy + Double(f.nodes[(n + 1) * 2 + 1]) * k
                let sx = bx - ax, sy = by - ay
                var len2 = sx * sx + sy * sy
                if len2 == 0 { len2 = 1 }
                let u = clamp(((x - ax) * sx + (y - ay) * sy) / len2, 0, 1)
                let d = hypot(x - (ax + sx * u), y - (ay + sy * u))
                let s = (Double(n) + u) / Double(N - 1)
                let rBody = s <= profile.bodyEnd
                    ? halfW(s, profile: profile, widthScale: f.spec.widthScale, fatness: f.fatness)
                    : tailW(s, profile: profile, tailFlare: f.spec.tailFlare)
                if d <= rBody * L + radiusPad {
                    return snapshot(for: f)
                }
            }
        }
        return nil
    }

    private func hungerCurve(_ elapsed: TimeInterval) -> Double {
        let h = max(0, elapsed) / 3600.0
        if h <= 6 { return (h / 6.0) * 0.35 }
        if h <= 12 { return 0.35 + ((h - 6.0) / 6.0) * 0.40 }
        if h <= 24 { return 0.75 + ((h - 12.0) / 12.0) * 0.25 }
        return 1.0
    }

    public func applyWallClock(now: TimeInterval) {
        guard now.isFinite else { return }
        currentWallNow = now
        for f in fish where f.spec.name != nil {
            var c = f.care ?? FishCareState(lastFedAt: now, hunger: 0.0, fatness: 0.0)
            let prev = lastClockByFish[f.id] ?? c.lastFedAt
            if now > prev {
                let prevElapsed = max(0, prev - c.lastFedAt)
                let nowElapsed = max(0, now - c.lastFedAt)
                let dh = hungerCurve(nowElapsed) - hungerCurve(prevElapsed)
                c.hunger = clamp(c.hunger + max(0, dh), 0, 1)

                let decayStart = max(prev, c.lastFedAt + 1800.0)
                if now > decayStart {
                    let decayDt = now - decayStart
                    c.fatness = clamp(c.fatness - decayDt / (18.0 * 3600.0), 0, 1)
                }
                lastClockByFish[f.id] = now
            } else {
                c.hunger = clamp(c.hunger, 0, 1)
                c.fatness = clamp(c.fatness, 0, 1)
            }
            f.care = c
        }
    }

    public func recordNamedMeal(id: UUID, now: TimeInterval) {
        guard now.isFinite, let f = fish.first(where: { $0.id == id }), f.spec.name != nil else { return }
        var c = f.care ?? FishCareState(lastFedAt: now, hunger: 0.0, fatness: 0.0)
        if c.hunger < 0.15 {
            c.fatness = clamp(c.fatness + 0.12, 0, 1)
        }
        c.hunger = clamp(c.hunger - 0.18, 0, 1)
        c.lastFedAt = now
        f.care = c
        lastClockByFish[f.id] = now
    }

    @discardableResult
    public func nameFish(id: UUID, name: String?) -> FishSpec? {
        guard let f = fish.first(where: { $0.id == id }) else { return nil }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (trimmed?.isEmpty == true) ? nil : trimmed
        f.spec.name = finalName
        if let finalName, !finalName.isEmpty {
            f.isCustom = true
            if f.care == nil {
                let now = currentWallNow ?? Date().timeIntervalSince1970
                f.care = FishCareState(lastFedAt: now, hunger: 0.0, fatness: 0.0)
                lastClockByFish[f.id] = now
            }
        } else {
            f.care = nil
            lastClockByFish[f.id] = nil
        }
        return f.spec
    }

    public func feedFishDirectly(id: UUID) {
        guard !paused, vw > 0, vh > 0, let f = fish.first(where: { $0.id == id }) else { return }
        let hx = clamp(headX(f), 8, max(8, vw - 8))
        let hy = clamp(headY(f), 8, max(8, vh - 8))
        f.fullUntil = min(f.fullUntil, t)
        let k = K
        let seed = Double(toInt32(jsRound(t * 1000) * 7919) ^ toInt32(jsRound(hx) * 31 + jsRound(hy) * 17))
        for j in 0..<3 {
            let jd = Double(j)
            let ang = jd * (Double.pi * 2 / 3) + h2(seed, jd) * 0.6
            let dist = (6 + 10 * h2(seed, jd + 5)) * k
            let tx = clamp(hx + jcos(ang) * dist, 6, vw - 6)
            let ty = clamp(hy + jsin(ang) * dist, 6, vh - 6)
            let born = t + jd * 0.015
            food.append(Pellet(x0: hx, y0: hy, x: tx, y: ty, born: born, land: born + 0.16, seed: seed + jd * 131))
        }
        while food.count > 90 { food.removeFirst() }
    }

    public func tickRareSchedule(activeDt: Double, state: inout SavedPondState) -> RareFishDef? {
        if fish.contains(where: \.isRareVisitor) { return nil }
        let uncaught = RareCatalog.all.filter { state.caughtRare[$0.id] == nil }
        if uncaught.isEmpty { return nil }
        let dt = max(0, activeDt)
        let testMode = ProcessInfo.processInfo.environment["KOI_RARE_TEST"] == "1"
        let target = testMode ? 5.0 : state.nextRareTargetSeconds
        state.activeSecondsSinceRare += dt
        guard state.activeSecondsSinceRare >= target else { return nil }
        state.activeSecondsSinceRare = 0
        state.nextRareTargetSeconds = testMode ? 5.0 : Double.random(in: 3600...10800)
        // Weight by rarity tier (Tier 1 more frequent than Tier 3)
        var pool: [RareFishDef] = []
        for def in uncaught {
            let w = def.rarityTier == 1 ? 4 : (def.rarityTier == 2 ? 2 : 1)
            for _ in 0..<w { pool.append(def) }
        }
        return pool.randomElement()
    }

    public func spawnRareVisitor(_ def: RareFishDef) {
        if fish.contains(where: { $0.isRareVisitor && $0.spec.rareId == def.id }) { return }
        var spec = def.baseSpec
        spec.shimmer = true
        spec.inPond = true
        let f = Fish(spec: spec, index: fish.count, care: nil, isRareVisitor: true)
        f.seen = 1.0
        let fromLeft = h2(spec.seed, jsRound(t * 10)) < 0.5
        f.visitorDir = fromLeft ? 1.0 : -1.0
        f.a = fromLeft ? 0.0 : Double.pi
        let margin = (f.L0 * K * 0.9) / max(1, vw)
        f.nx = fromLeft ? -margin : 1.0 + margin
        f.ny = 0.24 + 0.52 * h2(spec.seed, 17)
        f.depth = 0.88
        for j in 0..<N {
            f.nodes[j * 2] = Float(-jcos(f.a) * f.seg * Double(j))
            f.nodes[j * 2 + 1] = Float(-jsin(f.a) * f.seg * Double(j))
        }
        fish.append(f)
    }

    @discardableResult
    public func catchRareVisitor(id: UUID, state: inout SavedPondState) -> FishSpec? {
        guard let f = fish.first(where: { $0.id == id && $0.isRareVisitor }) else { return nil }
        guard f.spec.rareId != nil else { return nil }
        var trophy = f.spec
        trophy.inPond = true
        let ok = state.recordCaughtRare(trophy, at: currentWallNow ?? Date().timeIntervalSince1970)
        if !ok {
            fish.removeAll { $0.id == id }
            return nil
        }
        f.isRareVisitor = false
        f.isCustom = true
        f.spec = trophy
        let hx = headX(f), hy = headY(f)
        rings.append(Ring(x: hx, y: hy, born: t, k: K * 1.1, small: false, tiny: false))
        stamp(hx, hy, 2, 0.85)
        for j in 0..<8 {
            let jd = Double(j)
            let ang = jd * (Double.pi * 2 / 8)
            let dist = (10 + 18 * h2(f.seed, jd)) * K
            bubbles.append(Bubble(x: hx + jcos(ang) * dist, y: hy + jsin(ang) * dist, born: t + jd * 0.05))
        }
        return trophy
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
