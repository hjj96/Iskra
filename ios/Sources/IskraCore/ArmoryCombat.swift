import Foundation

public struct ArmoryChoice: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case equip(WeaponID, MountSlot)
        case rankUp(WeaponID)
        case module(WeaponCatalyst)
        case branch(ChassisPart, ChassisBranchID)
        case upgrade(Upgrade)
        case expeditionFiller(SupplementalExpeditionFiller)
        case evolve(WeaponID, EvolutionID)
    }

    public let kind: Kind
    public let level: Int

    /// Only ambiguous families need an explicit address. Single-gun replays
    /// retain the original card IDs. For a copy this is its new socket.
    public let addressedSlot: MountSlot?

    init(kind: Kind, level: Int, addressedSlot: MountSlot? = nil) {
        self.kind = kind
        self.level = level
        self.addressedSlot = addressedSlot
    }

    public var isCopy: Bool {
        if case .equip = kind { return addressedSlot != nil }
        return false
    }

    var banishKey: String {
        switch kind {
        case .equip(let weapon, _): "equip/\(weapon.rawValue)"
        case .rankUp(let weapon): "rank/\(weapon.rawValue)"
        case .module(let module): "module/\(module.rawValue)"
        case .branch(let part, let branch): "branch/\(part.rawValue)/\(branch.rawValue)"
        case .upgrade(let upgrade): "upgrade/\(upgrade.rawValue)"
        case .expeditionFiller(let filler): "expeditionFiller/\(filler.rawValue)"
        case .evolve(let weapon, let path): "evolve/\(weapon.rawValue)/\(path.rawValue)"
        }
    }

    public var id: String {
        let base = "\(banishKey)/\(level)"
        return addressedSlot.map { base + "/" + $0.rawValue } ?? base
    }

    var canBeBanished: Bool {
        switch kind {
        case .branch, .evolve, .expeditionFiller, .upgrade(.repair): false
        case .equip, .rankUp, .module, .upgrade: true
        }
    }

    public var isEvolution: Bool {
        if case .evolve = kind { return true }
        return false
    }

    public var chassisPart: ChassisPart? {
        switch kind {
        case .module(let part), .branch(let part, _): part
        default: nil
        }
    }

    public var chassisBranch: ChassisBranchID? {
        if case .branch(_, let branch) = kind { return branch }
        return nil
    }

    public var weapon: WeaponID? {
        switch kind {
        case .equip(let id, _), .rankUp(let id), .evolve(let id, _): id
        case .module, .branch, .upgrade, .expeditionFiller: nil
        }
    }

    public var slot: MountSlot? {
        if case .equip(_, let slot) = kind { return slot }
        return addressedSlot
    }

    public var name: String {
        switch kind {
        case .equip(let weapon, _): weapon.displayName
        case .rankUp(let weapon): "\(weapon.displayName) · ур. \(level)"
        case .module(let module): "\(module.displayName) · МК-\(["I", "II", "III", "IV", "V"][max(0, min(4, level - 1))])"
        case .branch(let part, let branch): part.chassisDefinition.branch(branch)?.name ?? part.displayName
        case .upgrade(let upgrade): upgrade.name
        case .expeditionFiller(let filler): filler.name
        case .evolve(_, let path): path.displayName
        }
    }

    public var summary: String {
        switch kind {
        case .equip(let weapon, _): weapon.definition.summary
        case .rankUp(let weapon): weapon.definition.levels.first { $0.level == level }?.summary ?? weapon.definition.summary
        case .module(let part):
            part.chassisDefinition.ranks.first { $0.rank == level }?.summary ?? "Выберите ветку развития"
        case .branch(let part, let branch): part.chassisDefinition.branch(branch)?.ranks.first?.summary ?? ""
        case .upgrade(let upgrade): upgrade.summary
        case .expeditionFiller(let filler): filler.summary
        case .evolve(_, let path): path.definition.summary
        }
    }
}

public enum WeaponEffectKind: String, Equatable, Sendable {
    case shot, beam, arc, zone, blast, shield, swing, impact, warning, expirySpark
    case triangleLaunch, triangleCut, triangleLatch, guidance

    var ownsTacticalCue: Bool {
        self == .warning || self == .zone || self == .shield || self == .guidance
    }
}

public enum WeaponVisualBudget {
    public static let renderLimit = 88

    /// A camera hold has already played short flashes from the frozen
    /// hit frame. Both helmet and gun emitters must retire them together.
    /// Sustained effects and tactical cues still belong to the live fight.
    public static func carriesOver(_ kind: WeaponEffectKind, start: Double, duration: Double,
                                   after hit: Double, heldFor hold: Double) -> Bool {
        guard start <= hit, start + duration <= hit + hold else { return true }
        switch kind {
        case .beam, .blast, .arc, .impact, .shot, .swing, .expirySpark: return false
        default: return true
        }
    }

    public static func active(_ effects: [WeaponEffectState], at visualTime: Double) -> [WeaponEffectState] {
        // The carried swarm is rendered continuously, independent of damage
        // ticks. Secondary goo and saw clouds have fixed world-space origins.
        let visible = effects.filter {
            !($0.weapon == .nanites && $0.kind == .zone && $0.usesMountedOrigin)
                && visualTime >= $0.time && visualTime - $0.time < $0.duration
        }
        guard visible.count > renderLimit else { return visible }
        let last = latestSources(visible, at: visualTime)
        var excess = visible.count - renderLimit
        let reserved = visible.filter { effect in
            guard excess > 0, !effect.kind.ownsTacticalCue, !protect(effect, last) else { return true }
            excess -= 1
            return false
        }
        guard excess > 0 else { return reserved }
        // Mine boundaries and warning zones always outrank decorative light.
        let tactical = reserved.filter { effect in
            guard excess > 0, !effect.kind.ownsTacticalCue else { return true }
            excess -= 1
            return false
        }
        return Array(tactical.suffix(renderLimit))
    }

    /// The latest active emission for each socket gets first use of the
    /// light budget. A cryo fork's two tips share the same timestamp.
    private static func latestSources(_ effects: [WeaponEffectState], at time: Double) -> [MountSlot: Double] {
        var last: [MountSlot: Double] = [:]
        for effect in effects where effect.usesMountedOrigin && time >= effect.time && time - effect.time < effect.duration {
            if effect.kind == .beam || effect.kind == .arc || effect.kind == .shot {
                last[effect.slot] = max(last[effect.slot] ?? effect.time, effect.time)
            }
        }
        return last
    }

    private static func protect(_ effect: WeaponEffectState, _ last: [MountSlot: Double]) -> Bool {
        guard last[effect.slot] == effect.time else { return false }
        switch effect.kind {
        case .shot, .arc: return effect.usesMountedOrigin
        case .beam: return effect.usesMountedOrigin || effect.weapon == .cryo || effect.weapon == .flamer
        default: return false
        }
    }

    static func discardIndex(_ effects: [WeaponEffectState], at time: Double) -> Int? {
        if let expired = effects.firstIndex(where: { time - $0.time >= $0.duration }) { return expired }
        let last = latestSources(effects, at: time)
        return effects.firstIndex(where: { !$0.kind.ownsTacticalCue && !protect($0, last) })
            ?? effects.firstIndex(where: { !$0.kind.ownsTacticalCue })
    }
}

public enum WeaponProjectileStyle: String, Equatable, Sendable {
    case bolt, tracer, shell, rocket, grenade, disc, triangle, drone, reflect, thrown

    static let rocketHeightProjection = cos(0.42)

    public static func rocketIgnitionDelay(for evolution: EvolutionID?) -> Double {
        switch evolution {
        case .carpet: 0.08
        case .skyguard: 0.065
        default: 0.10
        }
    }
}

public struct WeaponFlameEmission: Equatable, Sendable {
    public let interval: Double
    public let rate: Double
    public let cone: Double
    public let area: Double
    public let lifetime: Double
    public let angularVelocity: Double
    public let emissionDelay: Double
    /// Forward charges can share a barrel while retaining independent paths.
    public internal(set) var lane: Int = 0
}

public struct WeaponEffectState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let weapon: WeaponID
    public internal(set) var slot: MountSlot
    public let evolution: EvolutionID?
    public let usesMountedOrigin: Bool
    public let kind: WeaponEffectKind
    public internal(set) var position: Vector2
    public internal(set) var target: Vector2
    public internal(set) var heading: Double
    public let radius: Double
    public let time: Double
    public let duration: Double
    public var mountPort: WeaponMountPort? = nil
    public var link: WeaponLink? = nil
    public var altitude = 0.0
    public var targetAltitude = 0.0
    public var flameEmission: WeaponFlameEmission? = nil
    public var isThermalVent = false
    public var armingDuration: Double? = nil
    public internal(set) var focusRadius: Double? = nil
    public internal(set) var impactProjectileID: Int? = nil
    public internal(set) var impactAge: Double = 0
    public internal(set) var secondaryBurst: Bool = false
    /// First actual contact of a piercing ice pulse. Never a predicted hit.
    public internal(set) var frostContact: Vector2? = nil
}

public struct RocketAudioPulse: Identifiable, Equatable, Sendable {
    public enum Cue: Hashable, Sendable {
        case launch, blast, intercept
    }

    /// Ordered within a battle and independent of simulation object identifiers.
    public let id: Int
    public let time: Double
    public let cue: Cue
}

public struct SkyguardTargetLock: Equatable, Sendable {
    public let targetID: Int
    public let expiresAt: Double

    public func opacity(at time: Double) -> Double {
        max(0, min(1, (expiresAt - time) * 5))
    }
}

struct ArmoryRuntime {
    private static let rocketAudioCapacity = 32
    private static let rocketAudioLifetime = 0.30
    private var rocketAudio = [RocketAudioPulse]()
    private var nextRocketAudioID = 0
    var weapons: [MountSlot: MountedWeaponRuntime] = [:]
    var triangleDockOffsets: [MountSlot: TriangleDockOffsets] = [:]
    var effects = [WeaponEffectState]()
    var mountSignals: [WeaponMountSignal] = []
    var fields = [WeaponField]()
    var nextInterruptionAt: [Int: Double] = [:]
    var cascadeMarks: [Int: Double] = [:]
    var cascadeReadyAt = 0.0
    var designations: [Int: Double] = [:]
    var pendingRockets = [RocketFollowup]()
    var triggeredSalvos: [Int: TriggeredRocketSalvo] = [:]
    var skyguardTargetLock: SkyguardTargetLock?
    var linkPulses: [WeaponLinkPulse] = []
    var announcedLinks = Set<WeaponLink>()
    var seenTechniques = Set<WeaponTechnique>()
    var rustSawReadyAt: [Int: Double] = [:]

    mutating func recordRocketAudio(_ cue: RocketAudioPulse.Cue, at time: Double) {
        if rocketAudio.count == Self.rocketAudioCapacity { rocketAudio.removeFirst() }
        nextRocketAudioID += 1
        rocketAudio.append(RocketAudioPulse(id: nextRocketAudioID, time: time, cue: cue))
    }

    func rocketAudioPulses(at time: Double) -> [RocketAudioPulse] {
        rocketAudio.filter { time - $0.time < Self.rocketAudioLifetime }
    }
}

struct MountedWeaponRuntime {
    var evolution: EvolutionID?
    var cooldown = 0.0
    var cycleDuration = 0.0
    var reserve = 0.0
    var pulse = 0.0
    var active = 0.0
    var shots = 0
    var fired = 0
    var salvo: Int?
    var hasLaunchedMainRocket = false
    var targetID: Int?
    var guidedTargets: [Int] = []
    var rotary = RotaryMotion()
    var swivel = MountSwivel()
    var triangle = TriangleReceiver()
    var aim = BattlePoint(x: 0, y: -1)
    var pressureOrigin: BattlePoint?
    var railPrimer: RailPrimer?
    var primedUntil: Double?
    var rayLatch: (time: Double, until: Double, angle: Double, fork: Double, split: Bool)?
    var focusDistance = 0.0
    var walked = 0.0
    var stationary = 0.0
    var escort: EscortFlight?
    var solarIgnition: Double?
    var nextContactAt: [Int: Double] = [:]
    var frozen = Set<Int>()
    var held = [Int]()
}

struct WeaponFlight {
    var mount: EquippedWeapon
    let style: WeaponProjectileStyle
    var mountPort: WeaponMountPort?
    var targetID: Int?
    var launch: BattlePoint?
    var projectedAim: ProjectileAim?
    var headingRate = 0.0
    var speed = 0.0
    var splash = 0.0
    var splashDamage = 0.0
    var airDamage = 1.0
    var burn = 0.0
    var corrosion = 0.0
    var ricochet = 0.0
    var ricochetAccelerates = false
    var bounceWalls = false
    var returns = false
    var returning = false
    var triangle: TriangleFlight?
    var knockback = 0.0
    var altitude = 0.0
    var flightDuration = 0.0
    var endpoint: BattlePoint?
    var minFocusRadius = 0.0
    var outerDamage = 1.0
    var throwID: Int?
    var slamDamage = 0.0
    var ignitesGround = false
    var salvo: Int?
    var strikeZone: BattlePoint?
    var strikeRadius = 0.0
    var designation = 0.0
    var link: WeaponLink?
    var interceptorAirLock = false
    var nextMeteorTrailAt = 0.0

