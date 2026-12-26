import Foundation

/// Draws the authored Arachna body and rigid leg links throughout the encounter.
@MainActor
final class ArachnaWalkArt {
    let shape = SpatialMesh()
    private typealias Point = SIMD3<Double>

    struct CombatPose: Equatable {
        var brace: Double? = nil
        var exposure = 0.0
        var projectedLift: CGFloat = 0
        var releasingEggs = false
    }

    private struct Model: Decodable {
        let nominalRadius: Double
        let magnification: Double
        let pitch: Double
        let light: [Double]
        let thigh: Piece
        let shin: Piece
        let bodies: [String: Piece]
        let palettes: [String: Palette]
        let glows: [Glow]
        let combat: [String: CombatSkin]?
        let projectionCenter: Double?
        let lifecycle: LifecycleData?
    }

    private struct LifecycleData: Decodable {
        struct Piece: Decodable {
            let center: [Double]
            let reconfigureHash: Double
            let vertexStart: Int?
            let vertexCount: Int?
            let faceStart: Int?
            let faceCount: Int?
        }

        let legs: [Piece]
        let bodies: [String: [Piece]]
        let collarHosts: [String: Int]?
    }

    private struct LifecycleRig {
        let centers: [Point]
        let hashes: [Double]
        let vertexOwners: [Int]
        let faceOwners: [Int]
        let collarHost: Int?

        init?(data: LifecycleData, skin: String, body: Piece) {
            guard data.legs.count == 16, let shell = data.bodies[skin], !shell.isEmpty else { return nil }
            let pieces = data.legs + shell
            guard pieces.allSatisfy({ $0.center.count == 3 && $0.center.allSatisfy(\.isFinite) && $0.reconfigureHash.isFinite }) else {
                return nil
            }
            var vertices: [Int] = [], faces: [Int] = []
            for (index, piece) in shell.enumerated() {
                guard let vertexCount = piece.vertexCount, vertexCount > 0,
                      let faceCount = piece.faceCount, faceCount > 0,
                      piece.vertexStart == vertices.count, vertexCount <= body.vertices.count - vertices.count,
                      piece.faceStart == faces.count, faceCount <= body.faces.count - faces.count else { return nil }
                let owner = data.legs.count + index
                vertices.append(contentsOf: repeatElement(owner, count: vertexCount))
                faces.append(contentsOf: repeatElement(owner, count: faceCount))
            }
            guard vertices.count == body.vertices.count, faces.count == body.faces.count else { return nil }
            centers = pieces.map { Point($0.center[0], $0.center[1], $0.center[2]) }
            hashes = pieces.map(\.reconfigureHash)
            vertexOwners = vertices
            faceOwners = faces
            collarHost = data.collarHosts?[skin].flatMap { pieces.indices.contains($0) ? $0 : nil }
        }
    }

    private struct LifecyclePose: Equatable {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
        let seed: Int
    }

    private enum PieceSamples {
        case rigid(LiveMeshPieceAnimation.Sample)
        case shell([LiveMeshPieceAnimation.Sample], vertices: [Int], faces: [Int])

        func move(_ point: Point, vertex: Int) -> Point {
            let transform = switch self {
            case .rigid(let sample): sample.transform
            case .shell(let parts, let vertices, _): parts[vertices[vertex]].transform
            }
            return transform?.apply(point) ?? point
        }

        func opacity(face: Int) -> Double {
            switch self {
            case .rigid(let sample): sample.opacity
            case .shell(let parts, _, let faces): parts[faces[face]].opacity
            }
        }
    }

    private struct CombatSkin: Decodable {
        struct Slide: Decodable {
            let vertices: [Int]
            let delta: [Double]
        }

        struct Shutter: Decodable {
            let vertices: [Int]
            let pivot: [Double]
            let delta: [Double]
            let rotationY: Double
        }

        let slides: [Slide]
        let shutters: [Shutter]
        let reactorFace: Int

