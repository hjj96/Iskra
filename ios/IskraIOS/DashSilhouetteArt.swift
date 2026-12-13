import IskraCore
import SpriteKit

/// Captures a clean, ground-anchored silhouette of the equipped robot once per
/// trail. Every afterimage can tint the same alpha in a single additive draw.
@MainActor
final class DashSilhouetteArt {
    struct Snapshot {
        let texture: SKTexture
        let size: CGSize
        let anchorPoint: CGPoint
    }

    private static let stillSpider = SpiderGaitPose(travel: 0, weight: 0, lateral: 0, forward: 1)

    private let robot: RobotID
    private let assembly = SKNode()
    private let chassis: BattleChassisPresentation
    private let armory: BattleArmoryPresentation

    init(robot: RobotID, groundScale: CGFloat) {
        self.robot = robot
        chassis = BattleChassisPresentation(robot: robot, groundScale: groundScale)
        armory = BattleArmoryPresentation(robot: robot, groundScale: groundScale)
        assembly.addChild(chassis)
        assembly.addChild(armory)
    }

    func capture(in view: SKView, build: ChassisBuild?, loadout: RobotLoadout?, heading: Int,
                 legsHeading: Int?, headFacing: BattleChassisPresentation.HeadFacing?, legsAngle: Double? = nil,
                 overdriven: Bool, trianglesAway: [MountSlot: Set<Int>] = [:],
                 sawCradlesAway: Set<MountSlot> = [],
                 texture: (String) -> SKTexture?) -> Snapshot? {
        let build = build ?? ChassisBuild(robot: robot)
        let spider = build.hasBranch(.legs, .c)
        let expansion = overdriven ? BattleChassisPresentation.activeOverdriveExpansion(at: 0, reduceMotion: true) : nil
        guard let rig = chassis.renderRig(build, loadout: loadout, at: .zero, heading: heading, poseSuffixes: [],
                                          time: 0, airborne: 0, depth: 0, reduceMotion: true, legsHeading: legsHeading,
                                          headFacing: headFacing, overdriveExpansion: expansion,
                                          spiderMotion: spider ? Self.stillSpider : nil, spiderHeading: spider ? legsAngle : nil,
                                          texture: texture) else { return nil }

        let body = ArmoryArt.bodyKey(robot: robot, heading: heading)
        armory.renderLoadout(loadout, heroAt: rig.upperOrigin, bodyPose: body, heading: heading, time: 0,
                            depth: 0, reduceMotion: true, modelScale: rig.scale, seatOffsets: rig.offsets,
                            customArms: rig.customArms, customWeapons: rig.weapons, trianglesAway: trianglesAway,
                            sawCradlesAway: sawCradlesAway,
                            texture: texture)

        let bounds = assembly.calculateAccumulatedFrame()
        guard !bounds.isEmpty, !bounds.isInfinite else { return nil }
        // Keep the ground origin inside the image even for hovering chassis.
        let ground = CGRect(x: -1, y: -1, width: 2, height: 2)
        let crop = bounds.union(ground).insetBy(dx: -2, dy: -2).integral
        guard let image = view.texture(from: assembly, crop: crop) else { return nil }
        image.filteringMode = .linear
        return Snapshot(texture: image, size: crop.size,
                        anchorPoint: CGPoint(x: -crop.minX / crop.width, y: -crop.minY / crop.height))
    }
}