    mutating func liftRocket(from origin: BattlePoint, toward target: Unit?, age: Double, dt: Double) {
        let ignition = WeaponProjectileStyle.rocketIgnitionDelay(for: mount.evolution)
        let flightAge = age - ignition
        guard flightAge > 0 else { return }
        let poweredStep = min(dt, flightAge)
        let distance = target.map { ($0.position - origin).length }
        let lift: Double
        let rate: Double
        if mount.evolution == .skyguard {
            let range = distance ?? 0
            lift = interceptorAirLock ? (target?.radius ?? 14) * 0.5 + min(16, range * 0.09) : min(21, range * 0.18)
            rate = 13
        } else {
            lift = min(34, (distance ?? 160) * 0.3) * min(1, flightAge / 0.3)
            rate = 6
        }
        // Altitude is already projected vertically in the sprite and wake. Combat stays in the ground plane.
        let projected = lift * WeaponProjectileStyle.rocketHeightProjection
        altitude += (projected - altitude) * min(1, poweredStep * rate)
    }
}

struct WeaponBurn {
    var mount: EquippedWeapon?
    var damage: Double
    var until: Double
    var nextTick: Double
    var deathBlast: Double = 0
    var scalesWithPrototype = false
}

struct RocketFollowup {
    var mount: EquippedWeapon
    let salvo: Int
    let center: BattlePoint
    let radius: Double
    let blast: Double
    let damage: Double
    let due: Double
}

struct TriggeredRocketSalvo {
    let expiresAt: Double
    var followupLaunchSoundPlayed = false
}

struct WeaponField {
    enum Behavior {
        case mine, timedBlast, gravity, horizon, cloud, shock, faultlineLink
    }

    let id: Int
    var mount: EquippedWeapon
    let behavior: Behavior
    var center: BattlePoint
    var offset = BattlePoint.zero
    var age = 0.0
    var duration: Double
    var radius: Double
    var damage: Double
    var delay = 0.0
    var trigger = 0.0
    var pull = 0.0
    var execute = 0.0
    var stun = 0.0
    var knockback = 0.0
    var blast = 0.0
    var interval = 0.25
    var nextTick = 0.0
    var carried = false
    var submunitions = 0
    var hit = Set<Int>()
    var link: WeaponLink?
}

extension Battle {
    var sustainedWeaponPower: Double {
        robot.data.damageMultiplier + permanentUpgrades.damage + chassisAttributes[.might]
    }

    var weaponPower: Double {
        sustainedWeaponPower * (overdriveRemaining > 0 ? 1.5 : 1) * chassisSiegeMultiplier
    }

    var armoryArea: Double {
        1 + permanentUpgrades.area + chassisAttributes[.area] + prototypeInnateAttributes[.area]
    }

    var armoryDuration: Double { 1 + permanentUpgrades.duration + chassisAttributes[.duration] }

    func combatStats(for mount: EquippedWeapon) -> WeaponStats {
        let stats = mount.stats
        guard chassisBuild != nil else { return stats }
        var numbers = stats.numbers
        if let speed = numbers["speed"] { numbers["speed"] = speed * (1 + chassisAttributes[.projSpd]) }
        if let count = numbers["amount"] { numbers["amount"] = max(1, count + chassisAttributes[.amount].rounded()) }
        if let burn = numbers["burn"] {
            numbers["burn"] = burn * (1 + chassisAttributes[.burn] + prototypeInnateAttributes[.burn])
        }
        if mount.weapon == .arc {
            let scale = 1 + chassisAttributes[.arcDmg] + prototypeInnateAttributes[.arcDmg]
            numbers["dmg", default: 0] *= scale
            if let thunder = numbers["big"] { numbers["big"] = thunder * scale }
        }
        return WeaponStats(numbers, flags: stats.flags)
    }

    func estimatedArmoryDamage(_ loadout: RobotLoadout) -> Double {
        let sustained = loadout.weapons.reduce(0.0) { total, mount in
            let stats = combatStats(for: mount)
            let damage = stats.number("dmg")
            let cd = max(0.3, stats.number("cd", default: 2))
            let hits = stats.number("amount", default: stats.number("rounds", default: 1))
            var estimate = damage * hits / cd
            switch mount.weapon {
            case .drones: estimate = damage * hits * 0.38
            case .arc: estimate *= 0.65
            case .blaster: estimate *= 1
            case .missiles: estimate *= 0.62
            case .flamer: estimate = damage * 6 * stats.number("dur", default: 1) / cd
            case .gravity: estimate = damage * 1.8
            case .cryo: estimate = damage * 4 * stats.number("dur", default: 1) / cd
            case .mines, .nanites, .shock, .magnet: estimate *= 0.45
            case .rail, .saw, .volt, .beltgun, .cannon, .grenadeLauncher: estimate *= 0.82
            case .deflector: estimate = 0
            }
            return total + estimate
        }
        // Short-range and utility weapons rarely deal their combined peak damage to an active boss.
        return sustained / (max(0.5, outputCooldown) * (1 + 0.22 * Double(max(0, loadout.weapons.count - 1))))
    }

    func emitWeapon(_ kind: WeaponEffectKind, _ mount: EquippedWeapon, from start: BattlePoint,
                    to end: BattlePoint? = nil, radius: Double, duration: Double, id: Int? = nil,
                    mountedOrigin: Bool = false, mountPort: WeaponMountPort? = nil, link: WeaponLink? = nil,
                    altitude: Double = 0, targetAltitude: Double = 0, visualDelay: Double = 0,
                    flameEmission: WeaponFlameEmission? = nil, isThermalVent: Bool = false,
                    armingDuration: Double? = nil, focusRadius: Double = 0,
                    impactProjectileID: Int? = nil, impactAge: Double = 0, impactAxis: BattlePoint? = nil) {
        if armory.effects.count >= 128 {
            if let slot = WeaponVisualBudget.discardIndex(armory.effects, at: visualTime) {
                armory.effects.remove(at: slot)
            } else if kind.ownsTacticalCue {
                armory.effects.removeFirst()
            } else {
                return
            }
        }
        let target = end ?? start
        let heading = (impactAxis ?? (target - start)).normalized(or: facing).direction
        // Decide once at birth. A following impact must not turn into a
        // new large flash when the first impact expires or scrolls away.
        let secondary = kind == .blast && (mount.weapon == .missiles || mount.evolution == .annihilator
            || mount.evolution == .supernova)
            && armory.effects.reversed().contains { prior in
                guard prior.kind == .blast, prior.weapon == mount.weapon, !prior.secondaryBurst,
                      visualTime - prior.time >= 0, visualTime - prior.time < 0.24 else { return false }
                let x = prior.position.x - start.x, y = prior.position.y - start.y
                let reach = max(radius, prior.radius) * 0.90
                return x*x + y*y < reach*reach
            }
        armory.effects.append(WeaponEffectState(id: id ?? issueID(), weapon: mount.weapon, slot: mount.slot,
                                                evolution: mount.evolution, usesMountedOrigin: mountedOrigin, kind: kind,
                                                position: start.vector, target: target.vector, heading: heading,
                                                radius: radius, time: visualTime + visualDelay, duration: duration,
                                                mountPort: mountPort, link: link, altitude: altitude,
                                                targetAltitude: targetAltitude, flameEmission: flameEmission,
                                                isThermalVent: isThermalVent, armingDuration: armingDuration,
                                                focusRadius: focusRadius > 0 ? min(radius, focusRadius) : nil,
                                                impactProjectileID: impactProjectileID, impactAge: impactAge,
                                                secondaryBurst: secondary))
    }

    func runArmory(_ dt: Double, walked: Double, walkingDirection: BattlePoint) {
        guard let armoryLoadout else { return }
        armory.mountSignals.removeAll { visualTime - $0.startedAt >= $0.duration }
        advanceWeaponFields(dt)
        launchRocketFollowups()
        let cooldownStep = dt / outputCooldown * (overdriveRemaining > 0 ? 2 : 1)
        let jointHeading = playerOrientationForMounts
        for (index, mount) in armoryLoadout.weapons.enumerated() {
            var state = armory.weapons[mount.slot] ?? MountedWeaponRuntime(evolution: mount.evolution)
            if state.evolution != mount.evolution { state = MountedWeaponRuntime(evolution: mount.evolution) }
            if armory.weapons[mount.slot] == nil, index > 0, mount.weapon != .deflector {
                // A short stagger keeps both barrels legible. Never alter the
                // cycle length or roll extra random numbers for the second gun.
                let peers = armoryLoadout.weapons[..<index].filter { $0.weapon == mount.weapon }.count
                state.cooldown = Double(peers) * 0.095
            }
            state.cooldown -= cooldownStep
            state.reserve -= cooldownStep
            state.pulse -= cooldownStep
            state.active = max(0, state.active - dt)
            let tickedCooldown = state.cooldown
            let stats = combatStats(for: mount)
            switch mount.weapon {
            case .blaster, .beltgun, .missiles: fireBurst(mount, stats, &state)
            case .drones: updateDrones(mount, stats, &state, dt:dt)
            case .arc: dischargeArc(mount, stats, &state)
            case .flamer, .cryo:
                updateStream(mount, stats, &state)
                if stats.flag("heatDump") { updateThermalVent(mount, &state, walked: walked, direction: walkingDirection, dt: dt) }
            case .mines: placeMines(mount, stats, &state, walked: walked)
            case .gravity: deployGravity(mount, stats, &state)
            case .rail, .cannon: fireHeavy(mount, stats, &state)
            case .saw: launchBlade(mount, stats, &state)
            case .volt:
                if replaysPreviousArmory { launchTriangle(mount, stats, &state) }
                else { fireVolt(mount, stats, &state) }
            case .nanites: spreadNanites(mount, stats, &state)
            case .shock: releaseShock(mount, stats, &state)
            case .magnet: useMagnet(mount, stats, &state, walkingDirection: walkingDirection, dt: dt)
            case .grenadeLauncher: lobGrenades(mount, stats, &state)
            case .deflector: break
            }
            if mount.weapon == .beltgun {
                state.rotary.step(dt, firing: state.shots > 0 || state.pulse > 0)
            }
            state.swivel.advance(slot: mount.slot, torso: jointHeading, dt: dt)
            if state.cooldown > tickedCooldown { state.cycleDuration = max(0, state.cooldown) }
            armory.weapons[mount.slot] = state
        }
        if armory.nextInterruptionAt.count > 180 {
            armory.nextInterruptionAt = armory.nextInterruptionAt.filter { $0.value > time }
        }
        if armory.cascadeMarks.count > 18 { armory.cascadeMarks = armory.cascadeMarks.filter { $0.value > time } }
        if armory.designations.count > 16 { armory.designations = armory.designations.filter { $0.value > time } }
        if armory.triggeredSalvos.count > 8 {
            armory.triggeredSalvos = armory.triggeredSalvos.filter { $0.value.expiresAt > time }
        }
    }

    func muzzle(for mount: EquippedWeapon, direction: BattlePoint, port: Double = 0) -> BattlePoint {
        let offset: BattlePoint
        switch mount.slot {
        case .armR: offset = BattlePoint(x: 19, y: -10)
        case .armL: offset = BattlePoint(x: 19, y: 10)
        case .shR: offset = BattlePoint(x: 9, y: -12)
        case .shL: offset = BattlePoint(x: 9, y: 12)
        case .back: offset = BattlePoint(x: -8, y: 0)
        case .chest: offset = BattlePoint(x: 14, y: 0)
        }
        return position + direction * offset.x + direction.perpendicular * (offset.y + port)
    }

    func targets(from origin: BattlePoint, within range: Double, groundOnly: Bool = false,
                 excluding: Set<Int> = [], preferAir: Bool = false, includeCaches: Bool = false) -> [Int] {
        let inRange = units.indices.filter { index in
            let enemy = units[index]
            return enemy.health > 0 && enemy.phaseUntil <= time && !excluding.contains(enemy.id)
                && (includeCaches || !enemy.isFieldCache)
                && (!groundOnly || enemy.kind?.isAirborne != true) && (enemy.position - origin).length <= range + enemy.radius
        }
        return inRange.sorted {
            if preferAir {
                let firstAirborne = units[$0].kind?.isAirborne == true
                let secondAirborne = units[$1].kind?.isAirborne == true
                if firstAirborne != secondAirborne { return firstAirborne }
            }
            return (units[$0].position - origin).length < (units[$1].position - origin).length
        }
    }

    func armoryAim(at target: BattlePoint) -> BattlePoint {
        let direction = (target - position).normalized(or: facing)
        facing = direction
        return direction
    }

    @discardableResult
    func applyWeaponDamage(_ damage: Double, to index: Int, critical: Bool = true,
                           source: SerpentDamageSource = .generic) -> Int? {
        guard units[index].health > 0, units[index].phaseUntil <= time,
              let recipient = redirectSerpentDamage(at: index, source: source) else { return nil }
        let chance = (chassisBuild == nil ? 0 : 0.05) + permanentUpgrades.criticalChance + chassisAttributes[.crit]
            + chassisExtraCriticalChance(at: recipient)
        let isCritical = critical && chance > 0 && random.next() < chance
        let marked = chassisMarkedDamageMultiplier(at: recipient)
        let branchScale = chassisBuild?.parameters(for: .tacticalAI)?.number("criticalScale", default: 1) ?? 1
        let criticalScale = chassisBuild == nil ? 2 : (1.6 + chassisAttributes[.critDmg]) * branchScale
        let hit = damage * marked * (isCritical ? criticalScale : 1) * (recipient == index ? 1 : 0.6)
        // Icebreaker already applies its own frozen-target multiplier to the added hit.
        let ignoreBrittle = source == .link(.icebreak) && units[recipient].brittle && units[recipient].freezeUntil > time
        guard damageUnit(at: recipient, amount: ignoreBrittle ? hit / 1.5 : hit) else { return nil }
        captureHammerDriveHit(at: recipient)
        if isCritical { reactToChassisCritical(at: recipient, damage: hit) }
        return recipient
    }

