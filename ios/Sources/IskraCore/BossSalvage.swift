import Foundation

/// A single drive recovered from the Hammer in the Rust Wastes.
public enum BossSalvageMount: String, Codable, CaseIterable, Sendable {
    case arms
    case legs

    public var title: String {
        switch self {
        case .arms: "Руки"
        case .legs: "Ходовая"
        }
    }

    public var detail: String {
        switch self {
        case .arms: "Первое попадание по наземной цели после рывка пускает разлом вперёд."
        case .legs: "Рывок оставляет разлом с задержкой. При фазовом скачке разлом появляется у выхода."
        }
    }
}

public struct HammerCrackState: Equatable, Identifiable, Sendable {
    public let id: Int
    public let start: Vector2
    public let end: Vector2
    public let width: Double
    public let triggerTime: Double
    public let endTime: Double
}

struct HammerDriveCombat {
    private struct Crack {
        let state: HammerCrackState
        let damage: Double
        var struck = false

        func contains(_ unit: Unit) -> Bool {
            let start = BattlePoint(x: state.start.x, y: state.start.y)
            let line = BattlePoint(x: state.end.x, y: state.end.y) - start
            let offset = unit.position - start
            let along = min(1, max(0, offset.dot(line) / line.dot(line)))
            let gap = offset - line * along
            let limit = state.width / 2 + unit.radius
            return gap.dot(gap) <= limit * limit
        }
    }

    private var armsArmedUntil: Double?
    private var dashOrigin: BattlePoint?
    private var cracks: [Crack] = []
    private var nextID = 0

    var presentation: [HammerCrackState] { cracks.map(\.state) }

    mutating func beginDash(_ mount: BossSalvageMount, from origin: BattlePoint, at time: Double) {
        switch mount {
        case .arms: armsArmedUntil = time + 1.0
        case .legs: dashOrigin = origin
        }
    }

    mutating func resetArming() {
        armsArmedUntil = nil
        dashOrigin = nil
    }

    mutating func armHit(from start: BattlePoint, to end: BattlePoint, time: Double, power: Double) {
        guard let armsArmedUntil, time <= armsArmedUntil else { return }
        self.armsArmedUntil = nil
        append(from: start, to: end, width: 26, delay: 0.12, time: time, damage: 46 * power)
    }

    mutating func endDash(at position: BattlePoint, time: Double, power: Double) {
        guard let origin = dashOrigin else { return }
        dashOrigin = nil
        append(from: origin, to: position, width: 30, delay: 0.28, time: time, damage: 38 * power)
    }

    mutating func endBlink(at position: BattlePoint, heading: BattlePoint, time: Double, power: Double) {
        append(from: position - heading * 28, to: position, width: 30, delay: 0.28, time: time, damage: 38 * power)
    }

    private mutating func append(from start: BattlePoint, to end: BattlePoint, width: Double, delay: Double,
                                 time: Double, damage: Double) {
        guard (end - start).length >= 8 else { return }
        nextID += 1
        let state = HammerCrackState(id: nextID, start: start.vector, end: end.vector, width: width,
                                    triggerTime: time + delay, endTime: time + delay + 0.36)
        cracks.append(Crack(state: state, damage: damage))
    }

    mutating func advance(to time: Double, units: [Unit]) -> [(index: Int, damage: Double)] {
        guard !cracks.isEmpty else { return [] }
        var hits: [(index: Int, damage: Double)] = []
        for index in cracks.indices where !cracks[index].struck && cracks[index].state.triggerTime <= time {
            cracks[index].struck = true
            let crack = cracks[index]
            for target in units.indices {
                let unit = units[target]
                guard unit.health > 0, unit.phaseUntil <= time, !unit.isFieldCache, unit.serpentJoint == nil,
                      unit.kind?.isAirborne != true, crack.contains(unit) else { continue }
                hits.append((target, crack.damage))
            }
        }
        cracks.removeAll { $0.state.endTime <= time }
        return hits
    }
}

public enum SnakeSalvageMount: String, Codable, CaseIterable, Sendable {
    case legs, back

    public var title: String { self == .legs ? "Ходовая" : "Спина" }

    public var detail: String {
        switch self {
        case .legs: "После рывка хвост бьёт по земле за роботом, отбрасывает врагов и ослабляет их броню."
        case .back: "Спинной модуль выпускает кислотный заряд. При попадании он ослабляет броню врагов в области."
        }
    }
}

public struct SnakeDriveStrike: Identifiable, Equatable, Sendable {
    public let id: Int
    public let mount: SnakeSalvageMount
    public let origin: Vector2
    public let target: Vector2
    public let heading: Double
    public let radius: Double
    public let halfAngle: Double
    public let startedAt: Double
    public let hitsAt: Double
    public let endsAt: Double
    public let ignited: Bool

    func contains(_ point: BattlePoint, padding: Double) -> Bool {
        let center = mount == .legs ? origin : target
        let offset = point - BattlePoint(x: center.x, y: center.y)
        let distance = offset.length
        guard distance <= radius + padding else { return false }
        return mount == .back || distance < 1e-8 ||
            offset.dot(BattlePoint(angle: heading)) >= distance * cos(halfAngle)
    }
}

struct SnakeDriveCombat {
    private(set) var strike: SnakeDriveStrike?
    private var nextBackAt = 0.0
    private var applied = false
    private var nextID = 0

    mutating func clearStrike() { strike = nil }

    mutating func lash(from origin: BattlePoint, facing: BattlePoint, at time: Double, ignited: Bool = false) {
        let rear = facing * -1
        launch(.legs, from: origin, toward: origin + rear * 80, heading: rear.direction,
               radius: 80, halfAngle: .pi * 0.49, delay: 0.14, at: time, ignited: ignited)
    }

    func canLaunchBack(at time: Double) -> Bool { time >= nextBackAt }

    mutating func fire(from origin: BattlePoint, toward target: BattlePoint, at time: Double) {
        let heading = (target - origin).direction
        let delay = max(0.18, (target - origin).length / 460)
        launch(.back, from: origin, toward: target, heading: heading, radius: 32, halfAngle: .pi, delay: delay, at: time)
        nextBackAt = time + 4.5
    }

    private mutating func launch(_ mount: SnakeSalvageMount, from origin: BattlePoint, toward target: BattlePoint,
                                 heading: Double, radius: Double, halfAngle: Double, delay: Double, at time: Double,
                                 ignited: Bool = false) {
        nextID += 1
        strike = SnakeDriveStrike(id: nextID, mount: mount, origin: origin.vector, target: target.vector,
                                 heading: heading, radius: radius, halfAngle: halfAngle, startedAt: time,
                                 hitsAt: time + delay, endsAt: time + delay + 0.34, ignited: ignited)
        applied = false
    }

    mutating func takeImpact(at time: Double) -> SnakeDriveStrike? {
        guard let strike else { return nil }
        if time >= strike.endsAt {
            self.strike = nil
            return nil
        }
        guard !applied, time >= strike.hitsAt else { return nil }
        applied = true
        return strike
    }
}
