import Foundation

// Koi body, as fractions of length: s runs from snout (0) to tail tip (1). pond.js:51-127.

let BODY_END = 0.76
// pond.js:53-55
@inline(__always) public func halfW(_ s: Double) -> Double {
    s < 0.1 ? 0.118 * pow(jsin(s / 0.1 * Double.pi / 2), 0.6)
        : s < 0.3 ? 0.118 + 0.02 * sstep(0.1, 0.3, s)
        : 0.03 + 0.108 * (1 - sstep(0.3, BODY_END, s))
}
public func halfW(_ s: Double, profile: FishProfile, widthScale: Double, fatness: Double, shapeMode: Int = 0) -> Double {
    let base: Double
    if shapeMode == 1 {
        // Pond Turtle: narrow outstretched head, neck pinch, wide oval domed shell, tiny tail
        if s < 0.14 {
            base = profile.snoutWidth * pow(max(0, jsin(s / 0.14 * Double.pi)), 0.55)
        } else if s < 0.21 {
            base = 0.044
        } else if s <= 0.84 {
            let u = (s - 0.21) / 0.63
            base = profile.midWidth * pow(max(0, jsin(u * Double.pi)), 0.56)
        } else if s <= profile.bodyEnd {
            let u = (s - 0.84) / max(0.01, profile.bodyEnd - 0.84)
            base = 0.024 * max(0, 1.0 - u)
        } else {
            base = 0
        }
    } else if shapeMode == 2 {
        // Pond Frog: broad rounded snout, plump tailless torso
        if s < 0.24 {
            base = profile.snoutWidth * pow(max(0, jsin(s / 0.24 * Double.pi / 2)), 0.65)
        } else if s <= profile.bodyEnd {
            let u = clamp((s - 0.08) / max(0.01, profile.bodyEnd - 0.08), 0, 1)
            base = profile.midWidth * pow(max(0, jsin(u * Double.pi)), 0.55)
        } else {
            base = 0
        }
    } else if shapeMode == 3 {
        // Pond Crayfish: pointed rostrum, solid carapace, segmented tapering abdomen
        if s < 0.14 {
            base = profile.snoutWidth * pow(max(0, jsin(s / 0.14 * Double.pi / 2)), 0.8)
        } else if s < 0.44 {
            base = profile.midWidth
        } else if s <= profile.bodyEnd {
            let u = (s - 0.44) / max(0.01, profile.bodyEnd - 0.44)
            let segWave = 0.88 + 0.12 * jsin(s * 56.0)
            base = (0.098 - 0.046 * u) * segWave
        } else {
            base = 0
        }
    } else {
        base = s < 0.1 ? profile.snoutWidth * pow(jsin(s / 0.1 * Double.pi / 2), 0.6)
            : s < 0.3 ? profile.snoutWidth + (profile.midWidth - profile.snoutWidth) * sstep(0.1, 0.3, s)
            : 0.03 + (profile.midWidth - 0.03) * (1 - sstep(0.3, profile.bodyEnd, s))
    }
    if fatness <= 0 { return base * widthScale }
    let headFade = sstep(0.05, 0.20, s)
    let tailFade = 1.0 - sstep(0.48, profile.bodyEnd, s)
    let maxBulge: Double = (shapeMode == 1 || shapeMode == 3) ? 0.16
        : (shapeMode == 2 || profile.midWidth >= 0.18) ? 0.28
        : 0.40
    let belly = 1.0 + fatness * maxBulge * headFade * tailFade
    return base * widthScale * belly
}
// pond.js:56
@inline(__always) public func tailW(_ s: Double) -> Double { 0.028 + 0.165 * pow(sstep(0.72, 1, s), 0.85) }
public func tailW(_ s: Double, profile: FishProfile, tailFlare: Double) -> Double {
    (profile.tailBase + profile.tailWidth * pow(sstep(profile.tailStart, 1, s), 0.85)) * tailFlare
}

/// pond.js:57 `hit`: 1 body, 2 fin, 3 eye, 4 ridge, 5 barbel
public struct Hit { public var kind = 0; public var across = 0.0; public var rs = 1.0; public var ra = 0.0; public init() {} }

