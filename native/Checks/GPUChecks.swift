import Foundation
import Metal
import KoiEngine
import KoiRender

/// The float GPU pond against the exact CPU engine (cells) and against WebKit's canvas (pixels).
func registerGPU() {
    for name in pondFixtures() {
        let d = loadJ(name)
        for fr in d["frames"].arr {
            let pngName = fr["png"].isNull ? nil : fr["png"].str
            check("gpu.\(name).T\(fr["T"].d)") {
                guard let r = Renderer() else { expect(false, "no Metal"); return }
                let gp = GPUPond(renderer: r)
                let pond = Pond(width: d["size"][0].d, height: d["size"][1].d, dpr: d["dpr"].d, water: Water.named(d["water"].str))
                if !d["resize"].isNull { pond.size(d["resize"][0].d, d["resize"][1].d) }
                for f in d["feeds"].arr { let x = f[1].d, y = f[2].d; pond.at(f[0].d) { pond.feed(x, y) } }
                pond.seek(fr["T"].d)
                let b = fr["box"]
                let box = b.isNull ? nil : Box(left: b[0].d, top: b[1].d, right: b[2].d, bottom: b[3].d)
                let cpuList = pond.render(dim: box)
                let w = Int((pond.vw * pond.dpr).rounded()), h = Int((pond.vh * pond.dpr).rounded())
                let tex = r.makeTarget(width: w, height: h)
                let cb = r.makeCommandBuffer()
                gp.encode(pond, dim: box, into: tex, commandBuffer: cb)
                cb.commit(); cb.waitUntilCompleted()
                let cells = gp.readCells()
                var koi = 0, glyphSame = 0, tileOff = 0, shadeOff = 0, worstTile = 0
                for i in 0..<pond.cellCount {
                    let c = pond.cpuCell(i), g = cells[i]
                    let cpuHas = c.glyphA > 0, gpuHas = g.glyph.w > 0
                    if cpuHas || gpuHas {
                        koi += 1
                        if cpuHas == gpuHas && GPUPond.glyphIndex(c.glyph) == g.g { glyphSame += 1 }
                    }
                    if (c.tileA > 0) != (g.tile.w > 0) { tileOff += 1 }
                    else if c.tileA > 0 {
                        let rgb = [Int(c.tileRGB >> 16 & 255), Int(c.tileRGB >> 8 & 255), Int(c.tileRGB & 255)]
                        let m = max(abs(rgb[0] - Int(g.tile.x)), abs(rgb[1] - Int(g.tile.y)), abs(rgb[2] - Int(g.tile.z)), Int((abs(c.tileA - g.tile.w) * 255).rounded()))
                        worstTile = max(worstTile, m); if m > 1 { tileOff += 1 }
                    }
                    if abs(c.shade - g.shade) * 255 > 1 { shadeOff += 1 }
                }
                let same = koi == 0 ? 1 : Double(glyphSame) / Double(koi)
                print(String(format: "    koi cells %d, same glyph %.3f%%, tiles off %d, worst tile %d, shade off %d", koi, same * 100, tileOff, worstTile, shadeOff))
                // pixels: the GPU frame against the exact CPU frame drawn by the same renderer
                let ref = r.makeTarget(width: w, height: h)
                r.draw(cpuList, scale: pond.dpr, into: ref).waitUntilCompleted()
                let a = r.read(tex), bpx = r.read(ref)
                var ident = 0, within2 = 0
                for p in 0..<(w * h) {
                    var m = 0
                    for k in 0..<3 { m = max(m, abs(Int(a[p * 4 + k]) - Int(bpx[p * 4 + k]))) }
                    if m == 0 { ident += 1 }; if m <= 2 { within2 += 1 }
                }
                let n = Double(w * h)
                print(String(format: "    pixels vs exact: identical %.3f%%, within 2 levels %.3f%%", Double(ident) / n * 100, Double(within2) / n * 100))
                if let pngName, let want = loadPNG(fixtures.appendingPathComponent("shots/" + pngName)), want.w == w, want.h == h {
                    var i2 = 0, w2 = 0
                    for p in 0..<(w * h) {
                        var m = 0
                        for k in 0..<3 { m = max(m, abs(Int(a[p * 4 + k]) - Int(want.px[p * 4 + k]))) }
                        if m == 0 { i2 += 1 }; if m <= 2 { w2 += 1 }
                    }
                    print(String(format: "    pixels vs WebKit: identical %.3f%%, within 2 levels %.3f%%", Double(i2) / n * 100, Double(w2) / n * 100))
                }
                expect(same >= 0.999, "same glyph \(same)")
                expect(Double(ident) / n >= 0.9999 && Double(within2) / n >= 0.99999, "pixels vs exact: identical \(Double(ident) / n), within 2 \(Double(within2) / n)")
            }
        }
    }
}