    func applySlow(_ amount: Double, until: Double, to index: Int) {
        units[index].slow = max(time < units[index].slowUntil ? units[index].slow : 0, min(0.85, amount))
        units[index].slowUntil = max(until, units[index].slowUntil)
    }

    func shove(_ index: Int, direction: BattlePoint, force: Double, stun: Double = 0) {
        guard !units[index].isFieldCache, units[index].serpentJoint == nil else { return }
        if !units[index].isBossActor {
            let kick = direction * (force * (1 + chassisAttributes[.kb]))
            if units[index].vanguard?.absorbs(kick.length) != true {
                units[index].impulse = units[index].impulse + kick
            }
        }
        applyStatusShock(stun, to: index)
    }

    func advanceWeaponStatuses(at index: Int, dt: Double) {
        units[index].stun = max(0, units[index].stun - dt)
        if units[index].impulse.length > 1 {
            let enemy = units[index]
            units[index].position = (enemy.position + enemy.impulse * dt).contained(in: Self.halfArena - enemy.radius)
            units[index].impulse = enemy.impulse * pow(0.018, dt)
        }
        units[index].frost = max(0, units[index].frost - 12 * dt)
        guard var burn = units[index].burn else { return }
        if time >= burn.until {
            units[index].burn = nil
        } else if time + 1e-8 >= burn.nextTick {
            burn.nextTick += 0.5
            units[index].burn = burn
            applyWeaponDamage(effectiveStatusBurn(burn) * 0.5, to: index, critical: false, source: .burn)
        }
    }

    func reactToWeaponDeath(_ unit: Unit) {
        if let expiry = armory.cascadeMarks.removeValue(forKey: unit.id), expiry > time,
           let arc = armoryLoadout?.weapons.first(where: { $0.weapon == .arc && $0.stats.flag("deathCascade") })
               ?? armoryLoadout?[.arc], time >= armory.cascadeReadyAt {
            var source = unit.position
            var struck = Set<Int>()
            for hop in 0 ..< 3 {
                guard let target = targets(from: source, within: 104, groundOnly: true, excluding: struck).first,
                      !units[target].isBossPart else { break }
                let id = units[target].id
                struck.insert(id)
                armory.cascadeMarks[id] = nil
                emitWeapon(.arc, arc, from: source, to: units[target].position, radius: 3, duration: 0.24)
                applyWeaponDamage(24 * weaponPower * pow(0.68, Double(hop)), to: target, critical: false, source: .weapon(.arc))
                source = units[target].position
            }
            if !struck.isEmpty { armory.cascadeReadyAt = time + 1.6 }
        }
        if let burn = unit.burn, let mount = burn.mount, burn.deathBlast > 0 {
            explodeWeapon(mount, at: unit.position, radius: 54 * armoryArea, damage: burn.deathBlast)
        }
        if let cryo = armoryLoadout?.weapons.first(where: { $0.evolution == .zero }), unit.freezeUntil > time {
            for index in 0 ..< Int(cryo.stats.number("shards", default: 6)) {
                let direction = BattlePoint(angle: Double(index) * .pi / 3)
                fireProjectile(cryo, style: .bolt, from: unit.position, direction: direction, speed: 285,
                               damage: 8 * weaponPower, life: 0.48, radius: 2, muzzleFlash: false)
            }
        }
        if let nanites = armoryLoadout?.weapons.first(where: { $0.evolution == .goo }),
           (unit.position - position).length <= nanites.stats.number("radius") * armoryArea {
            addField(WeaponField(id: issueID(), mount: nanites, behavior: .cloud, center: unit.position,
                                 duration: 1.4 * armoryDuration, radius: nanites.stats.number("cloud") * armoryArea,
                                 damage: nanites.stats.number("dmg") * weaponPower * 0.5))
        }
    }
}

extension Battle {
    @discardableResult
    func fireProjectile(_ mount: EquippedWeapon, style: WeaponProjectileStyle, from origin: BattlePoint,
                        direction: BattlePoint, speed: Double, damage: Double, life: Double, radius: Double,
                        pierce: Int = 1, muzzleFlash: Bool = true, mountedOrigin: Bool = true,
                        mountPort: WeaponMountPort? = nil,
                        setup: (inout WeaponFlight) -> Void = { _ in }) -> Bool {
        guard speed > 0, life > 0 else { return false }
        var flight = WeaponFlight(mount: mount, style: style)
        flight.speed = speed
        flight.mountPort = mountPort
        flight.launch = mountedOrigin && muzzleFlash ? origin : nil
        setup(&flight)
        guard addShot(side: .player, from: origin, direction: direction, speed: speed, damage: damage,
                      life: life, radius: radius, pierce: pierce, armory: flight) else { return false }
        if muzzleFlash {
            emitWeapon(.shot, mount, from: origin, to: origin + direction * 26, radius: radius, duration: 0.13,
                       mountedOrigin: mountedOrigin, mountPort: flight.mountPort, link: flight.link)
            if mountedOrigin && [.blaster, .volt, .beltgun, .cannon].contains(mount.weapon) {
                animateMount(mount, action: .recoil(flight.mountPort), heading: direction.direction,
                             duration: mount.weapon == .cannon ? 0.20 : 0.115)
            }
        }
        return true
    }

    private func markRocketTargets(_ candidates: [Int], mount: EquippedWeapon, limit: Int) -> [Int] {
        var directions: [BattlePoint] = []
        var marked: [Int] = []
        for index in candidates {
            let unit = units[index]
            let direction = (unit.position - position).normalized(or: facing)
            guard !directions.contains(where: { $0.dot(direction) > cos(0.52) }) else { continue }
            directions.append(direction)
            marked.append(unit.id)
            emitWeapon(.guidance, mount, from: unit.position, radius: max(11, unit.radius + 3), duration: 0.46)
            if marked.count == limit { break }
        }
        if !marked.isEmpty { showTechnique(.radarGuidance, at: position) }
        return marked
    }

    /// A mechanically aimed shot must first acquire a bearing the visible
    /// joint can reach. Prefer threats in the same sector; remember the
    /// selected target during the very short wind-up to prevent hunting.
    func readyDirectFire(_ mount: EquippedWeapon, state: inout MountedWeaponRuntime,
                         candidates: inout [Int]) -> Bool {
        guard usesMountTracking, !replaysPreviousArmory else { return true }
        guard let nearest = candidates.first else { state.primedUntil = nil; return false }
        let side = mount.slot == .armL || mount.slot == .shL ? 1.0 : -1.0
        let heading = playerOrientationForMounts
        let gaze = BattlePoint(angle:heading + 0.10*side)
        var picked = 0
        if let prior = state.targetID, state.primedUntil != nil,
           let i = candidates.firstIndex(where:{ units[$0].id == prior }) {
            picked = i
        } else if !units[nearest].isBossActor {
            let nearestDistance=(units[nearest].position-position).length
            var best=Double.infinity
            for i in 0..<min(20,candidates.count) {
                let actor=units[candidates[i]]
                let delta=actor.position-position
                let d=delta.length
                if i>0 && d>nearestDistance*1.50+37 {break}
                let score=d + (1-gaze.dot(delta)/max(0.01,d))*43 - (i==0 ? 9 : 0)
                    - (actor.isBossActor || actor.fieldElite?.isLieutenant == true ? 14:0)
                if score<best { best=score; picked=i }
            }
        }
        if picked != 0 { candidates.swapAt(0,picked) }
        let target=units[candidates[0]]
        let direction=(target.position-position).normalized(or:facing)
        let traversing=direction.dot(BattlePoint(angle:heading))
        if traversing<0.948 {
            state.targetID=target.id
            state.aim=direction
            if state.primedUntil == nil { state.primedUntil=time+0.12 }
            state.swivel.track(direction,for:0.14)
            // A fresh lock may need the torso to come off another gun.
            // At full traversal the joint accepts a slightly wider bearing.
            if time < (state.primedUntil ?? time) || traversing<0.82 { return false }
        }
        state.primedUntil=nil
        return true
    }

    /// Small inward convergence at short range is deliberate. Do not let a
    /// target that brushed past the muzzle reverse a round through the pilot.
    func directConvergence(_ mount:EquippedWeapon, sight:BattlePoint) -> BattlePoint {
        guard usesMountTracking, !replaysPreviousArmory else {return sight}
        let base=playerOrientationForMounts
        let delta=sight.direction-base
        let limit:Double=mount.slot == .armL || mount.slot == .armR ? 0.69:0.60
        return BattlePoint(angle:base+max(-limit,min(limit,atan2(sin(delta),cos(delta)))))
    }

