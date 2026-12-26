typealias Hero = LiveHeroMeshPresentation
typealias Geometry = Hero.Geometry
typealias Asset = Hero.MeshCatalog.Asset

let catalogURL = URL(fileURLWithPath: CommandLine.arguments[1])
let exportPath = CommandLine.arguments[2]
let workshopOnly = CommandLine.arguments.contains("--workshop-only")
let sweeping = CommandLine.arguments.contains("--sweep")

struct Sample {
    var name: String
    var robot: RobotID
    var chassis: ChassisBuild
    var loadout: RobotLoadout
    var isolate: MountSlot? = nil

    init(_ robot: RobotID) {
        name = "start-" + robot.rawValue
        self.robot = robot
        let start = Battle(robot: robot, seed: 72, armoryEnabled: true).snapshot
        chassis = start.chassis!
        loadout = start.loadout!
    }

    static func hangar(_ robot: RobotID) -> Sample {
        var sample = Sample(robot)
        sample.chassis = robot.prototype.startingChassis
        sample.loadout = robot.prototype.hangarLoadout
        return sample
    }

    init(_ name: String, _ blueprint: WorkshopBlueprint) {
        self.name = name
        robot = blueprint.robot
        chassis = blueprint.chassis
        loadout = blueprint.loadout
    }
}

/// Test one deliberately crowded loadout on every frame. This retains
/// the frame's original chassis, including auxiliary arms and leg finish.
func sixPortStudies() -> [Sample] {
    WorkshopShowcase.loadedFrames.map { Sample($0.portraitKey, $0.blueprint) }
}

func cases() -> [Sample] {
    let catalog = WorkshopReadyBuild.catalog
    let ready = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0.blueprint) })
    var samples = catalog.map { Sample($0.id.rawValue, $0.blueprint) }
    samples += WorkshopShowcase.frames.map { Sample($0.id.key, $0.blueprint) }
    samples += sixPortStudies()
    samples.append(Sample("bastion-snake", WorkshopReadyBuild.bastionSnake.blueprint))
    var hybrid = Sample("six-mount", ready[.tank]!)
    for (part, finish) in [(ChassisPart.core, ChassisFinish.pulse), (.arms, .fire), (.legs, .speed), (.back, .rocket)] {
        hybrid.chassis.fit(ready[finish]!.chassis[part])
    }
    hybrid.loadout = RobotLoadout(weapons: hybrid.loadout.weapons + ready[.rocket]!.loadout.weapons
                                  + ready[.pulse]!.loadout.weapons)!
    samples.append(hybrid)
    var bare = Sample("bare", ready[.tank]!)
    bare.loadout = RobotLoadout()
    samples.append(bare)
    var wrists = Sample("wrists", ready[.rocket]!)
    precondition(wrists.loadout.equip(.cannon, in: .armR, level: 4))
    precondition(wrists.loadout.equip(.beltgun, in: .armL, level: 8))
    samples.append(wrists)
    for weapon in WeaponID.allCases {
        var pair = Sample("pair-" + weapon.rawValue, ready[.tank]!)
        pair.loadout = RobotLoadout()
        for (index, slot) in weapon.preferredSlots.prefix(2).enumerated() {
            precondition(pair.loadout.equip(weapon, in: slot, level: index == 0 ? 1 : 7))
        }
        precondition(pair.loadout.weapons.count == 2)
        samples.append(pair)
    }
    for weapon in WeaponID.allCases where weapon.wristProfile == .inline {
        var full = Sample("quad-" + weapon.rawValue, ready[.tank]!)
        var tools = [EquippedWeapon]()
        for (index, slot) in [MountSlot.armL, .armR, .shL, .shR].enumerated() {
            tools.append(EquippedWeapon(weapon: weapon, slot: slot, level: 12,
                                        evolution: weapon.evolutions[index % weapon.evolutions.count])!)
        }
        tools.append(EquippedWeapon(weapon: .nanites, slot: .chest, level: 7)!)
        tools.append(EquippedWeapon(weapon: .mines, slot: .back, level: 7)!)
        full.loadout = RobotLoadout(weapons: tools)!
        samples.append(full)
    }
    for trial in WorkshopAbilityTrial.allCases {
        samples.append(Sample("trial-" + trial.rawValue, trial.blueprint))
    }
    for original in samples {
        for slot in [MountSlot.armL, .armR] where original.loadout[slot] != nil {
            var fitting = original
            fitting.isolate = slot
            fitting.name += "-fitting-" + slot.rawValue
            samples.append(fitting)
        }
    }
    guard !workshopOnly else { return samples }
    samples += RobotID.allCases.map { Sample($0) }
    // Use the same starter and family preview as the hangar, including the
    // unarmed placeholder for the random starter. Validate all 30 pairings.
    for robot in RobotID.allCases {
        for family in BuildGoal.families {
            var sample = Sample(robot)
            sample.name = "goal-\(robot.rawValue)-\(family.rawValue)"
            if robot.prototype.starter == .randomDamaging { sample.loadout = RobotLoadout() }
            let route = FamilyGoalRoute(family: family, chassis: sample.chassis, achievements: [])
            guard let preview = route.preview(on: sample.chassis) else {
                preconditionFailure("Cannot preview \(sample.name)")
            }
            sample.chassis = preview
            samples.append(sample)
        }
    }
    for build in catalog {
        var advanced = Sample("advanced-" + build.id.rawValue, build.blueprint)
        for part in advanced.chassis.modules { advanced.chassis.fit(part.withFinish(nil)) }
        samples.append(advanced)
    }
    var family = Sample("fort", ready[.tank]!)
    family.chassis.setFormAppearance(.init(family: .fort, profile: .b))
    samples.append(family)
    var spider = Sample("spider", ready[.fire]!)
    for part in spider.chassis.modules { spider.chassis.fit(part.withFinish(nil)) }
    spider.chassis.fit(ChassisModule(part: .legs, rank: 5, branch: .c)!)
    samples.append(spider)
    for robot in RobotID.allCases {
        for slot in [MountSlot.armL, .armR] {
            var fit = Sample(robot)
            fit.loadout = RobotLoadout()
            fit.isolate = slot
            fit.name += "-receiving-" + slot.rawValue
            precondition(fit.loadout.equip(.blaster, in: slot))
            samples.append(fit)
        }
    }
    for slot in [MountSlot.armL, .armR] {
        var fit = spider
        fit.loadout = RobotLoadout()
        fit.isolate = slot
        fit.name += "-receiving-" + slot.rawValue
        precondition(fit.loadout.equip(.flamer, in: slot))
        samples.append(fit)
    }
    return samples
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ reason: String) { description = reason }
}

