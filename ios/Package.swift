// swift-tools-version: 5.9
import Foundation
import PackageDescription

// The executable uses these files directly. The test target can exercise
// identical simulation -> rig -> vertex buffers without an Apple display.
let spatial = [
    "MetalStage", "SpatialData", "SpatialGeometry", "SpatialWorkbench", "SpatialCatalog", "SpatialAbilities", "LiveHeroMeshPresentation", "LiveMixedHeroFit",
    "LiveHammerMeshPresentation", "LiveSerpentMeshPresentation", "LiveWardenMeshPresentation",
    "LiveSluiceMeshPresentation", "LiveDockkeeperMeshPresentation", "LiveHiveMeshPresentation",
    "LiveReaperMeshPresentation", "LiveEnemyMeshPresentation", "ArachnaWalkArt", "HiveCoreArt",
    "AssemblyArt", "BattleScene", "WorkshopDuelArt", "BattleBossWreckPresentation",
    "WorldMachine", "WorldMachineNode", "BattleWorldPresentation", "BattleEffects", "BattleArmoryPresentation",
].map { $0 + ".swift" }
let iosFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("IskraIOS")
let appOnly = try FileManager.default.contentsOfDirectory(atPath: iosFolder.path).filter { !spatial.contains($0) }

let package = Package(
    name: "IskraCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "IskraCore", targets: ["IskraCore"])],
    targets: [
        .target(name: "IskraCore"),
        .target(name: "IskraSpatial", dependencies: ["IskraCore"], path: "IskraIOS", exclude: appOnly, sources: spatial),
        .testTarget(name: "IskraCoreTests", dependencies: ["IskraCore"]),
        .testTarget(name: "IskraSpatialTests", dependencies: ["IskraSpatial", "IskraCore"]),
    ]
)
