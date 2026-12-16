import Foundation

public enum WorkshopAbilityTrial: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case stun, grenade, pairedFlame, cyclone, fireworks, prism
    case twinVolt = "boomerang"
    case projectileGuard = "guard"

    public var id: Self { self }

    public static let batteries: [Self] = [.pairedFlame, .cyclone, .fireworks, .twinVolt, .prism]
    public var isBattery: Bool { Self.batteries.contains(self) }

    public var title: String {
        switch self {
        case .pairedFlame: "Двойное пламя"
        case .cyclone: "Четыре минигана"
        case .fireworks: "Фейерверк"
        case .stun: "Оглушение"
        case .grenade: "Гранатомёт"
        case .twinVolt: "Электрический шторм"
        case .prism: "Два бластера"
        case .projectileGuard: "Перехват снарядов"
        }
    }

    public var tip: String {
        switch self {
        case .pairedFlame: "Два огнемёта в руках. Ведите толпу между струями."
        case .cyclone: "Два минигана на плечах и два в руках. Держите тяжёлые цели перед собой."
        case .fireworks: "Одна установка бьёт по земле, вторая перехватывает дронов. Сведите обе группы в один сектор."
        case .stun: "Останьтесь лицом к Рогачу. Когда он готовит таран, удар шасси сорвёт разгон."
        case .grenade: "Смотрите на ромб на полу. Заряд летит по дуге, а «Двухтактный залп» добавляет второй взрыв в соседнем проходе."
        case .twinVolt: "Рука выпускает три заряда веером, плечо запускает шаровую молнию. Соберите врагов в цепочку."
        case .prism: "Слева плазма разрывается в толпе. Справа пять быстрых импульсов прошивают строй. Ведите врагов в одну линию."
        case .projectileGuard: "Останьтесь лицом к стрелку. Передняя створка погасит обычный снаряд и начнёт перезарядку."
        }
    }

    public var focus: BuildGoal {
        switch self {
        case .pairedFlame: .weapon(.flamer)
        case .cyclone: .weapon(.beltgun)
        case .fireworks: .weapon(.missiles)
        case .stun: .part(.legs, .f)
        case .grenade: .weapon(.grenadeLauncher)
        case .twinVolt: .weapon(.volt)
        case .prism: .weapon(.blaster)
        case .projectileGuard: .weapon(.deflector)
        }
    }

    public var map: MapID { self == .projectileGuard ? WorkshopPracticeScenario.crossfire.map : .rust }

    public var seed: UInt64 {
        switch self {
        case .pairedFlame: 0x687461
        case .cyclone: 0x72746f
        case .fireworks: 0x666972
        case .stun: 0x7374756e
        case .grenade: 0x6772656e
        case .twinVolt: 0x74726967
        case .prism: 0x70726973
        case .projectileGuard: WorkshopPracticeScenario.crossfire.seed
        }
    }

    public var duration: Double { self == .projectileGuard ? WorkshopPracticeScenario.crossfire.duration : 30 }

    public var blueprint: WorkshopBlueprint {
        switch self {
        case .stun: Self.interruption
        case .grenade: Self.lobbedFire
        case .twinVolt: Self.storm
        case .prism: Self.light
        case .pairedFlame: Self.flame
        case .cyclone: Self.rotary
        case .fireworks: Self.celebration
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
        case .twinVolt:
            [WorkshopAbilityActor(.brute, 137, -18), WorkshopAbilityActor(.skitter, 177, -61),
             WorkshopAbilityActor(.skitter, 186, -8), WorkshopAbilityActor(.skitter, 226, -40),
             WorkshopAbilityActor(.brute, 149, 78), WorkshopAbilityActor(.brute, 182, 45),
             WorkshopAbilityActor(.skitter, 228, 70), gunner]
        case .pairedFlame, .cyclone, .fireworks, .prism:
            batteryWave(0)
        case .projectileGuard:
            []
        }
    }

    /// Alternate a line, crescent, wedge and two loose packs. Reversing the
    /// approach between waves lets the player test a plate under crossfire.
    func batteryWave(_ wave: Int) -> [WorkshopAbilityActor] {
        let approach = self == .fireworks ? -0.28 : self == .pairedFlame ? -0.23 : -0.34
        let angle = [approach, -1.2, 2.74, 1.3, -2.52, -0.5, 1.86, 0.22][wave % 8]
        let distance: Double = self == .pairedFlame ? 105 : 164
        var line = [WorkshopAbilityActor]()
        let wing = wave < 3 ? 3 : wave < 6 ? 4 : 5
        for i in -wing...wing {
            let outer = abs(i) >= 2
            let type: EnemyKind
            if self == .fireworks && outer { type = .drone }
            else if wave >= 3 && i == -wing { type = .gunner }
            else if i == 0 || !outer { type = .brute }
            else { type = .skitter }
            let x: Double, y: Double
            let a = Double(i)
            switch wave % 4 {
            case 1:
                x = distance + 36 - 3.2 * a * a
                y = a * 34
            case 2:
                x = distance + abs(a) * 22
                y = a * 24
            case 3:
                x = distance + (i.isMultiple(of: 2) ? 41 : 0)
                y = a * 21 + (i == 0 ? 0 : (i < 0 ? -34 : 34))
            default:
                x = distance + (outer ? 27 : 0)
                y = a * 31
            }
            line.append(WorkshopAbilityActor(type, cos(angle)*x - sin(angle)*y, sin(angle)*x + cos(angle)*y))
        }
        return line
    }

    private static let interruption = preset(
        number: 1, name: "Срыв атаки", modules: [(.head, 1, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 5, .f), (.back, 2, nil)],
        weapon: .blaster, slot: .armR, level: 1
    )

    private static let lobbedFire = preset(
        number: 2, name: "Навесной огонь", modules: [(.head, 1, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 1, nil), (.back, 1, nil)],
        weapon: .grenadeLauncher, slot: .armR, level: 8, evolution: .barrage
    )

    private static let storm = preset(
        number: 3, name: "Шторм", modules: [(.head, 2, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 4, .e), (.back, 1, nil)],
        weapon: .volt, slot: .armR, level: 8, evolution: .triad, others: [(.shL, .longcurve)]
    )

    private static let light = preset(
        number: 8, name: "Призма", modules: [(.head, 1, nil), (.core, 2, nil), (.arms, 2, nil), (.legs, 4, .b)],
        weapon: .blaster, slot: .armL, level: 8, evolution: .annihilator, others: [(.armR, .needleline)]
    )

    private static let guardPreset = preset(number: 4, name: "Заслон", modules: [], weapon: .deflector, slot: .chest, level: 7)

    private static let flame = preset(
        number: 5, name: "Две руки", modules: [(.head, 1, nil), (.core, 3, .b), (.arms, 2, nil), (.legs, 2, nil)],
        weapon: .flamer, slot: .armL, level: 8, evolution: .forgejet, others: [(.armR, .forgejet)]
    )
    private static let rotary = preset(
        number: 6, name: "Ураган", modules: [(.core, 3, .a), (.arms, 2, nil), (.legs, 3, .a)],
        weapon: .beltgun, slot: .armR, level: 8, evolution: .crossbelt,
        others: [(.shL, .crossbelt), (.armL, .crossbelt), (.shR, .crossbelt)]
    )
    private static let celebration = preset(
        number: 7, name: "Парный залп", modules: [(.head, 2, nil), (.core, 2, nil), (.arms, 1, nil), (.legs, 4, .d)],
        weapon: .missiles, slot: .shL, level: 8, evolution: .carpet, others: [(.shR, .skyguard)]
    )

    private static func preset(number: UInt8, name: String, modules: [(ChassisPart, Int, ChassisBranchID?)],
                               weapon: WeaponID, slot: MountSlot, level: Int, evolution: EvolutionID? = nil,
                               others: [(MountSlot, EvolutionID)] = []) -> WorkshopBlueprint {
        var fitted = ChassisBuild()
        for (part, rank, branch) in modules {
            guard let module = ChassisModule(part: part, rank: rank, branch: branch) else {
                preconditionFailure("Invalid Workshop ability trial module")
            }
            fitted.fit(module)
        }
        let id = UUID(uuid: (0x49, 0x53, 0x4b, 0x52, 0x41, 0x54, 0x52, 0x49, 0x41, 0x4c, 0, 0, 0, 0, 0, number))
        let attachments: [(MountSlot, EvolutionID?)] = [(slot, evolution)] + others.map { ($0.0, Optional($0.1)) }
        let mounts = attachments.compactMap { EquippedWeapon(weapon: weapon, slot: $0.0, level: level, evolution: $0.1) }
        guard mounts.count == attachments.count, let loadout = RobotLoadout(weapons: mounts),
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
