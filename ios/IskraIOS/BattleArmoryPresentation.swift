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
        let tip: SKSpriteNode

        init(tipTexture: SKTexture) {
            tip = SKSpriteNode(texture: tipTexture, color: .white, size: .zero)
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

    // A continuous emitter produces a new packet every damage tick. Keep
    // the sprites and filled paths around, never the previous muzzle path.
    func releasePacket() {
        removeFromParent()
        birthOrigins.removeAll(keepingCapacity:true)
        previousEmission = nil
    }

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
            let speed = 0.90 + Self.random(seed, ordinal, salt: 73) * 0.14
            let drift = halfAngle * randomAngle * (ordinal.isMultiple(of: 3) ? 0.91 : 0.58) + CGFloat(angularVelocity * emittedAt)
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
            droplet.halo.alpha = opacity * (reduceMotion ? 0.14 : 0.21) * (1 - 0.88 * overlap) * haloOpacity
            droplet.tongue.texture = textures.tongue
            droplet.tongue.size = CGSize(width: size * 0.79, height: size * 2.67)
            droplet.tongue.zRotation = atan2(vy, vx) + .pi / 2
            droplet.tongue.alpha = opacity * (angularVelocity == 0 ? 0.57 : 0.89) * (1 - 0.75 * overlap) * (0.28 + 0.72 * tongueOpacity)
            droplet.tip.isHidden = reduceMotion || remaining <= 0.6
            if !droplet.tip.isHidden {
                droplet.tip.size = CGSize(width: size * 0.36, height: size * 0.36)
                droplet.tip.alpha = CGFloat((remaining - 0.6) * 1.1) * (1 - 0.84 * overlap)
            }
            index += 1
        }
        hideDroplets(after: index)
        // Novas sweep as separate tangential tongues. A straight emitter
        // also has a travelling hot spine, shared with the larger twin jet.
        let tail = age < emissionDuration ? start : (birthOrigins[last] ?? start)
        guard angularVelocity == 0,
              let plume = FlamePacket(first: birthOrigins[first] ?? start, last: tail,
                                      span: CGPoint(x:dx,y:dy), radius: min(17*sizeScale, 7*sizeScale+halfAngle*span*0.24),
                                      floor: verticalScale, age: age-emissionDelay,
                                      duration: emissionDuration-emissionDelay, lifetime: lifetime,
                                      seed: seed, quiet: reduceMotion) else { return }
        let layers = preparedJetLayers()
        let exposed = warnings.opacity(from: plume.tail, to: plume.nose, radius: 11*sizeScale)
        let alpha = plume.opacity * (0.32 + exposed * 0.68)
        layers[0].path = Self.polygon(plume.flame)
        layers[0].fillColor = UIColor.iskra(0xff4312).withAlphaComponent(alpha * 0.69)
        layers[1].path = Self.polygon(plume.tongue)
        layers[1].fillColor = UIColor.iskra(0xff9517).withAlphaComponent(alpha * 0.94)
        layers[2].path = Self.polygon(plume.heart)
        layers[2].fillColor = UIColor.iskra(0xffefaa).withAlphaComponent(alpha * 0.98)
    }

    private lazy var forgeGlow: SKSpriteNode = {
        let light = SKSpriteNode(texture: Self.warm.halo)
        light.name = "forge-radiance"
        light.blendMode = .add
        light.zPosition = -0.0001
        addChild(light)
        return light
    }()
    private lazy var forgeSparks: SKShapeNode = {
        let stars = SKShapeNode()
        stars.name = "forge-embers"
        stars.blendMode = .add
        stars.zPosition = 0.0004
        stars.lineCap = .round
        stars.lineWidth = 1.08
        stars.strokeColor = UIColor.iskra(0xffbf60)
        addChild(stars)
        return stars
    }()

    /// One slot owns three persistent ribbons. The droplets and repeated
    /// damage pulses never allocate a separate stream per tick. The last
    /// measured aperture stays in world space while the hot gas clears.
    private var lastMouth: CGPoint?
    private var flow = FlameCurrent()
    private var lightTick = Int.min
    private lazy var throatLight: SKSpriteNode = {
        let lamp = SKSpriteNode(texture: DetonationArt.bloom)
        lamp.name = "burner-throat"
        lamp.zPosition = 0.00035
        lamp.blendMode = .add
        lamp.color = .iskra(0xffc767)
        lamp.colorBlendFactor = 1
        addChild(lamp)
        return lamp
    }()

    func stopFlow() {
        isHidden = true
        flow.clear()
        lightTick = Int.min
    }

    /// The small burner and the twin's heavy nozzle share the pressure
    /// profile. Only one ribbon is drawn per seat, direction and fan lane.
    func renderFlow(from origin:CGPoint, vector:CGPoint, radius:CGFloat, floor:CGFloat,
                    time:Double, ignition:Double, shutoff:Double, seed:Int, quiet:Bool,
                    warnings:GroundWarningCoverage, fixedRange:Double? = nil,
                    light:((CGPoint,CGPoint,Double) -> Void)? = nil) {
        guard let flame = flow.sample(from:origin,vector:vector,radius:radius,floor:floor,
                                     time:time,ignition:ignition,shutoff:shutoff,seed:seed,quiet:quiet,fixedRange:fixedRange) else {
            isHidden = true
            return
        }
        let visible = warnings.opacity(from:flame.root,to:flame.lip,radius:flame.width*1.12)
        isHidden = false
        let paths = preparedJetLayers()
        let outside = CGMutablePath()
        outside.addLines(between:flame.rind)
        outside.closeSubpath()
        for fin in flame.tongues {
            outside.move(to:fin.a)
            outside.addLine(to:fin.b)
            outside.addLine(to:fin.c)
            outside.closeSubpath()
        }
        paths[0].path = outside
        paths[1].path = Self.polygon(flame.body)
        paths[2].path = Self.polygon(flame.light)
        let heat = flame.energy
        paths[1].blendMode = .add
        paths[2].blendMode = .add
        paths[0].fillColor = UIColor.iskra(0xff4b14).withAlphaComponent(heat*(0.13+0.48*visible))
        paths[1].fillColor = UIColor.iskra(0xfc7514).withAlphaComponent(heat*(0.20+0.55*visible))
        paths[2].fillColor = UIColor.iskra(0xfff8d3).withAlphaComponent(heat*(0.39+0.47*visible))

        let plume = forgeGlow
        let span = hypot(flame.lip.x-flame.root.x,flame.lip.y-flame.root.y)
        let width = flame.width
        plume.position = flame.heart
        plume.zRotation = atan2(flame.lip.y-flame.root.y,flame.lip.x-flame.root.x)
        plume.size = CGSize(width:min(span*1.58,width*11.2),height:width*6.6)
        plume.alpha = heat*visible*(quiet ? 0.25:0.49)
        throatLight.position = flame.throat
        throatLight.size = CGSize(width:width*3.1,height:width*2.7)
        throatLight.alpha = (time<=shutoff ? 0.54:0.18)*heat*visible
        forgeSparks.isHidden = flame.cinders.isEmpty
        if !flame.cinders.isEmpty {
            let streaks = CGMutablePath()
            for fragment in flame.cinders {
                streaks.move(to:fragment.a)
                streaks.addLine(to:fragment.b)
                streaks.addLine(to:fragment.c)
                streaks.closeSubpath()
            }
            forgeSparks.lineWidth = 0
            forgeSparks.fillColor = UIColor.iskra(0xffb55e)
            forgeSparks.path = streaks
            forgeSparks.alpha = heat*(0.31+visible*0.66)
        }
        let tick = Int(time*(quiet ? 3:12))
        if time <= shutoff, let light, tick != lightTick {
            lightTick = tick
            light(flame.heart,flame.lip,time)
        }
    }


    func renderSolar(origin: CGPoint, heading: Double, spin: Double, length: CGFloat,
                     scale: CGFloat, floor: CGFloat, time: Double,
                     burning: Double, stopped: Double, port: Int, quiet: Bool,
                     warnings: GroundWarningCoverage) {
        if stopped <= 0 || lastMouth == nil { lastMouth = origin }
        let mouth = lastMouth ?? origin
        guard let jet = SolarPlume(from: mouth, heading: heading, spin: spin, length: length,
                                   floor: floor, width: 14.3*scale, time: time, burning: burning,
                                   stopped: stopped, phase: port, quiet: quiet) else {
            isHidden = true
            return
        }
        isHidden = false
        let exposure = warnings.opacity(from:jet.root,to:jet.tip,radius:12*scale)
        let heat = jet.intensity
        let layers = preparedJetLayers()
        let direction = atan2(jet.tip.y-jet.root.y,jet.tip.x-jet.root.x)
        forgeGlow.position = jet.glow
        forgeGlow.zRotation = direction
        forgeGlow.size = CGSize(width:1.55*hypot(jet.tip.x-jet.root.x,jet.tip.y-jet.root.y),
                                height:73*scale)
        forgeGlow.alpha = heat * exposure * (quiet ? 0.18:0.39)
        layers[0].path = Self.polygon(jet.sheath)
        layers[0].fillColor = UIColor.iskra(0xff4312).withAlphaComponent(heat*exposure*0.68)
        layers[1].path = Self.polygon(jet.stream)
        layers[1].fillColor = UIColor.iskra(0xff931c).withAlphaComponent(heat*(0.29+0.65*exposure))
        layers[2].path = Self.polygon(jet.core)
        layers[2].fillColor = UIColor.iskra(0xfff8cf).withAlphaComponent(heat*(0.49+0.51*exposure))
        forgeSparks.isHidden = jet.embers.isEmpty
        if !jet.embers.isEmpty {
            let streaks = CGMutablePath()
            for ember in jet.embers {
                streaks.move(to:ember.tail)
                streaks.addLine(to:ember.head)
            }
            forgeSparks.path = streaks
            forgeSparks.alpha = 0.96 * heat * exposure
        }
    }

    func renderForgeJet(from start: CGPoint, to end: CGPoint, ground: CGPoint, radius: CGFloat, time: Double,
                        reduceMotion: Bool, groundScale: CGFloat, heading: Double, slot: MountSlot,
                        warnings: GroundWarningCoverage) {
        let layers = preparedJetLayers()
        let jet = ForgePlume(from: start, to: end, radius: radius, heading: heading, floor: groundScale,
                             time: time, slot: slot, quiet: reduceMotion, groundOrigin: ground)
        // Keep the white spine visible and suppress the broad wash first
        // whenever an enemy warning crosses the burn corridor.
        let exposure = warnings.opacity(from: start, to: end, radius: radius)
        forgeGlow.position = jet.center
        forgeGlow.zRotation = jet.direction
        forgeGlow.size = CGSize(width: jet.length * 1.19, height: radius * 5.4)
        forgeGlow.alpha = (reduceMotion ? 0.14 : 0.27) * exposure
        layers[0].path = Self.polygon(jet.sheath)
        layers[0].fillColor = UIColor.iskra(0xf64916).withAlphaComponent(0.52 * exposure)
        layers[1].path = Self.polygon(jet.stream)
        layers[1].fillColor = UIColor.iskra(0xff931e).withAlphaComponent(0.32 + 0.58 * exposure)
        layers[2].path = Self.polygon(jet.core)
        layers[2].fillColor = UIColor.iskra(0xfff4be).withAlphaComponent(0.48 + 0.46 * exposure)
        forgeSparks.isHidden = jet.embers.isEmpty
        if !jet.embers.isEmpty {
            let streaks = CGMutablePath()
            for ember in jet.embers {
                streaks.move(to: ember.tail)
                streaks.addLine(to: ember.head)
            }
            forgeSparks.path = streaks
            forgeSparks.alpha = 0.88 * exposure
        }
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
        let droplet = Droplet(tipTexture: Self.hotTip)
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
        let sawSlots: Set<MountSlot>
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
        let arcLight: SKSpriteNode?
        let arcTip: SKShapeNode?
        let muzzleLight: SKSpriteNode?
        let railPort: CGPoint?
        let railExit: CGPoint?

        init(weaponAccent: Bool, cryoBeam: Bool, electric: Bool, luminous: Bool, railPort:CGPoint?, railExit:CGPoint?) {
            self.railPort=railPort
            self.railExit=railExit
            muzzleLight = luminous ? SKSpriteNode(texture:DetonationArt.bloom) : nil
            if let muzzleLight {
                muzzleLight.blendMode = .add
                muzzleLight.colorBlendFactor = 1
                muzzleLight.zPosition = -0.003
                muzzleLight.name = "muzzle-incandescence"
                core.addChild(muzzleLight)
            }
            arcLight = electric ? SKSpriteNode(texture:DetonationArt.bloom) : nil
            arcTip = electric ? SKShapeNode() : nil
            if let arcLight,let arcTip {
                arcLight.blendMode = .add
                arcLight.colorBlendFactor = 1
                arcLight.color = .iskra(0x698AFF)
                arcLight.zPosition = -0.003
                arcTip.blendMode = .add
                arcTip.zPosition = 0.004
                arcTip.lineWidth = 0
                core.addChild(arcLight)
                core.addChild(arcTip)
            }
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
        var slot: MountSlot? = nil
    }

    private struct FlameInstance {
        let art: FlameStreamArt
        let muzzle: CGPoint
        let openedAt: Double
        var reusable = false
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
        var groundCue: GroundCue? = nil
        var cryoBeam = false
        var frostContact: CGPoint?
        var railExit: CGPoint?
        var linkedBeam: Int?
        var linkedTarget: CGPoint?
        var flame: FlameSample? = nil
        var weapon: WeaponID? = nil
        var evolution: EvolutionID? = nil
        var fieldArt: HeroFieldArt.Cue? = nil
        var auxiliaryBeam = false
        var protection: ChassisMechanic?

        var floorMark: Bool {
            // The robot occludes traces from the far pad as it turns or dashes.
            groundCue != nil || (protection != nil && kind == .blast) || weapon == .shock || weapon == .magnet || kind == .warning || kind == .zone || kind == .guidance || kind == .swing
        }
        var thunderclap: Bool { evolution == .stormdome && kind == .blast }

        var weaponAccent: Bool {
            switch (weapon, kind) {
            case (.rail, .warning), (.rail, .beam), (.rail, .impact), (.arc, .arc), (.volt, .arc),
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
    // BattleEffects composites impacts with the corresponding enemy breaks.
    // Forward only the events that passed the ordinary visual budget.
    private(set) var contactEvents: [WeaponEffectState] = []
    private var fieldInstances: [Int: HeroFieldArt] = [:]
    // A rocket barrage can open and close a dozen fields within a second.
    // Reuse the same style to preserve its layout without stale child nodes.
    private var spareFields: [HeroFieldArt.Style:[HeroFieldArt]] = [:]
    private var spareCount = 0
    private let swarmLayer = SKNode()
    private var swarmParticles: [SKSpriteNode] = []
    private var swarmTextures: [String: SKTexture] = [:]
    private var swarmLayout: [NaniteSwarm] = []
    private var swarmCount = 0
    private var flameInstances: [Int: FlameInstance] = [:]
    private var solarRays: [Int: FlameStreamArt] = [:]
    private var burners: [Int: FlameStreamArt] = [:]
    private var freePackets: [FlameStreamArt] = []
    private lazy var flameAtmosphere: FlameAtmosphereArt = {
        let art = FlameAtmosphereArt()
        groundCueLayer.addChild(art)
        return art
    }()
    let groundCueLayer = SKNode()
    let magnetic = MagneticCaptureArt()
    private var siegeGuides: [MountSlot: SKShapeNode] = [:]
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
    private lazy var armFitSockets = Self.loadMetrics("ArmFitSockets")
    private lazy var editionSockets = Self.loadMetrics("WeaponEditionSockets")
    private lazy var editionMuzzles = Self.loadMetrics("WeaponEditionMuzzles")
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
        groundCueLayer.addChild(magnetic)
    }

    required init?(coder: NSCoder) { nil }

    private struct EscortOutlet:Hashable {
        let slot:MountSlot
        let index:Int
    }
    private var escortOutlets=[EscortOutlet:CGPoint]()

    func beginEscortFrame() { escortOutlets.removeAll(keepingCapacity:true) }

    func useEscortOutlet(_ point:CGPoint,at slot:MountSlot,port:Int) {
        escortOutlets[EscortOutlet(slot:slot,index:port)]=point
    }

    func emitter(at slot: MountSlot, port: WeaponMountPort? = nil) -> CGPoint? {
        if case .escort(let index)=port {
            return escortOutlets[EscortOutlet(slot:slot,index:index)]
        }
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
        liveSockets = LiveSockets(points: points, sawSlots: Set(loadout.weapons.compactMap { $0.weapon == .saw ? $0.slot : nil }), modelScale: modelScale)
        return true
    }

    func sawDock(at slot: MountSlot) -> (center: CGPoint, scale: CGFloat)? {
        if let liveSockets {
            guard liveSockets.sawSlots.contains(slot), let center = liveSockets.points[slot.rawValue] else { return nil }
            return (center, liveSockets.modelScale)
        }
        guard let scale = fittings[slot]?.sawScale, let center = emitters[slot] else { return nil }
        return (center, scale)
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
                       signals: [WeaponMountSignal] = [],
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
                                                    time: time, reduceMotion: reduceMotion) }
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

    private func rocketSaddleKey(_ weapon: EquippedWeapon, heading: Int) -> String? {
        guard weapon.weapon == .missiles, let variant = weapon.variant else { return nil }
        let rack = weapon.evolution == .skyguard ? "skyguard" : "missiles"
        let key = "mechanism-saddle-\(robot.rawValue)-\(variant)-\(rack)-\(weapon.slot.rawValue)-\(heading)"
        return Self.saddleFrames[key] == nil ? nil : key
    }

    private func muzzlePoint(_ key: String) -> CGPoint? {
        point(editionMuzzles, key) ?? point(mechanismMuzzles, key)
    }

    private func mechanismPose(stem: String, equipment: EquippedWeapon?, signals: [WeaponMountSignal],
                               time: Double, reduceMotion: Bool) -> String? {
        if equipment?.weapon == .missiles, Self.mechanismFrames[stem + "-rack-base"] != nil { return stem + "-rack-base" }
        let action: String?
        if let signal = signals.last(where: { $0.progress(at: time) < 1 }) {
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
    func renderNanites(_ swarms: [NaniteSwarm], at ground: CGPoint, lift: CGFloat, depth: CGFloat,
                       time: Double, reduceMotion: Bool, warnings: GroundWarningCoverage) {
        guard !swarms.isEmpty else {
            if swarmLayer.parent != nil { swarmLayer.isHidden = true }
            return
        }
        if swarmLayer.parent == nil { addChild(swarmLayer) }
        swarmLayer.isHidden = false
        swarmLayer.position = CGPoint(x: ground.x, y: ground.y + lift)
        swarmLayer.zPosition = depth - zPosition
        let radius = swarms.reduce(0.0) { max($0, $1.radius) }
        swarmLayer.alpha = warnings.opacity(at: ground, radius: CGFloat(radius))
        let count = swarms.reduce(0) { $0 + $1.count(reduceMotion: reduceMotion) }
        let configure = swarmLayout != swarms || swarmCount != count
        if configure {
            while swarmParticles.count < count {
                let sprite = SKSpriteNode()
                sprite.name = "mounted-nanite"
                swarmLayer.addChild(sprite)
                swarmParticles.append(sprite)
            }
            for sprite in swarmParticles.dropFirst(count) { sprite.isHidden = true }
            swarmLayout = swarms
            swarmCount = count
        }
        var cursor = 0
        for swarm in swarms {
            var texture: SKTexture?
            if configure {
                let hex = swarm.evolution?.definition.colorHex ?? WeaponID.nanites.definition.colorHex
                if swarmTextures[hex] == nil { swarmTextures[hex] = Self.naniteTexture(tint: .iskraHex(hex) ?? .iskraCyan) }
                texture = swarmTextures[hex]
            }
            for index in 0..<swarm.count(reduceMotion: reduceMotion) {
                let particle = swarm.particle(index, at: time, groundScale: Double(groundScale), reduceMotion: reduceMotion)
                let sprite = swarmParticles[cursor]
                if configure {
                    sprite.texture = texture
                    sprite.isHidden = false
                    sprite.anchorPoint = CGPoint(x:0.72,y:0.5)
                }
                let x=CGFloat(particle.offset.x),y=CGFloat(particle.offset.y)
                // Never silhouette a flying particle across the pilot's face.
                // Keep its projection and occlusion continuous through a dash.
                let distance=hypot(x,(y-23)*0.78)
                let reveal=min(1,max(0,(distance-19)/15))
                let exposure=0.76 + 0.24*CGFloat(particle.facingDepth)
                let density:CGFloat = swarm.paired ? 0.86 : 1
                let diameter=CGFloat(particle.size)*(swarm.paired ? 3.34 : 3.85)
                sprite.alpha=density*exposure*(0.14+reveal*0.86)
                sprite.size=CGSize(width:diameter*(0.5+0.5*CGFloat(particle.foreshortening)),height:diameter*0.50)
                sprite.position = CGPoint(x:x,y:y)
                sprite.zRotation = CGFloat(particle.spin)
                sprite.zPosition = particle.front && distance>21 ? 0.02 : -0.02
                cursor += 1
            }
        }
    }

    /// One tiny depth-coded dart and integrated wake. The nose and the
    /// white ridge point along the projected orbital tangent, even in reverse.
    private static func naniteTexture(tint: UIColor) -> SKTexture {
        let options=UIGraphicsImageRendererFormat()
        options.scale=1
        options.opaque=false
        let image=UIGraphicsImageRenderer(size:CGSize(width:96,height:48),format:options).image { context in
            let c=context.cgContext
            func plate(_ pts:[(CGFloat,CGFloat)],_ ink:UIColor) {
                c.setFillColor(ink.cgColor)
                c.move(to:CGPoint(x:pts[0].0,y:pts[0].1))
                for (x,y) in pts.dropFirst() { c.addLine(to:CGPoint(x:x,y:y)) }
                c.closePath()
                c.drawPath(using:.fill)
            }
            plate([(0,24),(57,18),(65,24),(57,30)],tint.withAlphaComponent(0.21))
            plate([(19,24),(61,20),(64,24),(61,28)],tint.withAlphaComponent(0.49))
            plate([(52,4),(94,24),(52,44),(58,24)],tint)
            plate([(55,11),(86,24),(55,37),(62,24)],.iskra(0x102F3A))
            plate([(58,12),(90,24),(63,24)],tint.withAlphaComponent(0.79))
            plate([(66,19),(94,24),(66,28),(57,24)],.white)
            plate([(53,19),(61,24),(53,30),(45,24)],tint)
        }
        let tex=SKTexture(image:image)
        tex.filteringMode = .linear
        return tex
    }

    /// Keep target coordinates and impact radii tied to simulation. Project only the working emitter.
    func renderEffects(_ effects: [WeaponEffectState], chassis: [ChassisEffectState], editions: [CampaignEditionEvent],
                       prototype: [PrototypeOverdriveVisual] = [],
                       time: Double, reducedMotion: Bool, zoom: CGFloat, siegeAims: [SiegeAimCue] = [],
                       warnings: GroundWarningCoverage = GroundWarningCoverage(),
                       heroDepth: CGFloat = 12, protectedFlameArea: CGRect? = nil,
                       chassisEmitter: (String) -> CGPoint?) {
        for (slot, guide) in siegeGuides where !siegeAims.contains(where: { $0.slot == slot }) {
            guide.isHidden = true
        }
        for aim in siegeAims { renderSiegeGuide(aim, zoom: zoom, warnings: warnings) }
        magnetic.render(at: time, floor: groundScale, pixel: zoom, quiet: reducedMotion,
                        warnings: warnings) { emitter(at: $0) }
        renderSolarRays(effects, time:time, quiet:reducedMotion, heroDepth:heroDepth, warnings:warnings)
        let visibleShots = WeaponVisualBudget.active(effects, at: time)
        renderBurners(visibleShots, time:time, quiet:reducedMotion, depth:heroDepth, warnings:warnings)
        var forgeJetHeads: [MountSlot: Int] = [:]
        for effect in visibleShots where effect.evolution == .forgejet && effect.kind == .beam && !effect.isThermalVent {
            forgeJetHeads[effect.slot] = effect.id
        }
        var cryoTicks: [MountSlot: Double] = [:]
        for effect in visibleShots.reversed() where effect.weapon == .cryo && effect.kind == .beam {
            if cryoTicks[effect.slot] == nil { cryoTicks[effect.slot] = effect.time }
        }
        contactEvents.removeAll(keepingCapacity: true)
        let weaponPoses = visibleShots.compactMap { effect -> EffectPose? in
            // Capture and throw use the live hull for their endpoints. Pulse
            // origins can be a third of a second behind a moving target.
            if effect.weapon == .magnet && (effect.kind == .arc || effect.kind == .beam ||
                (effect.evolution == .magstorm && effect.kind == .zone)) { return nil }
            if case .nova = effect.mountPort, effect.kind == .beam { return nil }
            if case .flame = effect.mountPort, effect.flameEmission != nil, effect.kind == .beam { return nil }
            if ImpactFrame.Shape(contact: effect) != nil {
                contactEvents.append(effect)
                return nil
            }
            if effect.evolution == .siegeSlug && effect.kind == .warning { return nil }
            let age = time - effect.time
            if effect.evolution == .forgejet && effect.kind == .beam && !effect.isThermalVent
                && forgeJetHeads[effect.slot] != effect.id { return nil }
            let cryoBeam = effect.weapon == .cryo && effect.kind == .beam
            if cryoBeam && cryoTicks[effect.slot] != effect.time { return nil }
            let tint: UIColor
            let isJet = effect.evolution == .forgejet && effect.kind == .beam && !effect.isThermalVent
            // The reverse plume has its own marked lip above the cuff.
            // Additional forward tongues all leave the same physical bell.
            let seated: Bool
            if effect.evolution == .stormdome && effect.kind == .blast { seated = true }
            else if case .flame = effect.mountPort { seated = true }
            else if case .escort = effect.mountPort { seated = effect.kind == .beam || effect.kind == .shot }
            else if case .cryoAux = effect.mountPort { seated = true }
            else { seated = effect.usesMountedOrigin }
            let charging = (effect.weapon == .cannon || effect.weapon == .rail) && effect.kind == .warning
            let source = seated && (isJet || cryoBeam || charging || age < 0.20)
                ? emitter(at: effect.slot, port: effect.mountPort) : nil
            if effect.kind == .guidance {
                tint = .iskra(0x8CEBD9)
            } else {
                let color = effect.link?.colorHex ?? effect.evolution?.definition.colorHex ?? effect.weapon.definition.colorHex
                tint = UIColor.iskraHex(color) ?? .iskraCyan
            }
            var location = project(effect.position)
            location.y += CGFloat(effect.altitude)
            var target = project(effect.target)
            target.y += CGFloat(effect.targetAltitude)
            // The jet is continuous through its 150 ms damage ticks. Reuse
            // the same four layers instead of creating nodes on every tick.
            let key: Int
            if isJet || cryoBeam {
                let slot = MountSlot.allCases.firstIndex(of: effect.slot) ?? 0
                let seat = (cryoBeam ? 32 + slot * 2 + (effect.usesMountedOrigin ? 0 : 1) : slot)
                key = Int.min + seat
            } else { key = effect.id }
            var pose = EffectPose(id: key, kind: effect.kind, location: location,
                                  target: target, emitter: source, tint: tint, radius: effect.radius,
                                  heading: effect.heading, age: CGFloat(age / effect.duration),
                                  visor: false, cryoBeam: cryoBeam)
            if effect.weapon == .flamer && effect.kind == .beam {
                pose.flame = FlameSample(age: age, emission: effect.flameEmission,
                                         thermalVentHalfAngle: effect.isThermalVent ? 0.50 : nil,
                                         illuminatesFloor: effect.usesMountedOrigin && effect.evolution != .supernova,
                                         slot: effect.slot)
            }
            pose.weapon = effect.weapon
            pose.evolution = effect.evolution
            if let style = HeroFieldArt.Style.style(for: effect.weapon, evolution: effect.evolution,
                                                    kind: effect.kind, link: effect.link) {
                pose.fieldArt = HeroFieldArt.Cue(style: style, age: age, duration: effect.duration,
                                               armingDuration: effect.armingDuration, focusRadius: effect.focusRadius,
                                               evolution: effect.evolution, crowded: visibleShots.count >= 22 || effect.secondaryBurst,
                                               secondary: effect.secondaryBurst)
            }
            pose.auxiliaryBeam = cryoBeam && !effect.usesMountedOrigin
            if effect.weapon == .rail, effect.kind == .impact, !reducedMotion,
               let beam = effects.first(where: { $0.kind == .beam && $0.weapon == .rail &&
                    $0.slot == effect.slot && $0.time == effect.time }) {
                pose.linkedBeam = beam.id
                pose.linkedTarget = project(beam.target)
            }
            if effect.weapon == .rail, effect.kind == .beam {
                // Capture an exit wound once, before the victim moves or
                // disappears. Strike particles and exposure share the point.
                if let cached = effectNodes[effect.id] {
                    pose.railExit=cached.railExit
                } else {
                    let last = effects.lazy.filter { hit in
                        hit.weapon == .rail && hit.kind == .impact && hit.slot == effect.slot &&
                            hit.time == effect.time && hit.usesMountedOrigin == false
                    }.max { lhs,rhs in
                        hypot(lhs.position.x-effect.position.x,lhs.position.y-effect.position.y) <
                            hypot(rhs.position.x-effect.position.x,rhs.position.y-effect.position.y)
                    }
                    if let last {
                        var strike=project(last.position)
                        strike.y += CGFloat(last.altitude)
                        pose.railExit=strike
                    }
                }
            }
            if let point=effect.frostContact { pose.frostContact = project(point) }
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
            if effect.mechanic == .bastion || effect.mechanic == .phoenix {
                pose.protection = effect.mechanic
            }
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
                default:
                    return warnings.opacity(at: effect.location, radius: effect.radius)
                }
            }
            if let cue = effect.fieldArt {
                renderFieldArt(cue, effect: effect, time: time, zoom: zoom, reduceMotion: reducedMotion, opacity: fieldOpacity())
                continue
            }
            if let flame = effect.flame {
                renderFlame(flame, effect: effect, time: time, reduceMotion: reducedMotion, heroDepth: heroDepth,
                            protectedArea: protectedFlameArea, warnings: warnings)
                continue
            }
            let cannonSight = effect.weapon == .cannon && effect.kind == .warning && effect.location != effect.target
            let shines = effect.kind == .shot &&
                (effect.weapon == .blaster || effect.weapon == .beltgun || effect.weapon == .cannon || effect.weapon == .volt || effect.weapon == .drones)
            let nodes = effectNodes[effect.id] ?? EffectNodes(weaponAccent:effect.weaponAccent, cryoBeam:effect.cryoBeam,
                                                           electric:effect.cryoBeam || effect.thunderclap || (effect.weapon == .drones && effect.kind == .beam) || (effect.kind == .arc && (effect.weapon == .arc || effect.weapon == .volt)),
                                                           luminous:shines || cannonSight || effect.cryoBeam || effect.weapon == .rail ||
                                                               (effect.weapon == .shock && (effect.kind == .zone || effect.evolution == .faultline && effect.kind != .impact)),
                                                           railPort:effect.weapon == .rail && effect.kind == .beam ? effect.emitter ?? effect.location : nil,
                                                           railExit:effect.railExit)
            if effectNodes[effect.id] == nil {
                let outerLayer: SKNode = effect.floorMark || effect.cryoBeam || effect.thunderclap ? groundCueLayer : self
                let railCharge = effect.weapon == .rail && effect.kind == .warning && effect.location != effect.target
                let coreLayer: SKNode = effect.floorMark && !railCharge && !cannonSight ? groundCueLayer : self
                outerLayer.addChild(nodes.outer)
                coreLayer.addChild(nodes.core)
                effectNodes[effect.id] = nodes
            }
            if let system=effect.protection, effect.kind == .shield || effect.kind == .blast {
                renderAbsorption(effect,in:nodes,thermal:system == .phoenix,heroDepth:heroDepth,
                                 zoom:zoom,quiet:reducedMotion,warnings:warnings)
                continue
            }
            if cannonSight {
                renderCannonCharge(effect, nodes:nodes, zoom:zoom, quiet:reducedMotion,
                                   heroDepth:heroDepth, warnings:warnings)
                continue
            }
            if let cue = effect.groundCue {
                renderGroundCue(cue, effect: effect, in: nodes, cameraScale: zoom, reduceMotion: reducedMotion,
                                warnings: warnings)
                continue
            }
            if effect.cryoBeam {
                renderCryoBeam(effect, in: nodes, cameraScale: zoom, time: time, reduceMotion: reducedMotion,
                               footprintOpacity: fieldOpacity(), heroDepth: heroDepth)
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
                renderRail(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion, heroDepth:heroDepth,
                           crowded:visibleShots.count >= 22,warnings:warnings)
                continue
            case (.drones,.beam):
                renderHaloRay(effect,nodes:nodes,zoom:zoom,quiet:reducedMotion,depth:heroDepth,opacity:fieldOpacity())
                continue
            case (.arc, .arc), (.volt, .arc):
                let exposure = warnings.opacity(from: start, to: end, radius: effect.radius)
                renderArcShot(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion,
                              crowded: visibleShots.count >= 22, exposure: exposure, heroDepth:heroDepth)
                continue
            case (.nanites, .beam), (.nanites, .impact):
                guard effect.evolution == .repairSwarm else { break }
                renderRepairTransfer(effect, in: nodes, zoom: zoom)
                continue
            case (.arc, .blast) where effect.thunderclap:
                renderThunderclap(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion,
                                  opacity: fieldOpacity(),heroDepth:heroDepth)
                continue
            case (.shock, .zone), (.shock, .warning), (.shock, .swing), (.shock, .impact), (.magnet, .impact):
                renderShock(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion, opacity: fieldOpacity())
                continue
            case (.deflector, .shield):
                renderDeflection(effect, in: nodes, zoom: zoom, reduceMotion: reducedMotion)
                continue
            default:
                break
            }
            if renderMuzzle(effect, in: nodes, reduceMotion: reducedMotion, heroDepth: heroDepth) { continue }
            switch effect.kind {
            case .shot:
                path = muzzleStar(at: start, heading: effect.heading, reach: reducedMotion ? 6 : 11)
                accentWidth = 1.5
                sharpCenter = true
            case .expirySpark:
                renderExpirySpark(effect, in: nodes, reduceMotion: reducedMotion)
                continue
            case .triangleLaunch, .triangleCut, .triangleLatch:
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
            let staysBehind = field || effect.kind == .shield || effect.kind == .arc || effect.kind == .beam
            nodes.outer.zPosition = effect.floorMark ? 0 : staysBehind ? heroDepth-0.048 : 37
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
            if let art=fieldInstances.removeValue(forKey:id) {
                art.removeFromParent()
                if let key=art.presenting, spareCount < 32, (spareFields[key]?.count ?? 0)<6 {
                    spareFields[key,default:[]].append(art)
                    spareCount+=1
                }
            }
        }
        for id in flameInstances.keys where !alive.contains(id) {
            guard let packet = flameInstances.removeValue(forKey:id) else { continue }
            packet.art.releasePacket()
            if packet.reusable && freePackets.count < 24 { freePackets.append(packet.art) }
        }
        flameAtmosphere.render(at: time, groundScale: groundScale, reduceMotion: reducedMotion,
                               protectedArea: protectedFlameArea, warnings: warnings)
    }

    /// A sparse range scale on the floor, physically separate from the
    /// light that grows inside the elevated barrel. It never spans the
    /// player's torso and does not resemble a hostile solid lane.
    private func rangeScale(from origin: CGPoint, to target: CGPoint,
                            lock: CGFloat, pixel: CGFloat, long: Bool) -> CGPath {
        let axis = BeamAxis(origin,target)
        let path = CGMutablePath()
        let start = min(axis.length*0.18,13*pixel)
        let span = max(0,axis.length-start)
        let step = max(12*pixel,span/18)
        let count = max(1,min(19,Int(span/step)+1))
        let portion: CGFloat = long ? 0.66 : 0.48
        for index in 0..<count {
            let from = start + step*CGFloat(index)
            let to = min(axis.length,from+step*(portion+lock*0.15))
            if to>from { appendLine(path,axis.point(from),axis.point(to)) }
        }
        let d = start + min(span*0.51,78*pixel)
        let gap = (7-4.1*lock)*pixel
        for side:CGFloat in [-1,1] {
            let outer = side * (gap+3.1*pixel)
            appendLine(path,axis.point(d-2.8*pixel,outer),axis.point(d,side*gap))
            appendLine(path,axis.point(d,side*gap),axis.point(d+2.8*pixel,outer))
        }
        return path
    }

    private func renderCannonCharge(_ effect:EffectPose, nodes:EffectNodes, zoom:CGFloat, quiet:Bool,
                                    heroDepth:CGFloat, warnings:GroundWarningCoverage) {
        let t = quiet ? 0.53 : min(1,max(0,effect.age))
        let unit = min(1.45,max(0.7,zoom))
        let guide = rangeScale(from:effect.location,to:effect.target,lock:t,pixel:unit,long:false)
        let exposure = warnings.opacity(from:effect.location,to:effect.target,radius:3)
        stroke(nodes.outer,path:guide,name:"cannon-ranges",color:.iskra(0xFFD58D),
               width:(0.82+t*0.27)*unit,alpha:exposure*(0.39+t*0.35),z:0.013)
        guard let muzzle=effect.emitter else {
            nodes.core.isHidden=true
            return
        }
        nodes.core.isHidden=false
        nodes.core.zPosition = sin(effect.heading) > 0.12 ? heroDepth - 0.042 : heroDepth + 0.052
        nodes.core.path=weaponPolygon(at:muzzle,radius:(1.24+1.17*t)*unit,sides:6)
        nodes.core.fillColor=UIColor.iskra(0xFFF4BB).withAlphaComponent(0.63+0.37*t)
        nodes.core.lineWidth=0
        if let halo=nodes.muzzleLight {
            let width=(14+19*t)*unit
            halo.position=muzzle
            halo.color = .iskra(0xFF962B)
            halo.alpha=(0.24+0.59*t)*exposure
            halo.size=CGSize(width:width,height:width)
        }
    }

    private func renderSiegeGuide(_ aim: SiegeAimCue, zoom: CGFloat, warnings: GroundWarningCoverage) {
        let siegeGuide: SKShapeNode
        if let existing = siegeGuides[aim.slot] { siegeGuide = existing }
        else {
            siegeGuide = SKShapeNode()
            siegeGuide.name = "siege-slug-sight-line"
            siegeGuide.lineCap = .round
            siegeGuides[aim.slot] = siegeGuide
            groundCueLayer.addChild(siegeGuide)
        }
        let start = project(aim.origin), end = project(aim.target)
        siegeGuide.path=rangeScale(from:start,to:end,lock:aim.isLocked ? 1:CGFloat(aim.progress),
                                   pixel:min(1.45,max(0.75,zoom)),long:true)
        siegeGuide.lineWidth = (aim.isLocked ? 1.53 : 1.05) * zoom
        siegeGuide.strokeColor = UIColor.iskra(0xFFE2A6).withAlphaComponent(aim.isLocked ? 0.91 : 0.49)
        siegeGuide.alpha = warnings.opacity(from: start, to: end, radius: 2)
        siegeGuide.isHidden = false
    }

    private func renderFieldArt(_ cue: HeroFieldArt.Cue, effect: EffectPose, time: Double,
                                zoom: CGFloat, reduceMotion: Bool, opacity: CGFloat) {
        let art: HeroFieldArt
        if let existing = fieldInstances[effect.id] {
            art = existing
        } else {
            if let spare=spareFields[cue.style]?.popLast() {
                art=spare
                spareCount-=1
            } else {art=HeroFieldArt()}
            groundCueLayer.addChild(art)
            fieldInstances[effect.id] = art
        }
        art.render(cue, id: effect.id, from: effect.emitter ?? effect.location, to: effect.target,
                   radius: CGFloat(effect.radius), heading: effect.heading, tint: effect.tint, time: time,
                   groundScale: groundScale, cameraScale: zoom, reduceMotion: reduceMotion, opacity: opacity)
    }

    /// Observe all live samples, including those displaced by other visual
    /// slots under pressure, but paint once per outlet. Between contacts the
    /// three shafts rotate with the exact clock that drives the 3D drum.
    /// The shell appears at the point of interception. The return wave
    /// stays on the floor. Neither paints a bright band on the pilot.
    private func renderAbsorption(_ effect:EffectPose, in nodes:EffectNodes, thermal:Bool,
                                  heroDepth:CGFloat, zoom:CGFloat, quiet:Bool, warnings:GroundWarningCoverage) {
        let p = effect.location
        let hit = effect.kind == .shield
        let age = effect.age
        let spread = quiet ? 1 : 1-pow(1-age,3)
        let r = CGFloat(effect.radius)
        let pixel = min(1.48,max(0.7,zoom))
        let outer = CGMutablePath(), blade = CGMutablePath()
        let main = r*(hit ? 0.57+0.29*spread : 0.24+0.76*spread)
        let amount = warnings.opacity(at:p,radius:main)
        let heat = effect.tint
        let n = hit ? (thermal ? 8:6) : (thermal ? 11:10)
        let pitch = 2*CGFloat.pi/CGFloat(n)
        func point(_ angle:CGFloat,_ radius:CGFloat,_ rise:CGFloat = 0) -> CGPoint {
            CGPoint(x:p.x+cos(angle)*radius,y:p.y+sin(angle)*radius*groundScale+rise)
        }
        let base = CGFloat(effect.heading)
        let height = (hit ? 16.0 : 0.0)*pixel
        for i in 0..<n {
            let turn = CGFloat(i)*pitch+base + (quiet || !thermal ? 0:age*0.42)
            let reach = main * (thermal && !hit && !i.isMultiple(of:2) ? 0.91:1)
            let edge = reach * (hit ? 1.04:1)
            let a = point(turn-0.36*pitch,reach,height)
            let b = point(turn,edge,height)
            let c = point(turn+0.36*pitch,reach,height)
            let lip = thermal ? (hit ? 4.2:1.9) : (hit ? 5.2:2.4)
            let tip = point(turn+(thermal ? 0.11:0)*pitch,edge-CGFloat(lip)*pixel,height)
            outer.move(to:a)
            outer.addLine(to:b)
            outer.addLine(to:c)
            outer.addLine(to:tip)
            outer.closeSubpath()
            if hit {
                let left = point(turn-pitch*0.15,edge*0.99,height)
                let right = point(turn+pitch*0.15,edge*0.99,height)
                blade.move(to:left)
                blade.addLine(to:b)
                blade.addLine(to:right)
            } else if !quiet {
                blade.move(to:point(turn,reach*0.94))
                blade.addLine(to:point(turn,reach))
            }
        }
        let layer: CGFloat = hit ? heroDepth-0.103 : 0
        nodes.outer.path = outer
        nodes.outer.fillColor = heat.withAlphaComponent(hit ? 0.78:0.39)
        nodes.outer.strokeColor = heat
        nodes.outer.lineWidth = pixel*(hit ? 0.95:0.72)
        nodes.outer.zPosition = layer
        nodes.outer.alpha = (1-age*age)*amount*(quiet ? 0.49:0.83)
        nodes.core.path = blade
        nodes.core.strokeColor = UIColor.iskra(thermal ? 0xfff0ce:0xd9fcff)
        nodes.core.lineWidth = pixel*(hit ? 1.43:1.04)
        nodes.core.zPosition = layer+0.009
        nodes.core.alpha = (1-age)*amount
    }

    private func renderBurners(_ effects:[WeaponEffectState], time:Double, quiet:Bool, depth:CGFloat,
                               warnings:GroundWarningCoverage) {
        var channels = [Int:(first:Double, last:WeaponEffectState)]()
        for event in effects where event.kind == .beam && event.weapon == .flamer {
            guard case .flame(let rear)=event.mountPort, let emission = event.flameEmission,
                  let ordinal=MountSlot.allCases.firstIndex(of:event.slot) else { continue }
            let seat = ordinal*32 + (rear ? 31 : min(30,emission.lane))
            let first = min(channels[seat]?.first ?? event.time,event.time)
            let newest = channels[seat].map { $0.last.time>event.time ? $0.last : event } ?? event
            channels[seat] = (first,newest)
        }
        for (seat, jet) in burners where channels[seat]==nil && !jet.isHidden { jet.stopFlow() }
        var active = 0
        for (_, stream) in channels {
            if let emit = stream.last.flameEmission, time-stream.last.time < emit.interval+0.13 { active+=1 }
        }
        let widthFactor = pow(2/CGFloat(max(2,active)),0.32)
        for (seat, stream) in channels {
            let shot = stream.last
            guard let emission = shot.flameEmission else { continue }
            let launch = project(shot.position)
            let nozzle = emitter(at:shot.slot,port:shot.mountPort) ?? launch
            let hit = project(shot.target)
            let drop = min(23,max(0,nozzle.y-launch.y-8))
            let axis = CGPoint(x:hit.x-launch.x,y:hit.y-launch.y-drop*0.64)
            let jet: FlameStreamArt
            if let present=burners[seat] { jet=present }
            else {
                jet=FlameStreamArt()
                jet.name="hero-flame-stream"
                burners[seat]=jet
                addChild(jet)
            }
            let age = time-shot.time
            let width = CGFloat(min(22,max(12,9.3+emission.cone*12.5))*emission.area)
            jet.zPosition = depth-0.084
            jet.renderFlow(from:nozzle,vector:axis,radius:width*widthFactor,floor:groundScale,
                           time:time,ignition:stream.first,shutoff:shot.time+emission.interval+0.023,
                           seed:seat,quiet:quiet,warnings:warnings) { hot,lip,instant in
                guard emission.lane == 0, age <= emission.interval else { return }
                let floorPoint = CGPoint(x:hot.x,y:hot.y-drop)
                self.flameAtmosphere.addLight(at:floorPoint,startsAt:instant)
                if !quiet {
                    let velocity = CGPoint(x:axis.x*0.19,y:axis.y*0.19+7)
                    self.flameAtmosphere.addSmoke(at:lip,velocity:velocity,startsAt:instant+0.025,radius:width*0.83)
                }
            }
        }
    }

    private func renderSolarRays(_ effects:[WeaponEffectState], time:Double, quiet:Bool,
                                 heroDepth:CGFloat, warnings:GroundWarningCoverage) {
        var channels = [Int:(first:Double, last:WeaponEffectState, port:Int)]()
        for event in effects where event.evolution == .supernova && event.kind == .beam {
            guard case .nova(let port) = event.mountPort, let emission = event.flameEmission,
                  let ordinal = MountSlot.allCases.firstIndex(of:event.slot),
                  time >= event.time + emission.emissionDelay, time < event.time + event.duration else { continue }
            let seat = ordinal*32+port
            let first = min(channels[seat]?.first ?? event.time,event.time)
            let newest = channels[seat].map { $0.last.time > event.time ? $0.last : event } ?? event
            channels[seat] = (first,newest,port)
        }
        for (seat, jet) in solarRays where channels[seat] == nil { jet.isHidden = true }
        let beamScale = sqrt(3 / CGFloat(max(3,channels.count)))
        for (seat, stream) in channels {
            let shot = stream.last
            guard let emission = shot.flameEmission else { continue }
            let origin = emitter(at:shot.slot,port:shot.mountPort) ?? project(shot.position)
            let age = time-shot.time
            let delay = emission.emissionDelay
            let stopped = max(0,age-emission.interval-delay-0.017)
            let distance = hypot(shot.target.x-shot.position.x,shot.target.y-shot.position.y)
            let jet: FlameStreamArt
            if let existing=solarRays[seat] { jet=existing }
            else {
                jet=FlameStreamArt()
                jet.name="supernova-jet"
                jet.zPosition=heroDepth-0.080
                solarRays[seat]=jet
                addChild(jet)
            }
            jet.zPosition=heroDepth-0.080
            jet.renderSolar(origin:origin, heading:shot.heading+emission.angularVelocity*age, spin:emission.angularVelocity,
                            length:CGFloat(distance), scale:CGFloat(emission.area)*beamScale, floor:groundScale,
                            time:time, burning:time-stream.first-delay, stopped:stopped,
                            port:seat, quiet:quiet, warnings:warnings)
        }
    }

    private func renderFlame(_ flame: FlameSample, effect: EffectPose, time: Double, reduceMotion: Bool, heroDepth: CGFloat,
                             protectedArea: CGRect?, warnings: GroundWarningCoverage) {
        var instance: FlameInstance
        if let existing = flameInstances[effect.id] {
            instance = existing
        } else {
            let reusable = flame.emission != nil
            let art = reusable ? (freePackets.popLast() ?? FlameStreamArt()) : FlameStreamArt()
            art.name = "hero-flame-stream"
            addChild(art)
            instance = FlameInstance(art: art, muzzle: effect.emitter ?? effect.location, openedAt: time - flame.age,
                                     reusable: reusable)
            flameInstances[effect.id] = instance
        }
        // The muzzle is the origin. A remote, previously emitted packet
        // can pass behind the pilot without washing out its armour.
        instance.art.zPosition = heroDepth - 0.08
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
            let end = CGPoint(x: effect.target.x, y: effect.target.y + 8)
            let stroke = ForgePlume.envelope(age: time - instance.openedAt, pulse: effect.age, quiet: reduceMotion)
            instance.art.alpha = stroke.alpha
            instance.art.renderForgeJet(from: muzzle, to: end, ground: effect.location, radius: CGFloat(effect.radius) * 0.94 * stroke.width,
                                        time: time, reduceMotion: reduceMotion, groundScale: groundScale,
                                        heading: effect.heading, slot: flame.slot ?? .armR, warnings: warnings)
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

    private func railAxis(port:CGPoint, target:CGPoint, exit:CGPoint?) -> BeamAxis {
        let sight = BeamAxis(port,target)
        guard let exit else {return sight}
        let guide = BeamAxis(port,exit)
        guard guide.length>8 else {return sight}
        let length = min(sight.length,guide.length + 207)
        return BeamAxis(port,guide.point(length))
    }

    private func renderRail(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat,
                            reduceMotion: Bool, heroDepth: CGFloat, crowded: Bool,
                            warnings:GroundWarningCoverage) {
        let beamLayer = heroDepth-0.063
        let muzzle = nodes.railPort ?? effect.emitter ?? effect.location
        let floor = BeamAxis(effect.location,effect.target)
        guard floor.length > 1 || effect.kind == .impact else { return }
        let pixel = min(1.40,max(0.65,zoom))
        let age = min(1,max(0,effect.age))
        let strength = max(0,1-age)
        let long = effect.evolution == .longrail
        let orbital = effect.evolution == .lance
        let hue = UIColor.iskra(orbital ? 0xC19BFF : long ? 0x6CEFFF : 0x62BAFF)
        let bright = UIColor.iskra(orbital ? 0xF5E9FF : 0xD5FBFF)
        let cover = warnings.opacity(from:effect.location,to:effect.target,radius:3)
        let gain = (crowded ? 0.79 : 1.0) * (0.44+0.56*cover)
        func halo(_ point:CGPoint, width:CGFloat, power:CGFloat) {
            guard let light=nodes.muzzleLight else { return }
            light.position=point
            light.color=hue
            light.alpha=power*gain
            light.size=CGSize(width:width,height:width)
        }
        if effect.kind == .warning {
            // The floor sight is the real damage lane. Two contact shoes
            // converge separately at the current, elevated muzzle.
            let lock = reduceMotion ? 0.66 : age*age*(3-2*age)
            let guide = rangeScale(from:floor.start,to:floor.end,lock:lock,pixel:pixel,long:long)
            stroke(nodes.outer,path:guide,name:"hero-rail-charge",color:hue,width:pixel*(0.71+0.47*lock),
                   alpha:(0.36+0.44*lock)*cover,z:0.013)
            let axis = BeamAxis(muzzle,CGPoint(x:muzzle.x+floor.x*42,y:muzzle.y+floor.y*42))
            let gap = pixel*(1.60+3.26*(1-lock))
            let leads = CGMutablePath()
            for sign:CGFloat in [-1,1] {
                leads.addLines(between:[axis.point(-8*pixel,sign*gap),axis.point(4*pixel,sign*gap),
                                        axis.point((6+2*lock)*pixel,sign*gap*0.49)])
            }
            stroke(nodes.core,path:leads,name:"rail-contact-shoes",color:bright,
                   width:pixel*(0.92+0.52*lock),alpha:0.49+0.50*lock,z:beamLayer)
            let capacitor = weaponPolygon(at:muzzle,radius:(1.38+2.17*lock)*pixel,sides:6)
            if let node = nodes.bevel {
                node.path=capacitor
                node.lineWidth=0
                node.fillColor=UIColor.white.withAlphaComponent(0.52+0.44*lock)
                node.zPosition=0.002
            }
            halo(muzzle,width:(18+34*lock)*pixel,power:0.22+0.59*lock)
            return
        }

        if effect.kind == .impact {
            let at = effect.location
            let axis = BeamAxis(at,effect.target)
            let spray = CGMutablePath(), tips = CGMutablePath()
            let scale = min(1.2,max(0.72,CGFloat(effect.radius)/8))*pixel
            let count = reduceMotion ? 0 : crowded ? 3 : 6
            for i in 0..<count {
                let phase = CGFloat(effect.id%61+i*29)*2.71
                let side:CGFloat = i.isMultiple(of:2) ? -1:1
                let reach = (11+7*cos(phase))*scale
                let d = reach*(0.36+0.87*age)
                let y = side*scale*(2+10*age)*(1+0.51*sin(phase))
                spray.addLines(between:[axis.point(d-reach*strength*0.64,y*0.46),
                                         axis.point(d*0.88,y+strength*side*1.35*scale),axis.point(d,y)])
                spray.closeSubpath()
                if i<3 { appendLine(tips,axis.point(d*0.76,y*0.78),axis.point(d,y)) }
            }
            nodes.detail?.isHidden = true
            // Other plates can be closer than the final exit. Their
            // upward ejecta bridge the distance to the ionised filament.
            if let id=effect.linkedBeam,let shaft=effectNodes[id],let seat=shaft.railPort,
               let far=effect.linkedTarget,shaft.railExit != at,!reduceMotion {
                let ray = railAxis(port:seat,target:far,exit:shaft.railExit)
                let reach = min(ray.length,max(0,(at.x-seat.x)*ray.x + (at.y-seat.y)*ray.y))
                let joint = ray.point(reach)
                let span = hypot(joint.x-at.x,joint.y-at.y)
                if span>3 && span<98 {
                    let wire = DischargeArt(start:joint,end:at,seed:effect.id,progress:0.21+age*0.79,
                                            strength:0.52,quiet:false,crowded:true)
                    let path=CGMutablePath()
                    if wire.conductor.count>1 { path.addLines(between:wire.conductor) }
                    nodes.detail?.isHidden = false
                    stroke(nodes.detail,path:path,name:"rail-contact-plasma",color:hue,
                           width:1.55*pixel,alpha:strength*gain*0.84,z:0.002)
                    if wire.conductor.count>1 { tips.addLines(between:wire.conductor) }
                }
            }
            nodes.outer.path=spray
            nodes.outer.lineWidth=0
            nodes.outer.fillColor=hue.withAlphaComponent(strength*gain)
            nodes.outer.zPosition=beamLayer
            let bloom = weaponPolygon(at:at,radius:(1.28+3.42*strength)*scale,sides:6)
            nodes.core.fillColor=UIColor.white.withAlphaComponent(strength*gain)
            nodes.core.lineWidth=0
            nodes.core.path=bloom
            nodes.core.zPosition=beamLayer+0.003
            stroke(nodes.bevel,path:tips,name:"rail-ejecta",color:bright,width:pixel*0.98,alpha:strength*gain,z:0.001)
            halo(at,width:(18+17*strength)*scale,power:0.87*strength)
            return
        }

        // Keep a world-space exposure of the muzzle at release. The pilot
        // is free to rotate or dash without dragging an old shot with it.
        let pulse = RailDischarge(progress:Double(age),quiet:reduceMotion)
        nodes.detail?.isHidden = reduceMotion
        // Project one straight exposure from the actual mounted barrel
        // through the last body struck. A straight world-floor sight alone
        // would miss a nearby target by the height of the shoulder.
        let w = min(1.37,max(0.78,CGFloat(effect.radius)/7)) * pixel
        let flash = CGFloat(pulse.pulse)
        let live = CGFloat(pulse.core)
        let glow = CGFloat(pulse.glow)
        let axis = railAxis(port:muzzle,target:effect.target,exit:nodes.railExit)
        let channel = line(from:axis.start,to:axis.end)
        let visible=min(axis.length,304*pixel)
        let head = min(axis.length,166*pixel)
        let shapeWidth = 3.75*w*(0.24+0.76*flash)
        let cape = CGMutablePath()
        cape.addLines(between:[axis.point(0),axis.point(12*pixel,shapeWidth),axis.point(head),
                               axis.point(12*pixel,-shapeWidth)])
        cape.closeSubpath()
        stroke(nodes.outer,path:channel,name:"hero-rail-halo",color:hue,
               width:w*(6+10*flash),alpha:glow*0.22*gain,z:beamLayer)
        stroke(nodes.core,path:channel,name:"hero-rail-sheath",color:hue,
               width:w*(1.49+1.55*flash),alpha:glow*0.95*gain,z:beamLayer+0.002)
        stroke(nodes.bevel,path:channel,name:"hero-rail-core",color:.white,
               width:max(0.72*pixel,w*(0.62+0.91*flash)),alpha:live*gain,z:0.002)
        halo(muzzle,width:(29+38*flash)*w,power:flash*0.92)
        guard let shape=nodes.detail,!reduceMotion else { return }
        let crests=cape
        for i in 0..<(crowded ? 1:2) {
            guard let crest=pulse.ridge(i,length:Double(visible)) else {continue}
            let x=CGFloat(crest.position)
            let spread=CGFloat(crest.radius)*pixel*min(1,CGFloat(crest.opacity)*3,x/12)
            let trailing=min(x,CGFloat(crest.span)*pixel)
            for side:CGFloat in [-1,1] {
                crests.addLines(between:[axis.point(x),axis.point(x-trailing*0.21,side*spread*0.61),
                                          axis.point(x-trailing*0.38,side*spread),
                                          axis.point(x-trailing,side*spread*1.22),
                                          axis.point(x-trailing*0.44,side*spread*0.80),
                                          axis.point(x-trailing*0.29,side*spread*0.55)])
                crests.closeSubpath()
            }
        }
        shape.path=crests
        shape.lineWidth=0
        shape.fillColor=bright.withAlphaComponent(glow*0.72*gain)
        shape.zPosition=0.001
    }

    private func renderArcShot(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat,
                               reduceMotion: Bool, crowded: Bool, exposure: CGFloat, heroDepth: CGFloat) {
        let start = effect.emitter ?? effect.location
        let heavy = effect.evolution == .circuitbreaker || effect.evolution == .stormdome
        let volt = effect.weapon == .volt
        let size: CGFloat = heavy ? 1.53 : volt ? 0.96 : 1.17
        let pixel = min(1.48, max(0.65, zoom))
        let trace = DischargeArt(start: start, end: effect.target, seed: effect.id, progress: effect.age,
                                 strength: size, quiet: reduceMotion, crowded: crowded)
        let conductor = CGMutablePath(), forks = CGMutablePath()
        if !trace.conductor.isEmpty { conductor.addLines(between: trace.conductor) }
        for branch in trace.forks { forks.addLines(between: branch) }
        let energy = trace.energy * (0.50 + 0.50 * exposure)
        let width = pixel * size * (crowded ? 0.87 : 1)
        // The narrow white path is the actual link. Sidelight and forks give
        // way to the warning plane without moving either end of the hit.
        let cool = volt ? UIColor.iskra(0x55EDFF) : UIColor.iskra(0x938BFF)
        let blue = volt ? UIColor.iskra(0x0C98FF) : UIColor.iskra(0x5648EB)
        let layer=heroDepth-0.045
        nodes.outer.blendMode = .add
        nodes.bevel?.blendMode = .add
        nodes.detail?.blendMode = .add
        stroke(nodes.outer,path:conductor,name:"hero-arc-corona",color:blue,width:width*6.8,
               alpha:energy*(crowded ? 0.14:0.23)*exposure,z:layer-0.004)
        stroke(nodes.bevel,path:conductor,name:"hero-arc-channel",color:cool,width:width*2.52,
               alpha:energy*0.84,z:-0.002)
        stroke(nodes.core,path:conductor,name:"hero-arc-core",color:.white,width:max(0.88*pixel,width),
               alpha:energy,z:layer)
        if let tip=trace.conductor.last, let light=nodes.arcLight, let spark=nodes.arcTip {
            let contact=trace.contact
            let radius = (reduceMotion ? 4.8 : 3.2 + 7.3*contact)*pixel*size*(crowded ? 0.73 : 1)
            light.position=tip
            light.size=CGSize(width:radius*3.94,height:radius*3.94)
            light.alpha=energy*exposure*0.87
            light.color=volt ? .iskra(0x44ECFF) : .iskra(0x8781FF)
            let path=CGMutablePath()
            let angle=CGFloat(effect.id%31)*2.39996323
            for i in 0..<4 {
                let a=angle+CGFloat(i) * .pi*0.5
                let l=radius*(i.isMultiple(of:2) ? 1:0.58)
                let dx=cos(a),dy=sin(a)
                let w=radius*0.159
                path.move(to:CGPoint(x:tip.x-w*dy,y:tip.y+w*dx))
                path.addLine(to:CGPoint(x:tip.x+l*dx,y:tip.y+l*dy))
                path.addLine(to:CGPoint(x:tip.x+w*dy,y:tip.y-w*dx))
                path.closeSubpath()
            }
            spark.path=path
            spark.fillColor=UIColor.iskra(0xE9FCFF).withAlphaComponent(energy)
        } else {
            nodes.arcLight?.alpha=0
            nodes.arcTip?.path=nil
        }
        stroke(nodes.detail,path:forks,name:"hero-arc-forks",color:cool,width:0.91*pixel,
               alpha:energy*exposure*0.88,z:0.01)
    }

    private func renderThunderclap(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat,
                                   reduceMotion: Bool, opacity: CGFloat, heroDepth: CGFloat) {
        let pixel = min(1.40,max(0.7,zoom))
        let age=effect.age
        let strength=1-age
        let center=effect.location
        let seed=CGFloat(effect.id%97)*2.39996323
        let rim=CGMutablePath()
        let radius=CGFloat(effect.radius)*(1-0.965*strength*strength*strength)
        func floorPoint(_ a:CGFloat,_ r:CGFloat) -> CGPoint {
            CGPoint(x:center.x+r*cos(a),y:center.y+r*groundScale*sin(a))
        }
        // A short-lived expanding induction front. The offset echo decays
        // inside its own sectors, leaving wide gaps for the danger markers.
        for i in 0..<7 {
            let a=seed+CGFloat(i)*2*CGFloat.pi/7
            let length=0.69-0.23*age
            for j in 0...13 {
                let t=CGFloat(j)/13
                let pulse=sin(t * .pi)
                let wobble = reduceMotion ? 0 : sin(1.19*CGFloat(j+i))*pulse*min(4.5,radius*0.06)
                let point=floorPoint(a+t*length,radius+wobble)
                if j==0 {rim.move(to:point)} else {rim.addLine(to:point)}
            }
            if !reduceMotion {
                let start=floorPoint(a+0.06,radius*0.80)
                let end=floorPoint(a+0.25,radius*0.84)
                let trail=DischargeArt(start:start,end:end,seed:effect.id+i,progress:0.33,
                                       strength:0.39,quiet:false,crowded:true)
                if !trail.conductor.isEmpty {rim.addLines(between:trail.conductor)}
            }
        }
        nodes.outer.blendMode = .add
        stroke(nodes.outer,path:rim,name:"hero-dome-front",color:.iskra(0xACA1FF),
               width:1.13*pixel,alpha:opacity*strength*0.84,z:0)

        // The sky discharge goes to the live shoulder terminal. While
        // the pilot moves the floor wave retains its original epicentre.
        let terminal=effect.emitter ?? CGPoint(x:center.x,y:center.y+22*pixel)
        let high=CGPoint(x:terminal.x+sin(seed)*59*pixel,y:terminal.y+445*pixel)
        let phase=min(1,age*1.35)
        let bolt=DischargeArt(start:high,end:terminal,seed:effect.id,progress:min(1,0.12+phase),
                              strength:1.77,quiet:reduceMotion,crowded:false)
        let channel=CGMutablePath(), forks=CGMutablePath(),haze=CGMutablePath()
        if !bolt.conductor.isEmpty {
            channel.addLines(between:bolt.conductor)
            haze.addLines(between:bolt.conductor)
        }
        for f in bolt.forks {forks.addLines(between:f)}
        let power=bolt.energy*(reduceMotion ? 0.60:0.96)
        let layer=heroDepth-0.08
        nodes.bevel?.blendMode = .add
        nodes.detail?.blendMode = .add
        stroke(nodes.core,path:channel,name:"hero-dome-filament",color:.white,width:1.41*pixel,
               alpha:power,z:layer)
        stroke(nodes.bevel,path:haze,name:"hero-dome-channel",color:.iskra(0x9481FF),
               width:3.98*pixel,alpha:power*0.77,z:-0.002)
        stroke(nodes.detail,path:forks,name:"hero-dome-leaders",color:.iskra(0xBCBAFF),
               width:1.14*pixel,alpha:power*0.84,z:0.002)
        if let bright=nodes.arcLight,let tip=nodes.arcTip {
            bright.color = .iskra(0x978CFF)
            bright.position=terminal
            let d=pixel*(15+35*bolt.contact)
            bright.size=CGSize(width:d,height:d)
            bright.alpha=power*0.94
            stroke(tip,path:haze,name:"hero-dome-corona",color:.iskra(0x645AFF),width:10*pixel,
                   alpha:power*opacity*0.29,z:-0.004)
        }
    }

    /// One shared additive falloff. The beam itself is a faceted crystal,
    /// so the halo never needs a screen-space blur or a second light pass.
    static let cryoLightTexture: SKTexture = {
        let options = UIGraphicsImageRendererFormat()
        options.scale = 1
        options.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32), format: options).image { context in
            for y in 0..<32 {
                let v = abs(CGFloat(y) - 15.5) / 15.5
                let band = (1-v)*(1-v)*(1-v)
                for x in 0..<64 {
                    let u = CGFloat(x) / 63
                    let opacity = band * (0.90 - 0.38*u) * min(1, (1-u)*7)
                    context.cgContext.setFillColor(UIColor.white.withAlphaComponent(opacity).cgColor)
                    context.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }()

    /// A tapered white lancet, drifting diamond facets and a local spray only
    /// on the first *damaged* plate. All children are reused across pulse IDs.
    /// The laser lifts off the crystal itself. Keep the impact point fixed
    /// on the target while the transmitter travels with its own orbital ring.
    private func renderHaloRay(_ cue:EffectPose, nodes:EffectNodes, zoom:CGFloat, quiet:Bool,
                               depth:CGFloat, opacity:CGFloat) {
        let start=cue.emitter ?? cue.location
        let beam=BeamAxis(start,cue.target)
        let life=cue.age
        let light=(1-life)*(quiet ? 0.65:1)
        let pulse = min(1,max(0,(1-life)*1.6))
        let sheath=CGMutablePath()
        appendLine(sheath,start,beam.end)
        let width=min(1.37,max(0.82,zoom))
        stroke(nodes.outer,path:sheath,name:"escort-laser-glow",color:.iskra(0x20EBC5),
               width:(3.7-1.6*life)*width,alpha:0.36*light*opacity,z:depth-0.108)
        let line=CGMutablePath()
        let cut=quiet ? 0:beam.length*life*life*0.68
        appendLine(line,beam.point(cut),beam.end)
        stroke(nodes.core,path:line,name:"escort-laser",color:.iskra(0xD6FFF7),
               width:1.04*width,alpha:pulse*(0.39+opacity*0.61),z:depth-0.103)
        nodes.core.blendMode = .add
        nodes.outer.blendMode = .add
        if let glow=nodes.arcLight {
            glow.position=beam.end
            glow.color = .iskra(0x4DFED8)
            glow.alpha=pulse*opacity*0.8
            glow.size=CGSize(width:23*width,height:23*width)
        }
        if let tip=nodes.arcTip {
            let radius = (2.1+1.6*(1-life))*width
            tip.path=weaponPolygon(at:beam.end,radius:radius,sides:4)
            tip.fillColor=UIColor.iskra(0xc5fff2).withAlphaComponent(light*opacity)
        }
    }

    /// The small lenses and the larger opposing weapon focus the same
    /// light channel. Travel, facet phase and taper share screen dimensions.
    static func prismPaths(from start: CGPoint, to end: CGPoint, tick: CGFloat, pixel: CGFloat,
                           weight: CGFloat, radius: CGFloat, auxiliary aux: Bool, quiet reduceMotion: Bool)
        -> (casing: CGPath, crystals: CGPath, mouth: CGFloat) {
        let axis = BeamAxis(start,end)
        let l = axis.length, width = pixel*weight
        let lance = CGMutablePath()
        let mouth = min(l*0.08, width*8)
        lance.move(to:axis.point(0,-0.63*width))
        lance.addLine(to:axis.point(mouth,-1.47*width))
        lance.addLine(to:axis.point(l*0.78,-0.76*width))
        lance.addLine(to:end)
        lance.addLine(to:axis.point(l*0.73,0.70*width))
        lance.addLine(to:axis.point(0,1.52*width))
        lance.closeSubpath()
        // Two staggered trains. The free ends shrink as they leave the
        // working radius, rather than snapping when the damage clock rolls.
        let crystals = CGMutablePath()
        let count = min(aux ? 5 : 8,max(1,Int(l / (44*pixel))))
        if !reduceMotion {
            for i in 0..<count {
                let head = CGFloat(i) / CGFloat(count)
                let travel = (head + tick*(aux ? 1.02 : 1.22)).truncatingRemainder(dividingBy:1)
                let d = travel*l
                let amplitude = min(1,min(d,l-d)/(22*pixel))
                let turn = .pi*4.0*travel + CGFloat(i)*2.39996323
                let gap = sin(turn)*weight*min(radius*0.6,4.2*pixel)
                let span = (4.4+1.6*cos(turn))*width*amplitude
                let h = 1.3*width*amplitude
                crystals.move(to:axis.point(d+span*0.83,gap*0.76))
                crystals.addLine(to:axis.point(d,gap+h))
                crystals.addLine(to:axis.point(d-span*1.52,gap))
                crystals.addLine(to:axis.point(d-span*0.23,gap-h*0.62))
                crystals.closeSubpath()
            }
        }
        return (lance,crystals,mouth)
    }

    private func renderCryoBeam(_ effect: EffectPose, in nodes: EffectNodes, cameraScale: CGFloat, time: Double,
                                reduceMotion: Bool, footprintOpacity: CGFloat, heroDepth: CGFloat) {
        let pixel = min(1.47, max(0.65, cameraScale))
        let emitter = effect.emitter ?? CGPoint(x:effect.location.x, y:effect.location.y + 4.5*pixel)
        let end = CGPoint(x:effect.target.x, y:effect.target.y + 3.5*pixel)
        let axis = BeamAxis(emitter,end)
        let aux = effect.auxiliaryBeam
        let ice = UIColor.iskra(aux ? 0x86A2FF : 0x4ADCFF)
        let bright = UIColor.iskra(aux ? 0xD6EBFF : 0x9BFCFF)
        let energy: CGFloat = reduceMotion ? 0.85 : 1 - max(0, (effect.age - 0.81)/0.19)*0.84
        let relief: CGFloat = 0.54 + 0.46 * footprintOpacity
        let weight: CGFloat = aux ? 0.72 : effect.evolution == nil ? 1 : 1.16
        let width = pixel*weight
        let deep = heroDepth-0.058
        let l = axis.length
        let tick = reduceMotion ? 0.0 : CGFloat(time)
        let wave = 0.5 + 0.5*sin(tick*19)
        let prism = Self.prismPaths(from:emitter,to:end,tick:tick,pixel:pixel,weight:weight,
                                    radius:CGFloat(effect.radius),auxiliary:aux,quiet:reduceMotion)
        let mouth = prism.mouth
        nodes.bevel?.blendMode = .add
        nodes.bevel?.path = prism.casing
        nodes.bevel?.fillColor = ice.withAlphaComponent(energy * 0.85)
        nodes.bevel?.lineWidth = 0
        nodes.bevel?.zPosition = -0.002
        stroke(nodes.core, path:line(from:emitter,to:end),name:"hero-cryo-spine",color:.white,
               width:max(width,0.76),alpha:energy*0.93,z:deep)
        if let light = nodes.cryoLight {
            light.name = "hero-cryo-light"
            light.color = ice
            light.blendMode = .add
            light.colorBlendFactor = 1
            light.size = CGSize(width:l,height:width*(16+3*wave))
            light.position = axis.point(l*0.5)
            light.zRotation = atan2(axis.y,axis.x)
            light.alpha = relief * energy * 0.77
            light.zPosition = -0.004
        }
        if let halo=nodes.muzzleLight {
            halo.color=bright
            halo.position=emitter
            halo.alpha=energy*relief*0.8
            let size=width*(15+3*wave)
            halo.size=CGSize(width:size,height:size)
        }

        nodes.detail?.blendMode = .add
        nodes.detail?.name = "hero-cryo-facets"
        nodes.detail?.path = reduceMotion ? nil : prism.crystals
        nodes.detail?.fillColor = bright.withAlphaComponent(energy*relief*0.84)
        nodes.detail?.lineWidth = 0
        nodes.detail?.zPosition = 0.002
        guard let point = effect.frostContact,let flash=nodes.arcLight,let tip=nodes.arcTip else {
            nodes.arcLight?.alpha=0
            nodes.arcTip?.path=nil
            nodes.outer.path=nil
            return
        }
        let reach = (point.x-emitter.x)*axis.x + (point.y+6*pixel-emitter.y)*axis.y
        let contact = axis.point(min(max(mouth,reach),l))
        let near = CGMutablePath()
        let scatter = CGMutablePath()
        let scale = pixel*(aux ? 0.82 : 1.0)
        for i in 0..<(reduceMotion ? 3 : 7) {
            let phase = (tick*3.48 + CGFloat(i)*0.618).truncatingRemainder(dividingBy:1)
            let angle = atan2(axis.y,axis.x) + 1.16 + CGFloat(i%4)*1.24 + CGFloat(i/4)*0.39
            let dx=cos(angle),dy=sin(angle)
            let size = (1-phase)*scale
            let r = scale*(1.1 + (1-size/scale)*10.7)
            let center = CGPoint(x:contact.x+r*dx,y:contact.y+r*dy)
            scatter.move(to:CGPoint(x:center.x-dy*size*1.29,y:center.y+dx*size*1.29))
            scatter.addLine(to:CGPoint(x:center.x+dx*size*5.7,y:center.y+dy*size*5.7))
            scatter.addLine(to:CGPoint(x:center.x+dy*size*1.29,y:center.y-dx*size*1.29))
            scatter.addLine(to:CGPoint(x:center.x-dx*size*2,y:center.y-dy*size*2))
            scatter.closeSubpath()
            if i<3 {
                let rim=scale*(6+3*phase)
                appendLine(near,CGPoint(x:point.x+dx*rim,y:point.y+dy*rim*groundScale),
                           CGPoint(x:point.x+dx*(rim+2),y:point.y+dy*(rim+2)*groundScale))
            }
        }
        stroke(nodes.outer,path:near,name:"hero-cryo-footprint",color:ice,width:pixel,
               alpha:0.66*energy*footprintOpacity,z:0)
        flash.color=ice
        flash.position=contact
        let diameter=(25+7*wave)*scale
        flash.size=CGSize(width:diameter,height:diameter)
        flash.alpha=energy*relief*0.91
        tip.path=scatter
        tip.fillColor=UIColor.iskra(0xDBFCFF).withAlphaComponent(energy*relief)
    }

    // Each wave uses a constant number of drawables. Relief is projected
    // from the arena plane; the white crest is always on the physics front.
    private struct ShockPaths {
        let shadow = CGMutablePath()
        let plates = CGMutablePath()
        let heat = CGMutablePath()
        let crest = CGMutablePath()

        func lift(from a: CGPoint, to b: CGPoint, backA: CGPoint, backB: CGPoint, height: CGFloat) {
            let p = CGPoint(x: a.x, y: a.y + height)
            let q = CGPoint(x: b.x, y: b.y + height * 0.83)
            shadow.move(to: backA)
            shadow.addLine(to: a)
            shadow.addLine(to: b)
            shadow.addLine(to: backB)
            shadow.closeSubpath()
            plates.move(to: backA)
            plates.addLine(to: p)
            plates.addLine(to: q)
            plates.addLine(to: backB)
            plates.closeSubpath()
            heat.move(to: a)
            heat.addLine(to: p)
            heat.addLine(to: q)
            heat.addLine(to: b)
            heat.closeSubpath()
            crest.move(to: p)
            crest.addLine(to: q)
        }
    }

    private func renderShock(_ effect: EffectPose, in nodes: EffectNodes, zoom: CGFloat,
                             reduceMotion: Bool, opacity: CGFloat) {
        let t = min(1, max(0, effect.age))
        let px = max(0.55, zoom)
        let center = effect.location
        if effect.kind == .impact {
            // A short, directed spray at the actual contact. Keep large
            // enemy groups cheap by merging the glints in two paths.
            let shards = CGMutablePath()
            let count = reduceMotion ? 2 : 3 + abs(effect.id % 3)
            let heading = CGFloat(effect.heading) + CGFloat(effect.id % 13) * 1.76
            let fade = (1 - t) * opacity
            for i in 0..<count {
                let yaw = heading + (CGFloat(i) - CGFloat(count - 1) * 0.5) * 0.88
                let kick = CGFloat((i * 3 + effect.id) % 7) * 0.10
                let h = sin(.pi * t) * (reduceMotion ? 1.8 : 4 + kick * 11) * px
                let travel = (4 + 19 * t) * (kick + 0.81) * px
                let dx = cos(yaw), dy = sin(yaw) * groundScale
                let x = center.x + travel * dx, y = center.y + travel * dy + h
                let taper = px * (0.66 + kick) * (1 - 0.62 * t)
                shards.move(to: CGPoint(x: x, y: y))
                shards.addLine(to: CGPoint(x: x - (dx * 3 + dy * 1.3) * taper, y: y - (dy * 3 - dx * 1.3) * taper))
                shards.addLine(to: CGPoint(x: x - dx * 6 * taper, y: y - dy * 6 * taper))
                shards.closeSubpath()
            }
            stroke(nodes.outer, path: shards, name: "hero-shock-chip-heat",
                   color: .iskra(effect.weapon == .magnet ? 0x7B77FF : 0xFF833F),
                   width: 3 * px, alpha: 0.66 * fade, z: 0)
            stroke(nodes.core, path: shards, name: "hero-shock-chip",
                   color: .iskra(effect.weapon == .magnet ? 0xDAFCFF : 0xFFF4BD),
                   width: px, alpha: fade, z: 0.01)
            nodes.core.fillColor = UIColor.iskra(effect.weapon == .magnet ? 0x98DFFF : 0xFFD98C).withAlphaComponent(fade)
            return
        }

        let paths = ShockPaths()
        let linear = effect.kind != .zone
        let hammer = effect.evolution == .seismic
        let fault = effect.evolution == .faultline
        let charging = effect.kind == .warning
        let taper = min(1, (1 - t) * 4.5)
        let power = charging ? 0.55 + t * 0.42 : (0.63 + (1 - t) * 0.37) * taper
        let alpha = power * opacity
        var lightCenter = center
        var lightDiameter = CGFloat(96) * px
        if linear {
            lightCenter = shockLane(effect, paths, px: px, quiet: reduceMotion)
            lightDiameter = fault ? 96 * px : 0
        } else {
            let reach = CGFloat(effect.radius * PressureWave.radial(Double(t)))
            if reach < 0.5 { return }
            lightDiameter = min(155 * px, reach * 2.7)
            let height = reach * groundScale
            paths.crest.addEllipse(in: CGRect(x: center.x - reach, y: center.y - height,
                                               width: reach * 2, height: height * 2))
            let count = reduceMotion ? 8 : hammer ? 15 : 11
            let span = CGFloat.pi * 2 / CGFloat(count)
            let start = CGFloat(effect.id % 5) * span * 0.2
            let relief = px * min(1, reach / (39 * px)) * taper
            let depth = relief * (hammer ? 21 : 13)
            func point(_ angle: CGFloat, _ r: CGFloat) -> CGPoint {
                CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r * groundScale)
            }
            for index in 0..<count {
                let angle = start + span * CGFloat(index)
                let end = angle + span * 0.91
                let gap = max(0, reach - depth * 0.19)
                let mass = CGFloat((effect.id + index * 3) % 7) / 7
                let back = max(0, reach - depth * (0.85 + mass * 0.64))
                let band = max(0,reach - depth * 0.25)
                paths.heat.move(to: point(angle, reach))
                for i in 1...4 {
                    paths.heat.addLine(to: point(angle + span * CGFloat(i) / 4, reach))
                }
                for i in (0...4).reversed() {
                    let inner = i == 0 ? gap : band
                    paths.heat.addLine(to: point(angle + span * CGFloat(i) / 4, inner))
                }
                paths.heat.closeSubpath()
                guard !reduceMotion, reach > 17 * px else { continue }
                let midpoint = angle + span * (0.31 + mass * 0.31)
                let high = max(0, reach - depth * 0.5)
                let lift = relief * (hammer ? 6.5 : 3.8) * (index.isMultiple(of: 2) ? 1.08 : 0.74)
                let a = point(angle + span * 0.13, high)
                let b = point(midpoint, high)
                paths.lift(from: a, to: b, backA: point(angle, back + 0.17 * depth),
                           backB: point(angle + 0.20 * span, back), height: lift)
                appendLine(paths.heat, point(end, back), point(end, high))
                if hammer && mass > 0.45 {
                    appendLine(paths.crest, point(end - 0.05, back + 0.20 * depth), point(end - 0.05, high))
                }
            }
        }
        let spoke = linear && !fault
        stroke(nodes.outer, path: paths.shadow, name: "hero-shock-underside", color: .iskra(0x141C2E),
               width: (spoke ? 2.4 : 3.4) * px, alpha: 0.9 * alpha, z: 0)
        nodes.outer.fillColor = UIColor.iskra(0x100F19).withAlphaComponent(0.86 * alpha)
        stroke(nodes.core, path: paths.plates, name: "hero-shock-plates", color: .iskra(0xE79F60),
               width: 0.86 * px, alpha: 0.75 * alpha, z: 0.009)
        nodes.core.fillColor = UIColor.iskra(0x38415B).withAlphaComponent(0.89 * alpha)
        stroke(nodes.bevel, path: paths.heat, name: "hero-shock-seal", color: .iskra(0xFF8C37),
               width: (spoke ? 1.3 : 1.9) * px, alpha: alpha * 0.87, z: 0.002)
        nodes.bevel?.fillColor = UIColor.iskra(0xFF7C22).withAlphaComponent((charging ? 0.16 : 0.52) * alpha)
        stroke(nodes.detail, path: paths.crest, name: "hero-shock-front", color: .iskra(0xFFF2C6),
               width: (spoke ? 0.94 : charging ? 1.05 : hammer ? 1.79 : 1.42) * px, alpha: alpha, z: 0.004)
        if let light = nodes.muzzleLight {
            light.position = lightCenter
            light.size = CGSize(width: lightDiameter, height: lightDiameter * groundScale)
            light.color = .iskra(0xFF7B2C)
            light.alpha = (reduceMotion ? 0.19 : linear ? 0.62 : 0.82 * (1 - t)) * alpha
        }
    }

    private func shockLane(_ effect: EffectPose, _ path: ShockPaths, px: CGFloat, quiet: Bool) -> CGPoint {
        let start = effect.location
        let dx = effect.target.x - start.x, dy = (effect.target.y - start.y) / groundScale
        let length = hypot(dx, dy)
        guard length > 1 else { return start }
        // Measure the perpendicular in world space before projecting.
        let u = dx / length, v = dy / length
        let t = min(1, max(0, effect.age))
        let width = CGFloat(effect.radius)
        func point(_ x: CGFloat, _ y: CGFloat = 0) -> CGPoint {
            CGPoint(x: start.x + u * x - v * y, y: start.y + (v * x + u * y) * groundScale)
        }
        if effect.kind == .warning {
            // Fixed lane. Opposing shoes close around the launch point
            // while a single chevron indicates which end is live.
            let lock = quiet ? 0.6 : t * (2 - t)
            let shoe = width * (1.16 - lock * 0.16)
            let lead = length * (quiet ? 0.48 : 0.12 + lock * 0.56)
            for sign: CGFloat in [-1, 1] {
                let edge = sign * width
                appendLine(path.plates, point(0, edge), point(length, edge))
                appendLine(path.heat, point(0, edge), point(lead, edge))
                let row = sign * shoe
                path.heat.move(to: point(2, row))
                path.heat.addLine(to: point(0, row * 0.36))
                path.heat.addLine(to: point(16, row * 0.36))
                path.heat.addLine(to: point(30, row))
                path.heat.closeSubpath()
                appendLine(path.crest, point(0, row * 0.36), point(16, row * 0.36))
                appendLine(path.heat, point(length - 14 * px, edge), point(length, edge * 0.52))
                for i in 1...4 {
                    let x = length * CGFloat(i) / 4
                    appendLine(path.crest, point(x - 9 * px, edge), point(x, edge))
                }
            }
            path.crest.move(to: point(lead - 13 * px, -width * 0.48))
            path.crest.addLine(to: point(lead))
            path.crest.addLine(to: point(lead - 13 * px, width * 0.48))
            return start
        }
        guard effect.evolution == .faultline else {
            // The six immediate, narrow hits precede the large area impact.
            // Keep the entire length legible from the first frame.
            let w = min(4, width)
            let offset = CGFloat(effect.id % 7)
            var cursor = point(0)
            for index in 1...8 {
                let x = length * CGFloat(index) / 8
                let y = index == 8 ? 0 : sin(CGFloat(index * 3) + offset) * w * 0.85
                let tip = point(x, y)
                appendLine(path.shadow, cursor, tip)
                path.heat.move(to: cursor)
                path.heat.addLine(to: point(x - 7, y + w * (1 - t)))
                path.heat.addLine(to: tip)
                path.heat.closeSubpath()
                if !quiet && index.isMultiple(of: 2) {
                    appendLine(path.crest, cursor, tip)
                    appendLine(path.plates, point(x - 3, y), point(x + 3, y - w * 1.7))
                }
                cursor = tip
            }
            return start
        }
        let front = length * CGFloat(PressureWave.linear(Double(t)))
        let scale = min(1, front / 24)
        let lip = 7 * scale
        // A low V behind the straight striking edge, with displaced pairs
        // of floor plates. Only the four nearest pairs need to be aloft.
        appendLine(path.crest, point(front, -width), point(front, width))
        path.heat.move(to: point(front, -width))
        path.heat.addLine(to: point(front, width))
        path.heat.addLine(to: point(front - lip, width * 0.83))
        path.heat.addLine(to: point(front - lip * 2.8))
        path.heat.addLine(to: point(front - lip, -width * 0.83))
        path.heat.closeSubpath()
        let stride = length / 12
        let boundary = Int(front / stride)
        for i in max(0, boundary - 5)...boundary {
            let at = CGFloat(i) * stride
            let age = (front - at) / stride
            let lift = max(0, min(1, age) * (1 - max(0, age - 1) / 4))
            guard lift > 0 else { continue }
            let end = min(at + stride * 0.81, front - 0.7 * lip)
            guard end > at else { continue }
            for sign: CGFloat in [-1, 1] {
                let edge = width * sign
                let variation = sin(9.73 * CGFloat(i) + sign)
                let base = edge * (0.23 + 0.19 * lift)
                let offset = (end - at) * (0.31 + variation * 0.2)
                let depth = edge * (0.54 + 0.39 * lift + 0.07 * variation)
                path.lift(from: point(at + offset, base), to: point(end, base * 0.43),
                          backA: point(at, depth), backB: point(end - offset * 1.5, depth * 0.92),
                          height: lift * (quiet ? 1.5 : 7 - variation * 3) * px)
                appendLine(path.heat, point(at, edge * lift), point(end - offset, edge * lift))
                appendLine(path.plates, point(at - 0.33 * offset, depth * 0.82), point(at - 0.84 * offset, depth))
            }
            path.heat.move(to: point(at))
            path.heat.addLine(to: point(end, width * lift * 0.12))
            path.heat.addLine(to: point(end, -width * lift * 0.12))
            path.heat.closeSubpath()
            appendLine(path.crest, point(at), point(end))
        }
        return point(front)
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

    private func renderMuzzle(_ effect: EffectPose, in nodes: EffectNodes, reduceMotion: Bool, heroDepth: CGFloat) -> Bool {
        guard let weapon = effect.weapon, effect.kind == .shot else { return false }
        let seconds = effect.age * 0.13
        let tint = effect.tint
        let origin = effect.emitter ?? effect.location
        let heading = atan2(sin(effect.heading) * groundScale, cos(effect.heading))
        let axis = BeamAxis(origin, CGPoint(x: origin.x + cos(heading) * 2, y: origin.y + sin(heading) * 2))
        let outer = CGMutablePath()
        let center = CGMutablePath()
        let sparks = CGMutablePath()
        var opacity: CGFloat = 1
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
        switch weapon {
        case .blaster:
            let size: CGFloat = effect.evolution == .needleline ? 4.1 : 4.85
            if effect.evolution != .annihilator {
                let span = flashSize(size, lifetime: 0.09)
                if span > 0 {
                    facet(outer, [(2.6, 0), (0, 0.4), (-0.55, 0), (0, -0.4)], scale: span)
                    facet(outer, [(0, 1.05), (0.28, 0), (0, -1.05), (-0.28, 0)], scale: span)
                    facet(center, [(1.4, 0), (0, 0.18), (-0.30, 0), (0, -0.18)], scale: span)
                }
            }
        case .drones:
            let size=flashSize(reduceMotion ? 2.2:4.7,lifetime:0.082)
            if size > 0 {
                facet(outer,[(0,0.42),(2.28,0),(0,-0.42),(-0.3,0)],scale:size)
                facet(center,[(0,0.17),(1.6,0),(0,-0.17),(-0.1,0)],scale:size)
            }
        case .cannon:
            let size=flashSize(reduceMotion ? 4.1 : 8.5,lifetime:0.126)
            if size > 0 {
                // A short expanding pressure cone. The two shorter jets
                // peel away from the long white exit flare.
                facet(outer, [(0,0.22),(0.79,0.46),(1.31,0.19),(3.1,0),(1.2,-0.23),
                              (0.67,-0.46),(-0.15,-0.16)], scale:size)
                facet(center, [(0,0.14),(0.65,0.23),(2.14,0),(0.67,-0.22),(0,-0.12)],scale:size)
                if !reduceMotion {
                    for side:CGFloat in [-1,1] {
                        facet(outer,[(0,0),(0.21,0.57*side),(0.95,1.14*side),
                                     (0.67,0.34*side),(1.61,0.52*side)],scale:size)
                        facet(center,[(0,0),(0.56,0.74*side),(0.33,0.12*side)],scale:size)
                    }
                    particles(5,speed:217,lifetime:0.127,spread:0.91,direction:0)
                }
            }
        case .beltgun:
            let size = flashSize(reduceMotion ? 1.95 : 4.01, lifetime: 0.084)
            if size > 0 {
                facet(outer, [(-0.2,0), (0.52,0.68), (0.85,0.27), (3.45,0),
                              (0.85,-0.27), (0.52,-0.68)], scale: size)
                facet(center, [(0,0), (0.63,0.24), (2.31,0), (0.63,-0.24)], scale: size)
            }
            particles(2, speed: 154, lifetime: 0.07, spread: 0.59, direction: 0)
        case .volt:
            let size = flashSize(effect.evolution == .longcurve ? 5.2 : 3.8, lifetime: 0.117)
            if size > 0 {
                for side: CGFloat in [-1, 1] {
                    facet(outer, [(-0.25, side * 0.44), (1.25, side * 0.83), (0.8, side * 0.4),
                                  (2.55,0), (0.28, side * 0.13)], scale: size)
                }
                facet(center, [(-0.24,0), (0.68,0.36), (2.26,0), (0.68,-0.36)], scale: size)
            }
            particles(3, speed: 118, lifetime: 0.104, spread: 1.08, direction: 0)
        default:
            return false
        }
        if let glow = nodes.muzzleLight {
            let heavy = weapon == .cannon
            let fill = heavy ? CGFloat(41) : weapon == .beltgun ? 22 : 24
            let width = fill * (0.7 + min(0.36,effect.age*2.7))
            glow.position = axis.point(heavy ? 4.8:2.1)
            glow.color = heavy ? UIColor.iskra(0xFF9124) : tint
            glow.size = CGSize(width:width,height:width*0.84)
            glow.alpha = max(0,1-effect.age*(heavy ? 1.12:1.55)) * (reduceMotion ? 0.21:0.78)
        }
        let label = "hero-\(weapon.rawValue)-muzzle"
        nodes.outer.name = label
        nodes.outer.blendMode = .add
        nodes.outer.path = outer
        nodes.outer.fillColor = tint.withAlphaComponent(0.9)
        nodes.outer.strokeColor = tint
        nodes.outer.lineWidth = 0
        nodes.outer.alpha = opacity
        let flashLayer: CGFloat = sin(heading) > 0.12 ? heroDepth - 0.045 : 37
        nodes.outer.zPosition = flashLayer
        nodes.core.name = label + "-core"
        center.addPath(sparks)
        nodes.core.path = center
        nodes.core.fillColor = .white
        nodes.core.strokeColor = tint.withAlphaComponent(max(0, 0.86 * (1 - effect.age)))
        nodes.core.lineWidth = sparks.isEmpty ? 0 : 1
        nodes.core.zPosition = flashLayer + 0.001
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
    enum Style: Hashable {
        case mine(trail: Bool), bomblet, fire, burst, gravityCollapse
        case cannonBurst, missileBurst, mineBurst, plasmaBurst, thermalBurst
        case grenadeLob, grenadeTarget, grenadeBurst
        case lanceTarget, orbitalStrike
        case gravity(anchored: Bool, moving: Bool), gravitySeed(anchored: Bool)
        case naniteCloud, magnetField(release: Bool)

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
            case (.magnet, .zone): return .magnetField(release: false)
            case (.magnet, .blast): return .magnetField(release: true)
            case (.missiles, .zone) where evolution == .carpet: return .fire
            case (.rail, .warning) where evolution == .lance: return .lanceTarget
            case (.rail, .blast) where evolution == .lance: return .orbitalStrike
            case (.grenadeLauncher, .warning) where evolution == .pinpoint: return .grenadeTarget
            case (.grenadeLauncher, .blast): return .grenadeBurst
            case (.blaster, .blast) where evolution == .annihilator: return .plasmaBurst
            case (.flamer, .blast) where evolution == .supernova: return .thermalBurst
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
        var evolution: EvolutionID? = nil
        var crowded = false
        var secondary = false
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
    private var detonation: DetonationArt?
    fileprivate private(set) var presenting: Style?
    private var wash:SKSpriteNode?

    private func ambient(color:UIColor) -> SKSpriteNode {
        let lamp=wash ?? SKSpriteNode(texture:DetonationArt.bloom)
        if wash == nil {
            lamp.blendMode = .add
            lamp.colorBlendFactor=1
            lamp.zPosition = -0.003
            addChild(lamp)
            wash=lamp
        }
        lamp.isHidden=false
        lamp.color=color
        return lamp
    }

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
        presenting=cue.style
        for node in [bed, rim, far, body, face, near, hot] where node.path != nil { node.path = nil }
        wash?.isHidden=true
        // Keep the casing, flight sprite and hot impact visible. Only the
        // secondary field layers yield to overlapping floor warnings.
        bed.alpha = opacity
        rim.alpha = opacity
        far.alpha = opacity
        near.alpha = opacity
        let fracture: RadiantBurst.Style? = switch cue.style {
        case .cannonBurst: .shell
        case .missileBurst: .rocket
        case .grenadeBurst,.burst: .grenade
        case .mineBurst, .thermalBurst: .mine
        case .plasmaBurst: .plasma
        default: nil
        }
        if let fracture {
            let flash=detonation ?? DetonationArt()
            if detonation == nil {
                detonation=flash
                flash.zPosition=0.024
                addChild(flash)
            }
            flash.sample(fracture, at:origin, radius:cue.secondary ? range*0.68 : range, floor:groundScale,
                         life:progress, seed:id, angle:heading, quiet:reduceMotion,
                         crowded:cue.crowded || cue.secondary, exposure:opacity,
                         cool:cue.evolution == .skyguard, wave:fracture != .mine && fracture != .plasma)
        } else { detonation?.isHidden=true }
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
            drawFocus(at: origin, radius: cue.focusRadius, floor: groundScale, pixel: pixel, tint: tint,
                      opacity: max(0, 1 - progress * 2))
        case .lanceTarget,.orbitalStrike:
            drawOrbital(at:origin,radius:range,floor:groundScale,unit:pixel,time:progress,
                        warning:cue.style == .lanceTarget,quiet:reduceMotion,gain:opacity)
        case .thermalBurst: break
        case .cannonBurst:
            // The pressure sectors share the launch direction of the shell.
            break
        case .plasmaBurst:
            let impact = PlasmaBurst(center: origin, radius: range, floor: groundScale, progress: progress,
                                     seed: id, quiet: reduceMotion, crowded: cue.crowded)
            let boundary = ellipse(at: origin, radius: impact.wave, floor: groundScale)
            let halo = impact.fade * (cue.secondary ? 0.41 : 1)
            let blue = UIColor.iskra(0x49CFFF), white = UIColor.iskra(0xD6FCFF)
            paint(bed, boundary, stroke: blue.withAlphaComponent(0.27 * halo), width: 3.6 * pixel)
            paint(rim, boundary, stroke: white.withAlphaComponent(0.86 * halo), width: 1.15 * pixel)
            if !impact.facets.isEmpty {
                let bright = CGMutablePath(), cool = CGMutablePath()
                for shard in impact.facets {
                    bright.move(to: shard.foot)
                    bright.addLine(to: shard.left)
                    bright.addLine(to: shard.crest)
                    bright.closeSubpath()
                    cool.move(to: shard.foot)
                    cool.addLine(to: shard.right)
                    cool.addLine(to: shard.crest)
                    cool.closeSubpath()
                }
                paint(near, bright, fill: white.withAlphaComponent(impact.fade))
                paint(far, cool, fill: blue.withAlphaComponent(impact.fade))
            }
        case .missileBurst:
            drawMissileBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                             life: progress, seed: id, animated: !reduceMotion, evolution: cue.evolution,
                             crowded: cue.crowded, secondary: cue.secondary)
        case .mineBurst:
            drawMineBurst(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                          life: progress, animated: !reduceMotion)
        case .gravity(let anchored, let moving):
            let fade = moving || reduceMotion ? 1 : min(1, (1 - progress) * 7)
            drawGravity(at: origin, radius: range, floor: groundScale, pixel: pixel, tint: tint,
                        anchored: anchored, moving: moving, clock: clock, fade: fade, opacity: opacity)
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
        case .magnetField(let release):
            drawMagnetField(at: origin, radius: range, floor: groundScale, pixel: pixel, heading: CGFloat(heading),
                            life: progress, release: release, animated: !reduceMotion)
        case .fire:
            drawFire(at: origin, radius: range, floor: groundScale, pixel: pixel,
                     seed: CGFloat(id % 97), clock: clock, life: progress,
                     quiet:reduceMotion,crowded:cue.crowded,opacity:opacity)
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

    private func drawFocus(at center: CGPoint, radius: Double?, floor: CGFloat, pixel: CGFloat,
                           tint: UIColor, opacity: CGFloat) {
        guard let radius, radius > 0 else { return }
        let ring = ellipse(at: center, radius: CGFloat(radius), floor: floor)
        paint(near, ring, fill: tint.withAlphaComponent(0.10 * opacity), stroke: tint.withAlphaComponent(opacity), width: 1.65 * pixel)
    }

    private func drawOrbital(at p:CGPoint, radius:CGFloat, floor:CGFloat, unit:CGFloat, time:CGFloat,
                             warning:Bool, quiet:Bool, gain:CGFloat) {
        let violet = UIColor.iskra(0xAB80FF)
        let blue = UIColor.iskra(0x8ECFFF)
        let white = UIColor.iskra(0xF5F5FF)
        let field = ellipse(at:p,radius:radius,floor:floor)
        let light = ambient(color:violet)
        light.position=p
        let strength = quiet ? 0.48 : warning ? time*time : (1-time)*(1-time)
        let diameter = unit*(14+strength*(warning ? 30:102))
        light.size=CGSize(width:diameter,height:diameter)
        light.alpha = gain*strength*(warning ? 0.55:0.80)
        let sectors = CGMutablePath()
        let center = CGMutablePath()
        let flare = CGMutablePath()
        if warning {
            // Fixed perimeter, visible closing aperture and restrained white
            // bearings. No enemy-red markings within a friendly target area.
            paint(bed,field,fill:violet.withAlphaComponent(0.026+strength*0.044))
            paint(rim,field,stroke:violet.withAlphaComponent(0.30),width:0.88*unit)
            let t:CGFloat = quiet ? 0.65 : time
            for index in 0..<3 {
                let angle = CGFloat(index) * .pi*2/3 + 0.29
                let base = max(3*unit,(1-t)*radius*0.87)
                let end = min(radius,base+unit*7)
                for s in [-1,1] {
                    let a = angle+CGFloat(s)*0.24
                    sectors.addLines(between:[polar(p,end,a,floor),polar(p,base,angle,floor)])
                }
                let span = max(0.058,0.84*(1-t))
                for i in 0...10 {
                    let target = polar(p,radius,angle+span*CGFloat(i-5)/5,floor)
                    if i==0 { center.move(to:target) } else { center.addLine(to:target) }
                }
            }
            paint(near,sectors,stroke:white.withAlphaComponent(0.57+0.38*t),width:1.04*unit)
            paint(far,center,stroke:blue.withAlphaComponent(0.88),width:1.56*unit)
            if !quiet && t > 0.78 {
                let power = (t-0.78)/0.22
                let gap = unit*(1-power)*84
                let point = CGPoint(x:p.x,y:p.y+gap)
                let w = 3.35*unit*power
                let h = 104*unit
                flare.addLines(between:[point,CGPoint(x:p.x-w,y:point.y+22*unit),
                                        CGPoint(x:p.x,y:point.y+h),CGPoint(x:p.x+w,y:point.y+22*unit)])
                flare.closeSubpath()
                paint(face,flare,fill:white.withAlphaComponent(power*gain))
            }
        } else {
            // An almost vertical, tapering shaft. The impact fans out on
            // the floor while its leading edge dissolves into glancing slivers.
            let t = quiet ? 0.64:time
            let wave = 1-pow(1-t,3)
            let charge = max(0,1-t*2.35)
            let size = radius*(0.14+0.86*wave)
            paint(bed,field,fill:violet.withAlphaComponent(0.11*strength))
            paint(rim,ellipse(at:p,radius:size,floor:floor),stroke:blue.withAlphaComponent(1-t),
                  width:unit*(1.9-t))
            if !quiet {
                for i in 0..<8 {
                    let a = CGFloat(i) * .pi/4+0.29
                    let h = CGFloat(19+((i*33)%24))*unit*wave
                    let reach = size*(i.isMultiple(of:2) ? 0.74:0.50)
                    let base = polar(p,reach*wave,a,floor)
                    let end = polar(p,reach,a,floor)
                    let side = CGFloat(i.isMultiple(of:2) ? -1:1)*unit
                    sectors.addLines(between:[base,CGPoint(x:end.x+side*2.7,y:end.y+h*0.51),
                                               CGPoint(x:end.x,y:end.y+h)])
                    sectors.closeSubpath()
                }
                paint(near,sectors,fill:white.withAlphaComponent((1-t)*0.92))
                if charge>0 {
                    func column(_ path:CGMutablePath,_ w:CGFloat,_ h:CGFloat) {
                        path.addLines(between:[CGPoint(x:p.x-w,y:p.y),
                                               CGPoint(x:p.x-w*0.34,y:p.y+0.35*h),
                                               CGPoint(x:p.x,y:p.y+h),
                                               CGPoint(x:p.x+w*0.34,y:p.y+0.35*h),
                                               CGPoint(x:p.x+w,y:p.y)])
                        path.closeSubpath()
                    }
                    column(flare,12.6*charge*unit,unit*179)
                    column(center,6.6*charge*unit,unit*142)
                    paint(body,flare,fill:violet.withAlphaComponent(charge*gain))
                    paint(face,center,fill:white.withAlphaComponent(charge*gain))
                }
            }
        }
        let hub = warning ? 1.6+strength*1.6 : 1+strength*8
        paint(hot,polygon(at:p,radius:hub*unit,floor:0.82,sides:6),
              fill:white.withAlphaComponent(gain*(warning ? 0.76:1-time)))
    }

    private func drawGravity(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat, tint: UIColor,
                             anchored: Bool, moving: Bool, clock: CGFloat, fade: CGFloat, opacity: CGFloat) {
        guard radius > 1 else {return}
        let size=min(moving ? 27:22,max(7,radius*(moving ? 0.19 : 0.145)))
        let speed:CGFloat = anchored ? 0.53 : moving ? 0.83 : 0.71
        let lift=size*(anchored ? 0.28 : 0.70)
        let core=CGPoint(x:center.x,y:center.y+lift)
        let purple=UIColor.iskra(anchored ? 0x645BFF:0xA13DFF)
        let edge=UIColor.iskra(anchored ? 0xA9BAFF:0xD6A9FF)
        let strength=fade*opacity
        let lamp=ambient(color:purple)
        lamp.position=core
        lamp.alpha=0.87*strength
        lamp.size=CGSize(width:size*6.2,height:size*(anchored ? 3.2:4.45))
        paint(bed,ellipse(at:center,radius:radius,floor:floor),fill:purple.withAlphaComponent(0.048*fade))
        let limit=CGMutablePath(),field=CGMutablePath(),fast=CGMutablePath()
        let vanes=CGMutablePath(),white=CGMutablePath()
        // The outside arcs are fixed at the actual radius. An anchor has
        // four stationary hold-down sectors, while a roaming well precesses.
        let segments=anchored ? 4 : 7
        for i in 0..<segments {
            let a=CGFloat(i)*2*CGFloat.pi/CGFloat(segments) + (anchored ? 0.46:clock*0.14)
            let arc: CGFloat=anchored ? 0.91 : 0.57
            appendArc(limit,at:center,radius:radius,floor:floor,angle:a,span:arc)
            if anchored {
                appendArc(vanes,at:center,radius:radius*0.95,floor:floor,angle:a+0.21,span:0.49)
                for angle in [a,a+arc] {
                    limit.move(to:polar(center,radius,angle,floor))
                    limit.addLine(to:polar(center,radius*0.963,angle,floor))
                }
            }
        }
        let count = anchored ? 8 : moving ? 10 : 7
        for i in 0..<count {
            let k=CGFloat(i)
            let t=fraction(clock*speed+k*0.618)
            let head=anchored ? CGFloat.pi*0.25*k + 0.12 : 2*CGFloat.pi*k/CGFloat(count)
            func point(_ q:CGFloat,_ lateral:CGFloat=0) -> CGPoint {
                let fall=(1-q)*(1-0.44*q)
                let reach=1.03*size+(radius*0.947-1.03*size)*fall
                let a = head + (anchored ? q*q*0.31 : 0.12*q+q*q*2.88)
                let y=lift*q*q
                return CGPoint(x:center.x+cos(a)*(reach+lateral),
                               y:center.y+sin(a)*(reach+lateral)*floor + y)
            }
            let strength=sin(t * .pi)
            let l=0.05+0.135*strength
            for j in 0...8 {
                let q=max(0,t-l+CGFloat(j)*l/8)
                if j==0 {field.move(to:point(q))} else {field.addLine(to:point(q))}
                if j==5 {fast.move(to:point(q))}
                if j>5 {fast.addLine(to:point(q))}
            }
            if strength>0.23 {
                let p=point(t), a=point(t-0.037), b=point(t-0.076)
                let dx=p.x-b.x,dy=p.y-b.y
                let width=min(2.7*pixel,size*0.125)*strength/max(1,hypot(dx,dy))
                let normal=CGPoint(x:dy*width,y:-dx*width)
                appendPolygon(white,[p,CGPoint(x:a.x+normal.x,y:a.y+normal.y),b,
                                     CGPoint(x:a.x-normal.x*0.51,y:a.y-normal.y*0.51)])
            }
        }
        paint(rim,limit,stroke:tint.withAlphaComponent(fade*(anchored ? 0.53:0.31)),width:pixel*0.98)
        paint(far,field,stroke:purple.withAlphaComponent(0.47*fade),width:pixel*1.72)
        paint(near,fast,stroke:edge.withAlphaComponent(0.86*fade),width:pixel)
        let depth:CGFloat=anchored ? floor:0.69
        let iris=polygon(at:core,radius:size,floor:depth,sides:anchored ? 8:12,angle:anchored ? .pi/8:clock*0.72)
        paint(body,iris,fill:UIColor.iskra(0x030615).withAlphaComponent(0.88*strength),
              stroke:tint.withAlphaComponent(0.91*strength),width:1.04*pixel)
        for i in 0..<(anchored ? 4:3) {
            let a=CGFloat(i)*(anchored ? .pi*0.5 : .pi*2/3)+(anchored ? -0.5:clock*2)
            let r=size*(anchored ? 1.37 : 1.34+0.07*sin(3*clock+CGFloat(i)))
            appendArc(vanes,at:core,radius:r,floor:depth,angle:a,span:anchored ? 1:1.53)
            if !anchored {
                appendArc(vanes,at:core,radius:r*0.89,floor:depth,angle:a+1.0,span:0.54)
            }
        }
        paint(face,vanes,stroke:edge.withAlphaComponent(0.80*strength),width:1.43*pixel)
        paint(hot,white,fill:UIColor.iskra(0xFCF4FF).withAlphaComponent(strength))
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
                                 life: CGFloat, release: Bool, animated: Bool) {
        let age = animated ? life : 0.6
        let travel = 1 - (1 - age) * (1 - age)
        let fade = (1 - life) * (release ? 0.95 : 0.64)
        let reach = radius * (release ? 0.28 + travel * 0.72 : 1 - travel * 0.70)
        let count = release ? 8 : 6
        let span = 2 * CGFloat.pi / CGFloat(count)
        let along: CGFloat = release ? 1 : -1
        let positive = CGMutablePath(), negative = CGMutablePath(), marks = CGMutablePath()
        for index in 0..<count {
            let angle = heading + CGFloat(index) * span + along * travel * 0.56
            let path = index.isMultiple(of: 2) ? positive : negative
            path.move(to: polar(center, reach, angle, floor))
            for step in 1...7 {
                let t = CGFloat(step) / 7
                let turn = angle + span * t * 0.77
                let bias = reach * (1 - along * 0.11 * t)
                path.addLine(to: polar(center, bias, turn, floor))
            }
            appendArc(marks, at: center, radius: reach, floor: floor, angle: angle, span: 0.16)
        }
        paint(rim, positive, stroke: .iskra(0xB293FF).withAlphaComponent(fade), width: 2.4 * pixel)
        paint(far, negative, stroke: .iskra(0x70D5FF).withAlphaComponent(fade), width: 2.4 * pixel)
        paint(near, marks, stroke: .iskra(0xDCEFFF).withAlphaComponent(fade), width: pixel)
    }

    /// Residual fire is a low ribbon on the ground, built from the same
    /// angular orange mantle and hot split ridge as the arm and twin jets.
    /// Seven batched paths and a falloff per whole patch, not per flame.
    private func drawFire(at center: CGPoint, radius: CGFloat, floor: CGFloat, pixel: CGFloat,
                          seed: CGFloat, clock: CGFloat, life: CGFloat, quiet: Bool, crowded: Bool, opacity: CGFloat) {
        let age=quiet ? CGFloat(0.5) : life
        let lift=min(1,age*8.6+0.12)
        let fade=min(1,(1-life)*4.3)
        let brightness=fade*(0.66+0.34*opacity)*(crowded ? 0.88:1)
        let pressure=lift*min(1,(1-age)*3.2)
        let r=min(radius,54*pixel)
        let glow=ambient(color: .iskra(0xFF570F))
        glow.position=CGPoint(x:center.x,y:center.y+5*pixel)
        glow.size=CGSize(width:2.66*radius,height:1.75*radius)
        glow.alpha=brightness*opacity*(0.56+0.06*sin(clock*8+seed))
        paint(bed,ellipse(at:center,radius:radius,floor:floor),fill: .iskra(0xD73B08).withAlphaComponent(0.105*fade),
              stroke:.iskra(0xFF9046).withAlphaComponent(0.29*fade),width:0.72*pixel)
        let coals=CGMutablePath(),dark=CGMutablePath(),orange=CGMutablePath(),lit=CGMutablePath()
        let flux=CGMutablePath(),sparks=CGMutablePath()
        let count = crowded ? 4 : radius>42 ? 7 : 5
        let wind=0.11+0.24*sin(seed*1.742)+0.085*sin(clock*5.6)
        for i in 0..<count {
            let k=CGFloat(i)
            let a=seed*0.83+k*2.39996323
            let reach=r*(i==0 ? 0.11 : 0.40+0.22*sin(a*5))
            let x=center.x+reach*cos(a)
            let y=center.y+reach*floor*sin(a)
            let rolls=clock*(1.59+0.16*cos(k))+a
            let wave=sin(rolls*2*CGFloat.pi)
            let height=r*(0.44+0.19*sin(rolls*4.4)+0.07*wave)*(i==0 ? 1.26:0.86)*(0.46+0.54*pressure)
            let width=r*(0.095+0.043*wave+0.035*pressure)
            let lean=wind*height
            let flick=width*(0.31+0.87*cos(rolls*5.7))
            func p(_ side: CGFloat, _ up: CGFloat) -> CGPoint {
                let bend=flick * up * (2*up-1)
                return CGPoint(x:x+width*side+lean*up+bend,y:y+height*up)
            }
            appendPolygon(coals,[p(-1.6,-0.05),p(-0.3,-0.20),p(1.7,-0.03),p(0,0.12)])
            appendPolygon(dark,[p(-1.12,-0.05),p(-0.72,0.51),p(-0.96,0.68),p(-0.38,0.59),
                                p(-0.30,1.14),p(0.46,0.66),p(0.91,0.82),p(0.74,0.38),p(1.21,0.15),p(0.46,-0.10)])
            appendPolygon(orange,[p(-0.94,0.03),p(-0.54,0.28),p(-0.81,0.52),p(-0.26,0.39),
                                  p(-0.32,1.02),p(0.30,0.45),p(0.63,0.62),p(0.53,0.22),p(0.91,0.05),p(0,-0.11)])
            appendPolygon(lit,[p(-0.54,0),p(-0.18,0.23),p(-0.34,0.40),p(0.01,0.35),p(-0.09,0.69),
                               p(0.37,0.25),p(0.55,0.08),p(0.12,-0.07)])
            appendPolygon(flux,[p(-0.31,0),p(0.02,0.33),p(0.16,0.06),p(0.39,0.01)])
            if !quiet {
                let u=fraction(rolls)
                let d=u*(2-u)
                let h=0.72+u*0.74
                let l=cos(rolls*2)*0.45
                sparks.move(to:p(l,h))
                sparks.addLine(to:p(l-0.18*(1-d),h+0.21*(1-d)))
            }
        }
        paint(rim,coals,fill:.iskra(0xD84512).withAlphaComponent(0.53*brightness))
        paint(far,dark,fill:.iskra(0xCB280D).withAlphaComponent(0.71*brightness))
        paint(body,orange,fill:.iskra(0xFF7016).withAlphaComponent(0.88*brightness))
        paint(face,lit,fill:.iskra(0xFFBE39).withAlphaComponent(0.96*brightness))
        paint(hot,flux,fill:.iskra(0xFFFAE3).withAlphaComponent(brightness))
        paint(near,sparks,stroke:.iskra(0xFFD577).withAlphaComponent(0.85*brightness),width:0.97*pixel)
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
                                  life: CGFloat, seed: Int, animated: Bool, evolution: EvolutionID?, crowded: Bool, secondary: Bool) {
        let bloom = RocketBloom(center: center, radius: radius, floor: floor, seed: seed, progress: life,
                                evolution: evolution, quiet: !animated, crowded: crowded)
        let fade = max(0, 1 - life * (secondary ? 2.67 : 1.65))
        let gold = UIColor.iskra(bloom.mainTint)
        let second = UIColor.iskra(bloom.secondTint)
        let primary = CGMutablePath(), delayed = CGMutablePath(), tips = CGMutablePath()
        for star in bloom.stars {
            let line = star.delayed ? delayed : primary
            line.move(to: star.tail)
            line.addQuadCurve(to: star.head, control: star.middle)
            let r = (star.delayed ? 0.92 : 1.2) * pixel
            let p = star.head
            tips.move(to: CGPoint(x: p.x-r, y: p.y))
            tips.addLine(to: CGPoint(x: p.x, y: p.y+r*1.35))
            tips.addLine(to: CGPoint(x: p.x+r, y: p.y))
            tips.addLine(to: CGPoint(x: p.x, y: p.y-r*1.35))
            tips.closeSubpath()
        }
        // Three paths regardless of star count. The warning mask attenuates
        // the crown, including its white tips, before reducing the hot core.
        paint(bed, ellipse(at: center, radius: radius, floor: floor),
              stroke: tint.withAlphaComponent((secondary ? 0.08 : 0.19) * fade), width: 1.02 * pixel)
        rim.blendMode = .add
        far.blendMode = .add
        near.blendMode = .add
        paint(rim, primary, stroke: gold.withAlphaComponent(0.91 * bloom.alpha), width: 1.51 * pixel)
        paint(far, delayed, stroke: second.withAlphaComponent(0.94 * bloom.alpha), width: 1.29 * pixel)
        paint(near, tips, fill: UIColor.white.withAlphaComponent(bloom.alpha))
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

/// One colour pass per material, independent of the number of shards.
/// Only the footprint lies on the floor. Flying shards have their own
/// ballistic height. This node is reused for every sample of the event.
@MainActor
final class DetonationArt: SKNode {
    static let bloom: SKTexture = {
        let options=UIGraphicsImageRendererFormat()
        options.scale=1
        options.opaque=false
        let image=UIGraphicsImageRenderer(size:CGSize(width:96,height:96),format:options).image { painter in
            let stops:[CGFloat]=[1,0.70,0.29,0.082,0]
            let inks:[CGFloat]=stops.flatMap { [1,1,1,$0] }
            guard let gradient=CGGradient(colorSpace:CGColorSpaceCreateDeviceRGB(),colorComponents:inks,
                                         locations:[0,0.14,0.33,0.62,1],count:5) else { return }
            let p=CGPoint(x:48,y:48)
            painter.cgContext.drawRadialGradient(gradient,startCenter:p,startRadius:0,
                                                 endCenter:p,endRadius:48,options:[])
        }
        let tex=SKTexture(image:image)
        tex.filteringMode = .linear
        return tex
    }()
    private let light=SKSpriteNode(texture:DetonationArt.bloom)
    private var throat: SKSpriteNode?
    private let edge=SKShapeNode()
    private let mantle=SKShapeNode()
    private let facets=SKShapeNode()
    private let flash=SKShapeNode()

    override init() {
        super.init()
        name="impact-facets"
        light.blendMode = .add
        light.colorBlendFactor=1
        addChild(light)
        for (i,node) in [edge,mantle,facets,flash].enumerated() {
            node.lineJoin = .round
            node.lineCap = .round
            node.zPosition=CGFloat(i+1)*0.0005
            node.lineWidth=0
            node.blendMode = .add
            addChild(node)
        }
        // Solid planes keep their own hue. Only the atmosphere and the
        // small centre add light, so two shells cannot bleach a whole group.
        mantle.blendMode = .alpha
        facets.blendMode = .alpha
    }
    required init?(coder:NSCoder) { nil }

    func sample(_ style:RadiantBurst.Style, at origin:CGPoint, radius:CGFloat, floor:CGFloat,
                life:CGFloat, seed:Int, angle:Double, quiet:Bool, crowded:Bool, exposure:CGFloat,
                cool:Bool=false, wave:Bool=true) {
        let event=RadiantBurst(center:origin,radius:radius,floor:floor,progress:life,heading:angle,
                               seed:seed,style:style,quiet:quiet,crowded:crowded)
        isHidden=event.fade <= 0.001
        guard !isHidden else { return }
        let cold = cool || style == .plasma
        let hostile = style == .electric
        let envelope: UIColor = hostile ? .iskra(0xCF2079) : cold ? .iskra(0x128EE7) :
            .iskra(style == .breakdown ? 0xFB4330 : 0xFF4814)
        let hot: UIColor = hostile ? .iskra(0xFF86CC) : cold ? .iskra(0x64ECFF) :
            .iskra(style == .mine ? 0xFFE186 : 0xFFB63F)
        let white: UIColor = hostile ? .iskra(0xFFF1FA) : cold ? .iskra(0xE2FCFF) : .iskra(0xFFF9CE)
        let wreck = style == .breakdown
        let thermal = !quiet && !wreck && !hostile && style != .plasma
        let strength: CGFloat = wreck ? (crowded ? 0.48 : 0.64) : 1
        let accent = strength * event.emission * (0.25 + 0.75 * exposure)
        let spread = (thermal ? 3.2 : 2)*event.glowRadius
        light.position=event.origin
        light.color = hostile ? .iskra(0xFF2569) : cold ? .iskra(0x419DFF) : .iskra(0xFF771D)
        let halo = thermal ? (event.flash*0.23 + event.emission*0.91) : (event.flash*0.45 + event.emission*0.58)
        light.alpha = min(1,strength * exposure * halo)
        if thermal && !crowded && life < 0.79 {
            let lens = throat ?? SKSpriteNode(texture:DetonationArt.bloom)
            if throat == nil {
                lens.blendMode = .add
                lens.colorBlendFactor = 1
                lens.zPosition = 0.0019
                addChild(lens)
                throat = lens
            }
            lens.isHidden = false
            lens.position = event.origin
            lens.color = cool ? .iskra(0x54C7FF) : .iskra(0xFF9729)
            lens.alpha = max(0, (0.79-life)*1.17) * exposure
            let diameter = event.glowRadius*(0.6+life)
            lens.size = CGSize(width:diameter,height:diameter*0.92)
        } else {
            throat?.isHidden = true
        }
        light.size=CGSize(width:spread,height:spread*0.88)
        edge.isHidden = !wave || event.wave<0.7
        if !edge.isHidden {
            let r=event.wave
            let arcs=CGMutablePath()
            let angle=CGFloat(seed%113)*0.236
            // The ring follows the projected blast on the ground, with
            // its brightest sectors perpendicular to the shot.
            for i in 0..<4 {
                let t=angle + CGFloat(i) * .pi / 2
                for j in 0...8 {
                    let a=t+CGFloat(j)*(0.15-0.09*life)
                    let p=CGPoint(x:origin.x+cos(a)*r,y:origin.y+sin(a)*r*floor)
                    if j == 0 { arcs.move(to:p) } else { arcs.addLine(to:p) }
                }
            }
            edge.path=arcs
            edge.fillColor = .clear
            edge.strokeColor=hot.withAlphaComponent(exposure*event.fade*max(0,0.71-life))
            edge.lineWidth=(1.34-0.52*life)
        }
        let body=CGMutablePath(),lit=CGMutablePath(),core=CGMutablePath()
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            CGPoint(x:a.x+(b.x-a.x)*t, y:a.y+(b.y-a.y)*t)
        }
        func draw(_ lance: RadiantBurst.Lance, particle: Bool) {
            if thermal {
                // Debris overtakes the flame. Its hot edge points away from
                // the impact and cools toward the foot of the streak.
                let scale: CGFloat = particle ? (style == .reactor ? 1.53 : 1.21) : 1
                let foot = mix(event.origin, lance.foot, scale)
                let tip = mix(event.origin, lance.tip, scale)
                let spine = mix(event.origin, lance.spine, scale)
                let left = mix(spine,mix(event.origin, lance.left, scale),particle ? 0.89 : 0.66)
                let right = mix(spine,mix(event.origin, lance.right, scale),particle ? 0.81 : 0.49)
                body.addLines(between:[foot,left,tip,right])
                body.closeSubpath()
                lit.addLines(between:[foot,mix(left,spine,0.21),tip,mix(right,spine,0.48)])
                lit.closeSubpath()
                let front = particle ? tip : mix(spine,tip,0.27)
                core.addLines(between:[foot,mix(left,spine,0.59),front,mix(right,spine,0.72)])
                core.closeSubpath()
                return
            }
            let root=lance.foot, left=lance.left, right=lance.right
            body.move(to:root)
            body.addLine(to:left)
            body.addLine(to:lance.tip)
            body.addLine(to:right)
            body.closeSubpath()
            lit.move(to:root)
            lit.addLine(to:left)
            lit.addLine(to:lance.tip)
            lit.addLine(to:lance.spine)
            lit.closeSubpath()
            core.move(to:root)
            core.addLine(to:left)
            core.addLine(to:particle ? lance.tip:lance.spine)
            core.addLine(to:right)
            core.closeSubpath()
        }
        if wreck {
            // A cooling plate tumbles end over end. With many simultaneous
            // kills this is a glancing reflection, not another white flash.
            for (i,piece) in event.fragments.enumerated() {
                let v = piece.tip
                let h = piece.spine
                let phi = 7 * life + CGFloat((i * 13 + seed % 11) % 37)
                let length = min(3.9, event.glowRadius * 0.124) * (1 - 0.65 * life)
                let dx = length * cos(phi)
                let dy = length * sin(phi)
                let a = CGPoint(x:h.x-dx, y:h.y-dy)
                let b = CGPoint(x:h.x+dx*0.05-dy*0.58, y:h.y+dy*0.05+dx*0.58)
                let c = CGPoint(x:h.x+dx, y:h.y+dy)
                let d = CGPoint(x:h.x+dy*0.42, y:h.y-dx*0.42)
                body.addLines(between:[a,b,c,d])
                body.closeSubpath()
                lit.addLines(between:[a,b,c])
                lit.closeSubpath()
                if i < 2 { core.addLines(between:[h,b,v]); core.closeSubpath() }
            }
        } else {
            // The base stays attached to the hot gas until the vent necks
            // down. The trailing half is a thin tongue, never a floating tile.
            for (i, pocket) in event.pockets.enumerated() {
                let v = CGFloat(abs((seed % 197 + i * 31) % 17)) / 16
                let t = min(1, max(0, (life-0.18-v*0.19)/0.58))
                let collapse = t*t*(3-2*t)
                let pivot = mix(event.origin, pocket.foot, 0.58 + 0.42*collapse)
                let axis = mix(pocket.crest, pocket.left, v*0.26)
                let heel = mix(pivot, pocket.heel, 1-collapse*0.72)
                let left = mix(axis, pocket.left, 0.85-collapse*0.68)
                let right = mix(axis, pocket.right, 0.86-collapse*0.62)
                let tip = mix(pivot, axis, 0.91 + v*0.36)
                let toe = mix(pivot, pocket.toe, 1-collapse*0.84)
                let vent = mix(pivot, tip, 0.29+0.28*v-0.09*collapse)
                let notch = mix(vent, left, 0.38)
                let corner = mix(left, tip, 0.29)
                body.addLines(between:[pivot,heel,left,corner,tip,right,toe])
                body.closeSubpath()
                lit.addLines(between:[pivot,heel,notch,corner,tip,vent,mix(vent,toe,0.57)])
                lit.closeSubpath()
                if life < 0.58 {
                    core.addLines(between:[pivot,mix(heel,vent,0.6),mix(vent,tip,v*0.25),mix(toe,vent,0.49)])
                    core.closeSubpath()
                }
            }
            for item in event.petals { draw(item,particle:false) }
            for item in event.fragments { draw(item,particle:true) }
        }
        let hub: CGFloat = event.glowRadius * (wreck ? 0.064 * event.flash :
            thermal ? (0.156*event.flash + 0.08*max(0,1-life*1.78)) : (0.036 + 0.15*event.flash))
        if hub>0.1 {
            for j in 0...7 {
                let a=CGFloat(j)*(.pi*2/7)
                let p=CGPoint(x:event.origin.x+cos(a)*hub,y:event.origin.y+sin(a)*hub*0.81)
                if j==0 {core.move(to:p)} else {core.addLine(to:p)}
            }
            core.closeSubpath()
        }
        mantle.path=body
        mantle.fillColor = envelope.withAlphaComponent(accent * 0.96)
        mantle.strokeColor = hot.withAlphaComponent(accent * (wreck ? 0.63 : 0.33))
        mantle.lineWidth = wreck ? 0.65 : 0.47
        facets.path = lit
        facets.fillColor = hot.withAlphaComponent(accent * (thermal ? 0.83 : 0.93))
        flash.path = core
        let burn: CGFloat = wreck ? 0.26 : min(1, event.flash + (thermal ? 0.55 : 0.66)*event.emission)
        flash.fillColor = white.withAlphaComponent(burn * (0.35 + 0.65 * exposure) * event.fade)
    }
}
