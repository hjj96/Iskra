import SpriteKit
import UIKit

/// Projects the authored web mesh into the same ground-anchored front view as the actor atlas.
@MainActor
final class HiveCoreArt: SKNode {
    private typealias Point = SIMD3<Double>

    struct Transition: Equatable {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
        let seed: Int
    }

    private struct Model: Decodable {
        let reactor: Part
        let plates: [Part]
        let eye: Part
        let lensFace: Int
        let ringPoints: [[Double]]
        let light: [Double]
        let shades: [String: [[Double]]]
        let outline: [Double]
        let accentOutline: [Double]
        let reactorGlow: [Double]
        let ringColors: [[Double]]
    }

    private struct Part: Decodable {
        let vertices: [[Double]]
        let faces: [Face]
        let spread: Double
    }

    private struct Face: Decodable {
        let indices: [Int]
        let normal: [Double]
        let tone: String
        let edges: [[Int]]?
        let conditionalEdges: [[Int]]?
    }

    private struct Pose: Equatable {
        let radius: Double
        let time: Double
        let rotation: Double
        let phase: Int
        let gap: Double
        let exposure: Double
        let heading: Double
        let laser: Bool
        let transition: Transition?
        let reducedMotion: Bool
    }

    private struct Rotation {
        let cosineX: Double
        let sineX: Double
        let cosineZ: Double
        let sineZ: Double

        init(z: Double, x: Double = 0) {
            cosineX = cos(x)
            sineX = sin(x)
            cosineZ = cos(z)
            sineZ = sin(z)
        }

        func turn(_ p: Point) -> Point {
            let y = cosineX * p.y - sineX * p.z
            return Point(cosineZ * p.x - sineZ * y, sineZ * p.x + cosineZ * y, sineX * p.y + cosineX * p.z)
        }
    }

    @MainActor
    private final class PartNodes {
        let model: Part
        let assemblyIndex: Int
        let vertices: [Point]
        let normals: [Point]
        let fills: [SKShapeNode]
        let strokes: [SKShapeNode?]
        var world: [Point]
        var projected: [CGPoint]
        var visible: [Bool]
        var rotatedNormals: [Point]

        init(_ part: Part, index: Int) {
            model = part
            assemblyIndex = index
            vertices = part.vertices.map(HiveCoreArt.point)
            normals = part.faces.map { HiveCoreArt.point($0.normal) }
            fills = part.faces.map { _ in HiveCoreArt.shape() }
            strokes = part.faces.map { $0.edges == nil ? nil : HiveCoreArt.shape() }
            world = Array(repeating: .zero, count: vertices.count)
            projected = Array(repeating: .zero, count: vertices.count)
            visible = Array(repeating: false, count: normals.count)
            rotatedNormals = normals
            for (face, node) in fills.enumerated() {
                node.name = "hive-core-part-\(index)-face-\(face)"
            }
        }
    }

    private static let source: Model? = {
        guard let data = NSDataAsset(name: "HiveCoreModel")?.data else { return nil }
        return try? JSONDecoder().decode(Model.self, from: data)
    }()
    private static let glowTexture = SKTexture(imageNamed: "hive-core-soft-glow")
    private static let pitchSine = sin(0.42)
    private static let pitchCosine = cos(0.42)
    private static let depthScale = 0.000001

    private let reactor: PartNodes
    private let plates: [PartNodes]
    private let eye: PartNodes
    private let lensFace: Int
    private let ringShapes: [SKShapeNode]
    private let ringPoints: [Point]
    private let light: Point
    private let materialShades: [String: [UIColor]]
    private let outline: UIColor
    private let accentOutline: UIColor
    private let reactorTint: [Double]
    private let ambient: SKSpriteNode
    private let lensGlow: SKSpriteNode
    private let lensSpark: SKSpriteNode
    private var lastPose: Pose?
    private var lastPresentationTime = -Double.infinity
    private var sourceStroke: CGFloat = 2.1875

    static func make() -> HiveCoreArt? {
        guard let source else { return nil }
        return HiveCoreArt(source)
    }