    private func fireBurst(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        // Avoid scanning and sorting the arena for every cooling socket each frame.
        guard state.shots == 0 ? state.cooldown <= 0 : state.pulse <= 0 else { return }
        let rockets = mount.weapon == .missiles
        let belt = mount.weapon == .beltgun
        let skyguard = mount.evolution == .skyguard
        let range = stats.number("range", default: rockets ? 520 : 560)
        var candidates = targets(from: position, within: range, preferAir: skyguard).filter {
            !skyguard || units[$0].kind?.isAirborne == true || (units[$0].position - position).length <= stats.number("groundRange")
        }
        let steering = !rockets && usesMountTracking && !replaysPreviousArmory
        if !rockets { spreadPairedFire(mount, among: &candidates) }
        if steering && (state.shots == 0 || mount.evolution == .burstBelt && state.fired.isMultiple(of:3)) {
            if !readyDirectFire(mount,state:&state,candidates:&candidates), state.shots == 0 || !candidates.isEmpty { return }
        }
        let airLock = skyguard && candidates.contains { units[$0].kind?.isAirborne == true }
        if airLock { candidates.removeAll { units[$0].kind?.isAirborne != true } }
        let focused = rockets && !airLock ? focusedRocketTarget(
            from: position, within: skyguard ? stats.number("groundRange") : 600, groundOnly: skyguard
        ) : nil
        if let preferred = focused {
            if mount.variant == "fan" || skyguard {
                candidates.insert(preferred, at: 0)
            } else if mount.evolution == .carpet {
                if candidates.isEmpty { candidates = [preferred] }
                for index in stride(from: 0, to: candidates.count, by: 2) { candidates[index] = preferred }
            } else {
                candidates.insert(contentsOf: [preferred, preferred, preferred], at: 0)
            }
        }
        if rockets && mount.variant == "fan" {
            var directions = [BattlePoint]()
            candidates = candidates.filter { index in
                let direction = (units[index].position - position).normalized()
                guard !directions.contains(where: { $0.dot(direction) > cos(0.53) }) else { return false }
                directions.append(direction)
                return true
            }
        }
        if state.shots == 0 {
            guard state.cooldown <= 0, let first = candidates.first else { return }
            state.targetID = units[first].id
            state.aim = armoryAim(at: units[first].position)
            state.shots = Int(stats.number("amount", default: stats.number("rounds", default: 1)))
            if rockets && mount.variant == "second" {
                state.shots = (state.shots + 1) / 2
                state.salvo = issueID()
            }
            if rockets {
                state.hasLaunchedMainRocket = false
                state.guidedTargets.removeAll(keepingCapacity: true)
                if enablesHybridTechniques, !airLock, focused == nil, state.shots > 0,
                   chassisBuild?.parameters(for: .radarPulse) != nil {
                    state.guidedTargets = markRocketTargets(candidates, mount: mount, limit: min(3, state.shots))
                }
            }
            state.fired = 0
            state.pulse = 0
            state.cooldown = stats.number("cd", default: 1)
            if mount.variant == "quick" { state.cooldown *= 1.18 }
            if mount.variant == "second" { state.cooldown *= 1.10 }
        }
        guard state.pulse <= 0, state.shots > 0 else { return }
        let marked = airLock || focused != nil ? [] : state.guidedTargets.compactMap { id in
            candidates.first { units[$0].id == id }
        }
        if !marked.isEmpty { candidates = marked }
        let count = mount.evolution == .annihilator ? state.shots : 1
        let interval = stats.number("interval", default: rockets ? (mount.evolution == .carpet ? 0.045 : 0.06) : 0.07)
            * (mount.variant == "quick" ? 0.5 : 1)
        for offset in 0 ..< count {
            let aimed: Int?
            if steering && mount.evolution == .annihilator {
                // Three barrels share one forward fan, not unrelated bearings.
                aimed = candidates.first
            } else if steering && mount.evolution == .burstBelt && state.fired.isMultiple(of:3) {
                aimed = candidates.first
            } else if mount.evolution == .needleline || belt && mount.evolution != .burstBelt {
                aimed = candidates.first { units[$0].id == state.targetID }
            } else if mount.evolution == .burstBelt && state.fired % 3 != 0 {
                aimed = candidates.first { units[$0].id == state.targetID }
            } else if steering && state.fired > 0 {
                let main=BattlePoint(angle:playerOrientationForMounts)
                let sector = candidates.prefix(12).filter { candidate in
                    let v=units[candidate].position-position
                    return v.dot(main) >= v.length*0.88
                }
                aimed = sector.isEmpty ? nil : sector[state.fired % sector.count]
            } else if !candidates.isEmpty {
                aimed = candidates[(state.fired + offset) % candidates.count]
            } else {
                aimed = nil
            }
            if let aimed {
                let aim = (units[aimed].position - position).normalized(or: state.aim)
                if !belt || state.fired == 0 || mount.evolution == .burstBelt && state.fired % 3 == 0 {
                    state.aim = aim
                    state.focusDistance = (units[aimed].position - position).length
                    state.targetID = units[aimed].id
                }
                facing = state.aim
            }
            let spread: Double
            if mount.evolution == .annihilator { spread = (Double(offset) - Double(count - 1) / 2) * 0.17 }
            else if belt {
                let pattern = [0.0, -0.07, 0.063, -0.042, 0.044, -0.088, 0.084, 0.026, -0.024, 0.057, -0.051]
                let precision = mount.evolution == .crossbelt && (3...8).contains(state.fired) ? 0.40 : 1
                spread = pattern[state.fired % pattern.count] * precision
            } else if rockets {
                let width = mount.variant == "fan" ? 0.25 : 0.12
                spread = (Double(state.fired % 5) - 2) * width * (marked.isEmpty ? 1 : 0.45)
            } else { spread = 0 }
            let twin = belt && (mount.level >= 7 && mount.evolution == nil || mount.evolution == .crossbelt)
            let tubes = rockets ? rocketTubeCount(for: mount) : 1
            let port: WeaponMountPort?
            if rockets {
                port = .rocket((state.fired + offset) % tubes)
            } else {
                port = twin ? .belt((state.fired + offset) % 2) : nil
            }
            let bearing = steering ? streamAxis(mount,toward:state.aim) : state.aim
            let launch = muzzle(for: mount, direction: bearing, port: twin ? (state.fired % 2 == 0 ? -3 : 3) : 0)
            // Converge offset shoulders and wrists at the point acquired by this
            // burst. Parallel shots previously missed small enemies head-on.
            let line = position + state.aim * state.focusDistance - launch
            let sight = rockets || replaysPreviousArmory || state.focusDistance == 0
                ? state.aim : line.normalized(or: state.aim)
            let axis = steering ? directConvergence(mount,sight:sight) : sight
            if !rockets, offset == 0 { state.swivel.track(axis) }
            let direction = BattlePoint(angle: axis.direction + spread)
            let damage = stats.number("dmg") * weaponPower
            let speed = stats.number("speed")
            let radius = stats.number("size", default: belt ? 2.4 : 4)
            let pierce = mount.evolution == .annihilator ? 99 : Int(stats.number("pierce", default: 1))
            let fired = fireProjectile(mount, style: rockets ? .rocket : belt ? .tracer : .bolt, from: launch, direction: direction,
                           speed: speed, damage: damage, life: stats.number("life", default: range / speed + 0.15),
                           radius: radius, pierce: pierce, mountPort: port) { flight in
                flight.targetID = aimed.map { units[$0].id }
                if rockets {
                    flight.projectedAim = ProjectileAim(risingFrom: launch, direction: direction,
                                                       toward: aimed.map { units[$0] }, speed: speed, radius: radius)
                } else if let aimed {
                    flight.projectedAim = ProjectileAim(from: launch, at: units[aimed], speed: speed, radius: radius)
                }
                flight.headingRate = stats.number("turn") * (marked.isEmpty ? 1 : 1.25)
                flight.splash = stats.number("blast") * stats.number("area", default: 1) * armoryArea
                if rockets && mount.variant == "fan" { flight.splash *= 0.78 }
                flight.splashDamage = rockets ? damage : damage * 0.55
                flight.airDamage = stats.number("airMul", default: 1)
                flight.interceptorAirLock = skyguard && aimed.map { units[$0].kind?.isAirborne == true } == true
                flight.ignitesGround = mount.evolution == .carpet
                flight.salvo = state.salvo
                flight.designation = state.shots == 1 ? stats.number("designationTime") : 0
                flight.knockback = mount.evolution == .burstBelt ? 85 : belt ? 32 : 40
            }
            if fired, case .rocket(let tube) = port {
                let reload = state.shots - offset > tubes ? interval * Double(tubes) : 0.46
                animateMount(mount, action: .reloadTube(tube), heading: direction.direction, duration: reload)
                if !state.hasLaunchedMainRocket {
                    state.hasLaunchedMainRocket = true
                    armory.recordRocketAudio(.launch, at: visualTime)
                    if skyguard, let aimed, units[aimed].kind?.isAirborne == true {
                        armory.skyguardTargetLock = SkyguardTargetLock(targetID: units[aimed].id, expiresAt: time + 0.42)
                    }
                }
            }
            if fired, mount.weapon == .blaster, let aimed {
                switch mount.evolution {
                case .annihilator where offset == 0: droneLinkVolley(target: aimed, damage: damage * 0.6)
                case .needleline where state.fired == 0: droneLinkVolley(target: aimed, damage: damage)
                case nil: droneLinkVolley(target: aimed, damage: damage)
                default: break
                }
            }
        }
        state.shots -= count
        state.fired += count
        state.pulse = interval
        if belt, !replaysPreviousArmory, mount.evolution != .burstBelt, state.shots > 0 {
            // Compress the last gaps by the same amount that the first ones
            // expand. The acceleration does not grant free damage per burst.
            let fraction = Double(state.fired - 1) / Double(max(1, state.fired + state.shots - 2))
            state.pulse *= 1.34 - 0.68 * fraction
        }
        if mount.evolution == .burstBelt && state.shots > 0 && state.fired % 3 == 0 { state.pulse = stats.number("pause") }
        if belt && state.shots == 0 {
            // Belt reload starts only when the last cartridge leaves the chamber.
            state.cooldown = stats.number("cd")
        }
    }

    private func launchRocketFollowups() {
        let due = armory.pendingRockets.filter { $0.due <= time }
        armory.pendingRockets.removeAll { $0.due <= time }
        for (index, followup) in due.enumerated() {
            let mount = armoryLoadout?.resolved(followup.mount.weapon, at: followup.mount.slot) ?? followup.mount
            let stats = combatStats(for: mount)
            guard let target = targets(from: followup.center, within: followup.radius, preferAir: mount.evolution == .skyguard).first
            else { continue }
            let direction = (units[target].position - position).normalized(or: facing)
            let source = muzzle(for: mount, direction: direction)
            let tube = index % rocketTubeCount(for: mount)
            let fired = fireProjectile(mount, style: .rocket, from: source, direction: direction,
                           speed: stats.number("speed"), damage: followup.damage, life: stats.number("life"), radius: 5,
                           mountPort: .rocket(tube)) { flight in
                flight.targetID = units[target].id
                flight.projectedAim = ProjectileAim(risingFrom: source, direction: direction, toward: units[target],
                                                   speed: stats.number("speed"), radius: 5)
                flight.headingRate = stats.number("turn")
                flight.splash = followup.blast
                flight.splashDamage = followup.damage
                flight.airDamage = stats.number("airMul", default: 1)
                flight.interceptorAirLock = mount.evolution == .skyguard && units[target].kind?.isAirborne == true
                flight.ignitesGround = mount.evolution == .carpet
                flight.strikeZone = followup.center
                flight.strikeRadius = followup.radius
            }
            if fired {
                animateMount(mount, action: .reloadTube(tube), heading: direction.direction, duration: 0.46)
                if armory.triggeredSalvos[followup.salvo]?.followupLaunchSoundPlayed == false {
                    armory.triggeredSalvos[followup.salvo]?.followupLaunchSoundPlayed = true
                    armory.recordRocketAudio(.launch, at: visualTime)
                }
            }
        }
    }

    func dronePositions(_ mount: EquippedWeapon, _ stats: WeaponStats) -> [(BattlePoint, Double)] {
        let secondary = armoryLoadout?[.drones]?.slot != mount.slot
        if mount.evolution == .wingpair {
            if usesMountTracking && !replaysPreviousArmory {
                let wing = armory.weapons[mount.slot]?.escort ?? EscortFlight(course:playerOrientationForMounts)
                return [(position+wing.offset(right:false,outer:secondary),wing.port),
                        (position+wing.offset(right:true,outer:secondary),wing.starboard)]
            }
            return [-1.0, 1.0].map { side in
                let offset = facing.perpendicular * (side * (secondary ? 56 : 38)) - facing * (secondary ? 20 : 10)
                return (position + offset, facing.direction)
            }
        }
        let count = Int(stats.number("amount", default: 2))
        return (0 ..< count).map { index in
            let second = mount.evolution == .halo && index >= count / 2
            let orbit = stats.number(second ? "orbit2" : "orbit", default: 64)
            let split = mount.evolution == .halo
            let outer = second && usesMountTracking && !replaysPreviousArmory
            let members = split ? (outer ? count-count/2 : count/2) : count
            let offset = Double(outer ? index-count/2 : index) + (secondary ? 0.5 : 0)
            let angle = time * stats.number("rot", default: 2.6) * (second ? -1 : 1)
                + offset * 2 * .pi / Double(max(1,members))
            let radius = orbit * stats.number("area", default: 1)
            return (position + BattlePoint(angle: angle) * radius, angle + (second ? -.pi / 2 : .pi / 2))
        }
    }

    func armoryOrbitals() -> [ProjectileState] {
        guard let loadout = armoryLoadout else { return [] }
        var result = [ProjectileState]()
        for mount in loadout.weapons where mount.weapon == .drones {
            let stats = combatStats(for: mount)
            let baseID = result.isEmpty ? 50 : 70
            for (index, pose) in dronePositions(mount, stats).enumerated() {
                result.append(ProjectileState(id: baseID + index, side: .player, position: pose.0.vector, heading: pose.1,
                                              radius: stats.number("size", default: 8), age: 0, isOrbital: true,
                                              isOverdriveOrbital: false, weapon: .drones, slot: mount.slot, evolution: mount.evolution,
                                              altitude: 0, style: .drone, launchOrigin: nil, chassisMechanic: nil, chassisEmitter: nil,
                                              mountPort:.escort(index)))
            }
        }
        return result
    }

    private func steerEscort(_ mount: EquippedWeapon, stats: WeaponStats, state: inout MountedWeaponRuntime, dt: Double) {
        let outer = armoryLoadout?[.drones]?.slot != mount.slot
        let course = playerOrientationForMounts
        var flight = state.escort ?? EscortFlight(course:course)
        let reach = stats.number("range")
        var sight = state.targetID.flatMap { id in
            units.first { $0.id == id && $0.health > 0 && $0.phaseUntil <= time &&
                !$0.isFieldCache && ($0.position-position).length <= reach+$0.radius }
        }
        if sight == nil && state.cooldown <= 0.31 {
            var closest = Double.infinity
            for unit in units where unit.health > 0 && unit.phaseUntil <= time && !unit.isFieldCache {
                let gap = unit.position-position
                let d2 = gap.dot(gap)
                let range = reach+unit.radius
                if d2 <= range*range && d2 < closest {
                    sight = unit
                    closest = d2
                }
            }
        }
        state.targetID = sight?.id
        let ready = flight.advance(toward:course,target:sight.map { $0.position-position },outer:outer,dt:dt)
        state.escort = flight
        guard state.cooldown <= 0, ready, let target = sight else { return }
        let speed = stats.number("speed")
        for index in 0..<2 {
            let origin = position + flight.offset(right:index == 1,outer:outer)
            let direction = (target.position-origin).normalized(or:facing)
            fireProjectile(mount,style:.bolt,from:origin,direction:direction,speed:speed,
                           damage:stats.number("dmg")*weaponPower,life:0.95,radius:4,
                           mountedOrigin:false,mountPort:.escort(index)) { shot in
                shot.launch = origin
                shot.projectedAim = ProjectileAim(from:origin,at:target,speed:speed,radius:4)
            }
        }
        state.cooldown = stats.number("cd")
    }

    private func updateDrones(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime, dt: Double) {
        if mount.evolution == .wingpair && usesMountTracking && !replaysPreviousArmory {
            steerEscort(mount,stats:stats,state:&state,dt:dt)
            return
        }
        if state.nextContactAt.count > 180 { state.nextContactAt = state.nextContactAt.filter { $0.value > time } }
        let poses = dronePositions(mount, stats)
        if mount.evolution == .wingpair {
            if state.cooldown <= 0, let target = targets(from: position, within: stats.number("range")).first {
                for (origin, _) in poses {
                    let direction = (units[target].position - origin).normalized(or: facing)
                    fireProjectile(mount, style: .bolt, from: origin, direction: direction, speed: stats.number("speed"),
                                   damage: stats.number("dmg") * weaponPower, life: 0.95, radius: 4, mountedOrigin: false)
                }
                state.cooldown = stats.number("cd")
            }
            return
        }
        let damage = stats.number("dmg") * weaponPower
        for index in units.indices where units[index].health > 0 {
            let id = units[index].id
            let target = units[index]
            guard state.nextContactAt[id, default: 0] <= time,
                  poses.contains(where: { ($0.0 - target.position).length <= stats.number("size") + target.radius })
            else { continue }
            state.nextContactAt[id] = time + stats.number("icd") * outputCooldown
            applyWeaponDamage(damage, to: index, source: .weapon(mount.weapon))
            shove(index, direction: (units[index].position - position).normalized(), force: stats.number("kb"))
            let direction = (target.position - position).normalized(or: facing)
            emitWeapon(.impact, mount, from: target.position, to: target.position + direction * 12,
                       radius: stats.number("size"), duration: 0.18,
                       altitude: target.radius * 0.5 * WeaponProjectileStyle.rocketHeightProjection)
        }
        if mount.evolution == .halo && state.cooldown <= 0 {
            for (port,pose) in poses.enumerated() {
                let origin = pose.0
                guard let target = targets(from: origin, within: 140).first else { continue }
                emitWeapon(.beam, mount, from: origin, to: units[target].position, radius: 1.6, duration: 0.15,
                           mountPort:.escort(port),targetAltitude:units[target].impactHeight)
                applyWeaponDamage(stats.number("laser") * weaponPower, to: target, source: .weapon(mount.weapon))
            }
            state.cooldown = stats.number("lcd")
        }
    }

