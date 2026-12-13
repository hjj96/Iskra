import Foundation

public enum WorkshopAbilityTrial: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case stun, grenade, boomerang
    case projectileGuard = "guard"

    public var id: Self { self }

    public var title: String {
        switch self {
        case .stun: "Оглушение"
        case .grenade: "Гранатомёт"
        case .boomerang: "Лазерный бумеранг"
        case .projectileGuard: "Перехват снарядов"
        }
    }

    public var tip: String {
        switch self {
        case .stun: "Останьтесь лицом к Рогачу. Когда он готовит таран, удар шасси сорвёт разгон."
        case .grenade: "Смотрите на ромб на полу. Заряд летит по дуге, а «Двухтактный залп» добавляет второй взрыв в соседнем проходе."
        case .boomerang: "После броска сместитесь вбок. Треугольник возвращается к руке и может поразить врагов на обратной дуге."
        case .projectileGuard: "Останьтесь лицом к стрелку. Передняя створка погасит обычный снаряд и начнёт перезарядку."
        }
    }

    public var focus: BuildGoal {
        switch self {
        case .stun: .part(.legs, .f)
        case .grenade: .weapon(.grenadeLauncher)
        case .boomerang: .weapon(.trigon)
        case .projectileGuard: .weapon(.deflector)
        }
    }

    public var map: MapID { self == .projectileGuard ? WorkshopPracticeScenario.crossfire.map : .rust }

    public var seed: UInt64 {
        switch self {
        case .stun: 0x7374756e
        case .grenade: 0x6772656e
        case .boomerang: 0x74726967
        case .projectileGuard: WorkshopPracticeScenario.crossfire.seed
        }
    }

    public var duration: Double { self == .projectileGuard ? WorkshopPracticeScenario.crossfire.duration : 30 }

    public var blueprint: WorkshopBlueprint {
        switch self {
        case .stun: Self.interruption
        case .grenade: Self.lobbedFire
        case .boomerang: Self.returnRun
        case .projectileGuard: Self.guardPreset
        }
    }

    // The first three scenes mirror the original Workshop opening positions into
    // the native Y-up battle plane. The shield uses the authored Crossfire benchmark.
    var actors: [WorkshopAbilityActor] {
        let gunner = WorkshopAbilityActor(.gunner, 192, 120)
        return switch self {
        case .stun:
            [WorkshopAbilityActor(.charger, 16, -51, beginsCharging: true), WorkshopAbilityActor(.skitter, -20, -44), gunner]
        case .grenade:
            [WorkshopAbilityActor(.brute, 59, 40), WorkshopAbilityActor(.skitter, 84, 43), WorkshopAbilityActor(.skitter, 70, 61),
             WorkshopAbilityActor(.brute, 57, -43), WorkshopAbilityActor(.skitter, 89, -55), WorkshopAbilityActor(.skitter, 80, -26), gunner]
        case .boomerang:
            [WorkshopAbilityActor(.skitter, 154, -54), WorkshopAbilityActor(.skitter, -132, 78), gunner]
        case .projectileGuard:
            []
        }
    }

    private static let interruption = preset(
        number: 1, name: "Срыв атаки", modules: [(.head, 1, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 5, .f), (.back, 2, nil)],
        weapon: .blaster, slot: .armR, level: 1
    )

    private static let lobbedFire = preset(
        number: 2, name: "Навесной огонь", modules: [(.head, 1, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 1, nil), (.back, 1, nil)],
        weapon: .grenadeLauncher, slot: .armR, level: 8, evolution: .barrage
    )

    private static let returnRun = preset(
        number: 3, name: "Обратный ход", modules: [(.head, 2, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 4, .e), (.back, 1, nil)],
        weapon: .trigon, slot: .armR, level: 8, evolution: .triad
    )

    private static let guardPreset = preset(number: 4, name: "Заслон", modules: [], weapon: .deflector, slot: .chest, level: 7)

    private static func preset(number: UInt8, name: String, modules: [(ChassisPart, Int, ChassisBranchID?)],
                               weapon: WeaponID, slot: MountSlot, level: Int, evolution: EvolutionID? = nil) -> WorkshopBlueprint {
        var fitted = ChassisBuild()
        for (part, rank, branch) in modules {
            guard let module = ChassisModule(part: part, rank: rank, branch: branch) else {
                preconditionFailure("Invalid Workshop ability trial module")
            }
            fitted.fit(module)
        }
        let id = UUID(uuid: (0x49, 0x53, 0x4b, 0x52, 0x41, 0x54, 0x52, 0x49, 0x41, 0x4c, 0, 0, 0, 0, 0, number))
        guard let mount = EquippedWeapon(weapon: weapon, slot: slot, level: level, evolution: evolution),
              let loadout = RobotLoadout(weapons: [mount]),
              let blueprint = WorkshopBlueprint(id: id, name: name, loadout: loadout, chassis: fitted) else {
            preconditionFailure("Invalid Workshop ability trial preset")
        }
        return blueprint
    }
}

public struct WorkshopAbilityTrialResult: Equatable, Sendable {
    public let trial: WorkshopAbilityTrial
    public let didDemonstrate: Bool
}

struct WorkshopAbilityActor {
    let kind: EnemyKind
    let position: BattlePoint
    let beginsCharging: Bool

    init(_ kind: EnemyKind, _ x: Double, _ y: Double, beginsCharging: Bool = false) {
        self.kind = kind
        position = BattlePoint(x: x, y: y)
        self.beginsCharging = beginsCharging
    }
}
