import Foundation

public struct RareFishDef: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    /// 1 = Rare, 2 = Mythic, 3 = Legendary
    public let rarityTier: Int
    public let baseSpec: FishSpec

    public init(id: String, title: String, subtitle: String, rarityTier: Int, baseSpec: FishSpec) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.rarityTier = rarityTier
        self.baseSpec = baseSpec
    }

    public var tierLabel: String {
        switch rarityTier {
        case 3: return "Legendary"
        case 2: return "Mythic"
        default: return "Rare"
        }
    }
}

/// The 25 catch-to-unlock rare desktop pond fish.
/// Every palette is tuned for harmony with Pond (#0e2a32), Black (#0d1315), and Light (#e9e4da) waters.
public enum RareCatalog {
    public static func def(id: String) -> RareFishDef? {
        all.first { $0.id == id }
    }

    public static let all: [RareFishDef] = [
        // MARK: - Legendary (Tier 3, 5 fish)
        RareFishDef(
            id: "golden-dragon",
            title: "Golden Dragon Koi",
            subtitle: "Long flowing imperial gold with lacquer saddles",
            rarityTier: 3,
            baseSpec: FishSpec(
                species: .koi, pattern: .kohaku, finStyle: .flowing,
                length: 222, widthScale: 1.06, tailFlare: 1.38, hasBarbels: true, swimSpeed: 0.92,
                palettePreset: nil,
                baseColor: FishRGB(242, 198, 86),
                accentColor: FishRGB(218, 72, 38),
                spotColor: FishRGB(72, 46, 20),
                seed: 1001, rareId: "golden-dragon", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "ink-ghost",
            title: "Sumi Ink Ghost",
            subtitle: "Translucent mist-white spirit with charcoal wisps",
            rarityTier: 3,
            baseSpec: FishSpec(
                species: .koi, pattern: .sanke, finStyle: .flowing,
                length: 204, widthScale: 0.96, tailFlare: 1.45, hasBarbels: true, swimSpeed: 0.85,
                palettePreset: nil,
                baseColor: FishRGB(224, 232, 236),
                accentColor: FishRGB(178, 192, 202),
                spotColor: FishRGB(34, 38, 44),
                seed: 1002, rareId: "ink-ghost", shimmer: true, translucent: true
            )
        ),
        RareFishDef(
            id: "celestial-indigo",
            title: "Celestial Koi",
            subtitle: "Midnight indigo calico dusted with starlight glints",
            rarityTier: 3,
            baseSpec: FishSpec(
                species: .koi, pattern: .calico, finStyle: .flowing,
                length: 210, widthScale: 1.02, tailFlare: 1.35, hasBarbels: true, swimSpeed: 0.94,
                palettePreset: nil,
                baseColor: FishRGB(62, 82, 138),
                accentColor: FishRGB(216, 224, 244),
                spotColor: FishRGB(22, 26, 48),
                seed: 1003, rareId: "celestial-indigo", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "obsidian-leviathan",
            title: "Obsidian Whisker",
            subtitle: "Giant matte-black catfish rimmed in moonlight silver",
            rarityTier: 3,
            baseSpec: FishSpec(
                species: .catfish, pattern: .sanke, finStyle: .flowing,
                length: 244, widthScale: 1.12, tailFlare: 1.25, hasBarbels: true, swimSpeed: 0.66,
                palettePreset: nil,
                baseColor: FishRGB(46, 52, 60),
                accentColor: FishRGB(196, 206, 218),
                spotColor: FishRGB(18, 20, 24),
                seed: 1004, rareId: "obsidian-leviathan", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "jade-serpent",
            title: "Jade River Loach",
            subtitle: "Long celadon-jade ribbon with dark emerald bands",
            rarityTier: 3,
            baseSpec: FishSpec(
                species: .loach, pattern: .striped, finStyle: .flowing,
                length: 246, widthScale: 0.96, tailFlare: 1.28, hasBarbels: true, swimSpeed: 1.08,
                palettePreset: nil,
                baseColor: FishRGB(142, 204, 174),
                accentColor: FishRGB(42, 118, 92),
                spotColor: FishRGB(24, 58, 48),
                seed: 1005, rareId: "jade-serpent", shimmer: true, translucent: false
            )
        ),

        // MARK: - Mythic (Tier 2, 10 fish)
        RareFishDef(
            id: "sakura-emperor",
            title: "Sakura Emperor",
            subtitle: "Oversized blossom-pink koi with sweeping silk fins",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .koi, pattern: .kohaku, finStyle: .flowing,
                length: 204, widthScale: 1.04, tailFlare: 1.44, hasBarbels: true, swimSpeed: 0.90,
                palettePreset: nil,
                baseColor: FishRGB(248, 236, 232),
                accentColor: FishRGB(236, 134, 146),
                spotColor: FishRGB(88, 62, 74),
                seed: 1006, rareId: "sakura-emperor", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "porcelain-tancho",
            title: "Porcelain Tancho",
            subtitle: "Pure porcelain white crowned with a single ruby mark",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .koi, pattern: .tancho, finStyle: .flowing,
                length: 186, widthScale: 1.0, tailFlare: 1.28, hasBarbels: true, swimSpeed: 0.95,
                palettePreset: nil,
                baseColor: FishRGB(248, 246, 240),
                accentColor: FishRGB(204, 38, 42),
                spotColor: FishRGB(32, 30, 30),
                seed: 1007, rareId: "porcelain-tancho", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "ember-comet",
            title: "Ember Comet",
            subtitle: "Charcoal-ash body lit by glowing ember patches",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .koi, pattern: .kohaku, finStyle: .flowing,
                length: 196, widthScale: 0.98, tailFlare: 1.48, hasBarbels: true, swimSpeed: 1.12,
                palettePreset: nil,
                baseColor: FishRGB(54, 48, 46),
                accentColor: FishRGB(242, 114, 46),
                spotColor: FishRGB(24, 20, 18),
                seed: 1008, rareId: "ember-comet", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "pearl-spirit",
            title: "Pearl Spirit",
            subtitle: "Translucent mother-of-pearl fantail with rose veil",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .fantail, pattern: .solid, finStyle: .flowing,
                length: 114, widthScale: 1.08, tailFlare: 1.62, hasBarbels: false, swimSpeed: 0.80,
                palettePreset: nil,
                baseColor: FishRGB(242, 238, 244),
                accentColor: FishRGB(234, 212, 224),
                spotColor: FishRGB(160, 152, 168),
                seed: 1009, rareId: "pearl-spirit", shimmer: true, translucent: true
            )
        ),
        RareFishDef(
            id: "copper-bell",
            title: "Copper Bell",
            subtitle: "Burnished antique-copper fantail with cream calico",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .fantail, pattern: .calico, finStyle: .flowing,
                length: 108, widthScale: 1.14, tailFlare: 1.50, hasBarbels: false, swimSpeed: 0.82,
                palettePreset: nil,
                baseColor: FishRGB(236, 222, 202),
                accentColor: FishRGB(194, 112, 62),
                spotColor: FishRGB(62, 38, 26),
                seed: 1010, rareId: "copper-bell", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "moonlit-carp",
            title: "Moonlit Carp",
            subtitle: "Cool silver-blue koi carrying pale lunar saddles",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .koi, pattern: .kohaku, finStyle: .standard,
                length: 200, widthScale: 1.02, tailFlare: 1.24, hasBarbels: true, swimSpeed: 0.90,
                palettePreset: nil,
                baseColor: FishRGB(186, 206, 224),
                accentColor: FishRGB(112, 144, 178),
                spotColor: FishRGB(42, 54, 72),
                seed: 1011, rareId: "moonlit-carp", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "twilight-eel",
            title: "Twilight Ribbon",
            subtitle: "Dusky violet-slate loach with soft lavender bands",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .loach, pattern: .striped, finStyle: .standard,
                length: 234, widthScale: 0.94, tailFlare: 1.15, hasBarbels: true, swimSpeed: 1.15,
                palettePreset: nil,
                baseColor: FishRGB(174, 162, 208),
                accentColor: FishRGB(92, 78, 134),
                spotColor: FishRGB(40, 34, 62),
                seed: 1012, rareId: "twilight-eel", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "bronze-temple",
            title: "Bronze Temple Catfish",
            subtitle: "Aged bronze bottom-dweller with warm gold flecks",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .catfish, pattern: .calico, finStyle: .standard,
                length: 226, widthScale: 1.08, tailFlare: 1.15, hasBarbels: true, swimSpeed: 0.68,
                palettePreset: nil,
                baseColor: FishRGB(132, 102, 68),
                accentColor: FishRGB(214, 168, 78),
                spotColor: FishRGB(48, 36, 24),
                seed: 1013, rareId: "bronze-temple", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "amber-lantern",
            title: "Amber Lantern",
            subtitle: "Glowing honey-gold minnow that darts like a spark",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .minnow, pattern: .solid, finStyle: .flowing,
                length: 76, widthScale: 1.05, tailFlare: 1.32, hasBarbels: false, swimSpeed: 1.48,
                palettePreset: nil,
                baseColor: FishRGB(246, 204, 112),
                accentColor: FishRGB(238, 166, 54),
                spotColor: FishRGB(122, 74, 24),
                seed: 1014, rareId: "amber-lantern", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "sunburst-butterfly",
            title: "Sunburst Butterfly",
            subtitle: "Long-finned saffron and coral butterfly koi",
            rarityTier: 2,
            baseSpec: FishSpec(
                species: .koi, pattern: .sanke, finStyle: .flowing,
                length: 188, widthScale: 0.96, tailFlare: 1.56, hasBarbels: true, swimSpeed: 1.0,
                palettePreset: nil,
                baseColor: FishRGB(246, 224, 162),
                accentColor: FishRGB(238, 122, 76),
                spotColor: FishRGB(82, 46, 34),
                seed: 1015, rareId: "sunburst-butterfly", shimmer: false, translucent: false
            )
        ),

        // MARK: - Rare (Tier 1, 10 fish)
        RareFishDef(
            id: "crimson-shogun",
            title: "Crimson Shogun",
            subtitle: "High-contrast lacquer vermilion and jet-black sanke",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .koi, pattern: .sanke, finStyle: .standard,
                length: 192, widthScale: 1.06, tailFlare: 1.18, hasBarbels: true, swimSpeed: 0.96,
                palettePreset: nil,
                baseColor: FishRGB(242, 234, 222),
                accentColor: FishRGB(198, 42, 32),
                spotColor: FishRGB(20, 18, 18),
                seed: 1016, rareId: "crimson-shogun", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "indigo-ryukin",
            title: "Indigo Ryukin",
            subtitle: "Plump slate-indigo fantail with warm bone patches",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .fantail, pattern: .calico, finStyle: .flowing,
                length: 104, widthScale: 1.12, tailFlare: 1.48, hasBarbels: false, swimSpeed: 0.84,
                palettePreset: nil,
                baseColor: FishRGB(234, 228, 214),
                accentColor: FishRGB(72, 96, 138),
                spotColor: FishRGB(32, 38, 52),
                seed: 1017, rareId: "indigo-ryukin", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "moss-spirit",
            title: "Moss Spirit Loach",
            subtitle: "Quiet olive-sage loach dappled like river stone",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .loach, pattern: .calico, finStyle: .short,
                length: 212, widthScale: 1.02, tailFlare: 1.05, hasBarbels: true, swimSpeed: 1.05,
                palettePreset: nil,
                baseColor: FishRGB(168, 188, 152),
                accentColor: FishRGB(92, 122, 86),
                spotColor: FishRGB(44, 54, 42),
                seed: 1018, rareId: "moss-spirit", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "coral-fan",
            title: "Coral Fan",
            subtitle: "Soft coral-peach goldfish with a wide sweeping tail",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .fantail, pattern: .kohaku, finStyle: .flowing,
                length: 102, widthScale: 1.06, tailFlare: 1.58, hasBarbels: false, swimSpeed: 0.88,
                palettePreset: nil,
                baseColor: FishRGB(248, 238, 226),
                accentColor: FishRGB(236, 124, 102),
                spotColor: FishRGB(124, 62, 54),
                seed: 1019, rareId: "coral-fan", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "frost-ghost",
            title: "Frost Medaka",
            subtitle: "Translucent ice-white minnow barely visible in ripples",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .minnow, pattern: .solid, finStyle: .short,
                length: 68, widthScale: 0.96, tailFlare: 1.15, hasBarbels: false, swimSpeed: 1.44,
                palettePreset: nil,
                baseColor: FishRGB(228, 240, 246),
                accentColor: FishRGB(204, 224, 236),
                spotColor: FishRGB(130, 154, 170),
                seed: 1020, rareId: "frost-ghost", shimmer: false, translucent: true
            )
        ),
        RareFishDef(
            id: "plum-blossom",
            title: "Plum Blossom",
            subtitle: "Muted plum-wine tancho on warm cream",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .koi, pattern: .tancho, finStyle: .standard,
                length: 174, widthScale: 1.02, tailFlare: 1.18, hasBarbels: true, swimSpeed: 0.96,
                palettePreset: nil,
                baseColor: FishRGB(242, 234, 224),
                accentColor: FishRGB(146, 68, 104),
                spotColor: FishRGB(58, 34, 48),
                seed: 1021, rareId: "plum-blossom", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "slate-shadow",
            title: "Slate Banded Loach",
            subtitle: "Cool slate-teal loach with crisp dark river bars",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .loach, pattern: .striped, finStyle: .short,
                length: 206, widthScale: 0.98, tailFlare: 1.08, hasBarbels: true, swimSpeed: 1.16,
                palettePreset: nil,
                baseColor: FishRGB(146, 174, 180),
                accentColor: FishRGB(58, 78, 86),
                spotColor: FishRGB(26, 36, 42),
                seed: 1022, rareId: "slate-shadow", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "goldleaf-minnow",
            title: "Goldleaf Medaka",
            subtitle: "Tiny brushed-gold minnow with bright caustic glints",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .minnow, pattern: .solid, finStyle: .standard,
                length: 70, widthScale: 1.0, tailFlare: 1.22, hasBarbels: false, swimSpeed: 1.42,
                palettePreset: nil,
                baseColor: FishRGB(238, 198, 92),
                accentColor: FishRGB(224, 176, 62),
                spotColor: FishRGB(108, 82, 34),
                seed: 1023, rareId: "goldleaf-minnow", shimmer: true, translucent: false
            )
        ),
        RareFishDef(
            id: "verdigris-whisker",
            title: "Verdigris Catfish",
            subtitle: "Patinated copper-teal catfish with dark mottled back",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .catfish, pattern: .sanke, finStyle: .standard,
                length: 208, widthScale: 1.04, tailFlare: 1.12, hasBarbels: true, swimSpeed: 0.72,
                palettePreset: nil,
                baseColor: FishRGB(118, 166, 154),
                accentColor: FishRGB(72, 118, 108),
                spotColor: FishRGB(32, 48, 46),
                seed: 1024, rareId: "verdigris-whisker", shimmer: false, translucent: false
            )
        ),
        RareFishDef(
            id: "ivory-crown",
            title: "Ivory Crown",
            subtitle: "Warm ivory fantail with a vivid crimson crown",
            rarityTier: 1,
            baseSpec: FishSpec(
                species: .fantail, pattern: .tancho, finStyle: .flowing,
                length: 106, widthScale: 1.08, tailFlare: 1.52, hasBarbels: false, swimSpeed: 0.86,
                palettePreset: nil,
                baseColor: FishRGB(246, 240, 228),
                accentColor: FishRGB(206, 48, 42),
                spotColor: FishRGB(42, 34, 32),
                seed: 1025, rareId: "ivory-crown", shimmer: false, translucent: false
            )
        ),
    ]
}
