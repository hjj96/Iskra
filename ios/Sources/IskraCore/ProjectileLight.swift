import Foundation

/// A narrow core, a colored sheath and a short pool of scattered light in
/// one premultiplied sprite. The physical tip stays at the same pivot as the
/// weapon's unpadded artwork, regardless of heading or trail extension.
public struct ProjectileLight: Sendable {
    public enum Style: UInt64, Sendable { case bolt, tracer, needle, plasma }
    public static let width = 168
    public static let height = 72
    private static let bodyWidth = 120.0
    private static let bodyHeight = 18.0
    public let style: Style
    public let tint: UInt32
    private let nose: Int

    public init(_ style: Style, tint: UInt32, headFraction: Double) {
        self.style = style
        self.tint = tint & 0xFFFFFF
        nose = Int((min(0.40, max(0.025, headFraction.isFinite ? headFraction : 0.1)) * 1024).rounded())
    }

    public var cacheKey: UInt64 {
        UInt64(tint) << 16 | UInt64(nose) | (style.rawValue << 12)
    }
    private var head: Double { Double(nose) / 1024 }
    private var tail: Double { 1 - head }
    public var anchor: Double { (24 + Self.bodyWidth * tail) / Double(Self.width) }
    public static func paddedSize(length: CGFloat, diameter: CGFloat) -> CGSize {
        CGSize(width: length * CGFloat(Double(width) / bodyWidth),
               height: diameter * CGFloat(Double(height) / bodyHeight))
    }

    public func pixels() -> [UInt8] {
        let w = Self.width, h = Self.height
        func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
        func lobe(_ squared: Double) -> Double {
            let k = max(0, 1 - squared)
            return k * k * k
        }
        let hot = style != .tracer ? SIMD3<Double>(0.95, 1, 1) : SIMD3(1, 0.96, 0.80)
        let rgb = SIMD3<Double>(Double(tint >> 16), Double((tint >> 8) & 255), Double(tint & 255)) / 255
        let isBolt = style != .tracer
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        // The falloff is symmetric about the projectile axis.
        for j in 0..<(h / 2) {
            let y = (Double(h / 2 - j) - 0.5) * 2 / Self.bodyHeight
            for i in 0..<w {
                let x = (Double(i) + 0.5 - 24) / Self.bodyWidth
                let t = clamp(x / tail)
                let ahead = max(0, (x - tail) / head)
                let rim: Double
                let core: Double
                var rail = 0.0
                switch style {
                case .needle:
                    // The pin and twin guide streaks meet just behind the tip.
                    // Bake the air gap in the same texture to keep a whole burst cheap.
                    let bevel = clamp((1 - ahead) * 1.65)
                    rim = (0.18 + 0.48 * t) * bevel * clamp(x * 9)
                    core = (0.06 + 0.27 * t) * bevel * clamp((t - 0.10) * 2.2)
                    let separation = 1.18 - 0.77 * t * t
                    let edge = clamp(1.05 - abs(y - separation) * 5.2)
                    rail = edge * clamp((t - 0.2) * 4) * clamp((0.93 - t) * 6) * 0.88
                case .plasma:
                    // A translucent twin plume. The dense part sits under the
                    // rotating 3D sphere, with a dark slit behind the leading edge.
                    let arc = 0.80 * sin(.pi * t) + 0.18
                    let falloff = sqrt(max(0, 1 - ahead * ahead))
                    rim = t * t * falloff
                    core = 0.49 * clamp((t - 0.76) * 4.1) * falloff
                    let filament = clamp(1.05 - abs(y - arc) * 7.6)
                    rail = filament * clamp((t - 0.06) * 4) * clamp((1 - t) * 4)
                case .bolt:
                    rim = sqrt(max(0, 1 - ahead * ahead)) * t * (0.65 + 0.35 * t)
                    core = sqrt(max(0, 1 - 4 * ahead * ahead)) * 0.52 * clamp((t - 0.32) / 0.68)
                case .tracer:
                    rim = (0.28 + 0.52 * t) * clamp(x * 12) * clamp((1 - x) * 16)
                    core = 0.43 * clamp((t - 0.28) / 0.56) * clamp((1 - x) * 12)
                }
                let boundary = clamp((rim - y) * 9 + 0.5)
                let white = clamp((core - y) * 9 + 0.5)
                let spread = isBolt ? 0.32 : 0.43
                let q = (x - tail) / (x <= tail ? spread : min(spread, head + 0.20))
                let halo = lobe(q * q + y * y / 16) * (isBolt ? 0.52 : 0.36)
                let band = (x - 0.55 * tail) / 0.59
                let wake = 0.23 * lobe(band * band + y * y / 5.76)
                let strength = max(rail, halo + wake, boundary * (0.19 + t * 0.81))
                let light = rgb * (strength * (1 - white)) + hot * white
                let alpha = strength * (1 - white) + white
                let top = (j * w + i) * 4, bottom = ((h - j - 1) * w + i) * 4
                for c in 0..<4 {
                    let value = c == 3 ? alpha : light[c]
                    let byte = UInt8((clamp(value) * 255).rounded())
                    rgba[top + c] = byte
                    rgba[bottom + c] = byte
                }
            }
        }
        return rgba
    }
}

