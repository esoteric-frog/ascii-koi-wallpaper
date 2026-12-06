import Foundation

// A word drawn in character cells: port of AsciiMark, src/pond.js:940-1070, and the word specs
// and layout of src/app.js:55-80 with the .intro / .intro-box / .intro-line CSS of src/pond.css:42-51.

/// app.js:67-75 the spec() of one mark
public struct MarkSpec: Equatable {
    public var text: String, fontSize: Double, cw: Double, ch: Double, maxW: Double, tone: Double, edge: Bool, glow: Double
    public init(text: String, fontSize: Double, cw: Double, ch: Double, maxW: Double, tone: Double, edge: Bool, glow: Double) {
        self.text = text; self.fontSize = fontSize; self.cw = cw; self.ch = ch; self.maxW = maxW; self.tone = tone; self.edge = edge; self.glow = glow
    }
    /// app.js:67-70 the clock
    public static func title(_ text: String, innerWidth: Double, own: Bool = false) -> MarkSpec {
        let narrow = innerWidth < 720
        return MarkSpec(text: text, fontSize: narrow ? 120 : own ? 170 : 230, cw: narrow ? 4 : 7, ch: narrow ? 5 : 9,
                        maxW: min(innerWidth * (narrow ? 0.9 : 0.8), own ? 700 : 820), tone: 1, edge: true, glow: 1)
    }
    /// app.js:72-75 the day
    public static func tag(_ text: String, innerWidth: Double) -> MarkSpec {
        let narrow = innerWidth < 720
        return MarkSpec(text: text.isEmpty ? " " : text, fontSize: narrow ? 64 : 84, cw: narrow ? 3 : 4, ch: narrow ? 4 : 5,
                        maxW: min(innerWidth * (narrow ? 0.66 : 0.42), 420), tone: 0.88, edge: !narrow, glow: 0.7)
    }
}

/// JS Number.prototype.toFixed(1) for the small positive values used here (ties go up, as the spec says).
public func toFixed1(_ v: Double) -> String {
    let n = (v * 10).rounded(.down), lo = n / 10, hi = (n + 1) / 10
    // exact decimal comparison: the candidate nearer to v wins; on a tie the larger
    let pick = (v - lo) < (hi - v) ? n : n + 1
    let s = String(format: "%.0f", pick)
    let i = s.count > 1 ? String(s.dropLast()) : "0"
    return "\(i).\(s.last!)"
}

/// Uint8ClampedArray store: clamp to 0...255, round half to even.
@inline(__always) func u8c(_ v: Double) -> UInt8 {
    if !(v > 0) { return 0 }
    if v >= 255 { return 255 }
    return UInt8(v.rounded(.toNearestOrEven))
}

public final class Mark {
    static let NOISE: [String] = "/\\|=+*%#@".map(String.init)
    static let EDGE: [String] = " |/-\\".map(String.init)
    public private(set) var cols = 0, rows = 0
    var cw = 6.0, ch = 8.0
    var cov: [Float] = [], born: [Float] = [], edge: [UInt8]? = nil, ex: [Float] = [], ey: [Float] = []
    var tone = 1.0, glowK = 0.0
    public private(set) var ready = false
    public var dpr = 1.0
    let raster: (String, Double) -> TextImage

    /// raster(text, px size) draws the text as canvas fillText would (TextRaster.serif in KoiRender).
    public init(raster: @escaping (String, Double) -> TextImage) { self.raster = raster }

    /// CSS size of the mark canvas.
    public var size: (w: Double, h: Double) { (Double(cols) * cw, Double(rows) * ch) }
    public var hasGlow: Bool { glowK != 0 }
    public var coverage: [Float] { cov }
    /// Counts builds, so a GPU copy of the cells knows when to upload again.
    public private(set) var buildCount = 0
    /// What the GPU draw needs (GPUMark): cells, birth times, edges and the style numbers.
    public var gpuData: (cov: [Float], born: [Float], edge: [UInt8]?, ex: [Float], ey: [Float], cw: Double, ch: Double, tone: Double, glowK: Double) {
        (cov, born, edge, ex, ey, cw, ch, tone, glowK)
    }

