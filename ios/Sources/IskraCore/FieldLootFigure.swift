import Foundation

/// All dimensions are arena points. As on the pilot, z is up and the front faces -y.
/// The gameplay item is never offset or rotated by the presentation.
public enum FieldLootFigure: String, CaseIterable, Sendable {
    case experience, scrap, repair, attractor, freeze, emp, supply, trophy, largeTrophy, cache

    public init(_ pickup: PickupState) {
        switch pickup.kind {
        case .experience: self = .experience
        case .scrap: self = .scrap
        case .repair: self = .repair
        case .attractor: self = .attractor
        case .freeze: self = .freeze
        case .emp: self = .emp
        case .supply: self = .supply
        case .trophy: self = pickup.isLargeTrophy ? .largeTrophy : .trophy
        }
    }

    /// Includes optical padding around the rim, not the radius used for collection.
    public var side: Int {
        switch self {
        case .experience: return 22
        case .scrap, .repair: return 26
        case .attractor, .freeze, .emp: return 30
        case .supply: return 32
        case .trophy: return 34
        case .largeTrophy, .cache: return 40
        }
    }

    // The crate and floor hatch follow the arena axes, including in the HUD.
    private var grounded: Bool { self == .cache || self == .supply }
    public var poseCount: Int { grounded ? 1 : 25 }
    public var restingPose: Int { grounded ? 0 : 19 }

    static let cameraPitch = 0.42
    static let supplyBase = -5.6

    public struct Pose: Equatable, Sendable {
        public let frame: Int
        /// Distance from a fixed point on the ground to the centre of the model.
        public let lift: Double
    }

    public func pose(id: Int, time: Double, reduceMotion: Bool) -> Pose {
        if grounded {
            // The crate's mesh stays centred for the inventory. In the arena
            // put the centre of its bottom face exactly on the contact shadow.
            let lift = self == .supply ? -Self.supplyBase * cos(Self.cameraPitch) : 0
            return Pose(frame: 0, lift: lift)
        }
        let small = self == .experience || self == .scrap
        // Keep a narrow gap above the contact shadow even at the bottom of the bob.
        let lift = Double(side) * 0.33
        guard !reduceMotion, abs(time) < Double.greatestFiniteMagnitude / 3 else { return Pose(frame: restingPose, lift: lift) }
        let phase = Double(id & 255) * 2.39996323
        let angle = time * (small ? 1.84 : 1.36) + phase
        let frame: Int
        if self == .experience {
            // A quarter turn repeats seamlessly on the four-sided bipyramid.
            let turn = (angle * 0.29).truncatingRemainder(dividingBy: 1)
            frame = Int(floor((turn < 0 ? 1 + turn : turn) * Double(poseCount))) % poseCount
        } else {
            // Never turn a sign edge-on. Reuse the same angular samples on the way back.
            frame = Int(((sin(angle) + 1) * Double(poseCount - 1) * 0.5).rounded())
        }
        let hover = sin(time * 2.24 + phase) * (small ? 0.55 : 1.05)
        return Pose(frame: frame, lift: lift + hover)
    }

    public var light: UInt32 {
        switch self {
        case .experience: return 0x16E7FF
        case .scrap, .trophy, .largeTrophy: return 0xFFB038
        case .repair: return 0x39FF99
        case .attractor: return 0xFF5067
        case .freeze: return 0x77BEFF
        case .emp: return 0xC178FF
        case .supply, .cache: return 0x4FD9FF
        }
    }

    func heading(frame: Int) -> Double {
        let t = Double(frame) / 12 - 1
        switch self {
        case .experience: return Double(frame) * .pi / (2 * Double(poseCount))
        case .scrap: return t * 0.92
        case .trophy, .largeTrophy: return 0.51 + t * 0.35
        case .supply, .cache: return 0
        case .emp, .attractor, .repair, .freeze: return t * 0.60
        }
    }
}

public struct FieldLootMesh: Sendable {
    public typealias Point = SIMD3<Double>
    typealias Section = SIMD2<Double>

    public struct Face: Sendable {
        public let vertices: [Point]
        public let surface: UInt32
        public let rim: UInt32
        public let width: Double
    }

    static let coinGold: UInt32 = 0xFFC557
    public internal(set) var faces = [Face]()

    // Clockwise when seen from inside the solid. Cull hidden planes in the projection.
    private mutating func face(_ vertices: [Point], _ surface: UInt32, _ rim: UInt32, _ width: Double) {
        faces.append(Face(vertices: vertices, surface: surface, rim: rim, width: width))
    }

    private static func ring(_ count: Int, _ radius: Double, _ rotation: Double = 0) -> [Section] {
        (0..<count).map { i in
            let a = Double(i) * 2 * .pi / Double(count) + rotation
            return Section(cos(a), sin(a)) * radius
        }
    }

