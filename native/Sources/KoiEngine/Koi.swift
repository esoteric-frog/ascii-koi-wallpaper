import Foundation

// Koi body, as fractions of length: s runs from snout (0) to tail tip (1). pond.js:51-127.

let BODY_END = 0.76
// pond.js:53-55
@inline(__always) public func halfW(_ s: Double) -> Double {
    s < 0.1 ? 0.118 * pow(jsin(s / 0.1 * Double.pi / 2), 0.6)
        : s < 0.3 ? 0.118 + 0.02 * sstep(0.1, 0.3, s)
        : 0.03 + 0.108 * (1 - sstep(0.3, BODY_END, s))
}
// pond.js:56
@inline(__always) public func tailW(_ s: Double) -> Double { 0.028 + 0.165 * pow(sstep(0.72, 1, s), 0.85) }

/// pond.js:57 `hit`: 1 body, 2 fin, 3 eye, 4 ridge, 5 barbel
public struct Hit { public var kind = 0; public var across = 0.0; public var rs = 1.0; public var ra = 0.0; public init() {} }

/// The trig and root of one fin, which pond.js recomputes on every call; the values are the same each time.
public struct FinShape {
    let ra, ca, sa, reach, width: Double
    init(_ rootS: Double, _ angle: Double, _ reach: Double, _ width: Double) {
        ra = halfW(rootS) * 0.85; ca = jcos(angle); sa = jsin(angle); self.reach = reach; self.width = width
    }
}
/// The two fins of classify() for one flare value.
public struct Fins {
    let pec: FinShape, pel: FinShape, flare: Double
    public init(flare: Double) {
        self.flare = flare
        pec = FinShape(0.2, 0.9 + 0.45 * (flare - 1), 0.07 * flare, 0.038)
        pel = FinShape(0.47, 0.75, 0.038, 0.019)
    }
}
@inline(__always) func fin(_ s: Double, _ a: Double, _ rootS: Double, _ f: FinShape, _ hit: inout Hit) -> Bool {
    let ra = f.ra, ca = f.ca, sa = f.sa, reach = f.reach, width = f.width
    let ds = s - rootS, da = a - ra
    let along = ds * ca + da * sa - reach, perp = -ds * sa + da * ca
    if pow(along / reach, 2) + pow(perp / width, 2) > 1 { return false }
    hit.kind = 2; hit.rs = ds; hit.ra = da
    return true
}
// pond.js:68-85
public func classify(_ s: Double, _ a: Double, _ past: Double, _ flare: Double, _ ahead: Double, _ lateral: Double, _ hit: inout Hit) -> Bool {
    classify(s, a, past, Fins(flare: flare), ahead, lateral, &hit)
}
@inline(__always) public func classify(_ s: Double, _ a: Double, _ past: Double, _ fins: Fins, _ ahead: Double, _ lateral: Double, _ hit: inout Hit) -> Bool {
    let flare = fins.flare
    hit.kind = 0; hit.across = 1; hit.rs = 1; hit.ra = 0
    if ahead > 0 {
        if ahead < 0.05 && abs(lateral - (0.042 + ahead * 0.75)) < 0.015 { hit.kind = 5; return true }
        return false
    }
    // halfW never exceeds 0.138 (pond.js:53-55), so a point further out skips the pow/sin of halfW;
    // the answer is the same.
    if s <= BODY_END && a <= 0.1381, case let w = halfW(s), a <= w {
        hit.across = a / w
        hit.kind = s > 0.056 && s < 0.084 && hit.across > 0.5 && hit.across < 0.78 ? 3 : s > 0.3 && s < 0.6 && hit.across < 0.13 ? 4 : 1
        return true
    }
    if s > 0.7 && past <= 0 {
        let tw = tailW(s) * flare
        if a <= tw && s <= 0.88 + 0.12 * (a / tw) { hit.kind = 2; hit.rs = 1; hit.ra = (a / tw) * 0.8; return true }
    }
    return fin(s, a, 0.2, fins.pec, &hit) || fin(s, a, 0.47, fins.pel, &hit)
}

public struct Patch: Equatable {
    public var s, v, rs, rv: Double
    public init(s: Double, v: Double, rs: Double, rv: Double) { self.s = s; self.v = v; self.rs = rs; self.rv = rv }
}
public struct Marks { public var red: [Patch]; public var black: [Patch] }

// pond.js:88-106 markings: kohaku (red saddles), sanke (plus black spots), tancho (red crown)
public func markings(_ variety: String, _ seed: Double) -> Marks {
    let r = { (j: Double) in h2(seed, j) }
    if variety == "tancho" { return Marks(red: [Patch(s: 0.1, v: 0, rs: 0.052, rv: 0.06)], black: []) }
    var red: [Patch] = []
    if r(1) < 0.85 { red.append(Patch(s: 0.09, v: (r(2) - 0.5) * 0.03, rs: 0.05 + r(3) * 0.03, rv: 0.1)) }
    let n = r(4) < 0.25 ? 3 : 2, GAP = 0.05
    var w: [Double] = []
    for j in 0..<n { w.append(0.5 + r(30 + Double(j))) }
    let unit = (0.45 - GAP * Double(n - 1)) / w.reduce(0, +)
    var at = 0.23
    for j in 0..<n {
        let rs = unit * w[j] / 2
        red.append(Patch(s: at + rs, v: (j % 2 != 0 ? 1 : -1) * (0.022 + r(20 + Double(j)) * 0.018), rs: rs * 0.95, rv: 0.065 + rs * 0.3 + r(40 + Double(j)) * 0.02))
        at += rs * 2 + GAP
    }
    var black: [Patch] = []
    if variety == "sanke" {
        var j = 0
        while Double(j) < 4 + (r(50) * 3).rounded(.down) {
            black.append(Patch(s: 0.25 + r(60 + Double(j)) * 0.42, v: (r(70 + Double(j)) - 0.5) * 0.15, rs: 0.021, rv: 0.025)); j += 1
        }
    }
    return Marks(red: red, black: black)
}
// pond.js:107
@inline(__always) func inPatch(_ m: Patch, _ s: Double, _ vn: Double, _ wob: Double) -> Bool {
    pow((s - m.s) / m.rs, 2) + pow((vn - m.v) / m.rv, 2) < 1 + wob
}
// pond.js:108-114
public func skin(seed: Double, marks: Marks, _ s: Double, _ vn: Double, _ across: Double) -> Int {
    if across > 0.9 || s > 0.74 { return 0 }
    let wob = (noise(s * 13 + seed, vn * 28, seed) - 0.5) * 0.65
    for m in marks.black where inPatch(m, s, vn, wob) { return 2 }
    for m in marks.red where inPatch(m, s, vn, wob) { return 1 }
    return 0
}

// pond.js:120-127
public let VARIETY = ["kohaku", "sanke", "kohaku", "sanke", "kohaku", "sanke", "kohaku", "sanke", "kohaku", "tancho", "sanke", "kohaku", "sanke", "kohaku"]
public let COLOURS = ["course", "vermilion", "gold", "sakura"]
let BEND = 0.42
@inline(__always) func room(_ w: Double, _ h: Double, _ most: Double) -> Double { clamp(max(w / 210, w * h / 85000), 3, most) }
func varietyOf(_ i: Int) -> String { i < VARIETY.count ? VARIETY[i] : (i % 2 != 0 ? "sanke" : "kohaku") }
