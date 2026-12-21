import Foundation

/// A short-lived reflection on the actual metal. Positions are in arena
/// coordinates, before the screen projection. The magnitude never grows with
/// the number of copies of a gun. A pair of flamethrowers still leaves the
/// visor and the unlit side of a helmet legible.
public struct ArmorLight: Equatable, Sendable {
    public static let unlit = ArmorLight()
    public fileprivate(set) var direction = SIMD3<Double>(0,-1,0)
    public fileprivate(set) var tint = SIMD3<Double>.zero
    public fileprivate(set) var power = 0.0
    public fileprivate(set) var pitch = 0.0
    public fileprivate(set) var push = SIMD2<Double>.zero

    public func exposure(on n: SIMD3<Double>) -> Double {
        let c = max(0,min(1,n.x*direction.x+n.y*direction.y+n.z*direction.z))
        return power * (0.125 + 0.355*c + 0.52*c*c*c)
    }

    /// The upper body rocks once around the point of support. A contact, the
    /// light ports and the weapon are all transformed with the same rotation.
    public func recoil(_ p: SIMD3<Double>) -> SIMD3<Double> {
        guard pitch != 0 else { return p }
        let along = push.x*p.x + push.y*p.y
        let travel = along*(cos(pitch)-1) + p.z*sin(pitch)
        return SIMD3(p.x+travel*push.x, p.y+travel*push.y, p.z*cos(pitch)-along*sin(pitch))
    }
}

/// A bounded set of emitters from visible combat events. A beam lights the
/// surface nearest its segment. A muzzle blast or shell lights a single point.
/// Predictions and delayed links emit no light before the event actually fires.
public struct CombatLighting: Sendable {
    public static let capacity = 14
    private struct Source: Sendable {
        let origin: SIMD2<Double>
        let span: SIMD2<Double>
        let inverseLengthSquared: Double
        let height: Double
        let inverseRangeSquared: Double
        let rgb: SIMD3<Double>
        let amplitude: Double
    }

    private var sources: [Source] = []
    public var count: Int { sources.count }
    public init() {}

    public mutating func update(_ effects: [WeaponEffectState], time: Double, quiet: Bool) {
        sources.removeAll(keepingCapacity:true)
        guard time.isFinite else { return }
        for effect in effects.reversed() {
            let age = time - effect.time
            guard age >= 0, age < effect.duration else { continue }
            let t = age/effect.duration
            let direction = SIMD2(cos(effect.heading),sin(effect.heading))
            var origin = SIMD2(effect.position.x,effect.position.y)
            var span = SIMD2<Double>.zero
            let reach: Double, brightness: Double
            var height = 16.0
            switch effect.kind {
            case .blast:
                reach = min(158,max(66,effect.radius*1.6+37))
                brightness = (effect.secondaryBurst ? 0.48 : 0.92)*(1-t)*(1-t)
                height = 36
            case .impact:
                reach = effect.weapon == .cannon ? 78 : 48
                brightness = 0.63*(1-t)*(1-t)
            case .arc, .beam:
                span = SIMD2(effect.target.x,effect.target.y)-origin
                let heat = effect.weapon == .flamer
                reach = heat ? 62 : effect.kind == .arc ? 53 : 42
                height = heat ? 25 : 17
                // Keep a little distance from the turntable. The first
                // reflection of a mounted beam is ahead of the actual arm.
                if effect.usesMountedOrigin {
                    let advance = min(0.5, 14/max(1,hypot(span.x,span.y)))
                    origin += span*advance
                    span *= 1-advance
                }
                let sustain = heat ? 0.52 : effect.weapon == .cryo ? 0.39 : 0.66
                brightness = sustain*min(1,(1-t)*(heat ? 3.2 : 1.65))
            case .shot:
                if age >= 0.115 { continue }
                origin += direction*9
                reach = effect.weapon == .cannon ? 74 : 47
                brightness = (effect.weapon == .beltgun ? 0.31 : 0.48)*min(1-t,1-age/0.115)
            default:
                continue
            }
            guard brightness >= 0.01, origin.x.isFinite, origin.y.isFinite, span.x.isFinite, span.y.isFinite,
                  reach.isFinite, reach > 0 else { continue }
            let color: SIMD3<Double>
            switch effect.weapon {
            case .flamer, .missiles, .cannon, .grenadeLauncher, .mines: color = SIMD3(1,0.44,0.13)
            case .beltgun, .saw, .shock: color = SIMD3(1,0.72,0.32)
            case .cryo: color = SIMD3(0.24,0.90,1)
            case .arc, .volt, .magnet, .gravity: color = SIMD3(0.58,0.57,1)
            case .drones, .nanites: color = SIMD3(0.31,1,0.72)
            default: color = SIMD3(0.24,0.77,1)
            }
            let length = span.x*span.x + span.y*span.y
            sources.append(Source(origin:origin,span:span,inverseLengthSquared:length>0.01 ? 1/length:0,
                                  height:height,inverseRangeSquared:1/(reach*reach),rgb:color,
                                  amplitude:brightness*(quiet ? 0.29 : 1)))
            if sources.count == Self.capacity { break }
        }
    }

