import Foundation

public enum BattleHazardKind: String, Equatable, Sendable {
    case press, cryovent, fence, airlock, geyser, current
}

public enum BattleHazardPhase: String, Equatable, Sendable {
    case idle, warning, active
}

public struct BattleHazardState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: BattleHazardKind
    public let position: Vector2
    public let radius: Double
    public let phase: BattleHazardPhase
    public let progress: Double
    public let lane: BattleHazardLane?
    public let innerRadius: Double?
    public let current: BattleCurrentState?
}

public struct BattleCurrentState: Equatable, Sendable {
    public let heading: Double
    public let halfLength: Double
    public let halfWidth: Double

    var direction: BattlePoint { BattlePoint(angle: heading) }

    func contains(_ offset: BattlePoint) -> Bool {
        abs(offset.dot(direction)) <= halfLength && abs(offset.dot(direction.perpendicular)) <= halfWidth
    }

    func displacement(at progress: Double, activeDuration: Double, dt: Double) -> BattlePoint {
        let elapsed = progress * activeDuration
        let start = min(1, max(0, elapsed / 0.18))
        let end = min(1, max(0, (activeDuration - elapsed) / 0.18))
        let strength = start * start * (3 - 2 * start) * end * end * (3 - 2 * end)
        return direction * (76 * strength * dt)
    }
}

public struct BattleHazardLane: Equatable, Sendable {
    public let start: Vector2
    public let end: Vector2
    public let width: Double

    func contains(_ point: BattlePoint, padding: Double) -> Bool {
        let origin = BattlePoint(x: start.x, y: start.y)
        let edge = BattlePoint(x: end.x - start.x, y: end.y - start.y)
        let offset = point - origin
        let fraction = max(0, min(1, offset.dot(edge) / edge.dot(edge)))
        return (offset - edge * fraction).length < width / 2 + padding
    }
}

public enum BattleObstacleKind: String, Equatable, Sendable {
    case icewall, pipes, tank, kiosk, tower, billboard, crate, console, spire, pod, arch, sluicebank
}

public enum BattleObstacleShape: Equatable, Sendable {
    case circle(radius: Double)
    case rectangle(halfWidth: Double, halfDepth: Double)
    case posts(radius: Double, halfSpan: Double)
    func pushOut(_ offset: BattlePoint, radius: Double) -> BattlePoint {
        func pushPastPost(_ point: BattlePoint, x: Double, postRadius: Double) -> BattlePoint {
            let post = BattlePoint(x: x, y: 0)
            let offset = point - post
            let reach = postRadius + radius
            guard offset.length < reach else { return point }
            return post + offset.normalized(or: BattlePoint(x: 1, y: 0)) * reach
        }
        switch self {
        case .circle(let obstacleRadius):
            return pushPastPost(offset, x: 0, postRadius: obstacleRadius)
        case .posts(let postRadius, let halfSpan):
            let pastLeft = pushPastPost(offset, x: -halfSpan, postRadius: postRadius)
            return pushPastPost(pastLeft, x: halfSpan, postRadius: postRadius)
        case .rectangle(let halfWidth, let halfDepth):
            let nearest = BattlePoint(x: max(-halfWidth, min(halfWidth, offset.x)),
                                      y: max(-halfDepth, min(halfDepth, offset.y)))
            let separation = offset - nearest
            let distance = separation.length
            guard distance < radius else { return offset }
            if distance > 1e-8 { return nearest + separation * (radius / distance) }
            if halfWidth - abs(offset.x) <= halfDepth - abs(offset.y) {
                let edge = (halfWidth + radius) * (offset.x < 0 ? -1 : 1)
                return BattlePoint(x: edge, y: offset.y)
            }
            let edge = (halfDepth + radius) * (offset.y < 0 ? -1 : 1)
            return BattlePoint(x: offset.x, y: edge)
        }
    }
}

public struct BattleObstacleState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: BattleObstacleKind
    public let position: Vector2
    public let shape: BattleObstacleShape

    func pushOut(_ point: BattlePoint, radius: Double) -> BattlePoint {
        let center = BattlePoint(x: position.x, y: position.y)
        return center + shape.pushOut(point - center, radius: radius)
    }
}

struct BattleHazard {
    let id: Int
    let kind: BattleHazardKind
    let position: Vector2
    let offset: Double
    var angle = 0.0

    private var specification: (radius: Double, period: Double, warning: Double, impact: Double) {
        switch kind {
        case .press: (44, 4.4, 2.8, 3.6)
        case .cryovent: (72, 6.6, 4.0, 4.8)
        case .fence: (120, 5.2, 2.4, 3.2)
        case .airlock: (150, 7.2, 4.6, 5.4)
        case .geyser: (56, 6.2, 3.6, 4.5)
        case .current: (hypot(128, 56), 6.85, 3.6, 4.75)
        }
    }

