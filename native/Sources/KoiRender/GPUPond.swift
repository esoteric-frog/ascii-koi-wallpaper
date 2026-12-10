import Foundation
import KoiEngine
import Metal

/// The pond's per-cell work on the GPU, in float: the koi cells (pond.js:357-439), the shadows, the open
/// water (pond.js:800-820) and the draw of every cell, with no per-cell work on the CPU.
/// The CPU engine (Pond.render) stays the exact reference; checks compare the two.
public final class GPUPond {
    /// Glyphs the cells can show; the shader uses these indices.
    static let glyphs: [String] = [" ", ".", ":", "-", "=", "+", "*", "#", "%", "@", "o", "|", "\\", "/", "·", "~"]
    let r: Renderer
    let koiK: MTLComputePipelineState, waterK: MTLComputePipelineState
    let cellPipe: MTLRenderPipelineState
    var nCells = 0
    var cells: MTLBuffer?, mask: MTLBuffer?
    /// per frame in flight: fish, rings, wake, tint rgb, tint alpha
    var sets: [(fish: MTLBuffer, rings: MTLBuffer, wake: MTLBuffer, tintRGB: MTLBuffer, tintA: MTLBuffer)] = []
    var frame = 0
    var table: MTLBuffer
    var tableKey = ""

    public init(renderer: Renderer) {
        r = renderer
        let opts = MTLCompileOptions()
        opts.fastMathEnabled = false
        let lib = try! r.device.makeLibrary(source: GPUPond.source, options: opts)
        koiK = try! r.device.makeComputePipelineState(function: lib.makeFunction(name: "koiCells")!)
        waterK = try! r.device.makeComputePipelineState(function: lib.makeFunction(name: "waterCells")!)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "cellV"); d.fragmentFunction = lib.makeFunction(name: "cellF")
        let c = d.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm
        c.isBlendingEnabled = true
        c.rgbBlendOperation = .add; c.alphaBlendOperation = .add
        c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        cellPipe = try! r.device.makeRenderPipelineState(descriptor: d)
        table = r.device.makeBuffer(length: GPUPond.glyphs.count * 8 * 32, options: .storageModeShared)!
    }

    func resize(_ n: Int) {
        nCells = n
        cells = r.device.makeBuffer(length: max(1, n) * 48, options: .storageModeShared)
        mask = r.device.makeBuffer(length: max(1, n) * 8, options: .storageModePrivate)
        sets = (0..<3).map { _ in (
            r.device.makeBuffer(length: GPUFrame.fishStride * 4 * GPUFrame.maxFish, options: .storageModeShared)!,
            r.device.makeBuffer(length: GPUFrame.ringStride * 4 * 256, options: .storageModeShared)!,
            r.device.makeBuffer(length: max(1, n) * 4, options: .storageModeShared)!,
            r.device.makeBuffer(length: max(1, n) * 4, options: .storageModeShared)!,
            r.device.makeBuffer(length: max(1, n) * 4, options: .storageModeShared)!) }
    }

    /// Where each glyph's mask sits from a cell's top-left (device px), per text brightness (8 steps):
    /// the canvas places "600 Npx" text at the cell centre, so the offset is the same in every cell.
    func buildTable(cw: Double, ch: Double, scale s: Double) {
        let font = "600 \(Int(jsRound(ch * 0.74)))px"
        let key = "\(font) \(cw) \(s)"
        if key == tableKey { return }
        tableKey = key
        let p = table.contents().bindMemory(to: Float.self, capacity: GPUPond.glyphs.count * 64)
        for (gi, g) in GPUPond.glyphs.enumerated() {
            for lum in 0..<8 {
                let o = (gi * 8 + lum) * 8
                for k in 0..<8 { p[o + k] = 0 }
                if gi == 0 { continue }
                let v = UInt32((Double(lum) / 7 * 255).rounded())
                guard let m = r.atlas.place(g, font: font, scale: s, x: cw / 2 * s, y: ch / 2 * s, rgb: v << 16 | v << 8 | v) else { continue }
                p[o] = m.rect.x; p[o + 1] = m.rect.y; p[o + 2] = m.rect.z; p[o + 3] = m.rect.w
                p[o + 4] = m.uv.x; p[o + 5] = m.uv.y; p[o + 6] = m.uv.z; p[o + 7] = m.uv.w
            }
        }
        r.atlas.upload()
    }

    /// Encodes the whole pond frame (water, shadows, tiles, glyphs, food) into `target`.
    public func encode(_ pond: Pond, dim: Box?, into target: MTLTexture, commandBuffer cb: MTLCommandBuffer, layers: [Renderer.Layer] = []) {
        if pond.cellCount != nCells { resize(pond.cellCount) }
        guard let cells, let mask else { return }
        let f = pond.gpuFrame(dim: dim)
        let s = pond.dpr
        buildTable(cw: pond.cw, ch: pond.ch, scale: s)
        frame = (frame + 1) % sets.count
        let set = sets[frame]
        f.fish.withUnsafeBytes { if $0.count > 0 { set.fish.contents().copyMemory(from: $0.baseAddress!, byteCount: min($0.count, set.fish.length)) } }
        let nRings = min(256, f.rings.count / GPUFrame.ringStride)
        f.rings.withUnsafeBytes { if nRings > 0 { set.rings.contents().copyMemory(from: $0.baseAddress!, byteCount: nRings * GPUFrame.ringStride * 4) } }
        set.wake.contents().copyMemory(from: pond.wakeCells, byteCount: nCells * 4)
        var G = f.globals
        G[6] = Float(nRings)
        lastG = G

        let enc = cb.makeComputeCommandEncoder()!
        let tg = MTLSize(width: 64, height: 1, depth: 1), grid = MTLSize(width: nCells, height: 1, depth: 1)
        enc.setComputePipelineState(koiK)
        enc.setBytes(&G, length: G.count * 4, index: 0)
        enc.setBuffer(set.fish, offset: 0, index: 1)
        enc.setBuffer(cells, offset: 0, index: 2)
        enc.setBuffer(mask, offset: 0, index: 3)
        enc.setBuffer(set.tintRGB, offset: 0, index: 4)
        enc.setBuffer(set.tintA, offset: 0, index: 5)
        enc.dispatchThreads(grid, threadsPerThreadgroup: tg)
        enc.setComputePipelineState(waterK)
        enc.setBuffer(set.rings, offset: 0, index: 4)
        enc.setBuffer(set.wake, offset: 0, index: 5)
        enc.dispatchThreads(grid, threadsPerThreadgroup: tg)
        enc.endEncoding()

        let P = pond.P
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: P.water.x / 255, green: P.water.y / 255, blue: P.water.z / 255, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        let re = cb.makeRenderCommandEncoder(descriptor: pass)!
        re.setRenderPipelineState(cellPipe)
        let dot = pack(P.dot)
        let dr: Double = Double((dot >> 16) & 255), dg: Double = Double((dot >> 8) & 255), db: Double = Double(dot & 255)
        let dy: Double = (dr * 0.2126 + dg * 0.7152 + db * 0.0722) / 255
        let dotLum = Int(dy * 7 + 0.5)
        let shade = P.dark ? UInt32(0) : pack(mul(P.water, 0.55))
        func c4(_ v: UInt32, _ w: Float) -> SIMD4<Float> { SIMD4(Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255, w) }
        var colours = [c4(dot, Float(dotLum)), c4(shade, 0)]
        var size = SIMD2<Float>(Float(target.width), Float(target.height))
        re.setVertexBuffer(cells, offset: 0, index: 0)
        re.setVertexBytes(&G, length: G.count * 4, index: 1)
        re.setVertexBuffer(table, offset: 0, index: 2)
        re.setVertexBytes(&colours, length: 32, index: 4)
        re.setVertexBytes(&size, length: 8, index: 5)
        re.setFragmentTexture(r.atlas.texture, index: 0)
        for layer in 0..<4 {
            var l = Int32(layer)
            re.setVertexBytes(&l, length: 4, index: 3)
            re.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: nCells)
        }
        // food and bubbles: few calls, through the generic quad path
        let food = pond.foodOps()
        if !food.isEmpty {
            r.build(food, scale: s)
            r.atlas.upload()
            r.encodeQuads(re, target: target)
        }
        r.encodeLayers(layers, re, target: target) // the clock, day, glow and date, in the same pass
        re.endEncoding()
        // the marks read the koi tint of this frame from the next frame on
        pond.tintSource = (UnsafePointer(set.tintRGB.contents().bindMemory(to: UInt32.self, capacity: nCells)),
                           UnsafePointer(set.tintA.contents().bindMemory(to: Float.self, capacity: nCells)))
    }

    /// After a finished frame: per cell (tile rgb, tile alpha, glyph index, glyph rgb, glyph alpha, shade, water glyph, water alpha). Checks only.
    public func readCells() -> [(tile: SIMD4<Float>, g: Int, glyph: SIMD4<Float>, shade: Float, w: Int, wA: Float)] {
        guard let cells else { return [] }
        let p = cells.contents()
        return (0..<nCells).map { i in
            let b = p + i * 48
            return (b.load(as: SIMD4<Float>.self), Int(b.load(fromByteOffset: 40, as: Int32.self)), b.load(fromByteOffset: 16, as: SIMD4<Float>.self),
                    b.load(fromByteOffset: 32, as: Float.self), Int(b.load(fromByteOffset: 44, as: Int32.self)), b.load(fromByteOffset: 36, as: Float.self))
        }
    }
    public static func glyphIndex(_ code: UInt16) -> Int { glyphs.firstIndex(of: String(UnicodeScalar(code)!)) ?? -1 }

    /// The last frame's globals and tint (the clock reads them; one frame old).
    public internal(set) var lastG: [Float] = []
    var lastTint: (MTLBuffer, MTLBuffer)? { sets.isEmpty ? nil : (sets[frame].tintRGB, sets[frame].tintA) }

    /// Shared helpers (also used by GPUMark).
    static let common = """
    #include <metal_stdlib>
    using namespace metal;
    constant int N = 10;
    constant float SUB[8] = {0.25, 0.25, 0.75, 0.25, 0.25, 0.75, 0.75, 0.75};
    constant float PI = 3.14159265358979;

    struct CellOut { float4 tile; float4 glyph; float shade; float wA; int g; int w; };
    struct Hit { int kind; float across; float rs; float ra; };
    struct Samp { float D; float S; float V; float TX; float TY; int SEG; Hit hit; };

    inline float sstep(float a, float b, float x) { float k = clamp((x - a) / (b - a), 0.0f, 1.0f); return k * k * (3 - 2 * k); }
    inline float h2i(int a, int b) {
        uint x = uint(a) * 0x27d4eb2du ^ uint(b) * 0x165667b1u;
        x = (x ^ (x >> 15)) * 0x85ebca6bu;
        x ^= x >> 13;
        x *= 0xc2b2ae35u;
        return float(x ^ (x >> 16)) * (1.0f / 4294967296.0f);
    }
    // noise(vx + ox, vy + oy, seed), with the whole parts ox, oy kept as integers
    inline float noiseO(float vx, int ox, float vy, int oy, int seed) {
        float xi = floor(vx), yi = floor(vy), u = sstep(0, 1, vx - xi), v = sstep(0, 1, vy - yi);
        int X = int(xi) + ox + seed * 131, Y = int(yi) + oy;
        float a = h2i(X, Y), b = h2i(X + 1, Y), c = h2i(X, Y + 1), d = h2i(X + 1, Y + 1);
        return mix(mix(a, b, u), mix(c, d, u), v);
    }
    inline float caus(float x, float y, constant float* G) {
        float n1 = noiseO(x / 46 + G[17], int(G[16]), y / 46 + G[19], int(G[18]), 7);
        float n2 = noiseO(x / 39 + G[21], int(G[20]), y / 52 + G[23], int(G[22]), 11);
        return 1 - min(1.0f, fabs(n1 - n2) * 5.5f);
    }
    inline float halfW(float s, device const float* F) {
        float snout = F[152], mid = F[153], bodyEnd = F[154], widthScale = F[157], fatness = F[158];
        int shapeMode = int(F[174] + 0.5f);
        float base = 0.0f;
        if (shapeMode == 1) {
            if (s < 0.14f) base = snout * pow(max(0.0f, sin(s / 0.14f * PI)), 0.55f);
            else if (s < 0.21f) base = 0.044f;
            else if (s <= 0.84f) base = mid * pow(max(0.0f, sin((s - 0.21f) / 0.63f * PI)), 0.56f);
            else if (s <= bodyEnd) base = 0.024f * max(0.0f, 1.0f - (s - 0.84f) / max(0.01f, bodyEnd - 0.84f));
        } else if (shapeMode == 2) {
            if (s < 0.24f) base = snout * pow(max(0.0f, sin(s / 0.24f * PI / 2.0f)), 0.65f);
            else if (s <= bodyEnd) {
                float u = clamp((s - 0.08f) / max(0.01f, bodyEnd - 0.08f), 0.0f, 1.0f);
                base = mid * pow(max(0.0f, sin(u * PI)), 0.55f);
            }
        } else if (shapeMode == 3) {
            if (s < 0.14f) base = snout * pow(max(0.0f, sin(s / 0.14f * PI / 2.0f)), 0.8f);
            else if (s < 0.44f) base = mid;
            else if (s <= bodyEnd) {
                float u = (s - 0.44f) / max(0.01f, bodyEnd - 0.44f);
                float segWave = 0.88f + 0.12f * sin(s * 56.0f);
                base = (0.098f - 0.046f * u) * segWave;
            }
        } else {
            base = s < 0.1f ? snout * pow(sin(s / 0.1f * PI / 2.0f), 0.6f)
                 : s < 0.3f ? snout + (mid - snout) * sstep(0.1f, 0.3f, s)
                 : 0.03f + (mid - 0.03f) * (1.0f - sstep(0.3f, bodyEnd, s));
        }
        if (fatness <= 0.0f) return base * widthScale;
        float headFade = sstep(0.05f, 0.20f, s);
        float tailFade = 1.0f - sstep(0.48f, bodyEnd, s);
        float maxBulge = (shapeMode == 1 || shapeMode == 3) ? 0.16f
            : (shapeMode == 2 || mid >= 0.18f) ? 0.28f
            : 0.40f;
        float belly = 1.0f + fatness * maxBulge * headFade * tailFade;
        return base * widthScale * belly;
    }
    inline float tailW(float s, device const float* F) {
        float tailWidth = F[155], tailFlare = F[159], tailStart = F[170], tailBase = F[171];
        return (tailBase + tailWidth * pow(sstep(tailStart, 1.0f, s), 0.85f)) * tailFlare;
    }
    inline bool finT(float s, float a, float rootS, device const float* F, thread Hit& h) {
        if (F[3] <= 0.0f || F[4] <= 0.0f) return false;
        float ds = s - rootS, da = a - F[0];
        float along = ds * F[1] + da * F[2] - F[3], perp = -ds * F[2] + da * F[1];
        float p = along / F[3], q = perp / F[4];
        if (p * p + q * q > 1) return false;
        h.kind = 2; h.rs = ds; h.ra = da; return true;
    }
    inline bool classify(float s, float a, float past, float flare, device const float* fins, float ahead, float lateral, device const float* F, thread Hit& h) {
        h.kind = 0; h.across = 1; h.rs = 1; h.ra = 0;
        float barbelLen = F[160];
        int shapeMode = int(F[174] + 0.5f);
        if (ahead > 0) {
            if (shapeMode == 3) {
                if (ahead < 0.22f) {
                    float clawLat = 0.062f + 0.078f * sin(ahead / 0.22f * PI);
                    float clawW = ahead > 0.08f ? 0.030f : 0.018f;
                    if (fabs(lateral - clawLat) < clawW) {
                        h.kind = 1;
                        h.across = fabs(lateral - clawLat) / clawW;
                        return true;
                    }
                }
                if (barbelLen > 0 && ahead < barbelLen && fabs(lateral - (0.030f + ahead * 0.92f)) < 0.013f) { h.kind = 5; return true; }
                return false;
            }
            if (barbelLen > 0 && ahead < barbelLen && fabs(lateral - (0.042f + ahead * 0.75f)) < 0.015f) { h.kind = 5; return true; }
            return false;
        }
        float bodyEnd = F[154], widthScale = F[157], fatness = F[158];
        float maxW = max(0.03f, max(F[152], F[153])) * widthScale * (1.0f + fatness * 0.55f) + 0.001f;
        if (s <= bodyEnd && a <= maxW) {
            float w = halfW(s, F);
            if (w > 0.0f && a <= w) {
                h.across = a / w;
                float eyeScale = F[163];
                bool isEye = false;
                if (eyeScale > 0.0f) {
                    if (shapeMode == 1) isEye = (s > 0.04f && s < 0.085f && h.across > 0.50f && h.across < 0.88f);
                    else if (shapeMode == 2) isEye = (s > 0.075f && s < 0.145f && h.across > 0.56f && h.across < 0.92f);
                    else if (eyeScale == 1.0f) isEye = (s > 0.056f && s < 0.084f && h.across > 0.5f && h.across < 0.78f);
                    else isEye = (fabs(s - 0.07f) < 0.014f * eyeScale && fabs(h.across - 0.64f) < 0.14f * eyeScale);
                }
                bool isRidge = F[161] > 0.5f && s > 0.3f && s < 0.6f && h.across < 0.13f;
                h.kind = isEye ? 3 : isRidge ? 4 : 1;
                return true;
            }
        }
        if (shapeMode == 2) {
            if (s > 0.54f && s <= 0.96f && past <= 0.0f) {
                float u = (s - 0.54f) / 0.42f;
                float legA = (0.052f + u * 0.135f) * F[159] * (0.9f + 0.12f * flare);
                float legW = (s > 0.78f ? 0.044f : 0.028f) * widthScale;
                if (fabs(a - legA) <= legW) {
                    h.kind = s > 0.78f ? 2 : 1;
                    h.across = fabs(a - legA) / legW;
                    h.rs = 1; h.ra = u * 0.6f;
                    return true;
                }
            }
            return finT(s, a, F[164], fins, h);
        }
        float tailStart = F[170], tailFork = F[156];
        if (s > tailStart - 0.02f && past <= 0 && (F[171] > 0.0f || F[155] > 0.0f)) {
            float tw = tailW(s, F) * flare;
            if (a <= tw && s <= (1.0f - tailFork) + tailFork * (a / tw)) { h.kind = 2; h.rs = 1; h.ra = (a / tw) * 0.8f; return true; }
        }
        if (finT(s, a, F[164], fins, h)) return true;
        if (F[162] > 0.5f && fins[8] > 0.0f && fins[9] > 0.0f) {
            return finT(s, a, F[165], fins + 5, h);
        }
        return false;
    }
    inline bool sample(device const float* F, float px, float py, float L, int from, int to, thread Samp& m) {
        device const float* seg = F + 48;
        float best = INFINITY, bs = 0, sgn = 1, past = 0, ahead = 0, lateral = 0;
        for (int n = from; n <= to; n++) {
            device const float* o = seg + n * 7;
            float ax = o[0], ay = o[1], sx = o[2], sy = o[3], len2 = o[4];
            float raw = ((px - ax) * sx + (py - ay) * sy) / len2, u = clamp(raw, 0.0f, 1.0f);
            float ex = px - ax - sx * u, ey = py - ay - sy * u, d2 = ex * ex + ey * ey;
            if (d2 < best) {
                float len = o[5], cross = sx * (py - ay) - sy * (px - ax);
                best = d2; bs = (o[6] + u * len) / F[1]; sgn = cross >= 0 ? 1 : -1;
                past = n == N - 2 ? max(0.0f, raw - 1) * len : 0;
                ahead = n == 0 ? max(0.0f, -raw) * len : 0;
                lateral = fabs(cross) / len; m.TX = sx / len; m.TY = sy / len; m.SEG = n;
            }
        }
        m.D = sqrt(best); m.S = bs; m.V = m.D * sgn;
        return classify(bs, m.D / L, past / L, sgn > 0 ? F[2] : F[3], sgn > 0 ? F + 28 : F + 38, ahead / L, lateral / L, F, m.hit);
    }
    inline bool inPatch(device const float* m, float s, float vn, float wob) {
        float a = (s - m[0]) / m[2], b = (vn - m[1]) / m[3];
        return a * a + b * b < 1 + wob;
    }
    inline int skin(device const float* F, float s, float vn, float across) {
        float bodyEnd = F[154];
        if (across > 0.9f || s > bodyEnd - 0.02f) return 0;
        int pat = int(F[166]);
        if (pat == 1) return 1;
        int seed = int(F[11]);
        float wob = (noiseO(s * 13, seed, vn * 28, 0, seed) - 0.5f) * 0.65f;
        if (pat == 2) {
            if (s < 0.11f) return 0;
            float band = sin((s + wob * 0.03f) * 44.0f + float(seed) * 0.7f);
            return band > 0.35f ? 2 : (band > 0.05f ? 1 : 0);
        }
        for (int j = 0; j < int(F[15]); j++) if (inPatch(F + 127 + j * 4, s, vn, wob)) return 2;
        if (pat == 3) {
            float mottle = noiseO(s * 24, seed, vn * 38, 0, seed + 3);
            if (mottle > 0.78f) return 2;
        }
        for (int j = 0; j < int(F[14]); j++) if (inPatch(F + 111 + j * 4, s, vn, wob)) return 1;
        if (pat == 3) {
            float mottle = noiseO(s * 24, seed, vn * 38, 0, seed + 3);
            if (mottle < 0.24f) return 1;
        }
        return 0;
    }
    inline int lineGlyph(float dx, float dy) {
        float d = sqrt(dx * dx + dy * dy); if (d == 0) d = 1;
        return fabs(dy) < 0.38 * d ? 3 : fabs(dx) < 0.38 * d ? 11 : dx * dy > 0 ? 12 : 13;
    }
    inline float dimAt(float x, float y, constant float* G) {
        if (G[7] == 0) return 1;
        float dx = max(max(G[8] - x, 0.0f), x - G[10]), dy = max(max(G[9] - y, 0.0f), y - G[11]);
        return 0.1 + 0.9 * sstep(0, G[12], sqrt(dx * dx + dy * dy));
    }
    inline float3 packC(float3 c) { return clamp(trunc(c), 0.0f, 255.0f); }
    inline float3 rgbAt(device const float* F, int k) { return float3(F[16 + k * 3], F[17 + k * 3], F[18 + k * 3]); }

    """

    static let source = common + """
    kernel void koiCells(constant float* G [[buffer(0)]], device const float* fish [[buffer(1)]], device CellOut* cells [[buffer(2)]],
                         device uint* mask [[buffer(3)]], device uint* tintRGB [[buffer(4)]], device float* tintA [[buffer(5)]], uint i [[thread_position_in_grid]]) {
        int cols = int(G[2]);
        int c = int(i) % cols, r = int(i) / cols;
        float cw = G[0], ch = G[1], diag = G[13], x = c * cw, y = r * ch;
        bool dark = G[4] > 0;
        CellOut o; o.tile = 0; o.glyph = 0; o.shade = 0; o.wA = 0; o.g = 0; o.w = 0;
        uint mk0 = 0, mk1 = 0; uint tRGB = 0; float tA2 = 0;
        int nf = int(G[5]);
        for (int fi = 0; fi < nf; fi++) {
            device const float* F = fish + fi * 176;
            if (c < int(F[4]) || c > int(F[5]) || r < int(F[6]) || r > int(F[7])) continue;
            float L = F[0];
            Samp m;
            bool got = sample(F, x + cw / 2, y + ch / 2, L, 0, N - 2, m);
            if (!got && m.D > L * (m.S > 0.4f && m.S < 0.62f ? F[172] : F[173]) + diag) continue;
            int kind = m.hit.kind; float across = m.hit.across, rs = m.hit.rs, ra = m.hit.ra, s = m.S, v = m.V, tx = m.TX, ty = m.TY;
            int from = max(0, m.SEG - 2), to = min(N - 2, m.SEG + 2);
            int hits = got ? 1 : 0;
            bool deep = got && kind == 1 && s > 0.05f && s < (F[154] - 0.06f) && halfW(s, F) * L - m.D > diag * 0.4f;
            if (deep) hits = 5;
            for (int q = 0; !deep && q < 8; q += 2) {
                Samp m2;
                if (!sample(F, x + SUB[q] * cw, y + SUB[q + 1] * ch, L, from, to, m2)) continue;
                if (hits == 0) { kind = m2.hit.kind; across = m2.hit.across; rs = m2.hit.rs; ra = m2.hit.ra; s = m2.S; v = m2.V; tx = m2.TX; ty = m2.TY; }
                hits++;
            }
            if (hits == 0) continue;
            float cover = hits / 5.0, dim = dimAt(x + cw / 2, y + ch / 2, G), side = v >= 0 ? 1 : -1, alphaBase = F[8];
            bool isTranslucent = F[167] > 0.5f;
            bool hasShimmer = F[168] > 0.5f;
            bool hasTile = false; float3 tile = 0; float tA = 0; int g = 0; float3 gC = 0; float gA = 0;
            float3 fin = rgbAt(F, 3);
            if (kind == 5) {
                g = lineGlyph(tx, ty); gC = fin; gA = 0.7 * alphaBase;
            } else if (kind == 2) {
                float nx = -ty * side, ny = tx * side;
                g = lineGlyph(rs * tx + ra * nx, rs * ty + ra * ny);
                hasTile = true; tile = fin; tA = (dark ? 0.26f : 0.42f) * cover * alphaBase * (isTranslucent ? 0.45f : 1.0f);
                gC = fin * (dark ? 1.1 : 0.8); gA = (dark ? 0.55 : 0.6) * alphaBase;
            } else {
                float nz = sqrt(max(0.0f, 1 - across * across));
                float nxs = -ty * side * across, nys = tx * side * across;
                float gl = sstep(0.62, 0.96, caus(x + cw / 2, y + ch / 2, G)) * nz;
                float lit = clamp(0.76 + 0.26 * nz + 0.2 * (nxs * -0.6 + nys * -0.8) + 0.3 * gl, 0.62, 1.34);
                int sk = kind == 3 ? -1 : skin(F, s, v / L, across);
                float3 base = kind == 3 ? float3(G[24], G[25], G[26]) : sk == 1 ? rgbAt(F, 1) : sk == 2 ? rgbAt(F, 2) : rgbAt(F, 0);
                float3 tl = base * lit;
                hasTile = true; tile = tl; tA = (cover >= 0.6f ? 1.0f : cover * 1.4f) * alphaBase * (isTranslucent && kind != 3 ? 0.34f : 1.0f);
                if (kind != 3) {
                    float3 p = packC(tl);
                    tRGB = (uint(p.x) << 16) | (uint(p.y) << 8) | uint(p.z);
                    tA2 = tA * (sk == 1 ? 1 : sk == 2 ? (dark ? 0.4 : 0.6) : (dark ? 0.7 : 0.25)) * (1 + 0.6 * gl);
                }
                if (kind == 3) { g = 10; gC = rgbAt(F, 0); gA = 0.95 * alphaBase; }
                else {
                    int idx = int(clamp(1 + floor((1.08 - lit) / 0.46 * 6 + 0.5) + (kind == 4 ? 2 : 0), 1.0f, 9.0f));
                    g = idx; gC = base * (dark ? (sk == 0 ? 0.55 : 1.35) : 0.5); gA = 0.62 * alphaBase;
                    if (isTranslucent && across > 0.72f) { gA = 0.82f * alphaBase; }
                    if (gl > 0.5 && kind != 4) { g = 6; gC = mix(base, float3(255), 0.75); gA = (0.45 + 0.4 * gl) * alphaBase; }
                    if (hasShimmer && kind == 1) {
                        float sh = h2i(c + int(F[11]), r);
                        float wave = 0.5f + 0.5f * sin(G[14] * 2.0f + sh * 900.0f);
                        if (sh < 0.08f && wave > 0.72f) { g = 6; gC = mix(base, float3(255), 0.85f); gA = (0.65f + 0.3f * wave) * alphaBase; }
                    }
                }
                if (cover >= 0.6) {
                    if (fi < 32) mk0 |= (1u << uint(fi)); else mk1 |= (1u << uint(fi - 32));
                }
            }
            if (hasTile) { o.tile = float4(packC(tile), tA * dim); }
            o.g = g; o.glyph = float4(packC(gC), gA * dim);
        }
        cells[i] = o; mask[i * 2] = mk0; mask[i * 2 + 1] = mk1; tintRGB[i] = tRGB; tintA[i] = tA2;
    }

    kernel void waterCells(constant float* G [[buffer(0)]], device const float* fish [[buffer(1)]], device CellOut* cells [[buffer(2)]],
                           device const uint* mask [[buffer(3)]], device const float* rings [[buffer(4)]], device const float* wake [[buffer(5)]],
                           uint i [[thread_position_in_grid]]) {
        int cols = int(G[2]);
        int c = int(i) % cols, r = int(i) / cols;
        float cw = G[0], ch = G[1];
        bool dark = G[4] > 0;
        CellOut o = cells[i];
        // the shadow this cell gets from a koi cell (sdc, sdr) up and left of it
        float sh = 0;
        for (int fi = 0; fi < int(G[5]); fi++) {
            device const float* F = fish + fi * 176;
            int sc = c - int(F[12]), sr = r - int(F[13]);
            if (sc < 0 || sr < 0) continue;
            uint mword = fi < 32 ? mask[(sr * cols + sc) * 2] : mask[(sr * cols + sc) * 2 + 1];
            uint mbit = fi < 32 ? (1u << uint(fi)) : (1u << uint(fi - 32));
            if ((mword & mbit) == 0) continue;
            float d = dimAt(sc * cw + cw / 2, sr * ch + ch / 2, G);
            float shadowMult = F[167] > 0.5f ? 0.35f : 1.0f;
            sh = max(sh, (dark ? 0.55f : 0.22f) * (0.5f + 0.5f * F[9]) * d * F[10] * shadowMult);
        }
        o.shade = sh;
        o.w = 0; o.wA = 0;
        if (!(o.tile.w > 0) && !(o.glyph.w > 0)) {
            float x = c * cw + cw / 2, y = r * ch + ch / 2;
            float ba = -1; int bg = 0;
            for (int k = 0; k < int(G[6]); k++) {
                device const float* R = rings + k * 8;
                float age = R[2], life = 1 - age / R[3];
                if (life <= 0 || age < 0) continue;
                float dx = x - R[0], dy = y - R[1], d = sqrt(dx * dx + dy * dy);
                bool small = R[5] > 0, tiny = R[6] > 0;
                for (int j = 0; j < (small ? 1 : 2); j++) {
                    float ag = age - j * 0.38;
                    if (ag <= 0) continue;
                    float Rr = (small ? ag * 34 + 4 : ag * 74 + 26) * R[4];
                    if (fabs(d - Rr) > cw * 0.62) continue;
                    float a = pow(life, 1.5f) * (j != 0 ? 0.32 : tiny ? 0.28 : small ? 0.45 : 0.62);
                    if (ba < 0 || a > ba) { ba = a; bg = (j != 0 || tiny) ? 14 : lineGlyph(-dy, dx); }
                }
            }
            if (ba >= 0) { o.w = bg; o.wA = ba; }
            else {
                float w = wake[i];
                if (w > 0.03) { o.w = w > 0.25 ? 2 : 14; o.wA = min(0.5f, w * 1.2f); }
                else {
                    float cl = caus(x, y, G);
                    if (cl > 0.8) { o.w = cl > 0.94 ? 15 : cl > 0.87 ? 3 : 14; o.wA = (cl - 0.8) * 1.3; }
                    else {
                        float h = h2i(c, r);
                        if (h < G[15]) { o.w = 14; o.wA = 0.1 + 0.12 * (0.5 + 0.5 * sin(G[14] + h * 900)); }
                    }
                }
            }
        }
        cells[i] = o;
    }

    struct V { float4 pos [[position]]; float2 uv; float4 color; float solid; };
    inline float rnd(float v) { return floor(v + 0.5); }
    vertex V cellV(uint vid [[vertex_id]], uint iid [[instance_id]], device const CellOut* cells [[buffer(0)]], constant float* G [[buffer(1)]],
                   device const float* table [[buffer(2)]], constant int& layer [[buffer(3)]], constant float4* colours [[buffer(4)]],
                   constant float2& size [[buffer(5)]]) {
        float cw = G[0], ch = G[1], s = G[28];
        int cols = int(G[2]);
        int c = int(iid) % cols, r = int(iid) / cols;
        float x = c * cw, y = r * ch;
        CellOut d = cells[iid];
        float4 rect = 0, uv = float4(0, 0, -1, 0), col = 0;
        if (layer == 0) {
            if (d.shade > 0) { rect = float4(rnd(x * s), rnd(y * s), rnd((x + cw) * s) - rnd(x * s), rnd((y + ch) * s) - rnd(y * s)); col = float4(colours[1].rgb, d.shade); }
        } else if (layer == 1) {
            if (d.tile.w > 0) {
                float gap = G[27], x0 = rnd((x + gap) * s), y0 = rnd((y + gap) * s);
                rect = float4(x0, y0, rnd((x + cw - gap) * s) - x0, rnd((y + ch - gap) * s) - y0); col = float4(d.tile.rgb / 255, d.tile.w);
            }
        } else {
            int g = 0, lum = 0; float a = 0; float3 rgb = 0;
            if (layer == 2) { g = d.w; a = d.wA; rgb = colours[0].rgb; lum = int(colours[0].w); }
            else if (d.glyph.w > 0) {
                g = d.g; a = d.glyph.w; rgb = d.glyph.rgb / 255;
                lum = int((d.glyph.r * 0.2126 + d.glyph.g * 0.7152 + d.glyph.b * 0.0722) / 255 * 7 + 0.5);
            }
            if (g > 0 && a > 0) {
                device const float* e = table + (g * 8 + lum) * 8;
                if (e[2] > 0) { rect = float4(x * s + e[0], y * s + e[1], e[2], e[3]); uv = float4(e[4], e[5], e[6], e[7]); col = float4(rgb, a); }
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
    fragment float4 cellF(V v [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
        float cov = v.solid > 0.5 ? 1.0 : atlas.read(uint2(v.uv)).r;
        float a = v.color.a * cov;
        return float4(v.color.rgb * a, a);
    }
    """
}
