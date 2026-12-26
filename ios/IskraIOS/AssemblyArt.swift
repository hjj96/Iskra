import Foundation
import IskraCore

/// Group offsets are in projected points, with the third coordinate toward the camera.
/// A mount and the chassis section supporting it must stay together throughout a split.
enum HeroAttachmentMotion {
    typealias Offset = SIMD3<Double>
    typealias Groups = [PhaseBlinkGroup: Offset]

    static func attachments<Value>(_ values: [PhaseBlinkGroup: Value]) -> [String: Value] {
        var result: [String: Value] = [:]
        for (group, delta) in values {
            switch group {
            case .legs: result["part_legs"] = delta
            case .back:
                result["part_back"] = delta
                result["slot_back"] = delta
            case .core:
                result["part_core"] = delta
                result["slot_chest"] = delta
                result["slot_shL"] = delta
                result["slot_shR"] = delta
            case .leftArm: result["slot_armL"] = delta
            case .rightArm: result["slot_armR"] = delta
            case .head: result["part_head"] = delta
            }
        }
        return result
    }

    static func project(_ local: Offset, heading: Double, scale: Double) -> Offset {
        let lateral = sin(heading) * local.x + cos(heading) * local.y
        let forward = -cos(heading) * local.x + sin(heading) * local.y
        return Offset(lateral, forward * sin(0.42) + local.z * cos(0.42),
                      -forward * cos(0.42) + local.z * sin(0.42)) * scale
    }

    /// Frame the *open* shoulder deck and the wider of the two carriers
    /// throughout a shot. The zoom must not jump at the exchange seam.
    static func chassisZoom(_ state: ChassisAssembly, robot: RobotID, loadout: RobotLoadout?,
                            requested: Double, width: Double, height: Double) -> Double {
        let scale = ChassisGait.modelScale(robot:robot, formScale:max(state.before.form.scale,state.after.form.scale))
        let wide = state.montageCount > 1 || state.kind == .form || state.before.form != state.after.form
        var span = wide ? 104.0 : 72
        for rig in [state.before,state.after] {
            if rig[.core].branch != nil {
                let raised = state.kind == .module(.core)
                span = max(span,raised ? 88 : 81)
                if rig.hasBranch(.core,.b) { span = max(span,raised ? 94:87) }
            }
            if rig[.arms].branch != nil || rig[.legs].branch != nil { span = max(span,84) }
            if rig.hasBranch(.arms,.c) || rig.hasBranch(.legs,.c) || rig.hasBranch(.legs,.g) {
                span = max(span,94)
            }
        }
        if state.kind == .module(.arms) { span = max(span,101) }
        if let loadout, !loadout.weapons.isEmpty {
            for item in loadout.weapons where item.slot == .armL || item.slot == .armR {
                if item.weapon == .saw { span = max(span,wide || state.kind == .module(.arms) ? 128:109) }
                if item.weapon == .beltgun || item.weapon == .cannon || item.weapon == .cryo {
                    span = max(span,item.evolution != nil ? 99 : 92)
                }
            }
        }
        let peak = requested * (wide ? 1:1.18)
        return max(1,min(peak,width / (span*scale),height / ((wide ? 111:92)*scale)))
    }

    /// Combat, tablet and narrow-phone camera checks use the same fit.
    static func installationZoom(_ stage: WeaponFitting, chassis: ChassisBuild?, scale: Double,
                                 width: Double, height: Double) -> Double {
        let narrow = chassis?[.arms].branch == nil && chassis?[.legs].branch == nil
            && chassis?[.core].branch == nil
        let wrist = stage.mount.slot == .armL || stage.mount.slot == .armR
        var span = narrow ? 78.0 : 99.0
        if wrist {
            // Reserve room for the blade itself, its fork and the tail of
            // the opposite shoulder. The entire silhouette stays on screen
            // even while the two halves are turned away from the pilot.
            switch stage.mount.weapon {
            case .saw: span += narrow ? 20 : 12
            case .beltgun, .cannon, .flamer, .cryo, .grenadeLauncher:
                span += narrow ? 9 : 5
            default: break
            }
            if stage.mount.evolution != nil { span += 8 }
        }
        // At full shoulder spread a monofan carries the whole rack higher.
        // Leave room for both the opening jaw and the lit nozzle in landscape.
        let aerialRack = chassis?.hasBranch(.legs, .e) == true
            && (stage.mount.slot == .shL || stage.mount.slot == .shR)
        let heightSpan = aerialRack ? 101.0 : 96
        let peak = max(1, min(4.0, width / (span * scale), height / (heightSpan * scale)))
        return 1 + (peak - 1) * stage.focus
    }