    /// A closed extruded outline in the x/z plane. Concave caps use a star fan about
    /// the origin, or an explicit sequence of quads for an open horseshoe.
    private mutating func plaque(_ outline: [Section], depth: Double, y: Double = 0,
                                  face tint: UInt32, wall: UInt32, rim: UInt32,
                                  width: Double = 0.52, star: Bool = false, ribbon: Bool = false) {
        let front = outline.map { Point($0.x, y - depth * 0.5, $0.y) }
        let back = outline.map { Point($0.x, y + depth * 0.5, $0.y) }
        for i in front.indices {
            let j = (i + 1) % front.count
            face([back[i], back[j], front[j], front[i]], wall, rim, width * 0.56)
        }
        if star || ribbon {
            // Only stroke the boundary, never the triangulation across a flat cap.
            let n = front.count
            for i in 0..<(star ? n : n / 2 - 1) {
                let j = (i + 1) % n
                let strip = star ? [Point(0, y - depth * 0.5, 0), front[i], front[j]]
                                 : [front[i], front[j], front[n - 1 - j], front[n - 1 - i]]
                face(strip, tint, rim, 0)
                face(strip.reversed().map { Point($0.x, y + depth * 0.5, $0.z) }, wall, rim, 0)
            }
            outlines.append((front, rim, width))
        } else {
            face(front, tint, rim, width)
            face(back.reversed(), wall, rim, width)
        }
    }

    private(set) var outlines = [([Point], UInt32, Double)]()

    /// A horizontal belt with a separate cap. A zero radius creates a faceted point.
    private mutating func belt(_ shape: [Section], bottom: Double, top: Double,
                               lower: Double = 1, upper: Double = 1, wall: UInt32, cap: UInt32,
                               rim: UInt32, width: Double = 0.44) {
        let a = shape.map { Point($0.x * lower, $0.y * lower, bottom) }
        let b = shape.map { Point($0.x * upper, $0.y * upper, top) }
        for i in shape.indices {
            let j = (i + 1) % shape.count
            var points = [a[i]]
            if lower > 0 { points.append(a[j]) }
            if upper > 0 { points.append(b[j]) }
            points.append(b[i])
            face(points, wall, rim, width)
        }
        if upper > 0 { face(b, cap, rim, width) }
        if lower > 0 { face(a.reversed(), wall, rim, width) }
    }

    private static func plate(_ x: Double, _ y: Double, chamfer d: Double) -> [Section] {
        [Section(x, y-d), Section(x-d, y), Section(-x+d, y), Section(-x, y-d),
         Section(-x, -y+d), Section(-x+d, -y), Section(x-d, -y), Section(x, -y+d)]
    }

    private mutating func gem(radius: Double, base: Double, top: Double, tint: UInt32, rim: UInt32) {
        let section = Self.ring(4, radius, .pi / 4)
        let waist = base * 0.42 + top * 0.58
        belt(section, bottom: base, top: waist, lower: 0, wall: tint, cap: tint, rim: rim, width: 0.39)
        belt(section, bottom: waist, top: top, upper: 0, wall: tint, cap: tint, rim: rim, width: 0.46)
    }

