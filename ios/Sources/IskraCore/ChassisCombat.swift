import Foundation

public struct ChassisEffectState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let mechanic: ChassisMechanic
    public let kind: WeaponEffectKind
    public let emitter: String?
    public let position: Vector2
    public let target: Vector2
    public let heading: Double
    public let radius: Double
    public let time: Double
    public let duration: Double
    public let colorHex: String

    public init(id: Int, mechanic: ChassisMechanic, kind: WeaponEffectKind, emitter: String?,
                position: Vector2, target: Vector2, heading: Double, radius: Double,
                time: Double, duration: Double, colorHex: String) {
        self.id = id
        self.mechanic = mechanic
        self.kind = kind
        self.emitter = emitter
        self.position = position
        self.target = target
        self.heading = heading
        self.radius = radius
        self.time = time
        self.duration = duration
        self.colorHex = colorHex
    }
}

public struct ChassisGunPose: Identifiable, Equatable, Sendable {
    public var id: Int { index }
    public let index: Int
    /// The barrel's azimuth relative to the chassis heading.
    public let heading: Double
    public let fire: Double
}

struct ChassisFlight {
    let mechanic: ChassisMechanic
    let emitter: String
    let launch: BattlePoint
    let knockback: Double
    var style = WeaponProjectileStyle.bolt
    var targetID: Int?
    var homing = 0.0
}

struct ChassisRuntime {
    var effects = [ChassisEffectState]()
    var guns = [ChassisGunRuntime]()
    var ready = [ChassisMechanic: Double]()
    var fields = [ChassisCombatField]()
    var shoveTransfer: ChassisShoveTransfer?
    var grenadeFollow: (time: Double, target: BattlePoint)?
    var dashHits = Set<Int>()
    var lift = 0.0
    var spiderMotion = SpiderGaitMotion()
    var spiderLeap: SpiderLeapPose?
    var phaseBlinkTrace: ChassisPhaseBlinkTrace?
    var braceHeld = 0.0
    var stationary = 0.0
    var traveledForHeat = 0.0
    var traveledForMines = 0.0
    var phoenixUsed = false
    var weaponRepositionsUsed = 0
    var repulsorCharge = 0.0
    var tacticalMarks = [Int: Double]()
    var interruption = [Int: Double]()
    var exposure = [Int: Double]()
    var fieldMarks = [Int: Double]()
    var cascades = [ChassisCascade]()
    var cascadeSeen = Set<Int>()
    var allies = ChassisAlliesRuntime()
}

struct ChassisPhaseBlinkTrace {
    let started: Double
    let origin: BattlePoint
    let destination: BattlePoint
}

struct ChassisGunRuntime {
    var cooldown: Double
    var angle: Double
    var fire = 0.0
    var swivel = 0.0

    /// The mesh follows the rotating chest. Logical aim is relative to
    /// movement, which can point the other way while backpedalling.
    mutating func track(_ bearing: Double?, torso: Double, dt: Double) {
        let local = (bearing ?? torso) - torso
        let delta = atan2(sin(local),cos(local))
        let target = abs(delta) < 1.65 ? min(0.52,max(-0.52,delta)) : 0
        swivel += (target - swivel) * min(1,max(0,dt)*15)
    }
}

struct ChassisCascade {
    var markedID: Int
    var depth: Int
    var expiresAt: Double
    var readyAt: Double
    var source: BattlePoint?
}

struct ChassisCombatField {
    enum Behavior {
        case wave, web, slow, mine, grenade, cryo
    }

    let id: Int
    let mechanic: ChassisMechanic
    let behavior: Behavior
    let center: BattlePoint
    let radius: Double
    let duration: Double
    var damage = 0.0
    var knockback = 0.0
    var stun = 0.0
    var slow = 0.0
    var frost = 0.0
    var freeze = 0.0
    var tick = 0.2
    var delay = 0.0
    var trigger = 0.0
    var relay = 0.0
    var relayDelay = 0.18
    var age = 0.0
    var nextTick = 0.0
    var struck = Set<Int>()
    var armedForCritical = false
    var afterimage = 0.0
    var echo = false
}

