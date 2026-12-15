import Foundation

/// A narrow core, a colored sheath and a short pool of scattered light in
/// one premultiplied sprite. The physical tip stays at the same pivot as the
/// weapon's unpadded artwork, regardless of heading or trail extension.
public struct ProjectileLight: Sendable {
    public enum Style: Sendable { case bolt, tracer }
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
        UInt64(tint) << 16 | UInt64(nose) | (style == .tracer ? 0x8000 : 0)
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
        let hot = style == .bolt ? SIMD3<Double>(0.95, 1, 1) : SIMD3(1, 0.96, 0.80)
        let rgb = SIMD3<Double>(Double(tint >> 16), Double((tint >> 8) & 255), Double(tint & 255)) / 255
        let isBolt = style == .bolt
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
                if isBolt {
                    rim = sqrt(max(0, 1 - ahead * ahead)) * t * (0.65 + 0.35 * t)
                    core = sqrt(max(0, 1 - 4 * ahead * ahead)) * 0.52 * clamp((t - 0.32) / 0.68)
                } else {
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
                let strength = max(halo + wake, boundary * (0.19 + t * 0.81))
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

/// The same offset is sampled in flight and when the flight ends. Keeping
/// the age at impact avoids pulling a flash back toward the floor as it fades.
public struct ShotCorrection: Sendable {
    public let originDelta: CGPoint
    public let projectileOrigin: Vector2
    public let duration: Double
    public let holdsElevation: Bool

    public init(originDelta: CGPoint, projectileOrigin: Vector2, duration: Double, holdsElevation: Bool) {
        self.originDelta = originDelta
        self.projectileOrigin = projectileOrigin
        self.duration = duration
        self.holdsElevation = holdsElevation
    }

    public func offset(at age: Double) -> CGPoint {
        let decay = duration > 0 ? CGFloat(min(1, max(0, 1 - age / duration))) : 0
        return CGPoint(x: originDelta.x * decay, y: originDelta.y * (holdsElevation ? 1 : decay))
    }
}
