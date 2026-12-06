import Foundation
import KoiEngine

/// A recorded canvas call: [m, glyph, x, y, w, h, alpha, fill, font]
func recordedOp(_ c: J) -> DrawOp {
    var hex = c[7].str; if hex.hasPrefix("#") { hex.removeFirst() }
    let rgb = UInt32(hex, radix: 16) ?? 0xdeadbeef
    if c[0].str == "fillRect" { return .rect(x: c[2].d, y: c[3].d, w: c[4].d, h: c[5].d, alpha: c[6].d, rgb: rgb) }
    var font = c[8].str.components(separatedBy: " \"").first ?? ""
    if font.hasPrefix("bold ") { font = "700 " + font.dropFirst(5) }
    return .text(glyph: c[1].str, x: c[2].d, y: c[3].d, alpha: c[6].d, rgb: rgb, font: font)
}

func same(_ a: DrawOp, _ b: DrawOp, _ tol: Double) -> Bool {
    func eq(_ x: Double, _ y: Double) -> Bool { abs(x - y) <= tol }
    switch (a, b) {
    case let (.rect(x1, y1, w1, h1, a1, c1), .rect(x2, y2, w2, h2, a2, c2)):
        return eq(x1, x2) && eq(y1, y2) && eq(w1, w2) && eq(h1, h2) && eq(a1, a2) && c1 == c2
    case let (.text(g1, x1, y1, a1, c1, f1), .text(g2, x2, y2, a2, c2, f2)):
        return g1 == g2 && eq(x1, x2) && eq(y1, y2) && eq(a1, a2) && c1 == c2 && f1 == f2
    default: return false
    }
}

/// Compares two call lists; prints the first differences. Returns the number of differing calls.
func compare(_ mine: DrawList, _ want: DrawList, _ label: String, tol: Double = 0) -> Int {
    var bad = 0
    if mine.count != want.count { print("    \(label): \(mine.count) calls, want \(want.count)") }
    for i in 0..<max(mine.count, want.count) {
        let a = i < mine.count ? mine[i] : nil, b = i < want.count ? want[i] : nil
        if let a, let b, same(a, b, tol) { continue }
        bad += 1
        if bad <= 10 { print("    \(label) #\(i)\n      got  \(a.map { "\($0)" } ?? "-")\n      want \(b.map { "\($0)" } ?? "-")") }
    }
    return bad
}

func pondFixtures() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: fixtures.path)) ?? []).filter { $0.hasPrefix("pond-") && $0.hasSuffix(".json") }.sorted()
}

func registerRaster() {
    let names = pondFixtures()
    if names.isEmpty { check("raster.fixtures-present") { expect(false, "no pond fixtures: run tools/record_fixtures.py") } }
    for name in names {
        check("raster.\(name)") {
            let d = loadJ(name)
            let pond = Pond(width: d["size"][0].d, height: d["size"][1].d, dpr: d["dpr"].d, water: Water.named(d["water"].str))
            if !d["resize"].isNull { pond.size(d["resize"][0].d, d["resize"][1].d) }
            for f in d["feeds"].arr { let x = f[1].d, y = f[2].d; pond.at(f[0].d) { pond.feed(x, y) } }
            for fr in d["frames"].arr {
                pond.seek(fr["T"].d)
                expect(pond.t == fr["time"].d, "T=\(fr["T"].d): time \(pond.t) want \(fr["time"].d)")
                let b = fr["box"]
                let box = b.isNull ? nil : Box(left: b[0].d, top: b[1].d, right: b[2].d, bottom: b[3].d)
                let mine = pond.render(dim: box)
                let want = fr["calls"].arr.map(recordedOp)
                let bad = compare(mine, want, "T=\(fr["T"].d)")
                expect(bad == 0, "T=\(fr["T"].d): \(bad) of \(want.count) calls differ")
            }
        }
    }
}