    private init(_ source: Model) {
        reactor = PartNodes(source.reactor, index: 0)
        plates = source.plates.enumerated().map { PartNodes($0.element, index: $0.offset + 1) }
        eye = PartNodes(source.eye, index: source.plates.count + 1)
        lensFace = source.lensFace
        ringPoints = source.ringPoints.map(Self.point)
        ringShapes = source.ringColors.map { rgba in
            let node = Self.shape()
            node.strokeColor = Self.color(rgba)
            node.blendMode = .add
            node.alpha = 0.55
            return node
        }
        light = Self.point(source.light)
        materialShades = source.shades.mapValues { $0.map(Self.color) }
        outline = Self.color(source.outline)
        accentOutline = Self.color(source.accentOutline)
        reactorTint = source.reactorGlow
        ambient = Self.glow(Self.color(source.reactorGlow))
        lensGlow = Self.glow(.init(red: 1, green: 225.0 / 255, blue: 77.0 / 255, alpha: 1))
        lensSpark = Self.glow(.white)
        super.init()
        name = "hive-core-live"
        for part in [reactor] + plates + [eye] {
            for node in part.fills { addChild(node) }
            for case let node? in part.strokes { addChild(node) }
        }
        addChild(ambient)
        ambient.name = "hive-core-ambient"
        for (index, ring) in ringShapes.enumerated() {
            ring.name = "hive-core-ring-\(index)"
            addChild(ring)
        }
        lensGlow.name = "hive-core-lens-glow"
        addChild(lensGlow)
        addChild(lensSpark)
    }

    required init?(coder: NSCoder) { nil }

    func wreckPieces() -> [BossWreckPiece] {
        guard lastPose != nil, !isHidden, alpha > 0 else { return [] }
        return ([reactor] + plates + [eye]).compactMap { part in
            BossWreckPiece.capturing(fills: part.fills, strokes: part.strokes,
                                    origin: position, depth: zPosition, alpha: alpha)
        }
    }

