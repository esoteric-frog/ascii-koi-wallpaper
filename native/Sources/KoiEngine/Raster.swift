import Foundation

// Rasterising koi into the cell buffers and drawing the frame: src/pond.js:336-439, 668-706, 760-825.
// Where pond.js calls ctx.fillRect / ctx.fillText, this appends the same call to a DrawList.

extension Pond {
    struct Sampler {
        var spine = [Float](repeating: 0, count: N * 2), arc = [Float](repeating: 0, count: N)
        var arcTotal = 1.0, S = 0.0, V = 0.0, D = 0.0, TX = 1.0, TY = 0.0, SEG = 0
        var hit = Hit()
        // per segment, from the Float32 spine: ax, ay, sx, sy, len2 (|| 1), len, arc
        var seg = [Double](repeating: 0, count: (N - 1) * 7)
        var finsL = Fins(flare: 1), finsR = Fins(flare: 1)
        var isLegacy = true
        mutating func prepare() {
            for n in 0..<(N - 1) {
                let ax = Double(spine[n * 2]), ay = Double(spine[n * 2 + 1]), sx = Double(spine[n * 2 + 2]) - ax, sy = Double(spine[n * 2 + 3]) - ay
                var len2 = sx * sx + sy * sy; if len2 == 0 { len2 = 1 }
                seg[n * 7] = ax; seg[n * 7 + 1] = ay; seg[n * 7 + 2] = sx; seg[n * 7 + 3] = sy
                seg[n * 7 + 4] = len2; seg[n * 7 + 5] = len2.squareRoot(); seg[n * 7 + 6] = Double(arc[n])
            }
        }

        // pond.js:338-354 (zero-overhead legacy path)
        @inline(__always) mutating func sampleLegacy(_ px: Double, _ py: Double, _ L: Double, _ from: Int = 0, _ to: Int = N - 2) -> Bool {
            var best = Double.infinity, bs = 0.0, sign = 1.0, past = 0.0, ahead = 0.0, lateral = 0.0
            var n = from
            while n <= to {
                let o = n * 7, ax = seg[o], ay = seg[o + 1], sx = seg[o + 2], sy = seg[o + 3], len2 = seg[o + 4]
                let raw = ((px - ax) * sx + (py - ay) * sy) / len2, u = clamp(raw, 0, 1)
                let ex = px - ax - sx * u, ey = py - ay - sy * u
                let d2 = ex * ex + ey * ey
                if d2 < best {
                    let len = seg[o + 5], cross = sx * (py - ay) - sy * (px - ax)
                    best = d2; bs = (seg[o + 6] + u * len) / arcTotal; sign = cross >= 0 ? 1 : -1
                    past = n == N - 2 ? max(0, raw - 1) * len : 0
                    ahead = n == 0 ? max(0, -raw) * len : 0
                    lateral = abs(cross) / len; TX = sx / len; TY = sy / len; SEG = n
                }
                n += 1
            }
            D = best.squareRoot(); S = bs; V = D * sign
            return classify(bs, D / L, past / L, sign > 0 ? finsL : finsR, ahead / L, lateral / L, &hit)
        }

        // Custom species/fatness path
        @inline(__always) mutating func sample(_ px: Double, _ py: Double, _ L: Double, _ flareL: Double, _ flareR: Double, _ f: Fish, _ from: Int = 0, _ to: Int = N - 2) -> Bool {
            var best = Double.infinity, bs = 0.0, sign = 1.0, past = 0.0, ahead = 0.0, lateral = 0.0
            var n = from
            while n <= to {
                let o = n * 7, ax = seg[o], ay = seg[o + 1], sx = seg[o + 2], sy = seg[o + 3], len2 = seg[o + 4]
                let raw = ((px - ax) * sx + (py - ay) * sy) / len2, u = clamp(raw, 0, 1)
                let ex = px - ax - sx * u, ey = py - ay - sy * u
                let d2 = ex * ex + ey * ey
                if d2 < best {
                    let len = seg[o + 5], cross = sx * (py - ay) - sy * (px - ax)
                    best = d2; bs = (seg[o + 6] + u * len) / arcTotal; sign = cross >= 0 ? 1 : -1
                    past = n == N - 2 ? max(0, raw - 1) * len : 0
                    ahead = n == 0 ? max(0, -raw) * len : 0
                    lateral = abs(cross) / len; TX = sx / len; TY = sy / len; SEG = n
                }
                n += 1
            }
            D = best.squareRoot(); S = bs; V = D * sign
            return sampleCustom(bs, D / L, past / L, sign > 0 ? finsL : finsR, ahead / L, lateral / L, f)
        }