        func matches(_ piece: Piece) -> Bool {
            func validPoint(_ point: [Double]) -> Bool { point.count == 3 && point.allSatisfy(\.isFinite) }
            return piece.faces.indices.contains(reactorFace)
                && slides.allSatisfy { validPoint($0.delta) && $0.vertices.allSatisfy(piece.vertices.indices.contains) }
                && shutters.allSatisfy {
                    validPoint($0.pivot) && validPoint($0.delta) && $0.rotationY.isFinite
                        && $0.vertices.allSatisfy(piece.vertices.indices.contains)
                }
        }
    }

    private struct Piece: Decodable {
        let vertices: [[Double]]
        let faces: [Face]
    }

    private struct Face: Decodable {
        let corners: [Int]
        let tone: String
        let edges: [[Int]]?
        let conditionalEdges: [[Int]]?
    }

    private struct Glow: Decodable {
        let center: [Double]
        let radius: Double
        let alpha: Double
    }

    private struct Palette: Decodable {
        let shades: [String: [[Double]]]
        let edge: [Double]
        let innerEdge: [Double]
        let accentEdge: [Double]
        let glow: [Double]
    }

    @MainActor private final class ShapeSet {
        let piece: Piece
        let points: [Point]
        var world: [Point]
        var brightness: [Double]
        var visible: [Bool]

        init(_ piece: Piece) {
            self.piece = piece
            points = piece.vertices.map(ArachnaWalkArt.point)
            world = Array(repeating: .zero, count: points.count)
            brightness = Array(repeating: 0, count: piece.faces.count)
            visible = Array(repeating: false, count: piece.faces.count)
        }
    }

    private struct Pose: Equatable {
        let radius: Double
        let heading: Double
        let phase: Double
        let weight: Double
        let pulse: Double
        let frozen: Bool
        let combat: CombatPose?
        let lifecycle: LifecyclePose?

        func sharesMotion(with other: Pose) -> Bool {
            (combat?.brace != nil) == (other.combat?.brace != nil)
                && (combat?.releasingEggs ?? false) == (other.combat?.releasingEggs ?? false)
                && ((combat?.projectedLift ?? 0) > 0) == ((other.combat?.projectedLift ?? 0) > 0)
                && ((combat?.exposure ?? 0) > 0) == ((other.combat?.exposure ?? 0) > 0)
        }
    }

    private static let source: Model? = {
        guard let data = SpatialData(name: "ArachnaWalkModel")?.data else { return nil }
        return try? JSONDecoder().decode(Model.self, from: data)
    }()
    private let model: Model
    private let body: ShapeSet
    private let combatSkin: CombatSkin?
    private let lifecycleRig: LifecycleRig?
    private let upper: [ShapeSet]
    private let lower: [ShapeSet]
    private let colors: [String: [LightInk]]
    private let coldColors: [String: [LightInk]]
    private let edge: LightInk
    private let innerEdge: LightInk
    private let accentEdge: LightInk
    private let reactorTint: Point
    private let light: Point
    private let pitchSine: Double
    private let pitchCosine: Double
    private var lastPose: Pose?
    private(set) var fittingPose: (heading: Double, crouch: Double, projectedLift: CGFloat)?
    private(set) var lifecycleFittingPose: (heading: Double, opacity: CGFloat, motion: LiveMeshPieceAnimation.Transform?)?

    static func make(sector: String) -> ArachnaWalkArt? {
        guard let source, let palette = source.palettes[sector] else { return nil }
        let skin = source.bodies[sector] == nil ? "common" : sector
        guard let body = source.bodies[skin] else { return nil }
        return ArachnaWalkArt(source, body: body, palette: palette, skin: skin)
    }

