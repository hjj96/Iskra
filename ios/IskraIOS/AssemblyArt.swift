import Foundation
import IskraCore
import SpriteKit
import UIKit

/// A separate presentation keeps the fitting animation off the combat rig and its emitters.
@MainActor
final class AssemblyArt: SKNode {
    struct Frame {
        let zoom: CGFloat
        let dim: CGFloat
        let speed: CGFloat
        var subjectLift: CGFloat = 0
        var montageFocus: CGFloat?
    }

    @MainActor private struct FittedRig {
        let root = SKNode()
        let chassis: BattleChassisPresentation
        let armory: BattleArmoryPresentation

        init(robot: RobotID, groundScale: CGFloat) {
            chassis = BattleChassisPresentation(robot: robot, groundScale: groundScale)
            armory = BattleArmoryPresentation(robot: robot, groundScale: groundScale)
            root.addChild(chassis)
            root.addChild(armory)
        }
    }

    private struct Piece {
        var shift = CGPoint.zero
        var lift = 0.0
        var axis = SIMD3(0.0, 0.0, 1.0)
        var angle = 0.0
        var scale: CGFloat = 1
        var alpha: CGFloat = 1
    }

    private struct Paint {
        let sprite: SKSpriteNode
        let color: UIColor
        let blend: CGFloat
    }

    private static let allVisible = Dictionary(uniqueKeysWithValues: PhaseBlinkGroup.allCases.map { ($0, CGFloat(1)) })
    private static let accent = UIColor.iskra(0x46E3FF)
    private let robot: RobotID
    private let groundScale: CGFloat
    private lazy var prior = makeRig()
    private lazy var fitted = makeRig()
    private var paint: [Paint] = []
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