extension Battle {
    var chassisGuns: [ChassisGunPose] {
        chassisCombat.guns.enumerated().map { index, gun in
            ChassisGunPose(index: index, heading: gun.swivel, fire: gun.fire)
        }
    }

    var chassisPower: Double { weaponPower }
    var chassisArea: Double { armoryArea }

    var chassisSiegeMultiplier: Double {
        guard let heavy = chassisBuild?.parameters(for: .heavyArms), chassisCombat.stationary >= heavy.number("settle") else {
            return 1
        }
        return heavy.number("damageScale", default: 1)
    }

    var chassisBraceProgress: Double {
        guard let brace = chassisBuild?.parameters(for: .stabilizer) else { return 0 }
        return min(1, chassisCombat.braceHeld / brace.number("settle"))
    }

    var chassisDamageReceivedScale: Double {
        guard chassisBraceProgress >= 1, dashRemaining <= 0 else { return 1 }
        return chassisBuild?.parameters(for: .stabilizer)?.number("damageScale", default: 1) ?? 1
    }

    var chassisCurrentScale: Double {
        guard chassisBraceProgress >= 1, dashRemaining <= 0 else { return 1 }
        return chassisBuild?.parameters(for: .stabilizer)?.number("currentScale", default: 1) ?? 1
    }

    var chassisDamageMobilityProtection: Bool {
        chassisBuild?.spiderIgnoresSlow == true || chassisBuild?.hovers == true
    }

    public var chassisWeaponMovesRemaining: Int {
        guard !isSandbox else { return 0 }
        let allowance = Int(chassisBuild?.parameters(for: .openFrame)?.number("moves") ?? 0)
        return max(0, allowance - chassisCombat.weaponRepositionsUsed)
    }

    /// Commits a single compatible open-frame weapon move or swap.
    @discardableResult
    public func repositionChassisWeapon(_ weapon: WeaponID, to slot: MountSlot) -> Bool {
        guard let origin = armoryLoadout?.singleMount(of: weapon)?.slot else { return false }
        return repositionChassisWeapon(from: origin, to: slot)
    }

    @discardableResult
    public func repositionChassisWeapon(from origin: MountSlot, to slot: MountSlot) -> Bool {
        guard chassisWeaponMovesRemaining > 0, snapshot.phase == .playing, var loadout = armoryLoadout,
              loadout.move(from: origin, to: slot) else { return false }
        recordCheckpointCommand(.moveMount(origin, slot))
        let plan = mountEvolutionPlans[origin]
        mountEvolutionPlans[origin] = mountEvolutionPlans[slot]
        mountEvolutionPlans[slot] = plan
        let moved = armory.weapons[origin]
        armory.weapons[origin] = armory.weapons[slot]
        armory.weapons[slot] = moved
        armory.mountSignals.removeAll { $0.slot == origin || $0.slot == slot }
        if !replaysPreviousArmory { transferActiveMounts(from: origin, to: slot, after: loadout) }
        armoryLoadout = loadout
        chassisCombat.weaponRepositionsUsed += 1
        return true
    }

    private func chassisColor(_ mechanic: ChassisMechanic) -> String {
        switch mechanic {
        case .visor: "#ff3f58"
        case .miniGuns, .pulseBank: "#9ff0ff"
        case .spiderSting, .spiderLeap: "#c6ff3d"
        case .turbineReversal, .phaseBlink: "#bdf7ff"
        case .tracks, .ram, .bastion: "#ffb43d"
        case .phoenix, .radiator: "#ff9a4a"
        case .repulsorDash, .repulsorWave, .mineLayer: "#ffd36b"
        case .stabilizer, .stabilizerPatch, .shove, .interrupt: "#7ee9e2"
        case .cryoField: "#9feaff"
        case .radarPulse, .hacker, .hackerCommand: "#5dff9b"
        case .cascade, .passiveHalo, .slowField, .decoy: "#b4b1ff"
        case .grenade: "#ffb28e"
        case .openFrame, .heavyArms, .tacticalAI: "#d8efff"
        }
    }

