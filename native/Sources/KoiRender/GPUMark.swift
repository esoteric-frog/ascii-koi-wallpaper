import Foundation
import KoiEngine
import Metal

/// One clock or day mark drawn on the GPU (Mark.draw, pond.js:1013-1069, in float): the cell kernel works out
/// each cell's rect, glyph and glow, then one pass draws the rects and the glyphs into the mark's texture.
public final class GPUMark {
    static let glyphs = GPUPond.glyphs
    let r: Renderer
    let kernel: MTLComputePipelineState, carry: MTLComputePipelineState
    let pipe: MTLRenderPipelineState
    var built = -1
    var n = 0
    var cov: MTLBuffer?, born: MTLBuffer?, edge: MTLBuffer?, ex: MTLBuffer?, ey: MTLBuffer?, cells: MTLBuffer?
    var bornBase = 0.0
    public private(set) var glow: MTLTexture?
    /// per (glyph, brightness, x phase): atlas uv x, y, w, h, entry ox, oy; per glyph: advance, shift
    var table: MTLBuffer
    var tableKey = ""

    public init(renderer: Renderer) {
        r = renderer
        let opts = MTLCompileOptions()
        opts.fastMathEnabled = false
        let lib = try! r.device.makeLibrary(source: GPUPond.common + GPUMark.source, options: opts)
        kernel = try! r.device.makeComputePipelineState(function: lib.makeFunction(name: "markCells")!)
        carry = try! r.device.makeComputePipelineState(function: lib.makeFunction(name: "markCarry")!)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "markV"); d.fragmentFunction = lib.makeFunction(name: "markF")
        let c = d.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm
        c.isBlendingEnabled = true
        c.rgbBlendOperation = .add; c.alphaBlendOperation = .add
        c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipe = try! r.device.makeRenderPipelineState(descriptor: d)
        table = r.device.makeBuffer(length: GPUMark.glyphs.count * (8 * 4 * 8 + 2) * 4, options: .storageModeShared)!
    }

    func upload(_ m: Mark) {
        let d = m.gpuData
        n = m.cols * m.rows
        func buf<T>(_ a: [T]) -> MTLBuffer {
            a.withUnsafeBytes { r.device.makeBuffer(bytes: $0.baseAddress!, length: max(4, $0.count), options: .storageModeShared)! }
        }
        bornBase = Double(d.born.max() ?? 0) // newest birth: ages near it stay exact in float; older cells are settled anyway
        cov = buf(d.cov.isEmpty ? [0] : d.cov)
        born = buf(d.born.isEmpty ? [0] : d.born.map { Float(Double($0) - bornBase) })
        edge = buf(d.edge ?? [UInt8](repeating: 0, count: max(1, n)))
        ex = buf(d.ex.count == n ? d.ex : [Float](repeating: 0, count: max(1, n)))
        ey = buf(d.ey.count == n ? d.ey : [Float](repeating: 0, count: max(1, n)))
        cells = r.device.makeBuffer(length: max(1, n) * 48, options: .storageModePrivate)
        if d.glowK != 0 {
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(1, m.cols), height: max(1, m.rows), mipmapped: false)
            td.usage = [.shaderRead, .shaderWrite]
            glow = r.device.makeTexture(descriptor: td)
        } else { glow = nil }
        built = m.buildCount
    }

    func buildTable(font: String, scale s: Double) {
        let key = "\(font) \(s)"
        if key == tableKey { return }
        tableKey = key
        let per = 8 * 4 * 8 + 2
        let p = table.contents().bindMemory(to: Float.self, capacity: GPUMark.glyphs.count * per)
        for (gi, g) in GPUMark.glyphs.enumerated() {
            let o = gi * per
            for k in 0..<per { p[o + k] = 0 }
            if gi == 0 { continue }
            for lum in 0..<8 {
                for ph in 0..<4 {
                    guard let e = r.atlas.entry(g, font: font, scale: s, px: ph, lum: lum) else { continue }
                    let q = o + (lum * 4 + ph) * 8
                    p[q] = Float(e.e.x); p[q + 1] = Float(e.e.y); p[q + 2] = Float(e.e.w); p[q + 3] = Float(e.e.h)
                    p[q + 4] = Float(e.e.ox); p[q + 5] = Float(e.e.oy)
                    p[o + per - 2] = Float(e.adv); p[o + per - 1] = Float(e.shift)
                }
            }
        }
        r.atlas.upload()
    }

    /// Draws `m` at time `now` into `target` (cleared), and its glow cells into `glow`.
    public func encode(_ m: Mark, look: Mark.Look, origin: (x: Double, y: Double), now: Double, pond: GPUPond, pondValues: Pond,
                       scale s: Double, into target: MTLTexture, commandBuffer cb: MTLCommandBuffer) {
        if !m.ready { return }
        if m.buildCount != built { upload(m) }
        let d = m.gpuData
        let font = "700 \(toFixed1(d.ch * (d.edge != nil ? 0.95 : 1.1)))px"
        buildTable(font: font, scale: s)
        guard let cov, let born, let edge, let ex, let ey, let cells, let tint = pond.lastTint, pond.lastG.count >= 29 else { return }
        let tick = toInt32((now * 24).rounded(.down))
        var M: [Float] = [Float(m.cols), Float(m.rows), Float(d.cw), Float(d.ch), Float(d.tone), Float(d.glowK * look.glowScale), d.edge != nil ? 1 : 0, glow != nil ? 1 : 0,
                          Float(look.from.x), Float(look.from.y), Float(look.from.z), Float(look.to.x), Float(look.to.y), Float(look.to.z),
                          Float(look.water >> 16 & 255), Float(look.water >> 8 & 255), Float(look.water & 255),
                          Float(origin.x), Float(origin.y), Float(now - bornBase), Float(pondValues.cw), Float(pondValues.ch),
                          Float(pondValues.cols), Float(pondValues.rows), Float(s), 0, 0, 0]
        var T = tick
        var G = pond.lastG
        pondValues.refreshLight(&G)
        let enc = cb.makeComputeCommandEncoder()!
        enc.setComputePipelineState(kernel)
        enc.setBytes(&M, length: M.count * 4, index: 0)
        enc.setBytes(&G, length: G.count * 4, index: 1)
        enc.setBuffer(cov, offset: 0, index: 2); enc.setBuffer(born, offset: 0, index: 3); enc.setBuffer(edge, offset: 0, index: 4)
        enc.setBuffer(ex, offset: 0, index: 5); enc.setBuffer(ey, offset: 0, index: 6)
        enc.setBuffer(tint.0, offset: 0, index: 7); enc.setBuffer(tint.1, offset: 0, index: 8)
        enc.setBuffer(cells, offset: 0, index: 9)
        enc.setBytes(&T, length: 4, index: 10)
        if let glow { enc.setTexture(glow, index: 0) }
        enc.dispatchThreads(MTLSize(width: n, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        enc.memoryBarrier(scope: .buffers)
        enc.setComputePipelineState(carry)
        var N = Int32(n)
        enc.setBuffer(cells, offset: 0, index: 0)
        enc.setBytes(&N, length: 4, index: 1)
        enc.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        enc.endEncoding()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        let re = cb.makeRenderCommandEncoder(descriptor: pass)!
        re.setRenderPipelineState(pipe)
        var size = SIMD2<Float>(Float(target.width), Float(target.height))
        re.setVertexBuffer(cells, offset: 0, index: 0)
        re.setVertexBytes(&M, length: M.count * 4, index: 1)
        re.setVertexBuffer(table, offset: 0, index: 2)
        re.setVertexBytes(&size, length: 8, index: 4)
        re.setFragmentTexture(r.atlas.texture, index: 0)
        for layer in 0..<2 {
            var l = Int32(layer)
            re.setVertexBytes(&l, length: 4, index: 3)
            re.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n)
        }
        re.endEncoding()
    }

    static let source = """
    // glyph indices as GPUPond.glyphs: NOISE "/\\\\|=+*%#@", EDGE " |/-\\\\"
    constant int NOISE[9] = {13, 12, 11, 4, 5, 6, 8, 7, 9};
    constant int EDGE[5] = {0, 11, 13, 3, 12};
    struct MarkCell { float4 rect; float4 glyph; float2 goff; int g; int pad; };

    kernel void markCells(constant float* M [[buffer(0)]], constant float* G [[buffer(1)]], device const float* cov [[buffer(2)]],
                          device const float* born [[buffer(3)]], device const uchar* edge [[buffer(4)]], device const float* ex [[buffer(5)]],
                          device const float* ey [[buffer(6)]], device const uint* tintRGB [[buffer(7)]], device const float* tintA [[buffer(8)]],
                          device MarkCell* out [[buffer(9)]], constant int& tick [[buffer(10)]],
                          texture2d<float, access::write> glow [[texture(0)]], uint i [[thread_position_in_grid]]) {
        int cols = int(M[0]);
        int c = int(i) % cols, r = int(i) / cols;
        float cw = M[2], ch = M[3], tone = M[4], gk = M[5];
        float v = cov[i];
        int e = M[6] > 0 ? int(edge[i]) : 0;
        MarkCell o; o.rect = 0; o.glyph = 0; o.goff = 0; o.g = 0; o.pad = 0;
        float4 gw = 0;
        float3 from = float3(M[8], M[9], M[10]), to = float3(M[11], M[12], M[13]);
        if (v >= (e != 0 ? 0.06 : 0.12)) {
            float h = h2i(c + 7, r + 3), x = float(c) / float(cols), age = M[19] - born[i], settle = 0.15 + h * 0.95;
            if (age >= 0) {
                if (age < settle) {
                    o.g = NOISE[min(8, int(h2i(int(i), tick) * 9))];
                    o.glyph = float4(packC(mix(from, to, x)), tone * (0.25 + 0.5 * (age / settle)));
                } else {
                    float px = M[17] + (c + 0.5) * cw, py = M[18] + (r + 0.5) * ch;
                    int pc = int(floor(px / M[20])), pr = int(floor(py / M[21]));
                    float w = 0; bool has = false; float3 k = 0;
                    if (pc >= 0 && pr >= 0 && pc < int(M[22]) && pr < int(M[23])) {
                        int ti = pr * int(M[22]) + pc;
                        float ta = tintA[ti];
                        if (ta > 0) { uint n = tintRGB[ti]; k = float3(float((n >> 16) & 255), float((n >> 8) & 255), float(n & 255)); w = min(1.0f, ta * 1.15f); has = true; }
                    }
                    float l = clamp((caus(px, py, G) - 0.72) / 0.28, 0.0f, 1.0f), L = l * l * (3 - 2 * l);
                    float3 n3 = mix(from, to, x);
                    if (has) n3 += (k - n3) * w;
                    float3 col = n3 + (255 - n3) * 0.45 * L;
                    float3 fill = packC(col);
                    if (e != 0) {
                        o.g = EDGE[e]; o.goff = float2(ex[i], ey[i]);
                        o.glyph = float4(fill, tone * min(1.0f, 0.5 + v + 0.3 * L));
                    } else if (v >= 0.62) {
                        // raw alpha: markCarry applies the canvas rule (an alpha above 1 is ignored, the last valid one stays)
                        float a = tone * (0.68 + 0.27 * min(1.0f, (v - 0.62) / 0.3) + 0.1 * w + 0.12 * L);
                        o.rect = float4(fill, a);
                        o.g = v > 0.9 ? (h < 0.5 ? 7 : 9) : 8;
                        o.glyph = float4(M[14], M[15], M[16], 0.24 * tone);
                    } else {
                        o.g = v > 0.32 ? 5 : 2;
                        o.glyph = float4(fill, tone * 0.85);
                    }
                    float ga = gk * tone * (v >= 0.62 ? 1 : v) * (0.16 + 0.6 * w + 0.32 * L);
                    float3 cc = clamp(rint(col), 0.0f, 255.0f);
                    float aa = clamp(rint(min(255.0f, ga * 255)), 0.0f, 255.0f);
                    gw = float4(floor((cc * aa + 127) / 255) / 255, aa / 255);
                }
            }
        }
        out[i] = o;
        if (M[7] > 0) glow.write(gw, uint2(c, r));
    }

    // one thread, in cell order, as the canvas sets globalAlpha (texts come after all rects, so only rects matter)
    kernel void markCarry(device MarkCell* cells [[buffer(0)]], constant int& n [[buffer(1)]], uint t [[thread_position_in_grid]]) {
        if (t != 0) return;
        float last = 1;
        for (int i = 0; i < n; i++) {
            float a = cells[i].rect.w;
            if (a <= 0) continue;
            if (a <= 1) last = a; else cells[i].rect.w = last;
        }
    }

    struct V { float4 pos [[position]]; float2 uv; float4 color; float solid; };
    vertex V markV(uint vid [[vertex_id]], uint iid [[instance_id]], device const MarkCell* cells [[buffer(0)]], constant float* M [[buffer(1)]],
                   device const float* table [[buffer(2)]], constant int& layer [[buffer(3)]], constant float2& size [[buffer(4)]]) {
        int cols = int(M[0]);
        int c = int(iid) % cols, r = int(iid) / cols;
        float cw = M[2], ch = M[3], s = M[24];
        MarkCell d = cells[iid];
        float4 rect = 0, uv = float4(0, 0, -1, 0), col = 0;
        if (layer == 0) {
            if (d.rect.w > 0) {
                float gap = cw * 0.06, x0 = floor((c * cw + gap) * s + 0.5), y0 = floor((r * ch + gap) * s + 0.5);
                rect = float4(x0, y0, floor(((c + 1) * cw - gap) * s + 0.5) - x0, floor(((r + 1) * ch - gap) * s + 0.5) - y0);
                col = float4(d.rect.rgb / 255, d.rect.w);
            }
        } else if (d.g > 0 && d.glyph.w > 0) {
            int per = 8 * 4 * 8 + 2;
            device const float* gt = table + d.g * per;
            float adv = gt[per - 2], shift = gt[per - 1];
            float gx = (c * cw + cw / 2 + d.goff.x) * s, gy = (r * ch + ch / 2 + d.goff.y) * s;
            float ox = gx - adv * s / 2, fx = floor(ox);
            int ph = int(rint((ox - fx) * 4));
            if (ph == 4) { ph = 0; fx += 1; }
            float oy = ceil(gy + shift * s);
            int lum = int((d.glyph.r * 0.2126 + d.glyph.g * 0.7152 + d.glyph.b * 0.0722) / 255 * 7 + 0.5);
            device const float* e = gt + (lum * 4 + ph) * 8;
            if (e[2] > 0) {
                rect = float4(fx - e[4], oy - e[5], e[2], e[3]);
                uv = float4(e[0], e[1], e[2], e[3]);
                col = float4(d.glyph.rgb / 255, d.glyph.w);
            }
        }
        V o;
        float2 k = float2(vid & 1, vid >> 1);
        float2 p = rect.xy + k * rect.zw;
        o.pos = rect.z > 0 ? float4(p / size * float2(2, -2) + float2(-1, 1), 0, 1) : float4(-2, -2, 0, 1);
        o.uv = uv.xy + k * uv.zw;
        o.color = col;
        o.solid = uv.z < 0 ? 1 : 0;
        return o;
    }
    fragment float4 markF(V v [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
        float cov = v.solid > 0.5 ? 1.0 : atlas.read(uint2(v.uv)).r;
        float a = v.color.a * cov;
        return float4(v.color.rgb * a, a);
    }
    """
}
