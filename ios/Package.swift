// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IskraCore",
    platforms: [.iOS(.v17)],
    products: [.library(name: "IskraCore", targets: ["IskraCore"])],
    targets: [
        .target(name: "IskraCore"),
        .testTarget(name: "IskraCoreTests", dependencies: ["IskraCore"]),
    ]
)