    func emitChassis(_ mechanic: ChassisMechanic, _ kind: WeaponEffectKind, from start: BattlePoint,
                     to end: BattlePoint? = nil, radius: Double, duration: Double, emitter: String? = nil,
                     id: Int? = nil) {
        if chassisCombat.effects.count >= 72 { chassisCombat.effects.removeFirst() }
        let target = end ?? start
        let heading = (target - start).normalized(or: facing).direction
        chassisCombat.effects.append(ChassisEffectState(id: id ?? issueID(), mechanic: mechanic, kind: kind,
                                                       emitter: emitter, position: start.vector, target: target.vector,
                                                       heading: heading, radius: radius, time: visualTime, duration: duration,
                                                       colorHex: chassisColor(mechanic)))
    }

    func trimChassisEffects() {
        chassisCombat.effects.removeAll { visualTime - $0.time >= $0.duration }
    }

    func beginChassisDash(direction: BattlePoint) {
        guard let build = chassisBuild else { return }
        chassisCombat.dashHits.removeAll(keepingCapacity: true)
        chassisCombat.spiderLeap = build.parameters(for: .spiderLeap) == nil ? nil
            : SpiderLeapPose(takeoffAt: time, origin: position.vector, duration: build.dashDuration,
                             elapsed: 0, heading: direction.direction)
        if let patch = build.parameters(for: .stabilizerPatch), chassisBraceProgress >= 1,
           chassisReady(.stabilizerPatch) {
            addChassisField(ChassisCombatField(id: issueID(), mechanic: .stabilizerPatch, behavior: .slow,
                                               center: position, radius: patch.number("radius"),
                                               duration: patch.number("duration"), slow: patch.number("slow")))
            awaitChassis(.stabilizerPatch, after: patch.number("cooldown"))
        }
        chassisCombat.braceHeld = 0
        if build.hovers {
            emitChassis(.repulsorDash, .swing, from: position, to: position - direction * 38,
                        radius: 19, duration: build.dashDuration, emitter: "repulsorEmitter")
        }
    }

    @discardableResult
    func tryChassisPhaseBlink(direction: BattlePoint, destination: (BattlePoint) -> BattlePoint) -> Bool {
        guard let blink = chassisBuild?.parameters(for: .phaseBlink) else { return false }
        let previous = position
        position = destination(position + direction * blink.number("distance"))
        chassisCombat.phaseBlinkTrace = ChassisPhaseBlinkTrace(started: time, origin: previous, destination: position)
        immunity = max(immunity, blink.number("invulnerability"))
        for endpoint in [previous, position] {
            chassisBlast(.phaseBlink, at: endpoint, radius: blink.number("radius") * chassisArea,
                         damage: blink.number("damage") * chassisPower, knockback: blink.number("knockback"))
        }
        emitChassis(.phaseBlink, .beam, from: previous, to: position, radius: 7, duration: blink.number("animationDuration"))
        return true
    }

    func advanceChassis(_ dt: Double, walked: Double, motion: BattlePoint, dashDirection: BattlePoint,
                        dashing: Bool, endedDash: Bool) {
        trimChassisEffects()
        guard let build = chassisBuild else { return }
        let moving = motion.length > 0.10
        chassisCombat.stationary = moving || dashing ? 0 : chassisCombat.stationary + dt
        if let brace = build.parameters(for: .stabilizer) {
            chassisCombat.braceHeld = moving || dashing ? 0 : min(brace.number("settle"), chassisCombat.braceHeld + dt)
        }
        if dashing || endedDash { updateChassisDash(build: build, direction: dashDirection, ended: endedDash) }
        advanceChassisFields(dt)
        advanceChassisAllies(dt, build: build)
        updateVisor(build)
        updateMiniGuns(dt, build: build)
        updateSpiderSting(build)
        updateChassisDefenseUtilities(build)
        updateChassisThrust(dt, build: build, moving: moving)
        updateChassisSector(build, motion: motion, dashing: dashing, endedDash: endedDash, dashDirection: dashDirection)
        updateChassisGroundParts(build, walked: walked, dashing: dashing)
        updateChassisOrbitals(build)
    }

