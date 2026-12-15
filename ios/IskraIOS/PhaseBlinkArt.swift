import Foundation
import IskraCore
import SpriteKit
import UIKit

/// The live rig and all of its fitted hardware use the same transform for
/// their host module. Gameplay emitters stay at their regular, seated poses.
@MainActor
final class PhaseBlinkArt: SKNode {
    struct GroupTransform {
        private let displacement: CGPoint
        private let screenX: CGPoint
        private let screenY: CGPoint
        private let depthX: CGFloat
        private let depthY: CGFloat
        private let depthScale: CGFloat
        let depthTranslation: CGFloat
        let outerRotation: CGFloat
        let innerRotation: CGFloat
        let stretch: CGSize

        init(sample: PhaseBlinkGroupPose, groundShift: CGPoint, artScale: CGFloat) {
            self.init(groundShift: groundShift, lift: sample.lift,
                      axis: SIMD3(sample.axisX, sample.axisY, sample.axisZ), angle: sample.angle, artScale: artScale)
        }

        init(groundShift: CGPoint, lift: Double, axis: SIMD3<Double>, angle: Double,
             artScale: CGFloat, modelScale: CGFloat = 1) {
            let sine = sin(0.42), cosine = cos(0.42)
            let right = SIMD3(1.0, 0, 0)
            let up = SIMD3(0, sine, cosine)
            let towardCamera = SIMD3(0, -cosine, sine)
            let length = sqrt(Self.dot(axis, axis))
            let unit = length > 0 ? axis / length : right
            let turnCos = cos(angle), turnSin = sin(angle)

            func rotate(_ vector: SIMD3<Double>) -> SIMD3<Double> {
                let perpendicular = SIMD3(unit.y * vector.z - unit.z * vector.y,
                                          unit.z * vector.x - unit.x * vector.z,
                                          unit.x * vector.y - unit.y * vector.x)
                return vector * turnCos + perpendicular * turnSin + unit * Self.dot(unit, vector) * (1 - turnCos)
            }

            let turnedRight = rotate(right), turnedUp = rotate(up)
            screenX = CGPoint(x: CGFloat(turnedRight.x) * modelScale, y: CGFloat(Self.dot(up, turnedRight)) * modelScale)
            screenY = CGPoint(x: CGFloat(turnedUp.x) * modelScale, y: CGFloat(Self.dot(up, turnedUp)) * modelScale)
            depthX = CGFloat(Self.dot(towardCamera, turnedRight)) * modelScale
            depthY = CGFloat(Self.dot(towardCamera, turnedUp)) * modelScale
            displacement = CGPoint(x: groundShift.x, y: groundShift.y + CGFloat(lift * cosine) * artScale)
            // Chassis texture metadata uses 0.002 of SpriteKit depth per model unit.
            depthScale = 0.002 / artScale
            depthTranslation = -groundShift.y * CGFloat(cosine / sine) * depthScale + CGFloat(lift * sine) * 0.002

            // Diagonalize AᵀA to express the screen matrix as two rotations and a signed scale.
            // The second scale can turn negative as the painted plane rotates past edge-on.
            let rightLength = screenX.x * screenX.x + screenX.y * screenX.y
            let upLength = screenY.x * screenY.x + screenY.y * screenY.y
            let coupling = screenX.x * screenY.x + screenX.y * screenY.y
            let bevel = atan2(2 * coupling, rightLength - upLength) / 2
            let majorX = screenX.x * cos(bevel) + screenY.x * sin(bevel)
            let majorY = screenX.y * cos(bevel) + screenY.y * sin(bevel)
            let major = hypot(majorX, majorY)
            let determinant = screenX.x * screenY.y - screenX.y * screenY.x
            innerRotation = -bevel
            outerRotation = atan2(majorY, majorX)
            stretch = CGSize(width: major, height: determinant / max(major, .ulpOfOne))
        }

        private static func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
            a.x * b.x + a.y * b.y + a.z * b.z
        }

        func point(_ point: CGPoint, around pivot: CGPoint) -> CGPoint {
            let x = point.x - pivot.x
            let y = point.y - pivot.y
            return CGPoint(x: pivot.x + x * screenX.x + y * screenY.x + displacement.x,
                           y: pivot.y + x * screenX.y + y * screenY.y + displacement.y)
        }