    /// One set of pivots and locks for the close-up and the shorter workshop preview.
    static func install(_ stage: WeaponFitting, on pose: inout LiveHeroMeshPresentation.Pose,
                        scale: Double, heavyArms: Bool) {
        pose.isFitting = true
        pose.attachmentOffsets = [:]
        pose.assemblyStroke = AssemblyStroke.installation(stage)
        pose.reactor = stage.power(pose.reactor)
        pose.fittingMaterial = stage.materialProgress
        pose.fittingPart = stage.attachmentKey
        // Authored pitches of workshop-limbs.js, at rest with a tool fitted.
        let slot = stage.mount.slot
        let liftEmptyHand = !stage.quiet && (slot == .armL || slot == .armR) && stage.loadout[slot] == nil
        pose.receivingArmPitch = liftEmptyHand ? (heavyArms ? 0.72 : 0.86) : nil
        if let motion = pose.assemblyStroke {
            pose.mixedHeadLift = 0.86 * motion.brace
            if stage.mount.weapon == .beltgun, stage.replacesPayload, (0.39..<0.86).contains(stage.progress) {
                // Add one complete turn to the actual rotor phase. At rest the
                // painted barrel and its muzzle return to their exact bearing.
                let spin = (stage.progress - 0.39) / 0.47
                pose.drumAngles[stage.mount.slot.rawValue, default: 0] += 2 * .pi * spin*spin*(3 - 2*spin)
            }
        }
        guard !stage.quiet else { return }
        // A new copy runs a short mechanical self-check. Use the actual
        // tracks and axle of each linked device. No projectiles are created.
        for slot in stage.wakeSequence {
            guard let reply = stage.wake(at: slot) else { continue }
            let key = slot.rawValue
            switch stage.mount.weapon {
            case .beltgun:
                if slot != stage.mount.slot { pose.drumAngles[key, default: 0] += reply.turn }
                pose.weaponRecoil[key + "Belt0"] = reply.brightness * 0.62
            case .cannon:
                pose.weaponRecoil[key + "Charge"] = reply.brightness * 0.75
            default:
                pose.weaponRecoil[key] = reply.brightness * 0.52
            }
        }
        if let test = stage.startup {
            let key = slot.rawValue
            let kick = test.pressure
            switch stage.mount.weapon {
            case .saw:
                pose.drumAngles[key, default: 0] += test.rotation
            case .beltgun:
                if !stage.replacesPayload { pose.drumAngles[key, default: 0] += test.rotation }
                pose.weaponRecoil[key + "Belt0"] = max(kick * 0.73, pose.weaponRecoil[key + "Belt0"] ?? 0)
            case .cannon:
                pose.weaponRecoil[key + "Charge"] = max(kick * 0.81, pose.weaponRecoil[key + "Charge"] ?? 0)
            default:
                pose.weaponRecoil[key] = max(kick * 0.47, pose.weaponRecoil[key] ?? 0)
            }
        }
        pose.attachmentMargin = ceil((stage.replacesPayload ? 18 : 7) * scale)
        // The wrist stays seated while an empty mount waits for its first payload.
        guard stage.replacesPayload, stage.loadout[stage.mount.slot] != nil else { return }
        pose.attachmentOffsets[stage.attachmentKey] = project(stage.offset, heading: pose.torsoHeading, scale: scale)
        pose.attachmentRotations[stage.attachmentKey] = stage.alignmentTurn
    }

    /// The charged lance uses an installed emitter in both the field and the
    /// close-up. With empty hands the left coupler carries the discharge.
    static func lancePort(loadout: RobotLoadout?, sockets: [String: CGPoint]) -> CGPoint? {
        if let guns = loadout?.weapons {
            for gun in guns where gun.weapon == .rail && gun.slot != .back {
                if let port = sockets[gun.slot.rawValue] { return port }
            }
            for gun in guns where [.blaster, .cannon, .beltgun, .volt, .cryo].contains(gun.weapon)
                    && (gun.slot == .armL || gun.slot == .armR) {
                if let port = sockets[gun.slot.rawValue] { return port }
            }
        }
        return sockets["socket_armL"] ?? sockets["socket_armR"] ?? sockets["core"]
    }