/// CPU per frame of the GPU path (advance + per-fish setup + encode), both screens at 1x, as % of one core at 60 fps.
func registerGPUBench() {
    check("bench.gpu") {
        guard let r = Renderer() else { expect(false, "no Metal"); return }
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        let ponds = [Pond(width: 1680, height: 1050, dpr: 1, water: Water.named("black")), Pond(width: 3440, height: 1440, dpr: 1, water: Water.named("black"))]
        let gps = ponds.map { _ in GPUPond(renderer: r) }
        let targets = [r.makeTarget(width: 1680, height: 1050), r.makeTarget(width: 3440, height: 1440)]
        let box = Box(left: 600, top: 350, right: 1080, bottom: 700)
        var adv = 0.0, setup = 0.0
        func frame(_ k: Int, _ last: Bool) -> MTLCommandBufferLike {
            let a0 = cpu(); ponds[k].advance(1.0 / 60); adv += cpu() - a0
            let cb = r.makeCommandBuffer()
            let s0 = cpu(); gps[k].encode(ponds[k], dim: box, into: targets[k], commandBuffer: cb); setup += cpu() - s0
            cb.commit(); return cb
        }
        for _ in 0..<60 { for k in 0..<2 { frame(k, false).waitUntilCompleted() } }
        adv = 0; setup = 0
        let n = 600, c0 = cpu()
        for _ in 0..<n { let cbs = (0..<2).map { frame($0, false) }; cbs.last!.waitUntilCompleted() }
        let per = (cpu() - c0) / Double(n)
        print(String(format: "    both screens: %.3f ms CPU per frame (advance %.3f, setup+encode %.3f) = %.2f%% of one core at 60 fps",
                     per * 1000, adv / Double(n) * 1000, setup / Double(n) * 1000, per * 60 * 100))
    }
}
typealias MTLCommandBufferLike = MTLCommandBuffer

func registerFloorBench() {
    check("bench.floor") {
        guard let r = Renderer() else { expect(false, "no Metal"); return }
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        let targets = [r.makeTarget(width: 1680, height: 1050), r.makeTarget(width: 3440, height: 1440)]
        func frame(_ t: MTLTexture) -> MTLCommandBuffer {
            let cb = r.makeCommandBuffer()
            let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = t; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
            cb.makeRenderCommandEncoder(descriptor: p)!.endEncoding(); cb.commit(); return cb
        }
        let n = 600, c0 = cpu()
        for _ in 0..<n { let cbs = targets.map(frame); cbs.last!.waitUntilCompleted() }
        let per = (cpu() - c0) / Double(n)
        print(String(format: "    empty frame, both screens: %.3f ms CPU = %.2f%% of one core at 60 fps", per * 1000, per * 60 * 100))
        let p = Pond(width: 3440, height: 1440, dpr: 1, water: Water.named("black"))
        let a0 = cpu(); for _ in 0..<n { p.advance(1.0 / 60) }
        print(String(format: "    advance, wide screen: %.3f ms", (cpu() - a0) / Double(n) * 1000))
    }
}

