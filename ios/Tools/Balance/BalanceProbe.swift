import Foundation
import IskraCore

private enum Mode: String, CaseIterable {
    case quick, campaign

    func configuration(pacing: Pacing) -> BattleConfiguration {
        switch self {
        case .quick:
            .init(bossHealthScale: 0.82, waveIntervalScale: 0.84, restBetweenBosses: 10,
                  quickSortie: true, offersHammerSalvage: true, hybridTechniques: true,
                  earnedFirstUpgrade: pacing == .release)
        case .campaign:
            .init(offersHammerSalvage: true, offersSnakeSalvage: true, offersSpiderSalvage: true,
                  hybridTechniques: true, earnedFirstUpgrade: pacing == .release)
        }
    }

    var timeLimit: Double { self == .quick ? BattleConfiguration.quickSortieDuration + 1 : 660 }
}

private enum Pacing: String, CaseIterable {
    case legacy, release
}

private struct Sample: Encodable {
    let second: Int
    let level: Int
    let kills: Int
    let weaponCount: Int
    let evolutionCount: Int
    let healthRatio: Double
    let enemyCount: Int
}

private struct BossSample: Encodable {
    let id: String
    let arrivedAt: Double
    var defeatedAt: Double?
    var levelAtDefeat: Int?
    var healthAtDefeat: Double?
    var goalRankAtDefeat: Int?
}

private struct EditionSample: Encodable {
    let elapsed: Double
    let rarity: String
    let source: String
    let installed: Bool
}

private struct Run: Encodable {
    let mode: String
    let pacing: String
    let prototype: String
    let seed: UInt64
    let startingWeapon: String?
    let goal: String?
    var goalReachedAt: Double?
    var firstUpgradeAt: Double?
    var firstBranchAt: Double?
    var firstEvolutionAt: Double?
    var bosses: [BossSample] = []
    var editions: [EditionSample] = []
    var samples: [Sample] = []
    var outcome = ""
    var endedAt = 0.0
    var finalHealthRatio = 1.0
    var finalLevel = 1
    var weapons: [String] = []
    var branches: [String] = []
    var bossesDefeated = 0
    var kills = 0
    var healthLossWindows = 0
    var peakEnemies = 0
}

private struct DropOdds: Encodable {
    let source: String
    let rarePercent: Double
    let epicPercent: Double
    let legendaryPercent: Double

    init(_ source: CampaignEditionSource, dry: Bool = false) {
        self.source = editionSource(source) + (dry ? "-dry" : "")
        let odds = CampaignRewards.editionOdds(for: source, dry: dry)
        rarePercent = odds.rare
        epicPercent = odds.epic
        legendaryPercent = odds.legendary
    }
}

private struct Report: Encodable {
    let map = "rust"
    let secondsPerDecision = 0.1
    let pilots = "stock-prototypes"
    let odds: [DropOdds]
    let runs: [Run]
}

private func editionSource(_ source: CampaignEditionSource) -> String {
    switch source {
    case .cache: "cache"
    case .elite: "elite"
    case .boss(let number): "boss-\(number)"
    }
}

@main
struct BalanceProbe {
    static func main() throws {
        let options = try Options(Array(CommandLine.arguments.dropFirst()))
        var runs: [Run] = []
        for pacing in options.pacing {
            for mode in options.modes {
                for robot in options.prototypes {
                    for seed in options.seeds {
                        runs.append(simulate(mode: mode, pacing: pacing, robot: robot, seed: seed))
                    }
                }
            }
        }
        let odds = [DropOdds(.cache), DropOdds(.elite)] + (1...5).map { DropOdds(.boss($0)) }
            + [DropOdds(.boss(4), dry: true)]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(Report(odds: odds, runs: runs)))
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}

private struct Options {
    var modes = Mode.allCases
    var pacing: [Pacing] = [.release]
    var prototypes = RobotID.allCases
    var seeds: [UInt64] = [7, 28, 74]

