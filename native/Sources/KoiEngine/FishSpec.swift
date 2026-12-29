import Foundation

/// The 10 standard pond archetypes (5 fish + 5 reactive pond creatures), each rendered through
/// the same ASCII cell grid with distinct silhouettes, fin/limb layouts, and swim dynamics.
public enum Species: String, Codable, CaseIterable, Sendable {
    case koi
    case minnow
    case fantail
    case loach
    case catfish
    case turtle
    case ray
    case axolotl
    case crayfish
    case frog

    public var displayName: String {
        switch self {
        case .koi: return "Classic Koi"
        case .minnow: return "Tiny Minnow"
        case .fantail: return "Fantail Goldfish"
        case .loach: return "Pond Loach"
        case .catfish: return "Whiskered Catfish"
        case .turtle: return "Pond Turtle"
        case .ray: return "Freshwater Ray"
        case .axolotl: return "Axolotl"
        case .crayfish: return "Pond Crayfish"
        case .frog: return "Pond Frog"
        }
    }

    public var defaultLengthRange: ClosedRange<Double> {
        switch self {
        case .koi: return 128...180
        case .minnow: return 54...74
        case .fantail: return 86...112
        case .loach: return 175...235
        case .catfish: return 175...235
        case .turtle: return 125...165
        case .ray: return 150...205
        case .axolotl: return 132...172
        case .crayfish: return 116...154
        case .frog: return 104...142
        }
    }

    public var defaultLength: Double {
        let r = defaultLengthRange
        return (r.lowerBound + r.upperBound) * 0.5
    }

    public var defaultHasBarbels: Bool {
        switch self {
        case .koi, .loach, .catfish, .axolotl, .crayfish: return true
        case .minnow, .fantail, .turtle, .ray, .frog: return false
        }
    }

    public var defaultTranslucent: Bool {
        false
    }

    public var defaultFinStyle: FinStyle {
        switch self {
        case .koi, .catfish, .turtle, .axolotl, .frog, .crayfish: return .standard
        case .minnow, .loach: return .short
        case .fantail, .ray: return .flowing
        }
    }

    public var defaultSpeed: Double {
        switch self {
        case .koi: return 1.0
        case .minnow: return 1.38
        case .fantail: return 0.84
        case .loach: return 1.12
        case .catfish: return 0.72
        case .turtle: return 0.58
        case .ray: return 0.86
        case .axolotl: return 1.04
        case .crayfish: return 0.78
        case .frog: return 1.16
        }
    }

    /// 0 = standard fish, 1 = turtle (neck+head+oval shell), 2 = frog (snout+rump+webbed hind kick legs), 3 = crayfish (carapace+claws+fan tail)
    public var shapeMode: Int {
        switch self {
        case .turtle: return 1
        case .frog: return 2
        case .crayfish: return 3
        default: return 0
        }
    }