    private init(_ source: Model, body: Piece, palette: Palette, skin: String) {
        model = source
        self.body = ShapeSet(body)
        combatSkin = source.combat?[skin].flatMap { $0.matches(body) ? $0 : nil }
        lifecycleRig = source.lifecycle.flatMap { LifecycleRig(data: $0, skin: skin, body: body) }
        upper = (0..<8).map { _ in ShapeSet(source.thigh) }
        lower = (0..<8).map { _ in ShapeSet(source.shin) }
        light = Self.point(source.light)
        pitchSine = sin(source.pitch)
        pitchCosine = cos(source.pitch)
        colors = palette.shades.mapValues { $0.map(Self.color) }
        coldColors = palette.shades.mapValues { ramp in
            ramp.map { color in
                Self.color([min(255, color[0] + 159 * 0.18), min(255, color[1] + 240 * 0.18),
                            min(255, color[2] + 255 * 0.18), color[3]])
            }
        }
        edge = Self.color(palette.edge)
        innerEdge = Self.color(palette.innerEdge)
        accentEdge = Self.color(palette.accentEdge)
        reactorTint = Self.point(palette.glow)
    }

    func apply(radius: Double, heading: Double, phase: Double, weight: Double, time: Double, frozen: Bool = false,
               combat: CombatPose? = nil, reduceMotion: Bool = false) {
        render(radius: radius, heading: heading, phase: phase, weight: weight, time: time, frozen: frozen,
               combat: combat, reduceMotion: reduceMotion, lifecycle: nil)
    }

    func applyLifecycle(radius: Double, heading: Double, kind: LiveMeshPieceAnimation.Kind,
                        progress: Double, seed: Int, time: Double) -> Bool {
        guard lifecycleRig != nil, radius.isFinite, radius > 0, heading.isFinite, progress.isFinite, time.isFinite else {
            lifecycleFittingPose = nil
            return false
        }
        render(radius: radius, heading: heading, phase: 0, weight: 0, time: time, frozen: false,
               combat: nil, reduceMotion: false, lifecycle: LifecyclePose(kind: kind, progress: progress, seed: seed))
        return true
    }

