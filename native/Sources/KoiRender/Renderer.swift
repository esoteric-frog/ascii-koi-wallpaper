import CoreGraphics
import CoreText
import Foundation
import KoiEngine
import Metal
import MetalPerformanceShaders

/// Draws a DrawList (canvas calls) into a BGRA8 texture with Metal: every rect and glyph is one instanced quad,
/// blended source-over in 8-bit space as a 2D canvas does. Glyph masks come from a Core Text atlas.
public final class Renderer {
    public let device: MTLDevice
    let queue: MTLCommandQueue
    let quads: MTLRenderPipelineState
    let blit: MTLRenderPipelineState
    let atlas: Atlas
    let linear: MTLSamplerState, nearest: MTLSamplerState
    var instances: [Quad] = []
    var buffers: [MTLBuffer] = []
    var bufferIndex = 0

    struct Quad {
        var rect: SIMD4<Float>   // x, y, w, h in target pixels
        var uv: SIMD4<Float>     // atlas texel rect, w < 0 = solid
        var color: SIMD4<Float>  // straight rgb 0-1, alpha
    }

    public init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue() else { return nil }
        self.device = device; self.queue = queue
        let lib = try! device.makeLibrary(source: Renderer.shaders, options: nil)
        func pipe(_ v: String, _ f: String, blend: Bool) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            if blend {
                c.isBlendingEnabled = true
                c.rgbBlendOperation = .add; c.alphaBlendOperation = .add
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try! device.makeRenderPipelineState(descriptor: d)
        }
        quads = pipe("quadV", "quadF", blend: true)
        blit = pipe("blitV", "blitF", blend: true)
        atlas = Atlas(device: device)
        let s = MTLSamplerDescriptor(); s.minFilter = .linear; s.magFilter = .linear
        linear = device.makeSamplerState(descriptor: s)!
        let n = MTLSamplerDescriptor(); n.minFilter = .nearest; n.magFilter = .nearest
        nearest = device.makeSamplerState(descriptor: n)!
    }

    public func makeTarget(width: Int, height: Int) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: max(1, width), height: max(1, height), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead, .shaderWrite]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)!
    }
    /// A small texture filled from straight-alpha RGBA bytes (stored premultiplied, as a canvas does).
    public func makeImage(width: Int, height: Int, rgba: [UInt8]) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(1, width), height: max(1, height), mipmapped: false)
        d.usage = [.shaderRead]
        let t = device.makeTexture(descriptor: d)!
        var p = rgba
        for i in stride(from: 0, to: p.count, by: 4) {
            let a = Int(p[i + 3])
            for c in 0..<3 { p[i + c] = UInt8((Int(p[i + c]) * a + 127) / 255) }
        }
        t.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: p, bytesPerRow: width * 4)
        return t
    }
    /// Refills a texture made by makeImage(width:height:rgba:) with new straight-alpha bytes.
    public func fill(_ t: MTLTexture, rgba: [UInt8]) {
        var p = rgba
        for i in stride(from: 0, to: p.count, by: 4) {
            let a = Int(p[i + 3])
            for c in 0..<3 { p[i + c] = UInt8((Int(p[i + c]) * a + 127) / 255) }
        }
        t.replace(region: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0, withBytes: p, bytesPerRow: t.width * 4)
    }
    /// A texture from a CGImage-style premultiplied RGBA buffer.
    public func makeImage(width: Int, height: Int, premultiplied p: [UInt8]) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(1, width), height: max(1, height), mipmapped: false)
        d.usage = [.shaderRead]
        let t = device.makeTexture(descriptor: d)!
        t.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: p, bytesPerRow: width * 4)
        return t
    }

    /// Turns canvas calls (CSS pixels) into quads at `scale` device pixels per CSS pixel.
    func build(_ list: DrawList, scale s: Double) {
        instances.removeAll(keepingCapacity: true)
        instances.reserveCapacity(list.count)
        @inline(__always) func col(_ rgb: UInt32, _ a: Double) -> SIMD4<Float> {
            SIMD4(Float(rgb >> 16 & 255) / 255, Float(rgb >> 8 & 255) / 255, Float(rgb & 255) / 255, Float(a))
        }
        for op in list {
            switch op {
            case let .rect(x, y, w, h, a, rgb):
                if w <= 0 || h <= 0 || a <= 0 { continue }
                instances.append(Quad(rect: SIMD4(Float(x * s), Float(y * s), Float(w * s), Float(h * s)), uv: SIMD4(0, 0, -1, 0), color: col(rgb, a)))
            case let .text(g, x, y, a, rgb, font):
                if a <= 0 { continue }
                guard let m = atlas.place(g, font: font, scale: s, x: x * s, y: y * s, rgb: rgb) else { continue }
                instances.append(Quad(rect: m.rect, uv: m.uv, color: col(rgb, a)))
            }
        }
    }

    func encodeQuads(_ enc: MTLRenderCommandEncoder, target: MTLTexture) {
        if instances.isEmpty { return }
        let bytes = instances.count * MemoryLayout<Quad>.stride
        if buffers.count < 9 { buffers.append(device.makeBuffer(length: max(bytes, 1 << 20), options: .storageModeShared)!) }
        bufferIndex = (bufferIndex + 1) % buffers.count
        if buffers[bufferIndex].length < bytes { buffers[bufferIndex] = device.makeBuffer(length: bytes * 2, options: .storageModeShared)! }
        let buf = buffers[bufferIndex]
        instances.withUnsafeBytes { buf.contents().copyMemory(from: $0.baseAddress!, byteCount: bytes) }
        var size = SIMD2<Float>(Float(target.width), Float(target.height))
        enc.setRenderPipelineState(quads)
        enc.setVertexBuffer(buf, offset: 0, index: 0)
        enc.setVertexBytes(&size, length: 8, index: 1)
        enc.setFragmentTexture(atlas.texture, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances.count)
    }

    /// Draws `list` into `target`, cleared first to `clear` (or kept if nil). One command buffer.
    @discardableResult
    public func draw(_ list: DrawList, scale: Double, into target: MTLTexture, clear: MTLClearColor? = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0), commit: Bool = true, commandBuffer: MTLCommandBuffer? = nil) -> MTLCommandBuffer {
        build(list, scale: scale)
        atlas.upload()
        let cb = commandBuffer ?? queue.makeCommandBuffer()!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = clear == nil ? .load : .clear
        if let c = clear { pass.colorAttachments[0].clearColor = c }
        pass.colorAttachments[0].storeAction = .store
        let enc = cb.makeRenderCommandEncoder(descriptor: pass)!
        encodeQuads(enc, target: target)
        enc.endEncoding()
        if commit { cb.commit() }
        return cb
    }

    /// One layer to composite: a texture placed at a rect of the target, sampled linearly, with an opacity.
    public struct Layer {
        public var texture: MTLTexture, rect: CGRect, opacity: Float
        public init(texture: MTLTexture, rect: CGRect, opacity: Float = 1) { self.texture = texture; self.rect = rect; self.opacity = opacity }
    }

    /// Composites layers (premultiplied textures) in order into `target` (a drawable texture), clearing it first.
    public func composite(_ layers: [Layer], into target: MTLTexture, commandBuffer cb: MTLCommandBuffer, load: Bool = false) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = load ? .load : .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        let enc = cb.makeRenderCommandEncoder(descriptor: pass)!
        encodeLayers(layers, enc, target: target)
        enc.endEncoding()
    }

    /// The layer draws of `composite`, into an encoder that is already open on `target`.
    public func encodeLayers(_ layers: [Layer], _ enc: MTLRenderCommandEncoder, target: MTLTexture) {
        if layers.isEmpty { return }
        enc.setRenderPipelineState(blit)
        var size = SIMD2<Float>(Float(target.width), Float(target.height))
        for l in layers {
            var r = SIMD4<Float>(Float(l.rect.minX), Float(l.rect.minY), Float(l.rect.width), Float(l.rect.height))
            var o = l.opacity
            enc.setVertexBytes(&r, length: 16, index: 0)
            enc.setVertexBytes(&size, length: 8, index: 1)
            enc.setFragmentTexture(l.texture, index: 0)
            enc.setFragmentBytes(&o, length: 4, index: 0)
            enc.setFragmentSamplerState(linear, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    public func makeCommandBuffer() -> MTLCommandBuffer { queue.makeCommandBuffer()! }

    /// Gaussian blur (the CSS filter: blur(σ px)) of `src` into a new texture of the same size.
    public func blur(_ src: MTLTexture, sigma: Float, commandBuffer cb: MTLCommandBuffer, into dst: MTLTexture) {
        let k = MPSImageGaussianBlur(device: device, sigma: sigma)
        k.edgeMode = .zero
        k.encode(commandBuffer: cb, sourceTexture: src, destinationTexture: dst)
    }

    /// Reads a texture back as RGBA8 (tests and screenshots).
    public func read(_ t: MTLTexture) -> [UInt8] {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: t.width, height: t.height, mipmapped: false)
        d.storageMode = .shared
        let shared = device.makeTexture(descriptor: d)!
        let cb = queue.makeCommandBuffer()!
        let b = cb.makeBlitCommandEncoder()!
        b.copy(from: t, to: shared)
        b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: t.width * t.height * 4)
        shared.getBytes(&px, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
        for i in stride(from: 0, to: px.count, by: 4) { px.swapAt(i, i + 2) } // BGRA -> RGBA
        return px
    }

    static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct Quad { float4 rect; float4 uv; float4 color; };
    struct V { float4 pos [[position]]; float2 uv; float4 color; float solid; };
    vertex V quadV(uint vid [[vertex_id]], uint iid [[instance_id]], const device Quad* q [[buffer(0)]], constant float2& size [[buffer(1)]]) {
        Quad d = q[iid];
        float2 c = float2(vid & 1, vid >> 1);
        float2 p = d.rect.xy + c * d.rect.zw;
        V o;
        o.pos = float4(p / size * float2(2, -2) + float2(-1, 1), 0, 1);
        o.uv = d.uv.xy + c * d.uv.zw;
        o.color = d.color;
        o.solid = d.uv.z < 0 ? 1 : 0;
        return o;
    }
    fragment float4 quadF(V v [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
        float cov = v.solid > 0.5 ? 1.0 : atlas.read(uint2(v.uv)).r;
        float a = v.color.a * cov;
        return float4(v.color.rgb * a, a);
    }
    struct B { float4 pos [[position]]; float2 uv; };
    vertex B blitV(uint vid [[vertex_id]], constant float4& r [[buffer(0)]], constant float2& size [[buffer(1)]]) {
        float2 c = float2(vid & 1, vid >> 1);
        float2 p = r.xy + c * r.zw;
        B o; o.pos = float4(p / size * float2(2, -2) + float2(-1, 1), 0, 1); o.uv = c; return o;
    }
    fragment float4 blitF(B b [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant float& op [[buffer(0)]]) {
        return t.sample(s, b.uv) * op;
    }
    """
}

/// Glyph masks (white text on transparent, as WebKit's canvas draws them) packed into one r8 texture.
/// Each glyph is kept at 4 x 4 sub-pixel phases of its device-space origin.
final class Atlas {
    let device: MTLDevice
    let size = 2048
    var pixels: [UInt8]
    var texture: MTLTexture
    var dirty = false
    var penX = 1, penY = 1, rowH = 0
    struct Key: Hashable { let g: String; let font: String; let scale: Double; let px: Int; let py: Int; let lum: Int }
    struct Entry { let x: Int; let y: Int; let w: Int; let h: Int; let ox: Int; let oy: Int }
    var map: [Key: Entry] = [:]
    var metrics: [String: (adv: [String: Double], shift: Double)] = [:]

    init(device: MTLDevice) {
        self.device = device
        pixels = [UInt8](repeating: 0, count: size * size)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: size, height: size, mipmapped: false)
        d.usage = .shaderRead
        texture = device.makeTexture(descriptor: d)!
    }

    /// textBaseline "middle", fitted to WebKit's canvas on the probe glyphs: the baseline sits
    /// floor(A - (A + D) / 2) CSS px below y (A, D = font ascent and descent, each rounded), and is then
    /// moved down to a whole device pixel.
    func baselineShift(_ font: String) -> Double {
        let (f, _) = GlyphRaster.font(font)
        let asc = CTFontGetAscent(f).rounded(), desc = CTFontGetDescent(f).rounded()
        return (asc - (asc + desc) / 2).rounded(.down)
    }

    /// Fast cache in front of `map`: (glyph scalar, font id, scale, x phase, brightness) packed in one Int.
    var fontIds: [String: Int] = [:], fontNames: [String] = [], lastFont = "", lastFontId = 0
    var fast: [Int: (adv: Double, shift: Double, e: Entry?)] = [:]
    var fastMeta: [Int: (adv: Double, shift: Double)] = [:]

    func place(_ g: String, font: String, scale s: Double, x: Double, y: Double, rgb: UInt32) -> (rect: SIMD4<Float>, uv: SIMD4<Float>)? {
        if font != lastFont {
            if let id = fontIds[font] { lastFontId = id } else { lastFontId = fontNames.count; fontIds[font] = lastFontId; fontNames.append(font) }
            lastFont = font
        }
        let scalar = Int(g.unicodeScalars.first!.value)
        let metaKey = scalar << 8 | lastFontId
        let meta: (adv: Double, shift: Double)
        if let m = fastMeta[metaKey] { meta = m } else {
            var m = metrics[font] ?? ([:], baselineShift(font))
            let a = m.adv[g] ?? GlyphRaster.advance(g, font: font)
            m.adv[g] = a; metrics[font] = m
            meta = (a, m.shift); fastMeta[metaKey] = meta
        }
        // textAlign center: the origin is half an advance left of x; x keeps a quarter-pixel phase
        let ox = x - meta.adv * s / 2, oy = (y + meta.shift * s).rounded(.up)
        let fx = ox.rounded(.down)
        var px = Int(((ox - fx) * 4).rounded())
        var bx = fx
        if px == 4 { px = 0; bx += 1 }
        // the text's brightness in 8 steps (font smoothing thickens light text more than dark)
        let r8: Double = Double((rgb >> 16) & 255), g8: Double = Double((rgb >> 8) & 255), b8: Double = Double(rgb & 255)
        let yl: Double = (r8 * 0.2126 + g8 * 0.7152 + b8 * 0.0722) / 255
        let lum = Int(yl * 7 + 0.5)
        let sKey = Int(s * 4)
        let fk = ((metaKey << 6 | sKey) << 2 | px) << 3 | lum
        let e: Entry
        if let found = fast[fk]?.e { e = found } else {
            let key = Key(g: g, font: font, scale: s, px: px, py: 0, lum: lum)
            if let found = map[key] { e = found } else { guard let made = make(key) else { return nil }; e = made }
            fast[fk] = (meta.adv, meta.shift, e)
        }
        let rx = Float(bx) - Float(e.ox), ry = Float(oy) - Float(e.oy)
        return (SIMD4(rx, ry, Float(e.w), Float(e.h)), SIMD4(Float(e.x), Float(e.y), Float(e.w), Float(e.h)))
    }

    /// The raw atlas entry of one glyph phase and brightness, with the glyph's advance and baseline shift (CSS px).
    func entry(_ g: String, font: String, scale s: Double, px: Int, lum: Int) -> (e: Entry, adv: Double, shift: Double)? {
        var m = metrics[font] ?? ([:], baselineShift(font))
        let a = m.adv[g] ?? GlyphRaster.advance(g, font: font)
        m.adv[g] = a; metrics[font] = m
        let key = Key(g: g, font: font, scale: s, px: px, py: 0, lum: lum)
        guard let e = map[key] ?? make(key) else { return nil }
        return (e, a, m.shift)
    }

    func make(_ k: Key) -> Entry? {
        let (_, fsize) = GlyphRaster.font(k.font)
        let pad = 3, w = Int((fsize * k.scale * 1.3).rounded(.up)) + pad * 2, h = Int((fsize * k.scale * 1.6).rounded(.up)) + pad * 2
        let ox = pad + Int((fsize * k.scale * 0.15).rounded(.up)), oy = pad + Int((fsize * k.scale * 1.15).rounded(.up))
        GlyphRaster.subpixel = true; GlyphRaster.quantize = false
        let mask = GlyphRaster.mask(k.g, font: k.font, scale: k.scale, ox: Double(ox) + Double(k.px) / 4, oy: Double(oy) + Double(k.py) / 4, w: w, h: h, gray: Double(k.lum) / 7)
        if penX + w + 1 > size { penX = 1; penY += rowH + 1; rowH = 0 }
        if penY + h + 1 > size { return nil }
        let e = Entry(x: penX, y: penY, w: w, h: h, ox: ox, oy: oy)
        let base: Int = penY * size + penX, stride: Int = size
        for r in 0..<h {
            let row: Int = base + r * stride, src: Int = r * w
            for c in 0..<w { pixels[row + c] = mask[src + c] }
        }
        penX += w + 1; rowH = max(rowH, h)
        map[k] = e; dirty = true
        return e
    }

    func upload() {
        if !dirty { return }
        texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: pixels, bytesPerRow: size)
        dirty = false
    }
}
