import Foundation

/// A short record of resolved player travel. Tail articulation is purely visual.
public struct SerpentineTail: Sendable {
    public static let linkCount = 5
    private static let linkLengths = [5.4, 6.2, 6.4, 6.2, 5.5]
    private static let restBends = [0.13, 0.42, 0.76, 0.91, 0.54]
    private static let sampleSpacing = 2.0
    private static let sampleCapacity = 56

    private var samples: [Vector2] = []
    private var head: Vector2?
    private var restHeading = 0.0

    public init() {}

    public mutating func reset(at position: Vector2, heading: Double) {
        head = position
        restHeading = heading
        samples.removeAll(keepingCapacity: true)
        samples.append(position)
    }

    public mutating func advance(to position: Vector2, heading: Double) {
        guard let last = samples.last, let head,
              hypot(position.x - head.x, position.y - head.y) < 70 else {
            reset(at: position, heading: heading)
            return
        }
        self.head = position
        if hypot(position.x - last.x, position.y - last.y) >= Self.sampleSpacing {
            samples.append(position)
            if samples.count > Self.sampleCapacity { samples.removeFirst() }
        }
    }

    /// Points are relative to the waist in world space, starting with the mounting pin.
    public func joints(heading: Double, scale: Double) -> [Vector2] {
        guard let head else { return Self.rest(heading: heading, scale: scale) }
        var chain: [Vector2] = [.zero]
        var cursor = head
        var sampleIndex = samples.count - 1
        var tangent = restHeading + .pi
        var direction = tangent
        for (linkIndex, length) in Self.linkLengths.enumerated() {
            let linkLength = length * scale
            var remaining = linkLength
            while sampleIndex >= 0, remaining > 1e-6 {
                let next = samples[sampleIndex]
                let dx = next.x - cursor.x, dy = next.y - cursor.y
                let distance = hypot(dx, dy)
                if distance > remaining {
                    tangent = atan2(dy, dx)
                    cursor = Vector2(x: cursor.x + dx / distance * remaining,
                                     y: cursor.y + dy / distance * remaining)
                    remaining = 0
                } else {
                    if distance > 1e-6 { tangent = atan2(dy, dx) }
                    cursor = next
                    remaining -= distance
                    sampleIndex -= 1
                }
            }
            let restDirection = tangent + Self.restBends[linkIndex] * remaining / linkLength
            cursor.x += cos(restDirection) * remaining
            cursor.y += sin(restDirection) * remaining

            // Pull a rigid link toward the trail. The pin can rotate freely but the skirts
            // never collapse when two pieces of the trail pass through the same point.
            let joint = chain[linkIndex]
            let dx = cursor.x - head.x - joint.x, dy = cursor.y - head.y - joint.y
            let target = hypot(dx, dy) > linkLength * 0.22 ? atan2(dy, dx) : restDirection
            let turn = atan2(sin(target - direction), cos(target - direction))
            direction = linkIndex == 0 ? target : direction + min(0.93, max(-0.93, turn))
            chain.append(Vector2(x: joint.x + cos(direction) * linkLength,
                                 y: joint.y + sin(direction) * linkLength))
        }
        return chain
    }

    public static func rest(heading: Double, scale: Double, time: Double? = nil) -> [Vector2] {
        var chain: [Vector2] = [.zero]
        for (index, length) in linkLengths.enumerated() {
            let wave = time.map { sin($0 * 6 - Double(index) * 0.95) * 0.21 } ?? 0
            let angle = heading + .pi + restBends[index] + wave
            let joint = chain[index]
            chain.append(Vector2(x: joint.x + cos(angle) * length * scale,
                                 y: joint.y + sin(angle) * length * scale))
        }
        return chain
    }

}
