import Foundation

/// The core plates and lens share the same rotating 3D assembly.
@MainActor
final class HiveCoreArt {
    let shape = SpatialMesh()
    private(set) var port: XYZ?
    private let ringColors: [LightInk]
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
        var world: [Point]
        var visible: [Bool]
        var rotatedNormals: [Point]

        init(_ part: Part, index: Int) {
            model = part
            assemblyIndex = index
            vertices = part.vertices.map(HiveCoreArt.point)
            normals = part.faces.map { HiveCoreArt.point($0.normal) }
            world = Array(repeating: .zero, count: vertices.count)
            visible = Array(repeating: false, count: normals.count)
            rotatedNormals = normals
        }
    }

    private static let source: Model? = {
        guard let data = SpatialData(name: "HiveCoreModel")?.data else { return nil }
        return try? JSONDecoder().decode(Model.self, from: data)
    }()
    private static let pitchSine = sin(0.42)
    private static let pitchCosine = cos(0.42)

    private let reactor: PartNodes
    private let plates: [PartNodes]
    private let eye: PartNodes
    private let lensFace: Int
    private let ringPoints: [Point]
    private let light: Point
    private let materialShades: [String: [LightInk]]
    private let outline: LightInk
    private let accentOutline: LightInk
    private let reactorTint: [Double]
    private var lastPose: Pose?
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
        ringColors = source.ringColors.map(Self.color)
        light = Self.point(source.light)
        materialShades = source.shades.mapValues { $0.map(Self.color) }
        outline = Self.color(source.outline)
        accentOutline = Self.color(source.accentOutline)
        reactorTint = source.reactorGlow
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
        shape.reset()
        port = nil
        lastPose = pose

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
        if !eyeAssembly.mutesDecals {
            let seatedLens = center + eyeTurn.turn(Point(0, eyeDistance + 3.55, 0)) * scale
            let lens = eyeAssembly.transform?.apply(seatedLens) ?? seatedLens
            let emission = SpatialAxes.point(lens)
            port = emission
            if !hidesLens {
                shape.beacon(emission, radius:Float(scale)*(pose.laser ? 5.2 : 3.2),color:ink(0xFFDE54,0.83))
            }
        }
        let ringCenter = if let animation { animation.freeDecal(at: center) } else { Optional(center) }
        guard let ringCenter else { return }
        shape.beacon(SpatialAxes.point(ringCenter),radius:Float(scale)*(9+Float(gap)*0.27),
                     color:Self.color(reactorTint).alpha(0.4))
        for (index,color) in ringColors.enumerated() {
            let i = Double(index)
            let turn = Rotation(z: yaw + pose.rotation * (0.5 + i * 0.3) + i * 2, x: 1.05 + i * 0.42)
            let size = (60 + i * 8) * scale
            let points = ringPoints.map { SpatialAxes.point(ringCenter + turn.turn($0 * size)) }
            for (p,q) in zip(points,points.dropFirst()) {
                shape.tube(p,q,max(0.35,Float(sourceStroke)*0.33),color.alpha(0.59),sides:4,pass:.light,caps:false)
            }
        }
    }

    @discardableResult
    private func draw(_ part: PartNodes, turn: Rotation, center: Point, scale: Double, inner: Double,
                      outer: Double? = nil, offset: Point = .zero, animation: LiveMeshPieceAnimation?,
                      signal: LightInk? = nil) -> LiveMeshPieceAnimation.Sample {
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
            return assembly
        }
        let origin = assembly.transform?.apply(.zero) ?? .zero
        for index in part.world.indices {
            let point = assembly.transform?.apply(part.world[index]) ?? part.world[index]
            part.world[index] = point
        }
        for index in part.normals.indices {
            let unassembled = turn.turn(part.normals[index])
            let normal = assembly.transform.map { $0.apply(unassembled) - origin } ?? unassembled
            part.rotatedNormals[index] = normal
            part.visible[index] = -normal.y * Self.pitchCosine + normal.z * Self.pitchSine > 0.0005
        }
        for (index, face) in part.model.faces.enumerated() {
            guard part.visible[index] else { continue }
            let opacity = Float(assembly.opacity)
            let normal = part.rotatedNormals[index]
            let brightness = Int((min(1, max(0, Self.dot(normal, light))) * 15 + 0.5).rounded(.down))
            let accent = face.tone == "a"
            let illuminated = normal.z > 0.35 ? signal : nil
            let shades = materialShades[face.tone] ?? materialShades["m"] ?? []
            let contour = illuminated ?? (accent ? accentOutline : outline)
            let color = (illuminated ?? (shades.indices.contains(brightness) ? shades[brightness] : ink(0x030611))).armour(opacity)
            let rim = contour.alpha(opacity)
            let width = Float(sourceStroke)*0.64
            func point(_ i:Int) -> XYZ { SpatialAxes.point(part.world[i]) }
            shape.polygon(face.indices.map(point),color,edge:face.edges == nil ? rim : nil,width:width)
            if let edges = face.edges {
                for edge in edges { shape.line(point(edge[0]),point(edge[1]),rim,width) }
                for edge in face.conditionalEdges ?? [] where !part.visible[edge[2]] {
                    shape.line(point(edge[0]),point(edge[1]),rim,width)
                }
            }
        }
        return assembly
    }

    private func exposedTint(_ exposure: Double) -> LightInk {
        let t = exposure * 0.68
        func mix(_ index: Int, to value: Double) -> CGFloat {
            CGFloat((reactorTint[index] + (value - reactorTint[index]) * t).rounded() / 255)
        }
        return LightInk(red: mix(0, to: 255), green: mix(1, to: 241), blue: mix(2, to: 200), alpha: 1)
    }

    nonisolated private static func dot(_ a: Point, _ b: Point) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    private static func point(_ values: [Double]) -> Point { Point(values[0], values[1], values[2]) }
    private static func color(_ values: [Double]) -> LightInk {
        LightInk(red: CGFloat(values[0] / 255), green: CGFloat(values[1] / 255), blue: CGFloat(values[2] / 255), alpha: CGFloat(values[3]))
    }
}
