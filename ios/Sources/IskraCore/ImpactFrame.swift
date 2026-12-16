import Foundation

/// A render-time sample of contacts that already happened in the simulation.
/// Newest contacts share a small budget. The main effect pool remains available
/// for boss mechanics, transformations, and persistent signals.
public struct ImpactFrame: Sendable {
    public enum Shape: Hashable, Sendable {
        case bolt, shell, tracer, rocket, saw, drone, breakup, splinter

        public init?(contact: WeaponEffectState) {
            guard contact.kind == .impact else { return nil }
            switch contact.weapon {
            case .blaster, .volt: self = .bolt
            case .beltgun: self = .tracer
            case .cannon: self = .shell
            case .missiles: self = .rocket
            case .drones: self = .drone
            case .saw: self = .saw
            default: return nil
            }
        }
    }

    /// The rendered width includes the light's transparent falloff.
    public struct Stamp: Equatable, Sendable {
        public let shape: Shape
        public let color: String
        public let point: CGPoint
        public let size: CGSize
        public let angle: CGFloat
        public let alpha: CGFloat
    }

    public static let lightLimit = 12
    public static let fragmentLimit = 24
    public private(set) var lights: [Stamp] = []
    public private(set) var fragments: [Stamp] = []

    public init() {}

    public mutating func sample(events: [BattleVisualEvent], contacts: [WeaponEffectState], time: Double,
                                groundScale: CGFloat, viewport: CGRect, hero: CGRect,
                                warnings: GroundWarningCoverage, reduceMotion: Bool,
                                projections: [Int: ShotCorrection] = [:]) {
        lights.removeAll(keepingCapacity: true)
        fragments.removeAll(keepingCapacity: true)
        let visible = viewport.insetBy(dx: -32, dy: -32)
        // Paint the weapon contact at the exact swept impact. Intercepts
        // supply an existing projected lift, so only project the ground once.
        for shot in contacts.reversed() {
            if lights.count >= Self.lightLimit { break }
            let age = time - shot.time
            guard age >= 0, age < shot.duration, let shape = Shape(contact: shot),
                  shot.evolution != .annihilator else { continue } // Own plasma detonation.
            let tint = shot.link?.colorHex ?? shot.evolution?.colorHex ?? shot.weapon.colorHex
            let correction = shot.impactProjectileID.flatMap { projections[$0] }
            let shift = correction?.offset(at: shot.impactAge) ?? .zero
            // The first visible frame may already be a contact. Use the
            // authored height only if we never observed the flying round.
            let lift = correction?.aim == nil ? shot.altitude : 0
            let point = CGPoint(x: shot.position.x + shift.x,
                                y: shot.position.y * groundScale + lift + shift.y)
            guard visible.contains(point) else { continue }
            let diameter: CGFloat = switch shape {
            case .tracer: 17
            case .saw: 23
            case .shell: shot.evolution == .siegeSlug ? 46 : 38
            case .rocket: 33
            case .drone: 24
            default: min(32, 19 + 1.8 * shot.radius)
            }
            append(shape, from: point, heading: shot.heading, diameter: diameter, color: tint,
                   seed: shot.id, phase: age / shot.duration, groundScale: groundScale,
                   warnings: warnings, hero: hero, quiet: reduceMotion)
        }

        for event in events.reversed() {
            if lights.count >= Self.lightLimit { break }
            let destroyed = event.kind == .enemyBreak
            // The Serpent's individual links have authored wreck fragments.
            guard (event.kind == .playerHit || destroyed), event.bossBreak == nil else { continue }
            let phase = (time - event.time) / (destroyed ? 0.24 : 0.15)
            let point = CGPoint(x: event.position.x, y: event.position.y * groundScale + event.altitude)
            guard phase >= 0, phase < 1, visible.contains(point) else { continue }
            append(destroyed ? .breakup : .bolt, from: point, heading: event.heading,
                   diameter: destroyed ? min(52, 16 + 1.65 * event.radius) : min(32, 19 + 1.8 * event.radius),
                   color: "#55E4FF", seed: event.id, phase: phase, groundScale: groundScale,
                   warnings: warnings, hero: hero, quiet: reduceMotion)
        }
    }

    private mutating func append(_ shape: Shape, from origin: CGPoint, heading: Double, diameter: CGFloat,
                                 color: String, seed: Int, phase: CGFloat, groundScale: CGFloat,
                                 warnings: GroundWarningCoverage, hero: CGRect, quiet: Bool) {
        let debris = shape == .breakup
        // Keep one crisp point instead of stacking opaque stars at the same
        // contact. A simultaneous kill can still leave a low ground reflection.
        let spacing = max(10, diameter * 0.48)
        var overlap: CGFloat = 0
        for other in lights {
            let dx = other.point.x - origin.x, dy = other.point.y - origin.y
            guard dx * dx + dy * dy < spacing * spacing else { continue }
            if !debris || other.shape == .breakup { return }
            overlap = max(overlap, other.alpha)
        }
        let cover = warnings.opacity(at: origin, radius: diameter / 2)
        let protected = hero.contains(origin)
        let intensity = cover * (protected ? 0.26 : 1) * (quiet ? 0.56 : 1)
        let remaining = 1 - phase
        let peak = quiet ? 0.78 : 0.74 + 0.26 * min(1, phase * 7) - 0.42 * phase
        let size = diameter * peak
        let tilt = atan2(sin(heading) * groundScale, cos(heading))
        let brightness: CGFloat = debris ? 0.72 - 0.54 * overlap : 0.98
        lights.append(Stamp(shape: shape, color: color, point: origin,
                            size: CGSize(width: size, height: debris ? size * groundScale : size),
                            angle: debris || quiet ? 0 : tilt, alpha: brightness * intensity * remaining * remaining))

        guard !quiet, !protected, cover > 0.7, fragments.count < Self.fragmentLimit else { return }
        let count = debris ? 4 : shape == .tracer ? 1 : shape == .bolt || shape == .drone ? 2 : 3
        let travel = (1 - remaining * remaining) * min(28, diameter * 0.69)
        for index in 0..<count where fragments.count < Self.fragmentLimit {
            let salt = CGFloat(((seed % 31) * 11 + index * 17) % 31) / 30
            let spread = CGFloat(index) - CGFloat(count - 1) * 0.5
            let radial = CGFloat(index) * .pi / 2 + CGFloat(seed % 19) * 0.33
            let fan = heading + (shape == .saw ? 0 : CGFloat.pi) + spread * 0.86
            let bearing = (debris ? radial : fan) + (salt - 0.5) * 0.46
            let dx = cos(bearing), dy = sin(bearing) * groundScale
            let reach = travel * (0.66 + 0.42 * salt)
            let position = CGPoint(x: origin.x + dx * reach, y: origin.y + dy * reach)
            guard !hero.contains(position) else { continue }
            let opacity = warnings.opacity(at: position, radius: 8)
            let span = (debris ? 7.5 : 6) * (0.8 + 0.4 * salt) * (0.28 + 0.72 * remaining)
            fragments.append(Stamp(shape: .splinter, color: color, point: position,
                                   size: CGSize(width: span, height: debris ? 2.8 : 1.8),
                                   angle: atan2(dy, dx), alpha: (0.88 - overlap * 0.6) * remaining * opacity))
        }
    }
}
