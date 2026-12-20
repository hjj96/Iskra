// Vary one module at a time using the core catalogs, so a newly added rank
// or weapon cannot be skipped merely because its exported asset is missing.
func sweep(workshopOnly: Bool) -> [Sample] {
    var samples = [Sample]()
    let carrier = WorkshopReadyBuild.catalog.first { $0.id == .tank }!.blueprint
    for slot in MountSlot.allCases {
        for weapon in WeaponID.allCases where weapon.canMount(in: slot) {
            var stages = Armory.workshopPreviewLevels.prefix(3).map { ($0, EvolutionID?.none) }
            stages += weapon.evolutions.map { (Armory.campaignLevelLimit, Optional($0)) }
            let variants = [nil] + weapon.variants.map { Optional($0.id) }
            for (level, evolution) in stages {
                for variant in variants {
                    guard let mount = EquippedWeapon(weapon: weapon, slot: slot, level: level,
                                                     evolution: evolution, variant: variant) else { continue }
                    let stage = evolution?.rawValue ?? String(mount.stage)
                    let key = [slot.rawValue, weapon.rawValue, stage, variant].compactMap { $0 }.joined(separator: "-")
                    var sample = Sample(key, carrier)
                    if !workshopOnly { sample.chassis = ChassisBuild(robot: carrier.robot) }
                    sample.loadout = RobotLoadout(weapons: [mount])!
                    samples.append(sample)
                    if slot == .back {
                        precondition(sample.loadout.equip(.missiles, in: .shR))
                        sample.name = key + "-left"
                        samples.append(sample)
                        if weapon == .rail {
                            precondition(sample.loadout.equip(.drones, in: .shL))
                            sample.name = key + "-centre"
                            samples.append(sample)
                        }
                    }
                }
            }
        }
    }
    guard !workshopOnly else { return samples }
    // Exercise every receiver combination on the induction frame, including
    // both evolved rails. Fit the same rail on a plain frame as a control.
    for rank in 0..<ChassisBuild.branchRank {
        for mask in 0..<4 {
            for upgrade: EvolutionID? in [nil, .lance, .longrail] {
                let key = "induction-\(rank)-\(mask)-" + (upgrade?.rawValue ?? "stock")
                var sample = Sample(.razryad)
                sample.name = key
                sample.chassis.fit(ChassisModule(part: .core, rank: rank)!)
                let rail = EquippedWeapon(weapon: .rail, slot: .back,
                                          level: upgrade == nil ? 1 : Armory.campaignLevelLimit, evolution: upgrade)!
                sample.loadout = RobotLoadout(weapons: [rail])!
                if mask & 1 != 0 { precondition(sample.loadout.equip(.missiles, in: .shL, level: 8)) }
                if mask & 2 != 0 { precondition(sample.loadout.equip(.rail, in: .shR, level: 8)) }
                for robot: RobotID in [.razryad, .iskra] {
                    let fit = LiveMixedHeroFit.match(robot: robot, chassis: sample.chassis, loadout: sample.loadout)
                    let high = fit?.replacements["slot_back"]?.hasSuffix("-centre")
                    precondition(high == (robot == .razryad || mask == 3), "rear rail path \(key)")
                }
                samples.append(sample)
            }
        }
    }
    for robot in RobotID.allCases {
        for rank in 0..<ChassisBuild.branchRank {
            var sample = Sample("\(robot.rawValue)-base-\(rank)", carrier)
            sample.robot = robot
            for part in ChassisPart.allCases { sample.chassis.fit(ChassisModule(part: part, rank: rank)!) }
            samples.append(sample)
            sample.name += "-empty"
            sample.loadout = RobotLoadout()
            samples.append(sample)
        }
    }
    for part in ChassisPart.allCases {
        for branch in part.chassisDefinition.branches where branch.id == branch.id.current(for: part) {
            let variants = [nil] + branch.variants.map { Optional($0.id) }
            for rank in ChassisBuild.branchRank...ChassisBuild.maxRank {
                for variant in variants {
                    if variant != nil, rank < (branch.variantMinimumRank ?? 0) { continue }
                    let key = [part.rawValue, branch.id.rawValue, String(rank), variant].compactMap { $0 }.joined(separator: "-")
                    var sample = Sample(key, carrier)
                    sample.chassis = ChassisBuild(robot: carrier.robot)
                    sample.chassis.fit(ChassisModule(part: part, rank: rank, branch: branch.id, variant: variant)!)
                    samples.append(sample)
                    if part == .arms {
                        sample.name += "-empty"
                        sample.loadout = RobotLoadout()
                        samples.append(sample)
                    }
                }
            }
        }
    }
    for finish in ChassisFinish.allCases {
        let branch: ChassisBranchID = switch finish {
        case .tank: .a
        case .fire, .snake: .b
        case .rocket, .pulse: .c
        case .speed: .e
        }
        let first = [.rocket, .snake, .speed].contains(finish) ? 0 : ChassisBuild.branchRank
        for rank in first...ChassisBuild.maxRank {
            var sample = Sample("shell-\(finish.rawValue)-\(rank)", carrier)
            sample.chassis = ChassisBuild()
            sample.chassis.fit(ChassisModule(part: .core, rank: rank, branch: rank < 3 ? nil : branch, finish: finish)!)
            samples.append(sample)
        }
    }
    // Reach the highest base form without selecting a family. This also
    // exercises the finished rank-two undercarriage on a different carrier.
    var omega = Sample("omega-base-form", carrier)
    for (part, branch) in [(ChassisPart.core, ChassisBranchID.a), (.arms, .c), (.head, .e), (.back, .c)] {
        omega.chassis.fit(ChassisModule(part: part, rank: 5, branch: branch)!)
    }
    omega.chassis.fit(ChassisModule(part: .legs, rank: 2, finish: .speed)!)
    samples.append(omega)
    for family in ChassisFamily.allCases {
        for form in [ChassisForm.assault, .colossus, .omega] {
            for path in ChassisFormPath.allCases where form != .assault || path == .a {
                var sample = Sample("\(family.rawValue)-\(form.rawValue)-\(path.rawValue)", carrier)
                sample.chassis = ChassisBuild()
                for item in family.definition.requirements {
                    sample.chassis.fit(ChassisModule(part: item.part, rank: item.rank, branch: item.branch)!)
                }
                sample.chassis.setWorkshopForm(form)
                sample.chassis.setFormAppearance(.init(family: family, profile: path))
                precondition(sample.chassis.resolvedFormAppearance == .init(family: family, profile: path))
                samples.append(sample)
            }
        }
    }
    return samples
}