    public func sample(at p: Vector2, pilot: Bool = false) -> ArmorLight {
        guard !sources.isEmpty else { return .unlit }
        let point = SIMD2(p.x,p.y)
        var peak = 0.0, sum = 0.0
        var energy = SIMD3<Double>.zero, axis = SIMD3<Double>.zero
        for lamp in sources {
            let d = point-lamp.origin
            let t = (d.x*lamp.span.x+d.y*lamp.span.y)*lamp.inverseLengthSquared
            let delta = lamp.span*min(1,max(0,t))-d
            let dd = delta.x*delta.x+delta.y*delta.y
            let falloff = 1-dd*lamp.inverseRangeSquared
            guard falloff > 0 else { continue }
            let weight = lamp.amplitude*falloff*falloff
            guard weight > 0.012 else { continue }
            let w = weight*weight
            let axisWeight = w/sqrt(dd+lamp.height*lamp.height)
            peak = max(peak,weight)
            sum += w
            energy += lamp.rgb*w
            axis += SIMD3(delta.x,delta.y,lamp.height)*axisWeight
        }
        guard sum > 0 else { return .unlit }
        let length = sqrt(axis.x*axis.x+axis.y*axis.y+axis.z*axis.z)
        var result = ArmorLight()
        result.tint = energy/sum
        result.direction = axis/max(length,1e-8)
        result.power = min(pilot ? 0.32 : 0.52,peak*(pilot ? 0.51 : 0.78))
        return result
    }
}

/// This impulse belongs to a visible hull. No counts, timers or random
/// numbers in the battle change, including in an old replay.
public struct ArmorImpact: Sendable {
    private var lastHealth: Double?
    private var hitTime = -Double.infinity
    private var amount = 0.0
    private var direction = SIMD2<Double>.zero
    public init() {}

    public mutating func sample(light: ArmorLight, at t: Double, health: Double, maximum: Double,
                                towardsPilot vector: Vector2, quiet: Bool) -> ArmorLight {
        let lost = (lastHealth ?? health)-health
        lastHealth = health
        let fraction = lost/max(1,maximum)
        if fraction > 0, t-hitTime > (fraction >= 0.06 ? 0.105 : 0.22) {
            amount = min(1,0.27+sqrt(fraction)*1.12)
            hitTime = t
            let d = hypot(vector.x,vector.y)
            direction = d > 0.001 ? SIMD2(vector.x/d,vector.y/d) : SIMD2(0,-1)
        }
        let age = t-hitTime
        guard age >= 0, age < 0.195 else { return light }
        let release = max(0,1-age/0.144)
        let strength = amount*release*release*(quiet ? 0.20 : 1)
        var result = light
        if strength > 0.002 {
            // Light the strip of damaged plating while retaining its normal.
            if light.power < 0.045 {
                result.tint = SIMD3(1,0.75,0.46)
                result.direction = SIMD3(direction.x*0.8,direction.y*0.8,0.6)
            } else {
                result.tint += (SIMD3(repeating:1)-light.tint)*(0.35*strength)
            }
            result.power = min(0.69,light.power+0.58*strength)
        }
        if !quiet {
            let s = age/0.195
            result.pitch = 0.105*amount*sin(s*4.85)*(1-s)
            result.push = -direction
        }
        return result
    }
}