    /// Preview only. Take the scale of the actual rig so that all five tail
    /// links and the moving sockets align in the hangar, film and close-up.
    static func demonstrate(_ move: EvolutionPose, on pose: inout LiveHeroMeshPresentation.Pose) {
        let q = move.strength
        pose.fieldMove = move.move
        pose.fieldStrength = q
        pose.driveBoost = max(q, pose.driveBoost)
        pose.helmetSignal = max(q, pose.helmetSignal)
        switch move.move {
        case .interceptor: pose.dashLean = q * 0.72
        case .trapper: pose.spiderFold = 0.28 * q
        case .lighthouse: pose.radarSweep = sin(.pi * move.phase * 2) * q
        case .serpent: pose.mixedTailJoints = move.tailJoints.map { SIMD2($0.x, $0.y * 0.74) }
        case .lancet:
            // Some loadouts have no gun or no recoil rail on one side.
            pose.recoil = max(0, 1 - abs(move.phase - 0.54) * 7)
        case .fort, .carousel: break
        }
    }

    static func movie(_ shot: AssemblySequence.Sample, scale: Double) -> LiveHeroMeshPresentation.Pose {
        let angle = shot.heading
        let action = shot.beat == .action && !shot.quiet
        let power = action ? shot.strength : 0
        let move = shot.model.chassis.evolutionMove
        let stride = move == .fort ? 0.18 : 0.74
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: angle, legsHeading: angle,
            headHeading: angle + 0.13 * power, stridePhase: shot.phase * 2,
            strideWeight: power * stride, recoil: 0, blueprint: true)
        pose.isFitting = true
        if let stage = shot.installation {
            install(stage, on: &pose, scale: scale, heavyArms: shot.model.chassis.hasBranch(.arms, .a))
        } else if let stroke = shot.stroke {
            pose.assemblyStroke = stroke
            let amount = stroke.panels
            var offsets = Groups()
            var turns = [PhaseBlinkGroup: SIMD4<Double>]()
            for group in PhaseBlinkGroup.allCases {
                let travels: Bool
                switch stroke.target {
                case .form: travels = true
                case .tool: travels = false
                case .module(let part):
                    switch group {
                    case .leftArm, .rightArm: travels = part == .arms
                    case .legs: travels = part == .legs
                    case .head: travels = part == .head
                    case .core: travels = false // internal turbine has its own rail
                    case .back: travels = part == .back
                    }
                }
                guard travels else { continue }
                let sign = group == .leftArm || group == .back ? -1.0 : 1.0
                let ratio: Double = group == .core ? 0.23 : group == .legs ? 0.15 : 0.61
                let axis = direction(group), distance = amount * ratio
                let travel = Offset(axis.x * distance, axis.y * distance, axis.z * distance)
                offsets[group] = project(travel, heading: angle, scale: scale)
                turns[group] = SIMD4(0.33, 0, 1, sign * 0.28 * amount)
            }
            pose.attachmentOffsets = attachments(offsets)
            pose.attachmentRotations = attachments(turns)
            pose.attachmentMargin = ceil(20 * scale)
        }
        if action {
            if let move {
                demonstrate(.preview(move, phase: shot.phase, origin: .zero, heading: angle, scale: scale), on: &pose)
            }
            pose.driveBoost = power
            pose.helmetSignal = power
            if move == .interceptor { pose.dashLean = power }
            if shot.model.chassis.hasBranch(.legs, .a) { pose.mixedTreadPhase = shot.phase * 2 }
            for (index, weapon) in shot.model.loadout.weapons.enumerated() {
                let x = shot.phase * 3 - Double(index % 2)*0.25
                let pulse = power * max(0, sin(x * 2 * .pi))
                let name = weapon.slot.rawValue
                if weapon.weapon == .beltgun {
                    pose.drumAngles[name] = 4 * .pi * shot.phase
                    pose.weaponRecoil[name + "Belt0"] = pulse
                } else {
                    pose.weaponRecoil[name] = pulse
                }
            }
        }
        pose.reactor = .active(time: shot.time, charge: power, impact: pose.recoil,
                               boost: power, reduceMotion: shot.quiet)
        if shot.model.chassis.hasBranch(.legs, .g) {
            let time = action ? shot.phase * 2.25 : 0
            let links = SerpentineTail.rest(heading: angle, scale: scale, time: time)
            pose.mixedTailJoints = SerpentineTail.swing(links, phase: action ? shot.phase : 0, side: 1).map {
                SIMD2($0.x, $0.y * 0.74)
            }
        }
        return pose
    }

    struct Emission {
        let start: CGPoint
        let end: CGPoint
        let strength: Double
    }

    static func emissions(_ sample: AssemblySequence.Sample, sockets: [String: CGPoint], scale: Double) -> [Emission] {
        guard sample.beat == .action, !sample.quiet, sample.strength > 0 else { return [] }
        var result = [Emission]()
        for (i, weapon) in sample.model.loadout.weapons.enumerated() {
            switch weapon.weapon {
            case .cannon, .blaster, .rail, .beltgun, .cryo, .volt, .arc, .flamer, .missiles, .grenadeLauncher: break
            default: continue
            }
            guard let muzzle = sockets[weapon.slot.rawValue] else { continue }
            let pulse = sample.phase * (weapon.weapon == .beltgun ? 8 : 3) - Double(i % 2)*0.25
            let time = pulse - floor(pulse)
            guard time < 0.63 else { continue }
            let direction: Offset
            switch weapon.weapon {
            case .missiles: direction = Offset(0,0.42,1)
            case .grenadeLauncher: direction = Offset(0,0.86,0.4)
            default: direction = Offset(0,1,0)
            }
            let step = project(direction, heading: sample.heading, scale: scale)
            let reach = weapon.weapon == .flamer ? 9.0 : 24.0
            let start = weapon.weapon == .cryo || weapon.weapon == .flamer ? 0 : max(0,time-0.18)*reach
            let end = (time+0.12)*reach
            let a = CGPoint(x: Double(muzzle.x)+step.x*start, y: Double(muzzle.y)+step.y*start)
            let b = CGPoint(x: Double(muzzle.x)+step.x*end, y: Double(muzzle.y)+step.y*end)
            result.append(Emission(start: a,end: b,strength: (1-time/0.63)*sample.strength))
        }
        if sample.model.chassis.evolutionMove == .carousel {
            // Trace each auxiliary bore separately. Its axis has already
            // followed the shoulder swing in the projected mesh.
            for i in 0..<6 {
                guard let tip = sockets["mg" + String(i)],
                      let wrist = sockets["auxWrist" + String(i % 4)] else { continue }
                let x = tip.x-wrist.x, y = tip.y-wrist.y
                let length = max(0.01,hypot(x,y))
                let phase = sample.phase*5.0 + Double(i)*0.38
                let time = phase - floor(phase)
                guard time < 0.71 else { continue }
                let reach = CGFloat(14*scale)
                for drift in [0.0, i.isMultiple(of:2) ? -0.19 : 0.19] {
                    let c = CGFloat(cos(drift)), s = CGFloat(sin(drift))
                    let dx = (c*x-s*y)/length, dy = (s*x+c*y)/length
                    let from = reach * CGFloat(max(0,time-0.18))
                    let to = reach * CGFloat(time+0.12)
                    result.append(Emission(start: CGPoint(x:tip.x+dx*from, y:tip.y+dy*from),
                                           end: CGPoint(x:tip.x+dx*to, y:tip.y+dy*to),
                                           strength: (1-time/0.71)*sample.strength))
                }
            }
        }
        return result
    }

    static func direction(_ group: PhaseBlinkGroup) -> Offset {
        switch group {
        case .legs: Offset(0, 2, -13)
        case .back: Offset(0, -11, 7)
        case .core: Offset(0, 6, 3.5)
        case .leftArm: Offset(-16, 2, 9)
        case .rightArm: Offset(16, 2, 9)
        case .head: Offset(0, 5, 18)
        }
    }

    static func spread(_ amount: Double, torso: Double, legs: Double, scale: Double) -> Groups {
        guard amount > 0.002 else { return [:] }
        var offsets: Groups = [:]
        for group in PhaseBlinkGroup.allCases {
            var vector = direction(group)
            vector.z *= 0.9
            let length = sqrt(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z)
            let delta = vector * (amount * (4 + 0.6 * length) / length)
            offsets[group] = project(delta, heading: group == .legs ? legs : torso, scale: scale)
        }
        return offsets
    }
}

