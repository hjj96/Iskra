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

    struct PhaseConductance: Equatable, Sendable {
        let levels: [Double]
    }

    /// Let the sockets pick up light as their own pieces reach the last
    /// part of travel. Decay only during the existing settle, never extending
    /// the dash or generating a flash when it cannot leave the takeoff point.
    static func phaseConductance(_ split: PhaseBlinkSplit, elapsed: Double) -> PhaseConductance? {
        guard elapsed >= 0, elapsed < split.totalTime,
              hypot(split.destination.x - split.origin.x, split.destination.y - split.origin.y) > 0.001 else { return nil }
        let release = max(0, min(1, (elapsed - split.travelTime) / PhaseBlinkSplit.settleDuration))
        let hold = 1 - release * release * (3 - 2 * release)
        let levels = PhaseBlinkGroup.allCases.map { group -> Double in
            let progress = split.pose(for: group, elapsed: elapsed).progress
            let entry = max(0, min(1, (progress - 0.64) / 0.31))
            return entry * entry * (3 - 2 * entry) * hold
        }
        guard levels.contains(where: { $0 > 0.001 }) else { return nil }
        return PhaseConductance(levels: levels)
    }

    /// Short take-up on launch and a longer release. The world projectile
    /// stays authoritative; this only drives the authored forearm track.
    static func sawWristFollowThrough(age: Double, duration: Double) -> Double {
        guard duration > 0, age > 0, age < duration else { return 0 }
        let p = age / duration
        // A brief top hold keeps the release readable even at coarse sampling.
        let travel = min(1, min(p / 0.28, (1 - p) / 0.62))
        return 0.8 * travel * travel * (3 - 2 * travel)
    }

    static func project(_ local: Offset, heading: Double, scale: Double) -> Offset {
        let lateral = sin(heading) * local.x + cos(heading) * local.y
        let forward = -cos(heading) * local.x + sin(heading) * local.y
        return Offset(lateral, forward * sin(0.42) + local.z * cos(0.42),
                      -forward * cos(0.42) + local.z * sin(0.42)) * scale
    }

    // Module centres relative to the web rig's expansion axis at z = 21.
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
        let zoom: CGFloat
        let dim: CGFloat
        let speed: CGFloat
        var subjectLift: CGFloat = 0
        var montageFocus: CGFloat?
    }

    struct Motion {
        let build: ChassisBuild
        let torso: Double
        let legs: Double
        var lift: CGFloat = 0
        var offsets: HeroAttachmentMotion.Groups = [:]
        var rotations: [PhaseBlinkGroup: SIMD4<Double>] = [:]
        var moduleFlight: LiveHeroMeshPresentation.ModuleFlight?
        var spread = 0.0
        var flash: CGFloat = 0
    }

    private static let accent = UIColor.iskra(0x46E3FF)
    private let robot: RobotID
    private let scan = SKShapeNode()
    private let scanCore = SKShapeNode()
    private let guides = SKShapeNode()
    private let jointGuides = SKShapeNode()
    private let socketField = SKShapeNode()
    private let socketKeys = SKShapeNode()
    private let callout = SKLabelNode(fontNamed: "Menlo-Bold")
    private let guideLabels = ChassisPart.allCases.map { part in
        let label = SKLabelNode(fontNamed: "Menlo-Bold")
        label.text = part.chassisDefinition.code
        label.fontColor = .iskra(0x9FDcff)
        label.fontSize = 7
        label.verticalAlignmentMode = .center
        return label
    }
    private let seal = SKShapeNode()
    private let sealHalo = SKShapeNode()
    private let orbits = [0x46E3FF, 0xFFD36B, 0xFF4F9A].map { tint in
        let ring = SKShapeNode()
        ring.strokeColor = UIColor.iskra(UInt32(tint))
        ring.lineWidth = 2
        ring.blendMode = .add
        return ring
    }
    private let orbitHalos = [0x46E3FF, 0xFFD36B, 0xFF4F9A].map { tint in
        let ring = SKShapeNode()
        ring.strokeColor = UIColor.iskra(UInt32(tint))
        ring.lineWidth = 6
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
        scan.lineWidth = 3.8
        scanCore.strokeColor = .iskra(0xA0F5FF)
        scanCore.lineWidth = 1.15
        guides.strokeColor = Self.accent
        guides.lineWidth = 0.8
        jointGuides.strokeColor = .iskra(0x9FDCFF)
        jointGuides.lineWidth = 0.75
        socketField.strokeColor = Self.accent
        socketField.lineWidth = 1
        socketKeys.strokeColor = .iskra(0xEAF6FF)
        socketKeys.fillColor = .clear
        socketKeys.lineWidth = 1.25
        seal.strokeColor = .iskra(0xEAF6FF)
        seal.lineWidth = 1.5
        sealHalo.strokeColor = Self.accent
        sealHalo.fillColor = .clear
        sealHalo.lineWidth = 3.2
        callout.fontColor = .iskra(0xEAF6FF)
        callout.fontSize = 9
        callout.horizontalAlignmentMode = .left
        callout.verticalAlignmentMode = .bottom
        speedLines.fillColor = .iskra(0xEAF6FF)
        speedLines.lineWidth = 0
        speedLines.zPosition = 94
        speedLines.isHidden = true
        for node in [scan, scanCore, guides, jointGuides, socketField, socketKeys, seal, sealHalo] {
            node.blendMode = .add
            node.zPosition = 12
            addChild(node)
        }
        callout.zPosition = 12
        addChild(callout)
        for orbit in orbitHalos + orbits {
            orbit.zPosition = -0.5
            addChild(orbit)
        }
        for label in guideLabels { addChild(label) }
    }

    required init?(coder: NSCoder) { nil }

    static func framing(_ state: ChassisAssembly?, elapsed: Double? = nil, reduceMotion: Bool) -> Frame {
        guard let state, !reduceMotion else { return Frame(zoom: 1, dim: 0, speed: 0) }
        let t = bounded(elapsed ?? state.elapsed, 0, state.duration)
        let stage = stageFraming(state, at: t)
        guard state.montageCount > 1 else { return stage }
        let progress = t / state.duration
        let enter = state.montageIndex == 1 ? outCubic(segment(progress, 0, 0.23)) : 1
        let leave = state.montageIndex == state.montageCount ? 1 - inOutCubic(segment(progress, 0.74, 1)) : 1
        let focus = CGFloat(enter * leave)
        return Frame(zoom: 1 + 0.58 * focus, dim: 0.44 * focus, speed: stage.speed,
                     subjectLift: stage.subjectLift, montageFocus: focus)
    }

    private static func stageFraming(_ state: ChassisAssembly, at t: Double) -> Frame {
        switch state.kind {
        case .module:
            if state.compact {
                let focus = segment(t, 0, 0.12) * (1 - segment(t, state.commitTime, state.duration))
                return Frame(zoom: 1 + CGFloat(0.32 * focus), dim: 0, speed: 0)
            }
            let zoom = 1 + 1.05 * outCubic(segment(t, 0, 0.47)) * (1 - inOutCubic(segment(t, state.duration - 0.45, state.duration)))
            let dim = 0.55 * segment(t, 0, 0.2) * (1 - segment(t, state.duration - 0.4, state.duration))
            let speed = segment(t, 0.05, 0.3) * (1 - segment(t, 1.02, 1.52))
            return Frame(zoom: CGFloat(zoom), dim: CGFloat(dim), speed: CGFloat(speed))
        case .form:
            if state.compact { return Frame(zoom: 1.2, dim: 0, speed: 0) }
            let zoom = 1 + 0.75 * outCubic(segment(t, 0, 0.5)) * (1 - inOutCubic(segment(t, 2.45, 3.1)))
            let dim = 0.8 * segment(t, 0, 0.4) * (1 - segment(t, 2.4, 3.0))
            // Keep the strongest streaks at the actual fitting strike,
            // but don't switch the entire peripheral overlay in one frame.
            let charge = segment(t, state.commitTime - 0.10, state.commitTime)
            let release = segment(t, state.commitTime, state.commitTime + 0.18)
            let flash = charge * charge * (3 - 2 * charge) * (1 - release * release * (3 - 2 * release))
            let speed = segment(t, 0.2, 0.6) * (1 - segment(t, 1.7, 2.4)) + flash
            return Frame(zoom: CGFloat(zoom), dim: CGFloat(dim), speed: CGFloat(speed), subjectLift: formLift(t))
        }
    }

    func motion(_ state: ChassisAssembly?, elapsed: Double?, torso: Double, legs: Double,
                reduceMotion: Bool) -> Motion? {
        guard let state, !reduceMotion else { return nil }
        let t = Self.bounded(elapsed ?? state.elapsed, 0, state.duration)
        let heading = angles(state, t: t, torsoHeading: torso, legsHeading: legs)
        switch state.kind {
        case .module(let part):
            let removeAt = state.compact ? 0.12 : 0.42
            let travel = Self.segment(t, removeAt, state.commitTime)
            // Switch near maximum separation, while outgoing castings are dim
            // and the new castings approach from the opposite side.
            let build = travel < 0.5 ? state.before : state.after
            let scale = ChassisGait.modelScale(robot: robot, formScale: build.form.scale)
            var motion = Motion(build: build, torso: heading.torso, legs: heading.legs)
            let shared = Self.keepsCarrier(part: part, old: state.before[part], new: state.after[part])
            let groups = Self.groups(part)
            let wanted = HeroAttachmentMotion.attachments(
                Dictionary(uniqueKeysWithValues: groups.map { ($0, true) }))
                .filter { $0.key.hasPrefix("part_") || $0.key == "slot_armL" || $0.key == "slot_armR" }
            // Reserve the fitting canvas through scan, travel and latch.
            // At 0/1 this describes the stage, not movement of the metal.
            motion.moduleFlight = .init(groups: Set(wanted.keys), progress: travel,
                                        compact: state.compact, keepsCarrier: shared)
            if travel > 0, travel < 1 {
                for (index, group) in groups.enumerated() {
                    let delay = part == .arms ? 0.12 : 0
                    let q = Self.segment(travel, Double(index) * delay, 1 - Double(1 - index) * delay)
                    let excursion = q < 0.5 ? Self.outCubic(2 * q) : 1 - Self.outBack(2 * q - 1)
                    let direction = HeroAttachmentMotion.direction(group)
                    let length = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
                    let distance = shared ? 0.0 : (state.compact ? 2.0 : 5.0)
                    var delta = direction * (distance * excursion / length)
                    if !state.compact, !shared { delta.z += 2 * sin(q * .pi) }
                    let yaw = group == .legs ? heading.legs : heading.torso
                    motion.offsets[group] = HeroAttachmentMotion.project(delta, heading: yaw, scale: scale)
                    if !state.compact, !shared {
                        let seed = Double(state.after[part].rank * 7 + 4)
                        let sign = Self.modelHash(Double(group.rawValue + 7), seed) < 0.5 ? -1.0 : 1.0
                        let turn = q < 0.5 ? 2 * q : 1 - Self.outCubic(2 * q - 1)
                        motion.rotations[group] = SIMD4(0.4, sign * 0.3, 1, sign * 0.20 * turn)
                    }
                }
            }
            if state.hasCommitted {
                let glow = 1 - Self.outCubic(Self.segment(t, state.commitTime, state.commitTime + 0.35))
                motion.flash = CGFloat(glow * (state.compact ? 0.045 : 0.10))
            }
            return motion
        case .form:
            var motion = Motion(build: state.displayChassis, torso: heading.torso, legs: heading.legs)
            let amounts = Self.formSpread(state, elapsed: t)
            motion.spread = amounts.values.max() ?? 0
            let modelScale = ChassisGait.modelScale(robot: robot, formScale: motion.build.form.scale)
            // renderHero applies displayForm/build.form to the surface. Keep
            // the actual world gap at the old scale through the trim exchange,
            // not a second jump proportional to the new hull's scale.
            let spreadScale = modelScale * state.beforeForm.scale / state.displayForm.scale
            let railOffsets = HeroAttachmentMotion.spread(1, torso: heading.torso,
                                                          legs: heading.legs, scale: spreadScale)
            for (group, amount) in amounts where amount > 0 {
                guard let rail = railOffsets[group] else { continue }
                motion.offsets[group] = rail * amount
                if !state.compact {
                    let h = Self.modelHash(Double(group.rawValue + 3), 7)
                    let sign = group.rawValue.isMultiple(of: 2) ? 1.0 : -1.0
                    motion.rotations[group] = SIMD4(0.65, (h - 0.5) * 1.5, 0.18, sign * amount * (0.25 + 0.34 * h))
                }
            }
            if !state.compact {
                motion.lift = Self.formLift(t)
                let peak = 0.52
                let envelope = state.hasCommitted
                    ? 1 - Self.outCubic(Self.segment(t, state.commitTime, 2.26))
                    : Self.inOutCubic(Self.segment(t, 0.7, state.commitTime))
                motion.flash = CGFloat(peak * envelope)
            }
            return motion
        }
    }

    func render(_ state: ChassisAssembly?, elapsed: Double?, heroAt: CGPoint, motion: Motion?,
                sockets: [String: CGPoint], viewport: CGRect) {
        installationAnchor = nil
        guard let state, let motion else {
            isHidden = true
            return
        }
        isHidden = false
        for node in [scan, scanCore, guides, jointGuides, socketField, socketKeys, seal, sealHalo] { node.isHidden = true }
        callout.isHidden = true
        for orbit in orbitHalos + orbits { orbit.isHidden = true }
        for label in guideLabels { label.isHidden = true }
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
            // Keep the text and exposure on the same receiving joint
            // throughout both directions of the exchange.
            let anchor = Self.groups(part).compactMap { group in
                sockets[Self.fittingSeat(group)] ?? displaced[group]
            }.last ?? axis
            let second = part == .arms && sockets["fitting_armR"] != nil ? sockets["fitting_armL"] : nil
            installationAnchor = anchor
            let outer = Self.fittingExterior(sockets, around: anchor, scale: scale)
            renderModule(part, state: state, t: t, anchor: anchor, scale: scale, depth: 0, viewport: viewport,
                         second: second, outer: outer)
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
                drawFormGuides(pivots: seated, displaced: displaced, center: axis, depth: 0, alpha: alpha)
            }
            renderForm(state, t: t, raised: raised, axis: axis, scale: scale, white: motion.flash, depth: 0)
            if state.hasCommitted { drawFormContacts(state, t: t, scale: scale, sockets: sockets, displaced: displaced) }
        }
    }

    func renderSpeedLines(speed: CGFloat, time: Double, size: CGSize) {
        speedLines.isHidden = speed <= 0.01
        guard !speedLines.isHidden else { return }
        let rim = hypot(size.width, size.height) / 2
        let tick = Int32(truncatingIfNeeded: Int(time * 30))
        let path = CGMutablePath()
        for i in Int32(0)..<44 {
            let angle = -(CGFloat(i) / 44 * 2 * .pi + Self.hash(i, tick, 3) * 0.12)
            let start = rim * (0.6 + Self.hash(i, tick, 5) * 0.3)
            let width = 0.002 + Self.hash(i, tick, 7) * 0.004
            path.move(to: CGPoint(x: cos(angle - width) * start, y: sin(angle - width) * start))
            path.addLine(to: CGPoint(x: cos(angle) * rim * 1.2, y: sin(angle) * rim * 1.2))
            path.addLine(to: CGPoint(x: cos(angle + width) * start, y: sin(angle + width) * start))
            path.closeSubpath()
        }
        speedLines.path = path
        speedLines.alpha = min(1, 0.22 * speed)
    }

    private func renderModule(_ part: ChassisPart, state: ChassisAssembly, t: Double,
                              anchor: CGPoint, scale: CGFloat, depth: CGFloat, viewport: CGRect,
                              second: CGPoint?, outer: ClosedRange<CGFloat>) {
        let removeAt = state.compact ? 0.12 : 0.42
        let installAt = state.compact ? 0.20 : 0.60
        if t < removeAt {
            if !state.compact { drawScan(at: anchor, scale: scale, progress: t / removeAt, depth: depth, outer: outer) }
            return
        }
        let show = state.compact ? Self.segment(t, 0.12, 0.28) : Self.segment(t, 0.52, 0.92)
        let hide = 1 - Self.segment(t, state.duration - (state.compact ? 0.195 : 0.35), state.duration)
        drawCallout(part, module: state.after[part], at: anchor, viewport: viewport,
                    alpha: CGFloat(show * hide), depth: depth)
        let grip = Self.segment(t, removeAt, state.commitTime)
        let gate = Self.segment(t, removeAt, installAt) * (1 - Self.segment(t, state.commitTime, state.commitTime + 0.17))
        drawSocket(at: anchor, scale: scale, progress: grip,
                   alpha: CGFloat(gate * (state.compact ? 0.54 : 1)), depth: depth)
        if state.hasCommitted {
            let snap = Self.segment(t, state.commitTime, state.commitTime + (state.compact ? 0.16 : 0.25))
            drawLatch(at: anchor, scale: scale, progress: snap, compact: state.compact, depth: depth, second: second, outer: outer)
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
        if state.hasCommitted { drawSeal(at: axis, radius: 27 * scale, alpha: white, depth: depth) }
    }

    private func angles(_ state: ChassisAssembly, t: Double, torsoHeading: Double, legsHeading: Double) -> (torso: Double, legs: Double) {
        switch state.kind {
        case .form:
            let turn = state.compact ? 0 : Self.inOutCubic(Self.segment(t, 0.2, 2.7)) * 2 * .pi
            return (torsoHeading - turn, legsHeading - turn)
        case .module(let part):
            let showAt = state.compact ? 0.12 : 0.42
            let returnAt = state.duration - (state.compact ? 0.16 : 0.55)
            let q = Self.inOutCubic(Self.segment(t, 0, showAt)) * (1 - Self.inOutCubic(Self.segment(t, returnAt, state.duration)))
            let yaw: Double = switch part {
            case .head: .pi / 2 - 0.35
            case .core: .pi / 2 + 0.30
            case .arms: .pi / 2 - 0.75
            case .legs: .pi / 2 + 0.60
            case .back:
                if let rear = Self.backYaw[state.after[.back].branch ?? .d], state.after[.back].rank >= 3 {
                    .pi / 2 + rear
                } else {
                    1.5 * .pi - 0.55
                }
            }
            return (Self.turn(torsoHeading, toward: -yaw, progress: q), Self.turn(legsHeading, toward: -yaw, progress: q))
        }
    }

    /// Keep added light outside the authored extremity markers. Treat
    /// absent anatomy conservatively instead of painting a line across it.
    private static func fittingExterior(_ sockets: [String: CGPoint], around seat: CGPoint, scale: CGFloat) -> ClosedRange<CGFloat> {
        let edges = ["headOptic", "armL", "armR", "socket_armL", "socket_armR", "part_back", "back",
                     "hipL", "hipR", "ankleL", "ankleR", "trackL", "trackR", "fitting_armL", "fitting_armR"]
        let x = edges.compactMap { sockets[$0]?.x }.filter(\.isFinite)
        let margin = 4 * scale + 1.6
        let minX = min(seat.x - 12 * scale, x.min() ?? seat.x)
        let maxX = max(seat.x + 12 * scale, x.max() ?? seat.x)
        return (minX - margin)...(maxX + margin)
    }

    private func drawScan(at point: CGPoint, scale: CGFloat, progress: Double, depth: CGFloat, outer: ClosedRange<CGFloat>) {
        let q = CGFloat(max(0, min(1, progress)))
        let scanGate = min(1, min(q * 7, (1 - q) * 5.5))
        guard scanGate > 0.01 else { return }
        let y = point.y + (11 - 18 * q) * scale
        let gap = (5 + 2 * (1 - q)) * scale
        let extent = (11 + 5 * sin(q * .pi)) * scale
        let path = CGMutablePath()
        path.move(to: CGPoint(x: outer.lowerBound - extent, y: y))
        path.addLine(to: CGPoint(x: outer.lowerBound - gap, y: y))
        path.move(to: CGPoint(x: outer.upperBound + gap, y: y))
        path.addLine(to: CGPoint(x: outer.upperBound + extent, y: y))
        scan.path = path
        scanCore.path = path
        scan.zPosition = depth + 3
        scanCore.zPosition = depth + 3.1
        scan.alpha = 0.18 * scanGate
        scanCore.alpha = 0.84 * scanGate
        scan.isHidden = false
        scanCore.isHidden = false
    }

    private func drawSocket(at seat: CGPoint, scale: CGFloat, progress: Double, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let marks = CGMutablePath()
        let keys = CGMutablePath()
        let skew = 0.55
        for index in 0..<4 {
            let angle = Double(index) * .pi / 2 + .pi / 4
            // The four guides close with the same stagger as the arriving
            // castings, rather than signalling a lock before the piece seats.
            let laneDelay = Double(index) * 0.065
            let travel = Self.segment(progress, 0.5 + laneDelay * 0.5, 0.5 + (laneDelay + 0.805) * 0.5)
            let lock = travel * travel * (3 - 2 * travel)
            let distance = CGFloat(18 - 8 * lock) * scale
            let radial = CGPoint(x: cos(angle), y: sin(angle) * skew)
            let tangent = CGPoint(x: -sin(angle), y: cos(angle) * skew)
            func point(_ r: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x: seat.x + radial.x * r + tangent.x * side,
                        y: seat.y + radial.y * r + tangent.y * side)
            }
            let edge = 2.45 * scale, tooth = 3.1 * scale
            // Open chevrons communicate direction by shape; no filled
            // plates that conflate an annotation with the metal panels.
            keys.move(to: point(distance + tooth, -edge))
            keys.addLine(to: point(distance, 0))
            keys.addLine(to: point(distance + tooth, edge))
            marks.move(to: point(distance + tooth + 2 * scale, 0))
            marks.addLine(to: point(distance + tooth + (5 - 2 * lock) * scale, 0))
        }
        socketField.path = marks
        socketField.alpha = alpha * 0.75
        socketField.zPosition = depth + 2.8
        socketField.isHidden = false
        socketKeys.path = keys
        socketKeys.alpha = alpha * 0.97
        socketKeys.zPosition = depth + 2.9
        socketKeys.isHidden = false
    }

    private func drawFormGuides(pivots: [PhaseBlinkGroup: CGPoint], displaced: [PhaseBlinkGroup: CGPoint],
                                center: CGPoint, depth: CGFloat, alpha: CGFloat) {
        let dashes = CGMutablePath()
        let links = CGMutablePath()
        let size: CGFloat = 2.4
        for (index, part) in ChassisPart.allCases.enumerated() {
            var anchors: [CGPoint] = []
            for group in Self.groups(part) {
                guard let start = pivots[group], let end = displaced[group] else { continue }
                let x = end.x - start.x, y = end.y - start.y
                let length = hypot(x, y)
                guard length >= 2 else { continue }
                for step in stride(from: CGFloat(0), to: length, by: 4.5) {
                    let dashEnd = min(length, step + 2.4)
                    dashes.move(to: CGPoint(x: start.x + x * step / length, y: start.y + y * step / length))
                    dashes.addLine(to: CGPoint(x: start.x + x * dashEnd / length, y: start.y + y * dashEnd / length))
                }
                anchors.append(end)
            }
            // The arms share one annotation, placed at the outermost visible shoulder.
            guard let hinge = anchors.max(by: { abs($0.x - center.x) < abs($1.x - center.x) }) else { continue }
            let side: CGFloat = abs(hinge.x - center.x) < 3 ? (index.isMultiple(of: 2) ? 1 : -1) : (hinge.x >= center.x ? 1 : -1)
            let above: CGFloat = (part == .head || part == .back) ? 1 : -1
            let bend = CGPoint(x: hinge.x + side * 11, y: hinge.y + above * 8)
            let tail = CGPoint(x: bend.x + side * 8, y: bend.y)
            links.move(to: hinge)
            links.addLine(to: bend)
            links.addLine(to: tail)
            links.addEllipse(in: CGRect(x: hinge.x - size / 2, y: hinge.y - size / 2, width: size, height: size))
            let label = guideLabels[index]
            label.position = CGPoint(x: tail.x + side * 7, y: tail.y + 2)
            label.alpha = alpha * 0.95
            label.zPosition = depth + 3.2
            label.isHidden = false
        }
        guides.path = dashes
        guides.alpha = alpha * 0.57
        guides.zPosition = depth + 2.0
        guides.isHidden = false
        jointGuides.path = links
        jointGuides.alpha = alpha * 0.81
        jointGuides.zPosition = depth + 2.1
        jointGuides.isHidden = false
    }

    private func drawCallout(_ part: ChassisPart, module: ChassisModule, at anchor: CGPoint, viewport: CGRect,
                             alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let grade = ["", "I", "II", "III", "IV", "V"][module.rank]
        let labelText = "\(part.chassisDefinition.code) · МК-\(grade)"
        if callout.text != labelText { callout.text = labelText }
        let width = max(40, callout.frame.width)
        let inset = viewport.insetBy(dx: 8, dy: 8)
        guard inset.width > width + 10, inset.height > 36 else { return }
        let right = inset.maxX - anchor.x
        let left = anchor.x - inset.minX
        let alignRight = right >= width + 28 || right >= left
        let body: CGFloat = alignRight ? 1 : -1
        let maximumLine = min(70, max(width + 4, min(right, left) - 8))
        let elbowX = alignRight
            ? min(max(inset.minX, anchor.x + 23), inset.maxX - width - 4)
            : max(min(inset.maxX, anchor.x - 23), inset.minX + width + 4)
        let elbowY = max(inset.minY + 2, min(anchor.y + 21, inset.maxY - 13))
        let remaining = alignRight ? inset.maxX - elbowX : elbowX - inset.minX
        let elbow = CGPoint(x: elbowX, y: elbowY)
        let line = CGMutablePath()
        line.move(to: anchor)
        line.addLine(to: elbow)
        line.addLine(to: CGPoint(x: elbow.x + body * min(maximumLine, remaining) * alpha, y: elbow.y))
        guides.path = line
        guides.zPosition = depth + 3
        guides.alpha = alpha
        guides.isHidden = false
        callout.horizontalAlignmentMode = alignRight ? .left : .right
        callout.position = CGPoint(x: elbow.x + body * 2, y: elbow.y + 2)
        callout.zPosition = depth + 3
        callout.alpha = alpha
        callout.isHidden = false
    }

    private func drawLatch(at point: CGPoint, scale: CGFloat, progress: Double, compact: Bool, depth: CGFloat,
                           second: CGPoint?, outer: ClosedRange<CGFloat>) {
        let opacity = CGFloat(pow(max(0, 1 - progress), 2)) * (compact ? 0.55 : 0.88)
        guard opacity > 0.01 else { return }
        let marks = CGMutablePath()
        let exteriorMarks = CGMutablePath()
        let radius = (8 + 5 * CGFloat(Self.outCubic(progress))) * scale
        // Two equal marks confirm paired arms, unless the projection puts
        // the shoulders close enough that their outlines would overlap.
        let paired = second.flatMap { other in
            let clearX = abs(other.x - point.x) >= 17 * scale + 2.5
            let clearY = abs(other.y - point.y) >= 17 * 0.56 * scale + 2.5
            return clearX || clearY ? other : nil
        }
        let size = paired == nil ? radius : radius * 0.63
        func addMark(dx: CGFloat, dy: CGFloat) {
            for signX in [CGFloat(-1), CGFloat(1)] {
                for signY in [CGFloat(-1), CGFloat(1)] {
                    let x = signX * size, y = signY * size * 0.56
                    let start = CGPoint(x: dx + x, y: dy + y * 0.45)
                    let corner = CGPoint(x: dx + x, y: dy + y)
                    let end = CGPoint(x: dx + x * 0.61, y: dy + y)
                    marks.move(to: start)
                    marks.addLine(to: corner)
                    marks.addLine(to: end)
                    let a = point.x + start.x, b = point.x + end.x
                    if max(a, b) < outer.lowerBound || min(a, b) > outer.upperBound {
                        exteriorMarks.move(to: start)
                        exteriorMarks.addLine(to: corner)
                        exteriorMarks.addLine(to: end)
                    }
                }
            }
        }
        addMark(dx: 0, dy: 0)
        if let paired { addMark(dx: paired.x - point.x, dy: paired.y - point.y) }
        seal.path = marks
        seal.position = point
        seal.zPosition = depth + 3.2
        seal.alpha = opacity
        seal.isHidden = false
        if !exteriorMarks.isEmpty {
            sealHalo.path = exteriorMarks
            sealHalo.position = point
            sealHalo.zPosition = depth + 3.15
            sealHalo.alpha = opacity * 0.29
            sealHalo.isHidden = false
        }
    }

    private func drawSeal(at point: CGPoint, radius: CGFloat, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        seal.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius * 0.44, width: radius * 2, height: radius * 0.88), transform: nil)
        seal.position = point
        seal.zPosition = depth + 3
        seal.alpha = alpha
        seal.isHidden = false
    }

    private static func fittingSeat(_ group: PhaseBlinkGroup) -> String {
        switch group {
        case .core: "fitting_core"
        case .legs: "fitting_legs"
        case .head: "fitting_head"
        case .back: "fitting_back"
        case .leftArm: "fitting_armL"
        case .rightArm: "fitting_armR"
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

    private struct FormSeat {
        let group: PhaseBlinkGroup
        let startDelay: Double
        let contactDelay: Double
    }

    private static let formSeats = [
        FormSeat(group: .legs, startDelay: 0.00, contactDelay: 0.38),
        FormSeat(group: .core, startDelay: 0.08, contactDelay: 0.47),
        FormSeat(group: .leftArm, startDelay: 0.15, contactDelay: 0.55),
        FormSeat(group: .rightArm, startDelay: 0.19, contactDelay: 0.59),
        FormSeat(group: .back, startDelay: 0.25, contactDelay: 0.68),
        FormSeat(group: .head, startDelay: 0.36, contactDelay: 0.85)
    ]

    private static func formSpread(_ state: ChassisAssembly, elapsed t: Double) -> [PhaseBlinkGroup: Double] {
        let dockGap = state.compact ? 0.20 : 0.55
        if !state.hasCommitted {
            let amount: Double
            if state.compact {
                amount = dockGap * inOutCubic(segment(t, 0.09, 0.32))
            } else {
                let open = inOutCubic(segment(t, 0.25, 1.15))
                let gather = inOutCubic(segment(t, 1.24, state.commitTime))
                amount = open * (1.05 - (1.05 - dockGap) * gather)
            }
            return Dictionary(uniqueKeysWithValues: formSeats.map { ($0.group, amount) })
        }
        let pace = state.compact ? 0.23 / 0.85 : 1
        let age = t - state.commitTime
        return Dictionary(uniqueKeysWithValues: formSeats.map { seat in
            let arrive = segment(age, seat.startDelay * pace, seat.contactDelay * pace)
            return (seat.group, dockGap * (1 - inOutCubic(arrive)))
        })
    }

    private func drawFormContacts(_ state: ChassisAssembly, t: Double, scale: CGFloat,
                                  sockets: [String: CGPoint], displaced: [PhaseBlinkGroup: CGPoint]) {
        let path = CGMutablePath()
        var strength: CGFloat = 0
        for seat in Self.formSeats {
            let age = t - state.commitTime - seat.contactDelay
            // A local, short contraction, not a whole-body flash. Reuse an
            // existing shape node and actual projected receiver coordinates.
            guard age >= 0, age < 0.11,
                  let point = sockets[Self.fittingSeat(seat.group)] ?? displaced[seat.group] else { continue }
            let pulse = CGFloat(1 - Self.outCubic(Self.segment(age, 0, 0.11)))
            let radius = (2.4 + 2.0 * pulse) * scale
            for side in [CGFloat(-1), CGFloat(1)] {
                path.move(to: CGPoint(x: point.x + side * radius, y: point.y + radius * 0.50))
                path.addLine(to: CGPoint(x: point.x + side * (radius + 2 * scale), y: point.y))
                path.addLine(to: CGPoint(x: point.x + side * radius, y: point.y - radius * 0.50))
            }
            strength = max(strength, pulse)
        }
        guard strength > 0.01 else { return }
        socketKeys.path = path
        socketKeys.position = .zero
        socketKeys.zPosition = 3.25
        socketKeys.alpha = strength * 0.72
        socketKeys.isHidden = false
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

    private static func hash(_ index: Int32, _ time: Int32, _ salt: Int32) -> CGFloat {
        var bits = UInt32(bitPattern: index &* 374_761_393 ^ time &* 668_265_263 ^ (salt &+ 1013) &* 1_442_695_041)
        bits = (bits ^ (bits >> 13)) &* 1_274_126_177
        bits ^= bits >> 16
        return CGFloat(Double(bits) / 4_294_967_296)
    }
}