/// Projection only. Collision tests stay in the battle plane. A round fired
/// from the high shoulder mount descends to the target casing, then continues
/// on that plane when it pierces another actor.
public struct ProjectileAim: Equatable, Sendable {
    public let duration: Double
    public let height: Double
    public let speed: Double
    let rise: Vector2?

    init(risingFrom start: BattlePoint, direction: BattlePoint, toward target: Unit?, speed: Double, radius: Double) {
        self.speed = speed
        let travel = target.map { max(0, ($0.position - start).length - $0.radius - radius) } ?? (speed * 0.41)
        // The launcher lifts first. Join the gameplay path before the burst,
        // keeping the same position and tangent at the end of the animation.
        duration = min(0.52, max(0.058, 0.89 * travel / max(1, speed)))
        height = 0
        rise = direction.vector
    }

    init(from start: BattlePoint, at target: Unit, speed: Double, radius: Double) {
        self.speed = speed
        let travel = (target.position - start).length - target.radius - radius
        duration = min(0.52, max(0.035, travel / max(1, speed)))
        height = target.impactHeight
        rise = nil
    }
}

extension Unit {
    var impactHeight: Double {
        min(36, max(4, radius * (kind?.isAirborne == true ? 0.96 : 0.62))) * WeaponProjectileStyle.rocketHeightProjection
    }
}

/// The same offset is sampled in flight and when the flight ends. Keeping
/// the age at impact avoids pulling a flash back toward the floor as it fades.
public struct ShotCorrection: Sendable {
    public let originDelta: CGPoint
    public let projectileOrigin: Vector2
    public let duration: Double
    public let holdsElevation: Bool

    public let aim: ProjectileAim?
    private let startTangent: CGPoint
    private let railClearance: CGPoint

    /// A rocket starts on its actual shoulder. The correction goes to zero
    /// with a horizontal tangent at both ends, so it cannot change the
    /// contact position, range, or timing of the simulation.
    public struct Rail: Equatable, Sendable {
        public let offset: CGFloat
        public let inclination: CGFloat

        public init(port: CGPoint, base: CGPoint?, pilot: CGPoint, side: CGFloat) {
            let dx = port.x-pilot.x
            offset = abs(dx) > 3 ? dx : (side < 0 ? -3 : 3)
            if let base {
                let x = port.x-base.x, y = port.y-base.y
                inclination = min(0.52,max(-0.52,x/max(0.001,hypot(x,y))))
            } else {
                inclination = 0
            }
        }