/// Motion, timing and perspective of the live fitting rig.
@MainActor
final class AssemblyArt {
    struct Frame {
        let focus: CGFloat
        let dim: CGFloat
        let speed: CGFloat
        var subjectLift: CGFloat = 0
    }

    struct Motion {
        let build: ChassisBuild
        let torso: Double
        let legs: Double
        var lift: CGFloat = 0
        var offsets: HeroAttachmentMotion.Groups = [:]
        var rotations: [PhaseBlinkGroup: SIMD4<Double>] = [:]
        var spread = 0.0
        var flash: CGFloat = 0
        var mechanics: AssemblyStroke?
        var exchange: ChassisExchange?
    }

    private let robot: RobotID
    init(robot: RobotID) { self.robot = robot }

    static func framing(_ state: ChassisAssembly?, elapsed: Double? = nil, reduceMotion: Bool) -> Frame {
        guard let state else { return Frame(focus: 0, dim: 0, speed: 0) }
        let t = bounded(elapsed ?? state.elapsed, 0, state.duration)
        let focus = CGFloat(state.closeUpFocus(at: t, reducesMotion: reduceMotion))
        if reduceMotion { return Frame(focus: 1, dim: 0.53, speed: 0) }
        switch state.kind {
        case .module:
            let speed = state.compact ? 0 : segment(t, 0.05, 0.3) * (1 - segment(t, 1.02, 1.52))
            return Frame(focus: focus, dim: 0.58 * focus, speed: CGFloat(speed))
        case .form:
            let speed = state.compact ? 0 : segment(t, 0.2, 0.6) * (1 - segment(t, 1.7, 2.4))
            return Frame(focus: focus, dim: 0.66 * focus, speed: CGFloat(speed),
                         subjectLift: state.compact ? 0 : formLift(t))
        }
    }

