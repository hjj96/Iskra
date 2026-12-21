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
            let point = shot.projectedImpact(correction:correction,floor:groundScale)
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

public extension WeaponEffectState {
    /// The impact sparkle and the end of the tracer share this exact point,
    /// even when the first rendered frame already contains the collision.
    func projectedImpact(correction: ShotCorrection?, floor: CGFloat) -> CGPoint {
        let shift = correction?.offset(at: impactAge) ?? .zero
        // A terminal lift from the projectile solver already includes height.
        let lift = correction?.aim == nil ? altitude : 0
        return CGPoint(x: position.x + shift.x, y: position.y*floor + lift + shift.y)
    }
}

/// A tiny residual trail makes even single-tick hits legible. Both endpoints
/// are fixed at impact. A subsequent turn, dash or new target can't drag it
/// across the arena. Only the part behind the contact fades and contracts.
public struct ShotAfterglow: Sendable {
    public let tail: CGPoint
    public let contact: CGPoint
    public let energy: CGFloat
    public let thickness: CGFloat

    public init?(_ hit: WeaponEffectState, time: Double, origin: CGPoint, correction: ShotCorrection?,
                 floor: CGFloat, quiet: Bool) {
        let belt = hit.weapon == .beltgun
        let needle = hit.evolution == .needleline
        guard !quiet, hit.kind == .impact, hit.impactProjectileID != nil,
              belt || (hit.weapon == .blaster && hit.evolution != .annihilator)
        else { return nil }
        let length = min(hit.duration,belt ? 0.132 : needle ? 0.112 : 0.093)
        let age = time-hit.time
        guard age >= 0, age<length else { return nil }
        let end = hit.projectedImpact(correction:correction,floor:floor)
        let dx=origin.x-end.x, dy=origin.y-end.y, span=hypot(dx,dy)
        guard span.isFinite,span>3 else { return nil }
        let life=CGFloat(age/length)
        let taper=(1-life)*(1-life*0.45)
        let budget:CGFloat = needle ? 119 : belt ? 84 : 56
        let reach=min(budget,span)*(1-life*life*0.96)
        tail=CGPoint(x:end.x+dx*reach/span,y:end.y+dy*reach/span)
        contact=end
        energy=min(1,span/13)*taper*(belt ? 0.98 : needle ? 0.78 : 0.59)
        thickness=belt ? 1.22 : needle ? 1.08 : 1.31
    }
}
