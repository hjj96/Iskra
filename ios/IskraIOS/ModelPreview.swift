import IskraCore
import SwiftUI
import UIKit

/// A HUD slot is a small depth-tested viewport. Static icons submit once
/// on appearance / resize. Only a selected object runs its short reveal.
@MainActor
struct ModelPreview: UIViewRepresentable {
    let volume: SpatialModel
    var reveals = false
    var turn: Double?

    func unveiling(_ active: Bool = true) -> Self {
        Self(volume: volume, reveals: active, turn: turn)
    }

    func rotated(_ angle: Double) -> Self {
        Self(volume: volume, reveals: reveals, turn: angle)
    }

    func makeUIView(context: Context) -> StageViewport { StageViewport() }

    func updateUIView(_ uiView: StageViewport, context: Context) {
        uiView.display(volume, animated: reveals, turn: turn)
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

    func releaseUnusedParts() {
        cache.removeAllObjects()
        LiveHeroMeshPresentation.releaseUnusedParts()
    }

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

    private func volume(_ id: String, animated: SpatialModel.Motion? = nil, build: () -> SpatialMesh?) -> ModelPreview? {
        let key = id as NSString
        if let model = cache.object(forKey: key) { return ModelPreview(volume: model) }
        guard let mesh = build(), let model = SpatialModel(mesh, motion: animated) else { return nil }
        cache.setObject(model, forKey: key, cost: model.memoryCost)
        return ModelPreview(volume: model)
    }

    private func moving(_ id: String, _ build: @escaping SpatialModel.Motion) -> ModelPreview? {
        volume(id, animated: build) { build(.rest) }
    }

    func symbol(_ name: String) -> ModelPreview? {
        moving(name) { SpatialCatalog.symbol(name, reveal: $0) }
    }
    func ability(id: String) -> ModelPreview {
        guard let entry = AbilityIndexCatalog.entries.first(where: { $0.id == id }) else { return blueprint }
        return ability(entry)
    }
    func ability(_ entry: AbilityIndexEntry) -> ModelPreview {
        moving("ability_" + entry.id) { SpatialCatalog.ability(entry, reveal: $0) } ?? blueprint
    }
    func part(_ name: String, heading: Int) -> ModelPreview? {
        moving("part_\(name)_\(heading)") {
            ChassisArt.portraitFrame(donor: name, heading: heading, reveal: $0)?.volume
        }
    }
    func upgrade(_ type: SpatialUpgrade) -> ModelPreview {
        volume("passive_" + type.rawValue) { type.build() } ?? blueprint
    }
    func pickup(_ item: FieldLootFigure) -> ModelPreview {
        volume("pickup_\(item.rawValue)") { SpatialCatalog.pickup(item) } ?? blueprint
    }
    func robot(_ id: RobotID) -> ModelPreview? {
        moving("robot_\(id.rawValue)") { SpatialCatalog.hero(id, reveal: $0) }
    }
    func assembly(_ key: String, robot: RobotID, build: ChassisBuild, gear: RobotLoadout) -> ModelPreview? {
        moving("assembly_" + key) { SpatialCatalog.hero(robot, build: build, loadout: gear, reveal: $0) }
    }
    private func signature(_ fit: LiveMixedHeroFit) -> String {
        let parts = fit.replacements.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "|")
        return "\(fit.baseModel)_\(fit.scale)_\(fit.restLift)_\(fit.retrofit?.rawValue ?? "-")_\(parts)"
    }
    func current(robot: RobotID, chassis: ChassisBuild, gear: RobotLoadout) -> ModelPreview {
        guard let fit = LiveMixedHeroFit.match(robot: robot, chassis: chassis, loadout: gear) else { return blueprint }
        return assembly("run_" + signature(fit), robot: robot, build: chassis, gear: gear) ?? blueprint
    }
    func drive(_ unit: LiveMixedHeroFit.Retrofit, robot: RobotID, chassis: ChassisBuild?, gear: RobotLoadout?) -> ModelPreview {
        let base = chassis ?? ChassisBuild(robot: robot)
        if let fit = LiveMixedHeroFit.match(robot: robot, chassis: unit.applied(to: base), loadout: gear) {
            let key = "trophy_" + signature(fit)
            if let item = moving(key, { SpatialCatalog.drive(fit, reveal: $0) }) { return item }
        }
        return .mark("module-icon-" + unit.part.rawValue)
    }

    func enemy(_ id: EnemyKind) -> ModelPreview {
        volume("enemy_\(id.rawValue)") { SpatialCatalog.enemy(id) } ?? blueprint
    }
    func boss(_ id: BossID, sector: String) -> ModelPreview {
        moving("boss_\(id.rawValue)_\(sector)") { SpatialCatalog.boss(id, sector: sector, reveal: $0) } ?? blueprint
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
