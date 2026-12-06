import CoreGraphics
import CoreText
import Foundation
import KoiEngine

/// The canvas text raster AsciiMark samples (pond.js:951-960): measureText, then fillText into an
/// mw x mh canvas, read back as 8-bit alpha. Drawn with Core Text, as WebKit on macOS does.
public enum TextRaster {
    public static func serif(_ text: String, size: Double) -> TextImage {
        let font = KoiFonts.serif(size: size)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds), width = CTLineGetTypographicBounds(line, nil, nil, nil)
        // WebKit measureText, as recorded: actualBoundingBoxLeft = max(0, -minX), Right = max(advance, maxX),
        // Ascent = maxY, Descent = -minY (glyph path bounds, kerning applied)
        let bl = max(0, -b.minX), br = max(width, b.maxX)
        let asc = Int((b.maxY).rounded(.up)), desc = Int((-b.minY).rounded(.up))
        let left = Int(bl.rounded(.up)), tw = Int((bl + br).rounded(.up))
        let pad = Int((Double(asc) * 0.05).rounded(.up)), mw = max(1, tw + pad * 2), mh = max(1, asc + desc + pad * 2)
        // Matched to WebKit's canvas pixel for pixel (checked on "19:02" and "Saturday"): an RGBA context with
        // font smoothing on (it thickens stems a little) and glyph origins on whole pixels (no subpixel positioning).
        var px = [UInt8](repeating: 0, count: mw * mh * 4)
        px.withUnsafeMutableBytes { buf in
            let cg = CGContext(data: buf.baseAddress, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: mw * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            cg.setAllowsAntialiasing(true); cg.setShouldAntialias(true)
            cg.setAllowsFontSmoothing(true); cg.setShouldSmoothFonts(true)
            cg.setAllowsFontSubpixelPositioning(false); cg.setShouldSubpixelPositionFonts(false)
            cg.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            cg.textPosition = CGPoint(x: Double(pad + left), y: Double(mh - (pad + asc)))
            CTLineDraw(line, cg)
        }
        var alpha = [UInt8](repeating: 0, count: mw * mh)
        for i in 0..<(mw * mh) { alpha[i] = px[i * 4 + 3] }
        return TextImage(mw: mw, mh: mh, alpha: alpha, asc: asc, desc: desc, left: left, tw: tw, pad: pad)
    }
}