func require(_ condition: Bool, _ reason: @autoclosure () -> String) throws {
    if !condition { throw Failure(reason()) }
}

func compose(_ sample: Sample, cache: inout [String: Asset]) throws -> (LiveMixedHeroFit, Asset, Geometry) {
    let snapshot = Battle(robot: sample.robot, seed: 72,
                          configuration: .init(evolutionRules: sample.chassis.revealsRecipeEarly),
                          startingLoadout: sample.loadout,
                          startingChassis: sample.chassis).snapshot
    guard let fit = LiveMixedHeroFit.match(robot: sample.robot, chassis: snapshot.chassis, loadout: snapshot.loadout,
                                           isolating: sample.isolate) else {
        throw Failure("no matching live rig")
    }
    var assets = [String: Asset]()
    for name in Set(fit.replacements.values).union([fit.baseModel]).sorted() where !name.isEmpty {
        let path = catalogURL.appendingPathComponent("LiveMixedHeroMesh-\(name).dataset/LiveMixedHeroMesh.json")
        if cache[name] == nil {
            do {
                cache[name] = try JSONDecoder().decode(Asset.self, from: Data(contentsOf: path))
            } catch { throw Failure("\(name) asset: \(error)") }
        }
        assets[name] = cache[name]
    }
    guard let base = assets[fit.baseModel],
          let model = Geometry.compose(fit: fit, assets: assets) else {
        throw Failure("composition failed for \(fit.renderKey)")
    }
    return (fit, base, model)
}

func renderMesh(_ model: Geometry, base: Asset, label: String) throws -> Hero.Mesh {
    guard let light = Hero.Mesh.point(base.light),
          let mesh = Hero.Mesh(model, pitch: base.pitch, light: light, family: .mixedHero,
                               referenceRadius: nil, framePeriod: nil, projectionCenter: base.projectionCenter,
                               canvas: base.canvas) else { throw Failure("renderer rejected " + label) }
    return mesh
}