    // pond.js:947-1012
    public func build(_ o: MarkSpec, now: Double) {
        cw = o.cw; ch = o.ch; tone = o.tone == 0 ? 1 : o.tone; glowK = o.glow
        let img = raster(o.text, o.fontSize)
        let mw = img.mw, mh = img.mh
        let s = min(1, o.maxW / Double(mw))
        let nc = Int((Double(mw) * s / cw).rounded(.up)), nr = Int((Double(mh) * s / ch).rounded(.up))
        if nc == 0 || nr == 0 { ready = false; return }
        var next = [Float](repeating: 0, count: nc * nr)
        for r in 0..<nr {
            for c in 0..<nc {
                var a = 0.0
                for j in 0..<3 {
                    for i in 0..<3 {
                        let px = min(mw - 1, Int(toInt32((Double(c) + (Double(i) + 0.5) / 3) * cw / s)))
                        let py = min(mh - 1, Int(toInt32((Double(r) + (Double(j) + 0.5) / 3) * ch / s)))
                        a += Double(img.alpha[py * mw + px])
                    }
                }
                next[r * nc + c] = Float(a / (9 * 255))
            }
        }
        if !cov.isEmpty && nc == cols && nr == rows {
            for i in next.indices where abs(Double(next[i]) - Double(cov[i])) > 0.08 { born[i] = Float(now) }
        } else {
            born = [Float](repeating: Float(now), count: nc * nr)
        }
        cols = nc; rows = nr; cov = next
        edge = nil
        if o.edge {
            var e = [UInt8](repeating: 0, count: cols * rows)
            ex = [Float](repeating: 0, count: cols * rows); ey = [Float](repeating: 0, count: cols * rows)
            let at = { (c: Int, r: Int) -> Double in c < 0 || r < 0 || c >= self.cols || r >= self.rows ? 0 : Double(self.cov[r * self.cols + c]) }
            for r in 0..<rows {
                for c in 0..<cols {
                    let i = r * cols + c, v = Double(cov[i])
                    if v < 0.06 || v >= 0.62 { continue }
                    let gx = (at(c + 1, r - 1) + 2 * at(c + 1, r) + at(c + 1, r + 1) - at(c - 1, r - 1) - 2 * at(c - 1, r) - at(c - 1, r + 1)) / cw
                    let gy = (at(c - 1, r + 1) + 2 * at(c, r + 1) + at(c + 1, r + 1) - at(c - 1, r - 1) - 2 * at(c, r - 1) - at(c + 1, r - 1)) / ch
                    let n = hypot(gx, gy)
                    if n * min(cw, ch) < 0.4 { continue }
                    var a = atan2(gy, gx) * 180 / Double.pi
                    if a < 0 { a += 180 }
                    e[i] = a < 22.5 || a >= 157.5 ? 1 : a < 67.5 ? 2 : a < 112.5 ? 3 : 4
                    let k = (0.5 - v) * 0.7
                    ex[i] = Float(gx / n * k * cw); ey[i] = Float(gy / n * k * ch)
                }
            }
            edge = e
        }
        ready = true
        buildCount += 1
    }

    /// The colours draw() reads from CSS (pond.js:1016-1017).
    public struct Look {
        public var from: RGB, to: RGB, water: UInt32, glowScale: Double
        public init(_ w: Water) { from = rgb(w.titleFrom); to = rgb(w.titleTo); water = pack(rgb(w.pond)); glowScale = w.titleGlow }
    }

