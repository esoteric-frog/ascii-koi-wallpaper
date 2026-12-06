import Foundation

// Small maths, ported from src/pond.js:28-49. JavaScript number semantics are kept exactly:
// `x | 0` is toInt32, Math.imul is a wrapping Int32 multiply, `>>>` is an unsigned shift.

/// JS ToInt32 (`v | 0`): truncate toward zero, then wrap modulo 2^32.
@inline(__always) public func toInt32(_ v: Double) -> Int32 {
    if !v.isFinite { return 0 }
    if v >= -2147483648 && v < 2147483648 { return Int32(v.rounded(.towardZero)) }
    var m = v.rounded(.towardZero).truncatingRemainder(dividingBy: 4294967296)
    if m < 0 { m += 4294967296 }
    return Int32(bitPattern: UInt32(m))
}
/// JS Math.round: the nearest integer, halves toward +infinity.
@inline(__always) public func jsRound(_ v: Double) -> Double {
    let f = v.rounded(.down)
    return v - f >= 0.5 ? f + 1 : f
}
@inline(__always) func imul(_ a: Int32, _ b: Int32) -> Int32 { a &* b }
@inline(__always) func ushr(_ a: Int32, _ n: UInt32) -> Int32 { Int32(bitPattern: UInt32(bitPattern: a) >> n) }

// pond.js:28
@inline(__always) public func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : v > b ? b : v }
// pond.js:29
@inline(__always) public func sstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let k = clamp((x - a) / (b - a), 0, 1); return k * k * (3 - 2 * k)
}
// pond.js:30
@inline(__always) public func lerp(_ a: Double, _ b: Double, _ e: Double) -> Double { a + (b - a) * e }
// pond.js:31
@inline(__always) public func h2(_ a: Double, _ b: Double) -> Double { h2i(toInt32(a), toInt32(b)) }
@inline(__always) public func h2i(_ a: Int32, _ b: Int32) -> Double {
    var x = imul(a, 0x27d4eb2d) ^ imul(b, 0x165667b1)
    x = imul(x ^ ushr(x, 15), Int32(bitPattern: 0x85ebca6b))
    x ^= ushr(x, 13)
    x = imul(x, Int32(bitPattern: 0xc2b2ae35))
    return Double(UInt32(bitPattern: x ^ ushr(x, 16))) / 4294967296
}
// pond.js:32-36
@inline(__always) public func noise(_ x: Double, _ y: Double, _ seed: Double) -> Double {
    let xi = x.rounded(.down), yi = y.rounded(.down), u = sstep(0, 1, x - xi), v = sstep(0, 1, y - yi)
    let a = h2(xi + seed * 131, yi), b = h2(xi + 1 + seed * 131, yi), c = h2(xi + seed * 131, yi + 1), d = h2(xi + 1 + seed * 131, yi + 1)
    return lerp(lerp(a, b, u), lerp(c, d, u), v)
}
/// A colour as three doubles (SIMD: no heap allocation; each lane does the same IEEE operation as the JS array maths).
/// noise() with its four corner hashes kept for the next call: neighbouring cells usually share a lattice
/// square, and then the hashes are the same numbers. The result is identical to noise().
public struct NoiseCache {
    var xi = Double.nan, yi = Double.nan, a = 0.0, b = 0.0, c = 0.0, d = 0.0
    public init() {}
    @inline(__always) public mutating func noise(_ x: Double, _ y: Double, _ seed: Double) -> Double {
        let xi = x.rounded(.down), yi = y.rounded(.down), u = sstep(0, 1, x - xi), v = sstep(0, 1, y - yi)
        if xi != self.xi || yi != self.yi {
            self.xi = xi; self.yi = yi
            a = h2(xi + seed * 131, yi); b = h2(xi + 1 + seed * 131, yi); c = h2(xi + seed * 131, yi + 1); d = h2(xi + 1 + seed * 131, yi + 1)
        }
        return lerp(lerp(a, b, u), lerp(c, d, u), v)
    }
}
public typealias RGB = SIMD3<Double>
// pond.js:37
public func rgb(_ hex: String) -> RGB {
    var s = hex.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    let n = s.count == 6 ? Int(s, radix: 16) ?? 0 : 0
    return RGB(Double(n >> 16), Double((n >> 8) & 255), Double(n & 255))
}
// pond.js:38-39
@inline(__always) public func mixC(_ a: RGB, _ b: RGB, _ k: Double) -> RGB { a + (b - a) * k }
@inline(__always) public func mul(_ c: RGB, _ k: Double) -> RGB { c * k }
// pond.js:40
@inline(__always) public func pack(_ c: RGB) -> UInt32 {
    @inline(__always) func ch(_ v: Double) -> UInt32 { UInt32(clamp(Double(toInt32(v)), 0, 255)) }
    return (ch(c[0]) << 16) | (ch(c[1]) << 8) | ch(c[2])
}
@inline(__always) public func pack3(_ r: Double, _ g: Double, _ b: Double) -> UInt32 {
    @inline(__always) func ch(_ v: Double) -> UInt32 { UInt32(clamp(Double(toInt32(v)), 0, 255)) }
    return (ch(r) << 16) | (ch(g) << 8) | ch(b)
}
// pond.js:45-49 Deterministic randomness.
public func seeded(_ str: String) -> () -> Double {
    var h = toInt32(2166136261)
    for c in str.utf16 { h = imul(h ^ Int32(c), 16777619) }
    return {
        h = imul(h ^ ushr(h, 15), Int32(bitPattern: 2246822507))
        h = imul(h ^ ushr(h, 13), Int32(bitPattern: 3266489909))
        h ^= ushr(h, 16)
        return Double(UInt32(bitPattern: h)) / 4294967296
    }
}

// libm calls kept apart: with -O, LLVM fuses sin(x) and cos(x) of one x into __sincos_stret,
// whose last bit can differ from sin(), so JavaScriptCore (which calls sin and cos) would not match.
@inline(never) public func jsin(_ x: Double) -> Double { Foundation.sin(x) }
@inline(never) public func jcos(_ x: Double) -> Double { Foundation.cos(x) }