    func chassisReady(_ mechanic: ChassisMechanic) -> Bool { time >= chassisCombat.ready[mechanic, default: 0] }

    func awaitChassis(_ mechanic: ChassisMechanic, after cooldown: Double) {
        chassisCombat.ready[mechanic] = time + cooldown
    }

    private func localPoint(forwards: Double, sideways: Double) -> BattlePoint {
        position + facing * forwards + facing.perpendicular * sideways
    }

    private func updateVisor(_ build: ChassisBuild) {
        guard let visor = build.parameters(for: .visor), chassisReady(.visor),
              let target = targets(from: position, within: visor.number("reach")).first else { return }
        let point = units[target].position
        for (port, side) in [("eyeL", -3.4), ("eyeR", 3.4)] {
            emitChassis(.visor, .beam, from: localPoint(forwards: 8, sideways: side), to: point,
                        radius: visor.number("beamWidth"), duration: visor.number("beamDuration"), emitter: port)
        }
        applyWeaponDamage(visor.number("damage") * chassisPower, to: target, critical: false)
        awaitChassis(.visor, after: visor.number("cooldown") * outputCooldown)
    }

    private func updateMiniGuns(_ dt: Double, build: ChassisBuild) {
        guard let mini = build.parameters(for: .miniGuns) else { chassisCombat.guns.removeAll(); return }
        let count = Int(mini.number("count"))
        let fan = evolutionCombat.move == .carousel && overdriveRemaining > 0
        let cd = mini.number("cooldown") * outputCooldown
        let candidates = targets(from: position, within: mini.number("range"))
        while chassisCombat.guns.count < count {
            let index = chassisCombat.guns.count
            let side = index.isMultiple(of: 2) ? 1.0 : -1.0
            let angle = side * (0.6 + Double(index / 2) * 0.35)
            chassisCombat.guns.append(ChassisGunRuntime(cooldown: Double(index) * cd / Double(count), angle: angle))
        }
        if chassisCombat.guns.count > count { chassisCombat.guns.removeLast(chassisCombat.guns.count - count) }
        for index in 0 ..< count {
            var gun = chassisCombat.guns[index]
            let side = index.isMultiple(of: 2) ? 1.0 : -1.0
            let row = Double(index / 2)
            let target = candidates.isEmpty ? nil : candidates[index % candidates.count]
            let want = target.map { (units[$0].position - position).direction - facing.direction } ?? side * (0.6 + row * 0.35)
            let gap = want - gun.angle
            gun.angle += atan2(sin(gap), cos(gap)) * min(1, dt * 12)
            gun.track(target == nil ? nil : want + facing.direction, torso: playerOrientationForMounts, dt: dt)
            gun.cooldown -= dt * (overdriveRemaining > 0 ? 2 : 1)
            gun.fire = max(0, gun.fire - dt * 6)
            if let target, gun.cooldown <= 0 {
                gun.cooldown = cd
                gun.fire = 1
                let base = localPoint(forwards: 9 - row * 5, sideways: side * (12 + row * 3 + (fan ? 5 : 0)))
                let barrel = BattlePoint(angle: facing.direction + gun.angle)
                let origin = base + barrel * 10
                let direction = (units[target].position - origin).normalized(or: barrel)
                let port = "mg\(index)"
                let flight = ChassisFlight(mechanic: .miniGuns, emitter: port, launch: origin, knockback: mini.number("knockback"))
                addShot(side: .player, from: origin, direction: direction, speed: mini.number("speed"),
                        damage: mini.number("damage") * chassisPower, life: mini.number("life"),
                        radius: mini.number("projectileRadius"), pierce: Int(mini.number("pierce")), chassis: flight)
                if fan {
                    // One lighter outward tracer from each barrel. It shares the
                    // same fire clock, launch socket and projectile budget.
                    let sweep = side * (0.18 + row * 0.095)
                    addShot(side: .player, from: origin, direction: .init(angle: direction.direction + sweep),
                            speed: mini.number("speed"), damage: mini.number("damage") * chassisPower * 0.52,
                            life: mini.number("life") * 0.86, radius: mini.number("projectileRadius"), chassis: flight)
                }
                emitChassis(.miniGuns, .shot, from: origin, to: origin + direction * 19, radius: 2.2, duration: 0.1, emitter: port)
            }
            chassisCombat.guns[index] = gun
        }
    }