        @inline(never) mutating func sampleCustom(_ s: Double, _ a: Double, _ past: Double, _ fins: Fins, _ ahead: Double, _ lateral: Double, _ f: Fish) -> Bool {
            classify(s, a, past, fins, ahead, lateral, profile: f.spec.species.profile, widthScale: f.spec.widthScale, fatness: f.fatness, tailFlare: f.spec.tailFlare, hasBarbels: f.spec.hasBarbels, shapeMode: f.spec.species.shapeMode, &hit)
        }
    }

    // pond.js:357-439
    func rasterize(_ f: Fish, _ sm: inout Sampler, _ dimAt: (Double, Double) -> Double) {
        let pose = frogPose(f), k = K * pose.scale, hx = headX(f), hy = headY(f) - pose.lift * ch * 2.2, L = f.L0 * k
        let swim = 0.25 + 0.9 * f.beat
        let profile = f.spec.species.profile
        let fat = f.fatness
        let isLegacy = f.spec.species == .koi && f.spec.widthScale == 1 && fat == 0 && f.spec.tailFlare == 1 && f.spec.finStyle == .standard && f.spec.hasBarbels
        for n in 0..<N {
            let s = Double(n) / Double(N - 1), a = max(0, n - 1), b = min(N - 1, n + 1)
            var tx = Double(f.nodes[a * 2]) - Double(f.nodes[b * 2]), ty = Double(f.nodes[a * 2 + 1]) - Double(f.nodes[b * 2 + 1])
            var tl = hypot(tx, ty); if tl == 0 { tl = 1 }
            tx /= tl; ty /= tl
            let off = L * profile.waveAmp * (0.05 + 0.95 * pow(s, 2.2)) * swim * jsin(f.phase - s * 4.6)
            sm.spine[n * 2] = Float(hx + Double(f.nodes[n * 2]) * k - ty * off)
            sm.spine[n * 2 + 1] = Float(hy + Double(f.nodes[n * 2 + 1]) * k + tx * off)
        }
        sm.arc[0] = 0
        for n in 1..<N {
            sm.arc[n] = Float(Double(sm.arc[n - 1]) + hypot(Double(sm.spine[n * 2]) - Double(sm.spine[n * 2 - 2]), Double(sm.spine[n * 2 + 1]) - Double(sm.spine[n * 2 - 1])))
        }
        sm.arcTotal = Double(sm.arc[N - 1]); if sm.arcTotal == 0 { sm.arcTotal = 1 }
        let bank = clamp(f.turn * 0.5, -0.3, 0.3), scull = 0.15 * (1 - f.beat) * jsin(f.phase * 0.5)
        let isFrog = f.spec.species == .frog
        let frogFlare = clamp(0.68 + 0.72 * f.kick, 0.65, 1.85)
        let flareL = isFrog ? frogFlare : (1 + scull - bank)
        let flareR = isFrog ? frogFlare : (1 - scull + bank)
        sm.isLegacy = isLegacy
        let shapeMode = f.spec.species.shapeMode
        if isLegacy {
            sm.finsL = Fins(flare: flareL); sm.finsR = Fins(flare: flareR)
        } else {
            sm.finsL = Fins(flare: flareL, profile: profile, finStyle: f.spec.finStyle, widthScale: f.spec.widthScale, fatness: fat, shapeMode: shapeMode, tuck: pose.tuck)
            sm.finsR = Fins(flare: flareR, profile: profile, finStyle: f.spec.finStyle, widthScale: f.spec.widthScale, fatness: fat, shapeMode: shapeMode, tuck: pose.tuck)
        }
        sm.prepare()
        var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
        for n in 0..<N {
            x0 = min(x0, Double(sm.spine[n * 2])); x1 = max(x1, Double(sm.spine[n * 2]))
            y0 = min(y0, Double(sm.spine[n * 2 + 1])); y1 = max(y1, Double(sm.spine[n * 2 + 1]))
        }
        let bodyMax = max(0.03, profile.maxHalfWidth) * f.spec.widthScale * (1.0 + fat * 0.55)
        let tailMax = (profile.tailBase + profile.tailWidth) * f.spec.tailFlare * 1.35
        let finMax = bodyMax * 0.85 + profile.pecReach * f.spec.finStyle.reachMultiplier * 1.35 + profile.pecWidth * f.spec.finStyle.widthMultiplier
        let maxExtent = max(bodyMax, max(tailMax, finMax))
        let reach = isLegacy ? L * 0.27 : max(L * 0.27, L * (maxExtent + 0.06))
        let skipMid = isLegacy ? 0.15 : max(0.15, bodyMax + profile.pelReach * f.spec.finStyle.reachMultiplier + 0.03)
        let skipFull = isLegacy ? 0.26 : max(0.26, maxExtent + 0.03)
        let c0 = max(0, Int((max(x0 - reach, 0) / cw).rounded(.down))), c1 = min(cols - 1, Int((min(x1 + reach, vw) / cw).rounded(.down)))
        let r0 = max(0, Int((max(y0 - reach, 0) / ch).rounded(.down))), r1 = min(rows - 1, Int((min(y1 + reach, vh) / ch).rounded(.down)))
        if c0 > c1 || r0 > r1 { return }
        let diag = hypot(cw, ch)
        let depth = lerp(f.depth, 1, f.rise * 0.85)
        let Kc: Scheme
        if f.spec.baseColor == nil && f.spec.accentColor == nil && f.spec.spotColor == nil,
           let preset = f.spec.palettePreset, let exact = P.koi[preset] {
            Kc = exact
        } else {
            Kc = f.spec.resolvedScheme(in: P)
        }
        let alphaBase = (P.dark ? 0.82 : 0.9) * (0.55 + 0.45 * depth) * f.seen
        let isTranslucent = f.spec.translucent
        let hasShimmer = f.spec.shimmer
        let pattern = f.spec.pattern
        let widthScale = f.spec.widthScale
        let bodyEnd = profile.bodyEnd
        let isClassicPattern = pattern == .kohaku || pattern == .sanke || pattern == .tancho
        let fSeed = f.seed
        let fMarks = f.marks
        let fSeen = f.seen
        let high = Int(jsRound(pose.lift * 3)), drop = depth * (1 - pose.tuck), sdc = 1 + Int(jsRound(drop * 2)) + high, sdr = 1 + Int(jsRound(drop)) + high
        let lx = -0.6, ly = -0.8
        let white: RGB = [255, 255, 255]
        let shimmerPhase = hasShimmer ? (t * 0.9).truncatingRemainder(dividingBy: 2 * Double.pi) : 0
        if isLegacy && isClassicPattern && !isTranslucent && !hasShimmer {
            for r in r0...r1 {
                var c = c0
                while c <= c1 {
                    defer { c += 1 }
                    let x = Double(c) * cw, y = Double(r) * ch
                    let got = sm.sampleLegacy(x + cw / 2, y + ch / 2, L)
                    if !got && sm.D > L * (sm.S > 0.4 && sm.S < 0.62 ? 0.15 : 0.26) + diag {
                        c += max(0, Int(((sm.D - L * 0.26 - diag) / cw).rounded(.down))); continue
                    }
                    var kind = sm.hit.kind, across = sm.hit.across, rs = sm.hit.rs, ra = sm.hit.ra, s = sm.S, v = sm.V, tx = sm.TX, ty = sm.TY
                    let from = max(0, sm.SEG - 2), to = min(N - 2, sm.SEG + 2)
                    var hits = got ? 1 : 0
                    let deep = got && kind == 1 && s > 0.05 && s < 0.7 && halfW(s) * L - sm.D > diag * 0.4
                    if deep { hits = 5 }
                    var q = 0
                    while !deep && q < SUB.count {
                        defer { q += 2 }
                        if !sm.sampleLegacy(x + SUB[q] * cw, y + SUB[q + 1] * ch, L, from, to) { continue }
                        if hits == 0 { kind = sm.hit.kind; across = sm.hit.across; rs = sm.hit.rs; ra = sm.hit.ra; s = sm.S; v = sm.V; tx = sm.TX; ty = sm.TY }
                        hits += 1
                    }
                    if hits == 0 { continue }
                    let cover = Double(hits) / 5, i = r * cols + c, dim = dimAt(x + cw / 2, y + ch / 2)
                    let side: Double = v >= 0 ? 1 : -1
                    var tile: RGB? = nil, tA = 0.0, g: Character = " ", gC: RGB? = nil, gA = 0.0
                    if kind == 5 {
                        g = Character(lineGlyph(tx, ty)); gC = Kc.fin; gA = 0.7 * alphaBase
                    } else if kind == 2 {
                        let nx = -ty * side, ny = tx * side
                        g = Character(lineGlyph(rs * tx + ra * nx, rs * ty + ra * ny))
                        tile = Kc.fin; tA = (P.dark ? 0.26 : 0.42) * cover * alphaBase
                        gC = mul(Kc.fin, P.dark ? 1.1 : 0.8); gA = (P.dark ? 0.55 : 0.6) * alphaBase
                    } else {
                        let nz = max(0, 1 - across * across).squareRoot()
                        let nxs = -ty * side * across, nys = tx * side * across
                        let gl = sstep(0.62, 0.96, caus(x + cw / 2, y + ch / 2)) * nz
                        let lit = clamp(0.76 + 0.26 * nz + 0.2 * (nxs * lx + nys * ly) + 0.3 * gl, 0.62, 1.34)
                        let sk = kind == 3 ? -1 : skin(seed: fSeed, marks: fMarks, s, v / L, across)
                        let base = kind == 3 ? P.eye : sk == 1 ? Kc.red : sk == 2 ? Kc.black : Kc.white
                        let tl = mul(base, lit)
                        tile = tl; tA = (cover >= 0.6 ? 1 : cover * 1.4) * alphaBase
                        if kind != 3 {
                            tintRGB[i] = pack(tl)
                            tintA[i] = Float(tA * (sk == 1 ? 1 : sk == 2 ? (P.dark ? 0.4 : 0.6) : (P.dark ? 0.7 : 0.25)) * (1 + 0.6 * gl))
                        }
                        if kind == 3 { g = "o"; gC = Kc.white; gA = 0.95 * alphaBase }
                        else {
                            let idx = Int(clamp(1 + jsRound((1.08 - lit) / 0.46 * 6) + (kind == 4 ? 2 : 0), 1, Double(RAMP.count - 1)))
                            g = RAMP[idx]; gC = mul(base, P.dark ? (sk == 0 ? 0.55 : 1.35) : 0.5); gA = 0.62 * alphaBase
                            if gl > 0.5 && kind != 4 { g = "*"; gC = mixC(base, white, 0.75); gA = (0.45 + 0.4 * gl) * alphaBase }
                        }
                        if cover >= 0.6 {
                            let si = (r + sdr) * cols + (c + sdc)
                            if r + sdr < rows && c + sdc < cols { shade[si] = Float(max(Double(shade[si]), (P.dark ? 0.55 : 0.22) * (0.5 + 0.5 * depth) * dim * fSeen)) }
                        }
                    }
                    if tileA[i] == 0 && glyphA[i] == 0 { touched.append(i) }
                    if let tl = tile { tileRGB[i] = pack(tl); tileA[i] = Float(tA * dim) }
                    if let gc = gC { glyphRGB[i] = pack(gc); glyphA[i] = Float(gA * dim); glyphCode[i] = UInt16(g.utf16.first!) }
                }
            }
            return
        }
        for r in r0...r1 {
            var c = c0
            while c <= c1 {
                defer { c += 1 }
                let x = Double(c) * cw, y = Double(r) * ch
                let got = sm.sample(x + cw / 2, y + ch / 2, L, flareL, flareR, f)
                if !got && sm.D > L * (sm.S > 0.4 && sm.S < 0.62 ? skipMid : skipFull) + diag {
                    c += max(0, Int(((sm.D - L * skipFull - diag) / cw).rounded(.down))); continue
                }
                var kind = sm.hit.kind, across = sm.hit.across, rs = sm.hit.rs, ra = sm.hit.ra, s = sm.S, v = sm.V, tx = sm.TX, ty = sm.TY
                let from = max(0, sm.SEG - 2), to = min(N - 2, sm.SEG + 2)
                var hits = got ? 1 : 0
                let hwDeep = isLegacy ? halfW(s) : halfW(s, profile: profile, widthScale: widthScale, fatness: fat, shapeMode: shapeMode)
                let deep = got && kind == 1 && s > 0.05 && s < (bodyEnd - 0.06) && hwDeep * L - sm.D > diag * 0.4
                if deep { hits = 5 }
                var q = 0
                while !deep && q < SUB.count {
                    defer { q += 2 }
                    if !sm.sample(x + SUB[q] * cw, y + SUB[q + 1] * ch, L, flareL, flareR, f, from, to) { continue }
                    if hits == 0 { kind = sm.hit.kind; across = sm.hit.across; rs = sm.hit.rs; ra = sm.hit.ra; s = sm.S; v = sm.V; tx = sm.TX; ty = sm.TY }
                    hits += 1
                }
                if hits == 0 { continue }
                let cover = Double(hits) / 5, i = r * cols + c, dim = dimAt(x + cw / 2, y + ch / 2)
                let side: Double = v >= 0 ? 1 : -1
                var tile: RGB? = nil, tA = 0.0, g: Character = " ", gC: RGB? = nil, gA = 0.0
                if kind == 5 {
                    g = Character(lineGlyph(tx, ty)); gC = Kc.fin; gA = 0.7 * alphaBase
                } else if kind == 2 {
                    let nx = -ty * side, ny = tx * side
                    g = Character(lineGlyph(rs * tx + ra * nx, rs * ty + ra * ny))
                    tile = Kc.fin; tA = (P.dark ? 0.26 : 0.42) * cover * alphaBase * (isTranslucent ? 0.45 : 1.0)
                    gC = mul(Kc.fin, P.dark ? 1.1 : 0.8); gA = (P.dark ? 0.55 : 0.6) * alphaBase
                } else {
                    let nz = max(0, 1 - across * across).squareRoot()
                    let nxs = -ty * side * across, nys = tx * side * across
                    let gl = sstep(0.62, 0.96, caus(x + cw / 2, y + ch / 2)) * nz
                    let lit = clamp(0.76 + 0.26 * nz + 0.2 * (nxs * lx + nys * ly) + 0.3 * gl, 0.62, 1.34)
                    let sk: Int
                    if kind == 3 {
                        sk = -1
                    } else if isLegacy && isClassicPattern {
                        sk = skin(seed: fSeed, marks: fMarks, s, v / L, across)
                    } else {
                        sk = skin(seed: fSeed, marks: fMarks, pattern: pattern, s, v / L, across, bodyEnd: bodyEnd)
                    }
                    let base = kind == 3 ? P.eye : sk == 1 ? Kc.red : sk == 2 ? Kc.black : Kc.white
                    let tl = mul(base, lit)
                    tile = tl; tA = (cover >= 0.6 ? 1 : cover * 1.4) * alphaBase * (isTranslucent && kind != 3 ? 0.34 : 1.0)
                    if kind != 3 {
                        tintRGB[i] = pack(tl)
                        tintA[i] = Float(tA * (sk == 1 ? 1 : sk == 2 ? (P.dark ? 0.4 : 0.6) : (P.dark ? 0.7 : 0.25)) * (1 + 0.6 * gl))
                    }
                    if kind == 3 { g = "o"; gC = Kc.white; gA = 0.95 * alphaBase }
                    else {
                        let idx = Int(clamp(1 + jsRound((1.08 - lit) / 0.46 * 6) + (kind == 4 ? 2 : 0), 1, Double(RAMP.count - 1)))
                        g = RAMP[idx]; gC = mul(base, P.dark ? (sk == 0 ? 0.55 : 1.35) : 0.5); gA = 0.62 * alphaBase
                        if isTranslucent && across > 0.72 { gA = 0.82 * alphaBase }
                        if gl > 0.5 && kind != 4 { g = "*"; gC = mixC(base, white, 0.75); gA = (0.45 + 0.4 * gl) * alphaBase }
                        if hasShimmer && kind == 1 {
                            let sh = h2i(Int32(c) &+ toInt32(fSeed), Int32(r))
                            let wave = 0.5 + 0.5 * jsin(shimmerPhase * 2.0 + sh * 900.0)
                            if sh < 0.08 && wave > 0.72 { g = "*"; gC = mixC(base, white, 0.85); gA = (0.65 + 0.3 * wave) * alphaBase }
                        }
                    }
                    if cover >= 0.6 {
                        let si = (r + sdr) * cols + (c + sdc)
                        let shadowMult = isTranslucent ? 0.35 : 1.0
                        if r + sdr < rows && c + sdc < cols { shade[si] = Float(max(Double(shade[si]), (P.dark ? 0.55 : 0.22) * (0.5 + 0.5 * depth) * dim * fSeen * shadowMult)) }
                    }
                }
                if tileA[i] == 0 && glyphA[i] == 0 { touched.append(i) }
                if let tl = tile { tileRGB[i] = pack(tl); tileA[i] = Float(tA * dim) }
                if let gc = gC { glyphRGB[i] = pack(gc); glyphA[i] = Float(gA * dim); glyphCode[i] = UInt16(g.utf16.first!) }
            }
        }
    }