func registerPartsBench() {
    check("bench.parts") {
        guard let r = Renderer() else { expect(false, "no Metal"); return }
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        let ponds = [Pond(width: 1680, height: 1050, dpr: 1, water: Water.named("black")), Pond(width: 3440, height: 1440, dpr: 1, water: Water.named("black"))]
        let gps = ponds.map { _ in GPUPond(renderer: r) }
        let targets = [r.makeTarget(width: 1680, height: 1050), r.makeTarget(width: 3440, height: 1440)]
        let box = Box(left: 600, top: 350, right: 1080, bottom: 700)
        let n = ProcessInfo.processInfo.environment["LONG"] != nil ? 20000 : 600
        func time(_ name: String, _ body: () -> Void) { let c0 = cpu(); for _ in 0..<n { body() }; print(String(format: "    %@: %.3f ms per frame, both screens", name, (cpu() - c0) / Double(n) * 1000)) }
        time("advance") { for p in ponds { p.advance(1.0 / 60) } }
        time("gpuFrame") { for p in ponds { _ = p.gpuFrame(dim: box) } }
        time("foodOps") { for p in ponds { _ = p.foodOps() } }
        time("encode+commit, wait each 8") {
            var last: MTLCommandBuffer?
            for k in 0..<2 { let cb = r.makeCommandBuffer(); gps[k].encode(ponds[k], dim: box, into: targets[k], commandBuffer: cb); cb.commit(); last = cb }
            if Int.random(in: 0..<8) == 0 { last?.waitUntilCompleted() }
        }
    }
}

func registerGPUTime() {
    check("bench.gputime") {
        guard let r = Renderer() else { expect(false, "no Metal"); return }
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        let ponds = [Pond(width: 1680, height: 1050, dpr: 1, water: Water.named("black")), Pond(width: 3440, height: 1440, dpr: 1, water: Water.named("black"))]
        let gps = ponds.map { _ in GPUPond(renderer: r) }
        let targets = [r.makeTarget(width: 1680, height: 1050), r.makeTarget(width: 3440, height: 1440)]
        var gpuT = 0.0
        for k in 0..<2 {
            for _ in 0..<100 {
                ponds[k].advance(1.0 / 60)
                let cb = r.makeCommandBuffer(); gps[k].encode(ponds[k], dim: nil, into: targets[k], commandBuffer: cb); cb.commit(); cb.waitUntilCompleted()
                gpuT += cb.gpuEndTime - cb.gpuStartTime
            }
        }
        print(String(format: "    GPU time, both screens: %.3f ms per frame", gpuT / 100 * 1000))
        func empty(_ t: MTLTexture) -> MTLCommandBuffer {
            let cb = r.makeCommandBuffer()
            let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = t; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
            cb.makeRenderCommandEncoder(descriptor: p)!.endEncoding(); cb.commit(); return cb
        }
        let n = 3000, c0 = cpu()
        for i in 0..<n { let cbs = targets.map(empty); if i % 8 == 0 { cbs.last!.waitUntilCompleted() } }
        print(String(format: "    empty frame (wait each 8), both screens: %.3f ms CPU = %.2f%% at 60 fps", (cpu() - c0) / Double(n) * 1000, (cpu() - c0) / Double(n) * 6000))
    }
}

