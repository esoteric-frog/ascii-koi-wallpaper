// swift-tools-version:5.10
import PackageDescription

// This Mac has Command Line Tools only (no Xcode): XCTest is missing and Swift Testing
// finds no tests. So the checks are a plain program: `swift run -c release KoiChecks [filter]`.
let package = Package(
    name: "KoiNative",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "KoiWallpaper", targets: ["KoiApp"])],
    targets: [
        // The engine's hot loops: no bounds or exclusivity checks at run time (the maths is unchanged:
        // -Ounchecked does not relax floating point).
        .target(name: "KoiEngine", swiftSettings: [.unsafeFlags(["-Ounchecked", "-enforce-exclusivity=unchecked"])]),
        .target(name: "KoiRender", dependencies: ["KoiEngine"], resources: [.copy("Fonts")]),
        .executableTarget(name: "KoiApp", dependencies: ["KoiEngine", "KoiRender"]),
        .executableTarget(name: "KoiChecks", dependencies: ["KoiEngine", "KoiRender"], path: "Checks", exclude: ["Fixtures"]),
    ]
)