    /// pond.js:760-825: the whole frame as canvas calls. `dim` is the title's box (pond.js:765, opts.dim()).
    public func render(dim box: Box?) -> DrawList {
        for i in touched { tileA[i] = 0; glyphA[i] = 0; tintA[i] = 0 }
        touched.removeAll(keepingCapacity: true)
        shade.update(repeating: 0, count: nCells)
        let pad = cw * 8
        let dimAt: (Double, Double) -> Double = box.map { box in { x, y in
            let d = hypot(max(box.left - x, 0, x - box.right), max(box.top - y, 0, y - box.bottom))
            return 0.1 + 0.9 * sstep(0, pad, d)
        } } ?? { _, _ in 1 }
        // fish.filter(seen > 0).sort(by depth): a stable sort, as JavaScript's
        let order = fish.enumerated().filter { $0.element.seen > 0 && $0.element.perch == nil }.sorted { $0.element.depth != $1.element.depth ? $0.element.depth < $1.element.depth : $0.offset < $1.offset }
        var sm = Sampler()
        for (_, f) in order { rasterize(f, &sm, dimAt) }

        var cx = Canvas()
        cx.ops.reserveCapacity(touched.count * 2 + cols * rows / 3)
        cx.setAlpha(1)
        cx.fill = pack(P.water)
        cx.rect(0, 0, vw, vh)
        cx.font = "600 \(Int(jsRound(ch * 0.74)))px"
        let dot = pack(P.dot), shadeFill: UInt32 = P.dark ? 0 : pack(mul(P.water, 0.55))
        let dpr = self.dpr
        @inline(__always) func snap(_ v: Double) -> Double { jsRound(v * dpr) / dpr }
        let gap = cw * 0.05, spark = 0.022
        cx.fill = shadeFill
        for i in 0..<nCells {
            if !(shade[i] > 0) { continue }
            let x = Double(i % cols) * cw, y = Double(i / cols) * ch
            cx.setAlpha(Double(shade[i])); cx.rect(snap(x), snap(y), snap(x + cw) - snap(x), snap(y + ch) - snap(y))
        }
        for i in touched {
            if !(tileA[i] > 0) { continue }
            let x = Double(i % cols) * cw, y = Double(i / cols) * ch, x0 = snap(x + gap), y0 = snap(y + gap)
            cx.fill = tileRGB[i]
            cx.setAlpha(Double(tileA[i])); cx.rect(x0, y0, snap(x + cw - gap) - x0, snap(y + ch - gap) - y0)
        }
        cx.fill = dot
        var n1 = NoiseCache(), n2 = NoiseCache()
        for r in 0..<rows {
            for c in 0..<cols {
                let i = r * cols + c, x = Double(c) * cw + cw / 2, y = Double(r) * ch + ch / 2
                if tileA[i] > 0 || glyphA[i] > 0 { continue }
                if !rings.isEmpty, let g = ringAt(x, y) { cx.setAlpha(g.a); cx.text(g.g, x, y); continue }
                let w = Double(wake[i])
                if w > 0.03 { cx.setAlpha(min(0.5, w * 1.2)); cx.text(w > 0.25 ? ":" : "·", x, y); continue }
                let cl = causC(x, y, &n1, &n2)
                if cl > 0.8 { cx.setAlpha((cl - 0.8) * 1.3); cx.text(cl > 0.94 ? "~" : cl > 0.87 ? "-" : "·", x, y); continue }
                let h = h2i(Int32(c), Int32(r))
                if h < spark { cx.setAlpha(0.1 + 0.12 * (0.5 + 0.5 * jsin(t * 0.9 + h * 900))); cx.text("·", x, y) }
            }
        }
        for i in touched {
            if !(glyphA[i] > 0) || glyphCode[i] == 32 { continue }
            cx.fill = glyphRGB[i]
            cx.setAlpha(Double(glyphA[i]))
            cx.text(String(UnicodeScalar(glyphCode[i])!), Double(i % cols) * cw + cw / 2, Double(i / cols) * ch + ch / 2)
        }
        drawFood(&cx)
        return cx.ops
    }

