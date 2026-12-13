import SpriteKit
import UIKit

/// Draws the authored Arachna body and rigid leg links throughout the encounter.
@MainActor
final class ArachnaWalkArt: SKNode {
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
        let fills: [SKShapeNode]
        let edges: [SKShapeNode?]
        var world: [Point]
        var canvas: [CGPoint]
        var brightness: [Double]
        var depth: [Double]
        var visible: [Bool]

        init(_ piece: Piece) {
            self.piece = piece
            points = piece.vertices.map(ArachnaWalkArt.point)
            world = Array(repeating: .zero, count: points.count)
            canvas = Array(repeating: .zero, count: points.count)
            fills = piece.faces.map { _ in ArachnaWalkArt.shape() }
            edges = piece.faces.map { $0.edges == nil ? nil : ArachnaWalkArt.shape() }
            brightness = Array(repeating: 0, count: fills.count)
            depth = Array(repeating: 0, count: fills.count)
            visible = Array(repeating: false, count: fills.count)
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
        guard let data = NSDataAsset(name: "ArachnaWalkModel")?.data else { return nil }
        return try? JSONDecoder().decode(Model.self, from: data)
    }()
    private static let glowTexture = SKTexture(imageNamed: "hive-core-soft-glow")
    private static let depthScale = 0.000003

    private let model: Model
    private let body: ShapeSet
    private let combatSkin: CombatSkin?
    private let lifecycleRig: LifecycleRig?
    private let upper: [ShapeSet]
    private let lower: [ShapeSet]
    private let glows: [SKSpriteNode]
    private let colors: [String: [UIColor]]
    private let coldColors: [String: [UIColor]]
    private let edge: UIColor
    private let innerEdge: UIColor
    private let accentEdge: UIColor
    private let reactorTint: Point
    private let light: Point
    private let pitchSine: Double
    private let pitchCosine: Double
    private var lastPose: Pose?
    private var lastTime = -Double.infinity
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
        let tint = Self.color(palette.glow)
        glows = source.glows.map { glow in
            let node = SKSpriteNode(texture: Self.glowTexture, color: tint, size: .zero)
            node.colorBlendFactor = 1
            node.blendMode = .add
            node.alpha = glow.alpha
            return node
        }
        super.init()
        name = "arachna-live-rig"
        for details in upper + lower + [self.body] {
            for face in details.fills { addChild(face) }
            for case let edge? in details.edges { addChild(edge) }
        }
        for glow in glows { addChild(glow) }
    }

    required init?(coder: NSCoder) { nil }

    func wreckPieces() -> [BossWreckPiece] {
        guard lastPose != nil, !isHidden, alpha > 0 else { return [] }
        func capture(_ part: ShapeSet, indices: [Int]? = nil) -> BossWreckPiece? {
            BossWreckPiece.capturing(fills: part.fills, strokes: part.edges, indices: indices,
                                    origin: position, depth: zPosition, alpha: alpha)
        }
        let links = zip(upper, lower).flatMap { thigh, shin in [thigh, shin] }
        var pieces = links.compactMap { capture($0) }
        if let rig = lifecycleRig {
            let groups = Dictionary(grouping: body.fills.indices) { rig.faceOwners[$0] }
            for owner in groups.keys.sorted() {
                if let piece = capture(body, indices: groups[owner]) { pieces.append(piece) }
            }
        } else if let shell = capture(body) {
            pieces.append(shell)
        }
        return pieces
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
        if let prior = lastPose, prior.lifecycle == nil, lifecycle == nil, time > lastTime, time - lastTime < 0.016,
           prior.radius == radius, prior.frozen == frozen, prior.weight == pose.weight,
           prior.combat?.projectedLift == combat?.projectedLift, pose.sharesMotion(with: prior) { return }
        lastPose = pose
        lastTime = time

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

        let separator = combat == nil && lifecycle == nil ? 0 : (model.projectionCenter ?? 0) * pitchSine
        for (index, definition) in model.glows.enumerated() {
            let node = glows[index]
            var center = turn.move(Self.point(definition.center) + bodyOrigin)
            if let sampler {
                guard let point = sampler.freeDecal(at: center) else {
                    node.isHidden = true
                    continue
                }
                center = point
            }
            node.isHidden = false
            let diameter = 2 * (index == glows.count - 1 ? 14 * pose.pulse : definition.radius)
            node.position = project(center, scale: scale)
            node.size = CGSize(width: diameter, height: diameter)
            // The original painter places eye and reactor glows on either side of the solid faces.
            node.zPosition = depth(center) < separator ? -0.00024 : 0.00024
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

    private func reactorSignal(at exposure: Double, frozen: Bool) -> (index: Int, color: UIColor)? {
        guard let combatSkin, exposure > 0.05 else { return nil }
        let pale = Point(255, 248, 202)
        let warm = reactorTint + (pale - reactorTint) * (0.7 * exposure)
        let color = frozen ? warm + Point(159, 240, 255) * 0.18 : warm
        return (combatSkin.reactorFace, Self.color([min(255, color.x.rounded()), min(255, color.y.rounded()),
                                                   min(255, color.z.rounded()), 1]))
    }

    private func draw(_ part: ShapeSet, basis: ArticulatedLinkBasis, turn: ArticulatedLinkBasis,
                      scale: Double, stroke: Double, colors: [String: [UIColor]], order: Int,
                      points: [Point]? = nil, signal: (index: Int, color: UIColor)? = nil, samples: PieceSamples? = nil) {
        if case .rigid(let sample) = samples, sample.opacity < 0.004 {
            for face in part.fills { face.isHidden = true }
            for edge in part.edges { edge?.isHidden = true }
            return
        }
        for (index, local) in (points ?? part.points).enumerated() {
            let position = turn.move(basis.move(local))
            let point = samples?.move(position, vertex: index) ?? position
            part.world[index] = point
            part.canvas[index] = project(point, scale: scale)
        }
        for (index, face) in part.piece.faces.enumerated() {
            var normal = Point.zero, centerDepth = 0.0
            var previous = part.world[face.corners[face.corners.count - 1]]
            for corner in face.corners {
                let next = part.world[corner]
                normal += Point((previous.y - next.y) * (previous.z + next.z),
                                (previous.z - next.z) * (previous.x + next.x),
                                (previous.x - next.x) * (previous.y + next.y))
                centerDepth += depth(next)
                previous = next
            }
            normal /= max(0.000001, sqrt(Self.dot(normal, normal)))
            part.visible[index] = depth(normal) > 0.0005 && (samples?.opacity(face: index) ?? 1) >= 0.004
            part.brightness[index] = min(1, max(0, Self.dot(normal, light)))
            part.depth[index] = centerDepth / Double(face.corners.count)
        }
        for (index, face) in part.piece.faces.enumerated() {
            let fill = part.fills[index], outlines = part.edges[index]
            fill.isHidden = !part.visible[index]
            outlines?.isHidden = fill.isHidden
            guard !fill.isHidden else { continue }
            let opacity = CGFloat(samples?.opacity(face: index) ?? 1)
            if fill.alpha != opacity { fill.alpha = opacity }
            let brightness = Int(part.brightness[index] * 15 + 0.5)
            let signalColor = signal?.index == index ? signal?.color : nil
            let baseRim = switch face.tone {
            case "a": accentEdge
            case "d", "r": innerEdge
            default: edge
            }
            let z = part.depth[index] * Self.depthScale + Double(order * 1024 + index) * 0.000000000001
            let polygon = CGMutablePath()
            polygon.move(to: part.canvas[face.corners[0]])
            for corner in face.corners.dropFirst() { polygon.addLine(to: part.canvas[corner]) }
            polygon.closeSubpath()
            let rim = signalColor ?? baseRim
            fill.path = polygon
            fill.fillColor = signalColor ?? colors[face.tone]?[brightness] ?? .black
            fill.strokeColor = outlines == nil ? rim : .clear
            fill.lineWidth = stroke
            fill.zPosition = z

            if let outlines, let edges = face.edges {
                if outlines.alpha != opacity { outlines.alpha = opacity }
                let lines = CGMutablePath()
                for edge in edges { addEdge(edge, canvas: part.canvas, to: lines) }
                for edge in face.conditionalEdges ?? [] where !part.visible[edge[2]] {
                    addEdge(edge, canvas: part.canvas, to: lines)
                }
                outlines.path = lines
                outlines.strokeColor = rim
                outlines.lineWidth = stroke
                outlines.zPosition = z + 0.000000001
            }
        }
    }

    private func addEdge(_ edge: [Int], canvas: [CGPoint], to path: CGMutablePath) {
        path.move(to: canvas[edge[0]])
        path.addLine(to: canvas[edge[1]])
    }

    private func depth(_ point: Point) -> Double { -point.y * pitchCosine + point.z * pitchSine }

    private func project(_ point: Point, scale: Double) -> CGPoint {
        CGPoint(x: point.x * scale, y: (point.y * pitchSine + point.z * pitchCosine) * scale)
    }

    private static func shape() -> SKShapeNode {
        let node = SKShapeNode()
        node.fillColor = .clear
        node.lineCap = .round
        node.lineJoin = .round
        return node
    }

    private static func point(_ values: [Double]) -> Point { Point(values[0], values[1], values[2]) }

    private static func dot(_ a: Point, _ b: Point) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

    private static func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }

    private static func color(_ values: [Double]) -> UIColor {
        UIColor(red: values[0] / 255, green: values[1] / 255, blue: values[2] / 255, alpha: values[3])
    }
}