    public var profile: FishProfile {
        switch self {
        case .koi:
            // Matches legacy Koi.swift halfW / tailW / Fins bit-for-bit.
            return FishProfile(
                snoutWidth: 0.118,
                midWidth: 0.138,
                bodyEnd: 0.76,
                tailStart: 0.72,
                tailBase: 0.028,
                tailWidth: 0.165,
                tailFork: 0.12,
                pecRoot: 0.20,
                pecReach: 0.070,
                pecWidth: 0.038,
                pelRoot: 0.47,
                pelReach: 0.038,
                pelWidth: 0.019,
                hasPelvic: true,
                barbelLen: 0.050,
                hasRidge: true,
                eyeScale: 1.0,
                waveFreq: 1.0,
                waveAmp: 0.045
            )
        case .minnow:
            return FishProfile(
                snoutWidth: 0.095,
                midWidth: 0.112,
                bodyEnd: 0.74,
                tailStart: 0.70,
                tailBase: 0.022,
                tailWidth: 0.130,
                tailFork: 0.10,
                pecRoot: 0.23,
                pecReach: 0.048,
                pecWidth: 0.024,
                pelRoot: 0.48,
                pelReach: 0.0,
                pelWidth: 0.0,
                hasPelvic: false,
                barbelLen: 0.0,
                hasRidge: false,
                eyeScale: 1.35,
                waveFreq: 1.45,
                waveAmp: 0.058
            )
        case .fantail:
            return FishProfile(
                snoutWidth: 0.155,
                midWidth: 0.205,
                bodyEnd: 0.66,
                tailStart: 0.62,
                tailBase: 0.034,
                tailWidth: 0.245,
                tailFork: 0.16,
                pecRoot: 0.24,
                pecReach: 0.088,
                pecWidth: 0.046,
                pelRoot: 0.46,
                pelReach: 0.048,
                pelWidth: 0.026,
                hasPelvic: true,
                barbelLen: 0.0,
                hasRidge: false,
                eyeScale: 1.32,
                waveFreq: 0.88,
                waveAmp: 0.054
            )
        case .loach:
            return FishProfile(
                snoutWidth: 0.068,
                midWidth: 0.076,
                bodyEnd: 0.84,
                tailStart: 0.80,
                tailBase: 0.022,
                tailWidth: 0.078,
                tailFork: 0.04,
                pecRoot: 0.17,
                pecReach: 0.044,
                pecWidth: 0.020,
                pelRoot: 0.50,
                pelReach: 0.0,
                pelWidth: 0.0,
                hasPelvic: false,
                barbelLen: 0.065,
                hasRidge: false,
                eyeScale: 0.88,
                waveFreq: 1.55,
                waveAmp: 0.068
            )
        case .catfish:
            return FishProfile(
                snoutWidth: 0.168,
                midWidth: 0.162,
                bodyEnd: 0.75,
                tailStart: 0.71,
                tailBase: 0.032,
                tailWidth: 0.155,
                tailFork: 0.09,
                pecRoot: 0.22,
                pecReach: 0.088,
                pecWidth: 0.048,
                pelRoot: 0.49,
                pelReach: 0.042,
                pelWidth: 0.022,
                hasPelvic: true,
                barbelLen: 0.135,
                hasRidge: true,
                eyeScale: 0.90,
                waveFreq: 0.75,
                waveAmp: 0.038
            )
        case .turtle:
            return FishProfile(
                snoutWidth: 0.062,
                midWidth: 0.245,
                bodyEnd: 0.88,
                tailStart: 0.84,
                tailBase: 0.012,
                tailWidth: 0.022,
                tailFork: 0.0,
                pecRoot: 0.30,
                pecReach: 0.118,
                pecWidth: 0.044,
                pelRoot: 0.70,
                pelReach: 0.105,
                pelWidth: 0.040,
                hasPelvic: true,
                barbelLen: 0.0,
                hasRidge: true,
                eyeScale: 1.05,
                waveFreq: 0.50,
                waveAmp: 0.012
            )
        case .ray:
            return FishProfile(
                snoutWidth: 0.145,
                midWidth: 0.185,
                bodyEnd: 0.60,
                tailStart: 0.58,
                tailBase: 0.018,
                tailWidth: 0.018,
                tailFork: 0.0,
                pecRoot: 0.28,
                pecReach: 0.195,
                pecWidth: 0.105,
                pelRoot: 0.50,
                pelReach: 0.048,
                pelWidth: 0.024,
                hasPelvic: true,
                barbelLen: 0.0,
                hasRidge: true,
                eyeScale: 1.05,
                waveFreq: 0.62,
                waveAmp: 0.026
            )
        case .axolotl:
            return FishProfile(
                snoutWidth: 0.118,
                midWidth: 0.098,
                bodyEnd: 0.68,
                tailStart: 0.64,
                tailBase: 0.032,
                tailWidth: 0.072,
                tailFork: 0.02,
                pecRoot: 0.26,
                pecReach: 0.088,
                pecWidth: 0.026,
                pelRoot: 0.55,
                pelReach: 0.085,
                pelWidth: 0.026,
                hasPelvic: true,
                barbelLen: 0.095,
                hasRidge: true,
                eyeScale: 1.25,
                waveFreq: 1.28,
                waveAmp: 0.056
            )
        case .crayfish:
            return FishProfile(
                snoutWidth: 0.105,
                midWidth: 0.118,
                bodyEnd: 0.80,
                tailStart: 0.76,
                tailBase: 0.036,
                tailWidth: 0.135,
                tailFork: 0.04,
                pecRoot: 0.28,
                pecReach: 0.076,
                pecWidth: 0.024,
                pelRoot: 0.50,
                pelReach: 0.068,
                pelWidth: 0.020,
                hasPelvic: true,
                barbelLen: 0.155,
                hasRidge: true,
                eyeScale: 1.15,
                waveFreq: 0.75,
                waveAmp: 0.022
            )
        case .frog:
            return FishProfile(
                snoutWidth: 0.125,
                midWidth: 0.168,
                bodyEnd: 0.62,
                tailStart: 0.60,
                tailBase: 0.0,
                tailWidth: 0.0,
                tailFork: 0.0,
                pecRoot: 0.26,
                pecReach: 0.082,
                pecWidth: 0.026,
                pelRoot: 0.52,
                pelReach: 0.165,
                pelWidth: 0.048,
                hasPelvic: true,
                barbelLen: 0.0,
                hasRidge: false,
                eyeScale: 1.55,
                waveFreq: 0.85,
                waveAmp: 0.018
            )
        }
    }
}

