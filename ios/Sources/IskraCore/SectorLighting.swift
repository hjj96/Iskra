import Foundation

/// The tile carries geometry and surface detail. A single filtered light map
/// above the grid controls depth, without grading models, hazards or the HUD.
public struct SectorLighting: Equatable, Sendable {
    public let ground: UInt32
    public let mix: Double
    public let minor: UInt32
    public let major: UInt32
    public let cross: UInt32
    let horizon: UInt32
    let reflected: UInt32

    private init(_ ground: UInt32, _ mix: Double, _ minor: UInt32, _ major: UInt32, _ cross: UInt32,
                 _ horizon: UInt32, _ reflected: UInt32) {
        self.ground = ground
        self.mix = mix
        self.minor = minor
        self.major = major
        self.cross = cross
        self.horizon = horizon
        self.reflected = reflected
    }

    public static func forArena(_ map: MapID, supplemental: SupplementalSectorID? = nil,
                                operation: Bool = false) -> Self {
        switch supplemental {
        case .foundry: return Self(0x0B101B, 0.35, 0x222223, 0x42322B, 0xB07949, 0xCC561B, 0x224A60)
        case .dock: return Self(0x080F1F, 0.25, 0x112339, 0x223D54, 0x548FA6, 0x16797F, 0x203765)
        case nil: break
        }
        if operation {
            if map == .rust { return Self(0x050D1B, 0.18, 0x0E1E36, 0x16355D, 0x3278BE, 0x155EAF, 0x205684) }
            if map == .orbit { return Self(0x060817, 0.20, 0x12162B, 0x272D54, 0x798FFF, 0x4F46AA, 0x2245A9) }
        }
        switch map {
        case .rust:
            // Cool steel underfoot, warm light from the scrap yards at the edge.
            return Self(0x03102A, 0.72, 0x14233B, 0x213B5C, 0x557FAA, 0xDD6723, 0x165B99)
        case .cryo:
            return Self(0x061124, 0.36, 0x103044, 0x204959, 0x4F98B3, 0x2BBBD1, 0x284691)
        case .neon:
            return Self(0x080A24, 0.36, 0x261A3C, 0x442C62, 0x9B62C5, 0xB334AF, 0x3034B6)
        case .orbit:
            return Self(0x070B20, 0.47, 0x192139, 0x303F60, 0x6986BE, 0x3752BC, 0x2D739A)
        case .hive:
            return Self(0x0E0920, 0.43, 0x321727, 0x552639, 0xAD5965, 0xAF283D, 0x523386)
        case .spillway:
            return Self(0x050E1D, 0.24, 0x0F262F, 0x1B424B, 0x55999A, 0x0E9D84, 0x135393)
        }
    }

    /// Top-down premultiplied RGBA. No animated noise and no screen filter
    /// above gameplay. Coordinates refer to the safe visual field, not a map.
    public static let width = 112
    public static let height = 192
    public func lightMap() -> [UInt8] {
        let w = Self.width, h = Self.height
        func rgb(_ hex: UInt32) -> SIMD3<Double> {
            SIMD3(Double((hex >> 16) & 255), Double((hex >> 8) & 255), Double(hex & 255))
        }
        func lobe(_ x: Double, _ y: Double) -> Double {
            let k = max(0, 1 - x * x - y * y)
            return k * k * k
        }
        let shade = rgb(0x020615)
        let key = rgb(horizon), bounce = rgb(reflected)
        var pixels = [UInt8]()
        pixels.reserveCapacity(w * h * 4)
        for row in 0..<h {
            let y = (Double(row) + 0.5) * 2 / Double(h) - 1
            for column in 0..<w {
                let x = (Double(column) + 0.5) * 2 / Double(w) - 1
                let far = max(0, -y)
                let edge = min(0.82, 0.16 * x * x + 0.5 * y * y * y * y + 0.23 * far * far)
                let rim = lobe((x - 0.97) / 1.33, (y + 0.57) / 0.83)
                let side = lobe((x + 1.18) / 1.08, (y - 0.36) / 0.86)
                let light = (0.105 * rim + 0.058 * side) * (1 - 0.55 * edge)
                let fill = 0.082 * lobe((x + 0.26) / 1.49, (y + 0.06) / 0.84)
                let alpha = edge + (light + fill) * (1 - edge)
                let color = shade * (edge * (1 - light - fill)) + key * light + bounce * fill
                pixels.append(UInt8(color.x.rounded()))
                pixels.append(UInt8(color.y.rounded()))
                pixels.append(UInt8(color.z.rounded()))
                pixels.append(UInt8((alpha * 255).rounded()))
            }
        }
        return pixels
    }
}

/// A bounded set of soft reflections. Never changes the projectile's body,
/// flight layer, collision shape or age. Adjacent pellets share a footprint.
public struct ProjectileReflections {
    public struct Light {
        public let center: CGPoint
        public let tint: UInt32
        public let radius: CGFloat
        public let strength: CGFloat
    }

    public static let limit = 12
    public private(set) var lights = [Light]()
    private var quiet = false
    public init() { lights.reserveCapacity(Self.limit) }

    public mutating func begin(reduceMotion: Bool) {
        lights.removeAll(keepingCapacity: true)
        quiet = reduceMotion
    }

    public mutating func offer(at point: CGPoint, color: UInt32, radius: CGFloat,
                               age: Double, altitude: Double = 0) {
        guard !quiet, lights.count < Self.limit, age > 0, age.isFinite, point.x.isFinite, point.y.isFinite,
              radius > 0, radius.isFinite, altitude.isFinite, altitude < 50 else { return }
        let size = min(29, max(14, radius * 2.4 + 8))
        for prior in lights {
            let dx = prior.center.x - point.x, dy = prior.center.y - point.y
            let separation = 0.62 * (size + prior.radius)
            if dx * dx + dy * dy < separation * separation { return }
        }
        let fade = min(1, age / 0.055) * (1 - max(0, altitude) / 50)
        let strength = CGFloat(fade) * min(0.15, 0.062 + radius * 0.01)
        lights.append(Light(center: point, tint: color, radius: size, strength: strength))
    }

    public func opacity(_ light: Light, warnings: GroundWarningCoverage) -> CGFloat {
        let clear = warnings.opacity(at: light.center, radius: light.radius)
        return light.strength * clear * clear
    }
}
