/// Read-only model for a level-up card. Showing a choice must not roll a
/// branch, consume a level or change a mount on the live robot.
public struct ArmoryChoicePreview: Equatable, Sendable {
    public let choice: ArmoryChoice

    public var usesPatrolBonus: Bool {
        guard case .rankUp = choice.kind, let prior = previousWeapon else { return false }
        return prior.level + 2 == choice.level
    }

    public let previousWeapon: EquippedWeapon?
    public let weapon: EquippedWeapon?
    public let previousModule: ChassisModule?
    public let module: ChassisModule?

    public init(choice: ArmoryChoice, loadout: RobotLoadout?, chassis: ChassisBuild?) {
        self.choice = choice
        let current = choice.weapon.flatMap { loadout?.resolved($0, at: choice.slot) }
        previousWeapon = current
        switch choice.kind {
        case .equip(let weaponID, let slot):
            weapon = EquippedWeapon(weapon: weaponID, slot: slot)
        case .rankUp, .evolve:
            let evolution: EvolutionID?
            if case .evolve(_, let path) = choice.kind { evolution = path }
            else { evolution = nil }
            weapon = current.flatMap {
                EquippedWeapon(weapon: $0.weapon, slot: $0.slot, level: choice.level,
                               evolution: evolution, variant: $0.variant)
            }
        default:
            weapon = nil
        }

        let part = choice.chassisPart
        let mounted = part.flatMap { chassis?[$0] }
        previousModule = mounted
        module = part.flatMap {
            ChassisModule(part: $0, rank: choice.level, branch: choice.chassisBranch ?? mounted?.branch,
                          variant: mounted?.variant, finish: mounted?.finish)
        }
    }

    /// The first tap on Mk III opens a list. A shape is only known after the second tap.
    public var opensBranch: Bool {
        if case .module = choice.kind { return choice.level == ChassisBuild.branchRank }
        return false
    }

    public var title: String {
        switch choice.kind {
        case .module(let part): module?.rankDefinition?.name ?? part.displayName
        case .rankUp(let id): id.displayName
        default: choice.name
        }
    }

    public var summary: String { module?.rankDefinition?.summary ?? choice.summary }
    public var rarity: WeaponRarity? { weapon?.variantDefinition?.rarity ?? module?.edition?.rarity }

    /// Front-load the behaviour that distinguishes two choices. Full effects,
    /// restrictions and tuning values remain available in the expanded readout.
    public var highlight: String? {
        switch choice.kind {
        case .evolve(_, let path): evolutionHighlight(path)
        case .branch(let part, let branch): branchHighlight(part, branch)
        default: nil
        }
    }

    private func evolutionHighlight(_ path: EvolutionID) -> String {
        switch path {
        case .annihilator: "Плазма пробивает весь ряд и взрывается"
        case .needleline: "5 импульсов подряд пробивают до 4 целей"
        case .halo: "12 дронов на двух орбитах стреляют лазерами"
        case .wingpair: "2 дрона бьют залпом по одной цели"
        case .stormdome: "Цепные молнии по всему полю"
        case .circuitbreaker: "Разряды срывают таран и оглушают"
        case .carpet: "Залп ракет оставляет огонь на земле"
        case .skyguard: "Прямое попадание в воздухе наносит урон ×3,3"
        case .supernova: "Горящие враги взрываются при гибели"
        case .forgejet: "Струя огня следует за поворотом корпуса"
        case .cluster: "При взрыве мины разбрасывают заряды"
        case .trailmine: "До 8 тяжёлых мин на вашем пути"
        case .horizon: "Чёрная дыра взрывается каждые 6 с"
        case .anchorwell: "Стягивает наземных врагов в одну точку на 4,8 с"
        case .zero: "Замороженные цели получают на 50% больше урона"
        case .cryofork: "Два луча быстрее замораживают врагов"
        case .lance: "Удары с орбиты по группам врагов"
        case .longrail: "Дальний выстрел пробивает весь ряд"
        case .sawmill: "Большие пилы отскакивают от краёв экрана"
        case .relaySaw: "Диски ускоряются с каждым попаданием"
        case .goo: "Каждый враг, погибший в облаке, создаёт ещё одно"
        case .repairSwarm: "Рой чинит корпус до 6,6 ед. в секунду"
        case .triad: "Три заряда веером, по два скачка молнии"
        case .longcurve: "Четыре пробития, по три разряда"
        case .crossbelt: "Шесть стволов, 11 выстрелов за очередь"
        case .burstBelt: "3 короткие очереди по 3 выстрела"
        case .twinchamber: "Дополнительный выстрел с 60% урона"
        case .siegeSlug: "В приоритете открытый привод босса"
        case .barrage: "Второй взрыв накрывает соседний проход"
        case .pinpoint: "Точный удар по движущейся наземной цели"
        case .magstorm: "Вихрь швыряет врагов каждые 3 с"
        case .magRail: "Хватает одного врага и бросает по прямой"
        case .seismic: "6 разломов и 3 оглушающих кольца"
        case .faultline: "Удар по прямой оглушает и отбрасывает"
        case .returnshield: "Возвращает снаряд тому, кто выстрелил"
        }
    }

