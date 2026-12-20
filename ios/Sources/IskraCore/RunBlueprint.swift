/// A read-only view of the run at the moment the player opens the robot card.
public struct RunBlueprint: Equatable, Sendable {
    public let mode: DevelopmentProgress.Mode
    public let progression: ArmoryProgression
    public let goal: BuildGoalProgress?
    public let canSetGoal: Bool
    public let canEquipFamily: Bool
    public let goldTrophies: Int
    public let slots: [Slot]
    public let weapons: [Weapon]
    public let modules: [Module]
    public let families: [Family]
    public var hasChassis: Bool { !modules.isEmpty }

    public struct Slot: Identifiable, Equatable, Sendable {
        public let id: MountSlot
        public let mount: EquippedWeapon?
        /// When two sockets share a family they still have independent paths.
        public let installed: Weapon?
        /// Compatible families, including occupied mounts for inspection.
        public let weapons: [Weapon]
    }

    public struct Weapon: Identifiable, Equatable, Sendable {
        public let id: WeaponID
        public let mount: EquippedWeapon?
        public let progress: BuildGoalProgress
        public let recipe: ProgressionMap.WeaponRecipe
        public let catalysts: [ChassisModule]
        public let plan: EvolutionID?
        public let canPlan: Bool
        public let link: WeaponLink?
        public let linkActive: Bool
        private let evolution: DevelopmentNodeProgress

        public var evolutions: [EvolutionID] { recipe.evolutions }
        public var catalystProgress: [DevelopmentCatalystProgress] { evolution.catalysts }
        public var recipeReady: Bool { canEvolve || evolution.state == .awaitingTrophy }
        public var canEvolve: Bool { evolution.state == .offered || evolution.state == .available }

        /// A rank preview must never hide an unmet requirement or a banish.
        public var nextLevel: Int? {
            guard let mount, mount.evolution == nil, mount.level < recipe.weaponLevel,
                  progress.status == .active, progress.catalyst == nil, progress.reason == nil,
                  evolution.state == .inProgress, evolution.detail == nil else { return nil }
            return mount.level + 1
        }

        public var nextStep: String {
            if let installed = mount?.evolution { return "Установлено · \(installed.displayName)" }
            if canEvolve { return "Выберите эволюцию" }
            if let reason = progress.reason { return reason }
            if let detail = evolution.detail { return detail }
            if let catalyst = progress.catalyst {
                return ArmoryChoice(kind: .module(catalyst), level: recipe.catalystRank).name
            }
            return "Уровень \(progress.rank) → \(recipe.weaponLevel)"
        }

        fileprivate init(_ entry: ProgressionMap.Weapon, snapshot: BattleSnapshot, tracker: DevelopmentProgress,
                         progress: BuildGoalProgress, recipe: ProgressionMap.WeaponRecipe, canSetGoal: Bool,
                         at slot: MountSlot? = nil) {
            id = entry.weapon
            let mount: EquippedWeapon?
            if let slot { mount = snapshot.loadout?.resolved(entry.weapon, at: slot) }
            else { mount = snapshot.loadout?.nextMount(for: entry.weapon) ?? snapshot.loadout?.strongest(entry.weapon) }
            self.mount = mount
            self.recipe = recipe
            let plan = mount.flatMap { snapshot.mountEvolutionPlans[$0.slot] }
            self.plan = plan
            catalysts = recipe.catalysts.compactMap { snapshot.chassis?[$0] }
            let path = mount?.evolution ?? plan ?? recipe.evolutions.first
            if let path { evolution = tracker.evolutionStatus(path, at: mount?.slot) }
            else { evolution = tracker.status(for: entry.node) }
            canPlan = canSetGoal && snapshot.phase == .playing && mount != nil && mount?.evolution == nil
                && recipe.evolutions.count > 1 && evolution.state != .blocked && progress.status != .unavailable
            link = entry.links.first
            linkActive = (link?.strength(in: snapshot.loadout ?? RobotLoadout()) ?? 0) > 0

            // Goals only exist in the campaign. Other modes can have a lower cap,
            // different catalysts and automatic trophy upgrades.
            if tracker.mode == .campaign {
                self.progress = progress
            } else {
                let ready = [.awaitingTrophy, .available, .offered].contains(evolution.state)
                let catalyst = evolution.catalysts.first { !$0.isMet && $0.isViable }
                let needsCatalyst = !ready && mount?.evolution == nil && progress.rank >= recipe.weaponLevel
                let blocked = evolution.state == .blocked || evolution.state == .modeExcluded
                let missing = mount == nil && progress.status == .unavailable
                let status: BuildGoalProgress.Status = ready || mount?.evolution != nil ? .complete
                    : (blocked || missing ? .unavailable : .active)
                self.progress = BuildGoalProgress(goal: entry.goal, status: status, rank: progress.rank,
                    misses: 0, isGuaranteed: false, catalyst: needsCatalyst ? catalyst?.part : nil,
                    catalystRank: needsCatalyst ? catalyst?.currentRank : nil, trophyReady: ready,
                    reason: missing ? progress.reason : (blocked ? evolution.detail : nil))
            }
        }
    }

    public struct Module: Identifiable, Equatable, Sendable {
        public var id: ChassisPart { module.part }
        public let module: ChassisModule
        public let branches: [BuildGoalProgress]
        public let nextStep: String

