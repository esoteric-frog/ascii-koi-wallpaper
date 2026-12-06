import CoreGraphics
import CoreText
import Foundation

/// One glyph drawn as WebKit's canvas draws text (font smoothing on, glyph origins on whole device pixels):
/// white on transparent into a w x h alpha mask, baseline-left origin at device pixel (ox, oy) from the top-left.
public enum GlyphRaster {
    public static func font(_ css: String) -> (CTFont, Double) {
        // "600 13px" / "700 8.5px" / "bold 8.5px"
        let parts = css.split(separator: " ")
        let weight = parts[0] == "bold" ? 700.0 : Double(parts[0]) ?? 400
        let size = Double(parts[1].dropLast(2)) ?? 10
        return (KoiFonts.mono(weight: weight, size: size), size)
    }
    public nonisolated(unsafe) static var subpixel = false, quantize = false
    public static func mask(_ g: String, font css: String, scale s: Double, ox: Double, oy: Double, w: Int, h: Int, gray: Double = 1) -> [UInt8] {
        let (font, _) = font(css)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            let cg = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            cg.setAllowsAntialiasing(true); cg.setShouldAntialias(true)
            cg.setAllowsFontSmoothing(true); cg.setShouldSmoothFonts(true)
            cg.setAllowsFontSubpixelPositioning(subpixel); cg.setShouldSubpixelPositionFonts(subpixel)
            cg.setAllowsFontSubpixelQuantization(quantize); cg.setShouldSubpixelQuantizeFonts(quantize)
            // font smoothing depends on the fill colour: the mask is drawn in a grey of the text's brightness
            cg.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
            // the canvas scale; CG's y runs up, so the baseline sits at h - oy device pixels
            cg.scaleBy(x: s, y: s)
            var glyphs = [CGGlyph](repeating: 0, count: 2)
            let u = Array(g.utf16)
            CTFontGetGlyphsForCharacters(font, u, &glyphs, u.count)
            var pos = CGPoint(x: ox / s, y: (Double(h) - oy) / s)
            CTFontDrawGlyphs(font, glyphs, &pos, 1, cg)
        }
        return stride(from: 3, to: px.count, by: 4).map { px[$0] }
    }
    /// The advance width of one glyph in CSS pixels (measureText width).
    public static func advance(_ g: String, font css: String) -> Double {
        let (font, _) = font(css)
        var gl: CGGlyph = 0
        let u = Array(g.utf16)
        CTFontGetGlyphsForCharacters(font, u, &gl, 1)
        var adv = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &gl, &adv, 1)
        return adv.width
    }
}