    private func dischargeArc(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        let storm = mount.evolution == .stormdome
        if storm && state.reserve <= 0, !targets(from: position, within: 340).isEmpty {
            explodeWeapon(mount, at: position, radius: 270 * armoryArea, damage: stats.number("big") * weaponPower,
                          stun: 0.38)
            state.reserve = stats.number("bigCd")
        }
        guard state.cooldown <= 0 else { return }
        let breaker = mount.evolution == .circuitbreaker
        var roots = targets(from: position, within: stats.number("reach", default: 490), groundOnly: breaker)
        guard !roots.isEmpty else { return }
        spreadPairedFire(mount, among: &roots)
        let amount = Int(stats.number("amount", default: breaker ? 2 : 1))
        let limit = breaker ? 1 : Int(stats.number("chains", default: 1))
        let damage = stats.number("dmg") * weaponPower
        var struck = Set<Int>()
        for first in roots.prefix(amount) {
            guard units[first].health > 0 else { continue }
            let direction = armoryAim(at: units[first].position)
            var origin = storm ? units[first].position + BattlePoint(x: -22, y: 65) : muzzle(for: mount, direction: direction)
            var originHeight = 0.0
            var selected: Int? = first
            for hop in 0 ..< limit {
                guard let index = selected else { break }
                let unit = units[index]
                struck.insert(unit.id)
                let contactHeight = unit.radius * 0.5 * WeaponProjectileStyle.rocketHeightProjection
                emitWeapon(.arc, mount, from: origin, to: unit.position, radius: breaker ? 4 : 2.5, duration: 0.21,
                           mountedOrigin: !storm && hop == 0, altitude: originHeight, targetAltitude: contactHeight,
                           visualDelay: Double(hop) * 0.022)
                if stats.flag("deathCascade"), !unit.isBossPart, unit.kind?.isAirborne != true {
                    armory.cascadeMarks[unit.id] = time + 2.3
                }
                if let hit = applyWeaponDamage(damage, to: index, source: .weapon(mount.weapon)) {
                    let id = units[hit].id
                    if breaker, time >= armory.nextInterruptionAt[id, default: 0] {
                        applyStatusShock(stats.number("stun"), to: hit)
                        armory.nextInterruptionAt[id] = time + stats.number("recovery")
                    } else if storm || !breaker && random.next() < stats.number("stun") {
                        applyStatusShock(0.30, to: hit)
                    }
                }
                origin = unit.position
                originHeight = contactHeight
                selected = targets(from: origin, within: stats.number("range"), excluding: struck).first
            }
        }
        state.cooldown = stats.number("cd")
    }
}

extension Battle {
    func enemiesAlong(from source: BattlePoint, direction: BattlePoint, length: Double, width: Double) -> [Int] {
        let end = source + direction * length
        return units.indices.filter {
            let unit = units[$0]
            return unit.health > 0 && unit.phaseUntil <= time
                && impactFraction(from: source, to: end, target: unit.position, radius: width / 2 + unit.radius) != nil
        }
    }

    /// The cutter follows the torso, even while the legs backpedal. With
    /// four cutters the hands keep the central corridor and the shoulders
    /// cover its flanks. Pulses deal damage at the same bearings as the art.
    private func cutterAxis(_ mount: EquippedWeapon) -> BattlePoint {
        if replaysPreviousArmory { return facing }
        var heading = playerOrientationForMounts
        switch mount.slot {
        case .shL where armoryLoadout?[.armL]?.evolution == .forgejet: heading += 0.145
        case .shR where armoryLoadout?[.armR]?.evolution == .forgejet: heading -= 0.145
        default: break
        }
        return BattlePoint(angle: heading)
    }

    /// The left and right damage clocks intentionally tick at different
    /// instants. Keep continuous light attached between hits, including the
    /// last fraction of a pulse while the nozzle closes. Only geometry moves.
    private func carryCutter(_ mount: EquippedWeapon, axis: BattlePoint, range: Double) {
        let start = muzzle(for: mount, direction: axis)
        let end = start + axis * range
        for i in armory.effects.indices.reversed() {
            let beam = armory.effects[i]
            guard beam.slot == mount.slot, beam.kind == .beam, beam.evolution == .forgejet,
                  !beam.isThermalVent, beam.usesMountedOrigin else { continue }
            armory.effects[i].position = start.vector
            armory.effects[i].target = end.vector
            armory.effects[i].heading = axis.direction
        }
    }

    // A continuous flame or cryo stream follows one target through a volley. With many
    // equally near enemies, favour a smooth sweep in the current firing
    // sector. A close threat can still pull the turret around.
    private func focusStream(_ mount: EquippedWeapon, _ state: inout MountedWeaponRuntime, _ candidates: [Int]) {
        let bias = (mount.slot == .armL || mount.slot == .shL) ? 0.21 : -0.21
        let gaze = BattlePoint(angle: playerOrientationForMounts + bias)
        var best = Double.infinity
        var target: Int?
        for i in candidates.prefix(24) {
            let enemy = units[i]
            let delta = enemy.position-position
            let length = delta.length
            let alignment = gaze.dot(delta) / max(0.01,length)
            let hold = enemy.id == state.targetID ? 19.0 : 0
            let score = length + (1-alignment) * 34 - hold - (enemy.isBossActor ? 12 : 0)
            if score < best { best = score; target = i }
        }
        if let target {
            state.targetID = units[target].id
            state.aim = (units[target].position-position).normalized(or:state.aim)
        } else {
            state.targetID = nil
            state.primedUntil = nil
        }
    }

    private func streamAxis(_ mount: EquippedWeapon, toward aim: BattlePoint) -> BattlePoint {
        let axis = playerOrientationForMounts
        let delta = aim.direction - axis
        let side = mount.slot == .armL || mount.slot == .shL ? 1.0 : -1.0
        let wrist = mount.slot == .armL || mount.slot == .armR
        let travel = side * atan2(sin(delta),cos(delta))
        // Same travel stops as MountSwivel, including the wrist's toe-out.
        let turn = wrist ? max(-0.19,min(0.45,travel)) : max(-0.19,min(0.31,travel))
        return BattlePoint(angle: axis + side * turn)
    }

    /// Inner and outer edges of a paired lens cover different enemies.
    /// Solve from the actual offset of the wrist instead of aiming two
    /// parallel rays from displaced muzzles at the pilot's centreline.
    private func rayAxis(_ mount: EquippedWeapon, beam: Int, port: Double, aim: BattlePoint,
                         candidates: [Int], primary: Int?) -> BattlePoint {
        let sight = beam == 0 ? aim : BattlePoint(angle: aim.direction + 0.24)
        let side = (muzzle(for: mount, direction: sight, port: port) - position).dot(sight.perpendicular)
        func aligned(_ i: Int) -> BattlePoint {
            let gap = units[i].position - position
            let correction = asin(max(-0.88, min(0.88, side / max(1, gap.length))))
            return streamAxis(mount, toward: BattlePoint(angle: gap.direction - correction))
        }
        let front = streamAxis(mount, toward: sight)
        if beam == 0, let first = candidates.first(where: { units[$0].id == primary }) {
            return aligned(first)
        }
        // A second lens can yaw on its own joint. It never turns an
        // entire fork back through the pilot to follow the nearest enemy.
        guard beam > 0 else { return front }
        let axis = streamAxis(mount, toward: aim)
        var best = Double.infinity
        let outer = mount.slot == .armR || mount.slot == .shR ? -1.0 : 1.0
        var selected = axis.direction + outer * 0.26
        for i in candidates.prefix(24) where units[i].id != primary {
            let gap = units[i].position - position
            let arc = gap.direction - axis.direction
            let delta = atan2(sin(arc), cos(arc))
            guard abs(delta) < 0.69, abs(delta) > 0.10 else { continue }
            let score = gap.length + abs(delta-outer*0.26)*34
            if score < best {
                selected = axis.direction + max(-0.57, min(0.57, delta - asin(max(-0.8,min(0.8,side / max(1,gap.length))))))
                best = score
            }
        }
        return BattlePoint(angle: selected)
    }

    /// The six to nine frames between damage pulses still belong to the
    /// active turret. Follow the last optical axis until the joint reaches
    /// its physical stop, then carry both lenses with the chassis. This is
    /// purely kinematic, without another target query, ID or damage roll.
    private func carryIce(_ mount: EquippedWeapon, _ state: inout MountedWeaponRuntime, range: Double) {
        guard let latch = state.rayLatch else { return }
        guard latch.until > visualTime else { state.rayLatch = nil; return }
        let axis = streamAxis(mount, toward: BattlePoint(angle:latch.angle))
        let shift = axis.direction - latch.angle
        state.swivel.track(axis, for: 0.12)
        for i in armory.effects.indices.reversed() {
            let beam = armory.effects[i]
            guard beam.slot == mount.slot, beam.weapon == .cryo, beam.kind == .beam,
                  beam.time == latch.time else { continue }
            let direction = beam.usesMountedOrigin ? axis : BattlePoint(angle:latch.fork + shift)
            let port = latch.split ? (beam.usesMountedOrigin ? -3.0 : 4.0) : 0.0
            let start = muzzle(for: mount, direction: direction, port: port)
            armory.effects[i].position = start.vector
            armory.effects[i].target = (start + direction * range).vector
            armory.effects[i].heading = direction.direction
            if let point = beam.frostContact {
                let delta = BattlePoint(x:point.x-start.x,y:point.y-start.y)
                // Never drag the old impact across an empty patch of ground.
                if abs(delta.dot(direction.perpendicular)) > beam.radius + 6 ||
                    delta.dot(direction) < 0 || delta.dot(direction) > range + 8 {
                    armory.effects[i].frostContact = nil
                }
            }
            if beam.usesMountedOrigin { break }
        }
    }

    /// Evaluate contact continuously. Each target keeps the same damage
    /// cooldown as a regular stream, including when two lobes meet at the hub.
    private func advanceSupernova(_ mount: EquippedWeapon, _ stats: WeaponStats,
                                  _ state: inout MountedWeaponRuntime, range: Double,
                                  duration: Double, tick: Double) {
        let count = max(1,Int(stats.number("amount",default:3)))
        let spin = stats.number("spin")
        let amount = stats.number("rate",default:60)
        let peers = MountSlot.allCases.filter { armoryLoadout?[$0]?.evolution == .supernova }
        let total = count * max(1,peers.count)
        let port = peers.firstIndex(of:mount.slot) ?? 0
        let phase = time*spin + Double(port)*2*Double.pi/Double(total)
        let axis = BattlePoint(angle:playerOrientationForMounts)
        let hub = muzzle(for:mount,direction:axis)
        if state.active <= 0 {
            guard state.cooldown <= 0 else { return }
            if !units.contains(where: {
                $0.health > 0 && $0.phaseUntil <= time && !$0.isFieldCache
                    && ($0.position-hub).length <= range+$0.radius+18
            }) {
                state.solarIgnition = nil
                return
            }
            if state.solarIgnition == nil { state.solarIgnition = time }
            state.active = duration
            state.cooldown = 0
            state.pulse = 0
            animateMount(mount,action:.spin(spin),heading:axis.direction,duration:duration)
        }
        let area = stats.number("area",default:1)*armoryArea
        if state.pulse <= 0 {
            state.pulse = tick
            for index in 0..<count {
                let bearing = BattlePoint(angle:phase+Double(index)*2*Double.pi/Double(count))
                let nozzle = WeaponFlameEmission(interval:min(tick,state.active), rate:amount/Double(count),
                                                cone:stats.number("cone"), area:area, lifetime:0.525,
                                                angularVelocity:spin, emissionDelay:Double(index)/amount)
                emitWeapon(.beam,mount,from:hub,to:hub+bearing*range,radius:range*stats.number("cone")*0.2*armoryArea,
                           duration:nozzle.interval+nozzle.lifetime,mountedOrigin:index == 0,
                           mountPort:.nova(index),flameEmission:nozzle)
            }
        }
        let age = time - (state.solarIgnition ?? time)
        let sweep = SupernovaSweep(count:count,radius:range,spin:spin,heading:phase,age:age,flameRate:amount,
                                   beamScale:area*sqrt(3/Double(max(3,total))))
        if state.nextContactAt.count > 180 { state.nextContactAt = state.nextContactAt.filter { $0.value > time } }
        for index in units.indices {
            let unit = units[index]
            guard unit.health > 0, unit.phaseUntil <= time, !unit.isFieldCache,
                  state.nextContactAt[unit.id,default:0] <= time,
                  sweep.contains(unit.position-hub,clearance:unit.radius),
                  let hit = applyWeaponDamage(stats.number("dmg")*weaponPower,to:index,source:.weapon(.flamer))
            else { continue }
            state.nextContactAt[unit.id] = time+tick
            applyBurn(stats.number("burn")*weaponPower, mount:mount, to:hit,
                      deathBlast:stats.number("burst")*weaponPower)
        }
    }