    private func updateSpiderSting(_ build: ChassisBuild) {
        guard let sting = build.parameters(for: .spiderSting), chassisReady(.spiderSting) else { return }
        let range = sting.number("reachPerScale") * build.form.scale + sting.number("extraReach")
        let affected = targets(from: position, within: range).prefix(Int(sting.number("count")))
        let rows = build[.legs].rank >= 5 ? 4 : 3
        var toes = (0 ..< (rows * 2)).map { index in
            let side = index.isMultiple(of: 2) ? 1.0 : -1.0
            let row = index / 2
            let port = "ankle\(side > 0 ? "R" : "L")\(row + 1)"
            return (port, localPoint(forwards: (Double(rows - 1) / 2 - Double(row)) * 12, sideways: side * (24 + Double(row) * 2)))
        }
        for target in affected {
            let point = units[target].position
            guard let nearest = toes.indices.min(by: { (toes[$0].1 - point).length < (toes[$1].1 - point).length })
            else { break }
            let toe = toes.remove(at: nearest)
            if let hit = applyWeaponDamage(sting.number("damage") * chassisPower, to: target, source: .chassis(.spiderSting)) {
                applyCorrosion(sting.number("corrosion"), to: hit)
            }
            emitChassis(.spiderSting, .beam, from: toe.1, to: point, radius: 0.8, duration: 0.1, emitter: toe.0)
        }
        if !affected.isEmpty { awaitChassis(.spiderSting, after: sting.number("cooldown")) }
    }
}

extension Battle {
    private func updateChassisDash(build: ChassisBuild, direction: BattlePoint, ended: Bool) {
        if let started = chassisCombat.spiderLeap, let leap = build.parameters(for: .spiderLeap) {
            chassisCombat.lift = ended ? 0 : started.sample(at: time).lift
            if ended {
                chassisCombat.spiderMotion.touchdownAt = time
                chassisCombat.spiderLeap = nil
                addChassisField(ChassisCombatField(id: issueID(), mechanic: .spiderLeap, behavior: .wave, center: position,
                                                   radius: leap.number("radius") * chassisArea, duration: leap.number("impactLife"),
                                                   damage: leap.number("damage") * chassisPower,
                                                   knockback: leap.number("knockback"), stun: leap.number("stun")))
                addChassisField(ChassisCombatField(id: issueID(), mechanic: .spiderLeap, behavior: .web, center: position,
                                                   radius: leap.number("webRadius") * chassisArea, duration: leap.number("webLife"),
                                                   slow: 0.55, tick: leap.number("webTick")))
            }
        }
        let collision: [(ChassisMechanic, WeaponStats?)] = [(.ram, build.parameters(for: .ram)),
                                                           (.repulsorDash, build.parameters(for: .repulsorDash))]
        for (mechanic, parameters) in collision {
            guard let parameters else { continue }
            let reach = Self.playerRadius + parameters.number("extraReach")
            for target in targets(from: position, within: reach) where !chassisCombat.dashHits.contains(units[target].id) {
                chassisCombat.dashHits.insert(units[target].id)
                applyWeaponDamage(parameters.number("damage") * chassisPower, to: target, critical: false)
                shove(target, direction: direction, force: parameters.number("knockback"), stun: parameters.number("stun"))
                emitChassis(mechanic, .impact, from: units[target].position, radius: units[target].radius, duration: 0.22)
            }
        }
        if ended, let reversal = build.parameters(for: .turbineReversal), chassisReady(.turbineReversal) {
            let radius = reversal.number("radius")
            for target in chassisGround(from: position, radius: radius).prefix(Int(reversal.number("count"))) {
                shove(target, direction: (units[target].position - position).normalized(or: direction), force: reversal.number("knockback"))
            }
            emitChassis(.turbineReversal, .blast, from: position, radius: radius, duration: 0.3)
            awaitChassis(.turbineReversal, after: reversal.number("cooldown"))
        }
    }