    func motion(_ state: ChassisAssembly?, elapsed: Double?, torso: Double, legs: Double,
                reduceMotion: Bool) -> Motion? {
        guard let state else { return nil }
        if reduceMotion {
            // A fixed comparison shot. Keep the same viewing angle either side
            // of the authoritative swap, without camera travel, spin or flash.
            let fixed = state.kind == .form ? -Double.pi / 4 : angles(state, t: state.commitTime, torsoHeading: torso,
                                                                      legsHeading: legs).torso
            return Motion(build: state.displayChassis, torso: fixed, legs: fixed)
        }
        let t = Self.bounded(elapsed ?? state.elapsed, 0, state.duration)
        let heading = angles(state, t: t, torsoHeading: torso, legsHeading: legs)
        switch state.kind {
        case .module(let part):
            let stroke = state.moduleMotion(at: t)
            let build = stroke.showsReplacement ? state.after : state.before
            let scale = ChassisGait.modelScale(robot: robot, formScale: build.form.scale)
            var motion = Motion(build: build, torso: heading.torso, legs: heading.legs)
            motion.mechanics = .chassis(state, elapsed: t)
            motion.exchange = ChassisExchange(state,elapsed:t)
            if let cue = motion.exchange, part == .legs || part == .back {
                // Both configurations use the same moving waist height on
                // either side of the swap. Tracks no longer drop the chest.
                let a = LiveMixedHeroFit.datum(state.before)
                let b = LiveMixedHeroFit.datum(state.after)
                let current = cue.incoming ? b:a
                let h = a+(b-a)*cue.carriage-current+(part == .legs ? 1.6*cue.travel : 0)
                motion.lift = CGFloat(ChassisGait.projectedHeight(h,robot:robot,formScale:state.displayForm.scale))
            }
            let shared = Self.keepsCarrier(part: part, old: state.before[part], new: state.after[part])
            // The fan slides out on its own spindle. Pulling the whole chest
            // forward as well would detach both shoulder decks from the arms.
            if stroke.separation > 0 && part != .core {
                for group in Self.groups(part) {
                    let direction = HeroAttachmentMotion.direction(group)
                    let length = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
                    let distance = part == .legs ? 1.62 : shared ? 5.2 : (state.compact ? 9.0 : 12.0)
                    var delta = direction * (distance * stroke.separation / length)
                    delta.z += (shared || part == .legs ? 1 : 3) * stroke.turn
                    let yaw = group == .legs ? heading.legs : heading.torso
                    motion.offsets[group] = HeroAttachmentMotion.project(delta, heading: yaw, scale: scale)
                    if shared || part == .legs {
                        let side = group == .leftArm ? -0.5 : 0.5
                        motion.rotations[group] = SIMD4(1, side, 0.25, (part == .legs ? 0.045 : 0.19) * stroke.turn)
                    } else {
                        // Paired carriers swing out symmetrically and straighten
                        // before the socket closes, leaving the new silhouette clear.
                        let sign = group == .leftArm ? -1.0 : 1.0
                        let yaw = (part == .arms ? 0.38 : 0.72) * stroke.turn
                        motion.rotations[group] = SIMD4(0.4, sign * 0.3, 1, sign * yaw)
                    }
                }
            }
            if state.hasCommitted {
                let glow = 1 - Self.outCubic(Self.segment(t, state.commitTime, state.commitTime + 0.35))
                motion.flash = CGFloat(glow * (state.compact ? 0.10 : 0.22))
            }
            return motion
        case .form:
            var motion = Motion(build: state.displayChassis, torso: heading.torso, legs: heading.legs)
            motion.mechanics = .chassis(state, elapsed: t)
            if state.compact {
                motion.spread = t < state.commitTime ? 0.52 * Self.segment(t, 0.09, 0.32)
                    : 0.52 * (1 - Self.outCubic(Self.segment(t, state.commitTime, 0.7)))
            } else {
                motion.lift = Self.formLift(t)
                if state.hasCommitted {
                    motion.spread = max(0, 0.55 * (1 - Self.outBack(Self.segment(t, 1.62, 2.45))))
                    motion.flash = CGFloat(0.48 * (1 - Self.outCubic(Self.segment(t, 1.6, 2.3))))
                } else {
                    motion.spread = Self.outCubic(Self.segment(t, 0.25, 1.15))
                        * (1.05 - 0.5 * Self.inOutCubic(Self.segment(t, 1.3, state.commitTime)))
                    motion.flash = CGFloat(0.48 * pow(Self.segment(t, 0.7, 1.6), 2))
                }
            }
            let scale = ChassisGait.modelScale(robot: robot, formScale: motion.build.form.scale)
            motion.offsets = HeroAttachmentMotion.spread(motion.spread, torso: heading.torso, legs: heading.legs, scale: scale)
            if !state.compact {
                for group in motion.offsets.keys {
                    let h = Self.modelHash(Double(group.rawValue + 3), 7)
                    let sign = group.rawValue.isMultiple(of: 2) ? 1.0 : -1.0
                    motion.rotations[group] = SIMD4(0.65, (h - 0.5) * 1.5, 0.18, sign * motion.spread * (0.25 + 0.34 * h))
                }
            }
            return motion
        }
    }

