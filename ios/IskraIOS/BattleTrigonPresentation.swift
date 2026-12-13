import IskraCore
import SpriteKit
import UIKit

@MainActor
final class BattleTrigonPresentation: SKNode {
    private static let layouts: [String: Layout] = {
        guard let data = NSDataAsset(name: "TrigonFlightGeometry")?.data else { return [:] }
        return (try? JSONDecoder().decode([String: Layout].self, from: data)) ?? [:]
    }()

    private var frames: [Int: FrameNode] = [:]

    func wakeIntersects(_ viewport: CGRect, flight: TriangleFlightPresentation, center: CGPoint, padding: CGFloat,
                        groundScale: CGFloat, cameraScale: CGFloat, reduceMotion: Bool) -> Bool {
        guard !flight.wake.isEmpty else { return false }
        var left = center.x, right = center.x, bottom = center.y, top = center.y
        for sample in Self.visibleWake(flight, from: center, before: .infinity, groundScale: groundScale,
                                       cameraScale: cameraScale, reduceMotion: reduceMotion) {
            let point = Self.project(sample.position, groundScale: groundScale)
            left = min(left, point.x)
            right = max(right, point.x)
            bottom = min(bottom, point.y)
            top = max(top, point.y)
        }
        return CGRect(x: left - padding, y: bottom - padding, width: right - left + 2 * padding,
                      height: top - bottom + 2 * padding).intersects(viewport)
    }

    func render(_ projectile: ProjectileState, flight: TriangleFlightPresentation, center: CGPoint,
                heading: Double, bank: Double, age: Double, dock: (center: CGPoint, tips: [CGPoint])?,
                groundScale: CGFloat, cameraScale: CGFloat, reduceMotion: Bool) {
        let frame: FrameNode
        if let existing = frames[projectile.id] {
            frame = existing
        } else {
            let shape = projectile.evolution == .longcurve ? "longcurve" : flight.port == 1 ? "secondary" : "rank\(flight.stage)"
            guard let layout = Self.layouts[shape],
                  let palette = layout.palettes[flight.editionRarity?.rawValue ?? "unfitted"] else { return }
            frame = FrameNode(layout: layout, palette: palette, secondary: flight.port == 1)
            frames[projectile.id] = frame
            addChild(frame)
        }

        let radius = projectile.radius
        let lastOutboundAge = flight.wake.first(where: { $0.phase != .returning })?.age
        func returnProgress(_ phase: TriangleFlightPhase, age: Double) -> Double {
            guard phase == .returning, !reduceMotion else { return 0 }
            guard let lastOutboundAge else { return 1 }
            let progress = min(1, max(0, (age - lastOutboundAge) / 0.12))
            return progress * progress * (3 - 2 * progress)
        }
        let flying = BladePlane(center: center, heading: heading, radius: radius, bank: reduceMotion ? 0 : bank,
                                side: flight.turnSide, returnProgress: returnProgress(flight.phase, age: age),
                                groundScale: Double(groundScale))
        let reach = radius + 14 * Double(cameraScale)
        var displayed = flying.projection
        var displayedRadius = radius
        var separation = 1.0
        if let dock, flight.phase != .turning, flight.phase == .returning || flight.outboundTravel <= reach,
           let seated = TriangleArtProjection(seatTips: dock.tips.map(\.vector)) {
            let gap = Double(hypot(center.x - dock.center.x, center.y - dock.center.y))
            separation = TriangleArtProjection.separationProgress(distance: gap, reach: reach)
            displayed = seated.blended(toward: flying.projection, flightProgress: separation)
            let seatedRadius = Double(dock.tips.map { hypot($0.x - dock.center.x, $0.y - dock.center.y) }.max() ?? 0)
            displayedRadius = seatedRadius + (radius - seatedRadius) * separation
        }
        let wake = separation < 0.27 ? [] : Self.visibleWake(flight, from: center, before: age,
            groundScale: groundScale, cameraScale: cameraScale, reduceMotion: reduceMotion).map { sample in
            BladePlane(center: Self.project(sample.position, groundScale: groundScale), heading: sample.heading,
                       radius: radius, bank: reduceMotion ? 0 : sample.bank, side: flight.turnSide,
                       returnProgress: returnProgress(sample.phase, age: sample.age), groundScale: Double(groundScale)).projection
        }
        // Over the last few points the projected blade has exactly the receiver's three tips.
        // Blend its depth direction too, so no rolled edge is left above the fork at contact.
        let tilt = CGPoint(x: flying.normal.x * separation, y: 1 + (flying.normal.y - 1) * separation)
        frame.render(displayed, tilt: tilt, wake: wake, radius: displayedRadius, separation: separation,
                     age: age, phase: flight.phase, cameraScale: cameraScale, reduceMotion: reduceMotion)
    }

