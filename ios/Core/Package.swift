// swift-tools-version:5.9
import PackageDescription

/// Playlist, guide and Xtream parsing shared by the iPhone and iPad app. Builds and tests on macOS and Linux:
/// `swift test` in this folder.
let package = Package(
    name: "FloodedCore",
    platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17)],
    products: [.library(name: "FloodedCore", targets: ["FloodedCore"])],
    targets: [
        .target(name: "FloodedCore"),
        .testTarget(name: "FloodedCoreTests", dependencies: ["FloodedCore"]),
    ]
)