    private func render(radius: Double, heading: Double, phase: Double, weight: Double, time: Double, frozen: Bool,
                        combat: CombatPose?, reduceMotion: Bool, lifecycle: LifecyclePose?) {
        guard radius.isFinite, radius > 0, heading.isFinite, phase.isFinite, weight.isFinite, time.isFinite else { return }
        let pulse = combat?.releasingEggs == true ? 1 : reduceMotion || frozen ? 0.4 : 0.4 + sin(time * 3) * 0.2
        let pose = Pose(radius: radius, heading: heading, phase: reduceMotion ? 0 : phase, weight: reduceMotion ? 0 : weight,
                        pulse: pulse, frozen: frozen, combat: combat, lifecycle: lifecycle)
        guard pose != lastPose else { return }
        shape.reset()
        lastPose = pose

        let scale = radius * model.magnification / model.nominalRadius
        // Match the keyframed attack art's stroke at the same projected size.
        let stroke = 0.75 * 4 * (radius * 5 / 384)
        let s = sin(heading), c = cos(heading)
        let turn = ArticulatedLinkBasis(origin: .zero, x: Point(s, -c, 0), y: Point(c, s, 0))
        let exposure = Self.unit(combat?.exposure ?? 0)
        let crouch = combat?.brace.map { $0.isFinite ? min(1.2, max(0, $0)) : 0 } ?? exposure * 1.2
        let projectedLift = combat?.projectedLift ?? 0
        let visibleLift = projectedLift.isFinite ? max(0, projectedLift) : 0
        let lift = Double(visibleLift) / (scale * pitchCosine)
        let bodyHeight = lift - crouch * 5
        fittingPose = lifecycle == nil ? (heading, crouch * 5, visibleLift) : nil
        let sampler = lifecycle.map { LiveMeshPieceAnimation(kind: $0.kind, progress: $0.progress, seed: $0.seed, visualScale: scale) }
        let parts = sampler.flatMap { sampler in
            lifecycleRig.map { rig in
                rig.centers.enumerated().map { index, center in
                    sampler.sample(index: index, count: rig.centers.count, center: turn.move(center), reconfigureHash: rig.hashes[index])
                }
            }
        }
        lifecycleFittingPose = nil
        if let parts, let host = lifecycleRig?.collarHost, parts[host].opacity >= 0.004 {
            let seat = parts[host]
            lifecycleFittingPose = (heading, CGFloat(seat.opacity), seat.transform)
        }
        // The source rig jumps between extended and tucked legs at height four.
        // Bridge that contact band while keeping the endpoints of the authored pose.
        let airborne = Self.unit((lift - 4) / 6)
        let tucked = airborne * airborne * (3 - 2 * airborne)
        let reach = 1 - 0.45 * tucked
        let shades = frozen ? coldColors : colors
        for row in 0..<4 {
            let y = 9 - Double(row) * 5
            let fan = (1.5 - Double(row)) * 0.5
            for index in 0..<2 {
                let side = index == 0 ? -1.0 : 1.0
                let cycle = pose.phase + Double(row) * .pi / 2 + (index == 0 ? .pi : 0)
                let swing = sin(cycle) * 5 * pose.weight
                let raise = max(0, cos(cycle)) * 6 * pose.weight
                let plantedToe = raise + crouch * 5
                let flightToe = 8 - lift * 0.2
                let hip = Point(side * 7, y, bodyHeight + 17)
                let knee = Point(side * (22 * reach + exposure * 1.7), y + fan * 14 + swing * 0.5,
                                 bodyHeight + 32 + raise * 0.5 - crouch * 3)
                let toe = Point(side * (35 * reach + exposure * 4.5), y + fan * 28 + swing,
                                bodyHeight + plantedToe + (flightToe - plantedToe) * tucked)
                let slot = row * 2 + index
                let order = slot * 2
                draw(upper[slot], basis: .strut(from: hip, to: knee), turn: turn, scale: scale,
                     stroke: stroke, colors: shades, order: order, samples: parts.map { .rigid($0[order]) })
                draw(lower[slot], basis: .strut(from: knee, to: toe), turn: turn, scale: scale,
                     stroke: stroke, colors: shades, order: order + 1, samples: parts.map { .rigid($0[order + 1]) })
            }
        }
        let bodyOrigin = Point(0, 0, bodyHeight)
        let shell: PieceSamples? = parts.flatMap { parts in
            lifecycleRig.map { .shell(parts, vertices: $0.vertexOwners, faces: $0.faceOwners) }
        }
        draw(body, basis: ArticulatedLinkBasis(origin: bodyOrigin), turn: turn, scale: scale, stroke: stroke,
             colors: shades, order: 16, points: exposedBody(at: exposure), signal: reactorSignal(at: exposure, frozen: frozen),
             samples: shell)

        for (index, definition) in model.glows.enumerated() {
            var center = turn.move(Self.point(definition.center) + bodyOrigin)
            if let sampler {
                guard let point = sampler.freeDecal(at: center) else {
                    continue
                }
                center = point
            }
            let radius = index == model.glows.count - 1 ? 14 * pose.pulse : definition.radius
            shape.beacon(SpatialAxes.point(center * scale), radius:max(0.5, Float(radius) * 0.30),
                         color:LightInk(SpatialAxes.point(reactorTint)/255,Float(definition.alpha)))
        }
    }

    private func exposedBody(at exposure: Double) -> [Point]? {
        guard let combatSkin, exposure > 0 else { return nil }
        var points = body.points
        for slide in combatSkin.slides {
            let offset = Self.point(slide.delta) * exposure
            for index in slide.vertices { points[index] += offset }
        }
        for shutter in combatSkin.shutters {
            let pivot = Self.point(shutter.pivot)
            let offset = Self.point(shutter.delta) * exposure
            let angle = shutter.rotationY * exposure
            let s = sin(angle), c = cos(angle)
            let hinge = ArticulatedLinkBasis(origin: pivot + offset, x: Point(c, 0, -s), z: Point(s, 0, c))
            for index in shutter.vertices { points[index] = hinge.move(points[index] - pivot) }
        }
        return points
    }

