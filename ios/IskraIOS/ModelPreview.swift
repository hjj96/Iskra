import IskraCore
import SwiftUI
import UIKit

/// A HUD slot is a small depth-tested viewport. Static icons submit once
/// on appearance / resize. Only a selected object runs its short reveal.
@MainActor
struct ModelPreview: UIViewRepresentable {
    let volume: SpatialModel
    var reveals = false

    func unveiling(_ active: Bool = true) -> Self {
        Self(volume: volume, reveals: active)
    }

    func makeUIView(context: Context) -> StageViewport { StageViewport() }

    func updateUIView(_ uiView: StageViewport, context: Context) {
        uiView.display(volume, animated: reveals)
    }

    static func dismantleUIView(_ uiView: StageViewport, coordinator: ()) { uiView.close() }

    static func mark(_ name: String) -> Self {
        ModelLibrary.shared.symbol(name) ?? ModelLibrary.shared.blueprint
    }
}

/// Keep reusable CPU vertex data. A change of rank, skin, model, or
/// equipment selects another volume without forcing a GPU readback.
@MainActor
final class ModelLibrary {
    static let shared = ModelLibrary()
    private let cache = NSCache<NSString, SpatialModel>()
    let blueprint = ModelPreview(volume: SpatialModel(SpatialModel.blueprint())!)

    private init() {
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 98
    }

    static func frame(_ model: SpatialMesh, bounds: CGRect, canvas: CGSize, zoom: CGFloat) -> SpatialFrame {
        let scene = SpatialFrame()
        let unit = max(0.001, zoom)
        let size = CGSize(width: max(1, canvas.width) / unit, height: max(1, canvas.height) / unit)
        scene.begin(focus: CGPoint(x: bounds.midX, y: bounds.midY), span: size, transparent: true)
        scene.mesh.merge(model, at: .zero)
        scene.glow = 0.37
        return scene
    }

    private func volume(_ id: String, build: () -> SpatialMesh?) -> ModelPreview? {
        let key = id as NSString
        if let model = cache.object(forKey: key) { return ModelPreview(volume: model) }
        guard let mesh = build(), let model = SpatialModel(mesh) else { return nil }
        cache.setObject(model, forKey: key, cost: model.memoryCost)
        return ModelPreview(volume: model)
    }

    func symbol(_ name: String) -> ModelPreview? {
        volume(name) { SpatialCatalog.symbol(name) }
    }
    func part(_ name: String, heading: Int) -> ModelPreview? {
        volume("part_\(name)_\(heading)") { ChassisArt.portraitFrame(donor: name, heading: heading)?.volume }
    }
    func upgrade(_ type: SpatialUpgrade) -> ModelPreview {
        volume("passive_" + type.rawValue) { type.build() } ?? blueprint
    }
    func pickup(_ item: FieldLootFigure) -> ModelPreview {
        volume("pickup_\(item.rawValue)") { SpatialCatalog.pickup(item) } ?? blueprint
    }
    func robot(_ id: RobotID) -> ModelPreview? {
        volume("robot_\(id.rawValue)") { SpatialCatalog.hero(id) }
    }
    func assembly(_ key: String, robot: RobotID, build: ChassisBuild, gear: RobotLoadout) -> ModelPreview? {
        volume("assembly_" + key) { SpatialCatalog.hero(robot, build: build, loadout: gear) }
    }
    func enemy(_ id: EnemyKind) -> ModelPreview {
        volume("enemy_\(id.rawValue)") { SpatialCatalog.enemy(id) } ?? blueprint
    }
    func boss(_ id: BossID, sector: String) -> ModelPreview {
        volume("boss_\(id.rawValue)_\(sector)") { SpatialCatalog.boss(id, sector: sector) } ?? blueprint
    }
    func landmark(_ sector: MapID) -> ModelPreview? {
        volume("landmark_\(sector.rawValue)") { SpatialCatalog.landmark(sector) }
    }
    func apparatus(_ sector: SupplementalSectorID) -> ModelPreview {
        volume("apparatus_\(sector.rawValue)") {
            SpatialCatalog.machine(sector == .foundry ? .induction : .shutter(width:16,depth:9))
        } ?? blueprint
    }
}
