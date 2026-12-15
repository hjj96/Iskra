import Foundation
import IskraCore
import SpriteKit
import UIKit

@MainActor
final class FlameStreamArt: SKNode {
    private struct FlameTextures {
        let tongue: SKTexture
        let halo: SKTexture

        init(_ stage: String) {
            tongue = SKTexture(imageNamed: "shot-flame-tongue-\(stage)")
            halo = SKTexture(imageNamed: "shot-flame-halo-\(stage)")
        }
    }

    @MainActor private final class Droplet: SKNode {
        let tongue = SKSpriteNode(texture: nil, color: .white, size: .zero)
        let halo = SKSpriteNode(texture: nil, color: .white, size: .zero)
        let tip = SKSpriteNode(texture: FlameStreamArt.hotTip, color: .white, size: .zero)

        override init() {
            super.init()
            glowLayer(halo, named: "web-flame-halo", depth: 0)
            glowLayer(tongue, named: "web-flame-tongue", depth: 0.00001)
            glowLayer(tip, named: "web-flame-tip", depth: 0.00002)
            // Canvas draws the bottom of the tongue 2.75 sizes ahead of the particle center.
            tongue.anchorPoint = CGPoint(x: 0.5, y: 2.75 / 3.2)
        }

        required init?(coder: NSCoder) { nil }

        private func glowLayer(_ node: SKSpriteNode, named name: String, depth: CGFloat) {
            node.name = name
            node.blendMode = .add
            node.zPosition = depth
            addChild(node)
        }
    }

    private static let hot = FlameTextures("hot")
    private static let warm = FlameTextures("warm")
    private static let fading = FlameTextures("fading")
    private static let hotTip = SKTexture(imageNamed: "shot-flame-tip")
    private var droplets: [Droplet] = []
    private var jetLayers: [SKShapeNode] = []
    private var birthOrigins: [Int: CGPoint] = [:]
    private var previousEmission: (seed: Int, age: Double, rate: Double, muzzle: CGPoint)?

    func render(from start: CGPoint, to end: CGPoint, radius: Double, age: Double, emissionDuration: Double,
                sizeScale: CGFloat = 1, seed: Int, reduceMotion: Bool, rate: Double = 38, cone: Double? = nil,
                lifetime: Double = 0.42, groundScale: CGFloat = 1, heading: Double? = nil,
                angularVelocity: Double = 0, emissionDelay: Double = 0, protectedArea: CGRect? = nil,
                warnings: GroundWarningCoverage = GroundWarningCoverage(),
                onSmoke: ((_ center: CGPoint, _ velocity: CGPoint, _ delay: Double, _ radius: CGFloat) -> Void)? = nil) {
        for layer in jetLayers { layer.isHidden = true }
        let dx = end.x - start.x, dy = end.y - start.y
        let verticalScale = max(0.01, groundScale)
        let span = hypot(dx, dy / verticalScale)
        guard age >= emissionDelay, age < emissionDuration + lifetime, span > 0.01, rate > 0, lifetime > 0 else {
            hideDroplets(after: 0)
            return
        }

        // The original emits the flame in the ground plane. Project its transverse drift
        // separately so an angled nozzle keeps the same spread and straight centerline.
        let angle = CGFloat(heading ?? Double(atan2(dy / verticalScale, dx)))
        let across = CGPoint(x: -sin(angle), y: cos(angle) * verticalScale)
        let halfAngle = CGFloat(cone.map { min(abs($0) * 0.5, .pi * 0.4) } ?? Double(atan2(max(0, radius), span)))
        let prior = previousEmission.flatMap { sample in
            sample.seed == seed && sample.rate == rate && sample.age <= age ? sample : nil
        }
        if prior == nil { birthOrigins.removeAll(keepingCapacity: true) }
        previousEmission = (seed, age, rate, start)
        let first = max(0, Int(ceil((age - emissionDelay - lifetime) * rate)))
        let last = min(Int(ceil((emissionDuration - emissionDelay) * rate)) - 1,
                       Int(floor((age - emissionDelay) * rate)))
        guard first <= last else { hideDroplets(after: 0); return }

        var index = 0
        for ordinal in first...last {
            let emittedAt = emissionDelay + Double(ordinal) / rate
            let particleAge = age - emittedAt
            let remaining = 1 - particleAge / lifetime
            guard remaining > 0 else { continue }
            let storedOrigin = birthOrigins[ordinal]
            let origin: CGPoint
            if let storedOrigin {
                origin = storedOrigin
            } else if let prior, age > prior.age {
                let mix = CGFloat(min(1, max(0, (emittedAt - prior.age) / (age - prior.age))))
                origin = CGPoint(x: prior.muzzle.x + (start.x - prior.muzzle.x) * mix,
                                 y: prior.muzzle.y + (start.y - prior.muzzle.y) * mix)
            } else {
                origin = start
            }
            birthOrigins[ordinal] = origin
            let randomAngle = Self.random(seed, ordinal, salt: 31) * 2 - 1
            let speed = 0.85 + Self.random(seed, ordinal, salt: 73) * 0.30
            let drift = halfAngle * randomAngle + CGFloat(angularVelocity * emittedAt)
            let reach = CGFloat(particleAge / lifetime) * speed
            let vx = dx * cos(drift) + across.x * span * sin(drift)
            let vy = dy * cos(drift) + across.y * span * sin(drift)
            if let onSmoke, storedOrigin == nil, Self.random(seed, ordinal, salt: 137) < 0.30 {
                let center = CGPoint(x: origin.x + speed * vx, y: origin.y + speed * vy)
                let driftSpeed = speed * 0.15 / CGFloat(lifetime)
                let smokeVelocity = CGPoint(x: vx * driftSpeed, y: vy * driftSpeed + 14 * verticalScale)
                let smokeRadius = CGFloat(6 + 28 * lifetime) * sizeScale * 0.70
                onSmoke(center, smokeVelocity, lifetime - particleAge, smokeRadius)
            }
            let size = CGFloat((6 + 28 * particleAge) * 1.2) * sizeScale
            let opacity = CGFloat(min(1, remaining * 2))
            let textures = remaining > 0.72 ? Self.hot : remaining > 0.42 ? Self.warm : Self.fading
            let droplet = self.droplet(at: index)

            droplet.isHidden = false
            droplet.position = CGPoint(x: origin.x + vx * reach, y: origin.y + vy * reach)
            let overlap = Self.protectedCoverage(at: droplet.position, in: protectedArea)
            // The broad tongue extends well beyond its anchor. Sample it separately
            // so that the core still leads the stream across a danger marking.
            let forward = size * 1.15 / max(0.01, hypot(vx, vy))
            let middle = CGPoint(x: droplet.position.x + vx * forward, y: droplet.position.y + vy * forward)
            let haloOpacity = warnings.opacity(at: droplet.position, radius: size * 1.2)
            let tongueOpacity = warnings.opacity(at: middle, radius: size)
            droplet.halo.texture = textures.halo
            droplet.halo.size = CGSize(width: size * 2.4, height: size * 2.4)
            droplet.halo.alpha = opacity * (reduceMotion ? 0.23 : 0.35) * (1 - 0.88 * overlap) * haloOpacity
            droplet.tongue.texture = textures.tongue
            droplet.tongue.size = CGSize(width: size, height: size * 3.2)
            droplet.tongue.zRotation = atan2(vy, vx) + .pi / 2
            droplet.tongue.alpha = opacity * 0.6 * (1 - 0.75 * overlap) * (0.28 + 0.72 * tongueOpacity)
            droplet.tip.isHidden = reduceMotion || remaining <= 0.6
            if !droplet.tip.isHidden {
                droplet.tip.size = CGSize(width: size * 0.6, height: size * 0.6)
                droplet.tip.alpha = CGFloat((remaining - 0.6) * 1.1) * (1 - 0.84 * overlap)
            }
            index += 1
        }
        hideDroplets(after: index)
    }

    func renderForgeJet(from start: CGPoint, to end: CGPoint, radius: CGFloat, time: Double,
                        reduceMotion: Bool, groundScale: CGFloat, heading: Double) {
        hideDroplets(after: 0)
        let layers = preparedJetLayers()
        let across = CGPoint(x: -sin(heading), y: cos(heading) * groundScale)
        func point(_ travel: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: start.x + (end.x - start.x) * travel + across.x * side,
                    y: start.y + (end.y - start.y) * travel + across.y * side)
        }
        let swell: CGFloat = reduceMotion ? 1 : CGFloat(0.93 + 0.07 * sin(time * 17))
        layers[0].path = Self.polygon([point(0, -2.7), point(0.74, -radius), end, point(0.74, radius), point(0, 2.7)])
        layers[0].fillColor = UIColor.iskra(0xD26435).withAlphaComponent(0.28)
        layers[1].path = Self.polygon([point(0, -1.65), point(0.49, -radius * 0.49 * swell), point(0.94, 0),
                                      point(0.49, radius * 0.49 * swell), point(0, 1.65)])
        layers[1].fillColor = UIColor.iskra(0xFFAC62).withAlphaComponent(0.8)
        layers[2].path = Self.polygon([point(0, -1.35), point(0.32, -radius * 0.21), point(0.65, 0),
                                      point(0.32, radius * 0.21), point(0, 1.35)])
        layers[2].fillColor = UIColor.iskra(0xFFF2CA).withAlphaComponent(0.8)
    }

    func renderThermalVent(at start: CGPoint, radius: CGFloat, heading: Double, halfAngle: Double = 0.50, age: CGFloat, groundScale: CGFloat,
                           reduceMotion: Bool) {
        hideDroplets(after: 0)
        let layers = preparedJetLayers()
        let remaining = 1 - age
        func rim(_ reach: CGFloat) -> [CGPoint] {
            (0...16).map { i in
                let angle = heading + (Double(i) / 8 - 1) * halfAngle
                return CGPoint(x: start.x + cos(angle) * reach, y: start.y + sin(angle) * reach * groundScale)
            }
        }
        layers[0].name = "web-thermal-vent"
        layers[0].path = Self.polygon([start] + rim(radius))
        layers[0].fillColor = UIColor.iskra(0xFFAD57).withAlphaComponent(0.14 * remaining)
        layers[0].strokeColor = UIColor.iskra(0xFFAD57).withAlphaComponent(0.8 * remaining)
        layers[0].lineWidth = 1.6
        let arc = CGMutablePath()
        arc.addLines(between: rim(radius * (0.3 + 0.7 * age)))
        layers[1].path = arc
        layers[1].fillColor = .clear
        layers[1].strokeColor = layers[0].strokeColor
        layers[1].lineWidth = 1.6
        layers[1].isHidden = reduceMotion
        layers[2].isHidden = true
    }

    private func droplet(at index: Int) -> Droplet {
        if index < droplets.count { return droplets[index] }
        let droplet = Droplet()
        droplet.zPosition = CGFloat(index) * 0.0001
        droplets.append(droplet)
        addChild(droplet)
        return droplet
    }

    private func hideDroplets(after count: Int) {
        for droplet in droplets.dropFirst(count) { droplet.isHidden = true }
    }

    private func preparedJetLayers() -> [SKShapeNode] {
        if jetLayers.isEmpty {
            let names = ["web-forgejet-sheath", "web-forgejet-stream", "web-forgejet-core"]
            jetLayers = names.enumerated().map { index, name in
                let layer = SKShapeNode()
                layer.name = name
                layer.zPosition = CGFloat(index) * 0.0001
                addChild(layer)
                return layer
            }
        }
        for layer in jetLayers {
            layer.isHidden = false
            layer.lineWidth = 0
        }
        return jetLayers
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    fileprivate static func protectedCoverage(at point: CGPoint, in area: CGRect?) -> CGFloat {
        guard let area, !area.isEmpty, area.contains(point) else { return 0 }
        let x = 2 * (point.x - area.midX) / area.width
        let y = 2 * (point.y - area.midY) / area.height
        let strength = max(0, min(1, (1 - hypot(x, y)) / 0.75))
        return strength * strength * (3 - 2 * strength)
    }

    fileprivate static func random(_ seed: Int, _ ordinal: Int, salt: UInt64) -> CGFloat {
        var value = UInt64(bitPattern: Int64(seed)) &+ UInt64(ordinal) &* 0x9E3779B97F4A7C15 &+ salt
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return CGFloat(Double(value >> 11) / 9_007_199_254_740_992)
    }
}

/// Smoke and light outlive the stream packets and stay below warning lines and actors.
@MainActor
private final class FlameAtmosphereArt: SKNode {
    private struct Smoke {
        let origin: CGPoint
        let velocity: CGPoint
        let startsAt: Double
        let radius: CGFloat
    }

    private struct Light {
        let center: CGPoint
        let startsAt: Double
    }

    private static let smokeTexture = SKTexture(imageNamed: "shot-flame-smoke")
    private static let lightTexture = SKTexture(imageNamed: "shot-flame-floor-light")
    private var smoke = [Smoke]()
    private var lights = [Light]()
    private var smokeNodes = [SKSpriteNode]()
    private var lightNodes = [SKSpriteNode]()

    override init() {
        super.init()
        name = "web-flame-atmosphere"
        zPosition = -0.06
    }

    required init?(coder: NSCoder) { nil }

    func addSmoke(at center: CGPoint, velocity: CGPoint, startsAt: Double, radius: CGFloat) {
        guard smoke.count < 64 else { return }
        smoke.append(Smoke(origin: center, velocity: velocity, startsAt: startsAt, radius: radius))
    }

    func addLight(at center: CGPoint, startsAt: Double) {
        guard lights.count < 32 else { return }
        lights.append(Light(center: center, startsAt: startsAt))
    }

    func render(at time: Double, groundScale: CGFloat, reduceMotion: Bool, protectedArea: CGRect?,
                warnings: GroundWarningCoverage) {
        smoke.removeAll { time - $0.startsAt >= 0.6 }
        lights.removeAll { time - $0.startsAt >= 0.3 }
        var smokeCount = 0
        for puff in smoke where puff.startsAt <= time {
            let age = time - puff.startsAt
            let radius = puff.radius * (reduceMotion ? 1 : CGFloat(1 + 1.6 * age))
            let travel = reduceMotion ? 0 : CGFloat((1 - exp(-1.5 * age)) / 1.5)
            let node: SKSpriteNode
            if smokeCount < smokeNodes.count {
                node = smokeNodes[smokeCount]
            } else {
                node = SKSpriteNode(texture: Self.smokeTexture, color: .white, size: .zero)
                node.name = "web-flame-smoke"
                node.zPosition = 0.02
                addChild(node)
                smokeNodes.append(node)
            }
            node.isHidden = false
            node.position = CGPoint(x: puff.origin.x + puff.velocity.x * travel, y: puff.origin.y + puff.velocity.y * travel)
            node.size = CGSize(width: radius * 2, height: radius * 2 * groundScale)
            let overlap = FlameStreamArt.protectedCoverage(at: node.position, in: protectedArea)
            node.alpha = CGFloat(1 - age / 0.6) * (reduceMotion ? 0.22 : 0.32) * (1 - overlap * 0.65)
                * warnings.opacity(at: node.position, radius: radius)
            smokeCount += 1
        }
        for node in smokeNodes.dropFirst(smokeCount) { node.isHidden = true }

        var lightCount = 0
        for light in lights where light.startsAt <= time {
            let age = time - light.startsAt
            let node: SKSpriteNode
            if lightCount < lightNodes.count {
                node = lightNodes[lightCount]
            } else {
                node = SKSpriteNode(texture: Self.lightTexture, color: .white, size: .zero)
                node.name = "web-flame-floor-light"
                node.blendMode = .add
                addChild(node)
                lightNodes.append(node)
            }
            node.isHidden = false
            node.position = light.center
            node.size = CGSize(width: 140, height: 140 * groundScale)
            let overlap = FlameStreamArt.protectedCoverage(at: node.position, in: protectedArea)
            node.alpha = CGFloat(1 - age / 0.3) * (reduceMotion ? 0.15 : 0.25) * (1 - overlap * 0.65)
                * warnings.opacity(at: node.position, radius: node.size.width / 2)
            lightCount += 1
        }
        for node in lightNodes.dropFirst(lightCount) { node.isHidden = true }
    }
}

/// Authored module textures share the player's world-space root. The animated socket
/// offset keeps each selected model seated as the original chassis moves.
@MainActor
final class BattleArmoryPresentation: SKNode {
    private struct Fitting {
        let layer: PhaseBlinkArt.Layer
        let sprite: SKSpriteNode
        var textureKey: String
        var equipmentKey: String
        var installedAt: Double
        var sawScale: CGFloat?
        var emptySawCradle = false
        var arm: SKSpriteNode?
        var armKey: String?
        var saddle: SKSpriteNode?
        var saddleKey: String?
        var tubes: [Int: SKSpriteNode] = [:]
        var tubeKeys: [Int: String] = [:]
    }

    private struct StockArm {
        let image: String
        let seat: BattleChassisPresentation.WeaponSeat
    }

    private struct MechanismEmitter {
        let key: String
        let rest: String
        let origin: CGPoint
        let scale: CGFloat
        let pivot: CGPoint
        let rotation: CGFloat
    }

    private struct LiveSockets {
        let points: [String: CGPoint]
        let sawSlot: MountSlot?
        let modelScale: CGFloat
    }

    private struct SawCradleTile: Decodable {
        let sheet: String
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
    }

    @MainActor private struct EffectNodes {
        let outer = SKShapeNode()
        let core = SKShapeNode()
        let bevel: SKShapeNode?
        let detail: SKShapeNode?
        let cryoLight: SKSpriteNode?

        init(weaponAccent: Bool, cryoBeam: Bool) {
            bevel = weaponAccent ? SKShapeNode() : nil
            detail = weaponAccent ? SKShapeNode() : nil
            cryoLight = cryoBeam ? SKSpriteNode(texture: BattleArmoryPresentation.cryoLightTexture,
                                               color: .white, size: .zero) : nil
            if let bevel { core.addChild(bevel) }
            if let detail { core.addChild(detail) }
            if let cryoLight { core.addChild(cryoLight) }
        }
    }

    private enum GroundCue {
        case radar, allyExpiry
    }

    private struct FlameSample {
        let age: Double
        let emission: WeaponFlameEmission?
        let thermalVentHalfAngle: Double?
        var illuminatesFloor = false
    }

    private struct FlameInstance {
        let art: FlameStreamArt
        let muzzle: CGPoint
        var nextLightSample = 0
    }

    private struct EffectPose {
        let id: Int
        let kind: WeaponEffectKind
        let location: CGPoint
        let target: CGPoint
        let emitter: CGPoint?
        let tint: UIColor
        let radius: Double
        let heading: Double
        let age: CGFloat
        let visor: Bool
        var overdrive: PrototypeOverdriveVisualKind? = nil
        var triangleTips: [CGPoint] = []
        var groundCue: GroundCue? = nil
        var cryoBeam = false
        var flame: FlameSample? = nil
        var weapon: WeaponID? = nil
        var evolution: EvolutionID? = nil
        var fieldArt: HeroFieldArt.Cue? = nil
        var auxiliaryBeam = false

        var floorMark: Bool {
            // The robot occludes traces from the far pad as it turns or dashes.
            groundCue != nil || kind == .warning || kind == .zone || kind == .guidance || kind == .swing
        }
        var thunderclap: Bool { evolution == .stormdome && kind == .blast }

