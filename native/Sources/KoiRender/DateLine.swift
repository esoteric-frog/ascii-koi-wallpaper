import CoreGraphics
import CoreText
import Foundation
import KoiEngine

/// The date under the clock (pond.css .intro-line): Geist Mono 400, 13px, line-height 18px,
/// letter-spacing 0.24em, uppercase, the ink at 80%. Drawn once per change into an RGBA image.
public enum DateLine {
    public static func text(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMMM yyyy"
        return f.string(from: d).uppercased()
    }
    /// CSS width (the letter spacing follows every character, the last one too).
    public static func width(_ s: String) -> Double {
        let font = KoiFonts.mono(weight: 400, size: 13)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): 3.12]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
    /// Premultiplied RGBA, w x h device pixels for an 18px tall line of `width` CSS px.
    public static func image(_ s: String, ink: RGB, scale: Double) -> (w: Int, h: Int, px: [UInt8]) {
        let font = KoiFonts.mono(weight: 400, size: 13)
        let cssW = width(s), w = Int((cssW * scale).rounded(.up)) + 2, h = Int((18 * scale).rounded(.up))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            let cg = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            cg.setAllowsFontSmoothing(true); cg.setShouldSmoothFonts(true)
            cg.scaleBy(x: scale, y: scale)
            let color = CGColor(srgbRed: ink.x / 255, green: ink.y / 255, blue: ink.z / 255, alpha: 0.8)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): 3.12, .init(kCTForegroundColorAttributeName as String): color]))
            // CSS line box: half the leading above the content area (ascent + descent), baseline after the ascent
            let asc = CTFontGetAscent(font).rounded(), desc = CTFontGetDescent(font).rounded()
            let baselineFromTop = (18 - (asc + desc)) / 2 + asc
            cg.textPosition = CGPoint(x: 0, y: 18 - baselineFromTop)
            CTLineDraw(line, cg)
        }
        return (w, h, px)
    }
}
