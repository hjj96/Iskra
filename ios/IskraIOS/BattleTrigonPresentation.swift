import IskraCore
import SpriteKit
import UIKit

@MainActor
final class BattleTrigonPresentation: SKNode {
    private static let finishes: [String: FinishBook] = {
        guard let data = NSDataAsset(name: "TrigonFlightGeometry")?.data else { return [:] }
        return (try? JSONDecoder().decode([String: FinishBook].self, from: data)) ?? [:]
    }()

    private var frames: [Int: FrameNode] = [:]
    private var mounted: [Int: (style: String, frame: FrameNode)] = [:]

    private static let defaultPalette = [
        "body": "#283F51", "armor": "#719CAA", "edge": "#101F2C", "core": "#E8FFFF",
        "contact": "#ACF6ED", "color": "#58DAD4", "wake": "#5CCEFF", "trailCore": "#CFF7FF"
    ]

    private static func shape(evolution: EvolutionID?, stage: Int, port: Int) -> String {
        evolution == .longcurve ? "longcurve" : port == 1 ? "secondary" : "rank\(stage)"
    }

    private static func widthFactor(_ evolution: EvolutionID?, _ stage: Int, _ port: Int) -> Double {
        evolution == .longcurve ? 1.08 : port == 1 ? 0.81 : 0.86 + Double(min(4, max(1, stage))) * 0.035
    }

    // The two original socket circuits stay in the rear emitters, independent of the third visual tine.
    static func socketTracks(tips: [CGPoint], evolution: EvolutionID?, stage: Int, port: Int) -> [[CGPoint]] {
        guard let pose = TriangleArtProjection(seatTips: tips.map(\.vector)) else { return [] }
        let span = widthFactor(evolution, stage, port)
        return [-1.0, 1.0].map { side in
            Layout.lightGuide(span: span, side: side).map { point in
                let p = pose.project(lateral: point.lateral, forward: point.forward)
                return CGPoint(x: p.x, y: p.y)
            }
        }
    }

    private static func makeFrame(evolution: EvolutionID?, stage: Int, port: Int, rarity: WeaponRarity?,
                                  inFlight: Bool) -> FrameNode {
        let shape = Self.shape(evolution: evolution, stage: stage, port: port)
        let palette = Self.finishes[shape]?.palettes[rarity?.rawValue ?? "unfitted"] ?? Self.defaultPalette
        let span = widthFactor(evolution, stage, port)
        return FrameNode(layout: Layout.openPrism(span: span), shape: shape,
                         palette: Self.defaultPalette.merging(palette) { _, fitted in fitted },
                         secondary: port == 1, inFlight: inFlight)
    }

    // The long contour is intentionally off-centre on its bracket. The projected
    // art centroid, not the simulation's latch point, sets thickness on both sides.
    private static func seatRadius(_ pose: TriangleArtProjection) -> Double {
        pose.tips.map { hypot($0.x - pose.center.x, $0.y - pose.center.y) }.max() ?? 1
    }

    func hideMounted() {
        for entry in mounted.values { entry.frame.isHidden = true }
    }

    func renderMounted(_ mount: EquippedWeapon, port: Int, tips: [CGPoint], depth: CGFloat,
                       zoom: CGFloat, reduceMotion: Bool) {
        guard let pose = TriangleArtProjection(seatTips: tips.map(\.vector)) else { return }
        let rarity = mount.variantDefinition?.rarity
        let style = Self.shape(evolution: mount.evolution, stage: mount.stage, port: port) + (rarity?.rawValue ?? "")
        let frame: FrameNode
        if let current = mounted[port], current.style == style {
            frame = current.frame
        } else {
            mounted[port]?.frame.removeFromParent()
            frame = Self.makeFrame(evolution: mount.evolution, stage: mount.stage, port: port, rarity: rarity, inFlight: false)
            frame.name = "hero-trigon-prism-mounted-\(port)"
            mounted[port] = (style, frame)
            addChild(frame)
        }
        let radius = Self.seatRadius(pose)
        frame.isHidden = false
        frame.zPosition = depth
        frame.render(pose, tilt: CGPoint(x: 0, y: 1), wake: [], radius: radius, separation: 0,
                     age: 0, phase: .outbound, cameraScale: zoom, reduceMotion: reduceMotion)
    }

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
            frame = Self.makeFrame(evolution: projectile.evolution, stage: flight.stage, port: flight.port,
                                   rarity: flight.editionRarity, inFlight: true)
            frame.name = "hero-trigon-prism-flight"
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
            let seatedRadius = Self.seatRadius(seated)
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

// Decode only the authored finishes. Old triangular polygons are not part of this silhouette.
private struct FinishBook: Decodable {
    let palettes: [String: [String: String]]
}

private struct Layout {
    let span: Double
    let guides: [[Point]]

