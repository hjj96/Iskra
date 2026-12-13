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
        scan.lineWidth = 8
        scanCore.strokeColor = .iskra(0xA0F5FF)
        scanCore.lineWidth = 2
        guides.strokeColor = Self.accent
        guides.lineWidth = 0.8
        jointGuides.strokeColor = .iskra(0x9FDCFF)
        jointGuides.lineWidth = 0.75
        socketField.strokeColor = Self.accent
        socketField.lineWidth = 1
        socketKeys.strokeColor = .iskra(0xEAF6FF)
        socketKeys.fillColor = .iskra(0x46E3FF).withAlphaComponent(0.25)
        socketKeys.lineWidth = 1.25
        seal.strokeColor = .iskra(0xEAF6FF)
        seal.lineWidth = 1.8
        callout.fontColor = .iskra(0xEAF6FF)
        callout.fontSize = 9
        callout.horizontalAlignmentMode = .left
        callout.verticalAlignmentMode = .bottom
        speedLines.fillColor = .iskra(0xEAF6FF)
        speedLines.lineWidth = 0
        speedLines.zPosition = 94
        speedLines.isHidden = true
        for node in [scan, scanCore, guides, jointGuides, socketField, socketKeys, seal] {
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
            let flash = t > 1.55 && t < 1.75 ? 1.0 : 0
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
            // Change the casting at maximum separation. The new part finishes
            // seating on the simulation's strike, even in a shortened montage.
            let build = travel < 0.5 ? state.before : state.after
            let scale = ChassisGait.modelScale(robot: robot, formScale: build.form.scale)
            var motion = Motion(build: build, torso: heading.torso, legs: heading.legs)
            let shared = Self.keepsCarrier(part: part, old: state.before[part], new: state.after[part])
            if travel > 0, travel < 1 {
                for (index, group) in Self.groups(part).enumerated() {
                    let delay = part == .arms ? 0.12 : 0
                    let q = Self.segment(travel, Double(index) * delay, 1 - Double(1 - index) * delay)
                    let excursion = q < 0.5 ? Self.outCubic(2 * q) : 1 - Self.outBack(2 * q - 1)
                    let direction = HeroAttachmentMotion.direction(group)
                    let length = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
                    let distance = shared ? 2.8 : (state.compact ? 7.0 : 20.0)
                    var delta = direction * (distance * excursion / length)
                    if !state.compact { delta.z += (shared ? 1 : 5) * sin(q * .pi) }
                    let yaw = group == .legs ? heading.legs : heading.torso
                    motion.offsets[group] = HeroAttachmentMotion.project(delta, heading: yaw, scale: scale)
                    if !state.compact {
                        if shared {
                            let side = group == .leftArm ? -0.5 : 0.5
                            motion.rotations[group] = SIMD4(1, side, 0.25, 0.19 * sin(q * .pi))
                        } else {
                            let seed = Double(state.after[part].rank * 7 + 4)
                            let sign = Self.modelHash(Double(group.rawValue + 7), seed) < 0.5 ? -1.0 : 1.0
                            let turn = q < 0.5 ? 2 * q : 1 - Self.outCubic(2 * q - 1)
                            motion.rotations[group] = SIMD4(0.4, sign * 0.3, 1, sign * 2.8 * turn)
                        }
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
            if state.compact {
                motion.spread = t < state.commitTime ? 0.2 * Self.segment(t, 0.09, 0.32)
                    : 0.2 * (1 - Self.outCubic(Self.segment(t, state.commitTime, 0.7)))
            } else {
                motion.lift = Self.formLift(t)
                if state.hasCommitted {
                    motion.spread = max(0, 0.55 * (1 - Self.outBack(Self.segment(t, 1.62, 2.45))))
                    motion.flash = CGFloat(0.66 * (1 - Self.outCubic(Self.segment(t, 1.6, 2.3))))
                } else {
                    motion.spread = 1.05 * Self.outCubic(Self.segment(t, 0.25, 1.15)) * (1 - pow(Self.segment(t, 1.3, 1.6), 3))
                    motion.flash = CGFloat(0.88 * pow(Self.segment(t, 0.7, 1.6), 2))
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
                sockets: [String: CGPoint], viewport: CGRect) {
        installationAnchor = nil
        guard let state, let motion else {
            isHidden = true
            return
        }
        isHidden = false
        for node in [scan, scanCore, guides, jointGuides, socketField, socketKeys, seal] { node.isHidden = true }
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
            // Stay on the same joint while both arms turn through the camera.
            let anchor = Self.groups(part).compactMap { displaced[$0] }.last ?? axis
            installationAnchor = anchor
            renderModule(part, state: state, t: t, hero: heroAt, anchor: anchor, scale: scale, depth: 0, viewport: viewport)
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

    private func renderModule(_ part: ChassisPart, state: ChassisAssembly, t: Double, hero: CGPoint,
                              anchor: CGPoint, scale: CGFloat, depth: CGFloat, viewport: CGRect) {
        let removeAt = state.compact ? 0.12 : 0.42
        let installAt = state.compact ? 0.20 : 0.60
        if t < removeAt {
            if !state.compact { drawScan(at: hero, scale: scale, progress: t / removeAt, depth: depth) }
            return
        }
        let show = state.compact ? Self.segment(t, 0.12, 0.28) : Self.segment(t, 0.52, 0.92)
        let hide = 1 - Self.segment(t, state.duration - (state.compact ? 0.195 : 0.35), state.duration)
        let elbow = CGPoint(x: max(viewport.minX + 6, min(anchor.x + 24, viewport.maxX - 76)),
                            y: min(anchor.y + 22, viewport.maxY - 16))
        drawCallout(part, module: state.after[part], at: anchor, elbow: elbow, alpha: CGFloat(show * hide), depth: depth)
        let grip = Self.segment(t, removeAt, state.commitTime)
        let gate = Self.segment(t, removeAt, installAt) * (1 - Self.segment(t, state.commitTime, state.commitTime + 0.17))
        drawSocket(at: anchor, scale: scale, progress: grip,
                   alpha: CGFloat(gate * (state.compact ? 0.54 : 1)), depth: depth)
        if state.hasCommitted {
            let glow = 1 - Self.outCubic(Self.segment(t, state.commitTime, state.commitTime + 0.35))
            drawSeal(at: anchor, radius: 11 * scale, alpha: CGFloat(glow * (state.compact ? 0.56 : 0.9)), depth: depth)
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

    private func drawSocket(at seat: CGPoint, scale: CGFloat, progress: Double, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let marks = CGMutablePath()
        let keys = CGMutablePath()
        let skew = 0.55
        for index in 0..<4 {
            let angle = Double(index) * .pi / 2 + .pi / 4
            let phase = Double(index) * 0.06
            let lock = Self.outCubic(Self.segment(progress, 0.30 + phase, 0.94 + phase * 0.3))
            let distance = CGFloat(18 - 8 * lock) * scale
            let radial = CGPoint(x: cos(angle), y: sin(angle) * skew)
            let tangent = CGPoint(x: -sin(angle), y: cos(angle) * skew)
            func point(_ r: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x: seat.x + radial.x * r + tangent.x * side,
                        y: seat.y + radial.y * r + tangent.y * side)
            }
            let edge = 3.2 * scale, tooth = 3.4 * scale
            keys.move(to: point(distance + tooth, -edge))
            keys.addLine(to: point(distance + tooth, edge))
            keys.addLine(to: point(distance, edge * 0.58))
            keys.addLine(to: point(distance, -edge * 0.58))
            keys.closeSubpath()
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

    private func drawCallout(_ part: ChassisPart, module: ChassisModule, at anchor: CGPoint, elbow: CGPoint,
                             alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let line = CGMutablePath()
        line.move(to: anchor)
        line.addLine(to: elbow)
        line.addLine(to: CGPoint(x: elbow.x + 70 * alpha, y: elbow.y))
        guides.path = line
        guides.zPosition = depth + 3
        guides.alpha = alpha
        guides.isHidden = false
        let grade = ["", "I", "II", "III", "IV", "V"][module.rank]
        callout.text = "\(part.chassisDefinition.code) · МК-\(grade)"
        callout.position = CGPoint(x: elbow.x + 2, y: elbow.y + 2)
        callout.zPosition = depth + 3
        callout.alpha = alpha
        callout.isHidden = false
    }

    private func drawSeal(at point: CGPoint, radius: CGFloat, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        seal.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius * 0.44, width: radius * 2, height: radius * 0.88), transform: nil)
        seal.position = point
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

    private static func hash(_ index: Int32, _ time: Int32, _ salt: Int32) -> CGFloat {
        var bits = UInt32(bitPattern: index &* 374_761_393 ^ time &* 668_265_263 ^ (salt &+ 1013) &* 1_442_695_041)
        bits = (bits ^ (bits >> 13)) &* 1_274_126_177
        bits ^= bits >> 16
        return CGFloat(Double(bits) / 4_294_967_296)
    }
}