/// The clock layers drawn inside the pond pass must equal the old separate composite pass.
func registerLayerMerge() {
    check("gpu.layers-in-pass") {
        guard let r = Renderer() else { expect(false, "no Metal"); return }
        let gp = GPUPond(renderer: r)
        let pond = Pond(width: 1680, height: 1050, dpr: 1, water: Water.named("pond"))
        pond.seek(7.5)
        var px = [UInt8](repeating: 0, count: 64 * 32 * 4)
        for i in 0..<(64 * 32) { px[i * 4] = UInt8(i % 256); px[i * 4 + 1] = 200; px[i * 4 + 2] = 40; px[i * 4 + 3] = UInt8((i * 7) % 256) }
        let img = r.makeImage(width: 64, height: 32, rgba: px)
        let layers = [Renderer.Layer(texture: img, rect: CGRect(x: 600, y: 400, width: 300, height: 150)), Renderer.Layer(texture: img, rect: CGRect(x: 610.5, y: 420, width: 64, height: 32))]
        let a = r.makeTarget(width: 1680, height: 1050), b = r.makeTarget(width: 1680, height: 1050)
        let c1 = r.makeCommandBuffer(); gp.encode(pond, dim: nil, into: a, commandBuffer: c1, layers: layers); c1.commit(); c1.waitUntilCompleted()
        let c2 = r.makeCommandBuffer(); gp.encode(pond, dim: nil, into: b, commandBuffer: c2); r.composite(layers, into: b, commandBuffer: c2, load: true); c2.commit(); c2.waitUntilCompleted()
        let pa = r.read(a), pb = r.read(b)
        var diff = 0, inked = 0
        for i in 0..<(1680 * 1050) {
            if pa[i * 4] != pb[i * 4] || pa[i * 4 + 1] != pb[i * 4 + 1] || pa[i * 4 + 2] != pb[i * 4 + 2] { diff += 1 }
            if i % 1680 >= 600 && i % 1680 < 900 && i / 1680 >= 400 && i / 1680 < 550 && pa[i * 4 + 1] > 150 { inked += 1 }
        }
        print("    pixels different: \(diff), layer pixels seen: \(inked)")
        expect(inked > 1000, "the layer was not drawn")
        expect(diff == 0, "\(diff) pixels differ")
    }
}

/// The GPU clock and day marks against Mark.draw drawn by the CPU renderer.
func registerGPUMark() {
    for (word, spec) in [("19:02", { MarkSpec.title("19:02", innerWidth: 1680) }), ("Saturday", { MarkSpec.tag("Saturday", innerWidth: 1680) })] {
        for (water, now, later) in [("pond", 3.0, 0.0), ("pond", 0.6, 0.0), ("light", 3.0, 0.0), ("pond", 3.0, 0.4)] {
            check("gpu.mark.\(word).\(water).\(now)\(later > 0 ? ".moved" : "")") {
                guard let r = Renderer() else { expect(false, "no Metal"); return }
                let gp = GPUPond(renderer: r), gm = GPUMark(renderer: r)
                let pond = Pond(width: 1680, height: 1050, dpr: 2, water: Water.named(water))
                pond.seek(7.5)
                let m = Mark(raster: TextRaster.serif); m.dpr = 2
                m.build(spec(), now: 0)
                let look = Mark.Look(Water.named(water))
                let origin = (x: 600.0, y: 380.0)
                // one pond frame so the GPU tint and globals exist; the CPU reads the same tint
                let pt = r.makeTarget(width: 3360, height: 2100)
                let c0 = r.makeCommandBuffer(); gp.encode(pond, dim: nil, into: pt, commandBuffer: c0); c0.commit(); c0.waitUntilCompleted()
                // the app draws the marks after the pond moved on and before this frame's pond encode
                if later > 0 { pond.seek(7.5 + later) }
                let w = Int((m.size.w * 2).rounded()), h = Int((m.size.h * 2).rounded())
                let a = r.makeTarget(width: w, height: h), b = r.makeTarget(width: w, height: h)
                let (ops, G) = m.draw(now: now, look: look, origin: origin, pond: pond)
                r.draw(ops, scale: 2, into: a).waitUntilCompleted()
                let c1 = r.makeCommandBuffer(); gm.encode(m, look: look, origin: origin, now: now, pond: gp, pondValues: pond, scale: 2, into: b, commandBuffer: c1); c1.commit(); c1.waitUntilCompleted()
                let pa = r.read(a), pb = r.read(b)
                var ident = 0, within2 = 0, inked = 0
                for p in 0..<(w * h) {
                    var d = 0
                    for k in 0..<4 { d = max(d, abs(Int(pa[p * 4 + k]) - Int(pb[p * 4 + k]))) }
                    if d == 0 { ident += 1 }; if d <= 2 { within2 += 1 }
                    if pa[p * 4 + 3] > 0 { inked += 1 }
                }
                var gOff = 0
                if let G, let gt = gm.glow {
                    var gpx = [UInt8](repeating: 0, count: m.cols * m.rows * 4)
                    gt.getBytes(&gpx, bytesPerRow: m.cols * 4, from: MTLRegionMake2D(0, 0, m.cols, m.rows), mipmapLevel: 0)
                    for i in 0..<(m.cols * m.rows) {
                        let al = Int(G[i * 4 + 3])
                        for k in 0..<3 { if abs((Int(G[i * 4 + k]) * al + 127) / 255 - Int(gpx[i * 4 + k])) > 1 { gOff += 1; break } }
                        if abs(al - Int(gpx[i * 4 + 3])) > 1 { gOff += 1 }
                    }
                }
                let n = Double(w * h)
                print(String(format: "    inked %d px, identical %.3f%%, within 2 %.3f%%, glow cells off %d of %d", inked, Double(ident) / n * 100, Double(within2) / n * 100, gOff, m.cols * m.rows))
                expect(inked > 1000, "nothing drawn")
                expect(G != nil && gOff == 0, "glow cells off: \(gOff)")
                expect(Double(within2) / n >= 0.999, "within 2 \(Double(within2) / n)")
            }
        }
    }
}