    private func branchHighlight(_ part: ChassisPart, _ branch: ChassisBranchID) -> String? {
        switch (part, branch) {
        case (.core, .a): "+30 прочности и ответный урон шипами"
        case (.core, .b): "Щит поглощает удар раз в 12 с"
        case (.core, .e): "Стоя на месте, получаете на 18% меньше урона"
        case (.legs, .a): "Давите врагов на ходу"
        case (.legs, .c): "Лёд, кислота и паутина больше не замедляют"
        case (.legs, .e): "Одна турбина вместо ног. Скорость +9%"
        case (.legs, .f): "Оглушает врага впереди и срывает таран"
        case (.legs, .g): "За роботом тянется хвост из 5 звеньев"
        case (.arms, .a): "Урон +18%, отбрасывание +50%"
        case (.arms, .b): "Время перезарядки −10%"
        case (.arms, .c): "Ещё 2 руки с автоматическими мини-пушками"
        case (.arms, .e): "Отталкивает до 3 врагов с пути"
        case (.head, .b): "Радиус сбора +50%, опыт +12%"
        case (.head, .e): "Взламывает врага и делает его союзником"
        case (.back, .c): "Парение защищает от огня, кислоты и паутины"
        case (.back, .g): "Поле под роботом замедляет врагов"
        case (.back, .h): "Отвлекает до 4 врагов и взрывается"
        case (.back, .j): "Ледяное поле замораживает целую группу"
        default: nil
        }
    }
}

public extension ArmoryChoicePreview {
    /// Snapshot of an offer for the 3D fitting window. This has no access to the
    /// battle's random stream or to equipment at any other socket.
    struct Projection: Equatable, Sendable {
        public let chassis: ChassisBuild
        public let loadout: RobotLoadout
        public let opensBranch: Bool
    }

    func projection(chassis: ChassisBuild, loadout: RobotLoadout, guide: EvolutionGuide?) -> Projection? {
        var next = chassis
        var kit = loadout
        if let weapon {
            var mounts = loadout.weapons
            if let index = mounts.firstIndex(where: { $0.slot == weapon.slot }) {
                guard mounts[index] == previousWeapon else { return nil }
                mounts[index] = weapon
            } else {
                guard previousWeapon == nil else { return nil }
                mounts.append(weapon)
            }
            guard let loaded = RobotLoadout(weapons: mounts) else { return nil }
            kit = loaded
        } else if let part = choice.chassisPart, let previousModule, chassis[part] == previousModule {
            if let module { next.fit(module) }
            else if opensBranch, let branch = guide?.branch(for: part),
                    let item = ChassisModule(part: part, rank: choice.level, branch: branch, finish: previousModule.finish) {
                next.fit(item)
            } else { return nil }
        } else { return nil }
        return Projection(chassis: next, loadout: kit, opensBranch: opensBranch)
    }
}

/// A demo of the first matching weapon. Only present a socket the current
/// battle explicitly offered. A preview must not invent a placement, spend
/// the level, advance the random stream, or silently pick the first button.
public extension ArmoryChoicePreview {
    struct Pair: Equatable, Sendable {
        public let first: EquippedWeapon
        public let second: EquippedWeapon
        public let loadout: RobotLoadout

        public var heading: Int { ArmoryChoicePreview.inspectionHeading(for: second.slot) }
    }

    /// Show the tool in profile, outside the torso as the wrist lifts.
    /// The two hands are mirrors in the projected image.
    static func inspectionHeading(for slot: MountSlot?) -> Int {
        switch slot {
        case .armL, .shL: 7
        case .armR, .shR: 5
        case .chest: 6
        case .back: 3
        case nil: 7
        }
    }

    static func openingPair(in loadout: RobotLoadout, offers: [ArmoryChoice]) -> Pair? {
        guard loadout.weapons.count == 1, let first = loadout.weapons.first else { return nil }
        let opposite: MountSlot? = switch first.slot {
        case .armL: .armR
        case .armR: .armL
        case .shL: .shR
        case .shR: .shL
        case .back, .chest: nil
        }
        let offered = offers.compactMap { choice -> MountSlot? in
            guard choice.isCopy, choice.level == 1, choice.weapon == first.weapon,
                  let slot = choice.slot, choice.addressedSlot == slot,
                  loadout[slot] == nil, first.weapon.canMount(in: slot) else { return nil }
            return slot
        }
        var copy = loadout
        guard let slot = offered.first(where: { $0 == opposite }) ?? offered.first,
              copy.equip(first.weapon, in: slot), let second = copy[slot] else { return nil }
        return Pair(first: first, second: second, loadout: copy)
    }
}
