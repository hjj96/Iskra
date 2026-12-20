import Foundation

/// A finished Workshop robot. Opening one makes an editable copy of its blueprint.
public struct WorkshopReadyBuild: Identifiable, Sendable {
    public let id: ChassisFinish
    public let blueprint: WorkshopBlueprint
    public let map: MapID
    public let summary: String

    public static let catalog: [Self] = [
        preset(.tank, number: 1, name: "Бастион", robot: .goliath, map: .rust,
               summary: "Гусеницы, тяжёлая броня и крупнокалиберная пушка держат переднюю линию.",
               modules: [(.head, 3, .a), (.core, 5, .a), (.arms, 5, .a), (.legs, 5, .a), (.back, 2, nil)],
               weapons: [(.cannon, .armL, 8), (.beltgun, .armR, 4)]),
        preset(.rocket, number: 2, name: "Ракета", robot: .iskra, map: .orbit,
               summary: "Плечевые ракеты и дроны ведут огонь, пока монотурбина уводит робота из-под удара.",
               modules: [(.head, 3, .c), (.core, 2, nil), (.arms, 3, .b), (.legs, 4, .e), (.back, 4, .c)],
               weapons: [(.missiles, .shR, 8), (.drones, .shL, 4)]),
        preset(.snake, number: 3, name: "Змея", robot: .iskra, map: .hive,
               summary: "Сегментный хвост ведёт робота вдоль толпы. Пила сильнее бьёт врагов, чью броню разъел нанорой.",
               modules: [(.head, 3, .b), (.core, 2, nil), (.arms, 2, nil), (.legs, 4, .g), (.back, 1, nil)],
               weapons: [(.nanites, .back, 8), (.saw, .armL, 4)]),
        preset(.fire, number: 4, name: "Феникс", robot: .pepel, map: .rust,
               summary: "Огнемёт выжигает проход вблизи, а щит реактора взрывается при пробое.",
               modules: [(.head, 3, .a), (.core, 4, .b), (.arms, 3, .a), (.legs, 2, nil), (.back, 2, nil)],
               weapons: [(.flamer, .armL, 8)]),
        preset(.pulse, number: 5, name: "Импульс", robot: .razryad, map: .cryo,
               summary: "Сквозная рама несёт ударный боёк. Волна оглушает врагов и подрывает мины, которых касается.",
               modules: [(.head, 3, .c), (.core, 4, .c), (.arms, 4, .e), (.legs, 2, nil), (.back, 1, nil)],
               weapons: [(.shock, .chest, 8), (.mines, .back, 4)]),
        preset(.speed, number: 6, name: "Стриж", robot: .osa, map: .neon,
               summary: "Лёгкое шасси срывает атаки рывком. Бластер «Вольт» проводит разряд по цепочке врагов.",
               modules: [(.head, 3, .a), (.core, 1, nil), (.arms, 2, nil), (.legs, 4, .f), (.back, 0, nil)],
               weapons: [(.volt, .armR, 8), (.blaster, .armL, 4)]),
    ]

    /// Alternate fit in the Bastion card. Uses the Snake's complete leg module and its finish.
    public static let bastionSnake: Self = {
        guard let tank = catalog.first(where: { $0.id == .tank }),
              let snake = catalog.first(where: { $0.id == .snake }),
              let rack = catalog.first(where: { $0.id == .rocket })?.blueprint.loadout[.shR],
              let nanites = snake.blueprint.loadout[.back],
              let loadout = RobotLoadout(weapons: tank.blueprint.loadout.weapons + [rack, nanites]) else {
            preconditionFailure("Invalid Bastion Snake equipment")
        }
        var chassis = tank.blueprint.chassis
        chassis.fit(snake.blueprint.chassis[.legs])
        let id = UUID(uuid: (0x49, 0x53, 0x4b, 0x52, 0x41, 0x42, 0x55, 0x49, 0x4c, 0x44, 0, 0, 0, 0, 0, 7))
        guard let blueprint = WorkshopBlueprint(id: id, name: "Бастион с хвостом", robot: tank.blueprint.robot,
                                                loadout: loadout, chassis: chassis) else {
            preconditionFailure("Invalid Bastion Snake blueprint")
        }
        return Self(id: .tank, blueprint: blueprint, map: tank.map,
                    summary: "На руках «Бастиона» стоят пушка и пулемёт, на плече — ракеты, за спиной — нанорой. Гусеницы заменяет сегментный хвост «Змеи».")
    }()