    private func reactorSignal(at exposure: Double, frozen: Bool) -> (index: Int, color: LightInk)? {
        guard let combatSkin, exposure > 0.05 else { return nil }
        let pale = Point(255, 248, 202)
        let warm = reactorTint + (pale - reactorTint) * (0.7 * exposure)
        let color = frozen ? warm + Point(159, 240, 255) * 0.18 : warm
        return (combatSkin.reactorFace, Self.color([min(255, color.x.rounded()), min(255, color.y.rounded()),
                                                   min(255, color.z.rounded()), 1]))
    }

    private func draw(_ part: ShapeSet, basis: ArticulatedLinkBasis, turn: ArticulatedLinkBasis,
                      scale: Double, stroke: Double, colors: [String: [LightInk]], order: Int,
                      points: [Point]? = nil, signal: (index: Int, color: LightInk)? = nil, samples: PieceSamples? = nil) {
        if case .rigid(let sample) = samples, sample.opacity < 0.004 {
            return
        }
        for (index, local) in (points ?? part.points).enumerated() {
            let position = turn.move(basis.move(local))
            let point = samples?.move(position, vertex: index) ?? position
            part.world[index] = point
        }
        for (index, face) in part.piece.faces.enumerated() {
            var normal = Point.zero
            var previous = part.world[face.corners[face.corners.count - 1]]
            for corner in face.corners {
                let next = part.world[corner]
                normal += Point((previous.y - next.y) * (previous.z + next.z),
                                (previous.z - next.z) * (previous.x + next.x),
                                (previous.x - next.x) * (previous.y + next.y))
                previous = next
            }
            normal /= max(0.000001, sqrt(Self.dot(normal, normal)))
            part.visible[index] = depth(normal) > 0.0005 && (samples?.opacity(face: index) ?? 1) >= 0.004
            part.brightness[index] = min(1, max(0, Self.dot(normal, light)))
        }
        for (index, face) in part.piece.faces.enumerated() {
            guard part.visible[index] else { continue }
            let opacity = Float(samples?.opacity(face:index) ?? 1)
            let brightness = Int(part.brightness[index] * 15 + 0.5)
            let signalColor = signal?.index == index ? signal?.color : nil
            let baseRim = switch face.tone {
            case "a": accentEdge
            case "d", "r": innerEdge
            default: edge
            }
            let tint = (signalColor ?? colors[face.tone]?[brightness] ?? ink(0x030611)).armour(opacity)
            let rim = (signalColor ?? baseRim).alpha(opacity)
            let width = Float(stroke) * 0.81
            func point(_ i:Int) -> XYZ { SpatialAxes.point(part.world[i] * scale) }
            shape.polygon(face.corners.map(point),tint,edge:face.edges == nil ? rim : nil,width:width)
            if let edges = face.edges {
                for edge in edges { shape.line(point(edge[0]),point(edge[1]),rim,width) }
                for edge in face.conditionalEdges ?? [] where !part.visible[edge[2]] {
                    shape.line(point(edge[0]),point(edge[1]),rim,width)
                }
            }
        }
    }

    private func depth(_ point: Point) -> Double { -point.y * pitchCosine + point.z * pitchSine }
    private static func point(_ values: [Double]) -> Point { Point(values[0], values[1], values[2]) }

    private static func dot(_ a: Point, _ b: Point) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

    private static func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }

    private static func color(_ values: [Double]) -> LightInk {
        LightInk(red: values[0] / 255, green: values[1] / 255, blue: values[2] / 255, alpha: values[3])
    }
}
