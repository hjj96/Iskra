import Foundation

/// A collection is a record of what actually came together in a run. Looking
/// at a silhouette or trying a preset in the range never unlocks the real item.
public enum EvolutionEntry: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case fort, trapper, serpent, interceptor, carousel, lancet, lighthouse
    case seeker, hotTail, liveWire

    public var id: String { rawValue }
    public var move: EvolutionMove? { EvolutionMove(rawValue: rawValue) }
    public var secret: Bool { move == nil }
    public var title: String {
        switch self {
        case .seeker: "Залп по меткам"
        case .hotTail: "Огненный хлыст"
        case .liveWire: "Нить под током"
        default: move?.title ?? ""
        }
    }

    public var instruction: String {
        switch self {
        case .seeker: "Радар помечает до трёх целей. Ракеты распределяются между ними."
        case .hotTail: "После рывка хвост Змея поджигает задетых врагов."
        case .liveWire: "Когда противник касается нити, по ней проходит электрический разряд."
        default: move?.instruction ?? ""
        }
    }

    public var hint: String {
        switch self {
        case .seeker: "Как навести залп сразу на несколько целей?"
        case .hotTail: "Какой трофей можно поджечь огнемётом?"
        case .liveWire: "Паутина проводит электричество."
        case .serpent: "Победите Змея в кампании и выберите змеиный привод ног."
        default: instruction
        }
    }

    public var ingredients: [String] {
        switch self {
        case .seeker: [BuildGoal.part(.head,.b).name, WeaponID.missiles.displayName]
        case .hotTail: ["Хвост Змея", WeaponID.flamer.displayName]
        case .liveWire: [EvolutionMove.trapper.title, WeaponID.arc.displayName]
        case .serpent: [BuildGoal.part(.legs,.g).name]
        default: move?.family?.definition.requirements.map { BuildGoal.part($0.part,$0.branch).name } ?? []
        }
    }

    public var goal: BuildGoal? {
        switch self {
        case .liveWire: .family(.trapper)
        case .seeker: .part(.head,.b)
        case .hotTail: .weapon(.flamer)
        case .serpent: .part(.legs, .g)
        default: move?.family.map(BuildGoal.family)
        }
    }

    /// Only genuine actions in the range qualify. Merely carrying the matching
    /// parts or being offered the Interceptor's second dash does not count.
    public func demonstrated(in snapshot: BattleSnapshot) -> Bool {
        guard snapshot.isPractice, snapshot.chassisAssembly == nil else { return false }
        let pose = snapshot.evolutionPose
        switch self {
        case .seeker: return snapshot.weaponLinkPulses.contains { $0.technique == .radarGuidance }
        case .hotTail: return snapshot.weaponLinkPulses.contains { $0.technique == .fireTail }
        case .liveWire: return (pose?.web?.catches ?? 0) > 0 && snapshot.loadout?[.arc] != nil
        case .interceptor: return pose?.move == .interceptor && pose?.turnDashInFlight == true
        default: return pose?.move == move && (pose?.activation ?? 0) > 0
        }
    }

    public var drill: String {
        switch self {
        case .fort: "Сделайте рывок и сразу отпустите джойстик."
        case .trapper: "Проведите нить рывком поперёк пути стаи."
        case .liveWire: "Проведите нить рывком через стаю. Дождитесь разряда."
        case .hotTail: "Сделайте рывок сквозь стаю, чтобы задеть её хвостом."
        case .serpent: "На ходу поверните под прямым углом."
        case .interceptor: "После первого рывка сразу нажмите рывок ещё раз."
        case .carousel: "Нажмите «Форсаж», чтобы раскрыть руки."
        case .lancet: "Бегите прямо на броневик до выстрела."
        case .lighthouse: "Остановитесь рядом с противниками до появления меток."
        case .seeker: "Дождитесь, пока радар наведёт ракеты на стаю."
        }
    }

    public var scenario: WorkshopPracticeScenario {
        switch self {
        case .fort, .interceptor: .crossfire
        case .lancet: .target
        default: .swarm
        }
    }

    public static func discoveries(chassis: ChassisBuild, loadout: RobotLoadout) -> Set<Self> {
        var entries = Set<Self>()
        if let move = chassis.evolutionMove, let entry = Self(rawValue: move.rawValue) { entries.insert(entry) }
        if chassis.parameters(for: .radarPulse) != nil && loadout[.missiles] != nil { entries.insert(.seeker) }
        if chassis.snakeDrive == .legs && loadout[.flamer] != nil { entries.insert(.hotTail) }
        if (chassis.evolutionMove == .trapper || chassis.spiderDrive != nil) && loadout[.arc] != nil {
            entries.insert(.liveWire)
        }
        return entries
    }

    /// The range uses the very same items as combat. Each preview supplies
    /// exactly one recipe, without a finished preset's unrelated upgrades.
    public var trial: WorkshopBlueprint {
        // Each drill uses a real carrier. Its own unmodified castings stay
        // visible under the recipe, just as when mounting it in a run.
        let carrier: RobotID = switch self {
        case .fort: .goliath
        case .trapper, .lighthouse, .liveWire: .razryad
        case .carousel: .omega
        case .serpent, .hotTail: .pepel
        case .interceptor, .seeker: .osa
        case .lancet: .iskra
        }
        var shell = ChassisBuild(robot: carrier)
        shell.revealsRecipeEarly = true
        var kit = RobotLoadout()
        func fit(_ part: ChassisPart, _ branch: ChassisBranchID, at rank: Int = 3) {
            if let item = ChassisModule(part: part, rank: rank, branch: branch) { shell.fit(item) }
        }
        let family = self == .liveWire ? ChassisFamily.trapper : move?.family
        if let family {
            for piece in family.definition.requirements { fit(piece.part,piece.branch,at:piece.rank) }
            shell.setFormAppearance(.init(family: family))
        }
        switch self {
        case .fort:
            kit.equip(.cannon, in: .armR, level: 5)
            kit.equip(.cannon, in: .armL, level: 5)
        case .trapper: kit.equip(.blaster, in: .armR, level: 3)
        case .serpent:
            fit(.legs,.g,at:4)
            kit.equip(.saw, in:.armL, level: 4)
        case .interceptor:
            kit.equip(.blaster, in:.armL,level:5)
            kit.equip(.blaster, in:.armR,level:5)
        case .carousel:
            kit.equip(.beltgun,in:.armR,level:4)
            kit.equip(.beltgun,in:.armL,level:4)
        case .lancet:
            kit.equip(.rail, in: .shR, level: 5)
            kit.equip(.blaster, in: .armL, level: 3)
        case .lighthouse:
            kit.equip(.blaster, in: .armL, level: 4)
            kit.equip(.blaster, in: .armR, level: 4)
        case .seeker:
            fit(.head,.b,at:5)
            kit.equip(.missiles,in:.shL,level:6)
            kit.equip(.missiles,in:.shR,level:6)
        case .hotTail:
            shell.snakeDrive = .legs
            kit.equip(.flamer,in:.armL,level:4)
            kit.equip(.flamer,in:.armR,level:4)
        case .liveWire: kit.equip(.arc,level:4)
        }
        let number = Self.allCases.firstIndex(of: self)! + 1
        let key = UUID(uuidString: String(format: "398332FD-D3B1-4EC3-BD20-%012d", number))!
        return WorkshopBlueprint(id: key, name: title, robot: carrier, loadout: kit, chassis: shell)!
    }
}

extension Battle {
    /// One low, secondary strike per capture, never once per simulation tick.
    func electrifyThread(target index: Int, from pin: BattlePoint) {
        guard enablesEvolution, enablesHybridTechniques, let arc = armoryLoadout?[.arc],
              units[index].health > 0 else { return }
        let p = units[index].position
        emitWeapon(.arc, arc, from: pin, to: p, radius: 2, duration: 0.21)
        _ = applyWeaponDamage(7 * chassisPower, to: index, critical: false)
    }
}