func run(_ sample: Sample, cache: inout [String: Asset]) throws {
    let (fit, base, model) = try compose(sample, cache: &cache)
    func renderer(_ geometry: Geometry) throws -> Hero.Mesh {
        try renderMesh(geometry, base: base, label: fit.renderKey)
    }
    let required = requiredMarkers(sample)
    let mesh = try renderer(model)
    try checkGeometry(model, sample: sample, required: required)
    let frame = try checkMotion(sample, model: model, mesh: mesh, required: required)
    if let slot = sample.isolate, slot == .armR || slot == .armL {
        var bare = sample
        guard bare.loadout.remove(at: slot) else { throw Failure("missing tool for fitting") }
        let (unarmedFit, unarmedBase, unarmed) = try compose(bare, cache: &cache)
        let before = try renderMesh(unarmed, base: unarmedBase, label: unarmedFit.renderKey)
        try checkWristHandoff(sample, slot: slot, bare: bare.loadout, before: before, after: mesh)
    }
    if fit.isStock {
        // Presets bypass composition in the app. Check both paths agree.
        let direct = try checkMotion(sample, model: base.model, mesh: renderer(base.model), required: required)
        for marker in required {
            guard let a = direct.sockets[marker], let b = frame.sockets[marker],
                  hypot(a.x - b.x, a.y - b.y) < 1e-6 else { throw Failure("direct asset disagrees at \(marker)") }
        }
    }
    if !exportPath.isEmpty {
        try exportJSON(sample, base: base, fit: fit, geometry: model, projected: frame)
    }
    if !sweeping {
        print("ok \(sample.name): \(model.faces.count) faces, \(model.decals.count) decals, \(frame.visible.count) visible")
    }
}

var failures = 0
var cache = [String: Asset]()
if CommandLine.arguments.contains("--starters") {
    do { try checkStarterMotion(cache: &cache); exit(0) }
    catch { print("FAIL hangar: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--showcase") {
    do { try checkShowcase(cache: &cache); exit(0) }
    catch { print("FAIL frame gallery: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--installation") {
    do { try checkInstallation(cache: &cache); exit(0) }
    catch { print("FAIL installation: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--style") {
    do { try MainActor.assumeIsolated { try checkVisualStyle(cache: &cache) }; exit(0) }
    catch { print("FAIL field style: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--reactor") {
    do { try checkReactors(cache: &cache); exit(0) }
    catch { print("FAIL reactor: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--mechanisms") {
    do { try checkMechanisms(cache: &cache); exit(0) }
    catch { print("FAIL weapon motion: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--collection") {
    do { try checkThrownDiscs(); try checkCollection(cache: &cache); try checkSilhouettes(cache: &cache); exit(0) }
    catch { print("FAIL collection: \(error)"); exit(1) }
}
if CommandLine.arguments.contains("--movie") {
    do { try checkFilm(cache: &cache); exit(0) }
    catch { print("FAIL 3D movie: \(error)"); exit(1) }
}
var samples = cases()
if sweeping { samples += sweep(workshopOnly: workshopOnly) }
for sample in samples {
    do { try run(sample, cache: &cache) } catch {
        failures += 1
        print("FAIL \(sample.name): \(error)")
    }
}
if sweeping && !workshopOnly {
    do { try checkPartPortraits(cache: &cache) } catch {
        failures += 1
        print("FAIL part portraits: \(error)")
    }
    let folders = try FileManager.default.contentsOfDirectory(atPath: catalogURL.path)
    let available = Set(folders.filter { $0.hasPrefix("LiveMixedHeroMesh-run-") && $0.hasSuffix(".dataset") })
    let checked = Set(cache.keys.map { "LiveMixedHeroMesh-\($0).dataset" })
    let missed = available.subtracting(checked)
    if !missed.isEmpty {
        print("Unexercised campaign assets: \(missed.sorted().joined(separator: ", "))")
    }
}
let campaignAssets = cache.keys.filter { $0.hasPrefix("run-") }.count
print("\(samples.count - failures)/\(samples.count) rigs verified from \(cache.count) assets (\(campaignAssets) campaign)")
if failures != 0 { exit(1) }