    public init(_ kind: FieldLootFigure) {
        let graphite: UInt32 = 0x273953, steel: UInt32 = 0x657F9D, ice: UInt32 = 0xB6DCF5
        let gold = Self.coinGold, amber: UInt32 = 0xAD6023, ivory: UInt32 = 0xFFF1B2
        let cyan: UInt32 = 0x61E5FF
        switch kind {
        case .experience:
            gem(radius: 3.95, base: -5.95, top: 5.95, tint: 0x15DAF8, rim: 0xA6FBFF)
        case .scrap:
            // Thick minted token, a recessed graphite seat and a raised hexagonal boss.
            plaque(Self.ring(10, 6.45, .pi / 10), depth: 3.45,
                   face: gold, wall: amber, rim: ivory, width: 0.57)
            plaque(Self.ring(10, 4.65, .pi / 10), depth: 0.3, y: -1.86,
                   face: 0x754220, wall: amber, rim: 0xFFE593, width: 0.44)
            plaque(Self.ring(6, 2.82), depth: 1.1, y: -2.54,
                   face: gold, wall: 0xF39724, rim: ivory, width: 0.5)
        case .repair:
            let cross: [Section] = [[2.28, 2.28], [2.28, 6.6], [-2.28, 6.6], [-2.28, 2.28],
                                    [-6.6, 2.28], [-6.6, -2.28], [-2.28, -2.28], [-2.28, -6.6],
                                    [2.28, -6.6], [2.28, -2.28], [6.6, -2.28], [6.6, 2.28]]
            plaque(cross, depth: 3.9, face: 0x40EF9D, wall: 0x0F795B, rim: 0xCAFFEB, width: 0.72, star: true)
        case .attractor:
            func arch(_ radius: Double) -> [Section] {
                [Section(radius, -4.1)] + (0...6).map { i in
                    let a = Double(i) * .pi / 6
                    return Section(cos(a) * radius, 0.65 + sin(a) * radius)
                } + [Section(-radius, -4.1)]
            }
            plaque(arch(6.6) + arch(3.1).reversed(), depth: 4.1, face: 0xFF5869,
                   wall: 0x972B44, rim: 0xFFCED3, width: 0.6, ribbon: true)
            for x in [-4.85, 4.85] {
                let pole = Self.plate(1.84, 2.14, chamfer: 0.34).map { Section($0.x + x, $0.y) }
                belt(pole, bottom: -7.05, top: -4.1, wall: 0xB4D3EE, cap: steel, rim: 0xE2F9FF)
            }
        case .freeze:
            var star = [Section]()
            for i in 0..<6 {
                let a = .pi / 2 + Double(i) * .pi / 3
                let axis = Section(cos(a), sin(a)), cross = Section(-axis.y, axis.x)
                star.append(axis * 2.82 - cross * 1.63)
                star.append(axis * 5.85 - cross * 1.64)
                star.append(axis * 8.48)
                star.append(axis * 5.85 + cross * 1.64)
            }
            plaque(star, depth: 3.45, face: 0x82CBFF, wall: 0x255BB8, rim: 0xE4FAFF, width: 0.54, star: true)
            plaque(Self.ring(6, 3.28), depth: 1.5, y: -2.46, face: 0x2F73BA, wall: graphite, rim: 0xD5F9FF)
        case .emp:
            // An emitter between two curved waveguides, like the pulse chassis.
            gem(radius: 4.45, base: -5.7, top: 5.7, tint: 0xD68AFF, rim: 0xF9DFFF)
            for sign in [-1.0, 1.0] {
                func arc(_ radius: Double) -> [Section] {
                    (0...4).map { i in
                        let a = Double(i - 2) * 0.38
                        return Section(sign * cos(a), sign * sin(a)) * radius
                    }
                }
                plaque(arc(8.9) + arc(6.72).reversed(), depth: 2.9,
                       face: 0xC680FF, wall: 0x6533AA, rim: 0xF6CEFF, ribbon: true)
            }
        case .supply:
            let box = Self.plate(6.92, 5.3, chamfer: 1.55)
            belt(box, bottom: FieldLootFigure.supplyBase, top: 2.1, wall: graphite, cap: steel, rim: ice)
            belt(box, bottom: 2.1, top: 5.28, upper: 0.94, wall: 0x257CAD, cap: 0x499AC3, rim: cyan)
            let lock = Self.plate(2.42, 2.74, chamfer: 0.48).map { Section($0.x, $0.y + 0.55) }
            plaque(lock, depth: 0.9, y: -5.66, face: cyan, wall: 0x266691, rim: 0xD3FBFF)
        case .trophy, .largeTrophy:
            let large = kind == .largeTrophy
            let socket = Self.ring(6, large ? 9.7 : 7.8)
            belt(socket, bottom: large ? -9.6 : -8.0, top: -5.05, lower: 0.82,
                 wall: graphite, cap: steel, rim: ice)
            belt(socket, bottom: -5.05, top: -3.2, upper: 0.82, wall: amber, cap: gold, rim: ivory)
            gem(radius: large ? 6.5 : 5.2, base: -3.19, top: large ? 11.6 : 8.5, tint: gold, rim: ivory)
            if large {
                for s in [-1.0, 1.0] {
                    let fin: [Section] = [[4.45, -4.75], [8.4, -4.75], [11.5, 5.8], [8, 3.3]]
                    let shape = fin.map { Section($0.x * s, $0.y) }
                    plaque(s < 0 ? Array(shape.reversed()) : shape, depth: 2.9,
                           face: gold, wall: amber, rim: ivory, width: 0.54)
                }
            }
        case .cache:
            let pad = Self.plate(12.4, 9.1, chamfer: 4.5)
            belt(pad, bottom: -0.5, top: 2.9, upper: 0.94, wall: graphite, cap: steel, rim: ice, width: 0.56)
            belt(pad, bottom: 2.9, top: 4.9, lower: 0.74, upper: 0.65, wall: 0x223952, cap: graphite, rim: ice)
            belt(Self.plate(4.6, 1.65, chamfer: 1), bottom: 4.9, top: 5.35,
                 wall: 0x0BA9CF, cap: cyan, rim: 0xDCFFFF)
        }
    }
}