    var radius: Double { specification.radius }
    var period: Double { specification.period }
    var warningAt: Double { specification.warning }
    var impactAt: Double { specification.impact }
    var innerRadius: Double? { kind == .airlock ? 30 : nil }
    var current: BattleCurrentState? {
        kind == .current ? BattleCurrentState(heading: angle, halfLength: 128, halfWidth: 56) : nil
    }

    var lane: BattleHazardLane? {
        guard kind == .fence else { return nil }
        let u = cos(angle) * radius
        let v = sin(angle) * radius
        return BattleHazardLane(start: Vector2(x: position.x - u, y: position.y - v),
                                end: Vector2(x: position.x + u, y: position.y + v), width: 14)
    }

    func state(at time: Double) -> BattleHazardState {
        let clock = (time + offset).truncatingRemainder(dividingBy: period)
        let phase: BattleHazardPhase
        let progress: Double
        if clock < warningAt {
            phase = .idle
            progress = clock / warningAt
        } else if clock < impactAt {
            phase = .warning
            progress = (clock - warningAt) / (impactAt - warningAt)
        } else {
            phase = .active
            progress = (clock - impactAt) / (period - impactAt)
        }
        return BattleHazardState(id: id, kind: kind, position: position, radius: radius,
                                 phase: phase, progress: progress, lane: lane, innerRadius: innerRadius, current: current)
    }

    func struck(from previousTime: Double, to time: Double) -> Bool {
        let correction = offset - impactAt + 1e-8
        return floor((previousTime + correction) / period) < floor((time + correction) / period)
    }
}

enum BattleWorld {
    static let rustHazards = hazards(
        entry: BattleHazard(id: 1, kind: .press, position: Vector2(x: 0, y: 188), offset: 2.12),
        cell: 760, chance: 0.42, seed: 501, routeX: -263...164, routeY: -677...92
    )
    static let cryoHazards = hazards(
        entry: BattleHazard(id: 1, kind: .cryovent, position: Vector2(x: 0, y: 178), offset: 3.05),
        cell: 740, chance: 0.45, seed: 612, routeX: -176...325, routeY: -679...120
    )
    static let neonHazards = hazards(
        entry: BattleHazard(id: 1, kind: .fence, position: Vector2(x: 0, y: 204), offset: 1.83),
        cell: 800, chance: 0.45, seed: 538, routeX: -231...442, routeY: -772...175
    )
    static let orbitHazards = hazards(
        entry: BattleHazard(id: 1, kind: .airlock, position: Vector2(x: 0, y: 195), offset: 4),
        cell: 820, chance: 0.42, seed: 649, routeX: -459...270, routeY: -787...198
    )
    static let hiveHazards = hazards(
        entry: BattleHazard(id: 1, kind: .geyser, position: Vector2(x: -28, y: 194), offset: 2.93),
        cell: 720, chance: 0.45, seed: 575, routeX: -352...176, routeY: -698...104
    )
    static let spillwayHazards = hazards(
        entry: BattleHazard(id: 1, kind: .current, position: Vector2(x: 0, y: 181), offset: 3.52),
        cell: 790, chance: 0.42, seed: 723, routeX: -422...260, routeY: -789...188
    )
    static let cryoObstacles = [
        BattleObstacleState(id: 1, kind: .icewall, position: Vector2(x: 59, y: 139), shape: .rectangle(halfWidth: 11, halfDepth: 54.68)),
        BattleObstacleState(id: 2, kind: .icewall, position: Vector2(x: 59, y: 241), shape: .rectangle(halfWidth: 11, halfDepth: 54.68)),
        BattleObstacleState(id: 3, kind: .icewall, position: Vector2(x: 193, y: 159), shape: .rectangle(halfWidth: 11, halfDepth: 54.68)),
        BattleObstacleState(id: 4, kind: .icewall, position: Vector2(x: 193, y: 263), shape: .rectangle(halfWidth: 11, halfDepth: 54.68)),
        BattleObstacleState(id: 5, kind: .pipes, position: Vector2(x: -91, y: 145), shape: .rectangle(halfWidth: 9, halfDepth: 53.44)),
        BattleObstacleState(id: 6, kind: .tank, position: Vector2(x: -104, y: 271), shape: .circle(radius: 25.72)),
    ]
    static let neonObstacles = [
        BattleObstacleState(id: 1, kind: .kiosk, position: Vector2(x: -52, y: 157), shape: .rectangle(halfWidth: 17, halfDepth: 13)),
        BattleObstacleState(id: 2, kind: .kiosk, position: Vector2(x: 52, y: 157), shape: .rectangle(halfWidth: 17, halfDepth: 13)),
        BattleObstacleState(id: 3, kind: .kiosk, position: Vector2(x: -52, y: 251), shape: .rectangle(halfWidth: 17, halfDepth: 13)),
        BattleObstacleState(id: 4, kind: .kiosk, position: Vector2(x: 52, y: 251), shape: .rectangle(halfWidth: 17, halfDepth: 13)),
        BattleObstacleState(id: 5, kind: .tower, position: Vector2(x: 261, y: 152), shape: .rectangle(halfWidth: 28.96, halfDepth: 23.72)),
        BattleObstacleState(id: 6, kind: .billboard, position: Vector2(x: 264, y: 250), shape: .posts(radius: 6, halfSpan: 28.0512)),
    ]
    static let orbitObstacles = [
        BattleObstacleState(id: 1, kind: .crate, position: Vector2(x: -101, y: 123), shape: .rectangle(halfWidth: 16, halfDepth: 34.96)),
        BattleObstacleState(id: 2, kind: .crate, position: Vector2(x: -101, y: 235), shape: .rectangle(halfWidth: 16, halfDepth: 34.96)),
        BattleObstacleState(id: 3, kind: .console, position: Vector2(x: -93, y: 323), shape: .rectangle(halfWidth: 22, halfDepth: 13)),
        BattleObstacleState(id: 4, kind: .crate, position: Vector2(x: 91, y: 117), shape: .rectangle(halfWidth: 16, halfDepth: 34.96)),
        BattleObstacleState(id: 5, kind: .crate, position: Vector2(x: 91, y: 236), shape: .rectangle(halfWidth: 16, halfDepth: 34.96)),
        BattleObstacleState(id: 6, kind: .console, position: Vector2(x: 87, y: 328), shape: .rectangle(halfWidth: 22, halfDepth: 13)),
    ]
    static let hiveObstacles = [
        BattleObstacleState(id: 1, kind: .spire, position: Vector2(x: -121, y: 148), shape: .circle(radius: 27.72)),
        BattleObstacleState(id: 2, kind: .spire, position: Vector2(x: -122, y: 265), shape: .circle(radius: 27.72)),
        BattleObstacleState(id: 3, kind: .pod, position: Vector2(x: -256, y: 220), shape: .circle(radius: 29.72)),
        BattleObstacleState(id: 4, kind: .arch, position: Vector2(x: 6, y: 327), shape: .posts(radius: 7, halfSpan: 36.96)),
        BattleObstacleState(id: 5, kind: .pod, position: Vector2(x: 83, y: 149), shape: .circle(radius: 29.72)),
        BattleObstacleState(id: 6, kind: .spire, position: Vector2(x: 124, y: 275), shape: .circle(radius: 27.72)),
    ]
    static let spillwayObstacles = [
        BattleObstacleState(id: 1, kind: .sluicebank, position: Vector2(x: -142, y: 181), shape: .rectangle(halfWidth: 13, halfDepth: 48)),
        BattleObstacleState(id: 2, kind: .sluicebank, position: Vector2(x: 142, y: 181), shape: .rectangle(halfWidth: 13, halfDepth: 48)),
        BattleObstacleState(id: 3, kind: .tank, position: Vector2(x: 187, y: 97), shape: .circle(radius: 25.72)),
        BattleObstacleState(id: 4, kind: .pipes, position: Vector2(x: 143, y: 306), shape: .rectangle(halfWidth: 9, halfDepth: 53.44)),
        BattleObstacleState(id: 5, kind: .console, position: Vector2(x: -59, y: 317), shape: .rectangle(halfWidth: 22, halfDepth: 13)),
    ]