    private func angles(_ state: ChassisAssembly, t: Double, torsoHeading: Double, legsHeading: Double) -> (torso: Double, legs: Double) {
        // A form always follows a module. Hand off at the same three-quarter
        // angle and let the silhouette open towards the viewer through the lock.
        let handoff = -Double.pi / 3
        switch state.kind {
        case .form:
            let reveal = Self.inOutCubic(Self.segment(t, 0, state.commitTime))
            let poseUntil = state.demonstrationMove == nil ? 0.78 : 0.885
            let hold = 1 - Self.inOutCubic(Self.segment(t, poseUntil * state.duration, state.duration))
            let target = handoff + reveal * 0.36
            return (Self.turn(torsoHeading, toward: target, progress: hold),
                    Self.turn(legsHeading, toward: target, progress: hold))
        case .module(let part):
            let showAt = state.releaseTime
            let returnAt = state.duration * 0.83
            let enter = Self.inOutCubic(Self.segment(t, 0, showAt))
            let leave = Self.inOutCubic(Self.segment(t, returnAt, state.duration))
            let yaw: Double = switch part {
            case .head: .pi / 2 - 0.35
            case .core: .pi / 2 + 0.30
            case .arms: .pi / 2 - 0.75
            case .legs: state.after.hasBranch(.legs, .g) ? -0.49 : .pi / 2 + 0.60
            case .back:
                if let rear = Self.backYaw[state.after[.back].branch ?? .d], state.after[.back].rank >= 3 {
                    .pi / 2 + rear
                } else {
                    1.5 * .pi - 0.55
                }
            }
            func orient(_ initial: Double) -> Double {
                let shown = Self.turn(initial, toward: -yaw, progress: enter)
                let end = state.before.form != state.after.form ? handoff : initial
                return Self.turn(shown, toward: end, progress: leave)
            }
            return (orient(torsoHeading), orient(legsHeading))
        }
    }

