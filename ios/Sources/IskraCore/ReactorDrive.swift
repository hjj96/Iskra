import Foundation

/// A reactor is seated inside every hull, including a bare starter. Its
/// rank comes from the fitted core, so a saved blueprint cannot disagree
/// with its charge rate and it never takes up a seventh weapon socket.
public struct ReactorDrive: Equatable, Sendable {
    public let rank: Int

    public init(rank: Int) { self.rank = min(ChassisBuild.maxRank, max(0,rank)) }

    public var name: String {
        switch rank {
        case 0: "Пусковая турбина"
        case 1: "Тяговый ротор"
        case 2: "Вихревой ротор"
        case 3: "Осевой компрессор"
        case 4: "Турбина высокого давления"
        default: "Турбина форсажа"
        }
    }

    public var blades: Int { 5 + rank }
    public var bonusPercent: Int { [0,2,4,6,9,12][rank] }
    public var chargeBonus: Double { Double(bonusPercent) / 100 }
    public var code: String { ["MK-0","MK-I","MK-II","MK-III","MK-IV","MK-V"][rank] }
}

public extension ChassisBuild {
    var reactor: ReactorDrive { ReactorDrive(rank: self[.core].rank) }
}

/// Pure mechanical pose. All functions use elapsed simulation time, never
/// display frame count. A paused game and a frozen recording agree exactly.
public struct ReactorMotion: Equatable, Sendable {
    public var wheel: Double
    public var open: Double
    public var output: Double
    public var visor: Double
    public var antenna: Double

    public static let rest = ReactorMotion(wheel:0, open:0, output:0.33, visor:0, antenna:0)
    public static let cycle = 2.45

    public static func active(time: Double, charge: Double, impact: Double, boost: Double,
                              firing: Bool = false, reduceMotion: Bool = false) -> Self {
        let q = unit(charge), force = unit(impact), thrust = unit(boost)
        let power = max(force,thrust)
        if reduceMotion {
            var still = Self.rest
            still.output = 0.28 + 0.48*q + 0.24*thrust
            return still
        }
        let t = time.isFinite ? time.truncatingRemainder(dividingBy: 4096 * .pi) : 0
        let cycle = (1 - cos(t * 2.5)) * 0.5
        // Draining a full boost contributes exactly two turns to the wheel.
        // Clipping the action clock cannot change the final rotation.
        let spin = t * 1.125 + (firing ? 4 * .pi * (1-q) : 0)
        let cover = max(0.06*cycle + q*0.15, force*0.66, thrust)
        return Self(wheel:spin, open:cover, output:min(1,0.22 + 0.40*q + 0.13*cycle + 0.55*power),
                    visor:max(thrust,0.54*force), antenna:sin(t*1.25))
    }

    /// The workshop and hangar run the same charge, latch, ignition and
    /// return sequence. The last pose nests exactly into the idle rotation.
    public static func demonstration(at elapsed: Double, time: Double = 0, reduceMotion: Bool = false) -> Self {
        guard elapsed.isFinite, elapsed >= 0, elapsed < cycle else {
            return active(time:time, charge:0, impact:0, boost:0, reduceMotion:reduceMotion)
        }
        func step(_ begin: Double, _ end: Double) -> Double {
            let v = unit((elapsed-begin)/(end-begin))
            return v*v*(3-2*v)
        }
        let charge = step(0,0.65)*(1-step(1.59,2.38))
        let open = step(0.14,0.73)*(1-step(1.73,2.38))
        let strike = step(0.67,0.82)*(1-step(1.09,1.58))
        var state = active(time:time,charge:charge,impact:strike,boost:open,reduceMotion:reduceMotion)
        if !reduceMotion {
            // At 30 Hz the ten-blade rotor must move less than half
            // a blade pitch per sample. Otherwise the fan seems to reverse.
            state.wheel += 2 * .pi * step(0.30,2.35)
            state.visor = max(state.visor,step(0.03,0.41)*(1-step(1.89,2.44)))
        }
        return state
    }

    /// Only a deliberate tap extracts the spindle. Keep the guided tour
    /// free to rotate and the idle bench assembled.
    public static func service(at elapsed: Double, reduceMotion: Bool = false) -> AssemblyStroke? {
        guard elapsed.isFinite, !reduceMotion, elapsed > 0.18, elapsed < 2.23 else { return nil }
        return AssemblyStroke(target: .module(.core), phase: (elapsed-0.18)/2.05,
                              swap: 0.43, lock: 0.75, size: 0.94)
    }

    /// Show the intake face-on while it opens. The shortest turn keeps a
    /// manually selected angle intact even across the ±π boundary.
    public static func heading(from initial: Double, at elapsed: Double, reduceMotion: Bool = false) -> Double {
        guard initial.isFinite, elapsed.isFinite else { return initial.isFinite ? initial : -1.32 }
        guard !reduceMotion, elapsed > 0, elapsed < cycle else { return initial }
        let delta = -1.32 - initial
        let q = unit(min(elapsed/0.61, (cycle-elapsed)/0.61))
        return initial + atan2(sin(delta),cos(delta)) * (q*q*(3-2*q))
    }

    private static func unit(_ value: Double) -> Double { value.isFinite ? min(1,max(0,value)) : 0 }
}