    private func updateStream(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        let flame = mount.weapon == .flamer
        let forge = mount.evolution == .forgejet
        let nova = mount.evolution == .supernova
        let range = stats.number("range") * (flame && !forge ? 133 : 1)
        let duration = stats.number("dur", default: 1) * armoryDuration
        if nova && usesMountTracking && !replaysPreviousArmory {
            advanceSupernova(mount,stats,&state,range:range,duration:duration,tick:stats.number("tick",default:0.18))
            return
        }
        let cutter = forge ? cutterAxis(mount) : facing
        if forge && !replaysPreviousArmory {
            if state.active > 0 { state.swivel.track(cutter, for: 0.12) }
            carryCutter(mount, axis: cutter, range: range)
        }
        guard state.active <= 0 ? state.cooldown <= 0 : state.pulse <= 0 else {
            if mount.weapon == .cryo && usesMountTracking && !replaysPreviousArmory {
                carryIce(mount, &state, range: range)
            }
            return
        }
        var candidates = targets(from: position, within: range + 18)
        let guided = flame && !nova && !forge && usesMountTracking && !replaysPreviousArmory
        let ice = !flame && usesMountTracking && !replaysPreviousArmory
        if guided || ice {
            focusStream(mount, &state, candidates)
            if state.active <= 0, state.targetID != nil {
                if state.primedUntil == nil { state.primedUntil = time + 0.135 }
                if state.aim.dot(BattlePoint(angle:playerOrientationForMounts)) < 0.92,
                   time < (state.primedUntil ?? time) { return }
                state.primedUntil = nil
            }
        } else if !nova && !forge { spreadPairedFire(mount, among: &candidates) }
        if state.active <= 0 {
            guard state.cooldown <= 0, let target = candidates.first else { return }
            state.active = duration
            state.cooldown = nova ? 0 : duration + stats.number("cd")
            state.frozen.removeAll(keepingCapacity: true)
            if guided || ice { facing = state.aim }
            else { state.aim = armoryAim(at: units[target].position) }
            state.pulse = 0
            if flame {
                animateMount(mount, action: nova ? .spin(stats.number("spin")) : .ignite,
                             heading: state.aim.direction, duration: duration)
            }
        }
        let tick = stats.number("tick", default: flame ? 0.18 : 0.14)
        guard state.pulse <= 0 else { return }
        state.pulse = tick
        let flameRate = stats.number("rate", default: 38)
        let age = duration - state.active
        let count = mount.evolution == .cryofork || mount.evolution == .zero && (0.90 ... 1.75).contains(age)
            ? 2 : Int(stats.number("amount", default: 1))
        // Extra charges widen one fan. Only an unlocked rear nozzle may
        // shoot backwards. Keep the same damage per target on overlapping
        // sectors, independently for each physical weapon on the frame.
        let hasReturn = guided && count > 1 && mount.stage == 3 && mount.stats.number("amount") >= 2
        let forwardCount = guided ? count - (hasReturn ? 1 : 0) : 1
        let fanStep = min(0.39,stats.number("cone") * 0.53)
        var touched = Set<Int>()
        for beam in 0 ..< count {
            let rear = hasReturn && beam == count-1
            let side = guided || count == 1 ? 0 : Double(beam * 7 - 3)
            let direction: BattlePoint
            if nova {
                direction = BattlePoint(angle: time * stats.number("spin") + Double(beam) * 2 * .pi / Double(count))
            } else if flame {
                if !guided, !forge, let target = candidates.first {
                    state.aim = (units[target].position - position).normalized(or: state.aim)
                }
                let aim = forge ? cutter : guided ? streamAxis(mount, toward: state.aim) : state.aim
                if guided && !rear {
                    let offset = Double(beam) - Double(forwardCount-1) * 0.5
                    direction = BattlePoint(angle:aim.direction + offset * fanStep)
                } else { direction = beam == 0 ? aim : aim * -1 }
            } else if ice {
                direction = rayAxis(mount, beam: beam, port: side, aim: state.aim,
                                    candidates: candidates, primary: state.targetID)
            } else if let target = candidates.dropFirst(beam).first {
                direction = (units[target].position - position).normalized(or: state.aim)
                if beam == 0 { state.aim = direction }
            } else {
                direction = BattlePoint(angle: state.aim.direction + Double(beam) * 0.22)
            }
            if !nova && beam == 0 {
                state.swivel.track(guided ? streamAxis(mount,toward:state.aim) : direction, for:tick+0.1)
            }
            let start = muzzle(for: mount, direction: direction, port: side)
            let width = stats.number("width", default: range * stats.number("cone") * 0.4) * armoryArea
            let emission: WeaponFlameEmission? = flame && !forge
                ? WeaponFlameEmission(interval: min(tick, state.active), rate: nova ? flameRate / Double(count) :
                                        flameRate / (rear ? 1 : sqrt(Double(forwardCount))),
                                      cone: stats.number("cone"), area: stats.number("area", default: 1) * armoryArea
                                        * (rear ? 0.86 : pow(Double(forwardCount),-0.24)),
                                      lifetime: 0.42 * stats.number("range", default: 1),
                                      angularVelocity: nova ? stats.number("spin") : 0,
                                      emissionDelay: nova ? Double(beam) / flameRate : 0, lane: beam) : nil
            let port: WeaponMountPort? = nova ? .nova(beam) : guided ? .flame(rear:rear)
                : ice && beam > 0 ? .cryoAux(fork:mount.evolution == .cryofork) : nil
            if ice {
                if beam == 0 {
                    state.rayLatch = (visualTime, visualTime + tick * 1.35, direction.direction, direction.direction, count > 1)
                } else { state.rayLatch?.fork = direction.direction }
            }
            let pulseID = ice ? issueID() : nil
            emitWeapon(.beam, mount, from: start, to: start + direction * range, radius: width / 2,
                       duration: emission.map { $0.interval + $0.lifetime } ?? tick * 1.35,
                       id:pulseID, mountedOrigin: beam == 0, mountPort: port, flameEmission: emission)
            let hits: [Int]
            if flame && !forge {
                let half = stats.number("cone") / 2
                hits = candidates.filter { index in
                    let unit = units[index]
                    let gap = unit.position - start
                    let along = gap.dot(direction)
                    let halfWidth = 6 + max(0, along) * tan(half) + unit.radius
                    return along >= -unit.radius && along <= range + unit.radius
                        && abs(gap.dot(direction.perpendicular)) <= halfWidth
                }
            } else {
                hits = enemiesAlong(from: start, direction: direction, length: range, width: width)
            }
            var nearestFrost: (distance:Double, point:BattlePoint)?
            for index in hits {
                if (!flame || (guided && forwardCount > 1)) && !touched.insert(units[index].id).inserted { continue }
                guard let hit = applyWeaponDamage(stats.number("dmg") * weaponPower, to: index,
                                                  source: .weapon(mount.weapon)) else { continue }
                if flame {
                    applyBurn(stats.number("burn") * weaponPower, mount: mount, to: hit,
                              deathBlast: stats.number("burst") * weaponPower)
                } else {
                    let id = units[hit].id
                    if ice {
                        let spot = units[hit].position
                        let along = (spot - start).dot(direction)
                        if along >= 0, along < (nearestFrost?.distance ?? .infinity) {
                            nearestFrost = (along,spot)
                        }
                    }
                    if units[hit].freezeUntil > time { state.frozen.insert(id) }
                    if applyStatusChill(stats.number("slow"), frost: stats.number("frost"),
                                        freezeDuration: stats.number("freeze") * armoryDuration, to: hit,
                                        movementDuration: 0.52, permitsFrost: !state.frozen.contains(id)) {
                        state.frozen.insert(id)
                        emitWeapon(.impact, mount, from: units[hit].position, radius: 11, duration: 0.3)
                    }
                }
            }
            if let pulseID, let nearestFrost,
               let index = armory.effects.lastIndex(where: { $0.id == pulseID }) {
                armory.effects[index].frostContact = nearestFrost.point.vector
            }
        }
    }

    private func updateThermalVent(_ mount: EquippedWeapon, _ state: inout MountedWeaponRuntime,
                                   walked: Double, direction: BattlePoint, dt: Double) {
        if walked > 0.01 {
            state.walked = min(245, state.walked + walked)
            state.stationary = 0
            state.aim = direction
            return
        }
        state.stationary += dt
        guard state.walked >= 245, state.stationary >= 0.2, dashRemaining <= 0 else { return }
        let rear = state.aim * -1
        let range = 121 * sqrt(armoryArea)
        let source = muzzle(for: mount, direction: rear)
        let affected = targets(from: source, within: range).filter {
            (units[$0].position - source).normalized(or: rear).dot(rear) >= cos(0.50)
        }
        guard !affected.isEmpty else { return }
        state.walked = 0
        emitWeapon(.beam, mount, from: source, to: source + rear * range, radius: 24, duration: 0.42,
                   mountedOrigin: true, isThermalVent: true)
        for target in affected.prefix(5) {
            guard let hit = applyWeaponDamage(47 * weaponPower, to: target, critical: false,
                                              source: .weapon(mount.weapon)) else { continue }
            applyBurn(7 * weaponPower, mount: mount, to: hit)
            shove(target, direction: rear, force: 133)
        }
    }

    private func placeMines(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime, walked: Double) {
        if mount.evolution == .trailmine {
            state.walked += walked
            guard state.walked >= stats.number("distance") else { return }
            state.walked -= stats.number("distance")
        } else {
            guard state.cooldown <= 0 else { return }
            state.cooldown = stats.number("cd")
        }
        let count = Int(stats.number("amount", default: 1))
        let limit = Int(stats.number("max", default: 8))
        let paired = armoryLoadout?.singleMount(of: .mines) == nil
        let lane = paired ? (mount.slot == .back ? -1.0 : 1.0) : 0
        // Front and rear cassettes lay two staggered tracks. Each owns its
        // capacity, including when a rare one carries a larger magazine.
        let center = position - facing * (26 - lane * 8)
        func belongsToCassette(_ field: WeaponField) -> Bool {
            field.behavior == .mine && field.mount.weapon == .mines && field.mount.slot == mount.slot
        }
        var remaining = armory.fields.reduce(0) { $0 + (belongsToCassette($1) ? 1 : 0) }
        for index in 0 ..< count {
            let side = (Double(index) - Double(count - 1) / 2) * 21
            let source = center + facing.perpendicular * (side + lane * 10)
            while remaining >= limit, let oldest = armory.fields.firstIndex(where: belongsToCassette) {
                let expired = armory.fields.remove(at: oldest)
                armory.effects.removeAll { $0.id == expired.id }
                remaining -= 1
            }
            addField(WeaponField(id: issueID(), mount: mount, behavior: .mine,
                                 center: source.contained(in: Self.halfArena - 8),
                                 duration: stats.number("life") * armoryDuration,
                                 radius: stats.number("blast") * stats.number("area", default: 1) * armoryArea,
                                 damage: stats.number("dmg") * weaponPower, delay: stats.number("arm"),
                                 trigger: stats.number("trig"), stun: stats.number("stun"),
                                 submunitions: Int(stats.number("bomblets"))))
            remaining += 1
            emitWeapon(.shot, mount, from: muzzle(for: mount, direction: facing), to: source, radius: 4, duration: 0.20,
                       mountedOrigin: true)
        }
    }

    private func deployGravity(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        guard state.cooldown <= 0 else { return }
        let horizon = mount.evolution == .horizon
        var candidates = targets(from: position, within: stats.number("range", default: 295), groundOnly: mount.evolution == .anchorwell)
        guard let nearest = candidates.first else { return }
        let duration = stats.number(horizon ? "cycle" : "dur") * armoryDuration
        let radius = stats.number("radius") * stats.number("area", default: 1) * armoryArea
        // Keep the focus on a lone target or a boss. When several groups
        // are in range, prefer a centre outside the other emitter's core.
        if candidates.count > 1, !units[nearest].isBossActor, armoryLoadout?.singleMount(of: .gravity) == nil {
            let active = armory.fields.filter {
                $0.mount.weapon == .gravity && $0.mount.slot != mount.slot && ($0.behavior == .gravity || $0.behavior == .horizon)
            }
            if !active.isEmpty {
                func covered(_ index: Int) -> Bool {
                    active.contains { (units[index].position - $0.center).length < min($0.radius, radius) * 0.72 }
                }
                candidates = candidates.filter { !covered($0) } + candidates.filter(covered)
            }
        }
        for index in candidates.prefix(Int(stats.number("amount", default: 1))) {
            let center = units[index].position
            let direction = armoryAim(at: center)
            addField(WeaponField(id: issueID(), mount: mount, behavior: horizon ? .horizon : .gravity,
                                 center: center, duration: duration, radius: radius,
                                 damage: stats.number("dmg") * weaponPower, pull: stats.number("pull"),
                                 execute: stats.number("exec"), blast: stats.number(horizon ? "burst" : "collapse") * weaponPower,
                                 interval: stats.number("tick", default: 0.25)))
            emitWeapon(.shot, mount, from: muzzle(for: mount, direction: direction), to: center, radius: 6, duration: 0.23,
                       mountedOrigin: true)
        }
        state.cooldown = horizon ? duration : stats.number("cd")
    }
}

extension Battle {
    func addField(_ field: WeaponField, launchOrigin: BattlePoint? = nil) {
        guard armory.fields.count < 90 else { return }
        armory.fields.append(field)
        let radius = field.behavior == .mine ? field.trigger : field.radius
        let kind: WeaponEffectKind = field.behavior == .timedBlast ? .warning : .zone
        if !field.carried && field.behavior != .horizon && field.behavior != .faultlineLink {
            let delay = field.behavior == .shock ? field.delay : 0
            emitWeapon(kind, field.mount, from: launchOrigin ?? field.center, to: field.center,
                       radius: radius, duration: field.duration - delay, id: field.id, link: field.link, visualDelay: delay,
                       armingDuration: field.behavior == .mine ? field.delay : nil)
        }
    }

