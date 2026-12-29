import Foundation

/// What the GPU needs to draw one frame of the pond in float (KoiRender/GPUPond): the same per-fish setup as
/// `rasterize` (spine, segments, fins, bounds, colours, patches), with the per-cell loops left to the GPU.
/// Layouts are flat Float arrays; the offsets are mirrored in GPUPond's shader.
public struct GPUFrame {
    public static let fishStride = 176, maxFish = 64, ringStride = 8, globalCount = 32
    public var globals = [Float](repeating: 0, count: GPUFrame.globalCount)
    public var fish: [Float] = []
    public var rings: [Float] = []
    public var nFish = 0
}

extension Pond {
    public var cellCount: Int { nCells }
    /// The wake buffer (one Float per cell), read by the GPU each frame.
    public var wakeCells: UnsafePointer<Float> { UnsafePointer(wake) }

    /// Globals: 0 cw, 1 ch, 2 cols, 3 rows, 4 dark, 5 nFish, 6 nRings, 7 hasBox, 8-11 box, 12 pad, 13 diag,
    /// 14 sparkle phase, 15 spark, 16-23 caustic offsets (int, frac) x4, 24-26 eye, 27 gap, 28 dpr.
    public func gpuFrame(dim box: Box?) -> GPUFrame {
        var g = GPUFrame()
        let order = fish.enumerated().filter { $0.element.seen > 0 && $0.element.perch == nil }.sorted { $0.element.depth != $1.element.depth ? $0.element.depth < $1.element.depth : $0.offset < $1.offset }
        var sm = Sampler()
        let k = K, diag = hypot(cw, ch)
        for (_, f) in order.prefix(GPUFrame.maxFish) {
            let hx = headX(f), hy = headY(f), L = f.L0 * k, swim = 0.25 + 0.9 * f.beat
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
            let shapeMode = f.spec.species.shapeMode
            let fl = isLegacy ? Fins(flare: flareL) : Fins(flare: flareL, profile: profile, finStyle: f.spec.finStyle, widthScale: f.spec.widthScale, fatness: fat, shapeMode: shapeMode)
            let fr = isLegacy ? Fins(flare: flareR) : Fins(flare: flareR, profile: profile, finStyle: f.spec.finStyle, widthScale: f.spec.widthScale, fatness: fat, shapeMode: shapeMode)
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
            if c0 > c1 || r0 > r1 { continue }
            let depth = lerp(f.depth, 1, f.rise * 0.85)
            let Kc: Scheme
            if f.spec.baseColor == nil && f.spec.accentColor == nil && f.spec.spotColor == nil,
               let preset = f.spec.palettePreset, let exact = P.koi[preset] {
                Kc = exact
            } else {
                Kc = f.spec.resolvedScheme(in: P)
            }
            let alphaBase = (P.dark ? 0.82 : 0.9) * (0.55 + 0.45 * depth) * f.seen
            var r = [Double](repeating: 0, count: GPUFrame.fishStride)
            r[0] = L; r[1] = sm.arcTotal; r[2] = flareL; r[3] = flareR
            r[4] = Double(c0); r[5] = Double(c1); r[6] = Double(r0); r[7] = Double(r1)
            r[8] = alphaBase; r[9] = depth; r[10] = f.seen; r[11] = f.seed
            r[12] = Double(1 + Int(jsRound(depth * 2))); r[13] = Double(1 + Int(jsRound(depth)))
            r[14] = Double(min(4, f.marks.red.count)); r[15] = Double(min(6, f.marks.black.count))
            for (j, c) in [Kc.white, Kc.red, Kc.black, Kc.fin].enumerated() { r[16 + j * 3] = c.x; r[17 + j * 3] = c.y; r[18 + j * 3] = c.z }
            for (j, fs) in [fl.pec, fl.pel, fr.pec, fr.pel].enumerated() {
                r[28 + j * 5] = fs.ra; r[29 + j * 5] = fs.ca; r[30 + j * 5] = fs.sa; r[31 + j * 5] = fs.reach; r[32 + j * 5] = fs.width
            }
            for j in 0..<63 { r[48 + j] = sm.seg[j] }
            for (j, p) in f.marks.red.prefix(4).enumerated() { r[111 + j * 4] = p.s; r[112 + j * 4] = p.v; r[113 + j * 4] = p.rs; r[114 + j * 4] = p.rv }
            for (j, p) in f.marks.black.prefix(6).enumerated() { r[127 + j * 4] = p.s; r[128 + j * 4] = p.v; r[129 + j * 4] = p.rs; r[130 + j * 4] = p.rv }
            r[152] = profile.snoutWidth
            r[153] = profile.midWidth
            r[154] = profile.bodyEnd
            r[155] = profile.tailWidth
            r[156] = profile.tailFork
            r[157] = f.spec.widthScale
            r[158] = fat
            r[159] = f.spec.tailFlare
            r[160] = f.spec.effectiveBarbelLen
            r[161] = profile.hasRidge ? 1 : 0
            r[162] = profile.hasPelvic ? 1 : 0
            r[163] = profile.eyeScale
            r[164] = profile.pecRoot
            r[165] = profile.pelRoot
            r[166] = Double(f.spec.pattern.gpuCode)
            r[167] = f.spec.translucent ? 1 : 0
            r[168] = f.spec.shimmer ? 1 : 0
            r[169] = f.phase
            r[170] = profile.tailStart
            r[171] = profile.tailBase
            r[172] = skipMid
            r[173] = skipFull
            r[174] = Double(shapeMode)
            g.fish += r.map(Float.init)
            g.nFish += 1
        }
        for ring in rings {
            g.rings += [Float(ring.x), Float(ring.y), Float(t - ring.born), Float(ring.tiny ? 0.7 : ring.small ? DROP_LIFE : RING_LIFE),
                        Float(ring.k), ring.small ? 1 : 0, ring.tiny ? 1 : 0, 0]
        }
        // caustic offsets split into whole and fraction, so the float GPU keeps them exact for long uptimes
        func split(_ v: Double) -> (Float, Float) { let i = v.rounded(.down); return (Float(i), Float(v - i)) }
        let offs = [split(t * 0.21), split(-t * 0.13), split(-t * 0.17), split(t * 0.19)]
        let G: [Double] = [cw, ch, Double(cols), Double(rows), P.dark ? 1 : 0, Double(g.nFish), Double(rings.count), box == nil ? 0 : 1,
                           box?.left ?? 0, box?.top ?? 0, box?.right ?? 0, box?.bottom ?? 0, cw * 8, diag,
                           (t * 0.9).truncatingRemainder(dividingBy: 2 * Double.pi), 0.022]
        for (j, v) in G.enumerated() { g.globals[j] = Float(v) }
        for (j, o) in offs.enumerated() { g.globals[16 + j * 2] = o.0; g.globals[17 + j * 2] = o.1 }
        g.globals[24] = Float(P.eye.x); g.globals[25] = Float(P.eye.y); g.globals[26] = Float(P.eye.z)
        g.globals[27] = Float(cw * 0.05); g.globals[28] = Float(dpr)
        return g
    }