        var weaponAccent: Bool {
            switch (weapon, kind) {
            case (.rail, .warning), (.rail, .beam), (.rail, .impact), (.arc, .arc),
                 (.cryo, .beam), (.shock, .zone), (.shock, .warning), (.shock, .swing),
                 (.deflector, .shield): true
            default: thunderclap
            }
        }
    }

    private let robot: RobotID
    private let groundScale: CGFloat
    private var fittings: [MountSlot: Fitting] = [:]
    private var sawCradleTextures = [String: SKTexture]()
    private var phaseBlinkApplied = false
    private var effectNodes: [Int: EffectNodes] = [:]
    private var fieldInstances: [Int: HeroFieldArt] = [:]
    private let swarmLayer = SKNode()
    private var swarmParticles: [SKSpriteNode] = []
    private var swarmEvolution: EvolutionID?
    private var swarmTexture: SKTexture?
    private var swarmCount = 0
    private var flameInstances: [Int: FlameInstance] = [:]
    private lazy var flameAtmosphere: FlameAtmosphereArt = {
        let art = FlameAtmosphereArt()
        groundCueLayer.addChild(art)
        return art
    }()
    let groundCueLayer = SKNode()
    private lazy var siegeGuide: SKShapeNode = {
        let guide = SKShapeNode()
        guide.name = "siege-slug-sight-line"
        guide.lineCap = .round
        groundCueLayer.addChild(guide)
        return guide
    }()
    private var emitters: [MountSlot: CGPoint] = [:]
    private var mechanismEmitters: [MountSlot: MechanismEmitter] = [:]
    private var liveSockets: LiveSockets?
    private lazy var pivots = Self.loadMetrics("ArmoryPivots")
    private lazy var muzzles = Self.loadMetrics("ArmoryMuzzles")
    private lazy var chassisSockets = Self.loadMetrics("ChassisSockets")
    private lazy var chassisMuzzles = Self.loadMetrics("ChassisEmitters")
    private lazy var rosterSockets = Self.loadMetrics("RosterSockets")
    private lazy var rightRailSeats = Self.loadMetrics("RightRailSeats")
    private lazy var mechanismSockets = Self.loadMetrics("MechanismSockets")
    private lazy var mechanismMuzzles = Self.loadMetrics("MechanismMuzzles")
    private lazy var mechanismMarks = Self.loadMetrics("MechanismMarks")
    private lazy var armFitSockets = Self.loadMetrics("ArmFitSockets")
    private lazy var editionSockets = Self.loadMetrics("WeaponEditionSockets")
    private lazy var editionMuzzles = Self.loadMetrics("WeaponEditionMuzzles")
    private lazy var editionMarks = Self.loadMetrics("WeaponEditionMarks")
    private lazy var saddleSockets = Self.loadMetrics("WeaponSaddleSockets")
    private lazy var saddleScales = Self.loadMetrics("WeaponSaddleScales")
    private static let mechanismFrames = loadMetrics("MechanismFrames")
    private static let armFitFrames = loadMetrics("ArmFitFrames")
    private static let editionFrames = loadMetrics("WeaponEditionFrames")
    private static let saddleFrames = loadMetrics("WeaponSaddleFrames")
    private static let sawCradleTiles: [String: SawCradleTile] = {
        guard let data = NSDataAsset(name: "SawCradleAtlases")?.data else { return [:] }
        return (try? JSONDecoder().decode([String: SawCradleTile].self, from: data)) ?? [:]
    }()

