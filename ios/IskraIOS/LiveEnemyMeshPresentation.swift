import Foundation
import SpriteKit
import IskraCore

/// The same hull stays live as a swarm closes in. Only the frequency of
/// new joint poses varies. World movement and contact sockets stay attached.
@MainActor
final class LiveEnemyMeshPresentation {
    private static let spareLimit = 24
    static let foregroundLimit = 6
    private var foregroundIDs: Set<Int> = []
    private var visibleCount = 0

    struct Contact {
        let time: Double
        let health: Double
        let maximum: Double
        let bearing: Vector2
    }

    @MainActor private final class Slot {
        var impact = ArmorImpact()
        let projection = LiveHeroMeshPresentation(family: .enemy)
        var actuator: VanguardActuator?
        private var hullBar: SKSpriteNode?
        private var fill: SKSpriteNode?

        func integrity(_ fraction: CGFloat?, exposing: Bool, rise: CGFloat) {
            guard let fraction, fraction < 0.999 || exposing else {
                hullBar?.isHidden = true
                return
            }
            if hullBar == nil {
                let base = SKSpriteNode(color: .iskra(0x070E18), size: CGSize(width: 27, height: 3.2))
                let line = SKSpriteNode(color: .white, size: CGSize(width: 25, height: 1.65))
                line.anchorPoint = CGPoint(x: 0, y: 0.5)
                line.position.x = -12.5
                line.zPosition = 0.001
                base.zPosition = 0.004
                base.addChild(line)
                projection.addChild(base)
                hullBar = base
                fill = line
            }
            hullBar?.isHidden = false
            hullBar?.position.y = rise
            fill?.xScale = min(1, max(0, fraction))
            fill?.color = exposing ? .iskra(0xFFF9DC) : .iskra(0xFF7861)
        }

        var model: String?
        var lastStrideSample: Int?
        var pose: LiveHeroMeshPresentation.Pose?
    }

    private var active: [Int: Slot] = [:]
    private var available: [Slot] = []
    private var cadence = EnemyPoseCadence()

    func recordFrame(at time: TimeInterval) {
        cadence.recordFrame(at: time)
    }

    private var seen: Set<Int> = []

    static func cyclePeriod(for model: String) -> Double? {
        LiveHeroMeshPresentation.enemyCyclePeriod(for: model)
    }

    func isActive(id: Int) -> Bool {
        active[id].map { !$0.projection.isHidden } ?? false
    }

    func beginFrame(preferredIDs: Set<Int>? = nil, foreground: Set<Int> = []) {
        foregroundIDs = foreground
        visibleCount = preferredIDs?.count ?? 0
        seen.removeAll(keepingCapacity: true)
        if let preferredIDs {
            for id in active.keys.filter({ !preferredIDs.contains($0) }) { release(id) }
        }
    }

