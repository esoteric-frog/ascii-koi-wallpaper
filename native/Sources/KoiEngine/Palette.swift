// The three waters: src/pond.css :root[data-theme=...] custom properties, copied verbatim.
public struct Water: Equatable {
    public let name: String
    public let pond, ink, accent, koiLight, koiDark, titleFrom, titleTo: String
    public let titleGlow: Double
    public let dark: Bool
    public static let pond = Water(name: "pond", pond: "#0e2a32", ink: "#ebe6dc", accent: "#e8784f", koiLight: "#ece6da", koiDark: "#3a3632", titleFrom: "#ffffff", titleTo: "#9b9b9b", titleGlow: 1, dark: true)
    public static let black = Water(name: "black", pond: "#0d1315", ink: "#ebe6dc", accent: "#e8784f", koiLight: "#ece6da", koiDark: "#3a3632", titleFrom: "#ffffff", titleTo: "#9b9b9b", titleGlow: 1, dark: true)
    public static let light = Water(name: "light", pond: "#e9e4da", ink: "#1c1a17", accent: "#9e3214", koiLight: "#f7f2e8", koiDark: "#2b2723", titleFrom: "#000000", titleTo: "#666666", titleGlow: 0.3, dark: false)
    public static let all = [pond, black, light]
    public static func named(_ n: String) -> Water { all.first { $0.name == n } ?? .pond }
}

public struct Scheme { public let red, white, black, fin: RGB }
/// pond.js:740-757 P
public struct Palette {
    public let dark: Bool
    public let water, ink, white, red, black, eye, fin, dot, food: RGB
    public let koi: [String: Scheme]
    // pond.js:737-758 colors()
    public init(_ c: Water) {
        let dark = c.dark, water = rgb(c.pond), accent = rgb(c.accent), light = rgb(c.koiLight), black = rgb(c.koiDark), ink = rgb(c.ink)
        self.dark = dark; self.water = water; self.ink = ink
        white = dark ? light : mixC(light, [255, 255, 255], 0.4)
        red = dark ? mixC(accent, [232, 92, 52], 0.5) : mixC(accent, [214, 72, 34], 0.7)
        self.black = dark ? mixC(black, [0, 0, 0], 0.2) : black
        eye = dark ? [16, 15, 14] : [30, 27, 24]
        fin = dark ? mixC(light, water, 0.25) : mixC(water, black, 0.34)
        dot = dark ? light : ink
        food = dark ? [206, 142, 74] : [150, 92, 40]
        let pf = fin
        let scheme = { (red: RGB, white: RGB, black: RGB) in Scheme(red: red, white: white, black: black, fin: dark ? mixC(white, water, 0.25) : pf) }
        koi = [
            "course": scheme(red, white, self.black),
            "vermilion": scheme([214, 58, 36], [246, 242, 234], [24, 22, 20]),
            "gold": scheme([230, 164, 52], [222, 228, 232], [98, 74, 42]),
            "sakura": scheme([238, 132, 128], [250, 240, 228], [66, 60, 70]),
        ]
    }
}
