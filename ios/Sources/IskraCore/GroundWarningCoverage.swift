import Foundation

/// Scratch geometry for a single rendered frame. Queries are in projected scene
/// coordinates, while radii and distances use the arena's uncompressed units.
public struct GroundWarningCoverage {
    private enum Region {
        case annulus(BattlePoint, inner: Double, outer: Double)
        case strip(BattlePoint, axis: BattlePoint, length: Double, halfWidth: Double, slope: Double, rounded: Bool)
        case cross(BattlePoint, reach: Double, halfWidth: Double)

        func distance(to point: BattlePoint) -> Double {
            switch self {
            case let .annulus(center, inner, outer):
                let r = (point - center).length
                return max(inner - r, r - outer)
            case let .strip(start, axis, length, halfWidth, slope, rounded):
                let offset = point - start
                let along = offset.dot(axis)
                let across = abs(offset.dot(axis.perpendicular))
                let overrun = max(0, -along, along - length)
                if rounded { return hypot(overrun, across) - halfWidth }
                let width = halfWidth + min(length, max(0, along)) * slope
                return hypot(overrun, max(0, across - width))
            case let .cross(center, reach, halfWidth):
                let x = abs(point.x - center.x), y = abs(point.y - center.y)
                return hypot(max(0, max(x, y) - reach), max(0, min(x, y) - halfWidth))
            }
        }
    }

    private let inverseScale: Double
    private var regions = [Region]()

    public init(groundScale: Double = 1) {
        inverseScale = groundScale > 0 ? 1 / groundScale : 1
    }

    public mutating func removeAll() {
        regions.removeAll(keepingCapacity: true)
    }

    public mutating func add(_ shape: TelegraphShape) {
        switch shape {
        case let .circle(center, r), let .safe(center, r):
            regions.append(.annulus(center.point, inner: 0, outer: r))
        case let .ring(center, inner, outer):
            regions.append(.annulus(center.point, inner: inner, outer: outer))
        case let .lane(a, b, width):
            strip(a.point, b.point, width, width)
        case let .fan(a, b, near, far):
            strip(a.point, b.point, near, far)
        case let .cross(center, reach, width):
            regions.append(.cross(center.point, reach: reach, halfWidth: min(width / 2, reach)))
        }
    }

    public mutating func addFence(_ lane: BattleHazardLane, radius: Double) {
        strip(lane.start.point, lane.end.point, radius * 2, radius * 2, rounded: true)
    }

    public mutating func addRectangle(center: Vector2, heading: Double, halfLength: Double, halfWidth: Double) {
        let axis = BattlePoint(angle: heading)
        regions.append(.strip(center.point - axis * halfLength, axis: axis, length: 2 * halfLength,
                              halfWidth: halfWidth, slope: 0, rounded: false))
    }

    private mutating func strip(_ a: BattlePoint, _ b: BattlePoint, _ near: Double, _ far: Double, rounded: Bool = false) {
        let length = (b - a).length
        guard length > 0.001 else { return }
        regions.append(.strip(a, axis: (b - a) * (1 / length), length: length,
                              halfWidth: near / 2, slope: (far - near) / (2 * length), rounded: rounded))
    }

    /// Smoothly ease in as a sprite reaches a warning. Overlapping warnings
    /// share a single limit, so several adjacent impacts cannot black out a shot.
    public func opacity(at center: CGPoint, radius: CGFloat) -> CGFloat {
        guard !regions.isEmpty else { return 1 }
        let point = BattlePoint(x: center.x, y: center.y * inverseScale)
        var gap = Double(radius)
        for region in regions {
            let distance = region.distance(to: point)
            if distance <= 0 { return 0.46 }
            gap = min(gap, distance)
        }
        guard gap < radius else { return 1 }
        let t = gap / radius
        return 0.46 + 0.54 * t * t * (3 - 2 * t)
    }

    /// A beam footprint is one path. Weight it by how much of its length
    /// is covered, so grazing a single warning doesn't extinguish both ends.
    public func opacity(from start: CGPoint, to end: CGPoint, radius: CGFloat) -> CGFloat {
        guard !regions.isEmpty else { return 1 }
        let dx = end.x - start.x, dy = end.y - start.y
        let count = min(16, max(1, Int(ceil(hypot(dx, dy * inverseScale) / 18))))
        var sum: CGFloat = 0
        for i in 0..<count {
            let t = (CGFloat(i) + 0.5) / CGFloat(count)
            sum += opacity(at: CGPoint(x: start.x + dx * t, y: start.y + dy * t), radius: radius)
        }
        return sum / CGFloat(count)
    }
}

private extension Vector2 {
    var point: BattlePoint { BattlePoint(x: x, y: y) }
}