    func render(id: Int, model: String, heading: Double, stridePhase: Double, strideWeight: Double,
                at position: CGPoint, depth: CGFloat, radius: Double? = nil,
                scale: CGFloat = 1, alpha: CGFloat = 1, opening: Double = 0, integrity: CGFloat? = nil,
                drive: VanguardPose? = nil, progress: Double? = nil, quiet: Bool = false, frozen: Bool = false,
                light: ArmorLight = .unlit, contact: Contact? = nil, in parent: SKNode) -> Bool {
        if seen.contains(id) { return isActive(id: id) }
        guard let referenceRadius = LiveHeroMeshPresentation.enemyReferenceRadius(for: model),
              heading.isFinite, stridePhase.isFinite, strideWeight.isFinite else { return false }
        let hullScale = scale * CGFloat((radius ?? referenceRadius) / referenceRadius)
        guard hullScale.isFinite, hullScale > 0 else { return false }

        let slot: Slot
        if let current = active[id] {
            slot = current
        } else {
            slot = available.popLast() ?? Slot()
            active[id] = slot
        }
        if slot.projection.parent !== parent {
            slot.projection.removeFromParent()
            parent.addChild(slot.projection)
        }
        seen.insert(id)

        let weight = min(max(strideWeight, 0), 1)
        let phase = weight == 0 ? 0 : stridePhase - floor(stridePhase)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: phase, strideWeight: weight, recoil: opening)
        if let contact {
            pose.armorLight = slot.impact.sample(light:light,at:contact.time,health:contact.health,maximum:contact.maximum,
                                                 towardsPilot:contact.bearing,quiet:quiet || frozen)
        }
        let heroRange = foregroundIDs.contains(id)
        let sample = drive == nil
            ? cadence.crowdSample(for: id, foreground: heroRange, visibleCount: visibleCount)
            : nil
        let refreshStride = sample == nil || sample != slot.lastStrideSample
        let needsPaint = slot.pose.map {
            Self.needsPaint(from: $0, to: pose, refreshStride: refreshStride, foreground: heroRange)
        } ?? true
        // Keep the planted feet, raised claw and exact bearing on ice.
        // Releasing ice returns to the sampled live pose without resetting
        // the actor or tinting the next owner of a pooled projection.
        if slot.model != model || (needsPaint && !frozen) {
            slot.lastStrideSample = sample
            slot.pose = pose
            slot.model = model
        } else if frozen && needsPaint {
            slot.pose?.armorLight = pose.armorLight
            slot.pose?.recoil = opening
        }
        slot.integrity(integrity, exposing: drive?.phase == .vent,
                       rise: drive?.kind == .fork ? 36 : drive?.kind == .ram ? 30 : 24)
        slot.projection.alpha = alpha
        slot.projection.setFrostCast(frozen)
        let displayed = slot.projection.render(model: model, pose: slot.pose ?? pose, at: position, depth: depth, scale: hullScale)
        if let drive, displayed, drive.phase != .pursue {
            let actuator = slot.actuator ?? VanguardActuator()
            slot.actuator = actuator
            if actuator.parent !== parent {
                actuator.removeFromParent()
                parent.addChild(actuator)
            }
            actuator.alpha = alpha
            actuator.zPosition = depth
            actuator.paint(drive, at: CGFloat(progress ?? drive.progress), heading: CGFloat(heading),
                           projection: slot.projection, opening: CGFloat(opening), quiet: quiet)
        } else {
            slot.actuator?.isHidden = true
        }
        return displayed
    }

    func socket(named name: String, id: Int) -> CGPoint? {
        active[id]?.projection.socket(named: name)
    }

    func endFrame() {
        for id in active.keys.filter({ !seen.contains($0) }) { release(id) }
    }

    func removeAll() {
        for id in Array(active.keys) { release(id) }
        seen.removeAll(keepingCapacity: true)
    }

    private func release(_ id: Int) {
        guard let slot = active.removeValue(forKey: id) else { return }
        slot.actuator?.removeFromParent()
        slot.projection.recycle()
        slot.model = nil
        slot.impact = ArmorImpact()
        slot.pose = nil
        slot.lastStrideSample = nil
        if available.count < Self.spareLimit { available.append(slot) }
    }

    private static func needsPaint(from previous: LiveHeroMeshPresentation.Pose, to next: LiveHeroMeshPresentation.Pose,
                                   refreshStride: Bool, foreground: Bool) -> Bool {
        let turn = (next.torsoHeading - previous.torsoHeading).truncatingRemainder(dividingBy: 2 * .pi)
        let headingChange = min(abs(turn), 2 * .pi - abs(turn))
        let phaseChange = abs(next.stridePhase - previous.stridePhase)
        let animationChange = min(phaseChange, 1 - phaseChange)
        // A major change in facing (or an opening plate) bypasses the cadence.
        let turnThreshold: Double = refreshStride ? .pi / 120 : foreground ? .pi / 20 : .pi / 8
        let a = previous.armorLight, b = next.armorLight
        let lightChanged = a != b && (refreshStride || abs(a.power-b.power) > 0.075
            || abs(a.pitch-b.pitch) > 0.006 || a != .unlit && b == .unlit)
        return lightChanged || abs(next.recoil - previous.recoil) > 0.009 || headingChange > turnThreshold
            || (previous.strideWeight == 0) != (next.strideWeight == 0)
            || abs(next.strideWeight - previous.strideWeight) > 0.02
            || (refreshStride && animationChange * max(previous.strideWeight, next.strideWeight) > 1 / 120)
    }
}

