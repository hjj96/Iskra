import SpriteKit
import UIKit

/// The web shield pylon projects a rotating octahedron and a four-sided collar at the link's height.
@MainActor
final class HiveShieldNodeArt: SKNode {
    private typealias Point = SIMD3<Double>

    private enum Material {
        case hull, collar, signal
    }

    private struct Face {
        let vertices: [Int]
        let normal: Point
        let material: Material

        init(_ vertices: [Int], material: Material) {
            self.vertices = vertices
            self.material = material
            let a = HiveShieldNodeArt.vertices[vertices[0]]
            let b = HiveShieldNodeArt.vertices[vertices[1]] - a
            let c = HiveShieldNodeArt.vertices[vertices[2]] - a
            let cross = Point(b.y * c.z - b.z * c.y, b.z * c.x - b.x * c.z, b.x * c.y - b.y * c.x)
            normal = cross / sqrt(cross.x * cross.x + cross.y * cross.y + cross.z * cross.z)
        }
    }

    nonisolated private static let vertices: [Point] = {
        let hull: [Point] = [Point(9, 0, 0), Point(-9, 0, 0), Point(0, 9, 0), Point(0, -9, 0),
                             Point(0, 0, 13), Point(0, 0, -13)]
        let collar: [Point] = [-2.0, 2.0].flatMap { z in
            [Point(8.7, 0, z), Point(0, 8.7, z), Point(-8.7, 0, z), Point(0, -8.7, z)]
        }
        return hull + collar
    }()

    private static let faces: [Face] = {
        let hull = [[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]]
        let caps = [Face([9, 8, 7, 6], material: .collar), Face([10, 11, 12, 13], material: .collar)]
        let walls = (0..<4).map { side in
            let next = (side + 1) % 4
            return Face([6 + side, 6 + next, 10 + next, 10 + side], material: .signal)
        }
        return hull.map { Face($0, material: .hull) } + caps + walls
    }()

    private static let ringVertices = (0...28).map { step in
        let angle = Double(step) * 2 * .pi / 28
        return Point(13 * cos(angle), 13 * sin(angle), 0)
    }

    nonisolated private static let pitchSine = sin(0.42)
    nonisolated private static let pitchCosine = cos(0.42)
    private static let light = Point(-0.4205681507645118, -0.5507440069535274, 0.7209739727391631)
    private static let hullShades = shades(from: Point(58, 37, 49), to: Point(130, 85, 99))
    private static let collarShades = shades(from: Point(130, 113, 108), to: Point(215, 189, 153))
    private static let outline = UIColor.iskra(0xD2A3A0)
    private static let signal = UIColor.iskra(0x32636A)
    private static let cyan = UIColor.iskra(0x46E3FF)
    private static let glowTexture = SKTexture(imageNamed: "hive-core-soft-glow")
    private static let stroke: CGFloat = 1.2

    private let mesh = SKNode()
    private let faceNodes = faces.map { _ in SKShapeNode() }
    private let ring = SKShapeNode()
    private let glow = SKSpriteNode(texture: glowTexture, color: cyan, size: CGSize(width: 24, height: 24))
    private let flash = SKShapeNode()
    private var lastYaw: Double?

    override init() {
        super.init()
        name = "hive-shield-node-live"
        addChild(mesh)
        for (index, node) in faceNodes.enumerated() {
            node.name = "hive-shield-face-\(index)"
            node.lineJoin = .round
            node.lineWidth = Self.stroke
            node.strokeColor = Self.faces[index].material == .signal ? Self.signal : Self.outline
            mesh.addChild(node)
        }
        ring.name = "hive-shield-ring"
        ring.fillColor = .clear
        ring.strokeColor = Self.cyan
        ring.lineWidth = 1.1 * Self.stroke
        ring.blendMode = .add
        ring.alpha = 0.8
        mesh.addChild(ring)
        glow.name = "hive-shield-glow"
        glow.colorBlendFactor = 1
        glow.blendMode = .add
        glow.alpha = 0.7
        mesh.addChild(glow)
        flash.name = "hive-shield-hit"
        flash.blendMode = .add
        flash.fillColor = .white
        flash.strokeColor = .white
        flash.lineJoin = .round
        flash.lineWidth = Self.stroke * 1.6
        flash.alpha = 0.5
        flash.zPosition = 0.00005
        flash.isHidden = true
        mesh.addChild(flash)
    }