public enum PatternStyle: String, Codable, CaseIterable, Sendable {
    case kohaku
    case sanke
    case tancho
    case solid
    case striped
    case calico

    public var displayName: String {
        switch self {
        case .kohaku: return "Kohaku"
        case .sanke: return "Sanke"
        case .tancho: return "Tancho"
        case .solid: return "Solid"
        case .striped: return "Striped"
        case .calico: return "Calico"
        }
    }

    /// Integer code packed into GPUFrame for Metal shader branching.
    public var gpuCode: Int {
        switch self {
        case .kohaku, .sanke, .tancho: return 0
        case .solid: return 1
        case .striped: return 2
        case .calico: return 3
        }
    }
}

public enum FinStyle: String, Codable, CaseIterable, Sendable {
    case short
    case standard
    case flowing

    public var displayName: String {
        switch self {
        case .short: return "Short"
        case .standard: return "Standard"
        case .flowing: return "Flowing"
        }
    }

    public var reachMultiplier: Double {
        switch self {
        case .short: return 0.68
        case .standard: return 1.0
        case .flowing: return 1.52
        }
    }

    public var widthMultiplier: Double {
        switch self {
        case .short: return 0.78
        case .standard: return 1.0
        case .flowing: return 1.28
        }
    }
}

public struct FishRGB: Codable, Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = clamp(r, 0, 255)
        self.g = clamp(g, 0, 255)
        self.b = clamp(b, 0, 255)
    }

    public var simd: RGB { RGB(r, g, b) }

    /// Converts HSL (h in 0..<360, s in 0...1, l in 0...1) to FishRGB.
    public static func fromHSL(h: Double, s: Double, l: Double) -> FishRGB {
        let hue = ((h.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let sat = clamp(s, 0, 1)
        let lig = clamp(l, 0, 1)
        let c = (1.0 - abs(2.0 * lig - 1.0)) * sat
        let x = c * (1.0 - abs((hue / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = lig - c * 0.5
        let (r1, g1, b1): (Double, Double, Double)
        switch hue {
        case 0..<60: (r1, g1, b1) = (c, x, 0)
        case 60..<120: (r1, g1, b1) = (x, c, 0)
        case 120..<180: (r1, g1, b1) = (0, c, x)
        case 180..<240: (r1, g1, b1) = (0, x, c)
        case 240..<300: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        return FishRGB((r1 + m) * 255.0, (g1 + m) * 255.0, (b1 + m) * 255.0)
    }
}

/// Color-theory palette generator for Pond Studio: produces cohesive, pond-readable
/// (base, accent, spot) combinations using Porcelain/Lacquer, Complementary, Analogous,
/// Split-Complementary, and Sumi Dark Jewel harmonies with saturation and contrast guards.
public enum FishColorHarmony {
    /// Curated mineral/lacquer hue bands that stay cohesive on Pond, Black, and Light waters
    /// while avoiding harsh fluorescent greens and electric magentas.
    private static let naturalHueBands: [ClosedRange<Double>] = [
        4.0...18.0,     // vermilion / cinnabar
        24.0...48.0,    // persimmon / amber / gold
        148.0...186.0,  // jade / celadon / verdigris
        204.0...242.0,  // slate / indigo / cobalt
        334.0...356.0,  // sakura / plum / coral
    ]

    private static func pickNaturalHue() -> Double {
        let band = naturalHueBands.randomElement()!
        return Double.random(in: band)
    }

    public static func random(for water: Water) -> (base: FishRGB, accent: FishRGB, spot: FishRGB) {
        let mode = Int.random(in: 0..<5)
        let h = pickNaturalHue()
        switch mode {
        case 0:
            // Porcelain & Lacquer (classic mineral koi contrast)
            let baseH = Double.random(in: 28.0...52.0)
            let base = FishRGB.fromHSL(h: baseH, s: Double.random(in: 0.06...0.22), l: Double.random(in: 0.86...0.95))
            let accent = FishRGB.fromHSL(h: h, s: Double.random(in: 0.50...0.74), l: Double.random(in: 0.44...0.58))
            let spot = FishRGB.fromHSL(h: h + Double.random(in: -12...12), s: Double.random(in: 0.08...0.24), l: Double.random(in: 0.10...0.20))
            return (base, accent, spot)
        case 1:
            // Complementary harmony (soft high-value complement base + rich accent)
            let compH = h + 180.0 + Double.random(in: -14...14)
            let base = FishRGB.fromHSL(h: compH, s: Double.random(in: 0.10...0.24), l: Double.random(in: 0.84...0.93))
            let accent = FishRGB.fromHSL(h: h, s: Double.random(in: 0.46...0.70), l: Double.random(in: 0.44...0.58))
            let spot = FishRGB.fromHSL(h: h, s: Double.random(in: 0.18...0.34), l: Double.random(in: 0.12...0.22))
            return (base, accent, spot)
        case 2:
            // Analogous harmony (adjacent hue family with strong value separation)
            let dir: Double = Bool.random() ? 1.0 : -1.0
            let baseH = h + dir * Double.random(in: 26.0...40.0)
            let base = FishRGB.fromHSL(h: baseH, s: Double.random(in: 0.12...0.26), l: Double.random(in: 0.84...0.93))
            let accent = FishRGB.fromHSL(h: h, s: Double.random(in: 0.48...0.72), l: Double.random(in: 0.44...0.56))
            let spot = FishRGB.fromHSL(h: h - dir * 15.0, s: Double.random(in: 0.16...0.30), l: Double.random(in: 0.12...0.22))
            return (base, accent, spot)
        case 3:
            // Split-Complementary harmony
            let base = FishRGB.fromHSL(h: h + 150.0, s: Double.random(in: 0.10...0.24), l: Double.random(in: 0.84...0.92))
            let accent = FishRGB.fromHSL(h: h, s: Double.random(in: 0.46...0.70), l: Double.random(in: 0.45...0.57))
            let spot = FishRGB.fromHSL(h: h + 210.0, s: Double.random(in: 0.22...0.38), l: Double.random(in: 0.14...0.24))
            return (base, accent, spot)
        default:
            // Sumi / Dark Jewel (deep charcoal, indigo, or bronze body + luminous accent)
            let baseH = Bool.random() ? Double.random(in: 205.0...238.0) : Double.random(in: 22.0...42.0)
            let base = FishRGB.fromHSL(h: baseH, s: Double.random(in: 0.12...0.32), l: Double.random(in: 0.18...0.28))
            let accentL = water.dark ? Double.random(in: 0.64...0.80) : Double.random(in: 0.56...0.66)
            let accent = FishRGB.fromHSL(h: h, s: Double.random(in: 0.42...0.70), l: accentL)
            let spot = FishRGB.fromHSL(h: baseH, s: Double.random(in: 0.10...0.22), l: Double.random(in: 0.08...0.14))
            return (base, accent, spot)
        }
    }
}

/// Numeric silhouette profile shared by CPU `Koi.swift` and Metal `GPUPond.swift`.
public struct FishProfile: Equatable, Sendable {
    public var snoutWidth: Double
    public var midWidth: Double
    public var bodyEnd: Double
    public var tailStart: Double
    public var tailBase: Double
    public var tailWidth: Double
    public var tailFork: Double
    public var pecRoot: Double
    public var pecReach: Double
    public var pecWidth: Double
    public var pelRoot: Double
    public var pelReach: Double
    public var pelWidth: Double
    public var hasPelvic: Bool
    public var barbelLen: Double
    public var hasRidge: Bool
    public var eyeScale: Double
    public var waveFreq: Double
    public var waveAmp: Double

    public init(
        snoutWidth: Double, midWidth: Double, bodyEnd: Double,
        tailStart: Double, tailBase: Double, tailWidth: Double, tailFork: Double,
        pecRoot: Double, pecReach: Double, pecWidth: Double,
        pelRoot: Double, pelReach: Double, pelWidth: Double,
        hasPelvic: Bool, barbelLen: Double, hasRidge: Bool,
        eyeScale: Double, waveFreq: Double, waveAmp: Double
    ) {
        self.snoutWidth = snoutWidth
        self.midWidth = midWidth
        self.bodyEnd = bodyEnd
        self.tailStart = tailStart
        self.tailBase = tailBase
        self.tailWidth = tailWidth
        self.tailFork = tailFork
        self.pecRoot = pecRoot
        self.pecReach = pecReach
        self.pecWidth = pecWidth
        self.pelRoot = pelRoot
        self.pelReach = pelReach
        self.pelWidth = pelWidth
        self.hasPelvic = hasPelvic
        self.barbelLen = barbelLen
        self.hasRidge = hasRidge
        self.eyeScale = eyeScale
        self.waveFreq = waveFreq
        self.waveAmp = waveAmp
    }

    public var maxHalfWidth: Double { max(snoutWidth, midWidth) }
}

/// Cozy wall-clock hunger and overfeeding fatness state for named fish.
public struct FishCareState: Codable, Equatable, Sendable {
    public var lastFedAt: TimeInterval
    /// 0.0 = completely full, 1.0 = very hungry (never fatal).
    public var hunger: Double
    /// 0.0 = normal body width, 1.0 = visibly chonky from overfeeding.
    public var fatness: Double

    public init(lastFedAt: TimeInterval, hunger: Double = 0.0, fatness: Double = 0.0) {
        self.lastFedAt = lastFedAt
        self.hunger = clamp(hunger, 0, 1)
        self.fatness = clamp(fatness, 0, 1)
    }

    public var hungerLabel: String {
        if hunger < 0.35 { return "Content" }
        if hunger < 0.75 { return "Hungry" }
        return "Very Hungry"
    }

    public var fatnessLabel: String {
        if fatness < 0.20 { return "Slim" }
        if fatness < 0.55 { return "Plump" }
        return "Chonky"
    }
}

/// Complete parametric specification of one fish in the pond.
public struct FishSpec: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String?
    public var species: Species
    public var pattern: PatternStyle
    public var finStyle: FinStyle
    public var length: Double
    public var widthScale: Double
    public var tailFlare: Double
    public var hasBarbels: Bool
    public var swimSpeed: Double
    /// Optional built-in palette preset ("course", "vermilion", "gold", "sakura").
    public var palettePreset: String?
    /// Optional custom RGB overrides (base/white, primary/red, spots/black).
    public var baseColor: FishRGB?
    public var accentColor: FishRGB?
    public var spotColor: FishRGB?
    public var seed: Double
    /// Non-nil only for one of the 25 rare trophy fish.
    public var rareId: String?
    public var shimmer: Bool
    public var translucent: Bool
    /// False while the fish is in the tank (off the desktop, shown in the Studio Tank tab).
    public var inPond: Bool

    public init(
        id: UUID = UUID(),
        name: String? = nil,
        species: Species = .koi,
        pattern: PatternStyle = .kohaku,
        finStyle: FinStyle = .standard,
        length: Double = 154,
        widthScale: Double = 1.0,
        tailFlare: Double = 1.0,
        hasBarbels: Bool = true,
        swimSpeed: Double = 1.0,
        palettePreset: String? = "course",
        baseColor: FishRGB? = nil,
        accentColor: FishRGB? = nil,
        spotColor: FishRGB? = nil,
        seed: Double = 13,
        rareId: String? = nil,
        shimmer: Bool = false,
        translucent: Bool = false,
        inPond: Bool = true
    ) {
        self.id = id
        self.name = name
        self.species = species
        self.pattern = pattern
        self.finStyle = finStyle
        self.length = clamp(length, 44, 270)
        self.widthScale = clamp(widthScale, 0.55, 1.75)
        self.tailFlare = clamp(tailFlare, 0.60, 1.95)
        self.hasBarbels = hasBarbels
        self.swimSpeed = clamp(swimSpeed, FishSpec.speedRange.lowerBound, FishSpec.speedRange.upperBound)
        self.palettePreset = palettePreset
        self.baseColor = baseColor
        self.accentColor = accentColor
        self.spotColor = spotColor
        self.seed = seed
        self.rareId = rareId
        self.shimmer = shimmer
        self.translucent = translucent
        self.inPond = inPond
    }

    public static let speedRange = 0.45...18.0

    public static func defaultKoi(name: String? = nil, seed: Double = 13) -> FishSpec {
        FishSpec(
            name: name,
            species: .koi,
            pattern: .kohaku,
            finStyle: .standard,
            length: 154,
            widthScale: 1.0,
            tailFlare: 1.0,
            hasBarbels: true,
            swimSpeed: 1.0,
            palettePreset: "course",
            seed: seed
        )
    }

    public static func preset(_ species: Species, pattern: PatternStyle = .kohaku, seed: Double = 13, palette: String = "course") -> FishSpec {
        FishSpec(
            species: species,
            pattern: pattern,
            finStyle: species.defaultFinStyle,
            length: species.defaultLength,
            widthScale: 1.0,
            tailFlare: 1.0,
            hasBarbels: species.defaultHasBarbels,
            swimSpeed: species.defaultSpeed,
            palettePreset: palette,
            seed: seed,
            translucent: species.defaultTranslucent
        )
    }

    /// Generates a complete cohesive random custom fish across all 10 species, patterns,
    /// natural proportions, and color-theory-harmonized palettes.
    public static func randomized(keepingId id: UUID = UUID(), name: String? = nil, water: Water = .pond) -> FishSpec {
        let species = Species.allCases.randomElement()!
        let r = species.defaultLengthRange
        let length = clamp(Double.random(in: (r.lowerBound * 0.90)...(r.upperBound * 1.10)), 48, 260)
        let widthScale = Double.random(in: 0.82...1.26)
        let tailFlare = Double.random(in: 0.85...1.45)
        let finStyle = FinStyle.allCases.randomElement()!
        let hasBarbels = (species == .catfish || species == .axolotl || species == .crayfish) ? true : (species == .turtle || species == .frog || species == .ray ? false : Bool.random())
        let swimSpeed = clamp(species.defaultSpeed * Double.random(in: 0.80...1.22), 0.50, 1.80)
        let pattern = PatternStyle.allCases.randomElement()!
        let colors = FishColorHarmony.random(for: water)
        return FishSpec(
            id: id,
            name: name,
            species: species,
            pattern: pattern,
            finStyle: finStyle,
            length: length,
            widthScale: widthScale,
            tailFlare: tailFlare,
            hasBarbels: hasBarbels,
            swimSpeed: swimSpeed,
            palettePreset: nil,
            baseColor: colors.base,
            accentColor: colors.accent,
            spotColor: colors.spot,
            seed: Double(Int.random(in: 1...999_999)),
            rareId: nil,
            shimmer: false,
            translucent: species.defaultTranslucent,
            inPond: true
        )
    }

    /// Resolves this fish's render Scheme against the active water palette.
    public func resolvedScheme(in palette: Palette) -> Scheme {
        let fallback = palette.koi[palettePreset ?? "course"] ?? palette.koi["course"]!
        let white = baseColor?.simd ?? fallback.white
        let red = accentColor?.simd ?? fallback.red
        let black = spotColor?.simd ?? fallback.black
        let fin = palette.dark ? mixC(white, palette.water, 0.25) : mixC(palette.water, black, 0.34)
        return Scheme(red: red, white: white, black: black, fin: fin)
    }

    public var effectiveBarbelLen: Double {
        guard hasBarbels else { return 0 }
        let base = species.profile.barbelLen
        return base > 0 ? base : 0.05
    }
}

public struct CaughtRareRecord: Codable, Equatable, Sendable {
    public var rareId: String
    public var fishId: UUID
    public var caughtAt: TimeInterval

    public init(rareId: String, fishId: UUID, caughtAt: TimeInterval) {
        self.rareId = rareId
        self.fishId = fishId
        self.caughtAt = caughtAt
    }
}

/// Single persistent pond state shared across launches and screens.
public struct SavedPondState: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var customFish: [FishSpec]
    public var caughtRare: [String: CaughtRareRecord]
    public var backgroundFishCount: Int
    public var careByFishId: [UUID: FishCareState]
    public var activeSecondsSinceRare: Double
    public var nextRareTargetSeconds: Double
    public var tankedBackgroundSlots: Set<Int>
    public var lilyPads: [LilyPadSpec]
    public var frogs: [FrogSpec]
    /// The most screens the pads were spread over so far.
    public var padScreens: Int

    public init(
        version: Int = SavedPondState.currentVersion,
        customFish: [FishSpec] = [],
        caughtRare: [String: CaughtRareRecord] = [:],
        backgroundFishCount: Int = 10,
        careByFishId: [UUID: FishCareState] = [:],
        activeSecondsSinceRare: Double = 0,
        nextRareTargetSeconds: Double = 5400,
        tankedBackgroundSlots: Set<Int> = [],
        lilyPads: [LilyPadSpec] = [],
        frogs: [FrogSpec] = [],
        padScreens: Int = 1
    ) {
        self.version = version
        self.customFish = customFish
        self.caughtRare = caughtRare
        self.backgroundFishCount = max(0, min(20, backgroundFishCount))
        self.careByFishId = careByFishId
        self.activeSecondsSinceRare = max(0, activeSecondsSinceRare)
        self.nextRareTargetSeconds = max(5, nextRareTargetSeconds)
        self.tankedBackgroundSlots = tankedBackgroundSlots
        self.lilyPads = lilyPads
        self.frogs = frogs
        self.padScreens = max(1, padScreens)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            version: try c.decode(Int.self, forKey: .version),
            customFish: try c.decode([FishSpec].self, forKey: .customFish),
            caughtRare: try c.decode([String: CaughtRareRecord].self, forKey: .caughtRare),
            backgroundFishCount: try c.decode(Int.self, forKey: .backgroundFishCount),
            careByFishId: try c.decode([UUID: FishCareState].self, forKey: .careByFishId),
            activeSecondsSinceRare: try c.decode(Double.self, forKey: .activeSecondsSinceRare),
            nextRareTargetSeconds: try c.decode(Double.self, forKey: .nextRareTargetSeconds),
            tankedBackgroundSlots: try c.decodeIfPresent(Set<Int>.self, forKey: .tankedBackgroundSlots) ?? [],
            lilyPads: try c.decodeIfPresent([LilyPadSpec].self, forKey: .lilyPads) ?? [],
            frogs: try c.decodeIfPresent([FrogSpec].self, forKey: .frogs) ?? [],
            padScreens: try c.decodeIfPresent(Int.self, forKey: .padScreens) ?? 1
        )
    }

    public var tankedFish: [FishSpec] { customFish.filter { !$0.inPond } }

    public var visibleBackgroundSlots: [Int] {
        (0..<backgroundFishCount).filter { !tankedBackgroundSlots.contains($0) }
    }

    public mutating func setTanked(_ id: UUID, _ tanked: Bool) {
        guard let i = customFish.firstIndex(where: { $0.id == id }) else { return }
        customFish[i].inPond = !tanked
    }

    /// Moves background slot `slot` into the tank as a saved fish with the same look.
    @discardableResult
    public mutating func tankBackground(slot: Int) -> FishSpec? {
        guard visibleBackgroundSlots.contains(slot) else { return nil }
        var spec = Pond.backgroundSpec(for: slot)
        spec.id = UUID()
        spec.inPond = false
        customFish.append(spec)
        tankedBackgroundSlots.insert(slot)
        return spec
    }

    /// Names the fish double-clicked in `pond`. A saved fish may have swum to another screen while the name was typed.
    public mutating func nameFish(_ id: UUID, _ name: String?, clickedIn pond: Pond, ponds: [Pond]) {
        if customFish.contains(where: { $0.id == id }) {
            renameFish(id, to: name, in: ponds)
        } else if let spec = pond.nameFish(id: id, name: name), spec.name != nil {
            addCustomFish(spec)
        }
    }

    /// Renames a saved fish in the saved list and in every pond.
    public mutating func renameFish(_ id: UUID, to newName: String?, in ponds: [Pond]) {
        let trimmed = newName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (trimmed?.isEmpty == true) ? nil : trimmed
        if let idx = customFish.firstIndex(where: { $0.id == id }) {
            customFish[idx].name = finalName
        }
        if finalName == nil {
            careByFishId[id] = nil
        } else if careByFishId[id] == nil {
            careByFishId[id] = FishCareState(lastFedAt: Date().timeIntervalSince1970)
        }
        for pond in ponds { pond.nameFish(id: id, name: finalName) }
    }

    public static func empty() -> SavedPondState { SavedPondState() }

    /// Adds a non-rare custom fish (or rejects any attempt to spawn/duplicate a rare trophy).
    @discardableResult
    public mutating func addCustomFish(_ spec: FishSpec) -> Bool {
        if spec.rareId != nil { return false }
        if customFish.contains(where: { $0.id == spec.id }) { return false }
        customFish.append(spec)
        return true
    }

    /// Records a newly caught rare trophy (1-of-1, rejects duplicates).
    @discardableResult
    public mutating func recordCaughtRare(_ spec: FishSpec, at now: TimeInterval) -> Bool {
        guard let rid = spec.rareId else { return false }
        if caughtRare[rid] != nil || customFish.contains(where: { $0.rareId == rid }) { return false }
        var trophy = spec
        trophy.inPond = true
        customFish.append(trophy)
        caughtRare[rid] = CaughtRareRecord(rareId: rid, fishId: trophy.id, caughtAt: now)
        return true
    }

    /// Removes any duplicate rare trophies if hand-edited JSON contained them.
    public mutating func sanitizeRareUniqueness() {
        var seen = Set<String>()
        customFish.removeAll { spec in
            guard let rid = spec.rareId else { return false }
            if seen.contains(rid) || caughtRare[rid] == nil { return true }
            seen.insert(rid)
            return false
        }
    }
}