@MainActor
extension BossWreckPiece {
    /// Captures the already drawn paths of a rigid part in front projection.
    static func capturing(fills: [SKShapeNode], strokes: [SKShapeNode?], indices: [Int]? = nil,
                          origin: CGPoint, depth: CGFloat, alpha: CGFloat) -> BossWreckPiece? {
        let visible = (indices ?? Array(fills.indices)).filter { index in
            let node = fills[index]
            return !node.isHidden && node.alpha > 0 && node.path != nil
        }.sorted { left, right in
            let a = fills[left].zPosition, b = fills[right].zPosition
            return a == b ? left < right : a < b
        }
        guard !visible.isEmpty else { return nil }
        var sum: CGFloat = 0
        let faces = visible.compactMap { index -> Face? in
            let fill = fills[index]
            guard let path = fill.path else { return nil }
            sum += fill.zPosition
            let outline = strokes[index] ?? fill
            let showsOutline = !outline.isHidden && outline.lineWidth > 0 && outline.path != nil
            return Face(fillPath: path, fill: fill.fillColor.cgColor,
                        strokePath: showsOutline && outline !== fill ? outline.path : nil,
                        stroke: showsOutline ? outline.strokeColor.cgColor : nil,
                        lineWidth: showsOutline ? outline.lineWidth : 0, alpha: fill.alpha * alpha)
        }
        return rasterized(faces: faces, depth: depth + sum / CGFloat(visible.count), origin: origin)
    }
}
