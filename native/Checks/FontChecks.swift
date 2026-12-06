import CoreText
import KoiRender

func registerFonts() {
    check("fonts.load") {
        for n in ["GeistMono", "NotoSerifDisplay-700"] {
            let list = CTFontManagerCreateFontDescriptorsFromURL(KoiFonts.url(n) as CFURL) as? [CTFontDescriptor] ?? []
            expect(list.count >= 1, "\(n): \(list.count) descriptors")
        }
        let m6 = KoiFonts.mono(weight: 600, size: 20), m7 = KoiFonts.mono(weight: 700, size: 20)
        expect(CTFontCopyFamilyName(m6) as String == "Geist Mono", "family \(CTFontCopyFamilyName(m6))")
        let axes = CTFontCopyVariationAxes(m6) as? [[String: Any]] ?? []
        let w = axes.first { ($0[kCTFontVariationAxisIdentifierKey as String] as? Int) == 0x77676874 }
        let lo = w?[kCTFontVariationAxisMinimumValueKey as String] as? Double ?? 999, hi = w?[kCTFontVariationAxisMaximumValueKey as String] as? Double ?? 0
        expect(lo <= 600 && hi >= 700, "wght axis \(lo)-\(hi)")
        // 600 and 700 must really differ: the stem of "@" is wider at 700
        var g6 = CGGlyph(0), g7 = CGGlyph(0), ch: UniChar = 0x40
        CTFontGetGlyphsForCharacters(m6, &ch, &g6, 1); CTFontGetGlyphsForCharacters(m7, &ch, &g7, 1)
        let b6 = CTFontGetBoundingRectsForGlyphs(m6, .default, &g6, nil, 1), b7 = CTFontGetBoundingRectsForGlyphs(m7, .default, &g7, nil, 1)
        expect(b6 != b7, "600 and 700 give the same @ box \(b6)")
        expect(CTFontCopyFamilyName(KoiFonts.serif(size: 100)) as String == "Noto Serif Display")
    }
}