    static func lightGuide(span: Double, side: Double) -> [Point] {
        let width = span * side
        return [Point(lateral: 0.467 * width, forward: -0.361),
                Point(lateral: 0.384 * width, forward: -0.201),
                Point(lateral: 0.306 * width, forward: -0.036)]
    }

    static func openPrism(span: Double) -> Self {
        Self(span: span, guides: [-1.0, 1.0].map { side in lightGuide(span: span, side: side) })
    }

    // Tine zero is the forward housing. The two independent rear housings are
    // still keyed to the existing launch/latch tracks. The center is actual air.
    func deployed(_ point: Point, piece: Int, opening: Double) -> Point {
        if piece == 0 {
            return Point(lateral: point.lateral, forward: point.forward + 0.055 * opening)
        }
        let sign = piece == 1 ? -1.0 : 1.0
        return Point(lateral: point.lateral + 0.050 * span * sign * opening,
                     forward: point.forward - 0.014 * opening)
    }

    func relief(shape: String) -> Relief {
        let apex: Double, shoulder: Double, crown: Double, shaft: Double
        switch shape {
        case "secondary": (apex, shoulder, crown, shaft) = (0.724, 0.606, 0.129, 0.164)
        case "longcurve": (apex, shoulder, crown, shaft) = (0.886, 0.669, 0.109, 0.213)
        case "rank4":     (apex, shoulder, crown, shaft) = (0.830, 0.722, 0.165, 0.200)
        case "rank3":     (apex, shoulder, crown, shaft) = (0.808, 0.692, 0.149, 0.190)
        case "rank2":     (apex, shoulder, crown, shaft) = (0.774, 0.673, 0.133, 0.177)
        default:          (apex, shoulder, crown, shaft) = (0.749, 0.645, 0.117, 0.170)
        }
        func points(_ pairs: [(Double, Double)], side: Double = 1) -> [Point] {
            pairs.map { Point(lateral: $0.0 * side * span, forward: $0.1) }
        }
        let shaftShoulder = 0.464 + (apex - 0.749) * 0.60
        let nose = points([(-shaft * 0.47, 0.276), (-shaft, 0.374),
                           (-shaft * 0.86, shaftShoulder), (-0.063, apex - 0.129), (0, apex),
                           (0.063, apex - 0.129), (shaft * 0.86, shaftShoulder),
                           (shaft, 0.374), (shaft * 0.47, 0.276)])
        let lens = points([(-0.034, 0.420), (0, 0.385), (0.034, 0.420), (0, apex - 0.102)])
        var panels = [Block(points: nose, depth: 0.21)]
        var facets = [points([(0, 0.297), (shaft * 0.80, 0.384),
                              (shaft * 0.70, shaftShoulder), (0.050, apex - 0.132), (0, apex - 0.028)])]
        var rims = [Array(nose[1...7])]
        var tips: [Point] = []
        for side in [-1.0, 1.0] {
            let cheek = points([(0.186, -0.097), (0.242, 0.058), (0.352, crown),
                                (0.438, 0.018), (0.524, -0.138), (shoulder, -0.341),
                                (shoulder - 0.093, -0.458), (0.400, -0.464),
                                (0.301, -0.353), (0.231, -0.229)], side: side)
            panels.append(Block(points: cheek, depth: 0.17))
            facets.append(points([(0.339, 0.074), (0.423, 0.003), (0.508, -0.142),
                                  (shoulder - 0.029, -0.343), (shoulder - 0.114, -0.416),
                                  (0.459, -0.260)], side: side))
            rims.append(Array(cheek[2...7]))
            tips.append(Point(lateral: 0.345 * side * span, forward: 0.060))
        }
        return Relief(panels: panels, facets: facets, rims: rims, lens: lens, tips: tips)
    }
}

private struct Point {
    let lateral: Double
    let forward: Double
}

private struct Block {
    let points: [Point]
    let depth: Double
}

private struct Relief {
    let panels: [Block]
    let facets: [[Point]]
    let rims: [[Point]]
    let lens: [Point]
    let tips: [Point]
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
    private let relief: Relief
    private let palette: [String: UIColor]
    private let returnTrailCore: UIColor
    private let secondary: Bool
    private let trailRoots: [Point]
    private var panels: [PanelNodes] = []
    private var traces: [TraceNodes] = []
    private var trails: [(outer: SKShapeNode, core: SKShapeNode)] = []
    private lazy var facets = layer(2.2, fill: .iskra(0x21556D))
    private lazy var rims = layer(2.3, stroke: color("color"))
    private lazy var lens = layer(2.4, fill: color("color"), stroke: .iskra(0x020B1B))
    private lazy var lensLight = layer(2.5, fill: color("core"))
    private lazy var leadingEdge = layer(4.9)
    private lazy var leadingCore = layer(4.91)