    private static func preset(
        _ finish: ChassisFinish, number: UInt8, name: String, robot: RobotID, map: MapID, summary: String,
        modules: [(ChassisPart, Int, ChassisBranchID?)], weapons: [(WeaponID, MountSlot, Int)]
    ) -> Self {
        let blueprint = makeBlueprint(number: number, name: name, robot: robot,
                                      modules: modules, weapons: weapons, finish: { _ in finish })
        return Self(id: finish, blueprint: blueprint, map: map, summary: summary)
    }

    fileprivate static func makeBlueprint(
        number: UInt8, name: String, robot: RobotID,
        modules: [(ChassisPart, Int, ChassisBranchID?)], weapons: [(WeaponID, MountSlot, Int)],
        finish: (ChassisPart) -> ChassisFinish?
    ) -> WorkshopBlueprint {
        let parts = modules.map { part, rank, branch in
            guard let module = ChassisModule(part: part, rank: rank, branch: branch, finish: finish(part)) else {
                preconditionFailure("Invalid ready build module: \(name), \(part)")
            }
            return module
        }
        let mounts = weapons.map { weapon, slot, level in
            guard let equipped = EquippedWeapon(weapon: weapon, slot: slot, level: level) else {
                preconditionFailure("Invalid ready build mount: \(name), \(weapon), \(slot)")
            }
            return equipped
        }
        let id = UUID(uuid: (0x49, 0x53, 0x4b, 0x52, 0x41, 0x42, 0x55, 0x49, 0x4c, 0x44, 0, 0, 0, 0, 0, number))
        guard var chassis = ChassisBuild(modules: parts), let loadout = RobotLoadout(weapons: mounts) else {
            preconditionFailure("Invalid ready build configuration: \(name)")
        }
        chassis.setFormAppearance(.base)
        guard let blueprint = WorkshopBlueprint(id: id, name: name, robot: robot, loadout: loadout, chassis: chassis) else {
            preconditionFailure("Invalid ready build blueprint: \(name)")
        }
        return blueprint
    }
}

/// A gallery selection is separate from the finish carried by each part.
/// Bare frame studies can be edited, saved and flown exactly like a kit.
public struct WorkshopShowcase: Identifiable, Sendable {
    public enum ID: Hashable, Sendable {
        case kit(ChassisFinish)
        case frame(ChassisBranchID?)

        public var isFrame: Bool {
            if case .frame = self { return true }
            return false
        }

        public var key: String {
            switch self {
            case .kit(let finish): finish.rawValue
            case .frame(let branch): "frame-" + (branch?.rawValue ?? "0")
            }
        }
    }

    public let id: ID
    public let blueprint: WorkshopBlueprint
    public let map: MapID
    public let summary: String

    public static let kits = WorkshopReadyBuild.catalog.map(kit)
    public static let bastionSnake = kit(WorkshopReadyBuild.bastionSnake)

    private static func kit(_ build: WorkshopReadyBuild) -> Self {
        Self(id: .kit(build.id), blueprint: build.blueprint, map: build.map, summary: build.summary)
    }