    required init?(coder: NSCoder) { nil }

    func apply(id: Int, radius: Double, time: Double, hitFlashRemaining: Double, reduceMotion: Bool) {
        let scale = CGFloat(radius / 16)
        let bob = CGFloat(reduceMotion ? 0 : 2 * sin(time * 3 + Double(id % 7)) * Self.pitchCosine)
        mesh.setScale(scale)
        mesh.position.y = bob
        let ornamentDepth: CGFloat = bob < 0 ? -0.00003 : 0.00003
        ring.zPosition = ornamentDepth
        glow.zPosition = ornamentDepth + 0.000001
        let shouldFlash = !reduceMotion && hitFlashRemaining > 0
        let beginsFlash = shouldFlash && flash.isHidden
        flash.isHidden = !shouldFlash

        let yaw = reduceMotion ? 0 : time * 1.5
        guard yaw != lastYaw || beginsFlash else { return }
        lastYaw = yaw
        draw(yaw: yaw, shouldFlash: shouldFlash)
    }

    private func draw(yaw: Double, shouldFlash: Bool) {
        let cosine = cos(yaw), sine = sin(yaw)
        func turn(_ point: Point) -> Point {
            Point(point.x * cosine - point.y * sine, point.x * sine + point.y * cosine, point.z)
        }
        let world = Self.vertices.map(turn)
        let projected = world.map(Self.project)
        let flashPath = shouldFlash ? CGMutablePath() : nil
        for (index, face) in Self.faces.enumerated() {
            let normal = turn(face.normal)
            let node = faceNodes[index]
            node.isHidden = Self.depth(normal) <= 0.0005
            guard !node.isHidden else { continue }
            let path = CGMutablePath()
            let first = projected[face.vertices[0]]
            path.move(to: first)
            var depth = Self.depth(world[face.vertices[0]])
            for vertex in face.vertices.dropFirst() {
                path.addLine(to: projected[vertex])
                depth += Self.depth(world[vertex])
            }
            path.closeSubpath()
            flashPath?.addPath(path)
            node.path = path
            node.zPosition = CGFloat(depth / Double(face.vertices.count) * 0.000001 + Double(index) * 0.000000001)
            node.fillColor = Self.fill(for: face.material, normal: normal)
        }
        flash.path = flashPath

        let loop = CGMutablePath()
        for (index, vertex) in Self.ringVertices.enumerated() {
            let point = Self.project(turn(vertex))
            if index == 0 { loop.move(to: point) } else { loop.addLine(to: point) }
        }
        ring.path = loop
    }

    nonisolated private static func project(_ point: Point) -> CGPoint {
        CGPoint(x: point.x, y: point.y * pitchSine + point.z * pitchCosine)
    }

    nonisolated private static func depth(_ point: Point) -> Double { -point.y * pitchCosine + point.z * pitchSine }

    private static func fill(for material: Material, normal: Point) -> UIColor {
        let brightness = min(1, max(0, normal.x * light.x + normal.y * light.y + normal.z * light.z))
        let step = Int(brightness * 15 + 0.5)
        switch material {
        case .hull: return hullShades[step]
        case .collar: return collarShades[step]
        case .signal: return signal
        }
    }

    private static func shades(from shadow: Point, to light: Point) -> [UIColor] {
        (0..<16).map { step in
            let ink = shadow + (light - shadow) * (0.15 + 0.85 * Double(step) / 15)
            return UIColor(red: floor(ink.x) / 255, green: floor(ink.y) / 255, blue: floor(ink.z) / 255, alpha: 0.97)
        }
    }
}