    func keep(visible: Set<Int>) {
        for id in frames.keys where !visible.contains(id) {
            frames.removeValue(forKey: id)?.removeFromParent()
        }
    }

    private static func visibleWake(_ flight: TriangleFlightPresentation, from center: CGPoint, before age: Double,
                                    groundScale: CGFloat, cameraScale: CGFloat,
                                    reduceMotion: Bool) -> [TriangleFlightWakeSample] {
        let count = reduceMotion ? 3 : flight.port == 1 ? 6 : 10
        let reach: CGFloat = reduceMotion ? 13 : flight.port == 1 ? 24 : flight.phase == .returning ? 33 : 37
        // Bound by screen distance as well as sample count. A fast return cannot paint across a warning.
        let limit = reach * cameraScale
        var result: [TriangleFlightWakeSample] = []
        var previous = center
        var distance: CGFloat = 0
        for sample in flight.wake where sample.age < age - 1e-8 {
            let point = project(sample.position, groundScale: groundScale)
            distance += hypot(point.x - previous.x, point.y - previous.y)
            guard distance <= limit, result.count < count else { break }
            result.append(sample)
            previous = point
        }
        return result
    }

    private static func project(_ position: Vector2, groundScale: CGFloat) -> CGPoint {
        CGPoint(x: position.x, y: CGFloat(position.y) * groundScale)
    }
}

/// Roll the source hull around its length and project its thickness along the rotated normal.
private struct BladePlane {
    let projection: TriangleArtProjection
    let normal: CGPoint

    init(center: CGPoint, heading: Double, radius: Double, bank: Double, side: Double,
         returnProgress: Double, groundScale: Double) {
        let roll = max(0, min(1, bank)) * side * 0.36
        let pitch = -0.19 * returnProgress
        let forwardX = cos(heading), forwardY = sin(heading) * groundScale
        let lateralX = -sin(heading), lateralY = cos(heading) * groundScale
        let pitchedX = -forwardX * sin(pitch), pitchedY = cos(pitch) - forwardY * sin(pitch)
        let sideX = radius * (lateralX * cos(roll) + pitchedX * sin(roll))
        let sideY = radius * (lateralY * cos(roll) + pitchedY * sin(roll))
        let noseX = radius * forwardX * cos(pitch), noseY = radius * (forwardY * cos(pitch) + sin(pitch))
        let x = Double(center.x), y = Double(center.y) + radius * bank * 0.16
        let edge = sqrt(3.0) / 2
        let tips = [Vector2(x: x + noseX, y: y + noseY),
                    Vector2(x: x - noseX / 2 - sideX * edge, y: y - noseY / 2 - sideY * edge),
                    Vector2(x: x - noseX / 2 + sideX * edge, y: y - noseY / 2 + sideY * edge)]
        projection = TriangleArtProjection(seatTips: tips)
            ?? TriangleArtProjection.flying(center: center.vector, heading: heading, radius: radius, bank: bank, groundScale: groundScale)
        normal = CGPoint(x: pitchedX * cos(roll) - lateralX * sin(roll), y: pitchedY * cos(roll) - lateralY * sin(roll))
    }
}

private struct Layout: Decodable {
    let blocks: [Block]
    let traces: [Trace]
    let palettes: [String: [String: String]]
}

private struct Block: Decodable {
    let points: [Point]
    let tone: String
    let depth: Double
}

private struct Trace: Decodable {
    enum Kind: String, Decodable { case seam, contact, beam, signal }
    let points: [Point]
    let kind: Kind
}

