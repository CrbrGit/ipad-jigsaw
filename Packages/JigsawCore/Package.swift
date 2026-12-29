// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JigsawCore",
    platforms: [.iOS("26.0"), .macOS("14.0")],
    products: [.library(name: "JigsawCore", targets: ["JigsawCore"])],
    targets: [
        .target(name: "JigsawCore"),
        .executableTarget(name: "jigsaw-vectors", dependencies: ["JigsawCore"]),
        .testTarget(name: "JigsawCoreTests", dependencies: ["JigsawCore"]),
    ]
)