        fileprivate func clearance(span: CGFloat, dx: CGFloat) -> CGPoint {
            let sign: CGFloat = offset < 0 ? -1 : 1
            let crossing = max(0,-sign*dx)
            let shoulder = min(1,abs(offset)/12)
            let allowance = min(1,span/85)
            let spread = min(19,span*0.24)*(0.65+0.35*shoulder)
            let climb = min(32,span*0.38)*(0.64+0.36*crossing)
            return CGPoint(x:spread*sign*allowance,y:climb)
        }
    }

    public init(originDelta: CGPoint, projectileOrigin: Vector2, duration: Double, holdsElevation: Bool,
                aim: ProjectileAim? = nil, groundScale: CGFloat = 0.74, rail: Rail? = nil) {
        self.originDelta = originDelta
        self.projectileOrigin = projectileOrigin
        self.duration = aim?.duration ?? duration
        self.holdsElevation = holdsElevation
        self.aim = aim
        if let aim, let rise = aim.rise {
            let span = CGFloat(aim.speed * aim.duration)
            let lift = min(118, max(15, span * 0.94))
            let crown = (rail?.inclination ?? 0)*lift
            startTangent = CGPoint(x: crown - CGFloat(rise.x)*span*(rail == nil ? 0.88 : 1),
                                   y: lift - CGFloat(rise.y)*span*groundScale)
            railClearance = rail?.clearance(span:span,dx:CGFloat(rise.x)) ?? .zero
        } else {
            railClearance = .zero
            startTangent = .zero
        }
    }

    /// The same curve drives the moving ray and its tangent. A shot close
    /// to the barrel can finish in a single simulation tick.
    public func heading(_ world: Double, at age: Double, floor: CGFloat) -> Double {
        guard let aim, age < aim.duration, aim.speed > 0 else { return world }
        let dt = min(1.0 / 240, aim.duration - max(0, age))
        guard dt > 1e-8 else { return world }
        let a = offset(at: age), b = offset(at: age + dt)
        let dx = cos(world) * aim.speed * dt + Double(b.x - a.x)
        let dy = sin(world) * aim.speed * dt + Double(b.y - a.y) / Double(max(0.001, floor))
        return atan2(dy, dx)
    }

    /// Tangent in screen space, including the changing altitude of a homing
    /// rocket. Interpolating a raw heading with a projected one used to
    /// produce a backwards kick at the start of every display subframe.
    public func projectedCourse(from start: CGPoint, to end: CGPoint, ascent: CGFloat,
                                over interval: Double, age: Double, fallback: CGFloat) -> CGFloat {
        guard interval > 1e-7, interval.isFinite, age.isFinite else { return fallback }
        let half = min(interval*0.25,1.0/480)
        let a = max(0,age-half), b = max(half,age+half)
        let before = offset(at:a), after = offset(at:b)
        let k = CGFloat((b-a)/interval)
        let x = (end.x-start.x)*k + after.x-before.x
        let y = (end.y-start.y+ascent)*k + after.y-before.y
        return hypot(x,y)>0.001 ? atan2(y,x) : fallback
    }

    public func offset(at age: Double) -> CGPoint {
        if let aim {
            let t = CGFloat(max(0, 1 - max(0, age) / aim.duration))
            if aim.rise != nil {
                let k = t * t * (3 - 2 * t)
                let tangent = (1 - t) * t * t
                let arch = 16*t*t*(1-t)*(1-t)
                return CGPoint(x: originDelta.x*k + startTangent.x*tangent + railClearance.x*arch*t,
                               y: originDelta.y*k + startTangent.y*tangent + railClearance.y*arch)
            }
            let k = t * t * (2 - t)
            let height = CGFloat(aim.height)
            return CGPoint(x: originDelta.x * k, y: height + (originDelta.y - height) * k)
        }
        let decay = duration > 0 ? CGFloat(min(1, max(0, 1 - age / duration))) : 0
        return CGPoint(x: originDelta.x * decay, y: originDelta.y * (holdsElevation ? 1 : decay))
    }
}