private struct Point: Decodable {
    let lateral: Double
    let forward: Double

    init(lateral: Double, forward: Double) {
        self.lateral = lateral
        self.forward = forward
    }

    init(from decoder: Decoder) throws {
        var pair = try decoder.unkeyedContainer()
        lateral = try pair.decode(Double.self)
        forward = try pair.decode(Double.self)
    }
}

@MainActor
private final class FrameNode: SKNode {
    private struct PanelNodes {
        let bottom: SKShapeNode
        let walls: SKShapeNode
        let top: SKShapeNode
    }

    private struct TraceNodes {
        let outer: SKShapeNode
        let core: SKShapeNode
        let pulse: SKShapeNode
    }

    private let layout: Layout
    private let palette: [String: UIColor]
    private let returnTrailCore: UIColor
    private let secondary: Bool
    private var panels: [PanelNodes] = []
    private var traces: [TraceNodes] = []
    private var trails: [(outer: SKShapeNode, core: SKShapeNode)] = []
    private lazy var leadingEdge = layer(4.9)
    private lazy var leadingCore = layer(4.91)

    init(layout: Layout, palette: [String: String], secondary: Bool) {
        self.layout = layout
        self.palette = palette.compactMapValues(UIColor.iskraHex)
        self.returnTrailCore = Self.highlight(palette["wake"])
        self.secondary = secondary
        super.init()
        zPosition = 32
        for (index, panel) in layout.blocks.enumerated() {
            let order = CGFloat(index) * 0.01
            panels.append(PanelNodes(bottom: layer(1 + order, fill: .iskra(0x0A1422)),
                                     walls: layer(1.005 + order, fill: .iskra(0x162437)),
                                     top: layer(2 + order, fill: color(panel.tone), stroke: color("edge"))))
        }
        for (index, trace) in layout.traces.enumerated() {
            let outerColor: UIColor
            switch trace.kind {
            case .seam: outerColor = color("edge")
            case .contact: outerColor = color("contact")
            case .beam, .signal: outerColor = color("color")
            }
            let order = CGFloat(index) * 0.01
            traces.append(TraceNodes(outer: layer(3 + order, stroke: outerColor),
                                     core: layer(4 + order, stroke: color("core")),
                                     pulse: layer(5 + order, stroke: .iskra(0xF7FFFF))))
        }
        for _ in 0..<(secondary ? 6 : 10) {
            let outer = layer(0)
            let core = layer(0.1)
            trails.append((outer, core))
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(_ pose: TriangleArtProjection, tilt: CGPoint, wake: [TriangleArtProjection], radius: Double,
                separation: Double, age: Double, phase: TriangleFlightPhase, cameraScale: CGFloat,
                reduceMotion: Bool) {
        position = CGPoint(x: pose.center.x, y: pose.center.y)
        let origin = position
        let unit = min(cameraScale, max(0.4 * cameraScale, CGFloat(radius / 17)))
        func project(_ point: Point) -> CGPoint {
            let projected = pose.project(lateral: point.lateral, forward: point.forward)
            return CGPoint(x: CGFloat(projected.x) - origin.x, y: CGFloat(projected.y) - origin.y)
        }

        for (block, nodes) in zip(layout.blocks, panels) {
            let depth = CGFloat(-radius * block.depth)
            let top = block.points.map(project)
            let bottom = top.map { CGPoint(x: $0.x + tilt.x * depth, y: $0.y + tilt.y * depth) }
            nodes.top.path = polygon(top)
            nodes.top.lineWidth = 0.92 * unit
            nodes.bottom.path = polygon(bottom)
            let walls = CGMutablePath()
            for i in top.indices {
                let next = (i + 1) % top.count
                walls.addPath(polygon([top[i], top[next], bottom[next], bottom[i]]), transform: .identity)
            }
            nodes.walls.path = walls
        }

        let returning = phase == .returning
        let speed = phase == .turning ? 3.7 : 2.45
        let cycle = (age * speed).truncatingRemainder(dividingBy: 1)
        let spark = returning && separation < 1 ? 1 - separation : returning ? 1 - cycle : cycle
        let sparksVisible = !reduceMotion && separation > 0.65
        for (trace, nodes) in zip(layout.traces, traces) {
            let points = trace.points.map(project)
            let path = CGMutablePath()
            path.addLines(between: points)
            nodes.outer.path = path
            switch trace.kind {
            case .seam: nodes.outer.lineWidth = 0.86 * unit
            case .contact: nodes.outer.lineWidth = 1.7 * unit
            case .beam, .signal:
                nodes.outer.strokeColor = color(returning && separation > 0.55 ? "wake" : "color")
                nodes.outer.lineWidth = (trace.kind == .beam ? 1.97 : 1.58) * unit
                nodes.core.path = path
                nodes.core.lineWidth = (trace.kind == .beam ? 0.76 : 0.9) * unit
            }
            nodes.pulse.path = trace.kind == .beam && sparksVisible ? pulse(on: points, at: spark) : nil
            nodes.pulse.lineWidth = 1.2 * unit
        }
        let edge = CGMutablePath()
        if returning {
            // Draw light down the rails toward the fork as the hull settles into its slot.
            let shift = reduceMotion ? 0 : (1 - separation) * 0.26
            for side in [-1.0, 1.0] {
                edge.move(to: project(Point(lateral: side * (0.66 - shift), forward: -0.30 + shift)))
                edge.addLine(to: project(Point(lateral: side * (0.38 - shift), forward: 0.17 + shift)))
            }
        } else {
            edge.addLines(between: [project(Point(lateral: -0.18, forward: 0.64)),
                                    project(Point(lateral: 0, forward: 0.92)),
                                    project(Point(lateral: 0.18, forward: 0.64))])
        }
        leadingEdge.path = edge
        leadingEdge.strokeColor = color(returning ? "wake" : "color")
        leadingEdge.lineWidth = (returning ? 1.55 : 2.45) * unit
        leadingEdge.alpha = CGFloat(separation) * 0.76
        leadingCore.path = edge
        leadingCore.strokeColor = returning ? returnTrailCore : color("core")
        leadingCore.lineWidth = (returning ? 0.63 : 1.02) * unit
        leadingCore.alpha = CGFloat(separation) * 0.90

        drawTrails(from: pose, wake: wake, origin: origin, separation: separation, width: cameraScale,
                   returning: returning, reduceMotion: reduceMotion)
    }

    private func drawTrails(from pose: TriangleArtProjection, wake: [TriangleArtProjection], origin: CGPoint, separation: Double,
                            width: CGFloat, returning: Bool, reduceMotion: Bool) {
        let count = wake.count
        let tint = color(returning ? "wake" : "color")
        let coreTint = returning ? returnTrailCore : color("trailCore")
        let footprint = pose.tips.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
        let samples = [pose] + wake
        let rails = [-0.64, 0.64].map { lateral in
            samples.map { sample -> CGPoint in
                let point = sample.project(lateral: lateral, forward: -0.39)
                return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
            }
        }
        let normals = rails.map(ribbonNormals)
        let spread: CGFloat = reduceMotion ? 0.5 : secondary ? 1.2 : 2.15
        let coreCount = Int(ceil(Double(count) * 0.44))
        for (i, trail) in trails.enumerated() {
            trail.outer.isHidden = i >= count
            trail.core.isHidden = i >= coreCount || reduceMotion
            guard i < count else { continue }
            let fade = CGFloat(1 - Double(i) / Double(count))
            let nextFade = CGFloat(1 - Double(i + 1) / Double(count))
            func ribbon(_ first: CGFloat, _ last: CGFloat) -> CGPath {
                let path = CGMutablePath()
                for (line, axes) in zip(rails, normals) {
                    let a = line[i], b = line[i + 1]
                    let start = axes[i], end = axes[i + 1]
                    let sides = [
                        CGPoint(x: a.x + start.x * first, y: a.y + start.y * first),
                        CGPoint(x: b.x + end.x * last, y: b.y + end.y * last),
                        CGPoint(x: b.x - end.x * last, y: b.y - end.y * last),
                        CGPoint(x: a.x - start.x * first, y: a.y - start.y * first)
                    ]
                    appendOutside(sides, silhouette: footprint, to: path)
                }
                return path
            }
            let half = width / 2
            trail.outer.path = ribbon((1 + fade * spread) * half, i + 1 < count ? (1 + nextFade * spread) * half : 0)
            trail.outer.fillColor = tint
            trail.outer.alpha = fade * fade * CGFloat(separation) * (reduceMotion ? 0.36 : 0.59)
            if !trail.core.isHidden {
                let endpoint = i + 1 < coreCount ? (0.55 + 0.76 * nextFade) * half : 0
                trail.core.path = ribbon((0.55 + 0.76 * fade) * half, endpoint)
                trail.core.fillColor = coreTint
                trail.core.alpha = 0.58 * CGFloat(separation) * fade
            }
        }
    }

    private func ribbonNormals(_ points: [CGPoint]) -> [CGPoint] {
        points.indices.map { index in
            let previous = points[max(0, index - 1)]
            let next = points[min(points.count - 1, index + 1)]
            let x = next.x - previous.x, y = next.y - previous.y
            let length = hypot(x, y)
            return length > 1e-8 ? CGPoint(x: -y / length, y: x / length) : .zero
        }
    }

    /// Keep the full width of each ribbon out of the three-tip silhouette, including its open center.
    private func appendOutside(_ ribbon: [CGPoint], silhouette: [CGPoint], to path: CGMutablePath) {
        var remainder = ribbon
        for i in silhouette.indices {
            guard var previous = remainder.last else { return }
            let a = silhouette[i], b = silhouette[(i + 1) % silhouette.count]
            func signedDistance(_ point: CGPoint) -> CGFloat {
                (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
            }
            var oldDistance = signedDistance(previous)
            var outside: [CGPoint] = []
            var inside: [CGPoint] = []
            for point in remainder {
                let distance = signedDistance(point)
                if (oldDistance > 0) != (distance > 0) {
                    let progress = oldDistance / (oldDistance - distance)
                    let crossing = CGPoint(x: previous.x + (point.x - previous.x) * progress,
                                           y: previous.y + (point.y - previous.y) * progress)
                    outside.append(crossing)
                    inside.append(crossing)
                }
                if distance > 0 { outside.append(point) } else { inside.append(point) }
                previous = point
                oldDistance = distance
            }
            if outside.count >= 3 { path.addPath(polygon(outside), transform: .identity) }
            remainder = inside
        }
    }

    private func layer(_ depth: CGFloat, fill: UIColor = .clear, stroke: UIColor = .clear) -> SKShapeNode {
        let node = SKShapeNode()
        node.zPosition = depth
        node.fillColor = fill
        node.strokeColor = stroke
        node.lineCap = .round
        node.lineJoin = .round
        node.lineWidth = 0
        addChild(node)
        return node
    }

    private func color(_ name: String) -> UIColor { palette[name] ?? .clear }

    private static func highlight(_ hex: String?) -> UIColor {
        guard let hex, let rgb = UInt32(hex.dropFirst(), radix: 16) else { return .white }
        func channel(_ shift: UInt32) -> CGFloat {
            ((CGFloat((rgb >> shift) & 255) * 0.45 + 255 * 0.55).rounded()) / 255
        }
        return UIColor(red: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }

    private func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    private func pulse(on points: [CGPoint], at progress: Double) -> CGPath {
        let path = CGMutablePath()
        let spanCount = points.count - 1
        let start = max(0, progress - 0.11) * Double(spanCount)
        let end = min(1, progress + 0.11) * Double(spanCount)
        for (i, a) in points.dropLast().enumerated() {
            let from = CGFloat(max(0, start - Double(i)))
            let to = CGFloat(min(1, end - Double(i)))
            guard from < to else { continue }
            let b = points[i + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            path.move(to: CGPoint(x: a.x + dx * from, y: a.y + dy * from))
            path.addLine(to: CGPoint(x: a.x + dx * to, y: a.y + dy * to))
        }
        return path
    }
}

private extension CGPoint {
    var vector: Vector2 { Vector2(x: Double(x), y: Double(y)) }
}