    /// pond.js:1013-1069. `origin` is the canvas's top-left in viewport (pond) pixels, `pond` gives tint and light.
    /// Returns the canvas calls and, if this mark glows, the cols x rows RGBA glow image.
    public func draw(now: Double, look: Look, origin: (x: Double, y: Double), pond: Pond?) -> (ops: DrawList, glow: [UInt8]?) {
        if !ready { return ([], nil) }
        let from = look.from, to = look.to
        let gk = glowK * look.glowScale
        var cx = Canvas()
        let font = "700 \(toFixed1(ch * (edge != nil ? 0.95 : 1.1)))px"
        cx.font = font
        let dpr = self.dpr
        @inline(__always) func snap(_ v: Double) -> Double { jsRound(v * dpr) / dpr }
        let gap = cw * 0.06, tick = (now * 24).rounded(.down)
        var G: [UInt8]? = glowK != 0 ? [UInt8](repeating: 0, count: cols * rows * 4) : nil
        var Q: [(g: String, x: Double, y: Double, a: Double, f: UInt32)] = []
        let sx = 1.0, sy = 1.0
        for r in 0..<rows {
            for c in 0..<cols {
                let i = r * cols + c, v = Double(cov[i]), e = edge?[i] ?? 0
                if v < (e != 0 ? 0.06 : 0.12) { continue }
                let h = h2i(Int32(c + 7), Int32(r + 3)), x = Double(c) / Double(cols), age = now - Double(born[i]), settle = 0.15 + h * 0.95
                if age < 0 { continue }
                if age < settle {
                    Q.append((Mark.NOISE[Int(toInt32(h2(Double(i), tick) * Double(Mark.NOISE.count)))], Double(c) * cw + cw / 2, Double(r) * ch + ch / 2,
                              tone * (0.25 + 0.5 * (age / settle)), pack(mixC(from, to, x))))
                    continue
                }
                let px = origin.x + (Double(c) + 0.5) * cw * sx, py = origin.y + (Double(r) + 0.5) * ch * sy
                let k = pond?.tint(px, py), w = k.map { min(1, $0.3 * 1.15) } ?? 0
                let l = pond.map { clamp(($0.light(px, py) - 0.72) / 0.28, 0, 1) } ?? 0, L = l * l * (3 - 2 * l)
                var col = RGB(0, 0, 0)
                let kk: RGB? = k.map { RGB($0.0, $0.1, $0.2) }
                for j in 0..<3 {
                    let f = from[j]
                    var n = f + (to[j] - f) * x
                    if let kk { n += (kk[j] - n) * w }
                    col[j] = n + (255 - n) * 0.45 * L
                }
                let fill = pack(col)
                if e != 0 {
                    Q.append((Mark.EDGE[Int(e)], Double(c) * cw + cw / 2 + Double(ex[i]), Double(r) * ch + ch / 2 + Double(ey[i]), tone * min(1, 0.5 + v + 0.3 * L), fill))
                } else if v >= 0.62 {
                    cx.setAlpha(tone * (0.68 + 0.27 * min(1, (v - 0.62) / 0.3) + 0.1 * w + 0.12 * L))
                    cx.fill = fill
                    let x0 = snap(Double(c) * cw + gap), y0 = snap(Double(r) * ch + gap)
                    cx.rect(x0, y0, snap(Double(c + 1) * cw - gap) - x0, snap(Double(r + 1) * ch - gap) - y0)
                    Q.append((v > 0.9 ? (h < 0.5 ? "#" : "@") : "%", Double(c) * cw + cw / 2, Double(r) * ch + ch / 2, 0.24 * tone, look.water))
                } else {
                    Q.append((v > 0.32 ? "+" : ":", Double(c) * cw + cw / 2, Double(r) * ch + ch / 2, tone * 0.85, fill))
                }
                if G != nil {
                    let q = i * 4, ga = gk * tone * (v >= 0.62 ? 1 : v) * (0.16 + 0.6 * w + 0.32 * L)
                    G![q] = u8c(col[0]); G![q + 1] = u8c(col[1]); G![q + 2] = u8c(col[2]); G![q + 3] = u8c(min(255, ga * 255))
                }
            }
        }
        for g in Q { cx.fill = g.f; cx.setAlpha(g.a); cx.text(g.g, g.x, g.y) }
        return (cx.ops, G)
    }
}

/// Where the marks and the date sit on screen (pond.css .intro: a centred grid; .intro-box: gap 6px;
/// .intro-line: margin-top 14px, line-height 18px). All in viewport (CSS) pixels.
public struct MarkLayout: Equatable {
    public var box: Box
    public var title: (x: Double, y: Double), tag: (x: Double, y: Double), date: (x: Double, y: Double, w: Double)
    public static func == (a: MarkLayout, b: MarkLayout) -> Bool {
        a.box == b.box && a.title == b.title && a.tag == b.tag && a.date == b.date
    }
    /// dateW: the date line's text width (tracked capitals), measured by the renderer.
    public init(viewport w: Double, _ h: Double, title: (w: Double, h: Double), tag: (w: Double, h: Double), dateW: Double, narrow: Bool = false) {
        let margin = narrow ? 10.0 : 14.0, line = 18.0, gap = 6.0
        let bw = max(title.w, tag.w, dateW), bh = title.h + gap + tag.h + gap + margin + line
        let left = (w - bw) / 2, top = (h - bh) / 2
        box = Box(left: left, top: top, right: left + bw, bottom: top + bh)
        self.title = (left + (bw - title.w) / 2, top)
        self.tag = (left + (bw - tag.w) / 2, top + title.h + gap)
        self.date = (left + (bw - dateW) / 2, top + title.h + gap + tag.h + gap + margin, dateW)
    }
}
