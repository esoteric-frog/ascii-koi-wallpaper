/// A text raster: mw x mh 8-bit alpha, rows top to bottom (canvas getImageData order).
public struct TextImage {
    public let mw: Int, mh: Int
    public let alpha: [UInt8]
    public let asc: Int, desc: Int, left: Int, tw: Int, pad: Int
    public init(mw: Int, mh: Int, alpha: [UInt8], asc: Int, desc: Int, left: Int, tw: Int, pad: Int) {
        self.mw = mw; self.mh = mh; self.alpha = alpha; self.asc = asc; self.desc = desc; self.left = left; self.tw = tw; self.pad = pad
    }
}
