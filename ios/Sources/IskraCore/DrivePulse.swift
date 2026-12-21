import Foundation

/// A display-only sample of the overdrive release. Negative ages are
/// pre-ignition. The outside edge appears at the same instant, and with the
/// same radius, as the knockback. No lingering hit after the wave passes.
public struct DrivePulse: Sendable, Equatable {
    public static let warmup = 0.55
    public static let cooldown = 0.49
    public let time: Double
    public let quiet: Bool
    public let energy: Double
    public let charge: Double
    public let wave: Double
    public let radius: Double
    public let crest: Double

    public init?(age: Double, quiet: Bool) {
        guard age.isFinite, age >= -Self.warmup, age < Self.cooldown else { return nil }
        time = age
        self.quiet = quiet
        let up = min(1,max(0,1+age/Self.warmup))
        let down = min(1,max(0,age/Self.cooldown))
        charge = up*up*(3-2*up)
        wave = 1 - pow(1-down,3)
        energy = charge * (1-down*down*(3-2*down))
        radius = PrototypeOverdrive.activationPulse.radius
        crest = age < 0 ? 0 : (quiet ? radius : radius * (0.13+0.87*wave))
    }

    /// The intake accelerates first. A small delay per vane makes the
    /// outward release feel sequential without drifting the damage clock.
    public func stroke(index: Int, blades: Int) -> (angle: Double, tail: Double, nose: Double, opacity: Double)? {
        guard !quiet, index >= 0, index < blades, blades > 0 else { return nil }
        let offset = Double(index) * 2 * .pi / Double(blades)
        let stagger = 0.11*Double((index%5)*3%5)/4
        if time < 0 {
            let t = min(1,max(0,(charge-stagger)/(1-stagger)))
            guard t > 0, t < 1 else { return nil }
            let tail = radius * (0.77 - 0.60*t*t)
            let reach = radius * (0.65 - 0.59*t)
            return (offset + 0.84*t, tail, reach, sin(t * .pi))
        }
        let t = min(1,max(0,(wave-stagger)/(1-stagger)))
        guard t > 0,t < 1 else { return nil }
        let reach = crest * (0.91-stagger)
        return (offset + 0.84 + 0.27*t, max(0,reach*(0.12+0.88*t*t)), reach, 1-t*t)
    }
}

/// Duration and intensity of an individual hazardous footprint, independent
/// of the surrounding footprints. Breaking a chain never restarts its neighbours.
public struct TrailHeat: Equatable, Sendable {
    public static let hotLifetime = 1.7
    public static let acidLifetime = 3.0
    public let warmth: Double
    public let age: Double
    public let lift: Double
    public let bubble: Double
    public let glow: Double

    public init?(remaining: Double, id: Int, heat: Bool, quiet: Bool) {
        guard remaining.isFinite, remaining > 0 else { return nil }
        let duration = heat ? Self.hotLifetime : Self.acidLifetime
        let t = max(0,duration - remaining)
        let fade = min(1,remaining/(heat ? 0.42:0.68))
        let salt = Double(id % 89)*1.21
        let phase = t*(heat ? 17:6.4)+salt
        age = t
        warmth = 0.26+fade*0.74
        let start = 1 - min(1,t/0.32)
        lift = quiet ? 0.43 : (0.36+0.11*sin(phase)+0.08*cos(phase*1.72)+start*0.38)*warmth
        let flight = t*(heat ? 2.45:0.98)+salt
        bubble = quiet ? 0.33 : flight-floor(flight)
        glow = quiet ? 0.64 : (0.73+0.12*cos(phase*0.9)+0.15*start)*warmth
    }
}