    func apply(radius: Double, time: Double, rotation: Double, phase: Int, armorGap: Double, exposure: Double,
               heading: Double, laser: Bool, reduceMotion: Bool, transition: Transition? = nil) {
        let reducedHeading = (heading / (.pi / 4)).rounded() * (.pi / 4)
        let vent = min(1, max(0, exposure))
        let stillGap = phase == 1 ? 1.5 : phase == 2 ? 7.0 : 14.0
        let pose = Pose(radius: radius, time: reduceMotion ? 0 : time, rotation: reduceMotion ? 0 : rotation,
                        phase: phase, gap: reduceMotion ? stillGap + 13 * vent : armorGap,
                        exposure: vent, heading: reduceMotion ? reducedHeading : heading,
                        laser: laser, transition: reduceMotion ? nil : transition, reducedMotion: reduceMotion)
        guard pose != lastPose else { return }
        if let last = lastPose, time > lastPresentationTime, time - lastPresentationTime < 1.0 / 45,
           last.transition == nil, pose.transition == nil,
           last.phase == pose.phase, last.laser == pose.laser, last.radius == pose.radius,
           last.reducedMotion == pose.reducedMotion { return }
        lastPose = pose
        lastPresentationTime = time

        let scale = pose.radius / 56
        sourceStroke = CGFloat(2.1875 * scale)
        // The vertices below are in world points, as are the source's assembly offsets.
        let animation = pose.transition.map {
            LiveMeshPieceAnimation(kind: $0.kind, progress: $0.progress, seed: $0.seed, visualScale: 1)
        }
        let gap = pose.gap
        let center = Point(0, 0, (52 + sin(pose.time * 1.2) * 2.5) * scale)
        let yaw = pose.heading - .pi / 2
        let reactorTurn = Rotation(z: yaw + pose.rotation * 0.6)
        let reactorColor = pose.exposure > 0.15 ? exposedTint(pose.exposure) : nil
        draw(reactor, turn: reactorTurn, center: center, scale: scale, inner: 24 + pose.exposure * 4.5,
             animation: animation, signal: reactorColor)
        let armorTurn = Rotation(z: yaw + pose.rotation * 0.35, x: pose.rotation * 0.22)
        for plate in plates {
            draw(plate, turn: armorTurn, center: center, scale: scale, inner: 38 + gap, outer: 41.2 + gap, animation: animation)
        }

        let eyeDistance = 43 + gap
        let eyeTurn = Rotation(z: yaw)
        let eyeAssembly = draw(eye, turn: eyeTurn, center: center, scale: scale, inner: 1,
                               offset: Point(0, eyeDistance, 0), animation: animation)
        let hidesLens = eyeAssembly.mutesDecals || !eye.visible[lensFace]
        lensGlow.isHidden = hidesLens
        lensSpark.isHidden = hidesLens
        if !hidesLens {
            let seatedLens = center + eyeTurn.turn(Point(0, eyeDistance + 3.55, 0)) * scale
            let lens = eyeAssembly.transform?.apply(seatedLens) ?? seatedLens
            let lensDepth = eye.fills[lensFace].zPosition
            setGlow(lensGlow, at: lens, radius: (pose.laser ? 26 : 14) * scale, alpha: 0.9, depth: lensDepth + 0.00000003)
            setGlow(lensSpark, at: lens, radius: 4 * scale, alpha: 1, depth: lensDepth + 0.00000004)
        }

        let ringCenter = if let animation { animation.freeDecal(at: center) } else { Optional(center) }
        ambient.isHidden = ringCenter == nil
        for node in ringShapes { node.isHidden = ringCenter == nil }
        guard let ringCenter else { return }
        setGlow(ambient, at: ringCenter, radius: (46 + gap) * scale,
                alpha: 0.55 + sin(pose.time * 2) * 0.1, depth: 0.00022)
        for (index, node) in ringShapes.enumerated() {
            let i = Double(index)
            let turn = Rotation(z: yaw + pose.rotation * (0.5 + i * 0.3) + i * 2, x: 1.05 + i * 0.42)
            let size = (60 + i * 8) * scale
            let path = CGMutablePath()
            path.move(to: Self.project(ringCenter + turn.turn(ringPoints[0] * size)))
            for point in ringPoints.dropFirst() {
                path.addLine(to: Self.project(ringCenter + turn.turn(point * size)))
            }
            node.path = path
            node.lineWidth = sourceStroke * 1.3
            node.zPosition = 0.00024 + CGFloat(i * 0.000001)
        }
    }