    public static let frames: [Self] = [
        frame(nil, number: 101, name: "Искра", robot: .iskra, map: .rust,
              summary: "Базовая турбина и один бластер. Поставьте второе орудие на свободную руку и сравните залпы.",
              modules: [], weapons: [(.blaster, .armL, 1)]),
        frame(.a, number: 102, name: "Бастион", robot: .goliath, map: .rust,
              summary: "Гусеницы и тяжёлая пушка. Подпустите врага ближе, чтобы броня ответила ударной волной.",
              modules: [(.arms, 5, .a), (.legs, 5, .a)], weapons: [(.cannon, .armL, 8)]),
        frame(.b, number: 103, name: "Феникс", robot: .osa, map: .orbit,
              summary: "Монотурбина держит робота в воздухе. Щит принимает первый удар, пока вы ищете просвет в толпе.",
              modules: [(.arms, 1, nil), (.legs, 5, .e)], weapons: [(.blaster, .armL, 3)]),
        frame(.c, number: 104, name: "Монтажная рама", robot: .razryad, map: .neon,
              summary: "Два бластера и ещё пара рук с мини-пушками. Длинная рама добавляет снаряд к залпу.",
              modules: [(.arms, 3, .c), (.legs, 2, nil)], weapons: [(.blaster, .armL, 3), (.blaster, .armR, 3)]),
        frame(.d, number: 105, name: "Балласт", robot: .pepel, map: .hive,
              summary: "Толкатели раздвигают строй. Волна от спинного модуля отбрасывает врагов по кругу.",
              modules: [(.arms, 5, .e), (.legs, 2, nil)], weapons: [(.shock, .back, 4)]),
        frame(.e, number: 106, name: "Стабилизатор", robot: .omega, map: .cryo,
              summary: "Паучьи лапы быстро меняют позицию. Остановитесь, чтобы развернуть упоры и снизить урон.",
              modules: [(.arms, 1, nil), (.legs, 5, .c)], weapons: [(.blaster, .armL, 4)]),
    ]

    /// Keep a frame selected while swapping its weapons. The copy has its own identity for editing.
    public static let loadedFrames: [Self] = {
        var rack = RobotLoadout()
        let equipment: [(MountSlot, WeaponID)] = [
            (.armL, .flamer), (.armR, .flamer), (.shL, .missiles), (.shR, .missiles),
            (.chest, .nanites), (.back, .mines)
        ]
        for (port, weapon) in equipment {
            guard rack.equip(weapon, in: port, level: 8) else {
                preconditionFailure("Invalid showcase mount on \(port)")
            }
        }
        return frames.map { frame in
            let original = frame.blueprint
            var bytes = original.id.uuid
            bytes.15 += 100
            guard let copy = WorkshopBlueprint(id: UUID(uuid: bytes), name: original.name, robot: original.robot,
                                                loadout: rack, chassis: original.chassis) else {
                preconditionFailure("Invalid showcase frame \(original.name)")
            }
            return Self(id: frame.id, blueprint: copy, map: frame.map,
                        summary: "Огнемёты на руках, ракеты на плечах. Спереди стоит нанорой, на спине — сейсмомины.")
        }
    }()

    public var hasFullRack: Bool {
        id.isFrame && blueprint.loadout.weapons.count == MountSlot.allCases.count
    }

    public var portraitKey: String { hasFullRack ? "loaded-" + id.key : id.key }

    private static func frame(
        _ branch: ChassisBranchID?, number: UInt8, name: String, robot: RobotID, map: MapID, summary: String,
        modules: [(ChassisPart, Int, ChassisBranchID?)], weapons: [(WeaponID, MountSlot, Int)]
    ) -> Self {
        var parts = modules
        if let branch { parts.append((.core, 5, branch)) }
        let blueprint = WorkshopReadyBuild.makeBlueprint(
            number: number, name: name, robot: robot, modules: parts, weapons: weapons,
            finish: { $0 == .legs && branch == .a ? .tank : nil }
        )
        return Self(id: .frame(branch), blueprint: blueprint, map: map, summary: summary)
    }
}