        fileprivate init(module: ChassisModule, branches: [BuildGoalProgress], tracker: DevelopmentProgress) {
            self.module = module
            self.branches = branches
            let status = tracker.status(for: .part(module.part))
            if let detail = status.detail {
                nextStep = detail
            } else if status.state == .reached {
                nextStep = "Максимальный ранг"
            } else if tracker.mode == .practice {
                nextStep = status.displayStatus ?? module.part.displayName
            } else {
                nextStep = ArmoryChoice(kind: .module(module.part), level: module.rank + 1).name
            }
        }
    }

    public struct Family: Identifiable, Equatable, Sendable {
        public let id: ChassisFamily
        public let status: BuildGoalProgress.Status
        public let isSelected: Bool
        public let goalProgress: BuildGoalProgress
        public let requirements: [BuildGoalProgress]
        public let nextStep: String

        fileprivate init(_ entry: ProgressionMap.Family, tracker: DevelopmentProgress, requirements: [BuildGoalProgress],
                         goalProgress: BuildGoalProgress) {
            self.goalProgress = goalProgress
            id = entry.id
            self.requirements = requirements
            let progress = tracker.status(for: entry.node)
            isSelected = progress.state == .installed
            if goalProgress.status == .unavailable {
                status = .unavailable
                nextStep = goalProgress.reason ?? "Недоступно в этой вылазке"
                return
            }
            switch progress.state {
            case .available, .installed:
                status = .complete
                nextStep = isSelected ? "Текущий облик" : "Облик доступен"
            case .locked:
                status = .locked
                nextStep = progress.detail ?? "Закрыто"
            case .blocked, .alternate, .archived:
                status = .unavailable
                nextStep = requirements.first { $0.status == .unavailable }?.reason ?? "Недоступно в этой вылазке"
            default:
                status = .active
                if let next = goalProgress.familyRoute?.next {
                    nextStep = "\(next.id.displayName) → \(next.name)"
                } else if let target = requirements.first(where: { $0.status == .active }) {
                    nextStep = "\(target.goal.group) → \(target.goal.name)"
                } else {
                    let form = ChassisForm.assault
                    nextStep = "\(form.displayName) · \(tracker.totalRanks ?? 0)/\(form.threshold)"
                }
            }
        }
    }

    public init(snapshot: BattleSnapshot, achievements: Set<String> = []) {
        let tracker = DevelopmentProgress(snapshot: snapshot, achievements: achievements)
        mode = tracker.mode
        progression = tracker.armoryProgression
        goal = snapshot.buildGoal
        goldTrophies = snapshot.goldTrophies
        let canSetGoal = tracker.mode == .campaign && snapshot.result == nil && snapshot.loadout != nil
        self.canSetGoal = canSetGoal
        canEquipFamily = canSetGoal && snapshot.phase == .playing && snapshot.chassisAssembly == nil && snapshot.chassis != nil
        let loadout = snapshot.loadout ?? RobotLoadout()
        let chassis = snapshot.chassis ?? ChassisBuild()
        let director = BuildGoalDirector()
        func progress(for goal: BuildGoal) -> BuildGoalProgress {
            // The snapshot includes the live guarantee and miss count for the selected goal.
            if let selected = snapshot.buildGoal, selected.goal == goal { return selected }
            return director.progress(for: goal, loadout: loadout, chassis: chassis,
                                     achievements: tracker.mode == .operation ? [] : achievements,
                                     banished: snapshot.banishedArmoryChoiceKeys, showingChoices: false,
                                     displayedChoices: snapshot.armoryChoices)
        }

        let weapons: [Weapon] = snapshot.loadout == nil ? [] : ProgressionMap.weapons.compactMap { entry in
            guard let recipe = entry.recipe(progression: tracker.armoryProgression) else { return nil }
            return Weapon(entry, snapshot: snapshot, tracker: tracker, progress: progress(for: entry.goal),
                          recipe: recipe, canSetGoal: canSetGoal)
        }
        self.weapons = weapons
        slots = snapshot.loadout == nil ? [] : MountSlot.allCases.map { slot in
            let routes = weapons.filter { $0.id.canMount(in: slot) }
            var installed: Weapon?
            if let mount = loadout[slot], let primary = routes.first(where: { $0.id == mount.weapon }) {
                if primary.mount == mount { installed = primary }
                else {
                    let entry = ProgressionMap.weapon(mount.weapon)
                    let specific = director.progress(for: entry.goal, loadout: loadout, chassis: chassis,
                        achievements: tracker.mode == .operation ? [] : achievements, banished: snapshot.banishedArmoryChoiceKeys,
                        showingChoices: false, displayedChoices: snapshot.armoryChoices, at: slot)
                    installed = Weapon(entry, snapshot: snapshot, tracker: tracker, progress: specific, recipe: primary.recipe,
                                       canSetGoal: canSetGoal, at: slot)
                }
            }
            return Slot(id: slot, mount: loadout[slot], installed: installed, weapons: routes)
        }
        modules = snapshot.chassis == nil ? [] : ProgressionMap.parts.map { entry in
            Module(module: chassis[entry.id], branches: tracker.fieldBranches(entry).compactMap(\.goal).map(progress), tracker: tracker)
        }
        families = snapshot.chassis == nil ? [] : ProgressionMap.families().map { entry in
            Family(entry, tracker: tracker, requirements: entry.requirementNodes.compactMap(\.buildGoal).map(progress),
                   goalProgress: progress(for: .family(entry.id)))
        }
    }
}
