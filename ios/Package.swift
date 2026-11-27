// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KnightScrollCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "KnightScrollCore", targets: ["KnightScrollCore"])],
    targets: [
        .target(name: "KnightScrollCore"),
        .testTarget(name: "KnightScrollCoreTests", dependencies: ["KnightScrollCore"])
    ]
)