    private static func hazards(entry: BattleHazard, cell: Double, chance: Double, seed: Int,
                                routeX: ClosedRange<Double>, routeY: ClosedRange<Double>) -> [BattleHazard] {
        var result = [entry]
        for row in -2...1 {
            for column in -2...1 where hash(column, row, seed: seed) <= chance {
                let x = (Double(column) + 0.18 + hash(column, row, seed: seed + 1) * 0.64) * cell
                let y = (Double(row) + 0.18 + hash(column, row, seed: seed + 2) * 0.64) * cell
                guard max(abs(x), abs(y)) <= Battle.halfArena - entry.radius, hypot(x, y) >= 340 else { continue }
                guard !(routeX.contains(x) && routeY.contains(y)) else { continue }
                let offset = hash(column, row, seed: seed + 3) * entry.period
                let angle = -hash(column, row, seed: seed + 4) * (entry.kind == .current ? 2 * .pi : .pi)
                result.append(BattleHazard(id: result.count + 1, kind: entry.kind, position: Vector2(x: x, y: -y),
                                           offset: offset, angle: angle))
            }
        }
        return result
    }

    static func hash(_ x: Int, _ y: Int, seed: Int) -> Double {
        var bits = (UInt32(truncatingIfNeeded: x) &* 374_761_393)
            ^ (UInt32(truncatingIfNeeded: y) &* 668_265_263)
            ^ (UInt32(seed + 1_013) &* 1_442_695_041)
        bits = (bits ^ (bits >> 13)) &* 1_274_126_177
        bits ^= bits >> 16
        return Double(bits) / 4_294_967_296
    }
}
