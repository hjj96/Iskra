import Foundation

/// Reactions sampled at display time. These do not change aim, hit boxes
/// or projectile damage. Each mount retains one trigger, even on a minigun.
public struct ChassisDynamics: Sendable {
    public struct Articulation: Equatable, Sendable {
        public var pitch = 0.0
        public var bank = 0.0
        public var left = Joint()
        public var right = Joint()
        public init() {}

        public struct Joint: Equatable, Sendable {
            public var shoulder = 0.0
            public var elbow = 0.0
            public init() {}
        }
    }

    private struct Strike: Sendable {
        let start: Double
        let strength: Double
        let decay: Double

        func sample(_ time: Double) -> Double {
            let t = (time-start)/decay
            guard t > 0, t < 1 else { return 0 }
            func ease(_ x: Double) -> Double { x*x*(3-2*x) }
            // Accelerate into the shoulder, return past neutral, settle.
            if t < 0.16 { return strength * ease(t/0.16) }
            if t < 0.71 { return strength * (1-1.11*ease((t-0.16)/0.55)) }
            return -0.11 * strength * (1-ease((t-0.71)/0.29))
        }
    }
    private var strikes = [MountSlot:Strike]()
    public init() {}

    public mutating func record(_ signal: WeaponMountSignal, at time: Double) {
        let start = signal.startedAt
        guard start.isFinite, start <= time, time-start < 0.36,
              start > (strikes[signal.slot]?.start ?? -.infinity) else { return }
        let power: Double
        switch signal.action {
        case .recoil:
            power = switch signal.weapon {
            case .cannon: 1
            case .grenadeLauncher, .rail: 0.85
            case .blaster: 0.57
            case .beltgun: 0.31
            default: 0.46
            }
        case .ignite: power = 0.42
        case .reloadTube: power = 0.58
        default: return
        }
        strikes[signal.slot] = Strike(start: start, strength: power, decay: 0.135 + power*0.215)
    }

    public func pose(at time: Double, phase: Double, weight: Double, build: ChassisBuild,
                     loadout: RobotLoadout, reduced: Bool = false) -> Articulation {
        var result = Articulation()
        guard !reduced, time.isFinite, phase.isFinite, weight.isFinite else { return result }
        let step = (phase.truncatingRemainder(dividingBy: 1) * 2) * Double.pi
        let travel = min(1,max(0,weight))
        let gait: Double = switch build[.legs].branch {
        case .a: 0.20
        case .c: 0.52
        case .g: 0.36
        default: build.hovers ? 0.23 : 1
        }
        let suspension = travel*gait
        let heavy = build.hasBranch(.arms,.a) || build.hasBranch(.arms,.e)
        let swing = cos(step+0.27)*suspension
        var left = 0.0, right = 0.0, center = 0.0
        for (port,hit) in strikes {
            let value = hit.sample(time)
            switch port {
            case .armL: left += value
            case .armR: right += value
            case .shL: left += value * 0.43
            case .shR: right += value * 0.43
            case .chest,.back: center += value
            }
        }
        let impulse = max(-0.2,min(1.35,left+right+center))
        let idle = sin(time*2.9)*(1-travel)
        result.pitch = travel*(build.hovers ? 0.118 : 0.043)
            + sin(2*step-0.5)*0.043*suspension + 0.013*idle - 0.095*impulse
        result.bank = 0.046*swing + max(-0.065,min(0.065,0.051*(left-right)))
        func arm(_ slot: MountSlot, _ sign: Double, _ force: Double) -> Articulation.Joint {
            var joint = Articulation.Joint()
            let action = sign*swing*(loadout[slot] == nil ? (heavy ? 0.18:0.31) : 0.096)
            let kick = max(-0.2,min(force,1))
            joint.shoulder = action + idle*0.021 - 0.26*kick
            // A carried weapon counter-rotates around its elbow so the
            // muzzle stays level during a step, then rises on recoil.
            let steadiness = loadout[slot] == nil ? 0.24 : 0.94
            joint.elbow = -action*steadiness - 0.014*idle + 0.375*kick
            return joint
        }
        result.left = arm(.armL,1,left)
        result.right = arm(.armR,-1,right)
        return result
    }
}