    init(robot: RobotID, groundScale: CGFloat) {
        self.robot = robot
        self.groundScale = groundScale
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

    @discardableResult
    func render(_ state: ChassisAssembly?, elapsed: Double? = nil, heroAt: CGPoint, depth: CGFloat,
                torsoHeading: Double, legsHeading: Double, loadout: RobotLoadout?, reducedMotion: Bool,
                texture: (String) -> SKTexture?) -> Bool {
        restorePaint()
        installationAnchor = nil
        guard let state, !reducedMotion else {
            isHidden = true
            return false
        }
        isHidden = false
        scan.isHidden = true
        scanCore.isHidden = true
        guides.isHidden = true
        jointGuides.isHidden = true
        socketField.isHidden = true
        socketKeys.isHidden = true
        seal.isHidden = true
        callout.isHidden = true
        for orbit in orbitHalos + orbits { orbit.isHidden = true }
        for label in guideLabels { label.isHidden = true }
        let t = Self.bounded(elapsed ?? state.elapsed, 0, state.duration)
        let heading = angles(state, t: t, torsoHeading: torsoHeading, legsHeading: legsHeading)
        switch state.kind {
        case .module(let part):
            return renderModule(part, state: state, t: t, hero: heroAt, depth: depth, heading: heading,
                                loadout: loadout, texture: texture)
        case .form:
            return renderForm(state, t: t, hero: heroAt, depth: depth, heading: heading,
                              loadout: loadout, texture: texture)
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
                              depth: CGFloat, heading: (torso: Double, legs: Double), loadout: RobotLoadout?,
                              texture: (String) -> SKTexture?) -> Bool {
        let removeAt = state.compact ? 0.12 : 0.42
        let installAt = state.compact ? 0.20 : 0.60
        let removedGroups = Self.groups(part)
        let beforeScale = CGFloat(ChassisGait.projectedHeight(1, robot: robot, formScale: state.beforeForm.scale) / cos(0.42))
        let afterScale = CGFloat(ChassisGait.projectedHeight(1, robot: robot, formScale: state.afterForm.scale) / cos(0.42))
        let beforeDuration = state.compact ? 0.15 : 0.55
        let afterDuration = state.compact ? 0.18 : 0.34
        let committed = state.hasCommitted
        if t < removeAt {
            fitted.root.isHidden = true
            guard draw(prior, build: state.before, form: state.beforeForm, at: hero, depth: depth, heading: heading,
                       loadout: loadout, texture: texture) else { isHidden = true; return false }
            installationAnchor = center(of: removedGroups, in: prior, fallback: hero)
            if !state.compact { drawScan(at: hero, scale: beforeScale, progress: t / removeAt, depth: depth) }
            return true
        }

        let oldPart = state.before[part]
        let newPart = state.after[part]
        let sharesCarrier = Self.keepsCarrier(part: part, old: oldPart, new: newPart)
        let beforeVisible = !committed && (sharesCarrier || t < removeAt + beforeDuration + (state.compact ? 0.035 : 0.22))
        prior.root.isHidden = !beforeVisible
        guard draw(fitted, build: state.after, form: state.afterForm, at: hero, depth: depth, heading: heading,
                   loadout: loadout, texture: texture) else { isHidden = true; return false }
        if beforeVisible {
            _ = draw(prior, build: state.before, form: state.beforeForm, at: hero, depth: depth + 0.08,
                     heading: heading, loadout: loadout, texture: texture)
        }
        var movingSeats: [CGPoint] = []
        if !committed {
            var oldPieces: [PhaseBlinkGroup: Piece] = [:]
            var newPieces: [PhaseBlinkGroup: Piece] = [:]
            var newOpacity = Self.allVisible
            for (index, group) in removedGroups.enumerated() {
                let outward = direction(group, from: fitted.chassis.assemblyPivots, center: hero)
                if sharesCarrier {
                    let q = Self.inOutCubic(Self.segment(t, removeAt, state.commitTime))
                    let oldSeat = prior.chassis.assemblyPivots[group] ?? hero
                    let fittedSeat = fitted.chassis.assemblyPivots[group] ?? oldSeat
                    let dx = fittedSeat.x - oldSeat.x, dy = fittedSeat.y - oldSeat.y
                    // The carrier, mount and equipment pivot about the same physical saddle.
                    let travel = sin(q * .pi)
                    let camber = state.compact ? 0 : travel * 0.19
                    let lift = state.compact ? 0 : travel * 2.8
                    let bearing = SIMD3(1.0, group == .leftArm ? -0.5 : 0.5, 0.25)
                    oldPieces[group] = Piece(shift: CGPoint(x: dx * q, y: dy * q), lift: lift, axis: bearing,
                                             angle: camber, alpha: CGFloat(1 - q))
                    newPieces[group] = Piece(shift: CGPoint(x: dx * (q - 1), y: dy * (q - 1)), lift: lift,
                                             axis: bearing, angle: camber)
                    movingSeats.append(CGPoint(x: oldSeat.x + dx * q, y: oldSeat.y + dy * q + lift * cos(0.42) * afterScale))
                    newOpacity[group] = CGFloat(q)
                    continue
                }
                let outDelay = Double(removedGroups.count - 1 - index) * (state.compact ? 0.035 : 0.22)
                let inDelay = Double(index) * (state.compact ? 0.065 : 0.55)
                let gone = Self.segment(t, removeAt + outDelay, removeAt + outDelay + beforeDuration)
                let arrival = Self.segment(t, installAt + inDelay, installAt + inDelay + afterDuration)
                let seed = Double(newPart.rank * 7 + 1)
                let sign = Self.modelHash(Double(group.rawValue + 7), seed + 3) < 0.5 ? -1.0 : 1.0
                let outwardDistance = CGFloat((state.compact ? 5.0 : 22.0) * Self.outCubic(gone)) * beforeScale
                let incomingDistance = CGFloat((state.compact ? 8.0 : 20.0) * (1 - Self.outBack(arrival))) * afterScale
                let drop = state.compact ? 0 : 9 * Self.outCubic(gone) - 30 * gone * gone
                oldPieces[group] = Piece(shift: CGPoint(x: outward.x * outwardDistance, y: outward.y * outwardDistance),
                                         lift: drop, axis: SIMD3(0.3, sign * 0.4, 1),
                                         angle: state.compact ? 0 : sign * 3.9 * gone,
                                         scale: state.compact ? 1 : CGFloat(1 - 0.3 * gone), alpha: CGFloat(1 - gone * gone))
                newPieces[group] = Piece(shift: CGPoint(x: outward.x * incomingDistance, y: outward.y * incomingDistance),
                                         lift: state.compact ? 0 : 6 * (1 - Self.outBack(arrival)),
                                         axis: SIMD3(0.4, sign * 0.3, 1),
                                         angle: state.compact ? 0 : sign * 2.8 * (1 - Self.outCubic(arrival)),
                                         scale: state.compact ? 1 : CGFloat(0.7 + 0.3 * Self.outCubic(arrival)))
                newOpacity[group] = CGFloat(min(1, arrival * 2.5))
            }
            if beforeVisible { apply(oldPieces, to: prior, scale: beforeScale, opacity: oldPieces.mapValues(\.alpha)) }
            apply(newPieces, to: fitted, scale: afterScale, opacity: newOpacity)
        }
        installationAnchor = center(of: movingSeats) ?? center(of: removedGroups, in: fitted, fallback: hero)
        if let anchor = installationAnchor {
            let show = state.compact ? Self.segment(t, 0.12, 0.28) : Self.segment(t, 0.52, 0.92)
            let hide = 1 - Self.segment(t, state.duration - (state.compact ? 0.195 : 0.35), state.duration)
            drawCallout(part, module: newPart, at: anchor, alpha: CGFloat(show * hide), depth: depth)
            let grip = Self.segment(t, removeAt, state.commitTime)
            let gate = Self.segment(t, removeAt, installAt) * (1 - Self.segment(t, state.commitTime, state.commitTime + 0.17))
            drawSocket(at: anchor, scale: afterScale, progress: grip,
                       alpha: CGFloat(gate * (state.compact ? 0.54 : 1)), depth: depth)
            if committed {
                let glow = 1 - Self.outCubic(Self.segment(t, state.commitTime, state.commitTime + 0.35))
                drawSeal(at: anchor, radius: 11 * afterScale, alpha: CGFloat(glow * (state.compact ? 0.56 : 0.9)), depth: depth)
                lightRig(fitted, amount: glow * (state.compact ? 0.22 : 0.43), focus: anchor, radius: 21 * afterScale)
            }
        }
        return true
    }

    private func renderForm(_ state: ChassisAssembly, t: Double, hero: CGPoint, depth: CGFloat,
                            heading: (torso: Double, legs: Double), loadout: RobotLoadout?,
                            texture: (String) -> SKTexture?) -> Bool {
        let lift = state.compact ? 0 : Self.formLift(t)
        let raised = CGPoint(x: hero.x, y: hero.y + lift)
        let rig = state.hasCommitted ? fitted : prior
        let unused = state.hasCommitted ? prior : fitted
        unused.root.isHidden = true
        let form = state.displayForm
        guard draw(rig, build: state.displayChassis, form: form, at: raised, depth: depth,
                   heading: heading, loadout: loadout, texture: texture) else { isHidden = true; return false }
        let amount: Double
        if state.compact {
            amount = t < state.commitTime ? 0.2 * Self.segment(t, 0.09, 0.32)
                : 0.2 * (1 - Self.outCubic(Self.segment(t, state.commitTime, 0.7)))
        } else if t < state.commitTime {
            amount = 1.05 * Self.outCubic(Self.segment(t, 0.25, 1.15)) * (1 - pow(Self.segment(t, 1.3, 1.6), 3))
        } else {
            amount = max(0, 0.55 * (1 - Self.outBack(Self.segment(t, 1.62, 2.45))))
        }

        let sine: CGFloat = sin(0.42), cosine: CGFloat = cos(0.42)
        let scale = max(CGFloat(ChassisGait.projectedHeight(1, robot: robot, formScale: form.scale)) / cosine, 0.01)
        let pivots = rig.chassis.assemblyPivots
        let axis = CGPoint(x: raised.x, y: raised.y + 23 * scale)
        var pieces: [PhaseBlinkGroup: Piece] = [:]
        var displaced: [PhaseBlinkGroup: CGPoint] = [:]
        for group in PhaseBlinkGroup.allCases {
            guard let hinge = pivots[group] else { continue }
            // Separate height and foreshortened forward travel before applying the source's radial spread.
            let altitude = Self.height(of: group) - 21
            let front = (CGFloat(hinge.y - axis.y) / scale - altitude * cosine) / sine
            let direction = SIMD3(Double((hinge.x - axis.x) / scale), Double(front), Double(altitude * 0.9))
            let length = max(1, sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z))
            let delta = direction * (amount * (4 + 0.6 * length) / length)
            let shift = CGPoint(x: CGFloat(delta.x) * scale, y: CGFloat(delta.y) * sine * scale)
            let h = Self.modelHash(Double(group.rawValue + 3), 7)
            let sign = group.rawValue.isMultiple(of: 2) ? 1.0 : -1.0
            pieces[group] = Piece(shift: shift, lift: delta.z, axis: SIMD3(0.65, (h - 0.5) * 1.5, 0.18),
                                  angle: state.compact ? 0 : sign * amount * (0.25 + 0.34 * h))
            displaced[group] = CGPoint(x: hinge.x + shift.x, y: hinge.y + shift.y + CGFloat(delta.z) * cosine * scale)
        }
        apply(pieces, to: rig, scale: scale, opacity: Self.allVisible)
        installationAnchor = displaced[.core] ?? pivots[.core] ?? axis
        let white = state.hasCommitted ? 1 - Self.outCubic(Self.segment(t, 1.6, 2.3)) : pow(Self.segment(t, 0.7, 1.6), 2)
        if !state.compact, amount > 0.05 {
            drawFormGuides(pivots: pivots, displaced: displaced, center: axis, depth: depth,
                           alpha: CGFloat(min(1, amount * 1.4) * (1 - 0.7 * white)))
        }
        if !state.compact, t >= 0.3, t < state.commitTime {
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
        if !state.compact {
            lightRig(rig, amount: white * (state.hasCommitted ? 0.66 : 0.88))
            if state.hasCommitted { drawSeal(at: axis, radius: 27 * scale, alpha: CGFloat(white * 0.78), depth: depth) }
        }
        return true
    }

    private func makeRig() -> FittedRig {
        let rig = FittedRig(robot: robot, groundScale: groundScale)
        addChild(rig.root)
        return rig
    }

    private func draw(_ rig: FittedRig, build: ChassisBuild, form: ChassisForm, at point: CGPoint, depth: CGFloat,
                      heading: (torso: Double, legs: Double), loadout: RobotLoadout?,
                      texture: (String) -> SKTexture?) -> Bool {
        let torso = Self.facing(heading.torso), legs = Self.facing(heading.legs)
        guard let layout = rig.chassis.renderRig(build, loadout: loadout, at: point, heading: torso,
            poseSuffixes: [], time: 0, airborne: 0, depth: depth, reduceMotion: true, legsHeading: legs,
            headFacing: .init(angle: heading.torso, torsoAngle: heading.torso), phaseBlinkActive: true,
            assemblyForm: form, texture: texture), layout.usesNeutralMountPose else {
            rig.root.isHidden = true
            return false
        }
        rig.root.isHidden = false
        rig.armory.renderLoadout(loadout, heroAt: layout.upperOrigin, bodyPose: ArmoryArt.bodyKey(robot: robot, heading: torso),
                                 heading: torso, time: 0, depth: depth, reduceMotion: true, modelScale: layout.scale,
                                 seatOffsets: layout.offsets, customArms: layout.customArms, customWeapons: layout.weapons,
                                 texture: texture)
        rig.chassis.setAssemblyAppearance(Self.allVisible)
        rig.armory.setAssemblyAppearance(Self.allVisible)
        return true
    }

    private func apply(_ pieces: [PhaseBlinkGroup: Piece], to rig: FittedRig, scale: CGFloat,
                       opacity: [PhaseBlinkGroup: CGFloat]) {
        let transforms = pieces.mapValues { piece in
            PhaseBlinkArt.GroupTransform(groundShift: piece.shift, lift: piece.lift, axis: piece.axis,
                                         angle: piece.angle, artScale: scale, modelScale: piece.scale)
        }
        let pose = PhaseBlinkArt.Pose(transforms: transforms)
        let pivots = rig.chassis.applyPhaseBlink(pose)
        rig.armory.applyPhaseBlink(pose, pivots: pivots)
        rig.chassis.setAssemblyAppearance(opacity)
        rig.armory.setAssemblyAppearance(opacity)
    }

    private func center(of groups: [PhaseBlinkGroup], in rig: FittedRig, fallback: CGPoint) -> CGPoint {
        center(of: groups.compactMap { rig.chassis.assemblyPivots[$0] }) ?? fallback
    }

    private func center(of points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        return CGPoint(x: points.reduce(0) { $0 + $1.x } / CGFloat(points.count),
                       y: points.reduce(0) { $0 + $1.y } / CGFloat(points.count))
    }

    private func direction(_ group: PhaseBlinkGroup, from pivots: [PhaseBlinkGroup: CGPoint], center: CGPoint) -> CGPoint {
        switch group {
        case .legs: return CGPoint(x: 0.12, y: -0.99)
        case .head: return CGPoint(x: 0.15, y: 0.98)
        case .core: return CGPoint(x: 0.74, y: 0.67)
        case .leftArm, .rightArm, .back:
            guard let point = pivots[group] else { return CGPoint(x: 0.6, y: 0.8) }
            let torso = pivots[.core] ?? center
            let angle = atan2(point.y - torso.y, point.x - torso.x)
            return CGPoint(x: cos(angle), y: sin(angle))
        }
    }

    private func angles(_ state: ChassisAssembly, t: Double, torsoHeading: Double, legsHeading: Double) -> (Double, Double) {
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

    private func restorePaint() {
        for entry in paint {
            entry.sprite.color = entry.color
            entry.sprite.colorBlendFactor = entry.blend
        }
        paint.removeAll(keepingCapacity: true)
    }

    private func lightRig(_ rig: FittedRig, amount: Double, focus: CGPoint? = nil, radius: CGFloat = 0) {
        guard amount > 0.01 else { return }
        func light(_ node: SKNode) {
            guard !node.isHidden else { return }
            if let sprite = node as? SKSpriteNode, sprite.texture != nil {
                let distance = focus.map { hypot(sprite.position.x - $0.x, sprite.position.y - $0.y) } ?? 0
                let strength = focus == nil ? 1 : max(0, 1 - distance / max(radius, 1))
                if strength > 0 {
                    paint.append(Paint(sprite: sprite, color: sprite.color, blend: sprite.colorBlendFactor))
                    sprite.color = .iskra(0xEAF6FF)
                    sprite.colorBlendFactor += (1 - sprite.colorBlendFactor) * CGFloat(amount) * strength
                }
            }
            for child in node.children { light(child) }
        }
        light(rig.root)
    }

    private func drawCallout(_ part: ChassisPart, module: ChassisModule, at anchor: CGPoint, alpha: CGFloat, depth: CGFloat) {
        guard alpha > 0.01 else { return }
        let elbow = CGPoint(x: anchor.x + 24, y: anchor.y + 22)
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

    private static func height(of group: PhaseBlinkGroup) -> CGFloat {
        switch group {
        case .legs: 8
        case .back: 28
        case .core: 24
        case .leftArm, .rightArm: 30
        case .head: 39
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

    private static func facing(_ angle: Double) -> Int {
        let index = Int((angle * 4 / .pi).rounded())
        return (index % 8 + 8) % 8
    }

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
