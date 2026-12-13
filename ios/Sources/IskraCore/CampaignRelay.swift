import Foundation

public enum CampaignRelayReward: String, CaseIterable, Equatable, Sendable {
    case strike, repair, overdrive, surge, cache

    public var shortName: String {
        switch self {
        case .strike: "Удар с орбиты"
        case .repair: "Ремонт +40%"
        case .overdrive: "Заряд +60%"
        case .surge: "Урон +25%"
        case .cache: "Тайник лома"
        }
    }

    public var name: String {
        switch self {
        case .strike: "Орбитальный удар"
        case .repair: "Ремонтный пакет"
        case .overdrive: "Перегрузка реактора"
        case .surge: "Энергосеть"
        case .cache: "Тайник лома"
        }
    }

    public var accentHex: UInt32 {
        switch self {
        case .strike: 0xC7B1FF
        case .repair: 0x71FFC3
        case .overdrive: 0xFF80BD
        case .surge: 0x6AE6FF
        case .cache: 0xFFD36B
        }
    }

    static func roll(healthFraction: Double, overdriveActive: Bool, using roll: Double) -> Self {
        let repair = healthFraction < 0.5 ? 4.0 : healthFraction < 0.9 ? 1.5 : 0.2
        let weights = [3.0, repair, overdriveActive ? 0.2 : 2, 2.5, 1.5]
        var target = max(0, min(1, roll)) * weights.reduce(0, +)
        for (reward, weight) in zip(allCases, weights) {
            if target < weight { return reward }
            target -= weight
        }
        return .cache
    }
}

public enum CampaignRelayPhase: String, Equatable, Sendable {
    case idle, capturing, captured, offline
}

public struct CampaignRelayStrikeState: Equatable, Sendable {
    public let radius: Double
    public let progress: Double
    public let hasImpacted: Bool
}

public struct CampaignRelayState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let position: Vector2
    public let phase: CampaignRelayPhase
    public let reward: CampaignRelayReward
    public let radius: Double
    public let remaining: Double
    public let progress: Double
    public let opacity: Double
    public let strike: CampaignRelayStrikeState?
}

enum CampaignRelayEvent: Equatable {
    case defenders(at: BattlePoint, count: Int)
    case captured(at: BattlePoint, reward: CampaignRelayReward)
    case strike(at: BattlePoint)
}

struct CampaignRelay {
    static let radius = 84.0
    static let holdDuration = 5.5
    static let lifetime = 42.0
    static let strikeRadius = 330.0
    static let strikeWarning = 0.55
    static let strikeTail = 0.70

    struct Station {
        let id: Int
        let position: BattlePoint
        let reward: CampaignRelayReward
        var age = 0.0
        var progress = 0.0
        var defenderDelay = 1.2
        var phase = CampaignRelayPhase.idle
        var timeAfterCompletion = 0.0
        var strikeFired = false

        var snapshot: CampaignRelayState {
            let opacity: Double = switch phase {
            case .idle, .capturing: min(1, age / 0.4)
            case .captured: max(0, min(1, (3 - timeAfterCompletion) / 0.65))
            case .offline: max(0, 1 - timeAfterCompletion / 1.2)
            }
            var strike: CampaignRelayStrikeState?
            if phase == .captured, reward == .strike, timeAfterCompletion < CampaignRelay.strikeWarning + CampaignRelay.strikeTail {
                let progress = strikeFired ? (timeAfterCompletion - CampaignRelay.strikeWarning) / CampaignRelay.strikeTail
                    : timeAfterCompletion / CampaignRelay.strikeWarning
                strike = CampaignRelayStrikeState(radius: CampaignRelay.strikeRadius, progress: max(0, min(1, progress)),
                                                hasImpacted: strikeFired)
            }
            return CampaignRelayState(id: id, position: position.vector, phase: phase, reward: reward, radius: CampaignRelay.radius,
                                      remaining: max(0, CampaignRelay.lifetime - age), progress: progress, opacity: opacity, strike: strike)
        }
    }

    private(set) var spawnDelay = 70.0
    var station: Station?
    private(set) var capturedCount = 0
    private(set) var surgeUntil = 0.0

    mutating func advance(
        dt: Double, elapsed: Double, position: BattlePoint, hasBoss: Bool, healthFraction: Double, overdriveActive: Bool,
        random: () -> Double, issueID: () -> Int, canPlace: (BattlePoint) -> Bool
    ) -> [CampaignRelayEvent] {
        if var active = station {
            let events = advanceStation(&active, dt: dt, elapsed: elapsed, position: position)
            let expired = active.phase == .captured && active.timeAfterCompletion > 3
                || active.phase == .offline && active.timeAfterCompletion > 1.2
            station = expired ? nil : active
            return events
        }
        spawnDelay -= dt
        guard spawnDelay <= 1e-8 else { return [] }
        guard !hasBoss, elapsed <= 1_160 else {
            spawnDelay = 6
            return []
        }
        for _ in 0..<12 {
            let direction = BattlePoint(angle: random() * 2 * .pi)
            let candidate = position + direction * (400 + random() * 140)
            if canPlace(candidate) {
                let reward = CampaignRelayReward.roll(healthFraction: healthFraction, overdriveActive: overdriveActive, using: random())
                station = Station(id: issueID(), position: candidate, reward: reward)
                spawnDelay = 75 + random() * 25
                return []
            }
        }
        spawnDelay = 3
        return []
    }

    private mutating func advanceStation(_ active: inout Station, dt: Double, elapsed: Double,
                                         position: BattlePoint) -> [CampaignRelayEvent] {
        active.age += dt
        switch active.phase {
        case .captured, .offline:
            active.timeAfterCompletion += dt
            if active.phase == .captured, active.reward == .strike, !active.strikeFired,
               active.timeAfterCompletion + 1e-8 >= Self.strikeWarning {
                active.strikeFired = true
                return [.strike(at: active.position)]
            }
            return []
        case .idle, .capturing: break
        }
        guard (position - active.position).length < Self.radius else {
            active.progress = max(0, active.progress - dt / 16)
            active.phase = active.age > Self.lifetime + 1e-8 ? .offline : .idle
            return []
        }
        active.phase = .capturing
        active.progress = min(1, active.progress + dt / Self.holdDuration)
        active.defenderDelay -= dt
        var events = [CampaignRelayEvent]()
        if active.defenderDelay <= 1e-8 {
            active.defenderDelay = 2
            let count = 3 + min(4, Int(elapsed / 240))
            events.append(.defenders(at: active.position, count: count))
        }
        if active.progress + 1e-8 >= 1 {
            active.progress = 1
            active.phase = .captured
            capturedCount += 1
            if active.reward == .surge { surgeUntil = elapsed + 30 }
            events.append(.captured(at: active.position, reward: active.reward))
        }
        return events
    }
}