/// After a long uptime the minute change must still settle the same on the GPU as on the CPU.
func registerMarkUptime() {
    check("gpu.mark.uptime") {
        guard let r = Renderer() else { expect(false, "no Metal"); return }
        let gp = GPUPond(renderer: r), gm = GPUMark(renderer: r)
        let pond = Pond(width: 1680, height: 1050, dpr: 2, water: Water.named("pond"))
        pond.seek(7.5)
        let pt = r.makeTarget(width: 3360, height: 2100)
        let c0 = r.makeCommandBuffer(); gp.encode(pond, dim: nil, into: pt, commandBuffer: c0); c0.commit(); c0.waitUntilCompleted()
        let m = Mark(raster: TextRaster.serif); m.dpr = 2
        let look = Mark.Look(Water.named("pond")), origin = (x: 600.0, y: 380.0)
        let t0 = 3 * 86400.0, t1 = 33 * 86400.0
        m.build(.title("19:02", innerWidth: 1680), now: t0)
        let w = Int((m.size.w * 2).rounded()), h = Int((m.size.h * 2).rounded())
        let b0 = r.makeTarget(width: w, height: h)
        let cz = r.makeCommandBuffer(); gm.encode(m, look: look, origin: origin, now: t0 + 5, pond: gp, pondValues: pond, scale: 2, into: b0, commandBuffer: cz); cz.commit(); cz.waitUntilCompleted()
        m.build(.title("19:03", innerWidth: 1680), now: t1)
        var worst = 0.0
        for k in 0..<12 {
            let now = t1 + 0.1 + Double(k) / 12
            let a = r.makeTarget(width: w, height: h), b = r.makeTarget(width: w, height: h)
            let (ops, _) = m.draw(now: now, look: look, origin: origin, pond: pond)
            r.draw(ops, scale: 2, into: a).waitUntilCompleted()
            let c1 = r.makeCommandBuffer(); gm.encode(m, look: look, origin: origin, now: now, pond: gp, pondValues: pond, scale: 2, into: b, commandBuffer: c1); c1.commit(); c1.waitUntilCompleted()
            let pa = r.read(a), pb = r.read(b)
            var off = 0
            for p in 0..<(w * h) { for q in 0..<4 where abs(Int(pa[p * 4 + q]) - Int(pb[p * 4 + q])) > 2 { off += 1; break } }
            worst = max(worst, Double(off) / Double(w * h))
        }
        print(String(format: "    worst frame %.3f%% of pixels off by more than 2", worst * 100))
        expect(worst <= 0.001, "worst \(worst)")
    }
}
