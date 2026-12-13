import Foundation

public enum EnemyVariant: String, Codable, Hashable, CaseIterable, Sendable {
    case ice, acid, shield, blink, volatile

    public var name: String {
        switch self {
        case .ice: "Ледяной"
        case .acid: "Кислотный"
        case .shield: "Щитовой"
        case .blink: "Фазовый"
        case .volatile: "Взрывной"
        }
    }

    public var description: String {
        switch self {
        case .ice: "Плюётся ледяными сгустками: попадание на 1,6 с замедляет робота."
        case .acid: "Погибая, оставляет лужу кислоты — она жжёт робота."
        case .shield: "Под энергощитом: сначала пробейте щит, потом корпус."
        case .blink: "Прыгает сквозь пространство и за два-три скачка оказывается рядом."
        case .volatile: "Через полсекунды после гибели взрывается — задевает и робота, и своих."
        }
    }

    public var accentHex: UInt32 {
        switch self {
        case .ice: 0x4FC3FF
        case .acid: 0x7DFF3A
        case .shield: 0xFFD23F
        case .blink: 0xB56BFF
        case .volatile: 0xFFF1C8
        }
    }

    static func canAppear(on kind: EnemyKind) -> Bool {
        switch kind {
        case .skitter, .brute, .mini, .charger, .gunner, .splitter, .spitter: true
        default: false
        }
    }

    static func chance(elapsed: Double, alert: Double) -> Double {
        min(0.22, max(0, (elapsed / 60 - 1.5) * 0.015)) * (1 + max(0, alert - 1) * 0.25)
    }

    static func weights(on map: MapID) -> [(EnemyVariant, Double)] {
        switch map {
        case .rust, .spillway:
            [(.volatile, 3), (.shield, 3), (.ice, 1.5), (.acid, 1), (.blink, 1)]
        case .neon:
            [(.blink, 3), (.ice, 3), (.shield, 1.5), (.volatile, 1), (.acid, 1)]
        case .hive:
            [(.acid, 3), (.volatile, 2.5), (.blink, 1.5), (.shield, 1), (.ice, 1)]
        case .cryo:
            [(.ice, 3.5), (.shield, 2.5), (.volatile, 1.5), (.blink, 1), (.acid, 0.5)]
        case .orbit:
            [(.blink, 3), (.volatile, 2.5), (.shield, 2), (.ice, 1), (.acid, 1)]
        }
    }

    static func roll(for kind: EnemyKind, map: MapID, elapsed: Double, alert: Double, eligible: Bool,
                     random: () -> Double) -> Self? {
        guard eligible, canAppear(on: kind) else { return nil }
        let probability = chance(elapsed: elapsed, alert: alert)
        guard probability > 0, random() < probability else { return nil }
        let table = weights(on: map)
        var remainder = random() * table.reduce(0) { $0 + $1.1 }
        for (variant, weight) in table {
            if remainder < weight { return variant }
            remainder -= weight
        }
        return table.last?.0
    }
}

public struct EnemyVariantState: Equatable, Sendable {
    public let kind: EnemyVariant
    public let shieldFraction: Double
    public let isShieldFlashing: Bool
}

enum EnemyVariantAction: Equatable {
    case frostShot
    case blink(distance: Double)
}

struct EnemyVariantRuntime {
    let kind: EnemyVariant
    private let maxShield: Double
    private(set) var shield: Double
    private(set) var cooldown: Double
    private var flashUntil = 0.0

    init(_ kind: EnemyVariant, maxHealth: Double, cooldown: Double) {
        self.kind = kind
        self.cooldown = cooldown
        maxShield = kind == .shield ? maxHealth * 0.7 + 6 : 0
        shield = maxShield
    }

    func snapshot(at time: Double) -> EnemyVariantState {
        EnemyVariantState(kind: kind, shieldFraction: maxShield > 0 ? shield / maxShield : 0, isShieldFlashing: flashUntil > time)
    }

    mutating func absorb(_ damage: Double, at time: Double) -> (damage: Double, broke: Bool) {
        guard shield > 0, damage > 0 else { return (damage, false) }
        let overflow = damage - shield
        shield = max(0, -overflow)
        flashUntil = time + 0.12
        return (max(0, overflow) * 0.5, shield == 0)
    }

    mutating func action(dt: Double, distance: Double, visible: Bool, random: () -> Double) -> EnemyVariantAction? {
        guard kind == .ice || kind == .blink else { return nil }
        cooldown -= dt
        guard cooldown <= 1e-8 else { return nil }
        if kind == .ice {
            guard distance <= 360, visible else {
                cooldown = 0.5
                return nil
            }
            cooldown = 2.6 + random()
            return .frostShot
        }
        guard (110...460).contains(distance) else {
            cooldown = 0.4
            return nil
        }
        cooldown = 2.2 + random() * 1.2
        return .blink(distance: min(130, distance - 60))
    }
}

struct EnemyVariantField {
    let id: Int
    let kind: EnemyVariant
    let center: BattlePoint
    let radius: Double
    let damage: Double
    let started: Double
    let ends: Double
    private(set) var nextPulse: Double
    private(set) var detonated = false

    init?(id: Int, kind: EnemyVariant, center: BattlePoint, radius actorRadius: Double, damage actorDamage: Double, time: Double) {
        guard kind == .acid || kind == .volatile else { return nil }
        self.id = id
        self.kind = kind
        self.center = center
        started = time
        if kind == .acid {
            radius = 20 + actorRadius
            damage = actorDamage * 0.6
            ends = time + 3.2
            nextPulse = time
        } else {
            radius = 44 + actorRadius
            damage = actorDamage * 1.6
            ends = time + 0.85
            nextPulse = time + 0.55
        }
    }

    mutating func pulse(at time: Double) -> Bool {
        guard !detonated, time + 1e-8 >= nextPulse, time <= ends + 1e-8 else { return false }
        if kind == .acid { nextPulse = time + 0.5 }
        else { detonated = true }
        return true
    }
}