    private static func groups(_ part: ChassisPart) -> [PhaseBlinkGroup] {
        switch part {
        case .core: [.core]
        case .head: [.head]
        case .legs: [.legs]
        case .back: [.back]
        case .arms: [.leftArm, .rightArm]
        }
    }

    private static func formLift(_ t: Double) -> CGFloat {
        CGFloat(12 * outCubic(segment(t, 0.1, 0.9)) * (1 - inOutCubic(segment(t, 1.9, 2.8))))
    }

    private static func keepsCarrier(part: ChassisPart, old: ChassisModule, new: ChassisModule) -> Bool {
        switch part {
        case .core: return true
        case .back: return new.rank >= 3 && new.branch.flatMap { backYaw[$0] } != nil
        case .legs: return old.branch == .c || old.branch == .e || new.branch == .c || new.branch == .e
        case .arms: return old.branch == .c || new.branch == .c
        case .head: return false
        }
    }

    private static let backYaw: [ChassisBranchID: Double] = [.a: 3.10, .b: 2.97, .c: 3.05, .f: 3.07,
                                                            .g: 3.04, .h: 3.01, .i: 3.05, .j: 3.02]

    private static func turn(_ angle: Double, toward target: Double, progress: Double) -> Double {
        angle + atan2(sin(target - angle), cos(target - angle)) * progress
    }

    private static func bounded(_ value: Double, _ minimum: Double, _ maximum: Double) -> Double {
        max(minimum, min(maximum, value))
    }

    private static func segment(_ t: Double, _ a: Double, _ b: Double) -> Double { bounded((t - a) / (b - a), 0, 1) }
    private static func outCubic(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    private static func inOutCubic(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2 }
    private static func outBack(_ t: Double) -> Double { 1 + 2.70158 * pow(t - 1, 3) + 1.70158 * pow(t - 1, 2) }

    private static func modelHash(_ a: Double, _ b: Double) -> Double {
        let hash = sin(a * 127.1 + b * 311.7) * 43_758.5453
        return hash - floor(hash)
    }
}

extension HeroAttachmentMotion {
    static func requiredLiveSockets(for loadout: RobotLoadout) -> Set<String> {
        var anchors = Set<String>()
        for mount in loadout.weapons {
            let slot = mount.slot
            anchors.insert(slot.rawValue)
            switch mount.weapon {
            case .missiles:
                let tubes = mount.evolution == .skyguard ? 2 : [1, 2, 2, 3][mount.stage - 1]
                for tube in 1..<tubes {
                    if let anchor = WeaponMountPort.rocket(tube).sourceAnchor(in: slot) { anchors.insert(anchor) }
                }
            case .flamer where mount.evolution == .supernova:
                anchors.insert(slot.rawValue+"Jet1")
                anchors.insert(slot.rawValue+"Jet2")
            case .cryo where mount.evolution == .cryofork || mount.evolution == .zero:
                let port = WeaponMountPort.cryoAux(fork: mount.evolution == .cryofork)
                if let anchor = port.sourceAnchor(in:slot) { anchors.insert(anchor) }
            case .volt where mount.evolution == .triad:
                anchors.insert(slot.rawValue + "VoltL")
                anchors.insert(slot.rawValue + "VoltR")
            case .beltgun where mount.evolution == .crossbelt || (mount.evolution == nil && mount.level >= 7):
                for barrel in 0..<2 {
                    if let anchor = WeaponMountPort.belt(barrel).sourceAnchor(in: slot) { anchors.insert(anchor) }
                }
            default:
                break
            }
        }
        return anchors
    }
}