    private func advanceWeaponFields(_ dt: Double) {
        refreshWeaponLinks()
        let before = armory.fields
        let detonated = shockLinkedMines(in: before, dt: dt)
        armory.fields.removeAll(keepingCapacity: true)
        for var field in before {
            field.age += dt
            if field.carried { field.center = position + field.offset }
            if field.behavior == .horizon {
                if let target = targets(from: field.center, within: field.radius * 1.65).first {
                    field.center = field.center + (units[target].position - field.center).normalized() * (51 * dt)
                }
                if field.age >= field.nextTick {
                    emitWeapon(.zone, field.mount, from: field.center, radius: field.radius, duration: field.interval)
                }
            }
            if field.age >= field.duration, field.behavior != .shock,
               field.behavior != .faultlineLink, !detonated.contains(field.id) {
                armory.effects.removeAll { $0.id == field.id }
                if field.behavior == .timedBlast || field.blast > 0 {
                    explodeWeapon(field.mount, at: field.center, radius: field.radius,
                                  damage: field.behavior == .timedBlast ? field.damage : field.blast, stun: field.stun)
                }
                continue
            }
            switch field.behavior {
            case .mine:
                let linked = detonated.contains(field.id)
                if linked || field.age >= field.delay && !targets(from: field.center, within: field.trigger, groundOnly: true).isEmpty {
                    armory.effects.removeAll { $0.id == field.id }
                    let bonus = linked ? 1 + 0.5 * linkStrength(.detonator) : 1
                    explodeWeapon(field.mount, at: field.center, radius: field.radius * bonus, damage: field.damage * bonus,
                                  stun: linked && field.stun == 0 ? 0.3 : field.stun, groundOnly: true,
                                  link: linked ? .detonator : nil)
                    for index in 0 ..< field.submunitions {
                        let angle = Double(index) * 2 * .pi / Double(field.submunitions)
                        let center = field.center + BattlePoint(angle: angle) * (field.radius * 0.83)
                        addField(WeaponField(id: issueID(), mount: field.mount, behavior: .timedBlast, center: center,
                                             duration: 0.28 + Double(index) * 0.04, radius: field.radius * 0.50,
                                             damage: field.damage * 0.48), launchOrigin: field.center)
                    }
                    continue
                }
            case .timedBlast:
                break
            case .faultlineLink:
                // Old recordings use the lane only to relay the mine link.
                if field.damage > 0 { advancePressureLane(&field, step: dt) }
                if field.age >= field.duration { continue }
            case .gravity, .horizon, .cloud:
                let candidates = targets(from: field.center, within: field.radius,
                                         groundOnly: field.mount.evolution == .anchorwell)
                for index in candidates {
                    if !units[index].isBossPart && field.pull > 0 {
                        let gap = field.center - units[index].position
                        units[index].position = units[index].position + gap.normalized() * min(gap.length, field.pull * dt)
                    }
                    if field.age >= field.nextTick {
                        let unit = units[index]
                        if field.execute > 0 && !unit.isBossPart && unit.healthFraction <= field.execute {
                            executeWeaponTarget(at: index)
                        } else {
                            let source = field.link.map(SerpentDamageSource.link) ?? .weapon(field.mount.weapon)
                            if let hit = applyWeaponDamage(field.damage, to: index, source: source), field.link == .meteor {
                                applyMeteorPool(at: hit, mount: field.mount)
                            }
                        }
                    }
                }
                if field.age >= field.nextTick { field.nextTick += field.interval }
            case .shock:
                guard field.age >= field.delay else { armory.fields.append(field); continue }
                let span = max(0.01, field.duration - field.delay)
                let radius = shockRadius(field, age: field.age)
                let inner = usesMountTracking && !replaysPreviousArmory
                    ? max(0, shockRadius(field, age: field.age - dt) - 12)
                    : max(0, radius - max(14, field.radius * dt / span + 4))
                for index in targets(from: field.center, within: radius, groundOnly: true) {
                    let unit = units[index]
                    guard !field.hit.contains(unit.id), (unit.position - field.center).length + unit.radius >= inner else { continue }
                    field.hit.insert(unit.id)
                    if let hit = applyWeaponDamage(field.damage, to: index, source: .weapon(field.mount.weapon)) {
                        shove(hit, direction: (unit.position - field.center).normalized(), force: field.knockback, stun: field.stun)
                    }
                    emitWeapon(.impact, field.mount, from: unit.position, radius: unit.radius * 0.65, duration: 0.15)
                }
                if field.age >= field.duration { continue }
            }
            armory.fields.append(field)
        }
    }

    func explodeWeapon(_ mount: EquippedWeapon, at point: BattlePoint, radius: Double, damage: Double,
                       stun: Double = 0, groundOnly: Bool = false, excluding: Set<Int> = [],
                       focus: Double = 0, outerDamage: Double = 1, centerPush: Double = 0, link: WeaponLink? = nil,
                       rocketImpact: RocketAudioPulse.Cue? = nil, impactAxis: BattlePoint? = nil) {
        guard radius > 0, damage > 0 else { return }
        emitWeapon(.blast, mount, from: point, radius: radius, duration: mount.weapon == .missiles ? 0.54 : 0.32,
                   link: link, focusRadius: focus, impactAxis: impactAxis)
        if let rocketImpact { armory.recordRocketAudio(rocketImpact, at: visualTime) }
        for index in targets(from: point, within: radius, groundOnly: groundOnly, excluding: excluding, includeCaches: true) {
            let gap = units[index].position - point
            let scale = focus > 0 && gap.length > focus ? outerDamage : 1
            let bonus = mount.weapon == .grenadeLauncher ? techniqueMultiplier(.grenadeInterrupt, for: units[index]) : 1
            guard let hit = applyWeaponDamage(damage * scale * bonus, to: index,
                                              source: link.map(SerpentDamageSource.link) ?? .weapon(mount.weapon)) else { continue }
            if bonus > 1 { showTechnique(.grenadeInterrupt, at: units[hit].position) }
            let impulse = radius * 2 + (gap.length <= radius / 2 ? centerPush : 0)
            shove(hit, direction: gap.normalized(), force: impulse, stun: stun)
        }
    }

    private func spreadNanites(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        guard state.cooldown <= 0 else { return }
        let radius = NaniteSwarm(stats: stats, area: armoryArea, evolution: mount.evolution).radius
        state.cooldown = stats.number("tick")
        let candidates = targets(from: position, within: radius)
        // Keep the hit event and ID sequence for replay, but mark it as a
        // mounted pulse so it does not spawn another stationary particle field.
        emitWeapon(.zone, mount, from: position, radius: radius,
                   duration: stats.number("tick") * outputCooldown + 0.03, mountedOrigin: true)
        let isRepairSwarm = mount.evolution == .repairSwarm
        let repairOrigin = isRepairSwarm ? muzzle(for: mount, direction: facing) : position
        var repaired = 0
        var restoring = false
        for index in candidates {
            guard let hit = applyWeaponDamage(stats.number("dmg") * weaponPower, to: index,
                                              source: .weapon(mount.weapon)) else { continue }
            applyCorrosion(stats.number("corrode"), to: hit)
            if isRepairSwarm && !units[index].isBossPart && repaired < 3 {
                repaired += 1
                let beforeRepair = health
                health = min(maxHealth, health + stats.number("repair"))
                if health > beforeRepair {
                    restoring = true
                    let enemy = units[index]
                    emitWeapon(.beam, mount, from: repairOrigin, to: enemy.position, radius: 1.1, duration: 0.13,
                               mountedOrigin: true, targetAltitude: enemy.radius * 0.5 * WeaponProjectileStyle.rocketHeightProjection)
                }
            } else if !isRepairSwarm {
                health = min(maxHealth, health + stats.number("leech"))
            }
        }
        if restoring {
            emitWeapon(.impact, mount, from: repairOrigin, radius: 10, duration: 0.19, mountedOrigin: true)
        }
    }

    private func releaseShock(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        let line = mount.evolution == .faultline
        if line && state.shots > 0 {
            guard state.pulse <= 0 else { return }
            state.shots = 0
            let direction = state.aim
            let reach = stats.number("range")
            let width = stats.number("width") * armoryArea
            if usesMountTracking && !replaysPreviousArmory {
                let origin = state.pressureOrigin ?? position
                state.pressureOrigin = nil
                let travel = stats.number("travel")
                guard armory.fields.count < 90 else { state.cooldown = 0.1; return }
                let field = WeaponField(id: issueID(), mount: mount, behavior: .faultlineLink,
                                        center: origin, offset: direction, duration: travel, radius: width / 2,
                                        damage: stats.number("dmg") * weaponPower, trigger: reach,
                                        stun: stats.number("stun"), knockback: stats.number("kb") * 0.45)
                addField(field)
                emitWeapon(.swing, mount, from: origin, to: origin + direction * reach, radius: width / 2,
                           duration: travel, id: field.id)
                return
            }
            emitWeapon(.swing, mount, from: position, to: position + direction * reach, radius: width / 2,
                       duration: stats.number("travel"))
            if linkStrength(.detonator) > 0 {
                addField(WeaponField(id: issueID(), mount: mount, behavior: .faultlineLink, center: position,
                                     offset: direction, duration: stats.number("travel"), radius: width / 2,
                                     damage: 0, trigger: reach))
            }
            for index in enemiesAlong(from: position, direction: direction, length: reach, width: width)
                where units[index].kind?.isAirborne != true {
                let fraction = max(0.01, min(1, (units[index].position - position).length / reach))
                let target = units[index].position
                addField(WeaponField(id: issueID(), mount: mount, behavior: .timedBlast, center: target,
                                     duration: max(0.04, stats.number("travel") * fraction), radius: 8,
                                     damage: stats.number("dmg") * weaponPower, stun: stats.number("stun")))
                shove(index, direction: direction, force: stats.number("kb") * 0.45)
            }
            return
        }
        let radius = stats.number("radius", default: stats.number("range")) * stats.number("area", default: 1) * armoryArea
        guard state.cooldown <= 0, let nearby = targets(from: position, within: radius, groundOnly: true).first else { return }
        state.cooldown = stats.number("cd")
        if line {
            state.shots = 1
            state.pulse = stats.number("windup")
            state.aim = armoryAim(at: units[nearby].position)
            let lock = usesMountTracking && !replaysPreviousArmory
            state.pressureOrigin = lock ? position : nil
            let halfWidth = stats.number("width") * 0.5 * (lock ? armoryArea : 1)
            emitWeapon(.warning, mount, from: position, to: position + state.aim * stats.number("range"),
                       radius: halfWidth, duration: state.pulse)
            return
        }
        let fissures = Int(stats.number("fissures"))
        for index in 0 ..< fissures {
            let direction = BattlePoint(angle: facing.direction + Double(index) * 2 * .pi / Double(fissures))
            emitWeapon(.swing, mount, from: position, to: position + direction * radius, radius: 4, duration: 0.26)
            for enemy in enemiesAlong(from: position, direction: direction, length: radius, width: 8)
                where units[enemy].kind?.isAirborne != true {
                applyWeaponDamage(stats.number("fdmg") * weaponPower, to: enemy, source: .weapon(mount.weapon))
            }
        }
        for index in 0 ..< Int(stats.number("amount", default: 1)) {
            let delay = Double(index) * 0.15 + (fissures > 0 ? 0.2 : 0)
            let duration = delay + 0.44
            addField(WeaponField(id: issueID(), mount: mount, behavior: .shock, center: position, duration: duration,
                                 radius: radius, damage: stats.number("dmg") * weaponPower, delay: delay,
                                 stun: stats.number("stun"), knockback: stats.number("kb")))
        }
    }
}

extension Battle {
    private func launchBlade(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        if usesMountTracking && !replaysPreviousArmory {
            releaseBlade(mount, stats: stats, state: &state)
            return
        }
        let mill = mount.evolution == .sawmill
        let relay = mount.evolution == .relaySaw
        guard state.cooldown <= 0 else { return }
        let range = stats.number("range", default: 310)
        let candidates = targets(from: position, within: range + 55)
        guard let first = candidates.first else { return }
        let direction = armoryAim(at: units[first].position)
        let amount = Int(stats.number("amount", default: 1))
        let speed = stats.number("speed")
        let area = stats.number("area", default: 1) * armoryArea
        for index in 0 ..< amount {
            let target = units[candidates[index % candidates.count]]
            let spread = (Double(index) - Double(amount - 1) / 2) * 0.16
            let aim = BattlePoint(angle: (target.position - position).direction + spread)
            let origin = muzzle(for: mount, direction: direction)
            fireProjectile(mount, style: .disc, from: origin, direction: aim,
                           speed: speed, damage: stats.number("dmg") * weaponPower,
                           life: stats.number("dur", default: 3.2) * armoryDuration,
                           radius: stats.number("size", default: 12) * sqrt(area),
                           pierce: mill ? 99 : Int(stats.number("bounces", default: 1)) + 1) { flight in
                flight.targetID = target.id
                flight.returns = relay
                flight.ricochet = mill ? 0 : stats.number("seek", default: 210)
                flight.ricochetAccelerates = relay
                flight.bounceWalls = mill
                flight.corrosion = stats.number("corrode")
                flight.knockback = 22
            }
        }
        state.cooldown = stats.number("cd")
    }