    private func updateChassisThrust(_ dt: Double, build: ChassisBuild, moving: Bool) {
        if moving, let pressure = build.parameters(for: .tracks), chassisReady(.tracks) {
            let origin = position + facing * pressure.number("forwardOffset")
            let reach = Self.playerRadius + pressure.number("extraReach")
            for target in targets(from: origin, within: reach, groundOnly: true) {
                applyWeaponDamage(pressure.number("damage") * chassisPower, to: target, critical: false)
                shove(target, direction: (units[target].position - position).normalized(or: facing),
                      force: pressure.number("knockback"))
                emitChassis(.tracks, .impact, from: units[target].position, radius: units[target].radius, duration: 0.17)
            }
            awaitChassis(.tracks, after: pressure.number("cooldown"))
        }
        if let repulsor = build.parameters(for: .repulsorWave) {
            chassisCombat.repulsorCharge += dt / repulsor.number(moving ? "movingCooldown" : "stationaryCooldown")
            if chassisCombat.repulsorCharge >= 1 {
                chassisCombat.repulsorCharge -= 1
                addChassisField(ChassisCombatField(id: issueID(), mechanic: .repulsorWave, behavior: .wave, center: position,
                                                   radius: repulsor.number("radius") * chassisArea, duration: repulsor.number("life"),
                                                   damage: repulsor.number("damage") * chassisPower,
                                                   knockback: repulsor.number("knockback")))
            }
        }
    }

    func chassisGround(from origin: BattlePoint, radius: Double, ordinaryOnly: Bool = true) -> [Int] {
        targets(from: origin, within: radius, groundOnly: true).filter { index in
            let unit = units[index]
            return unit.kind != .egg && (!ordinaryOnly || !unit.isBossPart) && (unit.position - origin).length <= radius
        }
    }

