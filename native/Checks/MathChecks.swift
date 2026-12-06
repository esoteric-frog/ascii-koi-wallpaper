import Foundation
import KoiEngine

nonisolated(unsafe) var valuesCache: J?
func values() -> J {
    if let v = valuesCache { return v }
    valuesCache = loadJ("values.json")
    return valuesCache!
}
func dbl(_ a: J) -> Double { a.d }

func registerMath() {
    check("math.h2") {
        var bad = 0
        for row in values()["h2"].arr.map(\.arr) {
            let r = h2(dbl(row[0]), dbl(row[1]))
            if r != dbl(row[2]) { bad += 1; if bad < 5 { print("    h2(\(row[0]),\(row[1])) = \(r) want \(row[2])") } }
        }
        expect(bad == 0, "\(bad) h2 mismatches")
    }
    check("math.noise") {
        var bad = 0
        for row in values()["noise"].arr.map(\.arr) {
            let r = noise(dbl(row[0]), dbl(row[1]), dbl(row[2]))
            if r != dbl(row[3]) { bad += 1; if bad < 5 { print("    noise \(row) got \(r)") } }
        }
        expect(bad == 0, "\(bad) noise mismatches")
    }
    check("math.seeded") {
        for (i, want) in values()["seeded"].arr.map(\.arr).enumerated() {
            let r = seeded("koi\(i)")
            for (j, w) in want.enumerated() { let got = r(); expect(got == dbl(w), "koi\(i)[\(j)] \(got) want \(w)") }
        }
    }
    check("math.libm") {
        // sin cos atan2 hypot exp pow(0.85) pow(2.2) sqrt hypot3: JavaScriptCore against Darwin
        var bad = [Int](repeating: 0, count: 9)
        for row in values()["libm"].arr.map(\.arr) {
            let a = dbl(row[0]), b = dbl(row[1])
            let got = [jsin(a), jcos(a), atan2(a, b), hypot(a, b), exp(b / 100), pow(abs(b), 0.85), pow(abs(a), 2.2), abs(a).squareRoot(), 0]
            for k in 0..<8 where got[k] != dbl(row[k + 2]) { bad[k] += 1 }
        }
        print("    libm mismatches [sin cos atan2 hypot exp pow.85 pow2.2 sqrt]: \(bad)")
        expect(bad[0...7].allSatisfy { $0 == 0 }, "libm differs: \(bad)")
    }
}
