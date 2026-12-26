import IskraCore

/// A host chassis and the authored components installed on its attachment points.
struct LiveMixedHeroFit: Equatable, Hashable, Sendable {
    let baseModel: String
    let replacements: [String: String]
    let scale: Double
    let restLift: Double

    enum Retrofit: String, CaseIterable, Hashable, Sendable {
        case hammerArms, hammerLegs, snakeLegs, snakeBack, spiderLegs, spiderBack

        var part: ChassisPart {
            switch self {
            case .hammerArms: .arms
            case .hammerLegs, .snakeLegs, .spiderLegs: .legs
            case .snakeBack, .spiderBack: .back
            }
        }

        // Match the battle's mutually exclusive drive setters on a copy.
        // Inspecting a choice must never spend a reward or edit a journal.
        func applied(to chassis: ChassisBuild) -> ChassisBuild {
            var copy = chassis
            switch self {
            case .hammerArms: copy.hammerDrive = .arms
            case .hammerLegs: copy.hammerDrive = .legs
            case .snakeLegs: copy.snakeDrive = .legs
            case .snakeBack: copy.snakeDrive = .back
            case .spiderLegs: copy.spiderDrive = .legs
            case .spiderBack: copy.spiderDrive = .back
            }
            return copy
        }

        init?(_ build: ChassisBuild) {
            if let hammer = build.hammerDrive { self = hammer == .arms ? .hammerArms : .hammerLegs }
            else if let snake = build.snakeDrive { self = snake == .back ? .snakeBack : .snakeLegs }
            else if let spider = build.spiderDrive { self = spider == .back ? .spiderBack : .spiderLegs }
            else { return nil }
        }
    }

    var retrofit: Retrofit?
    var isStock: Bool { replacements.isEmpty && retrofit == nil }

    private static let templates: [(id: String, blueprint: WorkshopBlueprint)] =
        WorkshopReadyBuild.catalog.map { ($0.id.rawValue, $0.blueprint) }
            + [("bastion-snake", WorkshopReadyBuild.bastionSnake.blueprint)]

    /// The height contributed by the physical drive, in model units.
    static func datum(_ chassis:ChassisBuild) -> Double {
        let leg = chassis[.legs].branch
        let walking = leg == nil || leg == .f || leg == .d
        return ChassisGait.hoverHeight(build:chassis,time:nil) ?? (walking ? 4.2:0)
    }

