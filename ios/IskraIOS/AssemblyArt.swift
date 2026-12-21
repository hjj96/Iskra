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
        var exchange: ChassisExchange?
    }

    private static let accent = UIColor.iskra(0x46E3FF)
    private let robot: RobotID
    private let startup = StartupArt()
    private let scan = SKShapeNode()
    private let scanCore = SKShapeNode()
    private let guides = SKShapeNode()
    private let jointGuides = SKShapeNode()
    private let transferLight = SKSpriteNode(texture: SKTexture(imageNamed: "hive-core-soft-glow"))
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
        transferLight.color = .iskra(0x56DBFF)
        transferLight.colorBlendFactor = 1
        transferLight.blendMode = .add
        transferLight.zPosition = -0.75
        addChild(transferLight)
        socketField.strokeColor = Self.accent
        socketField.lineWidth = 2.1
        socketKeys.strokeColor = .iskra(0xEAF6FF)
        socketKeys.lineWidth = 0.48
        seal.strokeColor = .iskra(0xEAF6FF)
        seal.lineWidth = 0.85
        track.strokeColor = Self.accent
        track.lineWidth = 0.7
        flecks.strokeColor = .iskra(0x71DFFE)
        flecks.lineWidth = 0.53
        whiteTips.strokeColor = .iskra(0xE7FCFF)
        whiteTips.lineWidth = 0.63
        startup.zPosition = 1.8
        addChild(startup)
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

    func render(_ state: ChassisAssembly?, elapsed: Double?, heroAt: CGPoint, motion: Motion?,
                sockets: [String: CGPoint], weapon: WeaponFitting?, loadout: RobotLoadout?, viewport: CGRect) {
        startup.isHidden = true
        transferLight.isHidden = true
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
                    track.alpha = CGFloat(weapon.guideOpacity) * 0.36
                    track.zPosition = -0.02
                    track.isHidden = false
                    focus = CGPoint(x: seat.x + x*0.51, y: seat.y + y*0.51)
                }
            }
            if let stroke = AssemblyStroke.installation(weapon) {
                lockSparks([seat], phase: min(1, stroke.spark * 1.54), scale: weapon.replacesPayload ? 0.86 : 0.54)
            }
            wakeMatchingTools(weapon, sockets: sockets)
            startup.render(weapon, at: seat, sockets: sockets, viewport: viewport)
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
            var contacts = points.isEmpty ? [axis] : points
            if part == .legs {
                // Pick the two visible pivots on the active drive. Tail
                // links and a sole nozzle only have one coupling.
                for keys in [["kneeL","kneeR"],["trackL","trackR"],["kneeL1","kneeR1"],
                             ["jetL","jetR"],["gimbal"],["snakeJoint0"]] {
                    let pair = keys.compactMap { sockets[$0] }
                    if pair.count == keys.count { contacts = pair; break }
                }
            }
            lockSparks(contacts, phase: AssemblyStroke.chassis(state, elapsed: t).spark,
                       scale: scale * (contacts.count > 1 ? 0.53 : 0.76))
            var brackets = contacts
            var clarity: CGFloat = 1
            if let cue = motion.exchange, !state.compact {
                let transfer = CGFloat(cue.travel)
                // As the old drive folds up, both moving points converge on
                // the one waist bearing shared by all chassis. Hide the
                // callipers through the seam, including a change in count.
                if part == .legs, let root = displaced[.legs] {
                    let hub = sockets["waist"] ?? CGPoint(x: root.x, y: root.y + 5.2 * scale)
                    brackets = contacts.map { p in
                        CGPoint(x:p.x+(hub.x-p.x)*transfer, y:p.y+(hub.y-p.y)*transfer)
                    }
                    drawTransfer(origin:hub, direction:CGPoint(x:0,y:-1),
                                 cue:cue, scale:scale, span:10.3)
                } else if part == .head, let joint = sockets["neck"],
                          let d = motion.offsets[.head] {
                    // The display point of a helmet is on its optic.
                    // The centre of its spindle is the actual neck joint.
                    let x = sockets["waist"]?.x ?? heroAt.x
                    let origin = CGPoint(x:x, y:joint.y-CGFloat(d.y)-0.58*scale)
                    let dx = joint.x-origin.x, dy = joint.y-origin.y
                    let length = max(0.1,hypot(dx,dy))
                    drawTransfer(origin:origin, direction:CGPoint(x:dx/length,y:dy/length),
                                 cue:cue, scale:scale, span:Double(length/scale))
                    brackets = [CGPoint(x:joint.x,y:joint.y+3.46*scale)]
                    installationAnchor = joint
                } else if part == .core, let hub = sockets["reactor"] ?? displaced[.core] {
                    transferLight.position = hub
                    transferLight.size = CGSize(width:21*scale,height:21*scale)
                    transferLight.alpha = transfer*0.52
                    transferLight.isHidden = false
                    // The slide stays on the arm while its cover opens,
                    // including when either side carries a heavy weapon.
                    let piston = CGMutablePath()
                    for side in ["L","R"] {
                        guard loadout?[side == "L" ? .shL:.shR] != nil,
                              let joint = sockets["j"+side], let socket = sockets["socket_sh"+side] else { continue }
                        piston.move(to:joint)
                        piston.addLine(to:socket)
                    }
                    guides.path = piston
                    guides.alpha = transfer*0.66
                    guides.zPosition = -0.5
                    guides.isHidden = false
                } else if part == .back, let a = sockets["jL"], let b = sockets["jR"] {
                    let mount = CGPoint(x:(a.x+b.x)*0.5,y:(a.y+b.y)*0.5)
                    drawTransfer(origin:mount, direction:CGPoint(x:0,y:-1),
                                 cue:cue, scale:scale, span:5.8)
                    brackets = [CGPoint(x:mount.x, y:mount.y-2.6*scale)]
                }
                clarity = max(0, 1 - transfer * (part == .arms ? 0.3 : 1.35))
            }
            renderModule(state: state, t: t, hero: heroAt, anchors: brackets,
                         clarity: clarity, scale: scale, depth: 0)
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

    /// Light travels down the flats of the coupling, from the stationary
    /// bearing to the moving socket. Both collars share one rotating shaft.
    private func drawTransfer(origin: CGPoint, direction: CGPoint, cue: ChassisExchange,
                              scale: CGFloat, span: Double) {
        let v = CGFloat(cue.travel)
        guard v > 0.14 else { return }
        let power = (v - 0.14) / 0.86
        let travel = CGFloat(span) * scale * (0.32 + 0.66 * power)
        let radius: CGFloat = (cue.part == .legs ? 3.9 : 2.85) * scale
        let phase = CGFloat(cue.carriage) * (.pi * 0.96)
        func point(_ axial: CGFloat, _ angle: CGFloat, _ size: CGFloat) -> CGPoint {
            let r = radius * size
            let z = axial * travel + sin(angle) * r * 0.408
            let x = cos(angle) * r
            return CGPoint(x:origin.x+direction.x*z+direction.y*x,
                           y:origin.y+direction.y*z-direction.x*x)
        }
        let wire = CGMutablePath(), contact = CGMutablePath()
        func section(_ a: CGFloat, _ b: CGFloat, _ ra: CGFloat, _ rb: CGFloat, _ heat: CGFloat) {
            for j in 0..<6 {
                let t = phase + CGFloat(j) * .pi / 3
                let h = t + .pi/3
                let x = point(a,t,ra), y = point(b,t,rb)
                let leading = (cue.part == .legs ? -1.0 : 1.0) * sin(t + .pi/6)
                if leading > -0.10 {
                    wire.move(to:x)
                    wire.addLine(to:y)
                    wire.addLine(to:point(b,h,rb))
                    wire.addLine(to:point(a,h,ra))
                    if heat > 0 {
                        contact.move(to:y)
                        contact.addLine(to:point(b,h,rb))
                    }
                }
            }
        }
        let lock = 0.24 + 0.58 * (1 - CGFloat(cue.carriage))
        section(-0.19,0.28,1.08,0.98,1)
        section(0.28,0.86,0.55,0.55,0)
        section(0.82,1,0.75,0.51,1)
        let from = point(0.15,0,0), to = point(1.02,0,0)
        wire.move(to:from); wire.addLine(to:to)
        contact.move(to:point(lock,0,0))
        contact.addLine(to:point(lock+0.29,0,0))
        guides.path = wire
        guides.alpha = power * 0.41
        guides.zPosition = -0.48
        guides.isHidden = false
        jointGuides.path = contact
        jointGuides.alpha = power * 0.84
        jointGuides.zPosition = -0.46
        jointGuides.isHidden = false
        transferLight.position = point(lock,0,0)
        transferLight.size = CGSize(width:radius*8.15, height:radius*8.15)
        transferLight.alpha = power * 0.53
        transferLight.isHidden = false
    }

    private func renderModule(state: ChassisAssembly, t: Double, hero: CGPoint,
                              anchors: [CGPoint], clarity: CGFloat, scale: CGFloat, depth: CGFloat) {
        let removeAt = state.releaseTime
        let installAt = state.compact ? 0.20 : 0.60
        if t < removeAt {
            drawScan(at: hero, scale: scale, progress: t / removeAt, depth: depth)
            return
        }
        // Show only the mounting point on the rig. The HUD carries the rank.
        let grip = state.moduleMotion(at: t).lockProgress
        let gate = Self.segment(t, removeAt, installAt) * (1 - Self.segment(t, state.commitTime, state.commitTime + 0.17))
        let span: CGFloat = anchors.count == 2 ? 0.59 : 0.88
        drawSocket(at: anchors, scale: scale * span, progress: grip,
                   alpha: clarity * CGFloat(gate * (state.compact ? 0.58 : 0.72)), depth: depth)
        if state.hasCommitted {
            let glow = 1 - Self.outCubic(Self.segment(t, state.commitTime, state.commitTime + 0.35))
            drawSeal(at: anchors, radius: 7.6 * scale * span, alpha: CGFloat(glow * (state.compact ? 0.46 : 0.76)), depth: depth)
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
        for side in [CGFloat(-1), 1] {
            let outer = point.x + side * 26 * scale
            let length = (3.4 + 3.2 * CGFloat(sin(progress * .pi))) * scale
            path.move(to: CGPoint(x: outer, y: y + 1.9 * scale))
            path.addLine(to: CGPoint(x: outer, y: y))
            path.addLine(to: CGPoint(x: outer - side * length, y: y))
        }
        scan.path = path
        scanCore.path = path
        scan.zPosition = depth + 3
        scanCore.zPosition = depth + 3.1
        scan.alpha = 0.22 * CGFloat(sin(progress * .pi))
        scanCore.alpha = 0.64 * CGFloat(sin(progress * .pi))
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
            for i in 0..<(positions.count > 1 ? 6 : 9) {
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
        let radius = CGFloat(10.3 - 5.4 * progress) * scale
        // Short opposed locking arcs projected onto the mounting plane.
        // Leave the actual coupling unobstructed, even in a close shot.
        for seat in seats {
            for sign in [CGFloat(-1), 1] {
                for step in -5...5 {
                    let a = CGFloat(step)*0.129
                    let point = CGPoint(x:seat.x+sign*radius*cos(a), y:seat.y+radius*0.68*sin(a))
                    if step == -5 { marks.move(to:point) } else { marks.addLine(to:point) }
                }
                marks.move(to:CGPoint(x:seat.x+sign*radius*1.07,y:seat.y))
                marks.addLine(to:CGPoint(x:seat.x+sign*radius*1.25,y:seat.y))
            }
        }
        socketField.path = marks
        socketField.alpha = alpha * 0.26
        socketField.zPosition = depth - 0.82
        socketField.isHidden = false
        socketKeys.path = marks
        socketKeys.alpha = alpha * 0.95
        socketKeys.zPosition = depth - 0.79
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
        seal.zPosition = depth - 0.32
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

/// One animated self-test at the emitter. All lengths are in the same world
/// coordinates as the posed anchors, so the camera can keep moving. This is
/// light only and creates no projectile, aim point or damage event.
@MainActor
private final class StartupArt: SKNode {
    private let halo = SKSpriteNode(texture: DetonationArt.bloom)
    private let contour = SKShapeNode()
    private let metal = SKShapeNode()
    private let light = SKShapeNode()
    private let sparks = SKShapeNode()
    private let flame = FlameStreamArt()

    override init() {
        super.init()
        name = "tool-self-test"
        halo.blendMode = .add
        halo.colorBlendFactor = 1
        addChild(halo)
        for (i, node) in [contour, metal, light, sparks].enumerated() {
            node.lineCap = .round
            node.lineJoin = .round
            node.lineWidth = 0
            node.blendMode = node === metal ? .alpha : .add
            node.zPosition = 0.01 * CGFloat(i + 1)
            addChild(node)
        }
        flame.zPosition = 0.05
        addChild(flame)
    }
    required init?(coder: NSCoder) { nil }

    func render(_ fit: WeaponFitting, at seat: CGPoint, sockets: [String: CGPoint], viewport: CGRect) {
        let key = fit.mount.slot.rawValue
        guard let check = fit.startup, let muzzle = sockets[key] else { return }
        let nozzle = fit.mount.weapon == .beltgun ? sockets[key + "Belt0"] ?? muzzle : muzzle
        let t = CGFloat(check.progress)
        let gain = CGFloat(check.brightness)
        let luminous: UIColor = switch check.signature {
        case .arc: .iskra(0x937CFF)
        case .ice: .iskra(0x52BFFF)
        case .fire: .iskra(0xFF7027)
        case .recoil, .salvo: .iskra(0xFFA72D)
        case .swarm: .iskra(0x59F5BD)
        case .field, .plasma, .cutter: .iskra(0x50E3FF)
        }
        var vector = CGPoint(x: nozzle.x - seat.x, y: nozzle.y - seat.y)
        if check.signature == .salvo { vector = CGPoint(x: 0, y: 1) }
        let length = hypot(vector.x, vector.y)
        let axis = length > 0.1 ? CGPoint(x: vector.x / length, y: vector.y / length) : CGPoint(x: 0, y: 1)
        let room = axis.x > 0 ? viewport.maxX - nozzle.x : nozzle.x - viewport.minX
        let space = room / max(0.05, abs(axis.x))
        let s = min(CGFloat(check.scale), max(0.24, (space - 1.2) / 18))
        let power = CGFloat(check.pressure)
        let body = CGMutablePath(), heart = CGMutablePath(), filings = CGMutablePath()
        let wires = CGMutablePath()
        func point(_ travel: CGFloat, _ side: CGFloat, from p: CGPoint) -> CGPoint {
            CGPoint(x: p.x + s * (axis.x*travel - axis.y*side),
                    y: p.y + s * (axis.y*travel + axis.x*side))
        }
        func path(_ points: [CGPoint], on target: CGMutablePath, close: Bool = false) {
            guard let first = points.first else { return }
            target.move(to: first)
            for x in points.dropFirst() { target.addLine(to: x) }
            if close { target.closeSubpath() }
        }
        func prism(_ base: CGFloat, _ out: CGFloat, _ width: CGFloat, _ side: CGFloat, from p: CGPoint) {
            let neck = base + (out-base)*0.35
            let a = point(base, side*0.48, from: p)
            let b = point(neck, side*0.76 + width, from: p)
            let c = point(out, side, from: p)
            let d = point(neck, side*0.76 - width, from: p)
            path([a,b,c,d], on: body, close: true)
            path([a,point(neck,side*0.76+width*0.52,from:p),c,
                  point(neck,side*0.76-width*0.18,from:p)], on: heart, close: true)
        }

        isHidden = false
        flame.isHidden = true
        var center = nozzle
        switch check.signature {
        case .fire:
            let end = point(14, 0, from: nozzle)
            flame.isHidden = false
            flame.render(from: nozzle, to: end, radius: Double(2.45*s), age: 0.34*Double(t),
                         emissionDuration: 0.18, sizeScale: 0.35*s, seed: 145 + fit.mount.level,
                         reduceMotion: false, rate: 64, cone: 0.36, lifetime: 0.16)
        case .arc:
            // Volt's fork bridges two real electrodes. A single terminal
            // discharges along a short split return path outside the barrel.
            let left = sockets[key + "VoltL"] ?? nozzle
            let right = sockets[key + "VoltR"] ?? point(13, 0, from: nozzle)
            for i in 0...1 {
                let arc = DischargeArt(start: left, end: right, seed: 915+i, progress: t,
                                       strength: 0.59, quiet: false, crowded: false)
                let filament = arc.conductor.enumerated().map { j, p in
                    let u = CGFloat(j) / CGFloat(max(1,arc.conductor.count - 1))
                    let side = (i == 0 ? -1.0 : 1.0) * sin(u * .pi)
                    return point(0, side * (1.3 + power*1.6), from: p)
                }
                path(filament, on: wires)
                path(filament, on: filings)
            }
        case .plasma:
            let span = 5 + 12 * power
            prism(-0.2,span,1.43,0,from:nozzle)
            for sign in [CGFloat(-1), 1] {
                let r = 2.5 + t*13, d = sign * (2.1 + 0.4*t)
                path([point(r-2*gain,d*0.9,from:nozzle),point(r,d,from:nozzle)], on:filings)
            }
        case .ice:
            prism(-0.35,4 + 8.8 * power,1.64,0,from:nozzle)
            // Facets bloom from the two jaws, then break free in the draft.
            for sign in [CGFloat(-1), 1] {
                let lag = sign < 0 ? t * 0.81 : t
                let base = 1.1 + 8 * lag * lag
                prism(base,base + 5.3*gain,1.18*gain,sign*(3.28+2*lag),from:nozzle)
                prism(5+10*lag,6.9+10*lag,0.42,sign*(1.9+2*lag),from:nozzle)
            }
        case .recoil:
            let belt = fit.mount.weapon == .beltgun
            let pressure: CGFloat = belt ? 0.64 : 1
            let knot = point((0.2 + t) * 2.3, 0, from:nozzle)
            let reach = (1.7 + power*7.9)*pressure
            let flare = 2.7*pressure
            let fan = [knot, point(reach*0.22,-flare,from:knot),
                       point(reach*0.72,-flare*0.82,from:knot), point(reach,0,from:knot),
                       point(reach*0.52,flare,from:knot), point(reach*0.2,flare*0.75,from:knot)]
            path(fan, on:body, close:true)
            prism(-1.6,reach*0.82,1.63*power,0,from:knot)
            for i in 0..<6 {
                let a = CGFloat(i) * 0.49 - 1.18
                let speed = i.isMultiple(of:2) ? 1 : CGFloat(0.78)
                let travel = (3.4 + t*14.3) * speed * pressure
                let z = sin(a)*travel
                path([point(cos(a)*(travel-2.6*gain),z*0.81,from:knot),
                      point(cos(a)*travel,z,from:knot)], on:filings)
            }
        case .salvo:
            let tubes = [nozzle, sockets[key + "Rocket2"], sockets[key + "Rocket3"]].compactMap { $0 }
            for (i, tube) in tubes.enumerated() {
                let clock = min(1, max(0, t * 1.4 - 0.19 * CGFloat(i)))
                guard let tip = sockets[key + "Nose" + String(i)],
                      let cup = sockets[key + "Cup" + String(i)] else { continue }
                if i == 0 { center = cup }
                let pulse = sin(clock * .pi)
                let ear: CGFloat = (2.1 + CGFloat(fit.mount.stage) * 0.46) * s
                for sign in [CGFloat(-1), 1] {
                    let stop = CGPoint(x:cup.x+sign*ear,y:cup.y)
                    let end = CGPoint(x:stop.x+sign*1.65*pulse,y:stop.y+1.81*pulse)
                    path([stop,end], on: filings)
                }
                let along = CGPoint(x:tip.x-tube.x,y:tip.y-tube.y)
                let head = CGPoint(x:tip.x + along.x*0.52*pulse, y:tip.y + along.y*0.52*pulse)
                // Never paint a simulated plume through the nose cone.
                let spread = 0.75*pulse*s
                path([tip,CGPoint(x:tip.x-spread,y:tip.y+1),head,
                      CGPoint(x:tip.x+spread,y:tip.y+1)], on: body, close: true)
                path([tip,head], on: filings)
            }
        case .cutter:
            guard let edge = sockets[key + "SawEdge"] else { isHidden = true; return }
            center = edge
            // A glint at the tooth on the far side of the rotating blade.
            for i in 0..<5 {
                let u = CGFloat(i) / 5
                let base = point(0, CGFloat(i) * 0.46 - 0.92, from:edge)
                let tail = point((0.6+u*5.2)*t,1.3*(1-u)+t*5.4,from:base)
                path([tail,point((0.4+u*5.2)*t,3.8*(1-u)+t*7.8,from:base)], on: filings)
            }
        case .field, .swarm:
            let count = check.signature == .field ? 3 : 4
            for i in 0..<count {
                let offset = CGFloat(i)*2*CGFloat.pi/CGFloat(count)
                let a = offset + (.pi*0.79) * (1-(1-t)*(1-t))
                let radius = (6 + 8*t) * s
                func ring(_ u: CGFloat) -> CGPoint {
                    CGPoint(x:nozzle.x+radius*cos(u),y:nozzle.y+radius*sin(u)*0.69)
                }
                let length: CGFloat = check.signature == .field ? 1.44 : 0.43
                let trace = (0...6).map { ring(a - length * CGFloat($0) / 6) }
                path(trace, on: wires)
                if check.signature == .swarm { prism(-1.3,1.3,0.86,0,from:trace[0]) }
                else { path(Array(trace.prefix(3)), on: filings) }
            }
        }
        let size = (12 + gain*11) * s
        halo.position = center
        halo.color = luminous
        halo.size = CGSize(width:size,height:size)
        halo.alpha = gain * (check.signature == .field || check.signature == .swarm ? 0.42 : 0.77)
        contour.path = wires
        contour.strokeColor = luminous
        contour.lineWidth = max(0.46, 1.5*s)
        contour.alpha = gain*0.76
        metal.path = body
        metal.fillColor = luminous
        metal.alpha = gain*0.88
        light.path = heart
        light.fillColor = .white
        light.alpha = gain
        sparks.path = filings
        sparks.lineWidth = max(0.27, 0.47*s)
        sparks.strokeColor = .white
        sparks.alpha = min(1, gain*1.27)
    }
}

/// A short induction pulse, behind the actual turbine. Both the orbit and
/// the contact strokes use the fitted mesh's sockets. There are no particles
/// to age on pause, repeat, drag or an interrupted selection.
@MainActor
final class RigIgnition: SKNode {
    private let air = SKSpriteNode(texture: SKTexture(imageNamed:"hive-core-soft-glow"))
    private let sheath = SKShapeNode()
    private let wire = SKShapeNode()
    private let sparks = SKShapeNode()

    override init() {
        super.init()
        isHidden = true
        zPosition = -0.07
        air.color = .iskra(0x61C7FF)
        air.colorBlendFactor = 1
        air.blendMode = .add
        addChild(air)
        for node in [sheath,wire,sparks] {
            node.blendMode = .add
            node.fillColor = .clear
            addChild(node)
        }
        sheath.strokeColor = .iskra(0x3BB5FF)
        wire.strokeColor = .iskra(0xDAFBFF)
        sparks.strokeColor = .iskra(0x9DEAFF)
    }

    required init?(coder: NSCoder) { nil }

    func render(_ cue: RigAssembly?, sockets: [String:CGPoint]) {
        guard let cue, cue.extent < 0.79,
              let center = sockets["reactor"], let rim = sockets["reactorRim"] else {
            isHidden = true
            return
        }
        let across = CGPoint(x:rim.x-center.x, y:rim.y-center.y)
        let r = hypot(across.x,across.y)
        guard r.isFinite, r > 0.01 else { isHidden = true; return }
        isHidden = false
        let travel = CGFloat(cue.extent)
        let power = CGFloat(cue.focus)
        let sweep = CGFloat(cue.phase - RigAssembly.swap)*26
        let gain = 1 - min(1,max(0,(travel-0.64)/0.15))
        let step = max(0.52,min(1.33,r/6.4))
        let light = CGMutablePath(), chips = CGMutablePath()
        func orbit(_ angle: CGFloat, _ length: CGFloat) -> CGPoint {
            let c = cos(angle)*length
            return CGPoint(x:center.x+across.x*c, y:center.y+across.y*c+sin(angle)*length*r*1.04)
        }
        if travel < 0.30 {
            // Short rotating discharges chase the blade tips while the
            // assembly is between frames, then collapse into the intake.
            let intensity = 1 - travel/0.30
            for sign in 0..<2 {
                let bearing = sweep + .pi*CGFloat(sign)
                let sector = intensity * 1.94
                for j in 0...13 {
                    let t = CGFloat(j)/13
                    let a = bearing - sector*(1-t)
                    let noise = sin(CGFloat(j)*11.3+sweep*2) * sin(t * .pi)
                    let radius = 1.11 + intensity*(0.39*(1-t) + noise * 0.095 + 0.16)
                    let p = orbit(a,radius)
                    if j == 0 { light.move(to:p) } else { light.addLine(to:p) }
                }
                for j in 0..<4 {
                    let a = bearing - 0.20 - CGFloat(j)*0.45
                    let offset = 1.38+intensity*CGFloat(0.46+0.12*Double(j))
                    chips.move(to:orbit(a,offset))
                    chips.addLine(to:orbit(a-0.11*intensity, offset+0.23*intensity))
                }
            }
        }
        func strike(_ key:String, _ onset:CGFloat, _ duration:CGFloat, _ seed:Int) {
            let t = (travel-onset)/duration
            guard t > 0, t < 1, let end = sockets[key] else { return }
            let delta = CGPoint(x:end.x-center.x, y:end.y-center.y)
            let reach = hypot(delta.x,delta.y)
            guard reach > r*1.1 else { return }
            let lead = min(1,t*3.1)
            let lag = max(r*0.78/reach,(t-0.48)*1.61)
            guard lead > lag else { return }
            func along(_ f:CGFloat) -> CGPoint {
                CGPoint(x:center.x+delta.x*f, y:center.y+delta.y*f)
            }
            let bolt = DischargeArt(start:along(lag),end:along(lead),seed:seed,
                                    progress:t,strength:0.66,quiet:false,crowded:true)
            for (i,p) in bolt.conductor.enumerated() {
                if i == 0 { light.move(to:p) } else { light.addLine(to:p) }
            }
            let burst = max(0,(t-0.31)/0.69)
            guard burst > 0 else { return }
            for i in 0..<3 {
                let angle = atan2(delta.y,delta.x)+CGFloat(i-1)*0.96
                let h = sin(.pi*burst)*0.42
                let s = r*(0.13+burst*1.12)
                let a = CGPoint(x:end.x+cos(angle)*s,y:end.y+sin(angle)*s)
                chips.move(to:a)
                chips.addLine(to:CGPoint(x:a.x+cos(angle)*h*r,y:a.y+sin(angle)*h*r))
            }
        }
        strike("waist",0.17,0.27,8)
        strike("bearing_shL",0.23,0.27,1)
        strike("bearing_shR",0.23,0.27,4)
        strike("neck",0.32,0.26,9)
        strike("socket_armL",0.47,0.28,7)
        strike("socket_armR",0.47,0.28,6)

        air.position = center
        air.size = CGSize(width:r*7.9,height:r*7.9)
        air.alpha = (0.32+0.55*power)*gain
        sheath.path = light
        wire.path = light
        sparks.path = chips
        sheath.lineWidth = step*(1.9-0.54*power)
        wire.lineWidth = step*(0.59-0.25*power)
        sparks.lineWidth = step*(0.48-0.22*power)
        sheath.alpha = 0.40*gain
        wire.alpha = (0.91-0.08*power)*gain
        sparks.alpha = 0.76*gain
    }
}
