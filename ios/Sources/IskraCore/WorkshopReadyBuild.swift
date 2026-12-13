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
               summary: "Лёгкое шасси срывает атаки рывком. Лазерный треугольник поражает врагов на пути туда и обратно.",
               modules: [(.head, 3, .a), (.core, 1, nil), (.arms, 2, nil), (.legs, 4, .f), (.back, 0, nil)],
               weapons: [(.trigon, .armR, 8), (.blaster, .armL, 4)]),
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
        let parts = modules.map { part, rank, branch in
            guard let module = ChassisModule(part: part, rank: rank, branch: branch, finish: finish) else {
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
        return Self(id: finish, blueprint: blueprint, map: map, summary: summary)
    }
}