    @discardableResult
    private func draw(_ part: PartNodes, turn: Rotation, center: Point, scale: Double, inner: Double,
                      outer: Double? = nil, offset: Point = .zero, animation: LiveMeshPieceAnimation?,
                      signal: UIColor? = nil) -> LiveMeshPieceAnimation.Sample {
        var centroid = Point.zero
        for index in part.vertices.indices {
            let radial = index >= 3 ? (outer ?? inner) : inner
            let point = center + turn.turn(part.vertices[index] * radial + offset) * scale
            part.world[index] = point
            centroid += point
        }
        centroid /= Double(part.vertices.count)
        let assembly = animation?.sample(index: part.assemblyIndex, count: plates.count + 2,
                                         center: centroid, reconfigureHash: part.model.spread) ?? .resting
        guard assembly.opacity > 0 else {
            for node in part.fills { node.isHidden = true }
            for case let node? in part.strokes { node.isHidden = true }
            return assembly
        }
        let origin = assembly.transform?.apply(.zero) ?? .zero
        for index in part.world.indices {
            let point = assembly.transform?.apply(part.world[index]) ?? part.world[index]
            part.world[index] = point
            part.projected[index] = Self.project(point)
        }
        for index in part.normals.indices {
            let unassembled = turn.turn(part.normals[index])
            let normal = assembly.transform.map { $0.apply(unassembled) - origin } ?? unassembled
            part.rotatedNormals[index] = normal
            part.visible[index] = -normal.y * Self.pitchCosine + normal.z * Self.pitchSine > 0.0005
        }
        for (index, face) in part.model.faces.enumerated() {
            let node = part.fills[index]
            let stroke = part.strokes[index]
            node.isHidden = !part.visible[index]
            stroke?.isHidden = node.isHidden
            guard !node.isHidden else { continue }
            let opacity = CGFloat(assembly.opacity)
            if node.alpha != opacity { node.alpha = opacity }
            if let stroke, stroke.alpha != opacity { stroke.alpha = opacity }
            let normal = part.rotatedNormals[index]
            let brightness = Int((min(1, max(0, Self.dot(normal, light))) * 15 + 0.5).rounded(.down))
            let accent = face.tone == "a"
            let illuminated = normal.z > 0.35 ? signal : nil
            let shades = materialShades[face.tone] ?? materialShades["m"] ?? []
            let contour = illuminated ?? (accent ? accentOutline : outline)
            node.fillColor = illuminated ?? (shades.indices.contains(brightness) ? shades[brightness] : UIColor.black)
            node.strokeColor = stroke == nil ? contour : .clear
            node.lineWidth = sourceStroke

            let shape = CGMutablePath()
            shape.move(to: part.projected[face.indices[0]])
            for vertex in face.indices.dropFirst() { shape.addLine(to: part.projected[vertex]) }
            shape.closeSubpath()
            node.path = shape
            var depth = 0.0
            for vertex in face.indices {
                let point = part.world[vertex]
                depth += -point.y * Self.pitchCosine + point.z * Self.pitchSine
            }
            node.zPosition = CGFloat(depth / Double(face.indices.count) * Self.depthScale)
            if let stroke, let edges = face.edges {
                let lines = CGMutablePath()
                for edge in edges { addEdge(edge, in: part, to: lines) }
                for edge in face.conditionalEdges ?? [] where !part.visible[edge[2]] {
                    addEdge(edge, in: part, to: lines)
                }
                stroke.path = lines
                stroke.strokeColor = contour
                stroke.lineWidth = sourceStroke
                stroke.zPosition = node.zPosition + 0.000000001
            }
        }
        return assembly
    }

    private func addEdge(_ edge: [Int], in part: PartNodes, to path: CGMutablePath) {
        path.move(to: part.projected[edge[0]])
        path.addLine(to: part.projected[edge[1]])
    }

    private func setGlow(_ sprite: SKSpriteNode, at point: Point, radius: Double, alpha: Double, depth: CGFloat) {
        sprite.position = Self.project(point)
        sprite.size = CGSize(width: 2 * radius, height: 2 * radius)
        sprite.alpha = CGFloat(alpha)
        sprite.zPosition = depth
    }

    private func exposedTint(_ exposure: Double) -> UIColor {
        let t = exposure * 0.68
        func mix(_ index: Int, to value: Double) -> CGFloat {
            CGFloat((reactorTint[index] + (value - reactorTint[index]) * t).rounded() / 255)
        }
        return UIColor(red: mix(0, to: 255), green: mix(1, to: 241), blue: mix(2, to: 200), alpha: 1)
    }

    private static func shape() -> SKShapeNode {
        let node = SKShapeNode()
        node.fillColor = .clear
        node.lineJoin = .round
        node.lineCap = .round
        return node
    }

    private static func glow(_ color: UIColor) -> SKSpriteNode {
        let node = SKSpriteNode(texture: glowTexture, color: color, size: .zero)
        node.colorBlendFactor = 1
        node.blendMode = .add
        return node
    }

    nonisolated private static func dot(_ a: Point, _ b: Point) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    private static func project(_ p: Point) -> CGPoint { CGPoint(x: p.x, y: p.y * pitchSine + p.z * pitchCosine) }
    private static func point(_ values: [Double]) -> Point { Point(values[0], values[1], values[2]) }
    private static func color(_ values: [Double]) -> UIColor {
        UIColor(red: CGFloat(values[0] / 255), green: CGFloat(values[1] / 255), blue: CGFloat(values[2] / 255), alpha: CGFloat(values[3]))
    }
}
