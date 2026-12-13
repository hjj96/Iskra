import Foundation

/// A projected Trigon frame. The axes retain the nose length, rail width and rail shear.
public struct TriangleArtProjection: Equatable, Sendable {
    public let center: Vector2
    public let forward: Vector2
    public let sideways: Vector2

    private init(center: Vector2, forward: Vector2, sideways: Vector2) {
        self.center = center
        self.forward = forward
        self.sideways = sideways
    }

    /// The input contains the source mesh's nose and two rear tips, in that order.
    public init?(seatTips: [Vector2]) {
        guard seatTips.count == 3 else { return nil }
        let nose = seatTips[0]
        var left = seatTips[1]
        var right = seatTips[2]
        let winding = (left.point - nose.point).cross(right.point - nose.point)
        guard winding.isFinite, abs(winding) > 1e-8 else { return nil }
        if winding > 0 { swap(&left, &right) }
        let center = (nose.point + left.point + right.point) * (1.0 / 3)
        self.init(center: center.vector, forward: (nose.point - center).vector,
                  sideways: ((right.point - left.point) * (1 / sqrt(3))).vector)
    }

    public static func flying(center: Vector2, heading: Double, radius: Double, bank: Double,
                              groundScale: Double) -> Self {
        let narrowed = radius * (1 - 0.25 * bank)
        return Self(center: Vector2(x: center.x, y: center.y + radius * bank * 0.16),
                    forward: Vector2(x: cos(heading) * radius, y: sin(heading) * radius * groundScale),
                    sideways: Vector2(x: -sin(heading) * narrowed, y: cos(heading) * narrowed * groundScale))
    }

    public var tips: [Vector2] {
        let edge = sqrt(3) / 2
        return [project(lateral: 0, forward: 1), project(lateral: -edge, forward: -0.5),
                project(lateral: edge, forward: -0.5)]
    }

    public func project(lateral: Double, forward: Double) -> Vector2 {
        (center.point + self.forward.point * forward + sideways.point * lateral).vector
    }

    public static func separationProgress(distance: Double, reach: Double) -> Double {
        guard reach > 0 else { return 1 }
        let linear = min(1, max(0, distance / reach))
        return linear < 0.5 ? 4 * linear * linear * linear : 1 - pow(-2 * linear + 2, 3) / 2
    }

    /// Blending angles and widths avoids flattening the aperture during a half-turn into the seat.
    public func blended(toward flight: Self, flightProgress: Double) -> Self {
        guard flightProgress > 0 else { return self }
        guard flightProgress < 1 else { return flight }
        let seatedAxis = forward.point.normalized()
        let flightAxis = flight.forward.point.normalized()
        let angle = flightAxis.direction - seatedAxis.direction
        let heading = seatedAxis.direction + atan2(sin(angle), cos(angle)) * flightProgress
        let direction = BattlePoint(angle: heading)
        let reach = interpolate(forward.point.length, flight.forward.point.length, flightProgress)
        let shear = interpolate(sideways.point.dot(seatedAxis), flight.sideways.point.dot(flightAxis), flightProgress)
        let width = interpolate(sideways.point.dot(seatedAxis.perpendicular),
                                flight.sideways.point.dot(flightAxis.perpendicular), flightProgress)
        let origin = center.point + (flight.center.point - center.point) * flightProgress
        let lateral = direction * shear + direction.perpendicular * width
        return Self(center: origin.vector, forward: (direction * reach).vector, sideways: lateral.vector)
    }

    /// The source trail is clipped out of the three-tip silhouette so its opening stays clear.
    public func trailOutside(from start: Vector2, to end: Vector2) -> [(start: Vector2, end: Vector2)] {
        let corners = tips.map(\.point)
        let from = start.point
        let to = end.point
        var enter = 0.0
        var exit = 1.0
        for index in corners.indices {
            let origin = corners[index]
            let edge = corners[(index + 1) % corners.count] - origin
            let a = edge.cross(from - origin)
            let b = edge.cross(to - origin)
            if a > 0 && b > 0 { return [(start, end)] }
            if a > 0 { enter = max(enter, a / (a - b)) }
            if b > 0 { exit = min(exit, a / (a - b)) }
            if enter > exit { return [(start, end)] }
        }
        let delta = to - from
        var outside = [(start: Vector2, end: Vector2)]()
        if enter > 0 { outside.append((start, (from + delta * enter).vector)) }
        if exit < 1 { outside.append(((from + delta * exit).vector, end)) }
        return outside
    }

    private func interpolate(_ a: Double, _ b: Double, _ progress: Double) -> Double {
        a + (b - a) * progress
    }
}

private extension Vector2 {
    var point: BattlePoint { BattlePoint(x: x, y: y) }
}

private extension BattlePoint {
    func cross(_ other: BattlePoint) -> Double { x * other.y - y * other.x }
}
