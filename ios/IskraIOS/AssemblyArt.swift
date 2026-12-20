import Foundation
import IskraCore
import SpriteKit
import UIKit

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

    /// One set of pivots and locks for the close-up and the shorter workshop preview.
    static func install(_ stage: WeaponFitting, on pose: inout LiveHeroMeshPresentation.Pose,
                        scale: Double, heavyArms: Bool) {
        pose.isFitting = true
        pose.attachmentOffsets = [:]
        pose.assemblyStroke = AssemblyStroke.installation(stage)
        pose.fittingMaterial = stage.materialProgress
        pose.fittingPart = stage.attachmentKey
        // Authored pitches of workshop-limbs.js, at rest with a tool fitted.
        let slot = stage.mount.slot
        let liftEmptyHand = !stage.quiet && (slot == .armL || slot == .armR) && stage.loadout[slot] == nil
        pose.receivingArmPitch = liftEmptyHand ? (heavyArms ? 0.98 : 1.24) : nil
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
        pose.attachmentMargin = ceil(24 * scale)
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
                let ratio: Double = group == .core ? 0.23 : 0.61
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

/// Drives the combat mesh through the fitting sequence and draws instrumentation
/// over the actual projected sockets. The battle scene owns the single hero rig.
@MainActor
final class AssemblyArt: SKNode {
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
    }

    private static let accent = UIColor.iskra(0x46E3FF)
    private let robot: RobotID
    private let scan = SKShapeNode()
    private let scanCore = SKShapeNode()
    private let guides = SKShapeNode()
    private let jointGuides = SKShapeNode()
    private let socketField = SKShapeNode()
    private let socketKeys = SKShapeNode()
    private let seal = SKShapeNode()
    private let track = SKShapeNode()
    private let flecks = SKShapeNode()
    private let whiteTips = SKShapeNode()
    private let orbits = [0x46E3FF, 0xB4F7FF].map { tint in
        let ring = SKShapeNode()
        ring.strokeColor = UIColor.iskra(UInt32(tint))
        ring.lineWidth = 0.9
        ring.blendMode = .add
        return ring
    }
    private let orbitHalos = [0x46E3FF, 0xB4F7FF].map { tint in
        let ring = SKShapeNode()
        ring.strokeColor = UIColor.iskra(UInt32(tint))
        ring.lineWidth = 3.2
        ring.blendMode = .add
        return ring
    }
    let speedLines = SKShapeNode()
    private(set) var installationAnchor: CGPoint?

    init(robot: RobotID) {
        self.robot = robot
        super.init()
        isHidden = true
        scan.strokeColor = Self.accent
        scan.lineWidth = 2.8
        scanCore.strokeColor = .iskra(0xA0F5FF)
        scanCore.lineWidth = 0.6
        guides.strokeColor = Self.accent
        guides.lineWidth = 0.8
        jointGuides.strokeColor = .iskra(0x9FDCFF)
        jointGuides.lineWidth = 0.75
        socketField.strokeColor = Self.accent
        socketField.lineWidth = 2.1
        socketKeys.strokeColor = .iskra(0xEAF6FF)
        socketKeys.lineWidth = 0.64
        seal.strokeColor = .iskra(0xEAF6FF)
        seal.lineWidth = 0.85
        track.strokeColor = Self.accent
        track.lineWidth = 0.7
        flecks.strokeColor = .iskra(0x71DFFE)
        flecks.lineWidth = 0.89
        whiteTips.strokeColor = .iskra(0xE7FCFF)
        whiteTips.lineWidth = 1.07
        speedLines.fillColor = .iskra(0xEAF6FF)
        speedLines.lineWidth = 0
        speedLines.zPosition = 94
        speedLines.isHidden = true
        for node in [scan, scanCore, guides, jointGuides, socketField, socketKeys, seal, track, flecks, whiteTips] {
            node.blendMode = .add
            node.zPosition = 12
            addChild(node)
        }
        for orbit in orbitHalos + orbits {
            orbit.zPosition = -0.5
            addChild(orbit)
        }
    }

    required init?(coder: NSCoder) { nil }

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
            let shared = Self.keepsCarrier(part: part, old: state.before[part], new: state.after[part])
            // The fan slides out on its own spindle. Pulling the whole chest
            // forward as well would detach both shoulder decks from the arms.
            if stroke.separation > 0 && part != .core {
                for group in Self.groups(part) {
                    let direction = HeroAttachmentMotion.direction(group)
                    let length = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
                    let distance = shared ? 6.0 : (state.compact ? 13.0 : 17.0)
                    var delta = direction * (distance * stroke.separation / length)
                    delta.z += (shared ? 1 : 3) * stroke.turn
                    let yaw = group == .legs ? heading.legs : heading.torso
                    motion.offsets[group] = HeroAttachmentMotion.project(delta, heading: yaw, scale: scale)
                    if shared {
                        let side = group == .leftArm ? -0.5 : 0.5
                        motion.rotations[group] = SIMD4(1, side, 0.25, 0.19 * stroke.turn)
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

    func render(_ state: ChassisAssembly?, elapsed: Double?, heroAt: CGPoint, motion: Motion?,
                sockets: [String: CGPoint], weapon: WeaponFitting?) {
        installationAnchor = nil
        guard (state != nil && motion != nil) || weapon != nil else {
            isHidden = true
            return
        }
        isHidden = false
        for node in [scan, scanCore, guides, jointGuides, socketField, socketKeys, seal, track, flecks, whiteTips] { node.isHidden = true }
        for orbit in orbitHalos + orbits { orbit.isHidden = true }
        if let weapon {
            let slot = weapon.mount.slot.rawValue
            guard let seat = sockets["fixed_" + slot] ?? sockets["socket_" + slot] ?? sockets[slot] else { return }
            installationAnchor = seat
            guard !weapon.quiet else { return }
            // On a wrist the socket stays on the arm while the tool moves.
            // Track the gap between the painted points so the guides do not
            // bracket the chest when the hand is viewed across the robot.
            var focus = seat
            let wrist = weapon.mount.slot == .armL || weapon.mount.slot == .armR
            if wrist, let tip = sockets[slot] {
                let dx = tip.x - seat.x, dy = tip.y - seat.y
                let weight = CGFloat(weapon.extensionAmount) * min(0.35, 6.5 / max(1, hypot(dx, dy)))
                focus = CGPoint(x: seat.x + dx * weight, y: seat.y + dy * weight)
            }
            if let joint = sockets["docking_" + slot], weapon.replacesPayload {
                let x = joint.x-seat.x, y = joint.y-seat.y
                let span = hypot(x,y)
                if span > 3 && weapon.guideOpacity > 0 {
                    let rails = CGMutablePath()
                    for side in [CGFloat(-1), 1] {
                        let reach = side * min(1.7, span * 0.22) / span
                        rails.move(to: CGPoint(x: seat.x - y*reach, y: seat.y + x*reach))
                        rails.addLine(to: CGPoint(x: joint.x - y*reach, y: joint.y + x*reach))
                    }
                    track.path = rails
                    track.alpha = CGFloat(weapon.guideOpacity) * 0.56
                    track.zPosition = 2.4
                    track.isHidden = false
                    focus = CGPoint(x: seat.x + x*0.51, y: seat.y + y*0.51)
                }
            }
            if let stroke = AssemblyStroke.installation(weapon) {
                lockSparks([seat], phase: stroke.spark, scale: weapon.replacesPayload ? 1 : 0.64)
            }
            wakeMatchingTools(weapon, sockets: sockets)
            drawSocket(at: [focus], scale: weapon.replacesPayload && !wrist ? 0.92 : 0.77,
                       progress: weapon.lockProgress, alpha: CGFloat(weapon.guideOpacity), depth: 0)
            return
        }
        guard let state, let motion else { return }
        let t = Self.bounded(elapsed ?? state.elapsed, 0, state.duration)
        let scale = CGFloat(ChassisGait.modelScale(robot: robot, formScale: state.displayForm.scale))
        let raised = CGPoint(x: heroAt.x, y: heroAt.y + motion.lift)
        let axis = CGPoint(x: raised.x, y: raised.y + 23 * scale)
        var displaced: [PhaseBlinkGroup: CGPoint] = [:]
        displaced[.core] = sockets["part_core"]
        displaced[.legs] = sockets["part_legs"]
        displaced[.head] = sockets["part_head"]
        displaced[.back] = sockets["part_back"]
        displaced[.leftArm] = sockets["jL"] ?? sockets["socket_armL"]
        displaced[.rightArm] = sockets["jR"] ?? sockets["socket_armR"]
        switch state.kind {
        case .module(let part):
            let points = Self.groups(part).compactMap { displaced[$0] }
            installationAnchor = points.last ?? axis
            lockSparks(points.isEmpty ? [axis] : points, phase: AssemblyStroke.chassis(state, elapsed: t).spark, scale: scale)
            renderModule(state: state, t: t, hero: heroAt, anchors: points.isEmpty ? [axis] : points,
                         scale: scale, depth: 0)
        case .form:
            installationAnchor = displaced[.core] ?? axis
            guard !state.compact else { return }
            if motion.spread > 0.05 {
                var seated = displaced
                let ratio = CGFloat(state.displayForm.scale / motion.build.form.scale)
                for (group, delta) in motion.offsets {
                    if let point = displaced[group] {
                        seated[group] = CGPoint(x: point.x - CGFloat(delta.x) * ratio, y: point.y - CGFloat(delta.y) * ratio)
                    }
                }
                let alpha = CGFloat(min(1, motion.spread * 1.4)) * (1 - 0.7 * motion.flash)
                drawFormGuides(pivots: seated, displaced: displaced, depth: 0, alpha: alpha)
            }
            renderForm(state, t: t, raised: raised, axis: axis, scale: scale, white: motion.flash, depth: 0)
        }
    }

    func renderSpeedLines(speed: CGFloat, time: Double, size: CGSize) {
        speedLines.isHidden = speed <= 0.01
        guard !speedLines.isHidden else { return }
        let rim = hypot(size.width, size.height) / 2
        // Stable bearings and continuous travel avoid the random edge shimmer
        // of a new set of white rays on every other display frame.
        let path = CGMutablePath()
        for index in 0..<18 {
            let phase = (time * 1.85 + Double(index) * 0.618).truncatingRemainder(dividingBy: 1)
            let angle = CGFloat(index) * 2 * .pi / 18 + 0.10
            let start = rim * (0.56 + CGFloat(phase) * 0.45)
            let end = start + rim * 0.21
            let width = CGFloat(0.0038 * sin(.pi * phase))
            path.move(to: CGPoint(x: cos(angle - width) * start, y: sin(angle - width) * start))
            path.addLine(to: CGPoint(x: cos(angle) * end, y: sin(angle) * end))
            path.addLine(to: CGPoint(x: cos(angle + width) * start, y: sin(angle + width) * start))
            path.closeSubpath()
        }
        speedLines.path = path
        speedLines.alpha = min(1, 0.17 * speed)
    }

    private func renderModule(state: ChassisAssembly, t: Double, hero: CGPoint,
                              anchors: [CGPoint], scale: CGFloat, depth: CGFloat) {
        let removeAt = state.releaseTime
        let installAt = state.compact ? 0.20 : 0.60
        if t < removeAt {
            drawScan(at: hero, scale: scale, progress: t / removeAt, depth: depth)
            return
        }
        // Show only the mounting point on the rig. The HUD carries the rank.
        let grip = state.moduleMotion(at: t).lockProgress
        let gate = Self.segment(t, removeAt, installAt) * (1 - Self.segment(t, state.commitTime, state.commitTime + 0.17))
        let span: CGFloat = anchors.count == 2 ? 0.82 : 1.12
        drawSocket(at: anchors, scale: scale * span, progress: grip,
                   alpha: CGFloat(gate * (state.compact ? 0.76 : 0.96)), depth: depth)
        if state.hasCommitted {
            let glow = 1 - Self.outCubic(Self.segment(t, state.commitTime, state.commitTime + 0.35))
            drawSeal(at: anchors, radius: 11 * scale * span, alpha: CGFloat(glow * (state.compact ? 0.46 : 0.76)), depth: depth)
        }
    }

    private func renderForm(_ state: ChassisAssembly, t: Double, raised: CGPoint, axis: CGPoint,
                            scale: CGFloat, white: CGFloat, depth: CGFloat) {
        if t >= 0.3, t < state.commitTime {
            for (index, orbit) in orbits.enumerated() {
                let i = CGFloat(index)
                let r = (34 + i * 8) * scale, h = (12 + i * 3) * scale
                let path = CGPath(ellipseIn: CGRect(x: -r, y: -h, width: 2 * r, height: 2 * h), transform: nil)
                let spin = CGFloat(t * (1.5 + Double(index)) * (index.isMultiple(of: 2) ? 1 : -1))
                let fade = CGFloat(Self.segment(t, 0.3, 0.6))
                let halo = orbitHalos[index]
                for ring in [halo, orbit] {
                    ring.path = path
                    ring.position = CGPoint(x: raised.x, y: raised.y + 6)
                    ring.zRotation = spin
                    ring.zPosition = depth - 0.2
                    ring.isHidden = false
                }
                orbit.alpha = fade * 0.56
                halo.alpha = fade * (0.07 + CGFloat(white) * 0.15)
            }
        }
        if state.hasCommitted { drawSeal(at: [axis], radius: 27 * scale, alpha: white, depth: depth) }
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

    private func drawScan(at point: CGPoint, scale: CGFloat, progress: Double, depth: CGFloat) {
        let y = point.y + (58 - 58 * CGFloat(progress)) * scale
        let path = CGMutablePath()
        path.move(to: CGPoint(x: point.x - 32 * scale, y: y))
        path.addLine(to: CGPoint(x: point.x + 32 * scale, y: y))
        scan.path = path
        scanCore.path = path
        scan.zPosition = depth + 3
        scanCore.zPosition = depth + 3.1
        scan.alpha = 0.29
        scanCore.alpha = 0.88
        scan.isHidden = false
        scanCore.isHidden = false
    }

    /// One bright impulse at the coupling, followed by short cooling streaks.
    /// No emitters or texture generation on a per-particle basis.
    /// Short ticks at the real emitters. Do not draw a line through the
    /// robot between two mounted tools. Reuse the two idle scanner nodes.
    private func wakeMatchingTools(_ fitting: WeaponFitting, sockets: [String: CGPoint]) {
        guard fitting.progress > 0.57, fitting.progress < 0.83, !fitting.wakeSequence.isEmpty else { return }
        let rays = CGMutablePath()
        var strength: CGFloat = 0
        for slot in fitting.wakeSequence {
            guard let wave = fitting.wake(at: slot), wave.brightness > 0.025,
                  let tip = sockets[slot.rawValue] ?? sockets["socket_" + slot.rawValue] else { continue }
            let gain = CGFloat(wave.brightness)
            strength = max(strength, gain)
            let inner = 2.5 + 6.1 * CGFloat(wave.phase)
            for i in 0..<6 {
                let t = CGFloat(i) * .pi / 3 + .pi / 6
                let x = cos(t), y = sin(t) * 0.82
                let outer = inner + (i.isMultiple(of: 3) ? 5.1 : 3.2) * gain
                rays.move(to: CGPoint(x: tip.x + inner*x, y: tip.y + inner*y))
                rays.addLine(to: CGPoint(x: tip.x + outer*x, y: tip.y + outer*y))
            }
        }
        guard strength > 0 else { return }
        for node in [scan, scanCore] {
            node.isHidden = false
            node.path = rays
            node.alpha = node === scan ? strength * 0.34 : strength
            node.zPosition = node === scan ? 2.9 : 3
        }
    }

    private func lockSparks(_ positions: [CGPoint], phase: Double, scale: CGFloat) {
        guard phase > 0, phase < 1 else { return }
        let trails = CGMutablePath(), tips = CGMutablePath()
        let t = CGFloat(phase)
        for (index, point) in positions.enumerated() {
            for i in 0..<10 {
                let angle = CGFloat(i) * 2.399963 + CGFloat(index) * 0.8
                let size = (14 + CGFloat(i * 7 % 13)) * scale
                func project(_ u: CGFloat) -> CGPoint {
                    let along = size * (0.13 + u * (1.72 - 0.85 * u))
                    return CGPoint(x: point.x + cos(angle) * along,
                                   y: point.y + sin(angle) * along * 0.77 + size * u * (0.46 - 0.73 * u))
                }
                let p = project(t)
                trails.move(to: project(max(0,t-0.18)))
                trails.addLine(to: p)
                tips.move(to: project(max(0,t-0.066)))
                tips.addLine(to: p)
            }
        }
        flecks.path = trails
        whiteTips.path = tips
        for node in [flecks, whiteTips] {
            node.alpha = min(1, (1-t) * 1.85)
            node.zPosition = 3.4
            node.isHidden = false
        }
    }

    private func drawSocket(at seats: [CGPoint], scale: CGFloat, progress: Double, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let marks = CGMutablePath()
        let x = CGFloat(12 - 5 * progress) * scale
        let y = x * 0.77
        let tooth = x * 0.34
        for seat in seats {
            for sign in [CGFloat(-1), 1] {
                for edge in [CGFloat(-1), 1] {
                    let corner = CGPoint(x: seat.x + sign * x, y: seat.y + edge * y)
                    marks.move(to: CGPoint(x: corner.x - sign * tooth, y: corner.y))
                    marks.addLine(to: corner)
                    marks.addLine(to: CGPoint(x: corner.x, y: corner.y - edge * tooth))
                }
            }
        }
        socketField.path = marks
        socketField.alpha = alpha * 0.26
        socketField.zPosition = depth + 2.8
        socketField.isHidden = false
        socketKeys.path = marks
        socketKeys.alpha = alpha * 0.95
        socketKeys.zPosition = depth + 2.9
        socketKeys.isHidden = false
    }

    private func drawFormGuides(pivots: [PhaseBlinkGroup: CGPoint], displaced: [PhaseBlinkGroup: CGPoint],
                                depth: CGFloat, alpha: CGFloat) {
        let dashes = CGMutablePath()
        let joints = CGMutablePath()
        for group in PhaseBlinkGroup.allCases {
            guard let start = pivots[group], let end = displaced[group] else { continue }
            let x = end.x - start.x, y = end.y - start.y
            let length = hypot(x, y)
            guard length >= 2 else { continue }
            for step in stride(from: CGFloat(0), to: length, by: 4.5) {
                let dashEnd = min(length, step + 2.4)
                dashes.move(to: CGPoint(x: start.x + x * step / length, y: start.y + y * step / length))
                dashes.addLine(to: CGPoint(x: start.x + x * dashEnd / length, y: start.y + y * dashEnd / length))
            }
            joints.addEllipse(in: CGRect(x: start.x - 1.2, y: start.y - 1.2, width: 2.4, height: 2.4))
        }
        guides.path = dashes
        guides.alpha = alpha * 0.57
        guides.zPosition = depth + 2.0
        guides.isHidden = false
        jointGuides.path = joints
        jointGuides.alpha = alpha * 0.81
        jointGuides.zPosition = depth + 2.1
        jointGuides.isHidden = false
    }

    private func drawSeal(at points: [CGPoint], radius: CGFloat, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let path = CGMutablePath()
        for p in points {
            path.addEllipse(in: CGRect(x: p.x - radius, y: p.y - radius * 0.44, width: radius * 2, height: radius * 0.88))
        }
        seal.path = path
        seal.zPosition = depth + 3
        seal.alpha = alpha
        seal.isHidden = false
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
