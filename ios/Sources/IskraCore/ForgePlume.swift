import Foundation

/// A narrow flame with a hot spine, a rolling mantle and flecks breaking
/// away from the boundary. All motion is transported away from the nozzle.
/// Samples depend on the clock and the socket, not on damage tick IDs.
public struct ForgePlume: Sendable {
    /// Give the two streams separate ignition and cooling envelopes. Full
    /// range is visible on the first hit. A new 150 ms damage tick renews
    /// the trailing edge before its fade can begin.
    public static func envelope(age: Double, pulse: CGFloat, quiet: Bool) -> (width: CGFloat, alpha: CGFloat) {
        guard !quiet else { return (1, 1) }
        let start = CGFloat(min(1, max(0, age / 0.094)))
        let close = min(1, max(0, (pulse - 0.84) / 0.16))
        let opening = 0.36 + 0.64 * (1 - pow(1 - start, 2)) + 0.21 * sin(.pi * start)
        return (opening * (1 - close * 0.57), 1 - close * close)
    }

    public struct Ember: Sendable {
        public let tail: CGPoint
        public let head: CGPoint
    }
    public let sheath: [CGPoint]
    public let stream: [CGPoint]
    public let core: [CGPoint]
    public let embers: [Ember]
    public let center: CGPoint
    public let length: CGFloat
    public let direction: CGFloat

    public init(from start: CGPoint, to end: CGPoint, radius: CGFloat, heading: Double, floor: CGFloat,
                time: Double, slot: MountSlot, quiet: Bool, groundOrigin: CGPoint? = nil) {
        let span = CGPoint(x: end.x - start.x, y: end.y - start.y)
        length = hypot(span.x, span.y)
        direction = atan2(span.y, span.x)
        let offset: CGFloat = switch slot {
        case .armL: 0.21
        case .armR: 0.62
        case .shL: 0.44
        case .shR: 0.83
        default: 0.0
        }
        let clock = CGFloat(quiet ? 0 : time)
        let phase = offset * 2 * .pi
        let width = max(0.1, radius)
        let across = CGPoint(x: -sin(heading) * width, y: cos(heading) * floor * width)
        // Let the fuel stream settle into its simulated damage corridor.
        // Preserve the forward component so the flow can never fold back
        // over a close target when the wrist is far ahead of the elbow.
        let axis = CGPoint(x: cos(heading), y: sin(heading) * floor)
        let floorGap = groundOrigin.map {
            ($0.y + 8 - start.y) * axis.x - ($0.x - start.x) * axis.y
        } ?? 0
        let bend = max(-42, min(42, floorGap)) / max(0.01, axis.x * axis.x + axis.y * axis.y)
        func point(_ travel: CGFloat, _ side: CGFloat) -> CGPoint {
            let fall = (1 - travel) * (1 - pow(max(0, 1 - travel * 2.15), 2)) * bend
            return CGPoint(x: start.x + span.x * travel + across.x * side - fall * axis.y,
                           y: start.y + span.y * travel + across.y * side + fall * axis.x)
        }
        center = point(0.46, 0)
        func ribbon(width: CGFloat, reach: CGFloat, frequency: CGFloat, strength: CGFloat) -> [CGPoint] {
            var path = [CGPoint]()
            let steps = quiet ? 8 : 15
            path.reserveCapacity(steps * 2 + 1)
            for sign: CGFloat in [-1, 1] {
                for sample in 0..<steps {
                    let i = sign < 0 ? sample : steps - sample - 1
                    let q = CGFloat(i) / CGFloat(steps)
                    let ripple = q * frequency - clock * 19 + phase + sign * 2
                    let shoulder = sin(.pi * min(1, q * 1.08))
                    let drift = (0.057 + 0.10 * q) * sin(q * 15 - clock * 14 + phase) * shoulder
                    let edge = 1 + min(1, q * 7) * strength * (0.68 * sin(ripple) + 0.32 * sin(ripple * 1.72))
                    let profile = (0.132 + 0.85 * shoulder) * edge
                    let travel = q * reach + min(0.03, strength * 0.084) * shoulder * sin(1.63 * ripple)
                    path.append(point(travel, drift + width * sign * profile))
                }
                if sign < 0 { path.append(point(reach, 0)) }
            }
            return path
        }
        sheath = ribbon(width: 0.95, reach: 1, frequency: 29, strength: quiet ? 0.1 : 0.32)
        stream = ribbon(width: 0.61, reach: 0.90 + 0.044 * cos(phase + 18 * clock), frequency: 32, strength: quiet ? 0.09 : 0.30)
        core = ribbon(width: 0.31, reach: 0.67 + 0.062 * sin(phase + 21 * clock), frequency: 21, strength: quiet ? 0.08 : 0.24)
        var sparks = [Ember]()
        if !quiet {
            sparks.reserveCapacity(9)
            for i in 0..<9 {
                let seed = CGFloat(i)
                let age = (offset + seed * 0.382 + clock * (1.55 + 0.11 * CGFloat(i % 4))).truncatingRemainder(dividingBy: 1)
                let spread = sin(age * .pi)
                let sign: CGFloat = i.isMultiple(of: 2) ? -1 : 1
                let side = sign * (0.65 + age * (0.83 + 0.25 * sin(seed)))
                let travel = 0.17 + age * 0.83
                sparks.append(Ember(tail: point(travel - 0.052 * spread, side - sign * 0.13 * spread),
                                    head: point(travel, side)))
            }
        }
        embers = sparks
    }
}
