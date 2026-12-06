import CoreText
import Foundation

/// The two bundled faces: Geist Mono (variable, wght 100-900) and Noto Serif Display 700.
public enum KoiFonts {
    /// In the app: Contents/Resources/Fonts. In checks and `swift run`: the SwiftPM resource bundle.
    public static func url(_ name: String) -> URL {
        Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
            ?? Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")!
    }
    static func descriptor(_ name: String) -> CTFontDescriptor {
        let list = CTFontManagerCreateFontDescriptorsFromURL(url(name) as CFURL) as! [CTFontDescriptor]
        return list[0]
    }
    nonisolated(unsafe) static let monoBase = descriptor("GeistMono")
    nonisolated(unsafe) static let serifBase = descriptor("NotoSerifDisplay-700")
    nonisolated(unsafe) static var cache: [String: CTFont] = [:]

    /// Geist Mono at a weight (the wght axis) and pixel size.
    public static func mono(weight: Double, size: Double) -> CTFont {
        let key = "m\(weight)/\(size)"
        if let f = cache[key] { return f }
        let wght: UInt32 = 0x77676874 // 'wght'
        let d = CTFontDescriptorCreateCopyWithAttributes(monoBase, [kCTFontVariationAttribute: [wght: weight]] as CFDictionary)
        let f = CTFontCreateWithFontDescriptor(d, size, nil)
        cache[key] = f
        return f
    }
    public static func serif(size: Double) -> CTFont {
        let key = "s/\(size)"
        if let f = cache[key] { return f }
        let f = CTFontCreateWithFontDescriptor(serifBase, size, nil)
        cache[key] = f
        return f
    }
}