    init(_ arguments: [String]) throws {
        guard arguments.count.isMultiple(of: 2) else { throw InvalidArguments() }
        for index in stride(from: 0, to: arguments.count, by: 2) {
            let field = arguments[index]
            let values = arguments[index + 1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            switch field {
            case "--mode":
                modes = values.compactMap(Mode.init(rawValue:))
                guard modes.count == values.count, !modes.isEmpty, Set(modes).count == modes.count else {
                    throw InvalidArguments()
                }
            case "--pacing":
                pacing = values.compactMap(Pacing.init(rawValue:))
                guard pacing.count == values.count, !pacing.isEmpty, Set(pacing).count == pacing.count else {
                    throw InvalidArguments()
                }
            case "--prototypes":
                prototypes = values.compactMap(RobotID.init(rawValue:))
                guard prototypes.count == values.count, !prototypes.isEmpty, Set(prototypes).count == prototypes.count else {
                    throw InvalidArguments()
                }
            case "--seeds":
                seeds = values.compactMap(UInt64.init)
                guard seeds.count == values.count, !seeds.isEmpty, seeds.count <= 64,
                      Set(seeds).count == seeds.count else { throw InvalidArguments() }
            default:
                throw InvalidArguments()
            }
        }
    }
}

private struct InvalidArguments: LocalizedError {
    var errorDescription: String? {
        "Usage: run.sh [--mode quick,campaign] [--pacing legacy,release] [--prototypes iskra,razryad,goliath,osa,pepel,omega] [--seeds 7,28,74]"
    }
}

private func simulate(mode: Mode, pacing: Pacing, robot: RobotID, seed: UInt64) -> Run {
    let goal = pilotGoal(for: robot)
    let battle = Battle(map: .rust, robot: robot, seed: seed, configuration: mode.configuration(pacing: pacing),
                        armoryEnabled: true, startingBuildGoal: goal)
    var state = battle.snapshot
    let startingWeapon = state.loadout?.weapons.first?.weapon.rawValue
    var run = Run(mode: mode.rawValue, pacing: pacing.rawValue, prototype: robot.rawValue,
                  seed: seed, startingWeapon: startingWeapon,
                  goal: state.buildGoal?.goal.id)
    var observedEditions = Set<Int>()
    var observedBosses = Set<BossID>()
    var sampledSecond = -1
    var decision = 0
    var previousHealth = state.hud.health

    // 0.1s decisions drive the 60 Hz simulation. Game time freezes while choices and assemblies run.
    // The limit counts decisions as well so a broken menu cannot stall the release check indefinitely.
    while decision < Int((mode.timeLimit + 200) * 10) {
        run.peakEnemies = max(run.peakEnemies, state.enemies.count)
        if let boss = state.hud.boss, observedBosses.insert(boss).inserted {
            run.bosses.append(BossSample(id: boss.rawValue, arrivedAt: state.hud.elapsed))
        }
        if state.hud.bossesDefeated > run.bossesDefeated, let index = run.bosses.indices.last {
            run.bosses[index].defeatedAt = state.hud.elapsed
            run.bosses[index].levelAtDefeat = state.hud.level
            run.bosses[index].healthAtDefeat = state.hud.health / state.hud.maxHealth
            run.bosses[index].goalRankAtDefeat = state.buildGoal?.rank
            run.bossesDefeated = state.hud.bossesDefeated
        }
        if state.buildGoal?.status == .complete, run.goalReachedAt == nil { run.goalReachedAt = state.hud.elapsed }
        if state.hud.health < previousHealth { run.healthLossWindows += 1 }
        previousHealth = state.hud.health
        for event in state.editionEvents where observedEditions.insert(event.id).inserted {
            let (rarity, source, installed): (WeaponRarity, CampaignEditionSource, Bool) = switch event.change {
            case .installed(let find): (find.rarity, find.source, true)
            case .reserved(let reserve): (reserve.rarity, reserve.source, false)
            }
            run.editions.append(.init(elapsed: state.hud.elapsed, rarity: rarity.rawValue,
                                      source: editionSource(source), installed: installed))
        }
        if state.hud.level > 1, run.firstUpgradeAt == nil { run.firstUpgradeAt = state.hud.elapsed }
        if state.chassis?.modules.contains(where: { $0.branch != nil }) == true, run.firstBranchAt == nil {
            run.firstBranchAt = state.hud.elapsed
        }
        if state.loadout?.weapons.contains(where: { $0.evolution != nil }) == true, run.firstEvolutionAt == nil {
            run.firstEvolutionAt = state.hud.elapsed
        }
        let second = Int(state.hud.elapsed)
        if second > sampledSecond {
            sampledSecond = second
            run.samples.append(.init(second: second, level: state.hud.level, kills: state.hud.kills,
                                     weaponCount: state.loadout?.weapons.count ?? 0,
                                     evolutionCount: state.loadout?.weapons.filter { $0.evolution != nil }.count ?? 0,
                                     healthRatio: state.hud.health / state.hud.maxHealth, enemyCount: state.enemies.count))
        }

        if let result = state.result {
            run.outcome = switch result.phase {
            case .victory: "clear"
            case .defeated: "defeat"
            case .withdrawn: "withdrawn"
            default: "ended"
            }
            break
        }
        if mode == .campaign, state.hud.bossesDefeated >= 2 {
            run.outcome = "two-bosses"
            break
        }
        if state.hud.elapsed >= mode.timeLimit {
            run.outcome = "timeout"
            break
        }
        if state.hammerSalvagePending {
            _ = battle.installHammerDrive(.legs)
        } else if state.snakeSalvagePending {
            _ = battle.storeSnakeDrive()
        } else if state.phase == .choosingUpgrade {
            if let choice = bestChoice(in: state, robot: robot) {
                battle.choose(choice)
            } else if let choice = state.upgradeChoices.first {
                battle.choose(choice)
            }
        } else {
            if state.editionReserve?.offer != nil, state.chassisAssembly == nil {
                _ = battle.installCampaignEditionReserve()
            }
            let input = steer(state, robot: robot)
            let closeEnemies = state.enemies.filter { gap($0.position, state.playerPosition) < 112 }.count
            let overdrive = state.hud.overdriveProgress >= 1 && (state.hud.boss != nil || closeEnemies >= 5)
            let dash = state.dashCharges > 0 && !state.isDashing && !overdrive &&
                danger(at: state.playerPosition, state: state) > 2
            battle.setPrototypeOverdriveViewport(.init(center: state.playerPosition, halfExtent: Vector2(x: 230, y: 400)))
            for tick in 0..<6 {
                battle.step(seconds: 1.0 / 60, movement: input, dash: tick == 0 && dash, overdrive: tick == 0 && overdrive)
            }
        }
        decision += 1
        state = battle.snapshot
    }
    run.outcome = run.outcome.isEmpty ? "decision-limit" : run.outcome
    run.endedAt = state.hud.elapsed
    run.finalHealthRatio = state.hud.health / state.hud.maxHealth
    run.finalLevel = state.hud.level
    run.kills = state.hud.kills
    run.weapons = state.loadout?.weapons.map { weapon in
        "\(weapon.weapon.rawValue):\(weapon.level)\(weapon.evolution.map { ":\($0.rawValue)" } ?? "")"
    }.sorted() ?? []
    run.branches = state.chassis?.modules.compactMap { module in
        module.branch.map { "\(module.part.rawValue):\($0.rawValue):\(module.rank)" }
    }.sorted() ?? []
    return run
}

private func pilotGoal(for robot: RobotID) -> BuildGoal {
    switch robot {
    case .iskra: .part(.head, .b)
    case .razryad: .weapon(.arc)
    case .goliath: .part(.legs, .a)
    case .osa: .weapon(.drones)
    case .pepel: .weapon(.flamer)
    case .omega: .part(.back, .a)
    }
}

private func bestChoice(in state: BattleSnapshot, robot: RobotID) -> ArmoryChoice? {
    let lowHealth = state.hud.health < state.hud.maxHealth * 0.58
    let weapons = state.loadout?.weapons ?? []
    let priority: [WeaponID] = switch robot {
    case .iskra: [.missiles, .rail, .trigon, .cryo]
    case .razryad: [.blaster, .cryo, .rail, .arc]
    case .goliath: [.cannon, .beltgun, .shock, .missiles]
    case .osa: [.blaster, .drones, .trigon, .missiles]
    case .pepel: [.flamer, .gravity, .magnet, .missiles]
    case .omega: [.rail, .mines, .arc, .cannon]
    }
    func score(_ offer: ArmoryChoice) -> Int {
        if offer.kind == .upgrade(.repair), lowHealth { return 100 }
        if offer.isEvolution { return 90 }
        if weapons.count == 1, case .equip(let weapon, _) = offer.kind,
           weapon != .deflector, weapon != .magnet {
            return 82 + (priority.contains(weapon) ? 5 : 0)
        }
        if state.buildGoal?.matches(offer) == true { return 78 }
        switch offer.kind {
        case .equip(let weapon, _):
            let rank = priority.firstIndex(of: weapon).map { 10 - $0 * 2 } ?? 0
            let utility = weapon == .deflector || weapon == .magnet ? -10 : 0
            return (weapons.count < 3 ? 53 : weapons.count < 4 ? 35 : 12) + rank + utility
        case .rankUp(let weapon): return priority.contains(weapon) ? 48 : 38
        case .module: return 30
        case .branch: return 34
        case .upgrade(.armor): return lowHealth ? 55 : 18
        case .upgrade(.repair): return 8
        case .upgrade: return 20
        default: return 0
        }
    }
    return state.armoryChoices.enumerated().max {
        let lhs = score($0.element), rhs = score($1.element)
        return lhs == rhs ? $0.offset > $1.offset : lhs < rhs
    }?.element
}

private func steer(_ state: BattleSnapshot, robot: RobotID) -> Vector2 {
    let position = state.playerPosition
    let lowHealth = state.hud.health < state.hud.maxHealth * 0.72
    let obstacles = state.obstacles.filter { gap($0.position, position) < 225 }
    let loot = state.pickups.filter { pick in
        if obstacles.contains(where: { clearance(of: pick.position, from: $0) < state.playerRadius - 5 }) {
            return false
        }
        if pick.kind == .repair { return lowHealth }
        return pick.kind == .experience || pick.kind == .trophy || pick.kind == .supply || pick.kind == .attractor
    }
    func lootCost(_ pick: PickupState) -> Double {
        gap(position, pick.position) * (pick.kind == .trophy || pick.kind == .repair ? 0.45 : 1)
    }
    let desired: Vector2
    let boss = state.enemies.first(where: { $0.boss != nil && $0.serpentBody == nil })
    if let target = loot.min(by: { lootCost($0) < lootCost($1) }),
       boss == nil || gap(position, target.position) < (target.kind == .repair ? 95 : 32) {
        desired = unit(dx: target.position.x - position.x, dy: target.position.y - position.y)
    } else if let boss {
        let dx = position.x - boss.position.x, dy = position.y - boss.position.y
        let range = robot == .pepel || robot == .goliath ? 106.0 : 164.0
        let standoff = max(-0.88, min(0.88, (range - hypot(dx, dy)) / 66))
        let away = unit(dx: dx, dy: dy)
        desired = unit(dx: -away.y * 0.62 + away.x * standoff, dy: away.x * 0.62 + away.y * standoff)
    } else if let enemy = state.enemies.min(by: { gap($0.position, position) < gap($1.position, position) }) {
        let dx = enemy.position.x - position.x, dy = enemy.position.y - position.y
        let toward = unit(dx: dx, dy: dy)
        let approach = max(-0.75, min(1, (hypot(dx, dy) - 70) / 50))
        desired = unit(dx: toward.x * approach - toward.y * 0.42, dy: toward.y * approach + toward.x * 0.42)
    } else {
        let t = state.hud.elapsed * 0.23
        desired = unit(dx: cos(t) - position.x / 490, dy: sin(t) - position.y / 490)
    }
    let directions = [0.0, 0.45, -0.45, 0.9, -0.9, 1.45, -1.45, 2.2, -2.2, Double.pi].map { angle in
        Vector2(x: desired.x * cos(angle) - desired.y * sin(angle),
                y: desired.x * sin(angle) + desired.y * cos(angle))
    }
    let nearEnemies = state.enemies.filter { gap($0.position, position) < 145 && $0.health > 0 }
    func cost(_ choice: Vector2) -> Double {
        let ahead = Vector2(x: position.x + choice.x * robot.data.moveSpeed * 0.3,
                            y: position.y + choice.y * robot.data.moveSpeed * 0.3)
        var cost = danger(at: ahead, state: state) - choice.x * desired.x - choice.y * desired.y
        for enemy in nearEnemies {
            let clearance = gap(ahead, enemy.position) - enemy.radius - state.playerRadius
            cost += max(0, 24 - clearance) * 0.06
        }
        for obstacle in obstacles {
            cost += max(0, state.playerRadius + 6 - clearance(of: ahead, from: obstacle)) * 0.16
        }
        let edge = Battle.halfArena - 50
        cost += max(0, max(abs(ahead.x), abs(ahead.y)) - edge) * 0.1
        return cost
    }
    return directions.min { cost($0) < cost($1) } ?? desired
}

private func clearance(of point: Vector2, from obstacle: BattleObstacleState) -> Double {
    let dx = abs(point.x - obstacle.position.x), dy = abs(point.y - obstacle.position.y)
    switch obstacle.shape {
    case .circle(let radius): return hypot(dx, dy) - radius
    case .rectangle(let halfWidth, let halfDepth):
        let x = dx - halfWidth, y = dy - halfDepth
        return max(x, y) <= 0 ? max(x, y) : hypot(max(0, x), max(0, y))
    case .posts(let radius, let halfSpan): return hypot(dx - halfSpan, dy) - radius
    }
}

private func danger(at point: Vector2, state: BattleSnapshot) -> Double {
    var risk = 0.0
    for cue in state.telegraphs where cue.isActive || cue.progress >= 0.56 {
        switch cue.kind {
        case .repair, .support, .bossArrival: continue
        default: break
        }
        if covers(cue.shape, point: point) { risk += cue.isActive ? 3.8 : 2.6 }
    }
    for hazard in state.hazards where hazard.phase != .idle && hazard.kind != .current {
        if gap(point, hazard.position) < hazard.radius + 8 { risk += hazard.phase == .active ? 3.3 : 1.4 }
    }
    return risk
}

private func covers(_ shape: TelegraphShape, point: Vector2) -> Bool {
    switch shape {
    case .circle(let center, let radius): return gap(center, point) < radius + 8
    case .ring(let center, let inner, let outer):
        let distance = gap(center, point)
        return distance > inner - 8 && distance < outer + 8
    case .lane(let start, let end, let width):
        return nearSegment(point, start: start, end: end, startWidth: width, endWidth: width)
    case .fan(let start, let end, let near, let far):
        return nearSegment(point, start: start, end: end, startWidth: near, endWidth: far)
    case .cross(let center, let reach, let width):
        let dx = abs(center.x - point.x), dy = abs(center.y - point.y)
        return max(dx, dy) < reach + 8 && min(dx, dy) < width / 2 + 8
    case .safe: return false
    }
}

private func nearSegment(_ point: Vector2, start: Vector2, end: Vector2, startWidth: Double, endWidth: Double) -> Bool {
    let x = end.x - start.x, y = end.y - start.y
    let squared = x * x + y * y
    guard squared > 1e-8 else { return gap(point, start) < startWidth / 2 + 8 }
    let t = max(0, min(1, ((point.x - start.x) * x + (point.y - start.y) * y) / squared))
    let radius = (startWidth + (endWidth - startWidth) * t) / 2 + 8
    return hypot(point.x - start.x - t * x, point.y - start.y - t * y) < radius
}

private func unit(dx: Double, dy: Double) -> Vector2 {
    let size = hypot(dx, dy)
    return size > 1e-8 ? Vector2(x: dx / size, y: dy / size) : Vector2(x: 1)
}

private func gap(_ a: Vector2, _ b: Vector2) -> Double { hypot(a.x - b.x, a.y - b.y) }