    init(robot: RobotID, groundScale: CGFloat) {
        self.robot = robot
        self.groundScale = groundScale
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func emitter(at slot: MountSlot, port: WeaponMountPort? = nil) -> CGPoint? {
        if let liveSockets {
            let anchor = port?.sourceAnchor(in: slot) ?? slot.rawValue
            return liveSockets.points[anchor]
        }
        guard let port, let anchor = port.sourceAnchor(in: slot), let fitting = mechanismEmitters[slot] else { return emitters[slot] }
        let point = muzzlePoint(fitting.key + "#" + anchor) ?? muzzlePoint(fitting.rest + "#" + anchor)
        return point.map { projectedMuzzle($0, fitting: fitting) } ?? emitters[slot]
    }

    func useLiveEmitter(_ point: CGPoint, at slot: MountSlot) {
        liveSockets = nil
        emitters.removeAll(keepingCapacity: true)
        mechanismEmitters.removeAll(keepingCapacity: true)
        emitters[slot] = point
    }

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
            case .beltgun where mount.evolution == .crossbelt || (mount.evolution == nil && mount.level >= 7):
                for barrel in 0..<2 {
                    if let anchor = WeaponMountPort.belt(barrel).sourceAnchor(in: slot) { anchors.insert(anchor) }
                }
            case .trigon:
                let ports = mount.evolution == .triad ? 2 : 1
                for port in 0..<ports {
                    if let anchor = WeaponMountPort.triangle(port).sourceAnchor(in: slot) { anchors.insert(anchor) }
                    let seat = trigonSeat(at: slot, port: port)
                    anchors.insert(seat)
                    for tip in 0..<3 { anchors.insert(seat + "Tip\(tip)") }
                }
            default:
                break
            }
        }
        return anchors
    }

    @discardableResult
    func useLiveSockets(_ points: [String: CGPoint], loadout: RobotLoadout, modelScale: CGFloat) -> Bool {
        guard modelScale.isFinite, modelScale > 0,
              Self.requiredLiveSockets(for: loadout).allSatisfy({ name in
                  guard let point = points[name] else { return false }
                  return point.x.isFinite && point.y.isFinite
              }) else {
            liveSockets = nil
            return false
        }
        // The entire painted frame wins or falls back together. No layered muzzle is mixed into it.
        liveSockets = LiveSockets(points: points, sawSlot: loadout[.saw]?.slot, modelScale: modelScale)
        return true
    }

    func sawDock(at slot: MountSlot) -> (center: CGPoint, scale: CGFloat)? {
        if let liveSockets {
            guard liveSockets.sawSlot == slot, let center = liveSockets.points[slot.rawValue] else { return nil }
            return (center, liveSockets.modelScale)
        }
        guard let scale = fittings[slot]?.sawScale, let center = emitters[slot] else { return nil }
        return (center, scale)
    }

    func triangleDock(at slot: MountSlot, port: Int) -> (center: CGPoint, tips: [CGPoint])? {
        let key = Self.trigonSeat(at: slot, port: port)
        if let liveSockets {
            guard let center = liveSockets.points[key] else { return nil }
            let tips = (0..<3).compactMap { liveSockets.points[key + "Tip\($0)"] }
            return (center, tips)
        }
        guard let fitting = mechanismEmitters[slot] else { return nil }
        let stem = "#" + key
        guard let seat = dockPoint(fitting, stem) else { return nil }
        let corners = (0..<3).compactMap { tip in
            dockPoint(fitting, stem + "Tip\(tip)")
                .map { projectedMuzzle($0, fitting: fitting) }
        }
        return (projectedMuzzle(seat, fitting: fitting), corners)
    }

    private static func trigonSeat(at slot: MountSlot, port: Int) -> String {
        "trigonSeat\(slot.rawValue)\(port)"
    }

    static func mechanismFrame(named name: String) -> ArmoryFrame? {
        guard let values = mechanismFrames[name] ?? armFitFrames[name] ?? editionFrames[name] ?? saddleFrames[name],
              values.count == 4,
              values[0] > 0, values[1] > 0 else { return nil }
        return ArmoryFrame(width: CGFloat(values[0]), height: CGFloat(values[1]), anchorX: CGFloat(values[2]), anchorY: CGFloat(values[3]))
    }

    func renderLoadout(_ loadout: RobotLoadout?, heroAt origin: CGPoint, bodyPose: String?,
                       heading: Int, time: Double, depth: CGFloat, reduceMotion: Bool,
                       modelScale: CGFloat = 1, seatOffsets: [MountSlot: CGPoint] = [:],
                       customArms: Set<MountSlot> = [], customWeapons: [MountSlot: BattleChassisPresentation.WeaponSeat] = [:],
                       signals: [WeaponMountSignal] = [], trianglesAway: [MountSlot: Set<Int>] = [:],
                       sawCradlesAway: Set<MountSlot> = [],
                       texture: (String) -> SKTexture?) {
        liveSockets = nil
        emitters.removeAll(keepingCapacity: true)
        mechanismEmitters.removeAll(keepingCapacity: true)
        if phaseBlinkApplied {
            for fitting in fittings.values { fitting.layer.reset() }
            phaseBlinkApplied = false
        }
        guard let loadout, let bodyPose else {
            for fitting in fittings.values { fitting.layer.root.removeFromParent() }
            fittings.removeAll(keepingCapacity: true)
            return
        }
        let rest = ArmoryArt.bodyKey(robot: robot, heading: heading)
        let animation = bodyPose.hasPrefix(rest) ? String(bodyPose.dropFirst(rest.count)) : ""
        let pieces = Dictionary(uniqueKeysWithValues: loadout.weapons.map { ($0.slot, $0) })
        let active = Dictionary(grouping: signals.filter { time >= $0.startedAt && time - $0.startedAt < $0.duration },
                                by: \.slot)
        for slot in MountSlot.allCases {
            let equipment = pieces[slot]
            let stock = customWeapons[slot] == nil ? equipment.flatMap { stockArm(for: $0, heading: heading) } : nil
            let seat = customWeapons[slot] ?? stock?.seat
            let neutralKey: String
            if let seat {
                neutralKey = seat.textureKey
            } else if let equipment {
                neutralKey = ArmoryArt.mountKey(robot: robot, weapon: equipment, heading: heading)
            } else if (slot == .armR || slot == .armL) && !customArms.contains(slot) {
                neutralKey = ArmoryArt.freeArmKey(robot: robot, slot: slot, heading: heading)
            } else {
                fittings.removeValue(forKey: slot)?.layer.root.removeFromParent()
                continue
            }
            let animatedKey = equipment == nil ? neutralKey + animation : neutralKey
            let fallback = ArmoryArt.frame(named: animatedKey) != nil ? animatedKey : neutralKey
            let hasSeparableModel = slot != .armL && slot != .armR || seat != nil
            let stem = hasSeparableModel ? equipment.map { mechanismStem($0, heading: heading) } : nil
            let cues = active[slot] ?? []
            let pose = stem.flatMap { mechanismPose(stem: $0, equipment: equipment, signals: cues,
                                                    away: trianglesAway[slot] ?? [], time: time, reduceMotion: reduceMotion) }
            let mechanism = pose ?? stem.map { $0 + "-neutral" }
            let edition = mechanism.flatMap { key in
                equipment?.variant.flatMap { editionKey($0, weaponPose: key, donor: neutralKey) }
            }
            let saddle = seat?.shoulderSocket == nil ? equipment.flatMap { rocketSaddleKey($0, heading: heading) } : nil
            let selectedKey = edition ?? pose ?? fallback
            let weaponScale = pose != nil && edition == nil && usesOsaDonor(neutralKey)
                ? modelScale * baseScale(.osa) : modelScale
            guard let frame = ArmoryArt.frame(named: selectedKey) ?? BattleChassisPresentation.frame(named: selectedKey)
                    ?? Self.mechanismFrame(named: selectedKey) else {
                fittings.removeValue(forKey: slot)?.layer.root.removeFromParent()
                continue
            }
            let equipmentKey = equipment.map { "\($0.weapon.rawValue)-\($0.stage)-\($0.evolution?.rawValue ?? "")-\($0.variant ?? "")" } ?? "free"
            var fitting: Fitting
            if let existing = fittings[slot] {
                fitting = existing
            } else {
                let layer = PhaseBlinkArt.Layer()
                let sprite = SKSpriteNode()
                layer.content.addChild(sprite)
                addChild(layer.root)
                fitting = Fitting(layer: layer, sprite: sprite, textureKey: "", equipmentKey: equipmentKey, installedAt: -.infinity)
            }
            let sawMounted = equipment?.weapon == .saw
            let emptyCradle = sawMounted && sawCradlesAway.contains(slot) ? sawCradleTexture(selectedKey, texture: texture) : nil
            if fitting.textureKey != selectedKey || fitting.emptySawCradle != (emptyCradle != nil) || fitting.equipmentKey != equipmentKey {
                fitting.textureKey = selectedKey
                fitting.emptySawCradle = emptyCradle != nil
                fitting.sprite.texture = emptyCradle ?? texture(selectedKey)
                fitting.sprite.size = CGSize(width: frame.width, height: frame.height)
                fitting.sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                fitting.sprite.name = sawMounted ? "hero-saw-cradle-\(fitting.emptySawCradle ? "empty" : "loaded")-\(slot.rawValue)" : nil
            }
            fitting.sprite.setScale(weaponScale)
            let donor: RobotID = usesOsaDonor(selectedKey) ? .osa : .iskra
            fitting.sawScale = sawMounted
                ? CGFloat(ChassisGait.modelScale(robot: donor, formScale: 1)) * weaponScale : nil
            if fitting.equipmentKey != equipmentKey {
                fitting.equipmentKey = equipmentKey
                fitting.installedAt = time
            }
            // Rarity is represented by the authored insert and the inventory.
            fitting.sprite.color = .white
            fitting.sprite.colorBlendFactor = 0
            let pivot = customWeapons[slot] != nil || equipment == nil && animatedKey == selectedKey ? .zero : seatOffset(slot: slot, from: rest, to: bodyPose)
            let correction = seat?.offset ?? seatOffsets[slot] ?? .zero
            let base = projected(pivot, from: origin, scale: modelScale)
            let companion = seat?.arm ?? stock.map {
                BattleChassisPresentation.MountedArm(textureKey: $0.image, origin: base, scale: modelScale,
                                                     depth: $0.seat.depth - 0.016, rarity: nil)
            }
            let tag = "#" + slot.rawValue
            let armKey = companion.map { mountedArmKey($0, tag: tag, weaponPose: pose, reduceMotion: reduceMotion) }
            let neutralSocket = point(chassisSockets, neutralKey + tag) ?? point(rosterSockets, neutralKey + tag)
                ?? point(rightRailSeats, neutralKey + tag)
                ?? ArmoryArt.socket(in: neutralKey, slot: slot)
                ?? stem.flatMap { self.point(mechanismSockets, $0 + "-neutral" + tag) }
            let activeSocket = edition.flatMap { self.point(editionSockets, $0 + tag) }
                ?? pose.flatMap { self.point(mechanismSockets, $0 + tag) }
            var anchored = projected(correction, from: base, scale: modelScale)
            if let shoulderSocket = seat?.shoulderSocket, let weaponSocket = activeSocket ?? neutralSocket {
                let socket = projected(shoulderSocket, from: base, scale: modelScale)
                anchored = projected(CGPoint(x: -weaponSocket.x, y: -weaponSocket.y), from: socket,
                                     scale: activeSocket == nil ? modelScale : weaponScale)
            } else if let companion, let armKey, let weaponSocket = activeSocket ?? neutralSocket,
               let armSocket = self.point(armFitSockets, armKey + tag) ?? self.point(chassisSockets, armKey + tag)
                    ?? self.point(rosterSockets, armKey + tag) {
                let socket = projected(armSocket, from: companion.origin, scale: companion.scale)
                anchored = projected(CGPoint(x: -weaponSocket.x, y: -weaponSocket.y), from: socket, scale: weaponScale)
            } else if let neutralSocket, let activeSocket {
                let socket = projected(neutralSocket, from: anchored, scale: modelScale)
                anchored = projected(CGPoint(x: -activeSocket.x, y: -activeSocket.y), from: socket, scale: weaponScale)
            }
            let t = reduceMotion ? 1 : CGFloat(min(1, max(0, (time - fitting.installedAt) / 0.26)))
            let remaining = 1 - t
            // A wrist module is the hand. Fade it in on the receiver, including
            // when changing rank mid-animation, so the forearm never separates.
            let lift = equipment == nil || companion != nil ? 0 : 14 * remaining * remaining
            let reveal = CGPoint(x: anchored.x, y: anchored.y + lift)
            let point = CGPoint(x: reveal.x + frame.width * (0.5 - frame.anchorX) * weaponScale,
                                y: reveal.y + frame.height * (0.5 - frame.anchorY) * weaponScale)
            var rotation: CGFloat = 0
            var joint = reveal
            if companion == nil, !reduceMotion, let pose, let stem, (slot == .armL || slot == .armR),
               let shot = cues.last(where: { $0.progress(at: time) < 1 }),
               let hinge = self.point(mechanismSockets, pose + "#" + slot.rawValue) {
                joint = projected(hinge, from: reveal, scale: weaponScale)
                let chassisAngle = Double(heading) * .pi / 4
                let shotAngle = atan2(sin(shot.heading) * Double(groundScale), cos(shot.heading))
                let angle = atan2(sin(chassisAngle) * Double(groundScale), cos(chassisAngle))
                let gap = atan2(sin(shotAngle - angle), cos(shotAngle - angle))
                if pose != stem + "-rack-base" { rotation = CGFloat(max(-0.25, min(0.25, gap))) }
            }
            fitting.sprite.position = rotated(point, around: joint, angle: rotation)
            fitting.sprite.zRotation = rotation
            fitting.sprite.alpha = equipment == nil ? 1 : 0.45 + 0.55 * t
            let weaponDepth = depth + (seat?.depth ?? 0.18 + CGFloat(ArmoryArt.depth(of: selectedKey) * 0.001))
            fitting.sprite.zPosition = weaponDepth
            if let companion, let armKey {
                renderMountedArm(companion, image: armKey, in: &fitting, depth: depth, texture: texture)
            } else {
                fitting.arm?.removeFromParent()
                fitting.arm = nil
                fitting.armKey = nil
            }
            if let stem, let mechanism {
                var emitterOrigin = reveal
                var emitterScale = weaponScale
                if edition == nil, pose == nil, usesOsaDonor(neutralKey), let neutralSocket,
                   let donor = self.point(mechanismSockets, mechanism + tag) {
                    emitterScale = modelScale * baseScale(.osa)
                    let socket = projected(neutralSocket, from: reveal, scale: modelScale)
                    emitterOrigin = projected(CGPoint(x: -donor.x, y: -donor.y), from: socket, scale: emitterScale)
                }
                mechanismEmitters[slot] = MechanismEmitter(key: edition ?? mechanism, rest: stem + "-neutral", origin: emitterOrigin,
                                                          scale: emitterScale, pivot: joint, rotation: rotation)
            }
            if let shown = edition ?? pose, let muzzle = muzzlePoint(shown), let emitter = mechanismEmitters[slot] {
                emitters[slot] = projectedMuzzle(muzzle, fitting: emitter)
            } else if let muzzle = seat?.muzzle {
                emitters[slot] = CGPoint(x: reveal.x + muzzle.x * modelScale, y: reveal.y + muzzle.y * modelScale)
            } else if let point = muzzles[selectedKey], point.count == 2, equipment != nil {
                emitters[slot] = CGPoint(x: reveal.x + CGFloat(point[0]) * modelScale,
                                         y: reveal.y + CGFloat(point[1]) * modelScale)
            }
            if let stem, selectedKey == stem + "-rack-base", let equipment {
                renderRocketTubes(in: &fitting, stem: stem, count: equipment.evolution == .skyguard ? 2 : [1, 2, 2, 3][equipment.stage - 1],
                                  cues: cues, origin: reveal, depth: weaponDepth, scale: weaponScale, time: time,
                                  reducedMotion: reduceMotion, texture: texture)
            } else {
                for tube in fitting.tubes.values { tube.removeFromParent() }
                fitting.tubes.removeAll(keepingCapacity: true)
                fitting.tubeKeys.removeAll(keepingCapacity: true)
            }
            if let saddle, let socket = activeSocket ?? neutralSocket {
                let joint = projected(socket, from: anchored, scale: weaponScale)
                let scale = robot == .iskra || robot == .osa ? modelScale : modelScale / baseScale(robot)
                renderRocketSaddle(saddle, slot: slot, in: &fitting, at: joint, scale: scale,
                                   depth: weaponDepth - 0.008, texture: texture)
            } else {
                fitting.saddle?.removeFromParent()
                fitting.saddle = nil
                fitting.saddleKey = nil
            }
            fittings[slot] = fitting
        }
    }

    func applyPhaseBlink(_ pose: PhaseBlinkArt.Pose, pivots: [PhaseBlinkGroup: CGPoint]) {
        for (slot, fitting) in fittings {
            let group = PhaseBlinkGroup(mount: slot)
            guard let pivot = pivots[group], let transform = pose.transforms[group] else { continue }
            // Fitting children store absolute scene positions. Transform their
            // common parent around the host joint so the equipment stays seated.
            fitting.layer.apply(transform, around: pivot)
            if fitting.sawScale != nil, let center = emitters[slot] {
                emitters[slot] = transform.point(center, around: pivot)
            }
            for node in fitting.layer.content.children {
                node.zPosition += transform.depthCorrection(at: node.position, around: pivot)
            }
        }
        phaseBlinkApplied = true
    }

    var fittingDrawingRoots: [SKNode] { fittings.values.map(\.layer.root) }

    func setFittingsVisible(_ visible: Bool) {
        for fitting in fittings.values { fitting.layer.root.isHidden = !visible }
    }

    func setAssemblyAppearance(_ opacity: [PhaseBlinkGroup: CGFloat]) {
        for (slot, fitting) in fittings {
            let alpha = opacity[PhaseBlinkGroup(mount: slot)] ?? 0
            fitting.layer.root.isHidden = alpha <= 0
            fitting.layer.root.alpha = alpha
        }
    }

    private func mechanismStem(_ weapon: EquippedWeapon, heading: Int) -> String {
        let key = ArmoryArt.mountKey(robot: .iskra, weapon: weapon, heading: heading)
        return "mechanism-" + key.dropFirst("armory-mount-iskra-".count)
    }

    private func editionKey(_ variant: String, weaponPose: String, donor: String) -> String? {
        let robot = usesOsaDonor(donor) ? "osa" : "iskra"
        let key = "mechanism-edition-\(robot)-\(variant)-" + weaponPose.dropFirst("mechanism-".count)
        return Self.editionFrames[key] == nil ? nil : key
    }

    private func usesOsaDonor(_ key: String) -> Bool {
        key.hasPrefix("chassis-weapon-osa-") || key.hasPrefix("armory-mount-osa-")
    }

    private func baseScale(_ robot: RobotID) -> CGFloat {
        CGFloat(saddleScales[robot.rawValue]?.first ?? 1)
    }

    private func dockPoint(_ fitting: MechanismEmitter, _ tag: String) -> CGPoint? {
        point(editionMarks, fitting.key + tag) ?? point(mechanismMarks, fitting.key + tag)
            ?? point(mechanismMarks, fitting.rest + tag)
    }

    private func rocketSaddleKey(_ weapon: EquippedWeapon, heading: Int) -> String? {
        guard weapon.weapon == .missiles, let variant = weapon.variant else { return nil }
        let rack = weapon.evolution == .skyguard ? "skyguard" : "missiles"
        let key = "mechanism-saddle-\(robot.rawValue)-\(variant)-\(rack)-\(weapon.slot.rawValue)-\(heading)"
        return Self.saddleFrames[key] == nil ? nil : key
    }

    private func muzzlePoint(_ key: String) -> CGPoint? {
        point(editionMuzzles, key) ?? point(mechanismMuzzles, key)
    }

    private func mechanismPose(stem: String, equipment: EquippedWeapon?, signals: [WeaponMountSignal], away: Set<Int>,
                               time: Double, reduceMotion: Bool) -> String? {
        if equipment?.weapon == .missiles, Self.mechanismFrames[stem + "-rack-base"] != nil { return stem + "-rack-base" }
        let action: String?
        if away.count > 1 { action = "out-both" }
        else if let port = away.first { action = "out-\(port)" }
        else if let signal = signals.last(where: { $0.progress(at: time) < 1 }) {
            switch signal.action {
            case .recoil(let port):
                let second: Bool
                switch port {
                case .belt(1), .chamber(1): second = true
                default: second = false
                }
                action = reduceMotion ? nil : second && Self.mechanismFrames[stem + "-recoil-1"] != nil ? "recoil-1" : "recoil"
            case .charge(let index): action = index == 0 ? "charge" : "charge-\(index)"
            case .ignite: action = "ignite"
            case .spin(let speed):
                let phase = (time * speed * 4 / .pi).truncatingRemainder(dividingBy: 8)
                action = reduceMotion ? "spin-0" : "spin-\((Int(phase.rounded()) + 8) % 8)"
            case .reloadTube: action = nil
            }
        } else { action = nil }
        guard let action, Self.mechanismFrames[stem + "-" + action] != nil else { return nil }
        return stem + "-" + action
    }

    private func stockArm(for weapon: EquippedWeapon, heading: Int) -> StockArm? {
        let slot = weapon.slot
        guard slot == .armL || slot == .armR, robot == .iskra || robot == .osa else { return nil }
        let wrist = weapon.weapon.wristProfile
        guard wrist != .empty else { return nil }
        let rank = ChassisBuild(robot: robot)[.arms].rank
        let image = "chassis-arm-\(robot.rawValue)-\(rank)-\(slot.rawValue)-\(heading)" + wrist.armLayerSuffix
        let mount = ArmoryArt.mountKey(robot: robot, weapon: weapon, heading: heading)
        let weaponOnly = "chassis-weapon-" + mount.dropFirst("armory-mount-".count)
        let tag = "#" + slot.rawValue
        guard let armSocket = point(chassisSockets, image + tag), let weaponSocket = point(chassisSockets, weaponOnly + tag),
              ChassisArt.frame(named: image) != nil, ChassisArt.frame(named: weaponOnly) != nil else { return nil }
        let offset = CGPoint(x: armSocket.x - weaponSocket.x, y: armSocket.y - weaponSocket.y)
        let depth = 0.15 + CGFloat(ArmoryArt.depth(of: mount) * 0.001)
        return StockArm(image: image, seat: BattleChassisPresentation.WeaponSeat(textureKey: weaponOnly, offset: offset,
                                                                                muzzle: point(chassisMuzzles, weaponOnly), depth: depth))
    }

    private func mountedArmKey(_ companion: BattleChassisPresentation.MountedArm, tag: String, weaponPose: String?,
                               reduceMotion: Bool) -> String {
        guard !reduceMotion, let pose = weaponPose,
              pose.hasSuffix("-recoil") || pose.hasSuffix("-recoil-1") || pose.hasSuffix("-ignite")
              || pose.range(of: "-spin-", options: .backwards) != nil else { return companion.textureKey }
        let moving = "mechanism-arm-fit-" + companion.textureKey
        guard Self.armFitFrames[moving] != nil, armFitSockets[moving + tag] != nil else { return companion.textureKey }
        return moving
    }

    private func renderMountedArm(_ companion: BattleChassisPresentation.MountedArm, image: String, in fitting: inout Fitting,
                                  depth: CGFloat, texture: (String) -> SKTexture?) {
        guard let frame = BattleChassisPresentation.frame(named: image) ?? Self.mechanismFrame(named: image) else { return }
        let arm = fitting.arm ?? SKSpriteNode()
        if fitting.arm == nil { fitting.arm = arm; fitting.layer.content.addChild(arm) }
        let appearance = BattleChassisPresentation.editionAppearanceKey(for: image, rarity: companion.rarity, finish: companion.finish)
        if fitting.armKey != appearance {
            fitting.armKey = appearance
            let painted = BattleChassisPresentation.editionTexture(for: image, rarity: companion.rarity, finish: companion.finish)
            arm.texture = painted ?? texture(image)
            arm.size = CGSize(width: frame.width, height: frame.height)
            arm.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            arm.color = .white
            arm.colorBlendFactor = 0
        }
        let scale = companion.scale
        arm.setScale(scale)
        arm.position = CGPoint(x: companion.origin.x + frame.width * (0.5 - frame.anchorX) * scale,
                               y: companion.origin.y + frame.height * (0.5 - frame.anchorY) * scale)
        arm.zPosition = depth + companion.depth
    }

    private func renderRocketTubes(in fitting: inout Fitting, stem: String, count: Int, cues: [WeaponMountSignal],
                                   origin: CGPoint, depth: CGFloat, scale: CGFloat, time: Double,
                                   reducedMotion: Bool, texture: (String) -> SKTexture?) {
        for tube in 0..<3 {
            let cue = cues.last { $0.action == .reloadTube(tube) }
            let progress = cue?.progress(at: time) ?? 1
            let filling = progress < 0.94 && !reducedMotion
            let key = stem + (filling ? "-pod-rise-" : "-pod-") + String(tube)
            guard tube < count, progress >= 0.55, let frame = Self.mechanismFrame(named: key) else {
                fitting.tubes.removeValue(forKey: tube)?.removeFromParent()
                fitting.tubeKeys.removeValue(forKey: tube)
                continue
            }
            let node = fitting.tubes[tube] ?? SKSpriteNode()
            if fitting.tubes[tube] == nil { fitting.tubes[tube] = node; fitting.layer.content.addChild(node) }
            if fitting.tubeKeys[tube] != key {
                fitting.tubeKeys[tube] = key
                node.texture = texture(key)
                node.size = CGSize(width: frame.width, height: frame.height)
            }
            node.setScale(scale)
            node.position = CGPoint(x: origin.x + frame.width * (0.5 - frame.anchorX) * scale,
                                    y: origin.y + frame.height * (0.5 - frame.anchorY) * scale)
            node.zPosition = depth + 0.002 + CGFloat(tube) * 0.0001
            node.color = fitting.sprite.color
            node.colorBlendFactor = fitting.sprite.colorBlendFactor
            node.alpha = fitting.sprite.alpha
        }
    }

    private func renderRocketSaddle(_ key: String, slot: MountSlot, in fitting: inout Fitting, at joint: CGPoint,
                                   scale: CGFloat, depth: CGFloat, texture: (String) -> SKTexture?) {
        guard let frame = Self.mechanismFrame(named: key), let socket = point(saddleSockets, key + "#" + slot.rawValue) else { return }
        let sprite = fitting.saddle ?? SKSpriteNode()
        if fitting.saddle == nil { fitting.saddle = sprite; fitting.layer.content.addChild(sprite) }
        if fitting.saddleKey != key {
            fitting.saddleKey = key
            sprite.texture = texture(key)
            sprite.size = CGSize(width: frame.width, height: frame.height)
        }
        let center = CGPoint(x: frame.width * (0.5 - frame.anchorX) - socket.x,
                             y: frame.height * (0.5 - frame.anchorY) - socket.y)
        sprite.position = projected(center, from: joint, scale: scale)
        sprite.setScale(scale)
        sprite.zPosition = depth
    }

    private func point(_ source: [String: [Double]], _ key: String) -> CGPoint? {
        guard let values = source[key], values.count >= 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    private func projected(_ point: CGPoint, from origin: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
    }

    private func projectedMuzzle(_ point: CGPoint, fitting: MechanismEmitter) -> CGPoint {
        let projected = projected(point, from: fitting.origin, scale: fitting.scale)
        return rotated(projected, around: fitting.pivot, angle: fitting.rotation)
    }

    private func rotated(_ point: CGPoint, around pivot: CGPoint, angle: CGFloat) -> CGPoint {
        guard angle != 0 else { return point }
        let x = point.x - pivot.x
        let y = point.y - pivot.y
        return CGPoint(x: pivot.x + x * cos(angle) - y * sin(angle), y: pivot.y + x * sin(angle) + y * cos(angle))
    }

    private func seatOffset(slot: MountSlot, from rest: String, to pose: String) -> CGPoint {
        guard let a = pivots[rest + "#" + slot.rawValue], a.count == 2,
              let b = pivots[pose + "#" + slot.rawValue], b.count == 2 else { return .zero }
        return CGPoint(x: CGFloat(b[0] - a[0]), y: CGFloat(b[1] - a[1]))
    }

    // A single, bounded sprite pool follows the interpolated robot. Moving
    // the whole layer avoids a second independent camera or chase integrator.
    func renderNanites(_ swarm: NaniteSwarm?, at ground: CGPoint, lift: CGFloat, depth: CGFloat,
                       time: Double, reduceMotion: Bool, warnings: GroundWarningCoverage) {
        guard let swarm else {
            if swarmLayer.parent != nil { swarmLayer.isHidden = true }
            return
        }
        if swarmLayer.parent == nil { addChild(swarmLayer) }
        swarmLayer.isHidden = false
        swarmLayer.position = CGPoint(x: ground.x, y: ground.y + lift)
        swarmLayer.zPosition = depth - zPosition
        swarmLayer.alpha = warnings.opacity(at: ground, radius: CGFloat(swarm.radius))
        let count = swarm.count(reduceMotion: reduceMotion)
        if swarmTexture == nil || swarmEvolution != swarm.evolution {
            swarmEvolution = swarm.evolution
            let hex = swarm.evolution?.definition.colorHex ?? WeaponID.nanites.definition.colorHex
            swarmTexture = Self.naniteTexture(tint: .iskraHex(hex) ?? .iskraCyan)
            for sprite in swarmParticles { sprite.texture = swarmTexture }
        }
        while swarmParticles.count < count {
            let sprite = SKSpriteNode(texture: swarmTexture)
            sprite.name = "mounted-nanite"
            // Crossing the depth plane changes occlusion, never brightness.
            sprite.alpha = 0.9
            swarmLayer.addChild(sprite)
            swarmParticles.append(sprite)
        }
        let configure = swarmCount != count
        if configure {
            for sprite in swarmParticles.dropFirst(count) { sprite.isHidden = true }
            swarmCount = count
        }
        for index in 0..<count {
            let particle = swarm.particle(index, at: time, groundScale: Double(groundScale), reduceMotion: reduceMotion)
            let sprite = swarmParticles[index]
            if configure {
                sprite.isHidden = false
                let diameter = CGFloat(particle.size) * 3.6
                sprite.size = CGSize(width: diameter, height: diameter)
            }
            sprite.position = CGPoint(x: particle.offset.x, y: particle.offset.y)
            sprite.zRotation = CGFloat(particle.spin)
            sprite.zPosition = particle.front ? 0.02 : -0.02
        }
    }

    private static func naniteTexture(tint: UIColor) -> SKTexture {
        let options = UIGraphicsImageRendererFormat()
        options.scale = 1
        options.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 36, height: 36), format: options).image { context in
            let c = context.cgContext
            c.setLineJoin(.round)
            c.setLineWidth(3.6)
            c.setStrokeColor(tint.cgColor)
            c.setFillColor(tint.withAlphaComponent(0.40).cgColor)
            c.move(to: CGPoint(x: 33, y: 18))
            c.addLine(to: CGPoint(x: 10, y: 9))
            c.addLine(to: CGPoint(x: 10, y: 27))
            c.closePath()
            c.drawPath(using: .fillStroke)
            c.setStrokeColor(UIColor.white.withAlphaComponent(0.85).cgColor)
            c.setLineWidth(2)
            c.move(to: CGPoint(x: 11, y: 9))
            c.addLine(to: CGPoint(x: 32, y: 18))
            c.strokePath()
        }
        return SKTexture(image: image)
    }

    /// Keep target coordinates and impact radii tied to simulation. Project only the working emitter.
    func renderEffects(_ effects: [WeaponEffectState], chassis: [ChassisEffectState], editions: [CampaignEditionEvent],
                       prototype: [PrototypeOverdriveVisual] = [],
                       time: Double, reducedMotion: Bool, zoom: CGFloat, siegeAim: SiegeAimCue? = nil,
                       warnings: GroundWarningCoverage = GroundWarningCoverage(),
                       protectedFlameArea: CGRect? = nil,
                       chassisEmitter: (String) -> CGPoint?) {
        renderSiegeGuide(siegeAim, zoom: zoom, warnings: warnings)
        let visibleShots = WeaponVisualBudget.active(effects, at: time)
        var forgeJetHeads: [MountSlot: Int] = [:]
        for effect in visibleShots where effect.evolution == .forgejet && effect.kind == .beam && !effect.isThermalVent {
            forgeJetHeads[effect.slot] = effect.id
        }
        var cryoTicks: [MountSlot: Double] = [:]
        for effect in visibleShots.reversed() where effect.weapon == .cryo && effect.kind == .beam {
            if cryoTicks[effect.slot] == nil { cryoTicks[effect.slot] = effect.time }
        }
        let weaponPoses = visibleShots.compactMap { effect -> EffectPose? in
            if effect.evolution == .siegeSlug && effect.kind == .warning { return nil }
            let age = time - effect.time
            if effect.evolution == .forgejet && effect.kind == .beam && !effect.isThermalVent
                && forgeJetHeads[effect.slot] != effect.id { return nil }
            let cryoBeam = effect.weapon == .cryo && effect.kind == .beam
            if cryoBeam && cryoTicks[effect.slot] != effect.time { return nil }
            let tint: UIColor
            var source = effect.usesMountedOrigin && age < 0.20 ? emitter(at: effect.slot, port: effect.mountPort) : nil
            var tips = [CGPoint]()
            if effect.kind == .guidance {
                tint = .iskra(0x8CEBD9)
            } else if effect.weapon == .trigon, case .triangle(let port) = effect.mountPort {
                tint = switch effect.evolution {
                case .longcurve: .iskra(0xFFC87D)
                case .triad: .iskra(port == 1 ? 0xAA8FFB : 0x7FF0E5)
                default: .iskra(0x7FEDED)
                }
                if effect.kind == .triangleLaunch || effect.kind == .triangleLatch,
                   let dock = triangleDock(at: effect.slot, port: port) {
                    if effect.kind == .triangleLaunch { source = dock.center }
                    else { tips = dock.tips }
                }
            } else {
                let color = effect.link?.colorHex ?? effect.evolution?.definition.colorHex ?? effect.weapon.definition.colorHex
                tint = UIColor.iskraHex(color) ?? .iskraCyan
            }
            var location = project(effect.position)
            location.y += CGFloat(effect.altitude)
            var target = project(effect.target)
            target.y += CGFloat(effect.targetAltitude)
            var pose = EffectPose(id: effect.id, kind: effect.kind, location: location,
                                  target: target, emitter: source, tint: tint, radius: effect.radius,
                                  heading: effect.heading, age: CGFloat(age / effect.duration),
                                  visor: false, triangleTips: tips, cryoBeam: cryoBeam)
            if effect.weapon == .flamer && effect.kind == .beam {
                pose.flame = FlameSample(age: age, emission: effect.flameEmission,
                                         thermalVentHalfAngle: effect.isThermalVent ? 0.50 : nil,
                                         illuminatesFloor: effect.usesMountedOrigin && effect.evolution != .supernova)
            }
            pose.weapon = effect.weapon
            pose.evolution = effect.evolution
            if let style = HeroFieldArt.Style.style(for: effect.weapon, evolution: effect.evolution,
                                                    kind: effect.kind, link: effect.link) {
                pose.fieldArt = HeroFieldArt.Cue(style: style, age: age, duration: effect.duration,
                                               armingDuration: effect.armingDuration, focusRadius: effect.focusRadius)
            }
            pose.auxiliaryBeam = cryoBeam && !effect.usesMountedOrigin
            return pose
        }
        let chassisPoses = chassis.suffix(72).compactMap { effect -> EffectPose? in
            let age = time - effect.time
            guard age >= 0, age < effect.duration else { return nil }
            let groundCue: GroundCue? = switch (effect.mechanic, effect.kind) {
            case (.radarPulse, _): .radar
            case (.hacker, .warning): .allyExpiry
            default: nil
            }
            let tint = effect.mechanic == .phaseBlink && effect.kind == .blast
                ? UIColor.iskra(0xB38BFF) : UIColor.iskraHex(effect.colorHex) ?? .iskraCyan
            let location = project(effect.position)
            let target = project(effect.target)
            let radiator = effect.mechanic == .radiator && effect.kind == .beam
            let radius = radiator ? hypot(effect.target.x - effect.position.x, effect.target.y - effect.position.y) : effect.radius
            var pose = EffectPose(id: effect.id, kind: effect.kind, location: location,
                                  target: target, emitter: effect.emitter.flatMap(chassisEmitter),
                                  tint: tint, radius: radius, heading: effect.heading,
                                  age: CGFloat(age / effect.duration), visor: effect.mechanic == .visor,
                                  groundCue: groundCue)
            if radiator {
                pose.flame = FlameSample(age: age, emission: nil, thermalVentHalfAngle: .pi / 4)
            }
            if let style = HeroFieldArt.Style.style(for: effect.mechanic, kind: effect.kind) {
                pose.fieldArt = HeroFieldArt.Cue(style: style, age: age, duration: effect.duration, armingDuration: nil)
            }
            return pose
        }
        let editionPoses = editions.suffix(4).compactMap { event -> EffectPose? in
            let age = time - event.visualTime
            guard age >= 0, age < 0.62 else { return nil }
            let rarity = switch event.change {
            case .installed(let find): find.rarity
            case .reserved(let reserve): reserve.rarity
            }
            let location = project(event.position)
            return EffectPose(id: -event.id, kind: .blast, location: location, target: location, emitter: nil,
                              tint: UIColor.iskraHex(rarity.colorHex) ?? .iskraCyan, radius: 32, heading: 0,
                              age: CGFloat(age / 0.62), visor: false)
        }
        let prototypePoses = prototype.suffix(64).compactMap { effect -> EffectPose? in
            let age = time - effect.time
            guard age >= 0, age < effect.duration else { return nil }
            let kind: WeaponEffectKind = switch effect.kind {
            case .lightning: .arc
            case .wave: .blast
            case .fire, .timeDial: .zone
            case .impact: .impact
            }
            return EffectPose(id: effect.id, kind: kind, location: project(effect.position), target: project(effect.target),
                              emitter: nil, tint: UIColor.iskraHex(effect.colorHex) ?? .iskraCyan, radius: effect.radius,
                              heading: 0, age: CGFloat(age / effect.duration), visor: false,
                              overdrive: effect.kind)
        }
        var alive = Set<Int>()
        for effect in weaponPoses + chassisPoses + editionPoses + prototypePoses {
            alive.insert(effect.id)
            // Only query the geometry for a layer that actually paints a footprint.
            func fieldOpacity() -> CGFloat {
                if effect.cryoBeam || (effect.weapon == .shock && effect.kind != .zone) {
                    return warnings.opacity(from: effect.location, to: effect.target, radius: effect.radius)
                }
                switch effect.fieldArt?.style {
                case .bomblet:
                    return warnings.opacity(at: effect.target, radius: effect.radius)
                case .gravitySeed, .grenadeLob:
                    return 1
                case .magnetPull:
                    return warnings.opacity(from: effect.location, to: effect.target, radius: effect.radius)
                default:
                    return warnings.opacity(at: effect.location, radius: effect.radius)
                }
            }
            if let cue = effect.fieldArt {
                renderFieldArt(cue, effect: effect, time: time, zoom: zoom, reduceMotion: reducedMotion, opacity: fieldOpacity())
                continue
            }
            if let flame = effect.flame {
                renderFlame(flame, effect: effect, time: time, reduceMotion: reducedMotion,
                            protectedArea: protectedFlameArea, warnings: warnings)
                continue
            }
            let nodes = effectNodes[effect.id] ?? EffectNodes(weaponAccent: effect.weaponAccent, cryoBeam: effect.cryoBeam)
            if effectNodes[effect.id] == nil {
                let outerLayer: SKNode = effect.floorMark || effect.cryoBeam || effect.thunderclap ? groundCueLayer : self
                let railCharge = effect.weapon == .rail && effect.kind == .warning && effect.location != effect.target
                let coreLayer: SKNode = effect.floorMark && !railCharge ? groundCueLayer : self
                outerLayer.addChild(nodes.outer)
                coreLayer.addChild(nodes.core)
                effectNodes[effect.id] = nodes
            }
            if let cue = effect.groundCue {
                renderGroundCue(cue, effect: effect, in: nodes, cameraScale: zoom, reduceMotion: reducedMotion,
                                warnings: warnings)
                continue
            }
            if effect.cryoBeam {
                renderCryoBeam(effect, in: nodes, cameraScale: zoom, time: time, reduceMotion: reducedMotion,
                               footprintOpacity: fieldOpacity())
                continue
            }
            let life = effect.age
            let place = effect.location
            let end = effect.target
            let start = effect.emitter ?? place
            let tint = effect.tint
            let path: CGPath
            let accentWidth: CGFloat
            let sharpCenter: Bool
            var field = false
            switch (effect.weapon, effect.kind) {
            case (.rail, .warning) where place != end, (.rail, .beam), (.rail, .impact):
                renderRail(effect, in: nodes, zoom: zoom, time: time, reduceMotion: reducedMotion)
                continue
            case (.arc, .arc):
                renderArcShot(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion)
                continue
            case (.nanites, .beam), (.nanites, .impact):
                guard effect.evolution == .repairSwarm else { break }
                renderRepairTransfer(effect, in: nodes, zoom: zoom)
                continue
            case (.arc, .blast) where effect.thunderclap:
                renderThunderclap(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion, opacity: fieldOpacity())
                continue
            case (.shock, .zone), (.shock, .warning), (.shock, .swing):
                renderShock(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion, opacity: fieldOpacity())
                continue
            case (.deflector, .shield):
                renderDeflection(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion)
                continue
            default:
                break
            }
            if renderGunAccent(effect, in: nodes, reduceMotion: reducedMotion) { continue }
            switch effect.kind {
            case .shot:
                path = muzzleStar(at: start, heading: effect.heading, reach: reducedMotion ? 6 : 11)
                accentWidth = 1.5
                sharpCenter = true
            case .expirySpark:
                renderExpirySpark(effect, in: nodes, reduceMotion: reducedMotion)
                continue
            case .triangleLaunch, .triangleCut, .triangleLatch:
                renderTriangleCue(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion)
                continue
            case .guidance:
                path = fieldArcs(at: place, radius: CGFloat(effect.radius), segments: 4, opening: 0.45)
                accentWidth = 1.65
                sharpCenter = false
                field = true
            case .beam, .warning:
                field = effect.kind == .warning && place == end
                path = field ? fieldArcs(at: place, radius: CGFloat(effect.radius), segments: 6)
                    : line(from: effect.kind == .warning ? place : start, to: end)
                accentWidth = effect.visor ? 1.65 : effect.kind == .warning ? 2 : max(3.2, min(22, CGFloat(effect.radius) * 0.52))
                sharpCenter = effect.kind == .beam
            case .arc:
                path = electricalArc(from: start, to: end, id: effect.id, reducedMotion: reducedMotion)
                accentWidth = 3.2
                sharpCenter = true
            case .zone, .blast, .impact:
                let size = CGFloat(max(3, effect.radius))
                let reach: CGFloat
                if effect.overdrive == .wave {
                    reach = size * (1 - pow(1 - life, 3))
                } else {
                    reach = effect.kind == .blast && !reducedMotion ? size * (0.60 + 0.40 * life) : size
                }
                path = effect.overdrive == .timeDial
                    ? clockDial(at: place, radius: size, advance: reducedMotion ? 0 : life)
                    : fieldArcs(at: place, radius: reach, segments: effect.kind == .zone ? 6 : 8)
                accentWidth = effect.kind == .blast ? 2.3 : 1.25
                sharpCenter = false
                field = true
            case .shield, .swing:
                path = effect.kind == .swing && place != end
                    ? line(from: start, to: end)
                    : arc(at: start, heading: effect.heading, radius: CGFloat(max(14, effect.radius)),
                          halfAngle: effect.kind == .shield ? 1.05 : 0.72)
                accentWidth = effect.kind == .shield ? 3.4 : 2.4
                sharpCenter = true
            }
            let minimumWidth = max(0.75, min(1.45, zoom))
            let alpha = max(0.10, 1 - life * (effect.kind == .zone ? 0.58 : 0.92))
            nodes.outer.path = path
            nodes.outer.strokeColor = tint
            nodes.outer.fillColor = .clear
            nodes.outer.lineWidth = accentWidth * minimumWidth
            nodes.outer.alpha = alpha * (reducedMotion ? 0.74 : 0.9) * (field ? 0.80 * fieldOpacity() : 1)
            nodes.outer.zPosition = effect.floorMark ? 0 : 37
            nodes.core.path = sharpCenter ? path : nil
            nodes.core.strokeColor = .iskra(0xF5FAFF)
            nodes.core.lineWidth = max(0.75, accentWidth * 0.29) * minimumWidth
            nodes.core.alpha = alpha * 0.88
            nodes.core.zPosition = nodes.outer.zPosition + 0.01
        }
        for id in effectNodes.keys where !alive.contains(id) {
            if let nodes = effectNodes.removeValue(forKey: id) {
                nodes.outer.removeFromParent()
                nodes.core.removeFromParent()
            }
        }
        for id in fieldInstances.keys where !alive.contains(id) {
            fieldInstances.removeValue(forKey: id)?.removeFromParent()
        }
        for id in flameInstances.keys where !alive.contains(id) {
            flameInstances.removeValue(forKey: id)?.art.removeFromParent()
        }
        flameAtmosphere.render(at: time, groundScale: groundScale, reduceMotion: reducedMotion,
                               protectedArea: protectedFlameArea, warnings: warnings)
    }

    private func renderSiegeGuide(_ aim: SiegeAimCue?, zoom: CGFloat, warnings: GroundWarningCoverage) {
        guard let aim else {
            siegeGuide.isHidden = true
            return
        }
        let start = project(aim.origin), end = project(aim.target)
        let path = CGMutablePath()
        path.addLines(between: [start, end])
        if aim.isLocked {
            let dx = end.x - start.x, dy = end.y - start.y
            let distance = hypot(dx, dy)
            let along = min(0.55, 62 * zoom / max(1, distance))
            let notch = CGPoint(x: start.x + dx * along, y: start.y + dy * along)
            let normal = CGPoint(x: -dy * 4 * zoom / max(1, distance), y: dx * 4 * zoom / max(1, distance))
            path.move(to: CGPoint(x: notch.x - normal.x, y: notch.y - normal.y))
            path.addLine(to: CGPoint(x: notch.x + normal.x, y: notch.y + normal.y))
        }
        siegeGuide.path = path
        siegeGuide.lineWidth = (aim.isLocked ? 1.65 : 1.05) * zoom
        siegeGuide.strokeColor = UIColor.iskra(0xFFE2A6).withAlphaComponent(aim.isLocked ? 0.94 : 0.43)
        siegeGuide.alpha = warnings.opacity(from: start, to: end, radius: 2)
        siegeGuide.isHidden = false
    }

    private func renderFieldArt(_ cue: HeroFieldArt.Cue, effect: EffectPose, time: Double,
                                zoom: CGFloat, reduceMotion: Bool, opacity: CGFloat) {
        let art: HeroFieldArt
        if let existing = fieldInstances[effect.id] {
            art = existing
        } else {
            art = HeroFieldArt()
            groundCueLayer.addChild(art)
            fieldInstances[effect.id] = art
        }
        art.render(cue, id: effect.id, from: effect.emitter ?? effect.location, to: effect.target,
                   radius: CGFloat(effect.radius), heading: effect.heading, tint: effect.tint, time: time,
                   groundScale: groundScale, cameraScale: zoom, reduceMotion: reduceMotion, opacity: opacity)
    }

    private func renderFlame(_ flame: FlameSample, effect: EffectPose, time: Double, reduceMotion: Bool,
                             protectedArea: CGRect?, warnings: GroundWarningCoverage) {
        var instance: FlameInstance
        if let existing = flameInstances[effect.id] {
            instance = existing
        } else {
            let art = FlameStreamArt()
            art.name = "hero-flame-stream"
            art.zPosition = 37
            addChild(art)
            instance = FlameInstance(art: art, muzzle: effect.emitter ?? effect.location)
            flameInstances[effect.id] = instance
        }
        if let emission = flame.emission {
            let muzzle = effect.emitter ?? instance.muzzle
            let end = CGPoint(x: muzzle.x + effect.target.x - effect.location.x,
                              y: muzzle.y + effect.target.y - effect.location.y)
            instance.art.render(from: muzzle, to: end, radius: effect.radius, age: flame.age,
                                emissionDuration: emission.interval, sizeScale: CGFloat(emission.area),
                                seed: effect.id, reduceMotion: reduceMotion, rate: emission.rate, cone: emission.cone,
                                lifetime: emission.lifetime, groundScale: groundScale, heading: effect.heading,
                                angularVelocity: emission.angularVelocity, emissionDelay: emission.emissionDelay,
                                protectedArea: protectedArea, warnings: warnings) { center, velocity, delay, radius in
                self.flameAtmosphere.addSmoke(at: center, velocity: velocity, startsAt: time + delay, radius: radius)
            }
            if flame.illuminatesFloor {
                // Sample source light births at a fixed cadence, independent of the display refresh rate.
                let samplesPerSecond = 60.0
                let lastActiveSample = Int(ceil(emission.interval * samplesPerSecond)) - 1
                let lastVisibleSample = min(lastActiveSample, Int(flame.age * samplesPerSecond))
                if instance.nextLightSample <= lastVisibleSample {
                    let center = CGPoint(x: muzzle.x + cos(effect.heading) * 30,
                                         y: effect.location.y + sin(effect.heading) * 30 * groundScale)
                    for sample in instance.nextLightSample...lastVisibleSample {
                        if reduceMotion ? sample == 0 : FlameStreamArt.random(effect.id, sample, salt: 211) < 0.30 {
                            let startsAt = time - flame.age + Double(sample) / samplesPerSecond
                            flameAtmosphere.addLight(at: center, startsAt: startsAt)
                        }
                    }
                    instance.nextLightSample = lastVisibleSample + 1
                    flameInstances[effect.id] = instance
                }
            }
        } else if let halfAngle = flame.thermalVentHalfAngle {
            instance.art.renderThermalVent(at: instance.muzzle, radius: CGFloat(effect.radius), heading: effect.heading,
                                           halfAngle: halfAngle, age: effect.age, groundScale: groundScale,
                                           reduceMotion: reduceMotion)
        } else {
            let muzzle = effect.emitter ?? instance.muzzle
            let end = CGPoint(x: muzzle.x + effect.target.x - effect.location.x,
                              y: muzzle.y + effect.target.y - effect.location.y)
            instance.art.renderForgeJet(from: muzzle, to: end, radius: CGFloat(effect.radius) * 0.94,
                                        time: time, reduceMotion: reduceMotion, groundScale: groundScale,
                                        heading: effect.heading)
        }
    }

    private struct BeamAxis {
        let start: CGPoint
        let end: CGPoint
        let length: CGFloat
        let x: CGFloat
        let y: CGFloat

        init(_ start: CGPoint, _ end: CGPoint) {
            self.start = start
            self.end = end
            let dx = end.x - start.x, dy = end.y - start.y
            length = hypot(dx, dy)
            x = dx / max(1, length)
            y = dy / max(1, length)
        }

        func point(_ distance: CGFloat, _ side: CGFloat = 0) -> CGPoint {
            CGPoint(x: start.x + x * distance - y * side, y: start.y + y * distance + x * side)
        }
    }

    private func stroke(_ node: SKShapeNode?, path: CGPath?, name: String, color: UIColor, width: CGFloat,
                        alpha: CGFloat, z: CGFloat) {
        guard let node else { return }
        node.name = name
        node.path = path
        node.fillColor = .clear
        node.strokeColor = color.withAlphaComponent(alpha)
        node.lineWidth = width
        node.lineCap = .round
        node.lineJoin = .round
        node.alpha = 1
        node.zPosition = z
    }

    private func appendLine(_ path: CGMutablePath, _ from: CGPoint, _ to: CGPoint) {
        path.move(to: from)
        path.addLine(to: to)
    }

    private func weaponPolygon(at center: CGPoint, radius: CGFloat, sides: Int, tilt: CGFloat = 1) -> CGPath {
        let result = CGMutablePath()
        for index in 0..<sides {
            let angle = CGFloat(index) * 2 * .pi / CGFloat(sides)
            let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius * tilt)
            if index == 0 { result.move(to: point) } else { result.addLine(to: point) }
        }
        result.closeSubpath()
        return result
    }

    private func renderRail(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat, time: Double,
                            reduceMotion: Bool) {
        let muzzle = effect.emitter ?? effect.location
        let axis = BeamAxis(effect.kind == .warning ? effect.location : muzzle, effect.target)
        guard axis.length > 1 || effect.kind == .impact else { return }
        let pixel = max(0.5, zoom)
        let q = 1 - effect.age
        let color = effect.evolution == .longrail ? effect.tint : UIColor.iskra(0x9FD8FF)
        let width = CGFloat(effect.radius) * 2
        if effect.kind == .warning {
            let charge = 1 - pow(q, 3)
            let offset = width * 1.4 * (1 - charge) + pixel
            let lines = CGMutablePath()
            let cadence = reduceMotion ? 0 : CGFloat(time * 300).truncatingRemainder(dividingBy: 18 * pixel)
            for sign: CGFloat in [-1, 1] {
                var cursor = -cadence
                while cursor < axis.length {
                    let end = min(axis.length, cursor + 10 * pixel)
                    if end > 0 { appendLine(lines, axis.point(max(0, cursor), sign * offset), axis.point(end, sign * offset)) }
                    cursor += 18 * pixel
                }
            }
            let capacitors = CGMutablePath()
            let radius = (10 - 6 * charge) * pixel
            let rotation = reduceMotion ? 0 : CGFloat(time * 14)
            for index in 0..<3 {
                let start = rotation + CGFloat(index) * 2 * .pi / 3
                capacitors.move(to: CGPoint(x: muzzle.x + cos(start) * radius, y: muzzle.y + sin(start) * radius))
                capacitors.addRelativeArc(center: muzzle, radius: radius, startAngle: start, delta: 1.3, transform: .identity)
            }
            stroke(nodes.outer, path: lines, name: "hero-rail-charge", color: color, width: pixel,
                   alpha: 0.25 + 0.50 * charge, z: 0)
            stroke(nodes.core, path: capacitors, name: "hero-rail-capacitors", color: .white, width: 1.2 * pixel,
                   alpha: 0.55 + 0.45 * charge, z: 37.01)
            return
        }

        if effect.kind == .impact {
            let size = CGFloat(effect.radius)
            let center = effect.location
            let ring = weaponPolygon(at: center, radius: size * (0.32 + 0.68 * effect.age), sides: 6)
            let contact = muzzleStar(at: center, heading: effect.heading, reach: min(8 * pixel, size * 0.9))
            stroke(nodes.outer, path: ring, name: "hero-rail-contact", color: color, width: 1.15 * pixel,
                   alpha: q * 0.74, z: 37)
            stroke(nodes.core, path: contact, name: "hero-rail-contact-core", color: .white, width: pixel,
                   alpha: q, z: 37.01)
            return
        }

        let channel = line(from: axis.start, to: axis.end)
        stroke(nodes.outer, path: channel, name: "hero-rail-halo", color: color,
               width: width * 1.5, alpha: q * 0.12, z: 37)
        stroke(nodes.core, path: channel, name: "hero-rail-sheath", color: color,
               width: width * (0.28 + q * 0.3), alpha: q * 0.70, z: 37.01)
        stroke(nodes.bevel, path: channel, name: "hero-rail-core", color: .white,
               width: max(0.75 * pixel, width * 0.16 * (0.4 + q * 0.6)), alpha: q, z: 0.02)

        let ornaments = CGMutablePath()
        if !reduceMotion {
            let steps = min(140, Int(ceil(axis.length / 6)))
            let phase = CGFloat(effect.id % 17) + effect.age * 9
            let amplitude = width * (0.4 + effect.age * 0.35)
            for offset in [CGFloat.zero, .pi] {
                for step in 0...steps {
                    let distance = axis.length * CGFloat(step) / CGFloat(steps)
                    let point = axis.point(distance, sin(distance * 0.09 + phase + offset) * amplitude)
                    if step == 0 { ornaments.move(to: point) } else { ornaments.addLine(to: point) }
                }
            }
            let radius = width * (0.8 + effect.age * 1.6)
            for index in 1...3 {
                let center = axis.length * CGFloat(index) / 7
                for step in 0...16 {
                    let rotation = CGFloat(step) * 2 * .pi / 16
                    let point = axis.point(center + cos(rotation) * radius * 0.4, sin(rotation) * radius * 0.85)
                    if step == 0 { ornaments.move(to: point) } else { ornaments.addLine(to: point) }
                }
                ornaments.closeSubpath()
            }
        }
        stroke(nodes.detail, path: reduceMotion ? nil : ornaments, name: "hero-rail-helix", color: .iskra(0xD5EDFF),
               width: 1.2 * pixel, alpha: q * 0.61, z: 0.01)
    }

    private func renderArcShot(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat, reduceMotion: Bool) {
        let axis = BeamAxis(effect.emitter ?? effect.location, effect.target)
        guard axis.length > 1 else { return }
        let breaker = effect.evolution == .circuitbreaker
        let sky = effect.evolution == .stormdome && axis.start.y - axis.end.y > 44
        let pixel = max(0.5, zoom)
        let count = max(4, min(18, Int(ceil(axis.length / 20))))
        let jitter: CGFloat = sky ? 22 : 8
        func tracePoint(_ step: Int) -> CGPoint {
            let progress = CGFloat(step) / CGFloat(count)
            let grain = sin(CGFloat(effect.id % 251 + step * 31) * 1.783)
            let shift = step == 0 || step == count ? 0 : grain * jitter
            return axis.point(axis.length * progress, shift)
        }

        let main = CGMutablePath()
        main.move(to: axis.start)
        let grow = reduceMotion ? 1 : min(1, effect.age * 8 + 0.16)
        let last = grow * CGFloat(count)
        let complete = Int(last)
        if complete > 0 {
            for step in 1...complete { main.addLine(to: tracePoint(step)) }
        }
        if complete < count {
            let a = tracePoint(complete)
            let b = tracePoint(complete + 1)
            let remainder = last - CGFloat(complete)
            main.addLine(to: CGPoint(x: a.x + (b.x - a.x) * remainder, y: a.y + (b.y - a.y) * remainder))
        }
        let alpha = min(1, (1 - effect.age) * 2)
        let width: CGFloat = breaker ? 2.1 : sky ? 1.7 : 1.3
        stroke(nodes.outer, path: main, name: "hero-arc-channel", color: effect.tint, width: width * 1.6 * pixel,
               alpha: alpha, z: 37)
        stroke(nodes.core, path: main, name: "hero-arc-core", color: .white, width: width * 0.60 * pixel,
               alpha: alpha, z: 37.01)

        let branches = CGMutablePath()
        if !reduceMotion && grow == 1 {
            let forkCount = sky ? 2 : 1
            for index in 0..<forkCount {
                let step = max(1, count * (index + 2) / 5)
                let joint = tracePoint(step)
                let reach = CGFloat(19 + index * 6) * pixel
                let side: CGFloat = (effect.id + index).isMultiple(of: 2) ? 1 : -1
                let fork = BeamAxis(joint, axis.point(axis.length * CGFloat(step) / CGFloat(count) + reach, side * reach))
                branches.move(to: joint)
                branches.addLine(to: fork.point(fork.length * 0.37, side * 4 * pixel))
                branches.addLine(to: fork.point(fork.length * 0.68, -side * 2 * pixel))
                branches.addLine(to: fork.end)
            }
        }
        stroke(nodes.bevel, path: branches, name: "hero-arc-branch", color: effect.tint, width: width * 0.75 * pixel,
               alpha: alpha * 0.85, z: 0.01)

        let contact = CGMutablePath()
        if grow == 1 {
            let reach = (2 + 7 * effect.age) * pixel
            contact.addPath(weaponPolygon(at: axis.end, radius: reach, sides: 6))
            if !reduceMotion {
                for index in 0..<3 {
                    let angle = CGFloat(effect.id % 16) * 0.37 + CGFloat(index) * 2.4
                    let dx = cos(angle), dy = sin(angle)
                    appendLine(contact, CGPoint(x: axis.end.x + dx * reach, y: axis.end.y + dy * reach),
                               CGPoint(x: axis.end.x + dx * (reach + 4 * pixel), y: axis.end.y + dy * (reach + 4 * pixel)))
                }
            }
        }
        stroke(nodes.detail, path: contact, name: "hero-arc-contact", color: .iskra(0xE6F3FF),
               width: 1.1 * pixel, alpha: alpha * 0.87, z: 0.02)
    }

    private func renderThunderclap(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat,
                                    reduceMotion: Bool, opacity: CGFloat) {
        let pixel = max(0.5, zoom)
        let fade = 1 - effect.age
        let center = effect.location
        let radius = CGFloat(effect.radius) * (1 - 0.96 * pow(fade, 3))
        let floor = CGMutablePath()
        for reach in [radius, radius * 0.66] {
            let height = reach * groundScale
            floor.addEllipse(in: CGRect(x: center.x - reach, y: center.y - height, width: reach * 2, height: height * 2))
        }
        stroke(nodes.outer, path: floor, name: "hero-thunderclap-ring", color: effect.tint, width: 1.8 * pixel,
               alpha: fade * 0.78 * opacity, z: 0)

        let landing = CGPoint(x: center.x, y: center.y + 6 * pixel)
        let top = CGPoint(x: center.x + CGFloat(effect.id % 57 - 28), y: center.y + 420)
        let axis = BeamAxis(top, landing)
        let main = CGMutablePath()
        let forks = CGMutablePath()
        let steps = 18
        main.move(to: top)
        for index in 1..<steps {
            let distance = axis.length * CGFloat(index) / CGFloat(steps)
            let shift = sin(CGFloat(effect.id % 67 + index * 13) * 1.559) * (reduceMotion ? 14 : 24)
            let joint = axis.point(distance, shift)
            main.addLine(to: joint)
            if !reduceMotion && (index == 5 || index == 9 || index == 13) {
                let side: CGFloat = index == 9 ? -1 : 1
                forks.move(to: joint)
                forks.addLine(to: axis.point(distance + 29, side * 22 + shift / 2))
                forks.addLine(to: axis.point(distance + 61, side * 50 + shift))
                forks.addLine(to: axis.point(distance + 94, side * 49 + shift))
            }
        }
        main.addLine(to: landing)
        stroke(nodes.core, path: main, name: "hero-thunderclap-channel", color: .iskra(0xE2D4FF), width: 2.8 * pixel,
               alpha: min(1, fade * 1.8), z: 37)
        stroke(nodes.bevel, path: main, name: "hero-thunderclap-core", color: .white, width: 1.1 * pixel,
               alpha: fade, z: 0.01)
        forks.addPath(weaponPolygon(at: landing, radius: min(34 * pixel, 4 * pixel + radius * 0.12), sides: 6))
        stroke(nodes.detail, path: forks, name: "hero-thunderclap-forks", color: effect.tint, width: 1.2 * pixel,
               alpha: fade * 0.85, z: 0.02)
    }

    private static let cryoLightTexture: SKTexture = {
        let count = 64
        let options = UIGraphicsImageRendererFormat()
        options.scale = 1
        options.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: count, height: 2), format: options).image { context in
            for index in 0..<count {
                let step = CGFloat(index) / CGFloat(count - 1)
                let opacity = step <= 0.70 ? 0.88 - step / 0.70 * 0.25 : 0.63 - (step - 0.70) / 0.30 * 0.40
                context.cgContext.setFillColor(UIColor.white.withAlphaComponent(opacity).cgColor)
                context.cgContext.fill(CGRect(x: index, y: 0, width: 1, height: 2))
            }
        }
        return SKTexture(image: image)
    }()

    private func renderCryoBeam(_ effect: EffectPose, in nodes: EffectNodes, cameraScale: CGFloat, time: Double,
                                reduceMotion: Bool, footprintOpacity: CGFloat) {
        let footprint = CGMutablePath()
        let radius = CGFloat(effect.radius)
        let angle = CGFloat(effect.heading)
        let pixel = max(0.5, cameraScale)
        let across = CGPoint(x: -sin(angle) * radius, y: cos(angle) * radius * groundScale)
        for side: CGFloat in [-1, 1] {
            appendLine(footprint, CGPoint(x: effect.location.x + side * across.x, y: effect.location.y + side * across.y),
                       CGPoint(x: effect.target.x + side * across.x, y: effect.target.y + side * across.y))
        }

        let emitter = effect.emitter ?? CGPoint(x: effect.location.x, y: effect.location.y + 4.5 * pixel)
        let end = CGPoint(x: effect.target.x, y: effect.target.y + 3.5 * pixel)
        let axis = BeamAxis(emitter, end)
        let ice: UIColor
        if effect.evolution == .cryofork {
            ice = effect.auxiliaryBeam ? .iskra(0xA8BDFF) : .iskra(0x7DF1FF)
        } else {
            ice = effect.auxiliaryBeam ? .iskra(0xA0C8FF) : .iskra(0x8FE8FF)
        }
        let alpha: CGFloat = reduceMotion ? 0.82 : 1 - max(0, (effect.age - 0.72) / 0.28) * 0.58
        stroke(nodes.outer, path: footprint, name: "hero-cryo-footprint", color: ice, width: 0.8 * pixel,
               alpha: (effect.auxiliaryBeam ? 0.29 : 0.22) * alpha * footprintOpacity, z: 0)
        stroke(nodes.core, path: line(from: emitter, to: end), name: "hero-cryo-edge", color: .iskra(0xEFFAFF),
               width: pixel, alpha: 0.73 * alpha, z: 37.01)
        if let light = nodes.cryoLight {
            light.name = "hero-cryo-light"
            light.color = ice
            light.colorBlendFactor = 1
            light.size = CGSize(width: axis.length, height: max(2 * pixel, radius * 0.50))
            light.position = axis.point(axis.length * 0.5)
            light.zRotation = atan2(axis.y, axis.x)
            light.alpha = alpha
            light.zPosition = -0.01
        }
        let chevrons = CGMutablePath()
        if !reduceMotion {
            let count = effect.auxiliaryBeam ? 3 : 5
            // Use the battle clock so damage ticks cannot restart the traveling ice.
            let phase = CGFloat(time * 1.8).truncatingRemainder(dividingBy: 1)
            let span = radius * 0.64
            let depth = min(3.8 * pixel, span)
            for index in 0..<count {
                let step = (phase + CGFloat(index) / CGFloat(count)).truncatingRemainder(dividingBy: 1)
                let distance = step * axis.length
                guard distance > depth else { continue }
                chevrons.move(to: axis.point(distance - depth, span))
                chevrons.addLine(to: axis.point(distance))
                chevrons.addLine(to: axis.point(distance - depth, -span))
            }
        }
        stroke(nodes.detail, path: reduceMotion ? nil : chevrons, name: "hero-cryo-chevron", color: .iskra(0xD8F7FF),
               width: 0.9 * pixel, alpha: 0.65 * alpha * footprintOpacity, z: 0.02)
    }

    private func renderShock(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat,
                             reduceMotion: Bool, opacity: CGFloat) {
        let remaining = 1 - effect.age
        let pixel = max(0.5, zoom)
        let radius = CGFloat(effect.radius)
        if effect.kind != .zone {
            renderShockLane(effect, in: nodes, pixel: pixel, reduceMotion: reduceMotion, opacity: opacity)
            return
        }
        let reach = radius * (1 - pow(remaining, 3))
        guard reach > 0 else { return }
        let seismic = effect.evolution == .seismic
        let alpha = pow(remaining, 0.62) * opacity
        let center = effect.location
        let height = reach * groundScale
        let ellipse = CGPath(ellipseIn: CGRect(x: center.x - reach, y: center.y - height,
                                               width: reach * 2, height: height * 2), transform: nil)
        stroke(nodes.outer, path: ellipse, name: "hero-shock-rim", color: .iskra(0x10121C),
               width: (seismic ? 6.2 : 4.3) * pixel, alpha: 0.86 * alpha, z: 0)
        stroke(nodes.core, path: ellipse, name: "hero-shock-front", color: effect.tint,
               width: (seismic ? 2.8 : 2) * pixel, alpha: 0.92 * alpha, z: 0.01)
        guard !reduceMotion else {
            nodes.bevel?.path = nil
            nodes.detail?.path = nil
            return
        }
        stroke(nodes.bevel, path: ellipse, name: "hero-shock-spine", color: .iskra(0xFFF4D8),
               width: 0.92 * pixel, alpha: 0.75 * alpha, z: 0.01)

        let seams = CGMutablePath()
        if reach > 13 * pixel {
            let count = seismic ? 12 : 8
            let span = 2 * .pi / CGFloat(count)
            let inner = reach - min(reach * 0.36, (seismic ? 10 : 6) * pixel)
            func point(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
                CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius * groundScale)
            }
            let rotation = CGFloat(effect.id % 3) * span / 3
            for index in 0..<count {
                let angle = rotation + span * (CGFloat(index) + 0.08)
                seams.move(to: point(angle, reach))
                for step in 0...5 {
                    let turn = span * (0.07 + CGFloat(step) / 5 * (seismic ? 0.50 : 0.42))
                    seams.addLine(to: point(angle + turn, inner))
                }
                seams.addLine(to: point(angle + span * (seismic ? 0.64 : 0.56), reach))
            }
        }
        stroke(nodes.detail, path: seams, name: "hero-shock-seams", color: effect.tint, width: 1.15 * pixel,
               alpha: 0.47 * alpha, z: 0.02)
    }

    private func renderShockLane(_ effect: EffectPose, in nodes: EffectNodes, pixel: CGFloat,
                                 reduceMotion: Bool, opacity: CGFloat) {
        let axis = BeamAxis(effect.location, effect.target)
        guard axis.length > 1 else { return }
        let lane = effect.evolution == .faultline
        let width = CGFloat(effect.radius)
        let remaining = 1 - effect.age
        let sides = CGMutablePath()
        let hot = CGMutablePath()
        guard effect.kind != .warning else {
            let charge = reduceMotion ? 0.62 : effect.age
            let tip = axis.length * (0.22 + charge * 0.66)
            let size = min(width * 0.5, 15 * pixel)
            for side: CGFloat in [-1, 1] {
                var step: CGFloat = 0
                while step < axis.length {
                    appendLine(sides, axis.point(step, side * width), axis.point(min(step + 6 * pixel, axis.length), side * width))
                    step += 11 * pixel
                }
            }
            sides.move(to: axis.point(tip - size, -size * 0.58))
            sides.addLine(to: axis.point(tip))
            sides.addLine(to: axis.point(tip - size, size * 0.58))
            stroke(nodes.core, path: sides, name: "hero-faultline-charge", color: effect.tint, width: 1.7 * pixel,
                   alpha: (0.48 + 0.38 * charge) * opacity, z: 0.01)
            return
        }

        let profile: [(CGFloat, CGFloat)] = [(0.12, 0.18), (0.18, -0.12), (0.31, 0.06), (0.38, -0.39),
                                            (0.55, 0.28), (0.62, -0.16), (0.73, 0.13), (0.79, -0.35),
                                            (0.91, 0.21), (1, 0)]
        hot.move(to: axis.start)
        for (along, side) in profile { hot.addLine(to: axis.point(along * axis.length, side * width * 0.72)) }
        if lane {
            for side: CGFloat in [-1, 1] { appendLine(sides, axis.point(0, side * width), axis.point(axis.length, side * width)) }
            stroke(nodes.detail, path: sides, name: "hero-faultline-edges", color: effect.tint, width: 1.2 * pixel,
                   alpha: remaining * 0.47 * opacity, z: 0.02)
        }
        stroke(nodes.outer, path: hot, name: "hero-faultline-rim", color: .iskra(0x10121B), width: 4.2 * pixel,
               alpha: remaining * 0.93 * opacity, z: 0)
        stroke(nodes.core, path: hot, name: "hero-faultline-seam", color: effect.tint, width: (lane ? 3.1 : 2) * pixel,
               alpha: remaining * opacity, z: 0.01)
        if !reduceMotion {
            stroke(nodes.bevel, path: hot, name: "hero-faultline-core", color: .iskra(0xFFF1CD), width: 1.05 * pixel,
                   alpha: remaining * remaining * 0.84 * opacity, z: 0.01)
        } else {
            nodes.bevel?.path = nil
        }
    }

    private func renderRepairTransfer(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat) {
        let emitter = effect.emitter ?? effect.location
        let remaining = 1 - effect.age
        let pixel = min(1.45, max(0.75, zoom))
        if effect.kind == .beam {
            let transfer = line(from: effect.target, to: emitter)
            let width = CGFloat(effect.radius) * pixel
            stroke(nodes.outer, path: transfer, name: "hero-repair-swarm-link", color: effect.tint,
                   width: width * (0.4 + remaining * 0.6) * 2.2, alpha: remaining, z: 37)
            stroke(nodes.core, path: transfer, name: "hero-repair-swarm-link-core", color: .white,
                   width: width * remaining * 0.7, alpha: remaining, z: 37.01)
        } else {
            let radius = (3 + (CGFloat(effect.radius) - 3) * (1 - remaining * remaining * remaining)) * pixel
            let hex = weaponPolygon(at: emitter, radius: radius, sides: 6)
            stroke(nodes.outer, path: hex, name: "hero-repair-swarm-hex", color: effect.tint,
                   width: 1.4 * (1 - effect.age * 0.6) * pixel, alpha: remaining * 0.9, z: 37)
            nodes.core.path = nil
        }
    }

    private func renderDeflection(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat, reduceMotion: Bool) {
        let axis = BeamAxis(effect.emitter ?? effect.location, effect.target)
        let pixel = max(0.5, zoom)
        let remaining = 1 - effect.age
        let heartbeat = max(0, 1 - effect.age / 0.70)
        let channel = line(from: axis.start, to: axis.end)
        stroke(nodes.outer, path: channel, name: "hero-deflector-return", color: effect.tint,
               width: 2.25 * (0.4 + heartbeat * 0.6) * 2.2 * pixel, alpha: heartbeat, z: 37)
        stroke(nodes.core, path: channel, name: "hero-deflector-core", color: .white,
               width: 2.25 * heartbeat * 0.7 * pixel, alpha: heartbeat, z: 37.01)
        let rim = weaponPolygon(at: axis.end, radius: (3 + 14 * effect.age) * pixel, sides: 6)
        stroke(nodes.bevel, path: rim, name: "hero-deflector-hex", color: effect.tint, width: 1.55 * pixel,
               alpha: remaining * 0.84, z: 0.01)
        let glint = CGMutablePath()
        let contact = axis.end
        appendSparkRays(to: glint, at: contact, angle: CGFloat.pi / 12,
                        reach: (reduceMotion ? 5 : 8) * pixel, waist: 1.3 * pixel)
        if !reduceMotion {
            for index in -2...2 {
                let side = CGFloat(index) * 3 * pixel
                let distance = axis.length + (8 + effect.age * 18) * pixel
                appendLine(glint, axis.point(distance, side), axis.point(distance + 4 * pixel, side * 1.2))
            }
        }
        stroke(nodes.detail, path: glint, name: "hero-deflector-spark", color: .iskra(0xEBFAFF), width: 0.95 * pixel,
               alpha: max(0, 1 - effect.age / 0.61), z: 0.02)
    }

    private func renderGroundCue(_ cue: GroundCue, effect: EffectPose, in nodes: EffectNodes,
                                 cameraScale: CGFloat, reduceMotion: Bool, warnings: GroundWarningCoverage) {
        let pixel = max(0.5, cameraScale)
        let radius: CGFloat
        let path: CGMutablePath
        let phase: CGFloat
        let thickness: CGFloat
        let outline: CGFloat
        let tint: UIColor
        switch cue {
        case .radar:
            radius = reduceMotion ? 48 : 20 + (CGFloat(effect.radius) - 20) * effect.age * effect.age
            path = fieldArcs(at: effect.location, radius: radius, segments: 4, opening: 0.31)
            phase = (reduceMotion ? 0.86 : 0.98) * (1 - effect.age)
            thickness = 1.25
            outline = 2.85
            tint = .iskra(0x85FBD8)
        case .allyExpiry:
            radius = CGFloat(effect.radius)
            path = CGMutablePath()
            phase = reduceMotion ? 0.85 : 0.59 + 0.33 * effect.age
            thickness = 1.5
            outline = 3
            tint = .iskra(0xB9D2A9)
        }
        func point(_ angle: CGFloat, _ reach: CGFloat) -> CGPoint {
            CGPoint(x: effect.location.x + cos(angle) * reach,
                    y: effect.location.y + sin(angle) * reach * groundScale)
        }
        for axis in 0..<4 {
            let angle = CGFloat(axis) * .pi / 2
            let inset = point(angle, max(0, radius - 6 * pixel))
            let end = point(angle, radius)
            let dx = -sin(angle) * 3.5 * pixel
            let dy = cos(angle) * 3.5 * pixel * groundScale
            switch cue {
            case .radar:
                path.move(to: CGPoint(x: end.x + dx, y: end.y + dy))
                path.addLine(to: inset)
                path.addLine(to: CGPoint(x: end.x - dx, y: end.y - dy))
            case .allyExpiry:
                // Four brackets mark the ally's blast reach as a friendly signal.
                path.move(to: inset)
                path.addLine(to: end)
                path.move(to: CGPoint(x: end.x + dx, y: end.y + dy))
                path.addLine(to: CGPoint(x: end.x - dx, y: end.y - dy))
            }
        }
        nodes.outer.path = path
        nodes.outer.strokeColor = .iskra(0x10242C)
        nodes.outer.lineWidth = outline * pixel
        nodes.outer.lineCap = .round
        let opacity = warnings.opacity(at: effect.location, radius: radius)
        nodes.outer.alpha = phase * opacity * 0.85
        nodes.core.path = path
        nodes.core.strokeColor = tint
        nodes.core.lineWidth = thickness * pixel
        nodes.core.lineCap = .round
        nodes.core.alpha = phase * opacity
        nodes.core.zPosition = 0.01
    }

    private func project(_ point: Vector2) -> CGPoint {
        CGPoint(x: CGFloat(point.x), y: CGFloat(point.y) * groundScale)
    }

    private func line(from start: CGPoint, to end: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.move(to: start)
        path.addLine(to: end)
        return path
    }

    private func fieldArcs(at center: CGPoint, radius: CGFloat, segments: Int,
                           opening: CGFloat = 0.39) -> CGMutablePath {
        let path = CGMutablePath()
        let span = 2 * CGFloat.pi / CGFloat(segments)
        for segment in 0..<segments {
            for step in 0...8 {
                let angle = span * (CGFloat(segment) + opening / 2 + CGFloat(step) / 8 * (1 - opening))
                let point = CGPoint(x: center.x + cos(angle) * radius,
                                    y: center.y + sin(angle) * radius * groundScale)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }

    private func clockDial(at center: CGPoint, radius: CGFloat, advance: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let height = radius * groundScale
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - height, width: radius * 2, height: height * 2))
        for notch in 0..<12 {
            let angle = Double(notch) * .pi / 6
            let inset: CGFloat = notch.isMultiple(of: 3) ? 13 : 7
            let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle)) * groundScale
            path.move(to: CGPoint(x: center.x + dx * (radius - inset), y: center.y + dy * (radius - inset)))
            path.addLine(to: CGPoint(x: center.x + dx * radius, y: center.y + dy * radius))
        }
        let angle = advance * 2 * .pi
        path.move(to: center)
        path.addLine(to: CGPoint(x: center.x + sin(angle) * radius * 0.49, y: center.y + cos(angle) * height * 0.49))
        return path
    }

    private func arc(at center: CGPoint, heading: Double, radius: CGFloat, halfAngle: Double) -> CGPath {
        let path = CGMutablePath()
        for index in 0...12 {
            let angle = heading - halfAngle + 2 * halfAngle * Double(index) / 12
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * radius,
                                y: center.y + CGFloat(sin(angle)) * radius * groundScale)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func muzzleStar(at point: CGPoint, heading: Double, reach: CGFloat) -> CGPath {
        let angle = atan2(CGFloat(sin(heading)) * groundScale, CGFloat(cos(heading)))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: point.x - cos(angle) * reach * 0.26, y: point.y - sin(angle) * reach * 0.26))
        path.addLine(to: CGPoint(x: point.x + cos(angle) * reach, y: point.y + sin(angle) * reach))
        let normal = reach * 0.29
        path.move(to: CGPoint(x: point.x - sin(angle) * normal, y: point.y + cos(angle) * normal))
        path.addLine(to: CGPoint(x: point.x + sin(angle) * normal, y: point.y - cos(angle) * normal))
        return path
    }

    private func renderTriangleCue(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat, reduceMotion: Bool) {
        let main = CGMutablePath()
        let detail = CGMutablePath()
        let forward = CGPoint(x: cos(effect.heading), y: sin(effect.heading) * groundScale)
        let sideways = CGPoint(x: -sin(effect.heading), y: cos(effect.heading) * groundScale)
        let width: CGFloat
        func stroke(_ path: CGMutablePath, from: CGPoint, to: CGPoint) {
            path.move(to: from)
            path.addLine(to: to)
        }
        func offset(_ point: CGPoint, by vector: CGPoint, distance: CGFloat) -> CGPoint {
            CGPoint(x: point.x + vector.x * distance, y: point.y + vector.y * distance)
        }

        switch effect.kind {
        case .triangleLaunch:
            let origin = effect.emitter ?? effect.location
            let length = reduceMotion ? 8 : CGFloat(effect.radius)
            for side: CGFloat in [-1, 1] {
                let start = offset(origin, by: sideways, distance: 3.7 * side)
                stroke(main, from: start, to: offset(start, by: forward, distance: length))
                stroke(detail, from: start, to: offset(start, by: forward, distance: length))
            }
            width = 1.25
        case .triangleCut:
            let center = effect.location
            let span = reduceMotion ? 6.5 : CGFloat(effect.radius)
            let left = offset(center, by: sideways, distance: -span)
            let right = offset(center, by: sideways, distance: span)
            stroke(main, from: left, to: right)
            stroke(detail, from: left, to: right)
            if !reduceMotion {
                let leading = offset(center, by: forward, distance: span)
                stroke(detail, from: offset(leading, by: sideways, distance: -span * 0.45),
                       to: offset(leading, by: sideways, distance: span * 0.45))
            }
            width = effect.radius > 13 ? 2.4 : 1.8
        case .triangleLatch:
            guard effect.triangleTips.count == 3 else { return }
            let left = effect.triangleTips[1]
            let right = effect.triangleTips[2]
            let leading = CGPoint(x: right.x - left.x, y: right.y - left.y)
            let fromLeft = offset(left, by: leading, distance: 0.28)
            let fromRight = offset(right, by: leading, distance: -0.28)
            stroke(main, from: left, to: fromLeft)
            stroke(main, from: right, to: fromRight)
            stroke(detail, from: left, to: fromLeft)
            stroke(detail, from: right, to: fromRight)
            if !reduceMotion && effect.age < 0.69 {
                let center = offset(left, by: leading, distance: 0.5)
                let spark = muzzleStar(at: center, heading: effect.heading, reach: 4.5)
                detail.addPath(spark)
            }
            width = 1.35
        default:
            return
        }

        let q = 1 - effect.age
        let fit = max(0.75, min(1.45, zoom))
        nodes.outer.path = main
        nodes.outer.strokeColor = effect.tint
        nodes.outer.lineWidth = width * (0.4 + 0.6 * q) * 2.2 * fit
        nodes.outer.alpha = q * 0.72
        nodes.outer.lineCap = .round
        nodes.outer.zPosition = 37
        nodes.core.path = detail
        nodes.core.strokeColor = .white
        nodes.core.lineWidth = width * q * 0.7 * fit
        nodes.core.alpha = q
        nodes.core.lineCap = .round
        nodes.core.zPosition = 37.01
    }

    private func renderGunAccent(_ effect: EffectPose, in nodes: EffectNodes, reduceMotion: Bool) -> Bool {
        guard let weapon = effect.weapon, effect.kind == .shot || effect.kind == .impact else { return false }
        let muzzle = effect.kind == .shot
        let seconds = effect.age * (muzzle ? 0.13 : 0.16)
        let tint = effect.tint
        let origin = muzzle ? effect.emitter ?? effect.location : effect.location
        let heading = atan2(sin(effect.heading) * groundScale, cos(effect.heading))
        let axis = BeamAxis(origin, CGPoint(x: origin.x + cos(heading) * 2, y: origin.y + sin(heading) * 2))
        let outer = CGMutablePath()
        let center = CGMutablePath()
        let sparks = CGMutablePath()
        var opacity: CGFloat = 1
        var sparkColor = tint
        func particles(_ count: Int, speed: CGFloat, lifetime: CGFloat, spread: CGFloat, direction: CGFloat) {
            guard !reduceMotion, seconds < lifetime else { return }
            let travel = seconds * speed
            for index in 0..<count {
                let noise = CGFloat((effect.id % 37 * 13 + index * 17) % 31) / 30 - 0.5
                let bearing = heading + direction + (CGFloat(index * 2 - count + 1) / CGFloat(count) + noise * 0.35) * spread
                let dx = cos(bearing), dy = sin(bearing)
                let tail = max(0, travel - 0.026 * speed)
                appendLine(sparks, CGPoint(x: origin.x + dx * tail, y: origin.y + dy * tail),
                           CGPoint(x: origin.x + dx * (travel + 1), y: origin.y + dy * (travel + 1)))
            }
        }
        func flashSize(_ size: CGFloat, lifetime: CGFloat) -> CGFloat {
            let phase = min(1, seconds / lifetime)
            opacity = 1 - 0.7 * phase
            guard phase < 1 else { return 0 }
            return size * (phase < 0.3 ? 0.55 + phase * 1.5 : 1 - (phase - 0.3) * 0.85)
        }
        func facet(_ path: CGMutablePath, _ corners: [(CGFloat, CGFloat)], scale: CGFloat) {
            path.addLines(between: corners.map { axis.point($0.0 * scale, $0.1 * scale) })
            path.closeSubpath()
        }
        switch (weapon, muzzle) {
        case (.blaster, true), (.cannon, true):
            let size: CGFloat = weapon == .cannon ? 5.7 : effect.evolution == .needleline ? 3.3 : 4.2
            if effect.evolution != .annihilator, weapon != .cannon || !reduceMotion {
                let span = flashSize(size, lifetime: 0.09)
                if span > 0 {
                    facet(outer, [(2.6, 0), (0, 0.4), (-0.55, 0), (0, -0.4)], scale: span)
                    facet(outer, [(0, 1.05), (0.28, 0), (0, -1.05), (-0.28, 0)], scale: span)
                    facet(center, [(1.4, 0), (0, 0.18), (-0.30, 0), (0, -0.18)], scale: span)
                }
                if weapon == .cannon { particles(2, speed: 112, lifetime: 0.08, spread: 0.27, direction: 0) }
            }
        case (.beltgun, true):
            particles(1, speed: 95, lifetime: 0.056, spread: 0.18, direction: 0)
        case (.beltgun, false):
            particles(2, speed: 95, lifetime: 0.09, spread: .pi, direction: CGFloat(effect.id % 9))
        case (.missiles, false):
            // This contact is projected at the target's height for an aerial interception.
            // The separate blast event owns the footprint at ground level.
            let size = min(5.5, max(3.2, CGFloat(effect.radius)))
            if reduceMotion {
                outer.addPath(weaponPolygon(at: origin, radius: size, sides: 6))
                opacity = 1 - effect.age
            } else {
                let reach = flashSize(size, lifetime: 0.10)
                if reach > 0 {
                    appendSparkRays(to: outer, at: origin, angle: heading, reach: reach * 2.4, waist: reach * 0.52)
                    appendSparkRays(to: center, at: origin, angle: heading, reach: reach * 1.65, waist: reach * 0.22)
                    particles(4, speed: 155, lifetime: 0.10, spread: .pi, direction: 0)
                }
            }
        case (.cannon, false):
            let size: CGFloat = effect.evolution == .siegeSlug ? 5.4 : 4.2
            if reduceMotion {
                facet(outer, [(1.2, 0), (0, 0.7), (-1.2, 0), (0, -0.7)], scale: size)
                opacity = 1 - effect.age
            } else {
                let span = flashSize(size, lifetime: 0.096)
                if span > 0 {
                    // Stretch the star back along the shell's approach.
                    facet(outer, [(1.9, 0), (0.45, 0.38), (0, 1.8), (-0.47, 0.38),
                                  (-3.6, 0), (-0.47, -0.38), (0, -1.8), (0.45, -0.38)], scale: span)
                    appendSparkRays(to: outer, at: origin, angle: heading + .pi / 4, reach: span * 1.42, waist: span * 0.33)
                    facet(center, [(1.2, 0), (0, 0.34), (-2.4, 0), (0, -0.34)], scale: span)
                }
                particles(3, speed: 145, lifetime: 0.10, spread: 0.80, direction: .pi)
            }
        case (.blaster, false):
            if effect.evolution != .annihilator {
                let radius = flashSize(2.5 + CGFloat(effect.radius) * 0.55, lifetime: 0.09)
                let angle = reduceMotion ? 0 : CGFloat(effect.id % 17 - 8) * 0.0375
                if radius > 0 {
                    appendSparkRays(to: outer, at: origin, angle: angle, reach: radius * 2.2, waist: radius * 0.32)
                    appendSparkRays(to: outer, at: origin, angle: angle + .pi / 4, reach: radius * 1.1, waist: radius * 0.26)
                    appendSparkRays(to: center, at: origin, angle: angle, reach: radius * 1.2, waist: radius * 0.16)
                }
                sparkColor = .iskra(0xDBF7FF)
                particles(3, speed: 240, lifetime: 0.14, spread: 0.9, direction: .pi)
            }
        case (.saw, false):
            sparkColor = .iskra(0xFFD9A0)
            particles(5, speed: 240, lifetime: 0.16, spread: 0.9, direction: 0)
        case (.drones, false):
            let reach = 2 + 6 * effect.age
            outer.addPath(weaponPolygon(at: origin, radius: reach, sides: 6))
            sparkColor = .white
            particles(3, speed: 150, lifetime: 0.16, spread: 0.8, direction: 0)
            opacity = 1 - effect.age
        default:
            return false
        }
        let label = "hero-\(weapon.rawValue)-\(muzzle ? "muzzle" : "impact")"
        nodes.outer.name = label
        nodes.outer.path = outer
        nodes.outer.fillColor = weapon == .drones ? .clear : tint.withAlphaComponent(0.9)
        nodes.outer.strokeColor = tint
        nodes.outer.lineWidth = weapon == .drones ? 1.1 : 0
        nodes.outer.alpha = opacity
        nodes.outer.zPosition = 37
        nodes.core.name = label + "-core"
        center.addPath(sparks)
        nodes.core.path = center
        nodes.core.fillColor = .white
        nodes.core.strokeColor = sparkColor.withAlphaComponent(max(0, 0.86 * (1 - effect.age)))
        nodes.core.lineWidth = sparks.isEmpty ? 0 : 1
        nodes.core.zPosition = 37.01
        return true
    }

    private func renderExpirySpark(_ effect: EffectPose, in nodes: EffectNodes, reduceMotion: Bool) {
        let progress = effect.age
        let growth: CGFloat
        if reduceMotion { growth = 1 }
        else if progress < 0.3 { growth = 0.55 + progress * 1.5 }
        else { growth = 1 - (progress - 0.3) * 0.85 }
        let radius = CGFloat(effect.radius) * growth
        let angle = reduceMotion ? 0 : CGFloat(effect.id % 17 - 8) * 0.0375
        let alpha = 1 - progress * 0.7
        let rays = CGMutablePath()
        appendSparkRays(to: rays, at: effect.location, angle: angle, reach: radius * 2.2, waist: radius * 0.32)
        appendSparkRays(to: rays, at: effect.location, angle: angle + .pi / 4, reach: radius * 1.1, waist: radius * 0.26)
        let center = CGMutablePath()
        appendSparkRays(to: center, at: effect.location, angle: angle, reach: radius * 1.2, waist: radius * 0.16)

        nodes.outer.path = rays
        nodes.outer.fillColor = effect.tint.withAlphaComponent(0.85)
        nodes.outer.lineWidth = 0
        nodes.outer.alpha = alpha
        nodes.outer.zPosition = 37
        nodes.core.path = center
        nodes.core.fillColor = .white
        nodes.core.lineWidth = 0
        nodes.core.alpha = alpha
        nodes.core.zPosition = 37.01
    }

    private func appendSparkRays(to path: CGMutablePath, at point: CGPoint, angle: CGFloat,
                                 reach: CGFloat, waist: CGFloat) {
        for ray in 0..<4 {
            let bearing = angle + CGFloat(ray) * .pi / 2
            let tip = CGPoint(x: point.x + cos(bearing) * reach, y: point.y + sin(bearing) * reach)
            let inner = bearing + .pi / 4
            if ray == 0 { path.move(to: tip) } else { path.addLine(to: tip) }
            path.addLine(to: CGPoint(x: point.x + cos(inner) * waist, y: point.y + sin(inner) * waist))
        }
        path.closeSubpath()
    }

    private func electricalArc(from start: CGPoint, to end: CGPoint, id: Int, reducedMotion: Bool) -> CGPath {
        let path = CGMutablePath()
        path.move(to: start)
        let dx = end.x - start.x, dy = end.y - start.y
        let distance = hypot(dx, dy)
        if distance > 1 {
            for i in 1...4 {
                let along = CGFloat(i) / 5
                let shift = CGFloat((id % 17 + 7 * i) % 17 - 8) * (reducedMotion ? 0.85 : 1.45)
                path.addLine(to: CGPoint(x: start.x + dx * along - dy / distance * shift,
                                         y: start.y + dy * along + dx / distance * shift))
            }
        }
        path.addLine(to: end)
        return path
    }

    private static func loadMetrics(_ name: String) -> [String: [Double]] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [Double]].self, from: data)) ?? [:]
    }

    private func sawCradleTexture(_ name: String, texture: (String) -> SKTexture?) -> SKTexture? {
        if let frame = sawCradleTextures[name] { return frame }
        guard let tile = Self.sawCradleTiles[name], let sheet = texture(tile.sheet) else { return nil }
        let rect = CGRect(x: tile.x, y: tile.y, width: tile.width, height: tile.height)
        let frame = SKTexture(rect: rect, in: sheet)
        frame.filteringMode = .linear
        sawCradleTextures[name] = frame
        return frame
    }
}