/// One short effect attached to each specialist. All positions are read
/// from the painted 3D pose. The attack clock, not the render rate, drives
/// the glow, launch and exhaust. No actions survive a stagger or a death.
@MainActor
private final class VanguardActuator: SKNode {
    private let outer = SKShapeNode()
    private let heart = SKShapeNode()
    private let lamp = SKSpriteNode(texture: DetonationArt.bloom)

    override init() {
        super.init()
        name = "patrol-actuator"
        lamp.colorBlendFactor = 1
        lamp.blendMode = .add
        addChild(lamp)
        for node in [outer, heart] {
            node.lineJoin = .round
            node.strokeColor = .clear
            node.lineWidth = 0
            addChild(node)
        }
    }

    required init?(coder: NSCoder) { nil }

    func paint(_ drive: VanguardPose, at phase: CGFloat, heading: CGFloat,
               projection: LiveHeroMeshPresentation, opening: CGFloat, quiet: Bool) {
        isHidden = false
        lamp.isHidden = true
        outer.isHidden = true
        heart.isHidden = true
        let t = min(1, max(0, phase))
        let floor = BattleScene.groundScale
        let axis = atan2(sin(heading) * floor, cos(heading))
        let above: CGFloat = 0.001
        let shell = CGMutablePath(), core = CGMutablePath()
        var depth = above
        var energy: CGFloat = 1
        var accent: UIColor = .iskra(0xFF9353)
        var white: UIColor = .iskra(0xFFF4BB)

        func glow(_ point: CGPoint, _ size: CGFloat, _ strength: CGFloat) {
            lamp.isHidden = false
            lamp.position = point
            lamp.size = CGSize(width: size, height: size)
            lamp.color = accent
            lamp.alpha = strength * (quiet ? 0.46 : 1)
        }
        func fin(_ path: CGMutablePath, _ origin: CGPoint, _ a: CGFloat,
                 _ span: CGFloat, _ width: CGFloat, _ sweep: CGFloat = 0) {
            let dx = cos(a), dy = sin(a)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: origin.x + dx*x - dy*y, y: origin.y + dy*x + dx*y)
            }
            path.move(to: point(-0.15 * span, 0))
            path.addLine(to: point(0.16 * span, width))
            path.addLine(to: point(span, sweep))
            path.addLine(to: point(0.29 * span, -0.75 * width))
            path.closeSubpath()
        }
        func cell(_ center: CGPoint, _ r: CGFloat, _ alpha: CGFloat = 0) {
            for i in 0..<6 {
                let a = alpha + CGFloat(i) * .pi / 3
                let p = CGPoint(x: center.x + r*cos(a), y: center.y + r*sin(a))
                if i == 0 { shell.move(to: p) } else { shell.addLine(to: p) }
            }
            shell.closeSubpath()
            fin(core, center, alpha, r * 0.76, r * 0.46)
            fin(core, center, alpha + .pi, r * 0.76, r * 0.46)
        }

        guard let vent = projection.socket(named: "vent") else { isHidden = true; return }
        if drive.phase == .vent {
            // The same exposed bearing means bonus damage on all patrols.
            accent = .iskra(0xFFBC54)
            white = .iskra(0xFFFFED)
            energy = opening
            glow(vent, 19 + 10 * opening, opening * 0.91)
            cell(vent, 2.85 * opening, .pi / 6)
            if !quiet && t < 0.51 {
                let lift = t * 1.91
                for direction: CGFloat in [-1, 1] {
                    let p = CGPoint(x: vent.x + direction * (2 + 5*lift), y: vent.y + lift * lift * 9)
                    fin(shell, p, .pi/2 - direction*0.52, 4.7*(1-lift), 0.73)
                }
            }
        } else {
            switch drive.kind {
            case .ram:
                let rush = drive.phase == .strike
                let heat = rush ? min(1, (1-t)*5) : t*t
                accent = .iskra(0xFF7024)
                energy = 0.2 + 0.8*heat
                glow(vent, 17 + 13*heat, 0.88*heat)
                // No light leaks through the rear casing on an uphill rush.
                depth = sin(heading) < 0 ? -0.004 : above
                for (i,key) in ["exhaustL","exhaustR"].enumerated() {
                    guard let pipe = projection.socket(named: key) else { continue }
                    let beat: CGFloat = quiet ? 1 : 0.94 + sin(t*31 + CGFloat(i)*2.1)*0.07
                    let length = quiet ? 4 : (rush ? 24 : 6) * heat * beat
                    let width: CGFloat = rush && !quiet ? 3.14 : 1.9
                    fin(shell, pipe, axis + .pi, length + 1.6, width)
                    fin(core, pipe, axis + .pi, 1.24 + 0.68*length, 0.48*width)
                }
            case .fork:
                accent = .iskra(0xFF3960)
                white = .iskra(0xFFF0E1)
                let shot = drive.phase == .strike
                energy = shot ? max(0,1-t*1.65) : 0.2 + 0.8*t
                depth = sin(heading) > 0.14 ? -0.003 : above
                for key in ["muzzleL","muzzleR"] {
                    guard let bore = projection.socket(named: key) else { continue }
                    cell(bore, 1.25 + 1.5*energy, axis)
                    if shot && !quiet {
                        fin(shell, bore, axis, 15*energy, 2.36)
                        fin(core, bore, axis, 10*energy, 1.15)
                    } else if !quiet {
                        fin(shell, bore, axis, 2.2 + 5.2*t*t, 0.84)
                    }
                }
            case .rotor:
                accent = .iskra(0xEE337C)
                white = .iskra(0xFFF1FA)
                let target = CGPoint(x: CGFloat(drive.target.x), y: CGFloat(drive.target.y)*floor)
                // The ground contact is owned by the warning plane.
                if drive.phase == .strike { isHidden = true; return }
                let flight = max(0, (t - 0.42) / 0.58)
                if flight == 0 || quiet {
                    let charge = min(1, t / 0.42)
                    glow(vent, 15 + 18*charge, charge*0.84)
                    cell(vent, 1.5 + 2.6*charge)
                } else {
                    func point(_ p: CGFloat) -> CGPoint {
                        CGPoint(x: vent.x + (target.x-vent.x)*p,
                                y: vent.y + (target.y-vent.y)*p + 132*p*(1-p))
                    }
                    let head = point(flight), tail = point(max(0,flight-0.09))
                    let angle = atan2(tail.y-head.y, tail.x-head.x)
                    let length = hypot(head.x-tail.x, head.y-tail.y)
                    glow(head, 27, 0.91)
                    fin(shell, head, angle, length, 2.51)
                    fin(core, head, angle, length*0.72, 0.93)
                    cell(head, 4.6, flight*4)
                }
            }
        }
        lamp.zPosition = depth - 0.0002
        outer.zPosition = depth
        heart.zPosition = depth + 0.0002
        outer.path = shell
        heart.path = core
        outer.fillColor = accent
        heart.fillColor = white
        outer.alpha = energy
        heart.alpha = energy
        outer.isHidden = energy <= 0.01
        heart.isHidden = energy <= 0.01
    }
}
