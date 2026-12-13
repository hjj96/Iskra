import IskraCore
import SpriteKit
import UIKit

/// Shares the same five articulated plates between the battle and workshop rigs.
@MainActor
final class SerpentineChassisArt: SKNode {
    static let waistHeight = 15.15

    @MainActor private struct Plate {
        let hinge = SKShapeNode()
        let side = SKShapeNode()
        let armor = SKShapeNode()
        let panel = SKShapeNode()
    }

    private struct Pose: Equatable {
        let rank: Int
        let joints: [Vector2]
        let scale: Double
        let groundScale: CGFloat
        let lift: Double
        let finish: String
    }

    private let collar = SKShapeNode()
    private let collarFace = SKShapeNode()
    private let spine = SKShapeNode()
    private let tipLight = SKShapeNode()
    private let plates = (0..<SerpentineTail.linkCount).map { _ in Plate() }
    private var rendered: Pose?

    override init() {
        super.init()
        spine.lineCap = .round
        spine.lineJoin = .round
        addChild(spine)
        for plate in plates {
            addChild(plate.hinge)
            addChild(plate.side)
            addChild(plate.armor)
            addChild(plate.panel)
        }
        addChild(collar)
        addChild(collarFace)
        addChild(tipLight)
    }

    required init?(coder: NSCoder) { nil }

    static func scale(robot: RobotID, formScale: Double) -> Double {
        1.12 * 1.22 * robot.prototype.buildScale * formScale
    }

    func apply(module: ChassisModule, joints: [Vector2], modelScale: Double, groundScale: CGFloat, lift: Double) {
        let pose = Pose(rank: module.rank, joints: joints, scale: modelScale, groundScale: groundScale,
                        lift: lift, finish: module.finish?.colorHex ?? "#76a845")
        guard rendered != pose, joints.count == plates.count + 1 else { return }
        rendered = pose

        let scale = CGFloat(modelScale)
        let heights = [9.6, 4.45, 3.8, 3.55, 3.5, 4.05]
        let baseWidth: CGFloat = module.rank >= 4 ? 7.8 : 6.5
        let paint = Self.color(pose.finish)
        let outline = UIColor(red: 0.065, green: 0.075, blue: 0.095, alpha: 1)
        let edge = UIColor(red: 0.38, green: 0.45, blue: 0.49, alpha: 1)
        let shadow = UIColor(red: 0.135, green: 0.165, blue: 0.19, alpha: 1)
        let points = zip(joints, heights).map { joint, height in
            CGPoint(x: joint.x, y: CGFloat(joint.y) * groundScale + CGFloat((height + lift) * modelScale * cos(0.42)))
        }
        // The narrow alloy spine remains visible between the overlapping armor plates.
        let backbone = CGMutablePath()
        backbone.move(to: points[0])
        for point in points.dropFirst() { backbone.addLine(to: point) }
        assign(spine, backbone, fill: .clear, stroke: .iskra(0x788D99), width: 1.65 * scale, depth: 0.0007)
        for (index, plate) in plates.enumerated() {
            let start = points[index], end = points[index + 1]
            let dx = end.x - start.x, dy = end.y - start.y
            let length = max(0.01, hypot(dx, dy))
            let nx = -dy / length, ny = dx / length
            let hasFin = index == plates.count - 1 && module.rank == 5
            let broad = baseWidth * scale * (1 - 0.117 * CGFloat(index)) * (hasFin ? 1.43 : 1) / 2
            let endWidth: CGFloat = hasFin ? 0.24 : 0.53
            func point(_ progress: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x: start.x + dx * progress + nx * broad * side,
                        y: start.y + dy * progress + ny * broad * side)
            }
            let tip: CGFloat = hasFin ? 1.04 : 0.94
            let armor = [point(0.06, -0.64), point(0.31, -1), point(0.77, -0.89), point(tip, -endWidth),
                         point(tip, endWidth), point(0.77, 0.89), point(0.31, 1), point(0.06, 0.64)]
            let depth = CGFloat(plates.count - index) * 0.001
            let drop = 1.6 * scale
            assign(plate.side, Self.polygon(armor.map { CGPoint(x: $0.x, y: $0.y - drop) }),
                   fill: shadow, stroke: outline, width: 0.85 * scale, depth: depth)
            assign(plate.armor, Self.polygon(armor), fill: UIColor(red: 0.25, green: 0.30, blue: 0.33, alpha: 1),
                   stroke: edge, width: 0.52 * scale, depth: depth + 0.0002)
            let radius = broad * 0.59
            let hinge = CGRect(x: start.x - radius, y: start.y - radius * 0.69, width: radius * 2, height: radius * 1.38)
            assign(plate.hinge, CGPath(ellipseIn: hinge, transform: nil), fill: outline,
                   stroke: edge, width: 0.55 * scale, depth: depth - 0.0001)
            plate.panel.isHidden = index >= module.rank - 2 && !hasFin
            if !plate.panel.isHidden {
                let panel = [point(0.22, -0.53), point(0.41, -0.72), point(0.76, -0.57),
                             point(0.76, 0.57), point(0.41, 0.72), point(0.22, 0.53)]
                assign(plate.panel, Self.polygon(panel), fill: paint, stroke: outline,
                       width: 0.36 * scale, depth: depth + 0.0004)
            }
        }

        let pin = points[0]
        let collarTop = CGFloat((Self.waistHeight - heights[0]) * cos(0.42))
        let lugs: [(CGFloat, CGFloat)] = [(-5.1, collarTop - 1.4), (-4.2, collarTop + 0.6), (4.2, collarTop + 0.6),
                                          (5.1, collarTop - 1.4), (3.4, -1.65), (-3.4, -1.65)]
        let collarCorners = lugs.map { x, y in
            CGPoint(x: pin.x + x * scale, y: pin.y + y * scale)
        }
        assign(collar, Self.polygon(collarCorners), fill: shadow, stroke: edge, width: 0.75 * scale, depth: 0.007)
        let band = CGRect(x: pin.x - 3.35 * scale, y: pin.y + 0.5 * scale, width: 6.7 * scale, height: 1.15 * scale)
        assign(collarFace, CGPath(rect: band, transform: nil), fill: paint, stroke: outline, width: 0.25 * scale, depth: 0.0072)
        let tip = points[SerpentineTail.linkCount]
        let tipEdge = points[SerpentineTail.linkCount - 1]
        let light = CGRect(x: tip.x + (tipEdge.x - tip.x) * 0.20 - scale,
                           y: tip.y + (tipEdge.y - tip.y) * 0.20 - scale * 0.62,
                           width: 2 * scale, height: 1.24 * scale)
        assign(tipLight, CGPath(ellipseIn: light, transform: nil), fill: paint, stroke: outline, width: 0.3 * scale, depth: 0.0015)
    }

    private func assign(_ node: SKShapeNode, _ path: CGPath, fill: UIColor, stroke: UIColor, width: CGFloat, depth: CGFloat) {
        node.path = path
        node.fillColor = fill
        node.strokeColor = stroke
        node.lineWidth = width
        node.zPosition = depth
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    private static func color(_ hex: String) -> UIColor {
        let rgb = UInt32(hex.dropFirst(), radix: 16) ?? 0x76a845
        return UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}