    // pond.js:668-706
    func drawFood(_ cx: inout Canvas) {
        drawPads(&cx)
        if food.isEmpty && bubbles.isEmpty { return }
        let dpr = self.dpr
        @inline(__always) func px(_ v: Double) -> Double { jsRound(v * dpr) / dpr }
        let body = pack(P.food), top = pack(mixC(P.food, [255, 236, 200], 0.35)), shadow: UInt32 = P.dark ? 0 : pack(mul(P.water, 0.5))
        let pw = cw * 0.62, ph = ch * 0.48
        for p in food {
            if t < p.born || p.eaten >= 0 { continue }
            var x = p.x, y = p.y, hh = 0.0, a = 1.0, big = 1.0
            if !p.landed {
                let u = clamp((t - p.born) / (p.land - p.born), 0, 1)
                x = lerp(p.x0, p.x, u); y = lerp(p.y0, p.y, u); hh = 4 * u * (1 - u); big = 1 + 0.9 * (1 - u)
            } else {
                let age = t - p.land
                a = 1 - clamp((age - FLOAT) / SINKING, 0, 1)
                hh = age < 0.3 ? 0.25 * jsin(age / 0.3 * Double.pi) : 0
            }
            let w = pw * big, h = ph * big, X = px(x - w / 2), Y = px(y - h / 2)
            cx.setAlpha(a * (P.dark ? 0.55 : 0.28))
            cx.fill = shadow
            cx.rect(px(X + pw * (0.7 + hh * 5)), px(Y + ph * (0.8 + hh * 4)), px(w), px(h))
            cx.setAlpha(a * (p.landed && t - p.land > FLOAT * 0.6 ? 0.85 : 1))
            cx.fill = body
            cx.rect(X, Y, px(w), px(h))
            cx.fill = top
            cx.rect(X, Y, px(w), px(max(1, h * 0.34)))
        }
        if !bubbles.isEmpty {
            cx.font = "600 \(Int(jsRound(ch * 0.74)))px"
            cx.fill = pack(P.dot)
            for b in bubbles {
                let u = (t - b.born) / 0.75
                if u < 0 || u >= 1 { continue }
                cx.setAlpha(0.85 * (1 - u * u))
                cx.text(u < 0.35 ? "o" : u < 0.7 ? "°" : "·", b.x, b.y - u * ch * 0.8)
            }
        }
    }
}
