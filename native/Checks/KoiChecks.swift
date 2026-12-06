import KoiEngine

func registerKoi() {
    check("koi.halfW") {
        var bad = 0
        for r in values()["halfW"].arr {
            let s = r[0].d
            if s < 0 { continue } // NaN in JS too
            if halfW(s) != r[1].d || tailW(s) != r[2].d { bad += 1 }
        }
        expect(bad == 0, "\(bad) halfW/tailW mismatches")
    }
    check("koi.classify") {
        var bad = 0, h = Hit()
        for r in values()["classify"].arr {
            let a = (0..<6).map { r[$0].d }
            let got = classify(a[0], a[1], a[2], a[3], a[4], a[5], &h)
            let want = [r[6].d, r[7].d, r[8].d, r[9].d, r[10].d]
            let mine = [got ? 1 : 0, Double(h.kind), h.across, h.rs, h.ra]
            if zip(mine, want).contains(where: { $0 != $1 && !($0.isNaN && $1.isNaN) }) {
                bad += 1; if bad < 4 { print("    classify \(a) got \(mine) want \(want)") }
            }
        }
        expect(bad == 0, "\(bad) classify mismatches")
    }
    check("koi.markings+skin") {
        let ins = values()["skin_in"].arr
        for (i, m) in values()["markings"].arr.enumerated() {
            let seed = Double(i * 97 + 13), mk = markings(VARIETY[i], seed)
            let red = m["red"].arr.map { Patch(s: $0["s"].d, v: $0["v"].d, rs: $0["rs"].d, rv: $0["rv"].d) }
            let black = m["black"].arr.map { Patch(s: $0["s"].d, v: $0["v"].d, rs: $0["rs"].d, rv: $0["rv"].d) }
            expect(mk.red == red && mk.black == black, "markings fish \(i)")
            let want = values()["skin"][i].arr
            var bad = 0
            for (k, x) in ins.enumerated() where skin(seed: seed, marks: mk, x[0].d, x[1].d, x[2].d) != Int(want[k].d) { bad += 1 }
            expect(bad == 0, "skin fish \(i): \(bad) mismatches")
        }
    }
    check("koi.palette") {
        for w in Water.all {
            let P = Palette(w), J = values()["P"][w.name]
            let flat = { (c: RGB, n: String) in expect([c.x, c.y, c.z] == J[n].arr.map(\.d), "\(w.name).\(n) \(c) want \(J[n].arr.map(\.d))") }
            expect(P.dark == (J["dark"].d == 1), "dark")
            for (c, n) in [(P.water, "water"), (P.ink, "ink"), (P.white, "white"), (P.red, "red"), (P.black, "black"), (P.eye, "eye"), (P.fin, "fin"), (P.dot, "dot"), (P.food, "food")] { flat(c, n) }
            for name in COLOURS {
                let s = P.koi[name]!, js = J["koi"][name]
                for (c, n) in [(s.red, "red"), (s.white, "white"), (s.black, "black"), (s.fin, "fin")] { expect([c.x, c.y, c.z] == js[n].arr.map(\.d), "\(w.name).\(name).\(n)") }
            }
        }
    }
}