    init(layout: Layout, shape: String, palette: [String: String], secondary: Bool, inFlight: Bool) {
        self.layout = layout
        self.relief = layout.relief(shape: shape)
        self.palette = palette.compactMapValues(UIColor.iskraHex)
        self.returnTrailCore = Self.highlight(palette["wake"])
        self.secondary = secondary
        self.trailRoots = layout.guides.compactMap { $0.first }
        super.init()
        zPosition = 32
        if shape == "longcurve" { facets.fillColor = .iskra(0x965129) }
        else if secondary { facets.fillColor = .iskra(0x503B8B) }
        for index in relief.panels.indices {
            let order = CGFloat(index) * 0.01
            let shell = UIColor.iskra(index == 0 ? 0x122C48 : 0x0A2137)
            panels.append(PanelNodes(bottom: layer(1 + order, fill: .iskra(0x030916)),
                                     walls: layer(1.005 + order, fill: .iskra(0x0C2037)),
                                     top: layer(2 + order, fill: shell, stroke: .iskra(0x03091A))))
        }
        for _ in layout.guides {
            traces.append(TraceNodes(outer: layer(3, stroke: color("color")),
                                     core: layer(4, stroke: color("core")),
                                     pulse: layer(5, stroke: .iskra(0xF7FFFF))))
        }
        guard inFlight else { return }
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
        // Deployment is continuous at the seat. Reduced Motion uses the fixed
        // mounted silhouette in flight rather than animating tines opening.
        let opening = reduceMotion ? 0 : separation * separation * (3 - 2 * separation)
        func project(_ point: Point, piece: Int) -> CGPoint {
            let deployed = layout.deployed(point, piece: piece, opening: opening)
            let projected = pose.project(lateral: deployed.lateral, forward: deployed.forward)
            return CGPoint(x: CGFloat(projected.x) - origin.x, y: CGFloat(projected.y) - origin.y)
        }

        // A rolled, narrow projection must not let the near side wall fill the aperture.
        // Limit just the underside using the lateral component of its projected depth.
        let cross = pose.forward.x * pose.sideways.y - pose.forward.y * pose.sideways.x
        let sidewaysShear = pose.forward.x * Double(tilt.y) - pose.forward.y * Double(tilt.x)
        let forwardShear = Double(tilt.x) * pose.sideways.y - Double(tilt.y) * pose.sideways.x
        let sideDrift = abs(sidewaysShear) * radius / max(1e-8, abs(cross))
        let forwardDrift = abs(forwardShear) * radius / max(1e-8, abs(cross))
        // The front tine can also cast a side wall along the aim axis. Keep
        // that wall short enough not to cover the aperture head-on.
        let maxDepth = min(0.076 * layout.span / max(1e-8, sideDrift),
                           0.116 / max(1e-8, forwardDrift))
        // Keep a dark channel even at maximum bank or with a very foreshortened second seat.
        let lateralWidth = abs(cross) / max(1e-8, hypot(pose.forward.x, pose.forward.y))
        let railUnit = min(unit, CGFloat(0.078 * layout.span * lateralWidth))
        for (index, nodes) in panels.enumerated() {
            let block = relief.panels[index]
            let depth = CGFloat(-radius * min(block.depth, maxDepth))
            let top = block.points.map { project($0, piece: index) }
            let bottom = top.map { CGPoint(x: $0.x + tilt.x * depth, y: $0.y + tilt.y * depth) }
            nodes.top.path = polygon(top)
            nodes.top.lineWidth = 0.88 * unit
            nodes.bottom.path = polygon(bottom)
            let walls = CGMutablePath()
            for i in top.indices {
                let next = (i + 1) % top.count
                walls.move(to: top[i])
                walls.addLine(to: top[next])
                walls.addLine(to: bottom[next])
                walls.addLine(to: bottom[i])
                walls.closeSubpath()
            }
            nodes.walls.path = walls
        }
        let bevel = CGMutablePath()
        let silhouette = CGMutablePath()
        for (index, face) in relief.facets.enumerated() {
            bevel.addLines(between: face.map { project($0, piece: index) })
            bevel.closeSubpath()
            let rim = relief.rims[index]
            silhouette.move(to: project(rim[0], piece: index))
            for corner in rim.dropFirst() { silhouette.addLine(to: project(corner, piece: index)) }
        }
        facets.path = bevel
        rims.path = silhouette
        rims.lineWidth = 0.74 * railUnit
        rims.alpha = 0.82
        let jewel = relief.lens.map { project($0, piece: 0) }
        lens.path = polygon(jewel)
        lens.lineWidth = 0.64 * railUnit
        lensLight.path = polygon([jewel[0], jewel[2], jewel[3]])

        let returning = phase == .returning
        let speed = phase == .turning ? 3.7 : 2.45
        let cycle = (age * speed).truncatingRemainder(dividingBy: 1)
        // The socket takes over near home; never restart the flight pulse at the dock boundary.
        let spark = returning ? 1 - cycle : cycle
        let sparkGain = min(1.0, max(0.0, (separation - 0.65) / 0.35))
        let sparksVisible = !reduceMotion && sparkGain > 0
        // Extend only the light, not the geometry. Both guides are exactly the socket path at rest.
        let extensionGain = reduceMotion ? 0.0 : separation
        let edge: CGMutablePath? = trails.isEmpty ? nil : CGMutablePath()
        for (i, nodes) in traces.enumerated() {
            let piece = i + 1
            let points = layout.guides[i].map { project($0, piece: piece) }
            let start = points[2]
            let tip = project(relief.tips[i], piece: piece)
            let end = CGPoint(x: start.x + (tip.x - start.x) * CGFloat(extensionGain),
                              y: start.y + (tip.y - start.y) * CGFloat(extensionGain))
            let path = CGMutablePath()
            path.addLines(between: points)
            if extensionGain > 0 { path.addLine(to: end) }
            nodes.outer.path = path
            nodes.outer.lineWidth = 2.10 * railUnit
            nodes.core.path = path
            nodes.core.lineWidth = 0.81 * railUnit
            nodes.pulse.path = sparksVisible ? pulse(on: points, at: spark) : nil
            nodes.pulse.lineWidth = 1.24 * railUnit
            nodes.pulse.alpha = CGFloat(sparkGain)
            // A separate move for each wing prevents a line through the central opening.
            edge?.move(to: returning ? points[0] : points[1])
            if !returning { edge?.addLine(to: start) }
            edge?.addLine(to: returning ? points[1] : end)
        }
        guard !trails.isEmpty else { return }
        leadingEdge.path = edge
        leadingEdge.strokeColor = color(returning ? "wake" : "color")
        let accentWidth: CGFloat = returning ? 2.34 : 2.65
        leadingEdge.lineWidth = min(accentWidth * railUnit, CGFloat(0.172 * layout.span * lateralWidth))
        leadingEdge.alpha = CGFloat(separation) * 0.76
        leadingCore.path = edge
        leadingCore.strokeColor = returning ? returnTrailCore : color("core")
        leadingCore.lineWidth = (returning ? 0.63 : 1.02) * railUnit
        leadingCore.alpha = CGFloat(separation) * 0.90

        drawTrails(from: pose, wake: wake, origin: origin, separation: separation, opening: opening,
                   width: cameraScale, returning: returning, reduceMotion: reduceMotion)
    }

    private func drawTrails(from pose: TriangleArtProjection, wake: [TriangleArtProjection], origin: CGPoint,
                            separation: Double, opening: Double, width: CGFloat, returning: Bool, reduceMotion: Bool) {
        guard !wake.isEmpty else {
            for trail in trails {
                trail.outer.isHidden = true
                trail.core.isHidden = true
            }
            return
        }
        let count = wake.count
        let tint = color(returning ? "wake" : "color")
        let coreTint = returning ? returnTrailCore : color("trailCore")
        let footprint = pose.tips.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
        let samples = [pose] + wake
        let rails = trailRoots.enumerated().map { index, root in
            samples.map { sample -> CGPoint in
                let tine = layout.deployed(root, piece: index + 1, opening: opening)
                let point = sample.project(lateral: tine.lateral, forward: tine.forward)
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
