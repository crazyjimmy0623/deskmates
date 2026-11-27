// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KnightNotch",
    platforms: [.macOS(.v14)],
    targets: [
        // The cast's pixel art and rooms (ported from Deskmates), shared by the app and its checker.
        .target(name: "DeskArt", path: "Sources/DeskArt"),
        // The cast's game (ported from Deskmates): catalog, save file, coins and recruiting, who is doing what.
        .target(name: "DeskCore", dependencies: ["DeskArt"], path: "Sources/DeskCore"),
        .executableTarget(name: "KnightNotch", dependencies: ["DeskArt", "DeskCore"], path: "Sources/KnightNotch"),
        // tools/deskart: compares DeskArt's drawing with Deskmates' JavaScript, fill by fill.
        .executableTarget(name: "deskart-check", dependencies: ["DeskArt", "DeskCore"], path: "Sources/DeskArtCheck"),
    ]
)