    static func match(robot: RobotID, chassis: ChassisBuild?, loadout: RobotLoadout?,
                      displayForm: ChassisForm? = nil, isolating wrist: MountSlot? = nil) -> Self? {
        let chassis = chassis ?? ChassisBuild(robot: robot)
        let loadout = loadout ?? RobotLoadout()
        // The default Razryad casting carries two fixed conductors directly
        // behind the saddles. Keep the rear rail on its high central boom.
        let conductors = robot == .razryad && chassis[.core].branch == nil && shell(chassis[.core]) == nil
        let occupied = loadout[.shL] != nil && loadout[.shR] != nil
        let highRail = loadout[.back]?.weapon == .rail && (conductors || occupied)
        // The size transition is animated by the scene. The new armour stays
        // packed until the separate form stage is committed.
        let visibleForm = displayForm ?? chassis.form
        let scale = ChassisGait.modelScale(robot: robot, formScale: chassis.form.scale)
        let restLift = datum(chassis)
        var nearest: Self?
        for (name, blueprint) in templates where blueprint.robot == robot {
            guard visibleForm == blueprint.chassis.form,
                  chassis.resolvedFormAppearance == blueprint.chassis.resolvedFormAppearance else { continue }
            var replacements: [String: String] = [:]
            if chassis[.core] != blueprint.chassis[.core] {
                guard let donor = Self.donorID(part: .core, module: chassis[.core]) else { continue }
                replacements["part_core"] = "core-\(name)-\(donor)"
            }
            let armsChanged = chassis[.arms] != blueprint.chassis[.arms]
            if armsChanged {
                guard let donor = Self.donorID(part: .arms, module: chassis[.arms]) else { continue }
                replacements["slot_armL"] = "arms-\(name)-\(donor)-armL"
                replacements["slot_armR"] = "arms-\(name)-\(donor)-armR"
            }
            let head = chassis[.head]
            // All finishes of a helmet share the same graphite casting.
            if head.withFinish(nil) != blueprint.chassis[.head].withFinish(nil) {
                guard head.variant == nil, head.branch.map({ [ChassisBranchID.a, .b, .c, .e].contains($0) }) ?? true
                else { continue }
                replacements["part_head"] = "head-\(robot.rawValue)-\(head.branch?.rawValue ?? "base")-\(head.rank)"
            }
            for part in [ChassisPart.legs, .back] where chassis[part] != blueprint.chassis[part] {
                guard let donor = templates.first(where: { $0.blueprint.chassis[part] == chassis[part] }) else { continue }
                if name == "rocket", part == .legs, let finish = chassis[part].finish {
                    let module = chassis[part]
                    replacements["part_legs"] = "rocket-part_legs-\(module.branch?.rawValue ?? "base")-\(module.rank)-\(finish.rawValue)"
                } else {
                    replacements["part_" + part.rawValue] = donor.id
                }
            }
            guard [ChassisPart.legs, .back].allSatisfy({
                chassis[$0] == blueprint.chassis[$0] || replacements["part_" + $0.rawValue] != nil
            }) else { continue }

            let leftBoom = loadout[.shR] != nil && loadout[.shL] == nil
            let originalLeftBoom = blueprint.loadout[.shR] != nil && blueprint.loadout[.shL] == nil
            var supported = true
            for slot in MountSlot.allCases {
                let fitted = loadout[slot]
                let standard = blueprint.loadout[slot]
                let separateTool = slot == wrist && fitted != nil && (slot == .armR || slot == .armL)
                if !separateTool && sameMesh(fitted, standard) && (slot != .back || leftBoom == originalLeftBoom) { continue }
                let key = "slot_" + slot.rawValue
                // Empty receivers carry real geometry too. Never discard an
                // entire arm or the rear boom just to remove its payload.
                let part = payload(fitted)
                switch slot {
                case .shL, .shR, .chest:
                    replacements[key] = "mount-\(slot.rawValue)-\(part)"
                case .back:
                    replacements[key] = "mount-back-\(part)" + (highRail ? "-centre" : leftBoom ? "-left" : "")
                case .armL, .armR:
                    guard let owner = donorID(part: .arms, module: chassis[.arms]) else {
                        supported = false
                        break
                    }
                    if fitted == nil {
                        let bare = templates.first(where: { $0.id == owner })?.blueprint.loadout[slot] == nil
                        replacements[key] = bare ? owner : "\(owner)-\(slot.rawValue)-empty"
                    } else if !separateTool, let donor = templates.first(where: { sameMesh(fitted, $0.blueprint.loadout[slot]) }) {
                        replacements[key] = donor.blueprint.chassis[.arms] == chassis[.arms] ? donor.id
                            : "arms-\(donor.id)-\(owner)-\(slot.rawValue)"
                    } else {
                        // The arm owns the moving wrist basis. The module owns
                        // its detachable parts, effects and local animation.
                        replacements[key] = "wrist-\(owner)-\(slot.rawValue)"
                        replacements["tool_" + slot.rawValue] = "tool-\(slot.rawValue)-\(part)"
                    }
                }
                if !supported { break }
            }
            guard supported else { continue }
            let fit = Self(baseModel: name, replacements: replacements, scale: scale, restLift: restLift, retrofit: Retrofit(chassis))
            if replacements.isEmpty { return fit }
            if replacements.count < (nearest?.replacements.count ?? Int.max) {
                nearest = fit
            }
        }
        if let nearest { return nearest }

        // A run has no template constraint. Keep the starter's silhouette on
        // every unmodified part and attach each new module at its own pivot.
        var parts: [String: String] = [:]
        for part in [ChassisPart.core, .legs, .back, .head] {
            let item = chassis[part]
            guard item.rank > 0 || (part == .core && shell(item) != nil) else { continue }
            parts["part_" + part.rawValue] = part == .head
                ? helmet(robot: robot, module: item)
                : "run-\(part.rawValue)-" + casting(robot, item)
        }
        let appearance = chassis.resolvedFormAppearance
        if visibleForm.rawValue >= ChassisForm.assault.rawValue || (chassis.revealsRecipeEarly && appearance.family != nil) {
            // Deploy only the trim. Keep the current stance, scale and combat tier.
            let trimForm = visibleForm.rawValue < ChassisForm.assault.rawValue ? ChassisForm.assault : visibleForm
            let path: ChassisFormPath = trimForm == .assault ? .a : appearance.profile
            let family = appearance.family?.rawValue ?? "base"
            parts["part_trim"] = "run-trim-\(family)-\(trimForm.rawValue)-\(path.rawValue)"
        }
        for slot in MountSlot.allCases {
            let item = loadout[slot]
            let name = slot.rawValue
            let key = "slot_" + name
            switch slot {
            case .armL, .armR:
                guard item != nil || chassis[.arms].rank > 0 else { continue }
                parts[key] = "run-\(name)-" + casting(robot, chassis[.arms]) + (item == nil ? "-empty" : "")
                if item != nil { parts["tool_" + name] = "tool-\(name)-" + payload(item) }
            case .shL, .shR, .chest:
                if item != nil || shell(chassis[.core]) != nil {
                    parts[key] = "mount-\(name)-" + payload(item)
                }
            case .back:
                let left = loadout[.shR] != nil && loadout[.shL] == nil
                if item != nil || left {
                    parts[key] = "mount-back-" + payload(item) + (highRail ? "-centre" : left ? "-left" : "")
                }
            }
        }
        return Self(baseModel: "run-base-" + robot.rawValue, replacements: parts, scale: scale, restLift: restLift, retrofit: Retrofit(chassis))
    }

