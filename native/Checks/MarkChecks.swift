import Foundation
import KoiEngine
import KoiRender

func markFixtures() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: fixtures.path)) ?? []).filter { $0.hasPrefix("mark-") && $0.hasSuffix(".json") }.sorted()
}

func registerMark() {
    check("mark.toFixed1") {
        let cases: [(Double, String)] = [(9 * 0.95, "8.5"), (5 * 0.95, "4.8"), (4 * 0.95, "3.8"), (4 * 1.1, "4.4"), (5 * 1.1, "5.5"), (0.25, "0.3"), (12.0, "12.0")]
        for (v, s) in cases {
            expect(toFixed1(v) == s, "toFixed1(\(v)) = \(toFixed1(v)) want \(s)")
        }
    }
    check("mark.text-raster") {
        let j = loadJ("mark-text.json")
        for (t, w) in j.obj.sorted(by: { $0.key < $1.key }) {
            let img = TextRaster.serif(t, size: w["size"].d)
            let a = w["a"].arr.map { UInt8($0.d) }
            let bad = img.alpha.count == a.count ? zip(img.alpha, a).filter { $0 != $1 }.count : -1
            expect(img.mw == Int(w["mw"].d) && img.mh == Int(w["mh"].d) && bad == 0, "\(t): \(img.mw)x\(img.mh) want \(w["mw"].d)x\(w["mh"].d), \(bad) pixels differ")
        }
    }
    let names = markFixtures().filter { $0 != "mark-text.json" && $0 != "mark-glyph-probe.json" }
    if names.isEmpty { check("mark.fixtures-present") { expect(false, "no mark fixtures: run tools/record_marks.py") } }
    for name in names {
        check("mark.\(name)") {
            let d = loadJ(name)
            let vw = d["size"][0].d, vh = d["size"][1].d, water = Water.named(d["water"].str)
            let title = Mark(raster: TextRaster.serif), tag = Mark(raster: TextRaster.serif)
            title.dpr = d["dpr"].d; tag.dpr = d["dpr"].d
            let first = d["first"], builds = d["builds"].arr.map(\.d)
            title.build(.title(first["title"]["measure"]["text"].str, innerWidth: vw), now: builds[0])
            tag.build(.tag(first["tag"]["measure"]["text"].str, innerWidth: vw), now: builds[1])
            for (m, key) in [(title, "title"), (tag, "tag")] {
                expect(m.cols == Int(first[key]["cols"].d) && m.rows == Int(first[key]["rows"].d), "\(key) grid \(m.cols)x\(m.rows) want \(first[key]["cols"].d)x\(first[key]["rows"].d)")
            }
            for (m, key) in [(title, "title"), (tag, "tag")] {
                let want = first[key]["cov"].arr.map { Float($0.d) }
                let got = m.coverage
                if got.count == want.count {
                    let diff = zip(got, want).filter { $0 != $1 }
                    print("    \(key) coverage: \(diff.count) of \(got.count) cells differ, worst \((diff.map { abs($0 - $1) }.max() ?? 0) * 9 * 255) of 2295")
                    expect(diff.isEmpty, "\(key) coverage differs")
                }
            }
            // layout: the date's width comes from the recording here (the renderer measures it in the app)
            let dateW = first["date"][2].d
            let lay = MarkLayout(viewport: vw, vh, title: title.size, tag: tag.size, dateW: dateW)
            let bx = first["box"]
            expect(abs(lay.box.left - bx[0].d) < 0.5 && abs(lay.box.top - bx[1].d) < 0.5 && abs(lay.box.right - lay.box.left - bx[2].d) < 0.5 && abs(lay.box.bottom - lay.box.top - bx[3].d) < 0.5, "box \(lay.box) want \(bx)")
            expect(abs(lay.title.x - first["title"]["canvas"][0].d) < 0.5 && abs(lay.title.y - first["title"]["canvas"][1].d) < 0.5, "title at \(lay.title)")
            expect(abs(lay.tag.x - first["tag"]["canvas"][0].d) < 0.5 && abs(lay.tag.y - first["tag"]["canvas"][1].d) < 0.5, "tag at \(lay.tag)")
            expect(abs(lay.date.x - first["date"][0].d) < 0.5 && abs(lay.date.y + 10 - first["date"][1].d) < 0.5, "date at \(lay.date) want \(first["date"]) (recorded 10 px low: the fade-in starts translated)")
            let pond = Pond(width: vw, height: vh, dpr: d["dpr"].d, water: water)
            pond.seek(d["pondT"].d)
            _ = pond.render(dim: lay.box)
            let look = Mark.Look(water)
            func drawAll(_ draws: [J], _ label: String) {
                for dr in draws {
                    let now = dr["now"].d
                    for (m, key, at) in [(title, "title", lay.title), (tag, "tag", lay.tag)] {
                        let (ops, G) = m.draw(now: now, look: look, origin: at, pond: pond)
                        let bad = compare(ops, dr[key].arr.map(recordedOp), "\(label) \(key) now=\(now)")
                        expect(bad == 0, "\(label) \(key) now=\(now): \(bad) calls differ")
                        let want = dr[key + "G"].arr.map { UInt8($0.d) }
                        let gbad = G.map { g in zip(g, want).filter { $0 != $1 }.count } ?? want.count
                        expect(gbad == 0 && (G?.count ?? 0) == want.count, "\(label) \(key) now=\(now): \(gbad) glow bytes differ")
                    }
                }
            }
            drawAll(d["draws"].arr, "first")
            let second = d["second"]
            title.build(.title(second["title"]["measure"]["text"].str, innerWidth: vw), now: builds[2])
            tag.build(.tag(second["tag"]["measure"]["text"].str, innerWidth: vw), now: builds[3])
            drawAll(d["draws2"].arr, "second")
        }
    }
}
