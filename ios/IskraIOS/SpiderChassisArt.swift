import IskraCore
import SpriteKit
import UIKit

/// Draws the articulated spider with the original workshop geometry and front projection.
@MainActor
final class SpiderChassisArt: SKNode {
    private typealias Point = SIMD3<Double>

    private struct Model: Decodable {
        let hip: Double
        let pitch: Double
        let light: [Double]
        let rows: [String: [[Double]]]
        let palettes: [String: Palette]
        let shells: [String: [String: Piece]]
        let spindle: Piece
        let mounting: Piece
        let thigh: Piece
        let knee: Piece
        let shin: Piece
        let toe: Piece
        let stinger: Piece
    }

    private struct Piece: Decodable {
        let vertices: [Point]
        let roundSides: Int?
        let faces: [Face]

        private enum CodingKeys: String, CodingKey { case vertices, roundSides, faces }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            vertices = try values.decode([[Double]].self, forKey: .vertices).map { Point($0[0], $0[1], $0[2]) }
            roundSides = try values.decodeIfPresent(Int.self, forKey: .roundSides)
            faces = try values.decode([Face].self, forKey: .faces)
        }
    }

    private struct Face: Decodable {
        struct Coat: Decodable {
            let color: [Double]
            let strength: Double
        }

        struct Detail: Decodable {
            let points: [[Double]]
            let color: [Double]
            let width: Double?
        }

        let corners: [Int]
        let tone: String
        let edges: [Int]
        let coat: Coat?
        let details: [Detail]?
    }

    private struct Palette: Decodable {
        let ramps: [String: [[Double]]]
        let edge: [Double]
        let recessedEdge: [Double]
        let fold: [Double]
        let recessedFold: [Double]
    }

    private struct Ink {
        let channels: [String: [[Double]]]
        let fills: [String: [UIColor]]
        let edge: UIColor
        let recessedEdge: UIColor
        let fold: UIColor
        let recessedFold: UIColor

        init(_ palette: Palette) {
            let ramps = palette.ramps
            channels = ramps
            fills = ramps.mapValues { $0.map(SpiderChassisArt.color) }
            edge = SpiderChassisArt.color(palette.edge)
            recessedEdge = SpiderChassisArt.color(palette.recessedEdge)
            fold = SpiderChassisArt.color(palette.fold)
            recessedFold = SpiderChassisArt.color(palette.recessedFold)
        }
    }

    private struct Pose: Equatable {
        let rank: Int
        let heading: Double
        let scale: Double
        let hip: Double
        let bodyLift: Double
        let fold: Double
        let firstStep: SpiderFootstep?
        let secondStep: SpiderFootstep?
        let repulsor: Bool
        let rarity: String
        let appearance: RobotID
        let finish: ChassisFinish?
        let reduceMotion: Bool
    }

    @MainActor private final class FaceNodes {
        let fill = SKShapeNode()
        var contour: SKShapeNode?
        var crease: SKShapeNode?
        var details: [SKShapeNode] = []

        func hide() {
            fill.isHidden = true
            contour?.isHidden = true
            crease?.isHidden = true
            for node in details { node.isHidden = true }
        }
    }

    private static let source: Model? = {
        guard let data = NSDataAsset(name: "SpiderChassisModel")?.data else { return nil }
        return try? JSONDecoder().decode(Model.self, from: data)
    }()
    nonisolated private static let upperLength = hypot(10.8, 2.5)
    nonisolated private static let lowerLength = hypot(10.85, 8.8)

    private let model: Model
    private var ink: Ink?
    private let light: Point
    private let sinePitch: Double
    private let cosinePitch: Double
    private var pieces: [[FaceNodes]] = Array(repeating: [], count: 42)
    private var world = Array(repeating: Point.zero, count: 16)
    private var screen = Array(repeating: CGPoint.zero, count: 16)
    private var normals = Array(repeating: Point.zero, count: 10)
    private var projectedAreas = Array(repeating: 0.0, count: 10)
    private var depths = Array(repeating: 0.0, count: 10)
    private var toes: [String: CGPoint] = [:]
    private var lastPose: Pose?
    private var lastTime = -Double.infinity

    static func make() -> SpiderChassisArt? { source.map(SpiderChassisArt.init) }

    private init(_ model: Model) {
        self.model = model
        light = Point(model.light[0], model.light[1], model.light[2])
        sinePitch = sin(model.pitch)
        cosinePitch = cos(model.pitch)
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    static func coreWidth(for build: ChassisBuild, robot: RobotID) -> Double {
        let core = build[.core]
        let rank = core.rank
        let halfWidth: Double
        if rank < 3 {
            halfWidth = [9.5, 10.4, 11.3][rank]
        } else {
            halfWidth = core.branch == .a ? 13.2 + Double(rank - 3) * 1.3 : 11.8 + Double(rank - 3) * 0.5
        }
        return halfWidth * sqrt(robot.prototype.buildScale)
    }

    func toe(named key: String) -> CGPoint? { toes[key] }

    func apply(rank: Int, heading: Double, modelScale: Double, coreWidth: Double, bodyLift: Double,
               spider: SpiderGaitPose, repulsor: Bool, rarity: WeaponRarity?, appearance: RobotID,
               time: Double, reduceMotion: Bool, fold: Double = 0, finish: ChassisFinish? = nil) {
        let fold = rank == 5 && !reduceMotion ? min(1, max(0, fold)) : 0
        let pose = Pose(rank: rank, heading: heading, scale: modelScale, hip: coreWidth * 0.46, bodyLift: bodyLift,
                        fold: fold,
                        firstStep: repulsor || reduceMotion ? nil : spider.footstep(group: 0),
                        secondStep: repulsor || reduceMotion ? nil : spider.footstep(group: 1), repulsor: repulsor,
                        rarity: rarity?.rawValue ?? "standard", appearance: appearance, finish: finish, reduceMotion: reduceMotion)
        guard pose != lastPose else { return }
        if let prior = lastPose, time > lastTime, time - lastTime < 0.016,
           prior.rank == rank, prior.heading == heading, prior.appearance == appearance,
           prior.rarity == pose.rarity, prior.finish == finish, prior.reduceMotion == reduceMotion, prior.repulsor == repulsor,
           (prior.fold > 0) == (pose.fold > 0) { return }
        if lastPose?.appearance != appearance || lastPose?.finish != finish {
            ink = model.palettes[appearance.rawValue].map { Ink($0) }
        }
        guard let palette = ink else { return }
        lastPose = pose
        lastTime = time

        let rows = model.rows[rank == 5 ? "eight" : "six"] ?? []
        let frame = ArticulatedLinkBasis(origin: Point(0, 0, bodyLift))
        let shells = model.shells[rank == 5 ? "5" : "3"]
        guard let shell = shells?[pose.rarity] ?? shells?["standard"] else { return }
        let c = cos(heading), s = sin(heading)
        let yaw = ArticulatedLinkBasis(origin: .zero, x: Point(s, -c, 0), y: Point(c, s, 0))
        let stroke = min(1.4, max(0.75, 0.5 + modelScale * 0.6)) / 3

        draw(model.spindle, id: 0, basis: frame, yaw: yaw, scale: modelScale, stroke: stroke, ink: palette)
        draw(shell, id: 1, basis: frame, yaw: yaw, scale: modelScale, stroke: stroke, ink: palette,
             widen: pose.hip - model.hip)
        toes.removeAll(keepingCapacity: true)
        let stance = 1 - fold
        let reach = (repulsor ? 17.8 : 21.65) * stance + 11.2 * fold
        // The airborne screen offset belongs to the whole rig. Here the floor and
        // repulsor planes stay in model coordinates while the joints pull inward.
        let support = (repulsor ? bodyLift : 0) + 2.6 * fold
        var id = 2
        for (row, parameters) in rows.enumerated() {
            let depth = parameters[0], angle = parameters[1]
            let rayY = sin(angle)
            for side in [-1.0, 1.0] {
                let left = side < 0
                let rayX = side * cos(angle)
                let step = (row + (left ? 1 : 0)) % 2 == 0 ? pose.firstStep : pose.secondStep
                let floor = support + (repulsor ? 3.1 : step?.lift ?? 0) * stance
                let hip = Point(side * pose.hip, depth, bodyLift + 7.9)
                var ankle = Point(hip.x + rayX * reach + (step?.lateral ?? 0) * stance,
                                  depth + rayY * reach + (repulsor ? -1.5 : step?.forward ?? 0) * stance, floor + 1.6)
                let knee = Self.knee(hip: hip, ankle: &ankle)
                let toeLength = rank == 3 ? 1.95 : 3.65
                let toe = Point(ankle.x + rayX * toeLength, ankle.y + rayY * toeLength, floor + 0.14)
                toes["ankle\(left ? "L" : "R")\(row + 1)"] = project(yaw.move(toe), scale: modelScale)

                let start = hip + (knee - hip) * 0.11
                let end = knee + (hip - knee) * 0.10
                let shin = knee + (ankle - knee) * 0.10
                let ankleAngle = atan2(ankle.y - hip.y, ankle.x - hip.x)
                let ka = cos(ankleAngle), kb = sin(ankleAngle)
                let knuckle = ArticulatedLinkBasis(origin: knee, x: Point(ka, kb, 0), y: Point(0, 0, 1), z: Point(kb, -ka, 0))
                let foot = rank == 3 ? ArticulatedLinkBasis.strut(from: ankle, to: toe)
                    : ArticulatedLinkBasis(origin: ankle, x: Point(rayY, -rayX, 0), y: Point(rayX, rayY, 0))
                draw(model.mounting, id: id, basis: .strut(from: hip, to: start), yaw: yaw, scale: modelScale, stroke: stroke, ink: palette)
                draw(model.thigh, id: id + 1, basis: .strut(from: start, to: end), yaw: yaw, scale: modelScale, stroke: stroke, ink: palette)
                draw(model.knee, id: id + 2, basis: knuckle, yaw: yaw, scale: modelScale, stroke: stroke, ink: palette)
                draw(model.shin, id: id + 3, basis: .strut(from: shin, to: ankle), yaw: yaw, scale: modelScale, stroke: stroke, ink: palette)
                draw(rank == 3 ? model.toe : model.stinger, id: id + 4, basis: foot,
                     yaw: yaw, scale: modelScale, stroke: stroke, ink: palette)
                id += 5
            }
        }
        for unused in pieces[id...] { for face in unused { face.hide() } }
    }

    nonisolated private static func knee(hip: Point, ankle: inout Point) -> Point {
        let delta = ankle - hip
        let flat = hypot(delta.x, delta.y)
        let nx = delta.x / flat, ny = delta.y / flat
        let limit = upperLength + lowerLength - 0.24
        let reach = min(flat, sqrt(max(0, limit * limit - delta.z * delta.z)))
        ankle.x = hip.x + nx * reach
        ankle.y = hip.y + ny * reach
        let length = hypot(reach, delta.z)
        let along = (upperLength * upperLength - lowerLength * lowerLength + length * length) / (2 * length)
        let raised = sqrt(max(0, upperLength * upperLength - along * along))
        let horizontal = (along * reach - raised * delta.z) / length
        return Point(hip.x + nx * horizontal, hip.y + ny * horizontal, hip.z + (along * delta.z + raised * reach) / length)
    }

    private func draw(_ piece: Piece, id: Int, basis: ArticulatedLinkBasis, yaw: ArticulatedLinkBasis, scale: Double, stroke: Double,
                      ink: Ink, widen: Double = 0) {
        func transform(_ source: Point) -> Point {
            var point = source
            if widen != 0, abs(point.x) >= model.hip - 1.25 { point.x += point.x > 0 ? widen : -widen }
            return yaw.move(basis.move(point))
        }

        while pieces[id].count < piece.faces.count {
            let face = FaceNodes()
            face.fill.strokeColor = .clear
            addChild(face.fill)
            pieces[id].append(face)
        }
        for extra in pieces[id].dropFirst(piece.faces.count) { extra.hide() }
        for (index, vertex) in piece.vertices.enumerated() {
            let position = transform(vertex)
            world[index] = position
            screen[index] = project(position, scale: scale)
        }
        for (index, face) in piece.faces.enumerated() {
            var normal = Point.zero, depth = 0.0
            var previous = world[face.corners[face.corners.count - 1]]
            for corner in face.corners {
                let next = world[corner]
                normal += Point((previous.y - next.y) * (previous.z + next.z),
                                (previous.z - next.z) * (previous.x + next.x),
                                (previous.x - next.x) * (previous.y + next.y))
                depth += -next.y * cosinePitch + next.z * sinePitch
                previous = next
            }
            let squared = Self.dot(normal, normal)
            let length = sqrt(squared)
            normals[index] = length > 0.000001 ? normal / length : Point(0, 0, -1)
            let facing = -normals[index].y * cosinePitch + normals[index].z * sinePitch
            projectedAreas[index] = facing > 0.0005 ? length * 0.5 * facing * 9 * scale * scale : -1
            depths[index] = depth / Double(face.corners.count)
        }
        for (index, face) in piece.faces.enumerated() {
            let node = pieces[id][index]
            node.hide()
            let area = projectedAreas[index]
            guard area >= 0 else { continue }
            let polygon = CGMutablePath()
            polygon.move(to: screen[face.corners[0]])
            for corner in face.corners.dropFirst() { polygon.addLine(to: screen[corner]) }
            polygon.closeSubpath()
            let shade = max(0, min(1, Self.dot(normals[index], light)))
            let toneIndex = Int(shade * 15 + 0.5)
            let z = depths[index] * 0.0001 + Double(id * 10 + index) * 0.00000000001
            node.fill.path = polygon
            node.fill.zPosition = z
            node.fill.fillColor = if let coat = face.coat, let channels = ink.channels[face.tone] {
                Self.tinted(channels[toneIndex], with: coat.color, amount: coat.strength * (0.52 + 0.48 * shade))
            } else { ink.fills[face.tone]?[toneIndex] ?? .black }
            node.fill.isHidden = false

            let quiet = min(1, 0.54 + 0.46 * area / 15)
            let recess = face.tone == "d"
            let contourPath = CGMutablePath(), creasePath = CGMutablePath()
            for edge in stride(from: 0, to: face.edges.count, by: 3) {
                let a = face.edges[edge], b = face.edges[edge + 1], other = face.edges[edge + 2]
                let exposed = other < 0 || projectedAreas[other] < 0
                if !exposed {
                    guard depths[index] > depths[other] || depths[index] == depths[other] && index >= other else { continue }
                    if let capCount = piece.roundSides, index >= capCount, other >= capCount { continue }
                    guard Self.dot(normals[index], normals[other]) <= 0.58 else { continue }
                }
                line(from: screen[a], to: screen[b], on: exposed ? contourPath : creasePath)
            }
            let creaseInk = recess ? ink.recessedFold : ink.fold
            let contourInk = recess ? ink.recessedEdge : ink.edge
            applyLines(&node.crease, path: creasePath, color: creaseInk, lineWidth: stroke, alpha: quiet, depth: z + 0.000000001)
            applyLines(&node.contour, path: contourPath, color: contourInk, lineWidth: stroke, alpha: quiet, depth: z + 0.000000002)
            for (index, detail) in (face.details ?? []).enumerated() {
                if index == node.details.count {
                    let shape = Self.shape()
                    addChild(shape)
                    node.details.append(shape)
                }
                let detailNode = node.details[index], path = CGMutablePath()
                for (j, point) in detail.points.enumerated() {
                    let p = project(transform(Point(point[0], point[1], point[2])), scale: scale)
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                if let width = detail.width {
                    detailNode.blendMode = .add
                    detailNode.fillColor = .clear
                    detailNode.strokeColor = Self.color(detail.color)
                    detailNode.lineWidth = stroke * width
                } else {
                    path.closeSubpath()
                    detailNode.blendMode = .alpha
                    detailNode.strokeColor = .clear
                    detailNode.fillColor = Self.color(detail.color)
                }
                detailNode.path = path
                detailNode.zPosition = z + 0.000000003 + Double(index) * 0.00000000001
                detailNode.isHidden = false
            }
        }
    }

    private func applyLines(_ slot: inout SKShapeNode?, path: CGMutablePath, color: UIColor, lineWidth: Double, alpha: Double, depth: Double) {
        guard !path.isEmpty else { return }
        if slot == nil {
            let node = Self.shape()
            addChild(node)
            slot = node
        }
        slot?.path = path
        slot?.lineWidth = lineWidth
        slot?.strokeColor = color
        slot?.alpha = alpha
        slot?.zPosition = depth
        slot?.isHidden = false
    }

    private func project(_ point: Point, scale: Double) -> CGPoint {
        CGPoint(x: point.x * scale, y: (point.y * sinePitch + point.z * cosinePitch) * scale)
    }

    private func line(from a: CGPoint, to b: CGPoint, on path: CGMutablePath) {
        path.move(to: a)
        path.addLine(to: b)
    }

    private static func shape() -> SKShapeNode {
        let node = SKShapeNode()
        node.fillColor = .clear
        node.lineCap = .round
        node.lineJoin = .round
        return node
    }

    nonisolated private static func dot(_ a: Point, _ b: Point) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

    nonisolated private static func color(_ values: [Double]) -> UIColor {
        UIColor(red: values[0] / 255, green: values[1] / 255, blue: values[2] / 255, alpha: values[3])
    }

    private static func tinted(_ base: [Double], with coat: [Double], amount: Double) -> UIColor {
        let contribution = base[3] * (1 - amount)
        let alpha = amount + contribution
        func channel(_ index: Int) -> Double { (coat[index] * amount + base[index] * contribution) / (255 * alpha) }
        return UIColor(red: channel(0), green: channel(1), blue: channel(2), alpha: alpha)
    }
}

/// The original mesh uses a translated orthogonal basis for each rigid link.
struct ArticulatedLinkBasis {
    typealias Point = SIMD3<Double>
    let origin: Point
    var x = Point(1, 0, 0)
    var y = Point(0, 1, 0)
    var z = Point(0, 0, 1)

    func move(_ point: Point) -> Point { origin + x * point.x + y * point.y + z * point.z }

    static func strut(from start: Point, to end: Point) -> ArticulatedLinkBasis {
        let delta = end - start
        let flat = hypot(delta.x, delta.y)
        let length = hypot(flat, delta.z)
        if flat <= 0.000001 * length {
            let sign = delta.z < 0 ? -1.0 : 1.0
            return ArticulatedLinkBasis(origin: start, y: Point(0, sign, 0), z: delta)
        }
        let ax = -delta.y / flat, ay = delta.x / flat
        let cosine = delta.z / length, sine = flat / length, bend = 1 - cosine
        return ArticulatedLinkBasis(origin: start, x: Point(cosine + ax * ax * bend, ax * ay * bend, -ay * sine),
                     y: Point(ax * ay * bend, cosine + ay * ay * bend, ax * sine), z: delta)
    }
}
