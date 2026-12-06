/// One canvas call of pond.js / AsciiMark, in CSS pixels (before the dpr transform).
/// rect = ctx.fillRect, text = ctx.fillText (textAlign center, textBaseline middle).
public enum DrawOp: Equatable, Codable {
    case rect(x: Double, y: Double, w: Double, h: Double, alpha: Double, rgb: UInt32)
    /// font: weight and pixel size as the canvas font string starts, e.g. "600 13px".
    case text(glyph: String, x: Double, y: Double, alpha: Double, rgb: UInt32, font: String)
}
public typealias DrawList = [DrawOp]