    /// Workshop castings keep the heavy, swept and induction profiles when
    /// any other module changes. Variant receivers use their own run donors.
    static func helmet(robot: RobotID, module: ChassisModule) -> String {
        if let branch = module.branch, module.variant == nil,
           [.a, .b, .c, .e].contains(branch), templates.contains(where: { $0.blueprint.robot == robot }) {
            return "head-\(robot.rawValue)-\(branch.rawValue)-\(module.rank)"
        }
        return "run-head-" + casting(robot, module)
    }

    /// One exposed side shows the hinge and every auxiliary link. The
    /// repulsor first appears on the right, the grenade carrier on the left.
    static func portrait(robot: RobotID, module: ChassisModule) -> String? {
        switch module.part {
        case .head: return helmet(robot: robot, module: module)
        case .core: return "run-core-" + casting(robot, module)
        case .legs: return "run-legs-" + casting(robot, module)
        case .back: return module.rank == 0 ? "mount-back-empty" : "run-back-" + casting(robot, module)
        case .arms:
            let side = module.branch == .e ? "R" : "L"
            return "run-arm\(side)-" + casting(robot, module) + "-empty"

        }
    }

    /// The inspector needs the mounting bracket and handedness of this
    /// particular weapon, including its edition after an evolution.
    static func portrait(weapon item: EquippedWeapon) -> String {
        let type = item.slot == .armL || item.slot == .armR ? "tool" : "mount"
        return type + "-" + item.slot.rawValue + "-" + payload(item)
    }

    private static func payload(_ item: EquippedWeapon?) -> String {
        guard let item else { return "empty" }
        return [item.weapon.rawValue, item.evolution?.rawValue ?? String(item.stage), item.variant]
            .compactMap { $0 }.joined(separator: "-")
    }

    private static func shell(_ item: ChassisModule) -> String? {
        guard item.part == .core, let finish = item.finish, item.variant == nil else { return nil }
        switch (finish, item.branch) {
        case (.tank, .a?), (.fire, .b?), (.snake, .b?), (.rocket, .c?), (.pulse, .c?), (.speed, .e?),
             (.rocket, nil), (.snake, nil), (.speed, nil):
            return finish.rawValue
        default: return nil
        }
    }

    private static func casting(_ robot: RobotID, _ item: ChassisModule) -> String {
        if let shell = shell(item) {
            return "\(item.branch?.rawValue ?? "iskra")-\(item.rank)-\(shell)"
        }
        if item.part == .legs {
            if item.rank == 2, item.finish != nil { return "iskra-2-speed" }
            if item.rank == 5, item.branch == .a, item.finish == .tank, item.variant == nil { return "A-5-tank" }
        }
        if item.part == .back, robot == .goliath, item.rank == 2, item.finish == .tank { return "goliath-2-tank" }
        return [item.branch?.rawValue ?? robot.rawValue, String(item.rank), item.variant]
            .compactMap { $0 }.joined(separator: "-")
    }

    private static func donorID(part: ChassisPart, module: ChassisModule) -> String? {
        if let source = WorkshopReadyBuild.catalog.first(where: { $0.blueprint.chassis[part] == module }) {
            return source.id.rawValue
        }
        // Keep the original ready-build keys for exact matches. Other ranks are
        // sampled on each carrier, including its waist and both shoulder sockets.
        guard part == .core, let finish = module.finish, module.variant == nil else { return nil }
        switch (finish, module.rank, module.branch) {
        case (.rocket, 0...2, nil), (.snake, 0...2, nil), (.speed, 0...2, nil),
             (.tank, 3...5, .a?), (.fire, 3...5, .b?), (.pulse, 3...5, .c?),
             (.rocket, 3...5, .c?), (.snake, 3...5, .b?), (.speed, 3...5, .e?):
            return "\(finish.rawValue)-\(module.branch?.rawValue ?? "base")-\(module.rank)"
        default:
            return nil
        }
    }

    var renderKey: String {
        ([baseModel, String(scale), String(restLift)] + replacements.keys.sorted().map { "\($0)=\(replacements[$0] ?? "")" })
            .joined(separator: "/") + (retrofit.map { "/drive-" + $0.rawValue } ?? "")
    }

    private static func sameMesh(_ left: EquippedWeapon?, _ right: EquippedWeapon?) -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        // A level inside one visual stage does not require new geometry.
        return left.weapon == right.weapon && left.stage == right.stage
            && left.evolution == right.evolution && left.variant == right.variant
    }
}