    func updateWeaponFlight(_ shot: inout Shot, dt: Double) {
        guard var flight = shot.armory else { return }
        if flight.triangle != nil {
            updateTriangleFlight(&shot, flight: &flight, dt: dt)
            return
        }
        if flight.style == .grenade {
            let portion = min(1, (shot.age + dt) / max(0.001, flight.flightDuration))
            flight.altitude = 54 * 4 * portion * (1 - portion)
        }
        if flight.headingRate > 0 || flight.style == .rocket {
            var target = flight.targetID.flatMap { id in
                units.first { $0.id == id && $0.health > 0 && $0.phaseUntil <= time }
            }
            if flight.headingRate > 0 {
                let center = flight.strikeZone ?? shot.position
                let range = flight.strikeZone == nil ? 480 : flight.strikeRadius
                if target == nil, flight.style == .rocket && !flight.interceptorAirLock,
                   let preferred = focusedRocketTarget(from: shot.position, within: 420, groundOnly: flight.mount.evolution == .skyguard) {
                    target = units[preferred]
                    flight.targetID = target?.id
                }
                if target == nil, let next = targets(from: center, within: range, preferAir: flight.mount.evolution == .skyguard).first {
                    target = units[next]
                    flight.targetID = target?.id
                }
                if let target {
                    let desired = (target.position - shot.position).direction
                    let current = shot.velocity.direction
                    let gap = atan2(sin(desired - current), cos(desired - current))
                    shot.velocity = BattlePoint(angle: current + max(-flight.headingRate * dt, min(flight.headingRate * dt, gap))) * flight.speed
                }
            }
            if flight.style == .rocket {
                flight.liftRocket(from: shot.position, toward: target, age: shot.age + dt, dt: dt)
            }
        }
        if flight.bounceWalls {
            if usesMountTracking && !replaysPreviousArmory {
                reflectMill(&shot, flight: flight, dt: dt)
            } else {
                let extent = Self.halfArena - shot.radius
                let next = shot.position + shot.velocity * dt
                if abs(next.x) > extent { shot.velocity.x *= -1 }
                if abs(next.y) > extent { shot.velocity.y *= -1 }
            }
            if Int(shot.age / 0.30) != Int((shot.age + dt) / 0.30) { shot.struck.removeAll(keepingCapacity: true) }
        }
        if usesMountTracking, !replaysPreviousArmory, flight.style == .disc, flight.returns,
           !flight.returning, shot.age >= 1.12 {
            // Recover a relay that missed the last enemy.
            flight.returning = true
            shot.hitsLeft = 1
            shot.remaining = max(shot.remaining, 1)
        }
        if flight.returns && flight.returning {
            let gap = position - shot.position
            if gap.length < SawFlightPresentation.catchRadius { shot.hitsLeft = 0 }
            else { shot.velocity = gap.normalized() * flight.speed }
        }
        if let captured = flight.throwID, let index = units.firstIndex(where: { $0.id == captured && $0.health > 0 }) {
            units[index].position = (shot.position + shot.velocity * dt).contained(in: Self.halfArena - units[index].radius)
            units[index].stun = max(units[index].stun, 0.26)
            if shot.age >= flight.nextMeteorTrailAt, linkStrength(.meteor) > 0 {
                emitWeapon(.impact, flight.mount, from: shot.position, radius: shot.radius * 1.15, duration: 0.27, link: .meteor)
                flight.nextMeteorTrailAt = shot.age + 0.075
            }
        } else if flight.throwID != nil, linkStrength(.meteor) > 0 {
            shot.hitsLeft = 0
        }
        shot.armory = flight
    }

    func resolveWeaponImpact(_ shot: inout Shot, at point: BattlePoint, enemy index: Int) -> Bool {
        guard var flight = shot.armory else { return false }
        let mount = flight.mount
        if units[index].id == flight.throwID || flight.returning && flight.style == .disc {
            shot.hitsLeft += 1
            return false
        }
        guard units[index].health > 0 else { return false }
        if var triangle = flight.triangle {
            let unit = units[index]
            if let parent = unit.serpentJoint?.parent,
               !units.contains(where: { $0.id == parent && $0.health > 0 && $0.phaseUntil <= time }) { return false }
            guard unit.phaseUntil <= time, triangle.recordHit(unit.serpentJoint?.parent ?? unit.id) else { return false }
            let technique = triangle.stepPhase == .returning ? techniqueMultiplier(.returnCut, for: unit) : 1
            if let hit = applyWeaponDamage(shot.damage * triangle.damageScale * technique, to: index,
                                           source: .weapon(mount.weapon)) {
                if technique > 1 { showTechnique(.returnCut, at: units[hit].position) }
                if shot.velocity.length > 0.001 && time + 1e-8 >= triangle.nextCutCueAt {
                    triangle.nextCutCueAt = time + 0.072
                    let center = point + (unit.position - point) * 0.63
                    let hardReturn = mount.evolution == .longcurve && triangle.phase == .returning
                    let span: Double = hardReturn ? 16.5 : triangle.port == 1 ? 9 : 13
                    emitWeapon(.triangleCut, mount, from: center, to: center + shot.velocity.normalized(),
                               radius: span, duration: 0.11, mountPort: .triangle(triangle.port),
                               altitude: unit.radius * 0.5 * cos(0.42) * 0.63)
                }
            }
            flight.triangle = triangle
            shot.armory = flight
            let away = (units[index].position - position).normalized(or: facing)
            shove(index, direction: away, force: 25)
            return false
        }
        let targetIsAirborne = units[index].kind?.isAirborne == true
        let scale = targetIsAirborne ? flight.airDamage : 1
        let focus = focusedRocketStrength(at: point, flight: flight)
        let source: SerpentDamageSource = focus > 0 ? .link(.focus) : flight.link == .support ? .link(.support) : .weapon(mount.weapon)
        let voltage = mount.weapon == .volt ? VoltPattern(mount: mount, stats: combatStats(for: mount), area: armoryArea) : nil
        let hit = applyWeaponDamage(shot.damage * scale * (1 + focus) * (voltage?.impactScale ?? 1), to: index, source: source)
        if let voltage, hit != nil {
            conductVolt(mount, from: index, damage: shot.damage, pattern: voltage)
        }
        if mount.weapon == .saw, hit != nil { rustSawHit(at: index, mount: mount, damage: shot.damage * scale) }
        if let captive = flight.throwID, let carried = units.firstIndex(where: { $0.id == captive }) {
            applyWeaponDamage(shot.damage * 0.35, to: carried, critical: false, source: .weapon(mount.weapon))
            if units[carried].health <= 0, linkStrength(.meteor) > 0 { shot.remaining = 0 }
        }
        if flight.designation > 0 {
            armory.designations[units[index].id] = time + flight.designation
            emitWeapon(.zone, mount, from: units[index].position, radius: units[index].radius + 6, duration: 0.23)
        }
        if let hit {
            shove(hit, direction: shot.velocity.normalized(), force: flight.knockback)
            applyBurn(flight.burn, mount: mount, to: hit)
            applyCorrosion(flight.corrosion, to: hit)
        }
        let aerialIntercept = flight.style == .rocket && mount.evolution == .skyguard && targetIsAirborne
        let marker = aerialIntercept ? units[index].position : point
        let markerAltitude = aerialIntercept ? units[index].radius * 0.5 * WeaponProjectileStyle.rocketHeightProjection
            : flight.projectedAim == nil || flight.style == .rocket ? 0 : units[index].impactHeight
        emitWeapon(.impact, mount, from: marker, to: marker + shot.velocity.normalized() * 12,
                   radius: shot.radius, duration: 0.16, mountPort:flight.mountPort, link: flight.link, altitude: markerAltitude,
                   impactProjectileID: aerialIntercept ? nil : shot.id, impactAge: shot.age)
        if flight.splash > 0 && flight.style != .thrown {
            explodeWeaponFlight(flight, at: point, focus: focus, axis: shot.velocity, excluding: Set(shot.struck),
                                targetIsAirborne: targetIsAirborne)
            if let salvo = flight.salvo, armory.triggeredSalvos[salvo] == nil {
                armory.triggeredSalvos[salvo] = TriggeredRocketSalvo(expiresAt: time + 6)
                let count = Int(mount.stats.number("amount", default: 2)) / 2
                for offset in 0 ..< count {
                    armory.pendingRockets.append(RocketFollowup(mount: mount, salvo: salvo, center: point, radius: flight.splash * 2,
                                                                blast: flight.splash, damage: shot.damage,
                                                                due: time + 0.30 + Double(offset) * 0.06))
                }
            }
            if flight.style == .rocket || flight.style == .shell { flight.splash = 0 }
        }
        if flight.ricochet > 0 {
            if shot.hitsLeft > 0, let next = targets(from: point, within: flight.ricochet, excluding: Set(shot.struck)).first {
                if flight.ricochetAccelerates { flight.speed *= 1.13 }
                shot.position = point
                shot.velocity = (units[next].position - point).normalized(or: shot.velocity.normalized()) * flight.speed
            } else if flight.returns {
                flight.returning = true
                shot.hitsLeft = 1
                shot.remaining = max(shot.remaining, 1)
            } else {
                shot.hitsLeft = 0
            }
            shot.armory = flight
            return true
        }
        shot.armory = flight
        return false
    }

    private func explodeWeaponFlight(_ flight: WeaponFlight, at point: BattlePoint, focus: Double, axis: BattlePoint,
                                     excluding: Set<Int> = [], targetIsAirborne: Bool = false) {
        let mount = flight.mount
        let radius = flight.splash * (focus > 0 ? 1.4 : 1)
        let rocketCue: RocketAudioPulse.Cue = mount.evolution == .skyguard && targetIsAirborne ? .intercept : .blast
        explodeWeapon(mount, at: point, radius: radius, damage: flight.splashDamage * (1 + focus),
                      excluding: excluding, link: focus > 0 ? .focus : nil,
                      rocketImpact: flight.style == .rocket ? rocketCue : nil, impactAxis:axis)
        if flight.ignitesGround {
            addField(WeaponField(id: issueID(), mount: mount, behavior: .cloud, center: point,
                                 duration: 1.4 * armoryDuration, radius: radius * 0.75,
                                 damage: mount.stats.number("fire") * weaponPower, interval: 0.32))
        }
    }

    func finishWeaponFlight(_ shot: Shot) {
        guard let flight = shot.armory else { return }
        if let triangle = flight.triangle {
            finishTriangleFlight(shot, flight: triangle)
        } else if flight.style == .grenade, let endpoint = flight.endpoint {
            explodeWeapon(flight.mount, at: endpoint, radius: flight.splash, damage: flight.splashDamage,
                          groundOnly: true, focus: flight.minFocusRadius, outerDamage: flight.outerDamage,
                          centerPush: flight.knockback)
        } else if let id = flight.throwID {
            let landing = units.first { $0.id == id }?.position ?? shot.position
            landMeteor(at: landing, excluding: id, flight: flight, damage: shot.damage)
            if let index = units.firstIndex(where: { $0.id == id && $0.health > 0 }) {
                applyWeaponDamage(flight.slamDamage, to: index, source: .weapon(flight.mount.weapon))
            }
            explodeWeapon(flight.mount, at: shot.position, radius: flight.splash, damage: flight.splashDamage, excluding: [id])
        } else if flight.style == .rocket, shot.remaining <= 0 {
            if flight.mount.evolution == .skyguard {
                let ignition = WeaponProjectileStyle.rocketIgnitionDelay(for: flight.mount.evolution)
                guard shot.side == .player, shot.hitsLeft > 0, shot.struck.isEmpty, shot.age >= ignition else { return }
                emitWeapon(.expirySpark, flight.mount, from: shot.position, radius: 3.2, duration: 0.14,
                           id: shot.id, altitude: flight.altitude)
            } else if flight.splash > 0 {
                let focus = focusedRocketStrength(at: shot.position, flight: flight)
                explodeWeaponFlight(flight, at: shot.position, focus: focus, axis: shot.velocity)
            }
        }
    }

    func interceptWithDeflector(_ shot: Shot, from start: BattlePoint, to end: BattlePoint) -> Bool {
        guard let loadout = armoryLoadout, dashRemaining <= 0, immunity <= 0, overdriveRemaining <= 0 else { return false }
        for mount in loadout.weapons where mount.weapon == .deflector {
            if intercept(shot, with: mount, from: start, to: end) { return true }
        }
        return false
    }

    private func intercept(_ shot: Shot, with mount: EquippedWeapon, from start: BattlePoint, to end: BattlePoint) -> Bool {
        var state = armory.weapons[mount.slot] ?? MountedWeaponRuntime(evolution: mount.evolution)
        guard state.cooldown <= 0 else { return false }
        let stats = mount.stats
        let direction = shot.velocity.normalized()
        let relative = position - start
        let along = relative.dot(direction)
        let offset = abs(relative.dot(direction.perpendicular))
        let collision = Self.playerRadius + shot.radius
        guard along > 0, offset < collision else { return false }
        let reach = collision + stats.number("guardReach")
        let intercept = max(0, along - sqrt(reach * reach - offset * offset))
        guard intercept <= (end - start).length else { return false }
        let point = start + direction * intercept
        let frontal = (point - position).normalized(or: direction * -1).dot(facing)
        guard frontal >= cos(stats.number("guardHalf")) else { return false }
        state.cooldown = stats.number("cd")
        armory.weapons[mount.slot] = state
        emitWeapon(.shield, mount, from: muzzle(for: mount, direction: facing), to: point, radius: reach, duration: 0.23,
                   mountedOrigin: true)
        if mount.evolution == .returnshield {
            fireProjectile(mount, style: .reflect, from: point, direction: direction * -1, speed: stats.number("speed"),
                           damage: stats.number("dmg") * weaponPower, life: 0.95, radius: 4, muzzleFlash: false)
        }
        return true
    }
}