    /// Puts this moment's light numbers (caustic offsets and phase) into globals from an earlier gpuFrame,
    /// so a mark drawn before this frame's gpuFrame reads the light at the same time as Mark.draw would.
    public func refreshLight(_ g: inout [Float]) {
        let t = self.t
        func split(_ v: Double) -> (Float, Float) { let i = v.rounded(.down); return (Float(i), Float(v - i)) }
        for (j, o) in [split(t * 0.21), split(-t * 0.13), split(-t * 0.17), split(t * 0.19)].enumerated() { g[16 + j * 2] = o.0; g[17 + j * 2] = o.1 }
        g[14] = Float((t * 0.9).truncatingRemainder(dividingBy: 2 * Double.pi))
    }

    /// The food and bubbles as canvas calls (drawn over the cells).
    public func foodOps() -> DrawList {
        var cx = Canvas()
        drawFood(&cx)
        return cx.ops
    }

    /// The CPU cell buffers after `render` (checks compare the GPU against them).
    public func cpuCell(_ i: Int) -> (tileRGB: UInt32, tileA: Float, glyph: UInt16, glyphRGB: UInt32, glyphA: Float, shade: Float) {
        (tileRGB[i], tileA[i], glyphCode[i], glyphRGB[i], glyphA[i], shade[i])
    }
}