/// The trig and root of one fin, which pond.js recomputes on every call; the values are the same each time.
public struct FinShape {
    let ra, ca, sa, reach, width: Double
    init(_ rootS: Double, _ angle: Double, _ reach: Double, _ width: Double) {
        ra = halfW(rootS) * 0.85; ca = jcos(angle); sa = jsin(angle); self.reach = reach; self.width = width
    }
    init(_ rootS: Double, _ angle: Double, _ reach: Double, _ width: Double, profile: FishProfile, widthScale: Double, fatness: Double, shapeMode: Int = 0) {
        ra = halfW(rootS, profile: profile, widthScale: widthScale, fatness: fatness, shapeMode: shapeMode) * 0.85
        ca = jcos(angle); sa = jsin(angle); self.reach = reach; self.width = width
    }
}
/// The two fins of classify() for one flare value.
public struct Fins {
    let pec: FinShape, pel: FinShape, flare: Double
    /// 0 = a frog swimming, legs out behind; 1 = a frog sitting, legs folded at its sides.
    var tuck = 0.0
    public init(flare: Double) {
        self.flare = flare
        pec = FinShape(0.2, 0.9 + 0.45 * (flare - 1), 0.07 * flare, 0.038)
        pel = FinShape(0.47, 0.75, 0.038, 0.019)
    }
    public init(flare: Double, profile: FishProfile, finStyle: FinStyle, widthScale: Double, fatness: Double, shapeMode: Int = 0, tuck: Double = 0) {
        self.flare = flare
        self.tuck = tuck
        let rm = finStyle.reachMultiplier
        let wm = finStyle.widthMultiplier
        let pecAngle = lerp(shapeMode == 1 ? (1.35 + 0.35 * (flare - 1)) : (0.9 + 0.45 * (flare - 1)), 2.0, tuck)
        let pelAngle = shapeMode == 1 ? 0.55 : 0.75
        pec = FinShape(profile.pecRoot, pecAngle, profile.pecReach * rm * flare, profile.pecWidth * wm, profile: profile, widthScale: widthScale, fatness: fatness, shapeMode: shapeMode)
        pel = FinShape(profile.pelRoot, pelAngle, profile.pelReach * rm, profile.pelWidth * wm, profile: profile, widthScale: widthScale, fatness: fatness, shapeMode: shapeMode)
    }
}
@inline(__always) func fin(_ s: Double, _ a: Double, _ rootS: Double, _ f: FinShape, _ hit: inout Hit) -> Bool {
    let ra = f.ra, ca = f.ca, sa = f.sa, reach = f.reach, width = f.width
    if reach <= 0 || width <= 0 { return false }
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
public func classify(
    _ s: Double, _ a: Double, _ past: Double, _ fins: Fins, _ ahead: Double, _ lateral: Double,
    profile: FishProfile, widthScale: Double, fatness: Double, tailFlare: Double, hasBarbels: Bool, shapeMode: Int = 0, _ hit: inout Hit
) -> Bool {
    let flare = fins.flare
    hit.kind = 0; hit.across = 1; hit.rs = 1; hit.ra = 0
    let barbelLen = hasBarbels ? (profile.barbelLen > 0 ? profile.barbelLen : 0.05) : 0
    if ahead > 0 {
        if shapeMode == 3 {
            // Crayfish curved front pincer claws + sweeping antennae
            if ahead < 0.22 {
                let clawLat = 0.062 + 0.078 * jsin(ahead / 0.22 * Double.pi)
                let clawW = ahead > 0.08 ? 0.030 : 0.018
                if abs(lateral - clawLat) < clawW {
                    hit.kind = 1
                    hit.across = abs(lateral - clawLat) / clawW
                    return true
                }
            }
            if barbelLen > 0 && ahead < barbelLen && abs(lateral - (0.030 + ahead * 0.92)) < 0.013 {
                hit.kind = 5; return true
            }
            return false
        }
        if barbelLen > 0 && ahead < barbelLen && abs(lateral - (0.042 + ahead * 0.75)) < 0.015 {
            hit.kind = 5; return true
        }
        return false
    }
    let maxW = max(0.03, profile.maxHalfWidth) * widthScale * (1.0 + fatness * 0.55) + 0.001
    if s <= profile.bodyEnd && a <= maxW, case let w = halfW(s, profile: profile, widthScale: widthScale, fatness: fatness, shapeMode: shapeMode), w > 0, a <= w {
        hit.across = a / w
        let isEye: Bool
        if profile.eyeScale <= 0 {
            isEye = false
        } else if shapeMode == 1 {
            isEye = s > 0.04 && s < 0.085 && hit.across > 0.50 && hit.across < 0.88
        } else if shapeMode == 2 {
            isEye = s > 0.075 && s < 0.145 && hit.across > 0.56 && hit.across < 0.92
        } else if profile.eyeScale == 1.0 {
            isEye = s > 0.056 && s < 0.084 && hit.across > 0.5 && hit.across < 0.78
        } else {
            isEye = abs(s - 0.07) < 0.014 * profile.eyeScale && abs(hit.across - 0.64) < 0.14 * profile.eyeScale
        }
        let isRidge = profile.hasRidge && s > 0.3 && s < 0.6 && hit.across < 0.13
        hit.kind = isEye ? 3 : isRidge ? 4 : 1
        return true
    }
    if shapeMode == 2, fins.tuck > 0 {
        return foldedLeg(s, a, fins.tuck, widthScale, &hit) || fin(s, a, profile.pecRoot, fins.pec, &hit)
    }
    if shapeMode == 2 {
        // Frog trailing V-shaped webbed hind kick legs (no fish tail)
        if s > 0.54 && s <= 0.96 && past <= 0 {
            let u = (s - 0.54) / 0.42
            let legA = (0.052 + u * 0.135) * tailFlare * (0.9 + 0.12 * flare)
            let legW = (s > 0.78 ? 0.044 : 0.028) * widthScale
            if abs(a - legA) <= legW {
                hit.kind = s > 0.78 ? 2 : 1
                hit.across = abs(a - legA) / legW
                hit.rs = 1; hit.ra = u * 0.6
                return true
            }
        }
        return fin(s, a, profile.pecRoot, fins.pec, &hit)
    }
    if s > profile.tailStart - 0.02 && past <= 0 && (profile.tailBase > 0 || profile.tailWidth > 0) {
        let tw = tailW(s, profile: profile, tailFlare: tailFlare) * flare
        if a <= tw && s <= (1.0 - profile.tailFork) + profile.tailFork * (a / tw) {
            hit.kind = 2; hit.rs = 1; hit.ra = (a / tw) * 0.8; return true
        }
    }
    if fin(s, a, profile.pecRoot, fins.pec, &hit) { return true }
    if profile.hasPelvic && fins.pel.reach > 0 && fins.pel.width > 0 {
        return fin(s, a, profile.pelRoot, fins.pel, &hit)
    }
    return false
}

private let LEG_OUT: [(s: Double, a: Double)] = [(0.54, 0.052), (0.66, 0.091), (0.78, 0.129), (0.96, 0.187)]
private let LEG_IN: [(s: Double, a: Double)] = [(0.54, 0.08), (0.37, 0.25), (0.62, 0.20), (0.58, 0.285)]
private let LEG_W = [0.036, 0.030, 0.036]
/// A frog's hind leg (hip, knee, ankle, toes) between stretched out behind and folded at its side.
private func foldedLeg(_ s: Double, _ a: Double, _ tuck: Double, _ widthScale: Double, _ hit: inout Hit) -> Bool {
    for j in 0..<3 {
        let s0 = lerp(LEG_OUT[j].s, LEG_IN[j].s, tuck), a0 = lerp(LEG_OUT[j].a, LEG_IN[j].a, tuck)
        let ds = lerp(LEG_OUT[j + 1].s, LEG_IN[j + 1].s, tuck) - s0, da = lerp(LEG_OUT[j + 1].a, LEG_IN[j + 1].a, tuck) - a0
        let u = clamp(((s - s0) * ds + (a - a0) * da) / (ds * ds + da * da), 0, 1)
        let d = hypot(s - s0 - ds * u, a - a0 - da * u), w = LEG_W[j] * widthScale
        if d > w { continue }
        hit.kind = j == 2 ? 2 : 1; hit.across = d / w; hit.rs = ds; hit.ra = da
        return true
    }
    return false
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
    if variety == "sanke" || variety == "calico" {
        var j = 0
        while Double(j) < 4 + (r(50) * 3).rounded(.down) {
            black.append(Patch(s: 0.25 + r(60 + Double(j)) * 0.42, v: (r(70 + Double(j)) - 0.5) * 0.15, rs: 0.021, rv: 0.025)); j += 1
        }
    }
    return Marks(red: red, black: black)
}
public func markings(_ pattern: PatternStyle, _ seed: Double) -> Marks {
    switch pattern {
    case .solid, .striped:
        return Marks(red: [], black: [])
    case .kohaku, .sanke, .tancho, .calico:
        return markings(pattern.rawValue, seed)
    }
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
public func skin(seed: Double, marks: Marks, pattern: PatternStyle, _ s: Double, _ vn: Double, _ across: Double, bodyEnd: Double = 0.76) -> Int {
    if across > 0.9 || s > bodyEnd - 0.02 { return 0 }
    switch pattern {
    case .solid:
        return 1
    case .striped:
        if s < 0.11 { return 0 }
        let wob = (noise(s * 13 + seed, vn * 28, seed) - 0.5) * 0.65
        let band = jsin((s + wob * 0.03) * 44.0 + seed * 0.7)
        return band > 0.35 ? 2 : band > 0.05 ? 1 : 0
    case .calico:
        let wob = (noise(s * 13 + seed, vn * 28, seed) - 0.5) * 0.65
        for m in marks.black where inPatch(m, s, vn, wob) { return 2 }
        let mottle = noise(s * 24 + seed, vn * 38, seed + 3)
        if mottle > 0.78 { return 2 }
        for m in marks.red where inPatch(m, s, vn, wob) { return 1 }
        if mottle < 0.24 { return 1 }
        return 0
    case .kohaku, .sanke, .tancho:
        let wob = (noise(s * 13 + seed, vn * 28, seed) - 0.5) * 0.65
        for m in marks.black where inPatch(m, s, vn, wob) { return 2 }
        for m in marks.red where inPatch(m, s, vn, wob) { return 1 }
        return 0
    }
}

// pond.js:120-127
public let VARIETY = ["kohaku", "sanke", "kohaku", "sanke", "kohaku", "sanke", "kohaku", "sanke", "kohaku", "tancho", "sanke", "kohaku", "sanke", "kohaku"]
public let COLOURS = ["course", "vermilion", "gold", "sakura"]
let BEND = 0.42
@inline(__always) func room(_ w: Double, _ h: Double, _ most: Double) -> Double { clamp(max(w / 210, w * h / 85000), 3, most) }
func varietyOf(_ i: Int) -> String { i < VARIETY.count ? VARIETY[i] : (i % 2 != 0 ? "sanke" : "kohaku") }