/// Ground and thrown effects use the same projected footprint as their simulation field.
@MainActor
final class HeroFieldArt: SKNode {
    enum Style {
        case mine(trail: Bool), bomblet, fire, burst, gravityCollapse
        case cannonBurst, missileBurst, mineBurst
        case grenadeLob, grenadeTarget, grenadeBurst
        case lanceTarget
        case gravity(anchored: Bool, moving: Bool), gravitySeed(anchored: Bool)
        case naniteCloud, magnetField(steady: Bool), magnetPull

        static func style(for weapon: WeaponID, evolution: EvolutionID?, kind: WeaponEffectKind, link: WeaponLink?) -> Self? {
            if link == .meteor { return kind == .zone ? .fire : kind == .blast ? .burst : nil }
            if link == .rustsaw && kind == .zone { return .naniteCloud }
            switch (weapon, kind) {
            case (.mines, .zone): return .mine(trail: evolution == .trailmine)
            case (.mines, .warning): return .bomblet
            case (.gravity, .zone): return .gravity(anchored: evolution == .anchorwell, moving: evolution == .horizon)
            case (.gravity, .shot): return .gravitySeed(anchored: evolution == .anchorwell)
            case (.gravity, .blast): return .gravityCollapse
            case (.nanites, .zone): return .naniteCloud
            case (.magnet, .zone): return .magnetField(steady: evolution == .magstorm)
            case (.magnet, .blast): return .magnetField(steady: false)
            case (.magnet, .arc): return .magnetPull
            case (.missiles, .zone) where evolution == .carpet: return .fire
            case (.rail, .warning) where evolution == .lance: return .lanceTarget
            case (.grenadeLauncher, .warning) where evolution == .pinpoint: return .grenadeTarget
            case (.grenadeLauncher, .blast): return .grenadeBurst
            case (.cannon, .blast): return .cannonBurst
            case (.missiles, .blast): return .missileBurst
            case (.mines, .blast): return .mineBurst
            default: return nil
            }
        }