        func depthCorrection(at point: CGPoint, around pivot: CGPoint) -> CGFloat {
            ((point.x - pivot.x) * depthX + (point.y - pivot.y) * depthY) * depthScale
        }
    }

    @MainActor
    final class Layer {
        let root = SKNode()
        let content = SKNode()

        init() { root.addChild(content) }

        func apply(_ transform: GroupTransform, around pivot: CGPoint) {
            root.position = transform.point(.zero, around: pivot)
            root.zPosition = transform.depthTranslation
            root.zRotation = transform.outerRotation
            root.xScale = transform.stretch.width
            root.yScale = transform.stretch.height
            content.zRotation = transform.innerRotation
        }

        func reset() {
            root.position = .zero
            root.zPosition = 0
            root.zRotation = 0
            root.setScale(1)
            content.zRotation = 0
        }
    }

    struct Pose {
        let transforms: [PhaseBlinkGroup: GroupTransform]
    }

    private let groundScale: CGFloat
    private let halo = SKShapeNode()
    private let sheath = SKShapeNode()
    private let keyline = SKShapeNode()

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
        halo.strokeColor = UIColor.iskra(0x46E3FF).withAlphaComponent(0.11)
        halo.lineWidth = 5.6
        halo.zPosition = -0.001
        sheath.strokeColor = UIColor.iskra(0x46E3FF).withAlphaComponent(0.28)
        sheath.lineWidth = 2.4
        keyline.strokeColor = UIColor.iskra(0xEAF6FF).withAlphaComponent(0.55)
        keyline.lineWidth = 0.8
        keyline.zPosition = 0.001
        for node in [halo, sheath, keyline] {
            node.lineCap = .round
            node.lineJoin = .round
            node.blendMode = .add
            addChild(node)
        }
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func render(split: PhaseBlinkSplit?, elapsed: Double, heroAt: CGPoint, robot: RobotID,
                formScale: Double, sockets: [String: CGPoint]) -> Pose? {
        guard let split, split.origin != split.destination else {
            isHidden = true
            return nil
        }
        let path = CGMutablePath()
        var hasTrails = false
        var transforms: [PhaseBlinkGroup: GroupTransform] = [:]
        let artScale = CGFloat(ChassisGait.projectedHeight(1, robot: robot, formScale: formScale) / cos(0.42))
        for group in PhaseBlinkGroup.allCases {
            let sample = split.pose(for: group, elapsed: elapsed)
            let center = project(sample.position)
            if !split.isThrust {
                transforms[group] = GroupTransform(sample: sample,
                                                   groundShift: CGPoint(x: center.x - heroAt.x, y: center.y - heroAt.y),
                                                   artScale: artScale)
            }
            if sample.progress > 0.02, sample.progress < 0.99 {
                hasTrails = true
                // Keep the ribbon on its physical module even when a queued
                // live paint is still presenting the previous frame.
                let anchor = split.isThrust ? (socket(for: group, in: sockets) ?? center) : center
                path.move(to: anchor)
                for step in 1...8 {
                    let progress = max(0, sample.progress - Double(step) * 0.04)
                    let point = project(split.position(for: group, progress: progress))
                    path.addLine(to: CGPoint(x: point.x + anchor.x - center.x, y: point.y + anchor.y - center.y))
                }
            }
        }
        halo.isHidden = !split.isThrust
        if split.isThrust { halo.path = path }
        sheath.path = path
        keyline.path = path
        isHidden = !hasTrails
        // The ordinary dash keeps physical drive mounts and the nanite
        // swarm on their sockets. A phase blink hides them until arrival.
        return split.isThrust ? nil : Pose(transforms: transforms)
    }

    private func socket(for group: PhaseBlinkGroup, in sockets: [String: CGPoint]) -> CGPoint? {
        switch group {
        case .legs: sockets["part_legs"]
        case .back: sockets["part_back"]
        case .core: sockets["part_core"]
        case .leftArm: sockets["socket_armL"] ?? sockets["jL"]
        case .rightArm: sockets["socket_armR"] ?? sockets["jR"]
        case .head: sockets["part_head"]
        }
    }

    private func project(_ position: Vector2) -> CGPoint {
        CGPoint(x: CGFloat(position.x), y: CGFloat(position.y) * groundScale)
    }
}

extension PhaseBlinkGroup {
    init?(chassisLayer: String) {
        switch chassisLayer {
        case "legs": self = .legs
        case "back", "railCarrier": self = .back
        case "core", "form", "launcherSaddle": self = .core
        case "armL": self = .leftArm
        case "armR": self = .rightArm
        case "head", "neck": self = .head
        default: return nil
        }
    }

    init(mount: MountSlot) {
        switch mount {
        case .armL: self = .leftArm
        case .armR: self = .rightArm
        case .shL, .shR, .chest: self = .core
        case .back: self = .back
        }
    }
}
