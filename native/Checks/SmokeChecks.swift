import KoiEngine

func registerSmoke() {
    check("smoke.drawOpEquality") {
        expect(DrawOp.rect(x: 0, y: 0, w: 1, h: 1, alpha: 1, rgb: 0) == .rect(x: 0, y: 0, w: 1, h: 1, alpha: 1, rgb: 0))
        expect(DrawOp.rect(x: 0, y: 0, w: 1, h: 1, alpha: 1, rgb: 0) != .rect(x: 0, y: 0, w: 1, h: 1, alpha: 1, rgb: 1))
    }
}