    private func updateChassisSector(_ build: ChassisBuild, motion: BattlePoint, dashing: Bool,
                                     endedDash: Bool, dashDirection: BattlePoint) {
        guard !dashing || endedDash else { return }
        if let pad = build.parameters(for: .interrupt), chassisReady(.interrupt) {
            let dashed = endedDash && pad.number("dashRadius") > 0
            let direction = dashed ? dashDirection : facing
            let radius = pad.number(dashed ? "dashRadius" : "radius")
            let half = pad.number(dashed ? "dashHalf" : "half")
            let stun = pad.number("stun")
            let enemies = chassisGround(from: position, radius: radius).filter {
                let unit = units[$0]
                return chassisCombat.interruption[unit.id, default: 0] <= time &&
                    unit.stun < stun && (unit.position - position).normalized(or: direction).dot(direction) >= cos(half)
            }
            let targets = Array(enemies.prefix(Int(pad.number("count"))))
            if !targets.isEmpty {
                for target in targets {
                    interruptWithChassis(target, stun: stun, cooldown: pad.number("targetCooldown"))
                }
                for (port, side) in [("interruptPadL", -8.0), ("interruptPadR", 8.0)] {
                    emitChassis(.interrupt, .swing, from: localPoint(forwards: 11, sideways: side),
                                to: position + direction * radius, radius: radius, duration: 0.22, emitter: port)
                }
                if pad.flag("relay"), let first = targets.first,
                   let relay = chassisGround(from: units[first].position, radius: pad.number("relayRadius")).first(where: {
                       !targets.contains($0) && chassisCombat.interruption[units[$0].id, default: 0] <= time
                   }) {
                    interruptWithChassis(relay, stun: pad.number("relayStun"), cooldown: pad.number("targetCooldown"))
                    emitChassis(.interrupt, .arc, from: units[first].position, to: units[relay].position, radius: 1.55, duration: 0.19)
                }
                awaitChassis(.interrupt, after: pad.number("cooldown"))
            }
        }
        if let pad = build.parameters(for: .shove), chassisReady(.shove) {
            let direction = motion.normalized(or: facing)
            let radius = pad.number("radius")
            let targets = chassisGround(from: position, radius: radius).filter {
                (units[$0].position - position).normalized(or: direction).dot(direction) >= cos(pad.number("half"))
            }.prefix(Int(pad.number("count")))
            guard !targets.isEmpty else { return }
            for target in targets { shove(target, direction: direction, force: pad.number("impulse")) }
            if pad.number("transfer") > 0, let first = targets.first {
                let origin = units[first].position
                chassisCombat.shoveTransfer = ChassisShoveTransfer(source: units[first].id, origin: origin, direction: direction,
                                                                  priorTargets: Set(targets.map { units[$0].id }),
                                                                  expiresAt: time + pad.number("transferWindow"),
                                                                  force: pad.number("transfer"))
            }
            for (port, side) in [("shovePadL", -10.0), ("shovePadR", 10.0)] {
                emitChassis(.shove, .swing, from: localPoint(forwards: 15, sideways: side),
                            to: position + direction * radius, radius: radius, duration: 0.25, emitter: port)
            }
            awaitChassis(.shove, after: pad.number("cooldown"))
        }
        updateShoveTransfer()
    }

    private func interruptWithChassis(_ target: Int, stun: Double, cooldown: Double) {
        let id = units[target].id
        chassisCombat.interruption[id] = time + cooldown
        chassisCombat.exposure[id] = time + 1.15
        if units[target].charge?.pose(at: time) == .windup {
            units[target].charge?.recoveryUntil = time + stun + 0.35
            recordWorkshopAbility(.stun)
        }
        shove(target, direction: .zero, force: 0, stun: stun)
    }

    private func updateShoveTransfer() {
        guard var transfer = chassisCombat.shoveTransfer else { return }
        guard transfer.expiresAt > time, let source = units.first(where: { $0.id == transfer.source && $0.health > 0 }) else {
            chassisCombat.shoveTransfer = nil
            return
        }
        let end = source.position
        guard (end - transfer.origin).dot(transfer.direction) > 0 else { return }
        let hit = units.indices.compactMap { index -> (Int, Double)? in
            let unit = units[index]
            guard unit.health > 0, !unit.isBossPart, unit.kind?.isAirborne != true, !transfer.priorTargets.contains(unit.id),
                  let fraction = impactFraction(from: transfer.origin, to: end, target: unit.position,
                                                radius: source.radius + unit.radius) else { return nil }
            return (index, fraction)
        }.min { $0.1 < $1.1 }
        if let (index, fraction) = hit {
            shove(index, direction: transfer.direction, force: transfer.force)
            emitChassis(.shove, .impact, from: transfer.origin + (end - transfer.origin) * fraction, radius: 11, duration: 0.22)
            chassisCombat.shoveTransfer = nil
        } else {
            transfer.origin = end
            chassisCombat.shoveTransfer = transfer
        }
    }
}

struct ChassisShoveTransfer {
    let source: Int
    var origin: BattlePoint
    let direction: BattlePoint
    let priorTargets: Set<Int>
    let expiresAt: Double
    let force: Double
}