        static func style(for mechanic: ChassisMechanic, kind: WeaponEffectKind) -> Self? {
            guard mechanic == .grenade else { return nil }
            switch kind {
            case .arc: return .grenadeLob
            case .warning: return .grenadeTarget
            case .blast: return .grenadeBurst
            default: return nil
            }
        }
    }

    struct Cue {
        let style: Style
        let age: Double
        let duration: Double
        let armingDuration: Double?
        var focusRadius: Double? = nil
    }

    private let bed = SKShapeNode()
    private let rim = SKShapeNode()
    private let far = SKShapeNode()
    private let body = SKShapeNode()
    private let face = SKShapeNode()
    private let near = SKShapeNode()
    private let hot = SKShapeNode()
    private static let bombletAtlas = HeroProjectileAtlas.named("bomblet")
    private var bombletSprite: SKSpriteNode?

    override init() {
        super.init()
        name = "hero-field-art"
        for (index, node) in [bed, rim, far, body, face, near, hot].enumerated() {
            node.zPosition = CGFloat(index) * 0.01
            node.lineCap = .round
            node.lineJoin = .round
            addChild(node)
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(_ cue: Cue, id: Int, from origin: CGPoint, to target: CGPoint, radius: CGFloat, heading: Double,
                tint: UIColor, time: Double, groundScale: CGFloat, cameraScale: CGFloat,
                reduceMotion: Bool, opacity: CGFloat) {
        let progress = CGFloat(min(1, max(0, cue.age / cue.duration)))
        let clock = reduceMotion ? 0 : CGFloat(time)
        let pixel = min(1.45, max(0.75, cameraScale))
        let range = max(0, radius)
        for node in [bed, rim, far, body, face, near, hot] { node.path = nil }
        // Keep the casing, flight sprite and hot impact visible. Only the
        // secondary field layers yield to overlapping floor warnings.
        bed.alpha = opacity
        rim.alpha = opacity
        far.alpha = opacity
        near.alpha = opacity
        switch cue.style {
        case .mine(let trail):
            near.alpha = 1
            let arm = cue.armingDuration ?? 0
            drawMine(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint, trail: trail,
                     deploy: cue.age, armedAge: cue.age - arm, clock: clock, animated: !reduceMotion)
        case .bomblet:
            drawBomblet(from: origin, to: target, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                        age: cue.age, duration: cue.duration, animated: !reduceMotion)
        case .grenadeLob:
            drawGrenadeLob(from: origin, to: target, radius: range, floor: groundScale, pixel: pixel,
                           heading: CGFloat(heading), tint: tint, life: progress, animated: !reduceMotion)
        case .grenadeTarget:
            drawGrenadeTarget(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint, life: progress)
            drawFocus(at: origin, radius: cue.focusRadius, floor: groundScale, pixel: pixel, tint: tint, opacity: 0.88)
        case .grenadeBurst:
            drawGrenadeBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                             life: progress, animated: !reduceMotion)
            drawFocus(at: origin, radius: cue.focusRadius, floor: groundScale, pixel: pixel, tint: tint,
                      opacity: max(0, 1 - progress * 2))
        case .lanceTarget:
            drawLanceTarget(at: origin, radius: range, floor: groundScale, pixel: pixel, life: progress)
        case .cannonBurst:
            // The directional impact already draws the star and back-spray on the struck plate.
            let fade = max(0, 1 - CGFloat(cue.age) / 0.20)
            if fade > 0 {
                let boundary = ellipse(at: origin, radius: range, floor: groundScale)
                paint(bed, boundary, stroke: .iskra(0x301C22).withAlphaComponent(0.73 * fade), width: 3 * pixel)
                paint(rim, boundary, stroke: .iskra(0xFFE2B5).withAlphaComponent(fade), width: 1.55 * pixel)
            }
        case .missileBurst:
            drawMissileBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                             life: progress, seed: id, animated: !reduceMotion)
        case .mineBurst:
            drawMineBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                          life: progress, animated: !reduceMotion)
        case .gravity(let anchored, let moving):
            let fade = moving || reduceMotion ? 1 : min(1, (1 - progress) * 7)
            drawGravity(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                        anchored: anchored, clock: clock, fade: fade)
        case .gravitySeed(let anchored):
            let lift = reduceMotion ? 0 : sin(progress * .pi) * min(28, hypot(target.x - origin.x, target.y - origin.y) * 0.20)
            let at = CGPoint(x: origin.x + (target.x - origin.x) * progress,
                             y: origin.y + (target.y - origin.y) * progress + lift)
            let size = (anchored ? 5.2 : 4.5) * pixel
            drawCore(at: at, size: size, tint: tint, anchor: anchored, clock: clock)
            let orbit = CGMutablePath()
            appendArc(orbit, at: at, radius: size * 1.8, floor: 0.36, angle: clock * 9, span: 1.2)
            appendArc(orbit, at: at, radius: size * 1.8, floor: 0.36, angle: clock * 9 + .pi, span: 1.2)
            paint(near, orbit, stroke: tint.withAlphaComponent(0.85), width: pixel)
        case .gravityCollapse:
            drawBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint, life: progress,
                      seed: CGFloat(id % 19), animated: !reduceMotion, collapse: true)
        case .naniteCloud:
            drawNaniteCloud(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                            clock: clock, animated: !reduceMotion)
        case .magnetField(let steady):
            drawMagnetField(at: origin, radius: range, floor: groundScale, pixel: pixel, heading: CGFloat(heading),
                            clock: clock, life: progress, steady: steady, animated: !reduceMotion)
        case .magnetPull:
            drawMagnetPull(from: origin, to: target, radius: range, floor: groundScale, pixel: pixel,
                           clock: clock, life: progress, animated: !reduceMotion)
        case .fire:
            drawFire(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                     seed: CGFloat(id % 97), clock: clock, life: progress)
        case .burst:
            drawBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint, life: progress,
                      seed: CGFloat(id % 19), animated: !reduceMotion, collapse: false)
        }
    }

    private static let mineLegAngles = (0..<3).map { 0.5 + CGFloat($0) * 2 * .pi / 3 }

    private func drawMine(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                          trail: Bool, deploy: Double, armedAge: Double, clock: CGFloat, animated: Bool) {
        let settle = CGFloat(min(1, deploy / 0.22))
        let drop = max(0, 1 - settle / 0.59)
        let bounce = settle > 0.59 ? sin((settle - 0.59) / 0.41 * .pi) * 0.15 : 0
        let lift = animated && !trail ? (drop * drop + bounce) * 12 * pixel : 0
        let base = CGPoint(x: center.x, y: center.y + lift)
        let size = min(radius * 0.40, (trail ? 7.5 : 6.4) * pixel)
        paint(bed, ellipse(at: center, radius: size * 1.2, floor: floor), fill: .black.withAlphaComponent(0.49))
        if armedAge >= 0 {
            let dashed = CGMutablePath()
            for index in 0..<18 {
                appendArc(dashed, at: center, radius: radius, floor: floor,
                          angle: CGFloat(index) * .pi / 9 - clock * 0.12, span: 0.15)
            }
            paint(rim, dashed, stroke: tint.withAlphaComponent(0.32), width: pixel)
            if animated && armedAge < 0.35 {
                let sweep = 1 - CGFloat(pow(1 - armedAge / 0.35, 3))
                paint(far, ellipse(at: center, radius: size + (radius - size) * sweep, floor: floor),
                      stroke: tint.withAlphaComponent((1 - sweep) * 0.74), width: 1.15 * pixel)
            }
        }
        let stops = CGMutablePath()
        for angle in Self.mineLegAngles {
            stops.move(to: polar(base, size * 0.62, angle, floor, lift: pixel))
            stops.addLine(to: polar(base, size * 1.33, angle, floor))
        }
        paint(body, stops, stroke: .iskra(0x677684), width: 2.2 * pixel)
        paint(face, polygon(at: base, radius: size, floor: floor, sides: 6, lift: 1.5 * pixel),
              fill: .iskra(0x293443), stroke: tint.withAlphaComponent(0.84), width: pixel)
        paint(near, polygon(at: base, radius: size * 0.47, floor: floor, sides: 6, lift: 3.8 * pixel),
              fill: .iskra(0x556574), stroke: .iskra(0x8795A4), width: 0.7 * pixel)
        let lamp = CGPoint(x: base.x, y: base.y + 4.1 * pixel)
        let lampTint: UIColor = armedAge >= 0 && !trail && sin(clock * 12 + center.x) > 0.28 && animated
            ? .iskra(0xFF6571) : tint.withAlphaComponent(armedAge >= 0 ? 1 : 0.52)
        paint(hot, ellipse(at: lamp, radius: min(size * 0.28, 1.75 * pixel), floor: 0.72), fill: lampTint)
    }

    private func drawBomblet(from origin: CGPoint, to target: CGPoint, radius: CGFloat, floor: CGFloat,
                             pixel: CGFloat, tint: UIColor, age: Double, duration: Double, animated: Bool) {
        // The web charge loses speed exponentially. Normalize its travel to the actual timed landing.
        let travel = CGFloat((1 - exp(-3 * age)) / (1 - exp(-3 * duration)))
        let center = CGPoint(x: origin.x + (target.x - origin.x) * travel,
                             y: origin.y + (target.y - origin.y) * travel)
        rim.name = "cluster-bomblet-landing"
        paint(rim, ellipse(at: target, radius: radius, floor: floor), stroke: tint.withAlphaComponent(0.40), width: pixel)

        guard let atlas = Self.bombletAtlas, !atlas.frames.isEmpty else {
            body.name = "cluster-bomblet-flight"
            paint(body, polygon(at: center, radius: 3.4 * pixel, floor: 0.84, sides: 6),
                  fill: .iskra(0x443928), stroke: .iskra(0xFFF08A), width: pixel)
            return
        }
        let sprite: SKSpriteNode
        if let existing = bombletSprite {
            sprite = existing
        } else {
            sprite = SKSpriteNode(texture: atlas.frames[0])
            sprite.name = "cluster-bomblet-flight"
            sprite.zPosition = 0.08
            sprite.anchorPoint = CGPoint(x: atlas.layout.anchorX, y: atlas.layout.anchorY)
            sprite.size = CGSize(width: atlas.layout.width * 1.35, height: atlas.layout.height * 1.35)
            addChild(sprite)
            bombletSprite = sprite
            let glow = SKSpriteNode(texture: SKTexture(imageNamed: "shot-flame-tip"), color: .iskra(0xFFF08A),
                                    size: CGSize(width: 10, height: 10))
            glow.colorBlendFactor = 1
            glow.blendMode = .add
            glow.zPosition = -0.01
            sprite.addChild(glow)
        }
        sprite.position = center
        sprite.texture = atlas.frames[animated ? Int(age * 24) % atlas.frames.count : 0]
    }

    private func drawGrenadeLob(from origin: CGPoint, to target: CGPoint, radius: CGFloat, floor: CGFloat,
                                pixel: CGFloat, heading: CGFloat, tint: UIColor, life: CGFloat, animated: Bool) {
        let lift = sin(life * .pi) * 34 * sqrt(max(0, 1 - floor * floor))
        let pathPoint = CGPoint(x: origin.x + (target.x - origin.x) * life,
                                y: origin.y + (target.y - origin.y) * life)
        let angle = heading + (animated ? (life - 0.5) * 0.92 : 0)
        let size = max(6.3, radius * 1.2 * pixel)
        func point(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: pathPoint.x + size * (cos(angle) * along - sin(angle) * side),
                    y: pathPoint.y + size * (sin(angle) * along + cos(angle) * side) * floor + lift)
        }
        let capsule = CGMutablePath()
        capsule.addLines(between: [point(-1, -0.37), point(-0.53, -0.66), point(0.59, -0.66), point(1, -0.34),
                                   point(1, 0.34), point(0.59, 0.66), point(-0.53, 0.66), point(-1, 0.37)])
        capsule.closeSubpath()
        paint(bed, ellipse(at: pathPoint, radius: size, floor: floor), fill: .black.withAlphaComponent(0.30))
        paint(body, capsule, fill: .iskra(0x463127), stroke: tint.withAlphaComponent(0.89), width: 1.1 * pixel)
        let collar = CGMutablePath()
        appendPolygon(collar, [point(-0.27, -0.64), point(0.27, -0.64), point(0.27, 0.64), point(-0.27, 0.64)])
        paint(face, collar, fill: tint)
        let glint = CGMutablePath()
        glint.move(to: point(-0.24, 0.40))
        glint.addLine(to: point(0.24, 0.40))
        paint(hot, glint, stroke: .iskra(0xFFF3D3), width: pixel)
        if animated {
            let streak = CGMutablePath()
            streak.move(to: point(-1.08, 0))
            streak.addLine(to: point(-1.93, 0))
            paint(far, streak, stroke: tint.withAlphaComponent(0.43), width: pixel)
        }
    }

    private func drawGrenadeTarget(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                                   life: CGFloat) {
        let marks = polygon(at: center, radius: 5 * pixel, floor: 0.86, sides: 4)
        let reach = min(20 * pixel, radius * 0.55)
        for index in 0..<4 {
            let angle = CGFloat(index) * .pi / 2
            marks.move(to: polar(center, reach, angle, max(0.7, floor)))
            marks.addLine(to: polar(center, max(0, reach - 5 * pixel), angle, max(0.7, floor)))
        }
        for index in 0..<20 {
            appendArc(marks, at: center, radius: radius, floor: floor, angle: CGFloat(index) * .pi / 10, span: 0.16)
        }
        paint(bed, marks, stroke: .iskra(0x231916).withAlphaComponent(0.89), width: 3.5 * pixel)
        paint(rim, marks, stroke: tint.withAlphaComponent(0.67 + 0.28 * life), width: 1.5 * pixel)
    }

    private func drawGrenadeBurst(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                                  life: CGFloat, animated: Bool) {
        let fade = max(0, 1 - life * 1.45)
        paint(rim, ellipse(at: center, radius: radius, floor: floor), stroke: tint.withAlphaComponent(0.90 * fade), width: 1.65 * pixel)
        let size = (animated ? 4.6 : 4) * pixel
        let path = CGMutablePath()
        for step in 0..<8 {
            let angle = CGFloat(step) * .pi / 4
            let point = polar(center, step.isMultiple(of: 2) ? size : size * (animated ? 0.35 : 0.84), angle, 0.85)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        paint(hot, path, fill: .iskra(0xFFF3D3).withAlphaComponent(max(0, 1 - life * 3)))
    }

    private func drawFocus(at center: CGPoint, radius: Double?, floor: CGFloat, pixel: CGFloat,
                           tint: UIColor, opacity: CGFloat) {
        guard let radius, radius > 0 else { return }
        let ring = ellipse(at: center, radius: CGFloat(radius), floor: floor)
        paint(near, ring, fill: tint.withAlphaComponent(0.10 * opacity), stroke: tint.withAlphaComponent(opacity), width: 1.65 * pixel)
    }

    private func drawLanceTarget(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, life: CGFloat) {
        let tint = UIColor.iskra(0xC9EFFB)
        let ring = ellipse(at: center, radius: radius, floor: floor)
        paint(bed, ring, fill: tint.withAlphaComponent(0.065), stroke: .iskra(0x12232D).withAlphaComponent(0.86), width: 3 * pixel)
        paint(rim, ring, stroke: tint.withAlphaComponent(0.42), width: 1.05 * pixel)
        let remaining = max(1, Int(ceil((1 - life) * 4)))
        let notches = CGMutablePath()
        for index in 0..<remaining {
            let heading = .pi / 2 - CGFloat(index) * .pi / 2
            notches.addLines(between: [polar(center, max(0, radius - 7 * pixel), heading, floor),
                                       polar(center, radius, heading, floor)])
        }
        paint(near, notches, stroke: tint.withAlphaComponent(0.95), width: 2 * pixel)
        paint(hot, polygon(at: center, radius: 3.2 * pixel, floor: 0.8, sides: 4),
              stroke: tint.withAlphaComponent(0.68), width: pixel)
    }

    private func drawGravity(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                             anchored: Bool, clock: CGFloat, fade: CGFloat) {
        let size = min(13, max(4.5, radius * 0.12))
        let core = CGPoint(x: center.x, y: center.y + (anchored ? size * 0.40 : size + 5))
        paint(bed, ellipse(at: center, radius: radius * 0.50, floor: floor), fill: .black.withAlphaComponent(0.56 * fade))
        if anchored {
            paint(rim, ellipse(at: center, radius: radius, floor: floor), fill: tint.withAlphaComponent(0.05 * fade),
                  stroke: tint.withAlphaComponent(0.55 * fade), width: 1.2 * pixel)
            let inward = ellipse(at: center, radius: radius * 0.49, floor: floor)
            for index in 0..<6 {
                let angle = CGFloat(index) * .pi / 3
                inward.move(to: polar(center, radius * 0.79, angle - 0.055, floor))
                inward.addLine(to: polar(center, radius * 0.68, angle, floor))
                inward.addLine(to: polar(center, radius * 0.79, angle + 0.055, floor))
            }
            paint(near, inward, stroke: tint.withAlphaComponent(0.59 * fade), width: pixel)
        } else {
            let dashed = CGMutablePath()
            for index in 0..<18 {
                appendArc(dashed, at: center, radius: radius, floor: floor,
                          angle: CGFloat(index) * .pi / 9 + clock * 0.18, span: 0.18)
            }
            paint(rim, dashed, stroke: tint.withAlphaComponent(0.28 * fade), width: pixel)
            let tails = CGMutablePath(), heads = CGMutablePath()
            for ring in 0..<3 {
                let offset = CGFloat(ring)
                let reach = radius * (0.34 + 0.22 * offset)
                for segment in 0..<(ring + 2) {
                    let angle = clock * (1.9 - offset * 0.45) + CGFloat(segment) * 2 * .pi / CGFloat(ring + 2) + offset
                    appendArc(tails, at: core, radius: reach, floor: floor * 0.64, angle: angle - 0.82, span: 0.82)
                    appendArc(heads, at: core, radius: reach, floor: floor * 0.64, angle: angle, span: 0.24)
                }
            }
            paint(far, tails, stroke: tint.withAlphaComponent(0.44 * fade), width: pixel)
            paint(near, heads, stroke: tint.withAlphaComponent(0.90 * fade), width: 1.3 * pixel)
        }
        drawCore(at: core, size: size, tint: tint.withAlphaComponent(fade), anchor: anchored, clock: clock)
        if !anchored {
            let glint = CGMutablePath()
            appendArc(glint, at: core, radius: size * 1.39, floor: 0.9, angle: clock * 2.2, span: 0.85)
            paint(hot, glint, stroke: .iskra(0xF5E9FF).withAlphaComponent(0.86 * fade), width: pixel)
        }
    }

    private func drawCore(at center: CGPoint, size: CGFloat, tint: UIColor, anchor: Bool, clock: CGFloat) {
        let shell = polygon(at: center, radius: size, floor: anchor ? 0.58 : 0.94, sides: 6, angle: anchor ? 0 : clock * 0.72)
        let facet = polygon(at: center, radius: size * 0.60, floor: 0.82, sides: 3, angle: anchor ? .pi / 2 : clock * 0.72)
        paint(body, shell, fill: .iskra(0x110F1B), stroke: tint, width: 1.1)
        paint(face, facet, fill: .iskra(0x322449), stroke: tint.withAlphaComponent(0.45), width: 0.75)
    }

    private func drawNaniteCloud(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                                 clock: CGFloat, animated: Bool) {
        // Only secondary death clouds and rust-saw impacts stay on the
        // ground. Each web cloud carries nine motes, not a second full swarm.
        let count = animated ? 9 : 6
        let distant = CGMutablePath(), close = CGMutablePath()
        for index in 0..<count {
            let orbit = CGFloat(index % 3)
            let step = CGFloat(index / 3)
            let axis = orbit * 2 * .pi / 3 + 0.4
            let angle = clock * (1.2 + orbit * 0.3) * (index % 3 == 1 ? -1 : 1) + step * 6 * .pi / CGFloat(count)
            let reach = radius * (0.61 + 0.24 * sin(step * 1.7 + orbit))
            let along = cos(angle) * reach
            let across = sin(angle) * reach
            let depth = along * sin(axis) + across * cos(axis)
            let position = CGPoint(x: center.x + along * cos(axis) - across * sin(axis),
                                   y: center.y + depth * floor + across * 0.25 + 4 * pixel)
            let size = min(radius * 0.08, (1.55 + CGFloat(index % 3) * 0.38) * pixel)
            let spin = clock * 4 + CGFloat(index) * 1.3
            let path = depth >= 0 ? distant : close
            path.move(to: polar(position, size * 1.35, spin, 0.8))
            path.addLine(to: polar(position, size, spin + 2 * .pi / 3, 0.8))
            path.addLine(to: polar(position, size, spin + 4 * .pi / 3, 0.8))
            path.closeSubpath()
        }
        paint(far, distant, fill: tint.withAlphaComponent(0.26), stroke: tint.withAlphaComponent(0.60), width: 0.8 * pixel)
        paint(near, close, fill: tint.withAlphaComponent(0.48), stroke: tint.withAlphaComponent(0.93), width: 0.9 * pixel)
    }

    private func drawMagnetField(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, heading: CGFloat,
                                 clock: CGFloat, life: CGFloat, steady: Bool, animated: Bool) {
        let fade = steady ? CGFloat(1) : 1 - life * 0.80
        let positive = CGMutablePath(), negative = CGMutablePath(), marks = CGMutablePath()
        for index in 0..<12 {
            let angle = heading + CGFloat(index) * .pi / 6 + clock * 0.25
            appendArc(index.isMultiple(of: 2) ? positive : negative, at: center, radius: radius,
                      floor: floor, angle: angle, span: 0.29)
        }
        let pull = animated && !steady ? 0.88 - life * 0.54 : 0.70
        for index in 0..<4 {
            let angle = heading + CGFloat(index) * .pi / 2
            marks.move(to: polar(center, radius * (pull + 0.06), angle - 0.06, floor))
            marks.addLine(to: polar(center, radius * pull, angle, floor))
            marks.addLine(to: polar(center, radius * (pull + 0.06), angle + 0.06, floor))
        }
        paint(rim, positive, stroke: .iskra(0xFF6578).withAlphaComponent(0.52 * fade), width: 1.25 * pixel)
        paint(far, negative, stroke: .iskra(0x65B4FF).withAlphaComponent(0.52 * fade), width: 1.25 * pixel)
        paint(near, marks, stroke: .iskra(0xDBE9FF).withAlphaComponent(0.59 * fade), width: pixel)
    }

    private func drawMagnetPull(from origin: CGPoint, to target: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat,
                                clock: CGFloat, life: CGFloat, animated: Bool) {
        let dx = target.x - origin.x, dy = target.y - origin.y
        let distance = hypot(dx, dy)
        let bend = min(24, distance * 0.30) * (0.86 + 0.14 * sin(clock * 6))
        let range = max(1, distance)
        let fade = 1 - life * 0.38
        let highlights = CGMutablePath()
        let grip = max(3.8 * pixel, radius * 0.84)
        for sign: CGFloat in [-1, 1] {
            let control = CGPoint(x: (origin.x + target.x) * 0.5 - dy / range * bend * sign,
                                  y: (origin.y + target.y) * 0.5 + dx / range * bend * sign)
            func point(_ amount: CGFloat) -> CGPoint {
                let rest = 1 - amount
                return CGPoint(x: origin.x * rest * rest + 2 * control.x * rest * amount + target.x * amount * amount,
                               y: origin.y * rest * rest + 2 * control.y * rest * amount + target.y * amount * amount)
            }
            let path = CGMutablePath()
            path.move(to: origin)
            for step in 1...8 { path.addLine(to: point(CGFloat(step) / 8)) }
            appendArc(path, at: target, radius: grip, floor: max(0.64, floor),
                      angle: clock * 4 * sign + (sign < 0 ? .pi : 0), span: 1.5)
            let color: UIColor = .iskra(sign < 0 ? 0xFF6578 : 0x65B4FF)
            paint(sign < 0 ? far : near, path, stroke: color.withAlphaComponent(0.78 * fade), width: 1.25 * pixel)
            if animated {
                for index in 0..<3 {
                    let mark = 0.9 - fraction(clock * 1.5 + CGFloat(index) / 3 + sign * 0.06) * 0.8
                    highlights.move(to: point(mark))
                    highlights.addLine(to: point(min(1, mark + 0.045)))
                }
            }
        }
        paint(hot, highlights, stroke: .iskra(0xEFF3FF).withAlphaComponent(0.90 * fade), width: pixel)
    }

    private func drawFire(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                          seed: CGFloat, clock: CGFloat, life: CGFloat) {
        let fade = min(1, (1 - life) * 3)
        paint(bed, ellipse(at: center, radius: radius, floor: floor), fill: tint.withAlphaComponent(0.09 * fade),
              stroke: tint.withAlphaComponent(0.44 * fade), width: pixel)
        let shadow = CGMutablePath(), lit = CGMutablePath(), core = CGMutablePath()
        let count = radius > 40 ? 6 : 4
        for index in 0..<count {
            let order = CGFloat(index)
            let phase = fraction(clock * 1.5 + order / CGFloat(count) + seed * 0.013)
            let spread = 0.80 + 0.40 * fraction(order * 0.618 + seed * 0.007)
            let height = radius * spread * (0.22 + 0.70 * sin(phase * .pi)) * 0.87
            let half = max(min(2.2 * pixel, radius * 0.20), height * 0.34)
            let x = center.x + cos(order * 2.4 + seed) * radius * 0.52
            let y = center.y + sin(order * 1.7 + seed) * radius * 0.52 * floor
            let tip = sin(clock * 7 + order * 1.9) * 0.35 * half
            func point(_ side: CGFloat, _ up: CGFloat) -> CGPoint {
                CGPoint(x: x + side * half + tip * up, y: y + height * up)
            }
            appendPolygon(lit, [point(0, -0.07), point(-0.88, 0), point(-1, 0.26), point(-0.53, 0.60), point(0, 1), point(0, 0.5)])
            appendPolygon(shadow, [point(0, -0.07), point(0, 0.5), point(0, 1), point(0.47, 0.62), point(0.95, 0.25), point(0.82, 0)])
            appendPolygon(core, [point(0, -0.04), point(-0.49, 0.09), point(-0.40, 0.31), point(0, 0.54), point(0.4, 0.29), point(0.44, 0.07)])
        }
        paint(body, shadow, fill: .iskra(0xC84222).withAlphaComponent(0.84 * fade))
        paint(face, lit, fill: .iskra(0xFFA442).withAlphaComponent(0.90 * fade))
        paint(hot, core, fill: .iskra(0xFFF1C4).withAlphaComponent(0.87 * fade))
    }

    private func drawMineBurst(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                               life: CGFloat, animated: Bool) {
        let fade = 1 - life
        let front = animated ? min(1, 0.20 + life * 2.8) : 1
        let reach = radius * front
        let seams = CGMutablePath(), edges = CGMutablePath(), chips = CGMutablePath()
        // Continue each support into a split in the floor. The three outer edges mark full reach.
        for angle in Self.mineLegAngles {
            let bend = polar(center, reach * 0.40, angle, floor)
            let lip = polar(center, reach * 0.51, angle + 0.20, floor)
            seams.move(to: center)
            seams.addLine(to: bend)
            seams.addLine(to: lip)
            seams.addLine(to: polar(center, reach * 0.93, angle, floor))
            appendPolygon(chips, [bend, lip, polar(center, reach * 0.68, angle - 0.11, floor)])
            appendArc(edges, at: center, radius: radius, floor: floor, angle: angle - 0.48, span: 0.96)
        }
        paint(bed, seams, stroke: .iskra(0x261C19).withAlphaComponent(fade), width: 4.2 * pixel)
        paint(rim, edges, stroke: tint.withAlphaComponent(0.75 * fade), width: 1.6 * pixel)
        paint(far, chips, fill: .iskra(0xC3803D).withAlphaComponent(0.78 * fade))
        paint(body, seams, stroke: tint.withAlphaComponent(fade), width: 2.1 * pixel)
        paint(hot, seams, stroke: .iskra(0xFFF9DA).withAlphaComponent(fade * fade), width: 0.9 * pixel)
    }

    private func drawMissileBurst(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                                  life: CGFloat, seed: Int, animated: Bool) {
        let fade = 1 - life
        paint(rim, ellipse(at: center, radius: radius, floor: floor),
              stroke: tint.withAlphaComponent(0.78 * fade), width: 1.4 * pixel)

        // Three faceted lobes share one path per material. Heat retreats from their top faces first.
        let shells = CGMutablePath(), faces = CGMutablePath(), cores = CGMutablePath()
        let rise = animated ? 1 - fade * fade : 0.52
        let scale = animated ? min(0.45 + life * 4, 1.10 - life * 0.66) : 0.72
        let highSide: CGFloat = seed.isMultiple(of: 2) ? 1 : -1
        for side: CGFloat in [-1, 0, 1] {
            let main = side == 0
            let lift = main ? 0.12 + rise * 0.32 : 0.04 + rise * 0.17
            let x = center.x + side * radius * (0.18 + rise * 0.29)
            let y = center.y + radius * (lift + highSide * side * 0.14 * floor)
            let size = radius * scale * (main ? 0.30 : side == highSide ? 0.16 : 0.21)
            let tilt = side * 0.42
            func point(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
                CGPoint(x: x + (dx + dy * tilt) * size, y: y + (dy - dx * tilt) * size)
            }
            let left = point(-1, 0.18), top = point(-0.25, 0.96), right = point(0.75, 0.65)
            appendPolygon(shells, [left, top, right, point(1, -0.22), point(0.22, -0.91), point(-0.71, -0.62)])
            appendPolygon(faces, [left, top, right, point(0.40, -0.06), point(-0.38, -0.37)])
            appendPolygon(cores, [point(-0.75, 0.19), point(-0.22, 0.72), point(0.48, 0.52), point(0.10, 0.12)])
        }
        paint(body, shells, fill: .iskra(0xC44321).withAlphaComponent(0.92 * fade),
              stroke: .iskra(0x55201D).withAlphaComponent(0.77 * fade), width: pixel)
        paint(face, faces, fill: .iskra(0xFFA43F).withAlphaComponent(fade))
        paint(hot, cores, fill: .iskra(0xFFF1B6).withAlphaComponent(max(0, 1 - life * 1.8)))
    }

    private func drawBurst(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                           life: CGFloat, seed: CGFloat, animated: Bool, collapse: Bool) {
        let expansion: CGFloat = animated ? 1 - (1 - life) * (1 - life) : 0.8
        let fade = (1 - life) * (1 - life)
        let outline = radius * (0.28 + expansion * 0.72)
        let coreSize = radius * (collapse ? 0.63 - 0.48 * expansion : 0.23 + 0.12 * expansion)
        let color: UIColor = collapse ? tint : .iskra(0xFFBA66)
        let lift = collapse ? 0 : radius * 0.13
        paint(bed, ellipse(at: center, radius: outline, floor: floor), fill: color.withAlphaComponent(0.07 * fade),
              stroke: tint.withAlphaComponent(0.74 * fade), width: 1.35 * pixel)
        let fragments = CGMutablePath(), smoke = CGMutablePath()
        for index in 0..<(animated ? 7 : 4) {
            let index = CGFloat(index)
            let angle = index * 2.399 + seed * 0.13
            let reach = outline * (0.55 + (index.truncatingRemainder(dividingBy: 3)) * 0.15)
            let air = animated ? sin(life * .pi) * radius * (0.12 + index * 0.018) : 0
            fragments.move(to: polar(center, reach, angle, floor, lift: air))
            fragments.addLine(to: polar(center, reach * 0.81, angle - 0.055, floor, lift: air * 0.86))
            fragments.addLine(to: polar(center, reach * 0.84, angle + 0.065, floor, lift: air * 0.76))
            fragments.closeSubpath()
            if !collapse {
                let offset = polar(center, reach * 0.52, angle, floor, lift: air * 0.72)
                smoke.addPath(polygon(at: offset, radius: coreSize * 0.58, floor: 0.74, sides: 6, angle: angle))
            }
        }
        paint(far, smoke, fill: .iskra(0x574A4A).withAlphaComponent(0.60 * (1 - life)))
        paint(body, polygon(at: center, radius: coreSize, floor: collapse ? floor : 0.86, sides: 6, lift: lift),
              fill: (collapse ? UIColor.iskra(0x181023) : .iskra(0xE26331)).withAlphaComponent(0.82 * fade),
              stroke: color.withAlphaComponent(0.82 * fade), width: 1.1 * pixel)
        paint(face, polygon(at: center, radius: coreSize * 0.57, floor: 0.83, sides: collapse ? 6 : 7, lift: lift * 1.4),
              fill: color.withAlphaComponent(fade))
        paint(hot, fragments, fill: (collapse ? UIColor.iskra(0xE5D4FF) : .iskra(0xFFF1CB)).withAlphaComponent(fade))
    }

    private func paint(_ node: SKShapeNode, _ path: CGPath, fill: UIColor = .clear, stroke: UIColor = .clear, width: CGFloat = 0) {
        node.path = path
        node.fillColor = fill
        node.strokeColor = stroke
        node.lineWidth = width
    }

    private func polar(_ center: CGPoint, _ radius: CGFloat, _ angle: CGFloat, _ floor: CGFloat, lift: CGFloat = 0) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius * floor + lift)
    }

    private func ellipse(at center: CGPoint, radius: CGFloat, floor: CGFloat) -> CGMutablePath {
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius * floor,
                                   width: radius * 2, height: radius * floor * 2))
        return path
    }

    private func appendArc(_ path: CGMutablePath, at center: CGPoint, radius: CGFloat, floor: CGFloat, angle: CGFloat, span: CGFloat) {
        let steps = max(2, Int(span * 9))
        path.move(to: polar(center, radius, angle, floor))
        for step in 1...steps {
            path.addLine(to: polar(center, radius, angle + CGFloat(step) * span / CGFloat(steps), floor))
        }
    }

    private func appendPolygon(_ path: CGMutablePath, _ points: [CGPoint]) {
        path.addLines(between: points)
        path.closeSubpath()
    }

    private func polygon(at center: CGPoint, radius: CGFloat, floor: CGFloat, sides: Int, angle: CGFloat = 0,
                         lift: CGFloat = 0) -> CGMutablePath {
        let path = CGMutablePath()
        appendPolygon(path, (0..<sides).map { polar(center, radius, angle + CGFloat($0) * 2 * .pi / CGFloat(sides), floor, lift: lift) })
        return path
    }

    private func fraction(_ value: CGFloat) -> CGFloat { value - floor(value) }
}
