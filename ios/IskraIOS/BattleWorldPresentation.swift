import Foundation
import IskraCore
import SpriteKit
import UIKit

/// Renders the world geometry described by a battle snapshot. Floor markers
/// and raised sprites share the same projected origin and use separate depths.
@MainActor
final class BattleWorldPresentation: SKNode {
    private struct Frame {
        let size: CGSize
        let anchor: CGPoint

        init?(_ data: [Double]?) {
            guard let data, data.count == 4, data[0] > 0, data[1] > 0 else { return nil }
            size = CGSize(width: data[0], height: data[1])
            anchor = CGPoint(x: data[2], y: data[3])
        }

        func bounds(at point: CGPoint) -> CGRect {
            CGRect(x: point.x - size.width * anchor.x, y: point.y - size.height * anchor.y,
                   width: size.width, height: size.height)
        }
    }

    /// A cosmetic, projected volume at the vent mouth. Not a warning or collision shape.
    @MainActor private final class CryoVentBreath: SKSpriteNode {
        private typealias Vertex = (CGFloat, CGFloat, CGFloat)
        private static let silhouette = CGRect(x: -19, y: -3, width: 38, height: 45)
        private static let surface: SKTexture = {
            let bounds = silhouette
            let options = UIGraphicsImageRendererFormat()
            options.scale = 2
            options.opaque = false
            let image = UIGraphicsImageRenderer(size: bounds.size, format: options).image { output in
                let ctx = output.cgContext
                ctx.translateBy(x: -bounds.minX, y: bounds.maxY)
                ctx.scaleBy(x: 1, y: -1)
                let space = CGColorSpaceCreateDeviceRGB()

                func face(_ color: UInt32, strength: CGFloat, _ vertices: [Vertex]) {
                    let rgb = UIColor.iskra(color)
                    let colors = [rgb.withAlphaComponent(strength).cgColor,
                                  rgb.withAlphaComponent(strength * 0.58).cgColor,
                                  rgb.withAlphaComponent(0).cgColor] as CFArray
                    guard let vapor = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.52, 1]) else { return }
                    let points = vertices.map { CGPoint(x: $0.0, y: $0.1 * 0.74 + $0.2) }
                    let bottom = points.map(\.y).min() ?? 0
                    let top = points.map(\.y).max() ?? 1
                    ctx.saveGState()
                    ctx.beginPath()
                    ctx.addLines(between: points)
                    ctx.closePath()
                    ctx.clip()
                    ctx.drawLinearGradient(vapor, start: CGPoint(x: 0, y: bottom), end: CGPoint(x: 0, y: top), options: [])
                    ctx.restoreGState()
                }

                // Front and rear fins share a narrow root but separate in height.
                face(0x5E9BAF, strength: 0.29, [(-8,2,0),(-12,4,11),(-15.5,5,21),(-15,5,28),(-10,6,36),
                                                (-4,5,32),(-5,3,20),(-2,2,10),(0,1,1)])
                face(0x79B5C9, strength: 0.27, [(1,5,1),(4,7,10),(12,7,16),(16,7,23),(17,6,31),
                                                (9,5,29),(6,3,22),(1,3,17),(-2,3,6)])
                face(0xB0DDE4, strength: 0.49, [(-5,-1,2),(-9,0,13),(-7,1,25),(-3,4,34),(3,4,38),
                                                (7,3,33),(6,2,25),(8,1,15),(4,-1,7),(4,-2,2)])
                face(0xEBFAF7, strength: 0.30, [(-1,-1,2),(-3,-1,13),(-1,0,25),(2,1,30),
                                                (2,1,21),(4,0,12),(1,-1,7),(2,-2,2)])
                face(0xB4D3D7, strength: 0.25, [(7,2,7),(5,3,15),(9,4,22),(13,5,26),
                                                (11,4,20),(9,2,16),(10,2,10)])
            }
            let texture = SKTexture(image: image)
            texture.filteringMode = .linear
            return texture
        }()

        init() {
            let bounds = Self.silhouette
            super.init(texture: Self.surface, color: .white, size: bounds.size)
            anchorPoint = CGPoint(x: -bounds.minX / bounds.width, y: -bounds.minY / bounds.height)
            name = "cryo-vent-breath"
            isHidden = true
        }

        required init?(coder: NSCoder) { nil }

        func apply(progress raw: Double, reduceMotion: Bool) {
            func ease(_ value: CGFloat) -> CGFloat {
                let t = min(1, max(0, value))
                return t * t * (3 - 2 * t)
            }
            let progress = CGFloat(min(1, max(0, raw)))
            let breath = ease(progress / 0.13) * ease((1 - progress) / 0.26)
            alpha = (reduceMotion ? 0.34 : 0.56) * breath
            yScale = reduceMotion ? 0.84 : 0.65 + 0.35 * ease(progress / 0.29)
            xScale = reduceMotion ? 0.94 : 0.93 + 0.07 * ease(progress / 0.24)
            isHidden = breath <= 0.001
        }
    }

    /// A cosmetic shutter inside the existing contact rim, under every safety marking.
    @MainActor private final class OrbitalHatch: SKNode {
        private let leaves: [SKShapeNode]
        private let travel: CGFloat

        init(radius: CGFloat, groundScale: CGFloat) {
            func shape(_ regions: [[(CGFloat, CGFloat)]]) -> CGPath {
                let path = CGMutablePath()
                for region in regions {
                    path.addLines(between: region.map { CGPoint(x: $0.0 * radius, y: $0.1 * radius * groundScale) })
                    path.closeSubpath()
                }
                return path
            }
            let well = SKShapeNode(path: shape([[(-0.74,-0.23),(-0.67,-0.32),(0.67,-0.32),(0.74,-0.23),
                                                (0.74,0.23),(0.67,0.32),(-0.67,0.32),(-0.74,0.23)]]))
            well.fillColor = .iskra(0x080F1D)
            well.strokeColor = UIColor.iskra(0x687D96).withAlphaComponent(0.65)
            well.lineWidth = 0.9
            let groove = SKShapeNode(path: shape([[(-0.66,-0.29),(0.66,-0.29),(0.66,-0.235),(-0.66,-0.235)],
                                                   [(-0.66,0.235),(0.66,0.235),(0.66,0.29),(-0.66,0.29)]]))
            groove.fillColor = .iskra(0x2E3A4D)
            groove.strokeColor = .clear
            groove.zPosition = 0.002
            let slab: [(CGFloat, CGFloat)] = [(0.028,-0.205),(0.36,-0.205),(0.43,-0.15),
                                             (0.43,0.15),(0.36,0.205),(0.028,0.205)]
            leaves = [CGFloat(-1), 1].map { sign in
                let door = SKShapeNode(path: shape([slab.map { (sign * $0.0, $0.1) }]))
                door.fillColor = .iskra(0x32465F)
                door.strokeColor = UIColor.iskra(0xA6B7CD).withAlphaComponent(0.59)
                door.lineWidth = 0.85
                door.lineJoin = .round
                door.zPosition = 0.004
                return door
            }
            travel = radius * 0.31
            super.init()
            name = "orbital-hatch-mechanism"
            zPosition = 0.035
            addChild(well)
            addChild(groove)
            for leaf in leaves { addChild(leaf) }
        }

        required init?(coder: NSCoder) { nil }

        func apply(phase: BattleHazardPhase, progress raw: Double, reduceMotion: Bool) {
            func ease(_ value: CGFloat) -> CGFloat {
                let t = min(1, max(0, value))
                return t * t * (3 - 2 * t)
            }
            let p = CGFloat(min(1, max(0, raw)))
            let amount: CGFloat
            if reduceMotion {
                amount = phase == .active ? 1 : 0
            } else {
                switch phase {
                case .idle: amount = 1 - ease(p / 0.065)
                case .warning: amount = 0.16 * ease((p - 0.72) / 0.28)
                case .active: amount = 0.16 + 0.84 * ease(p / 0.18)
                }
            }
            leaves[0].position.x = -travel * amount
            leaves[1].position.x = travel * amount
        }
    }

    @MainActor private final class HazardNodes {
        let kind: BattleHazardKind
        let floor = SKNode()
        let shade = SKShapeNode()
        let zone = SKShapeNode()
        let signal = SKShapeNode()
        let response: [SKShapeNode]
        let model = SKSpriteNode()
        let endpoint = SKSpriteNode()
        let outline = SKNode()
        let outlineKeyline = SKShapeNode()
        let outlineEdge = SKShapeNode()
        let airlockMouth: SKShapeNode?
        var airlockHatch: OrbitalHatch?
        var cryoBreath: CryoVentBreath?
        var imageName: String?
        var radius: CGFloat = 0
        var solid = CGMutablePath() as CGPath
        var dashed = CGMutablePath() as CGPath

        init(kind: BattleHazardKind) {
            self.kind = kind
            airlockMouth = kind == .airlock ? SKShapeNode() : nil
            response = switch kind {
            case .press, .cryovent, .fence: [SKShapeNode()]
            case .geyser: [SKShapeNode(), SKShapeNode()]
            case .airlock, .current: []
            }
            for shape in response {
                shape.name = "floor-response-\(kind.rawValue)"
                shape.zPosition = 0.075
                shape.strokeColor = .clear
                shape.lineJoin = .round
                shape.isHidden = true
                floor.addChild(shape)
            }
        }
    }

    /// A tower's painter and its cover profile share the unpadded geometry.
    private struct NeonTowerHull {
        let base: [CGPoint]
        let plinth: [CGPoint]
        let column: [CGPoint]
        let collar: [CGPoint]
        let crown: [CGPoint]
        let aerial: CGPoint
        let tip: CGPoint

        init(floor: CGRect, height: CGFloat) {
            let x = floor.width * 0.49, y = floor.height * 0.49
            let corner = min(x, y) * 0.26
            let foot = [CGPoint(x: -x + corner, y: -y), CGPoint(x: x - corner, y: -y),
                        CGPoint(x: x, y: -y + corner), CGPoint(x: x, y: y - corner),
                        CGPoint(x: x - corner, y: y), CGPoint(x: -x + corner, y: y),
                        CGPoint(x: -x, y: y - corner), CGPoint(x: -x, y: -y + corner)]
            func ring(_ scale: CGFloat, _ lift: CGFloat) -> [CGPoint] {
                foot.map { CGPoint(x: $0.x * scale, y: $0.y * scale + lift) }
            }
            base = foot
            plinth = ring(0.99, height * 0.11)
            column = ring(0.85, height * 0.12)
            collar = ring(0.85, height * 0.90)
            crown = ring(0.72, height)
            let mount = CGPoint(x: floor.width * 0.5 * 0.45, y: height + floor.maxY * 0.48)
            aerial = mount
            tip = CGPoint(x: mount.x, y: mount.y + min(11, height * 0.15))
        }

        var coverOutline: [CGPoint] {
            [base[7], base[0], base[1], base[2], plinth[2], column[2], collar[2], crown[2], crown[3],
             crown[4], crown[5], crown[6], crown[7], collar[7], column[7], plinth[7]]
        }
    }

    private struct NeonTowerCover {
        private struct Segment {
            let origin: CGPoint
            let end: CGPoint
            let dx: CGFloat
            let dy: CGFloat
            let inverseLengthSquared: CGFloat

            init(_ a: CGPoint, _ b: CGPoint) {
                let x = b.x - a.x, y = b.y - a.y
                origin = a
                end = b
                dx = x
                dy = y
                inverseLengthSquared = 1 / max(0.0001, x * x + y * y)
            }

            func distanceSquared(to p: CGPoint) -> CGFloat {
                let x = p.x - origin.x, y = p.y - origin.y
                let t = min(1, max(0, (x * dx + y * dy) * inverseLengthSquared))
                let ex = x - t * dx, ey = y - t * dy
                return ex * ex + ey * ey
            }

            func crossesRightRay(from p: CGPoint) -> Bool {
                guard (origin.y > p.y) != (end.y > p.y) else { return false }
                return p.x < origin.x + (p.y - origin.y) * dx / dy
            }
        }

        private let perimeter: [Segment]
        private let mast: Segment
        private let cap: CGPoint

        init(hull: NeonTowerHull) {
            let outline = hull.coverOutline
            perimeter = outline.indices.map { Segment(outline[$0], outline[($0 + 1) % outline.count]) }
            mast = Segment(hull.aerial, hull.tip)
            cap = hull.tip
        }

        func weight(for p: CGPoint) -> CGFloat {
            var inside = false
            var boundary = CGFloat.greatestFiniteMagnitude
            for edge in perimeter {
                if edge.crossesRightRay(from: p) { inside.toggle() }
                boundary = min(boundary, edge.distanceSquared(to: p))
            }
            let signedDistance = sqrt(boundary) * (inside ? 1 : -1)
            func ease(_ value: CGFloat) -> CGFloat {
                let t = min(1, max(0, value))
                return t * t * (3 - 2 * t)
            }
            let columnWeight = ease((signedDistance + 7) / 8)
            // Weight the small mast and endcap separately, with the same soft
            // clearance for nearby hero pixels. Never use the aerial padding.
            let toMast = sqrt(mast.distanceSquared(to: p)) - 0.8
            let toCap = hypot(p.x - cap.x, p.y - cap.y) - 1.4
            let aerialWeight = ease((6 - min(toMast, toCap)) / 6)
            return max(columnWeight, aerialWeight)
        }
    }

    private struct ObstacleNodes {
        let floor: SKNode
        let model: SKNode
        let modelBounds: CGRect
        let towerCover: NeonTowerCover?

        init(floor: SKNode, model: SKNode, modelBounds: CGRect, towerCover: NeonTowerCover? = nil) {
            self.floor = floor
            self.model = model
            self.modelBounds = modelBounds
            self.towerCover = towerCover
        }

        func setVisible(_ visible: Bool) {
            floor.isHidden = !visible
            model.isHidden = !visible
        }
    }

    @MainActor private final class SupplementalHazardNodes {
        let floor = SKShapeNode()
        let zone = SKShapeNode()
        let hatch = SKShapeNode()
        let keyline = SKShapeNode()
        let rim = SKShapeNode()
        let signal = SKShapeNode()
        let model = SKSpriteNode()
        let secondModel = SKSpriteNode()
        var imageName: String?

        init(parent: SKNode) {
            floor.zPosition = 1
            zone.zPosition = 1.005
            zone.strokeColor = .clear
            hatch.zPosition = 1.01
            placeEdges(open: false)
            signal.lineCap = .round
            signal.lineJoin = .round
            keyline.lineCap = .round
            keyline.lineJoin = .round
            for child in layers { parent.addChild(child) }
        }

        var layers: [SKNode] { [floor, zone, hatch, keyline, rim, signal, model, secondModel] }

        func placeEdges(open: Bool) {
            keyline.zPosition = open ? BattleThreatLayer.floorSafety : BattleThreatLayer.floorEdge
            rim.zPosition = keyline.zPosition + BattleThreatLayer.detail
            signal.zPosition = rim.zPosition + BattleThreatLayer.detail
        }

        func show(_ visible: Bool) {
            for child in layers { child.isHidden = !visible }
        }
    }

    @MainActor private final class SupplementalNodes {
        let sector: SupplementalSectorID
        let root = SKNode()
        let beacon: BeaconMast
        let beaconRim = SKShapeNode()
        let cache = RouteCacheCase()
        let cacheRim = SKShapeNode()
        var obstacles: [Int: ObstacleNodes] = [:]
        var hazards: [String: SupplementalHazardNodes] = [:]

        init(sector: SupplementalSectorID) {
            self.sector = sector
            beacon = BeaconMast(sector: sector == .foundry ? .rust : .orbit)
            beaconRim.zPosition = 1.12
            cacheRim.zPosition = 1.12
            for child in [beacon, beaconRim, cache, cacheRim] as [SKNode] { root.addChild(child) }
        }
    }

    private enum CampaignLabel {
        case beacon, cache
    }

    @MainActor private final class BeaconMast: SKNode {
        let silhouette: CGRect
        private let lens: SKShapeNode
        private let accent: UIColor
        private var connected: Bool?

        /// The first campaign objective uses a cast body, not another front-on plaque.
        private static let rustCasting = { () -> SKTexture in
            let bounds = CGRect(x: -21.5, y: -7, width: 43, height: 54)
            let options = UIGraphicsImageRendererFormat()
            options.scale = 2
            options.opaque = false
            let image = UIGraphicsImageRenderer(size: bounds.size, format: options).image { output in
                let context = output.cgContext
                context.translateBy(x: -bounds.minX, y: bounds.maxY)
                context.scaleBy(x: 1, y: -1)
                context.setLineJoin(.round)
                context.setLineCap(.round)
                typealias Vertex = (CGFloat, CGFloat, CGFloat)
                func plate(_ fill: UInt32, edge: UInt32, width: CGFloat, _ vertices: [Vertex]) {
                    let points = vertices.map { CGPoint(x: $0.0 + $0.1 * 0.58, y: $0.1 * 0.74 + $0.2) }
                    context.beginPath()
                    context.addLines(between: points)
                    context.closeSubpath()
                    context.setFillColor(UIColor.iskra(fill).cgColor)
                    if width > 0 {
                        context.setStrokeColor(UIColor.iskra(edge).cgColor)
                        context.setLineWidth(width)
                        context.drawPath(using: .fillStroke)
                    } else { context.fillPath() }
                }
                // The footing and stem share a perspective, with a clear side face.
                plate(0x1A202B, edge: 0x665E63, width: 0.90,
                      [(-15.9,-6.5,0),(15.9,-6.5,0),(15.9,-6.5,3.8),(-15.9,-6.5,3.8)])
                plate(0x101822, edge: 0x565762, width: 0.86,
                      [(15.9,-6.5,0),(15.9,6.1,0),(15.9,6.1,3.8),(15.9,-6.5,3.8)])
                plate(0x493D42, edge: 0x83777E, width: 0.82,
                      [(-15.9,-6.5,3.8),(15.9,-6.5,3.8),(15.9,6.1,3.8),(-15.9,6.1,3.8)])
                plate(0x302A31, edge: 0x6E686D, width: 0.86,
                      [(-7.3,-4.5,3.8),(8.2,-4.5,3.8),(8.2,-4.5,24),(-7.3,-4.5,24)])
                plate(0x1B222C, edge: 0x626678, width: 0.85,
                      [(8.2,-4.5,3.8),(8.2,5.2,3.8),(8.2,5.2,25),(8.2,-4.5,24)])
                // A sealed head with a recessed lens seat, not a second high-contrast lamp.
                plate(0x262935, edge: 0x6E7789, width: 0.84,
                      [(8.4,-2.1,22.7),(12.3,-2.1,26),(12.3,-2.1,42),(10,-2.1,46),
                       (10,5,42.4),(12.3,5,39.4),(12.3,5,26.8),(8.4,5,24)])
                plate(0x3E343B, edge: 0x85737A, width: 0.90,
                      [(-8.4,-2.1,22.7),(8.4,-2.1,22.7),(12.3,-2.1,26),(12.3,-2.1,42),
                       (10,-2.1,46),(-10,-2.1,46),(-12.3,-2.1,42),(-12.3,-2.1,26)])
                plate(0x63535A, edge: 0x9D8F98, width: 0.90,
                      [(-10,-2.1,46),(10,-2.1,46),(10,5,42.4),(-10,5,42.4)])
                plate(0x142332, edge: 0x000000, width: 0,
                      [(1.2,-2.1,45.55),(10.1,-2.1,36.7),(1.2,-2.1,26.4),(-7.7,-2.1,36.7)])
            }
            let texture = SKTexture(image: image)
            texture.filteringMode = .linear
            return texture
        }()

        init(sector: MapID, campaignRustCasting: Bool = false) {
            // A common diamond optic identifies the objective. The casting belongs to the district.
            let style: (width: CGFloat, height: CGFloat, waist: CGFloat, shoulder: CGFloat, body: UInt32) = switch sector {
            case .rust: (41, 46, 0.53, 0.85, 0x483531)
            case .cryo: (30, 55, 0.61, 0.66, 0x25424C)
            case .neon: (34, 50, 0.68, 0.92, 0x392946)
            case .orbit: (44, 44, 0.57, 0.69, 0x3B4757)
            case .hive: (38, 49, 0.43, 0.56, 0x4A2B39)
            case .spillway: (35, 51, 0.74, 0.73, 0x274551)
            }
            let half = style.width / 2
            let top = style.height
            let shoulder = top * style.shoulder
            let neck = half * style.waist
            let foot = top * 0.20
            silhouette = CGRect(x: -half - 1, y: -7, width: style.width + 2, height: top + 8)
            accent = .iskra(0x84ECFA)
            let lensY = min(top - 10, shoulder - 4)
            lens = SKShapeNode(path: Self.shape([(-7, lensY), (0, lensY + 8), (7, lensY), (0, lensY - 8)]))
            super.init()
            name = "mission-beacon"
            if campaignRustCasting && sector == .rust {
                let casting = SKSpriteNode(texture: Self.rustCasting, color: .white, size: silhouette.size)
                casting.anchorPoint = CGPoint(x: -silhouette.minX / silhouette.width, y: -silhouette.minY / silhouette.height)
                addChild(casting)
            } else {
                addLegacyCasting(edge: UIColor.iskraHex(sector.data.accentHex) ?? .iskra(0xBCCCD8),
                                 half: half, top: top, shoulder: shoulder, neck: neck, foot: foot, body: style.body)
            }
            lens.zPosition = 0.03
            lens.lineWidth = 1.65
            addChild(lens)
            setConnected(false)
        }

        private func addLegacyCasting(edge: UIColor, half: CGFloat, top: CGFloat, shoulder: CGFloat,
                                      neck: CGFloat, foot: CGFloat, body: UInt32) {
            addPlate([(-half + 4, -6), (half - 4, -6), (half, -2), (half - 4, 5),
                      (-half + 4, 5), (-half, -2)], fill: .iskra(0x17232C), edge: edge.withAlphaComponent(0.55), layer: 0)
            addPlate([(-neck, 0), (neck, 0), (neck, foot), (half, shoulder),
                      (neck, top), (-neck, top), (-half, shoulder), (-neck, foot)],
                     fill: .iskra(body), edge: edge.withAlphaComponent(0.72), layer: 0.01)
            addPlate([(neck, 0), (neck - 4, foot), (half - 6, shoulder), (neck - 4, top),
                      (neck, top), (half, shoulder), (neck, foot)],
                     fill: .iskra(0x15222B).withAlphaComponent(0.75), edge: .clear, layer: 0.02)
        }

        required init?(coder: NSCoder) { nil }

        func setConnected(_ connected: Bool) {
            guard self.connected != connected else { return }
            self.connected = connected
            lens.strokeColor = accent
            lens.fillColor = connected ? .iskra(0xD5FAFF) : .iskra(0x173E52)
        }

        private static func shape(_ points: [(CGFloat, CGFloat)]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            return path
        }

        private func addPlate(_ points: [(CGFloat, CGFloat)], fill: UIColor, edge: UIColor, layer: CGFloat) {
            let plate = SKShapeNode(path: Self.shape(points))
            plate.fillColor = fill
            plate.strokeColor = edge
            plate.lineWidth = 1.3
            plate.lineJoin = .round
            plate.zPosition = layer
            addChild(plate)
        }
    }

    @MainActor private final class RouteLabelNodes {
        let root = SKNode()
        let plate = SKShapeNode()
        let text = SKLabelNode(fontNamed: "Menlo-Bold")

        init(parent: SKNode, tint: UIColor) {
            plate.fillColor = UIColor.iskra(0x040812).withAlphaComponent(0.92)
            plate.strokeColor = .clear
            text.fontColor = tint
            text.fontSize = 11
            text.horizontalAlignmentMode = .center
            text.verticalAlignmentMode = .center
            text.position.y = -0.5
            text.zPosition = 0.001
            root.addChild(plate)
            root.addChild(text)
            parent.addChild(root)
        }
    }

    /// A loot case, distinct from a solid map crate and independent of atlas loading.
    @MainActor private final class RouteCacheCase: SKSpriteNode {
        static let silhouette = CGRect(x: -18, y: -7, width: 36, height: 34)
        private typealias Vertex = (CGFloat, CGFloat, CGFloat)
        private static let surface: SKTexture = {
            let bounds = silhouette
            let options = UIGraphicsImageRendererFormat()
            options.scale = 2
            options.opaque = false
            let image = UIGraphicsImageRenderer(size: bounds.size, format: options).image { output in
                let context = output.cgContext
                context.translateBy(x: -bounds.minX, y: bounds.maxY)
                context.scaleBy(x: 1, y: -1)
                context.setLineJoin(.round)
                context.setLineCap(.round)

                func points(_ shape: [Vertex]) -> [CGPoint] {
                    shape.map { CGPoint(x: $0.0, y: $0.1 * 0.74 + $0.2) }
                }
                func facet(_ fill: UInt32, edge: UInt32, _ shape: [Vertex]) {
                    context.beginPath()
                    context.addLines(between: points(shape))
                    context.closePath()
                    context.setFillColor(UIColor.iskra(fill).cgColor)
                    context.setStrokeColor(UIColor.iskra(edge).cgColor)
                    context.setLineWidth(0.82)
                    context.drawPath(using: .fillStroke)
                }
                func stroke(_ tint: UInt32, width: CGFloat, _ shape: [Vertex]) {
                    context.beginPath()
                    context.addLines(between: points(shape))
                    context.setStrokeColor(UIColor.iskra(tint).cgColor)
                    context.setLineWidth(width)
                    context.strokePath()
                }

                facet(0x1B293B, edge: 0x6C8295, [(-15,-5,2),(-11,-7,1),(10,-7,1),(10,-7,14),(-11,-7,14),(-15,-5,11)])
                facet(0x102034, edge: 0x51677C, [(10,-7,1),(15,-3,2),(15,6,2),(15,6,11),(15,-3,13),(10,-7,14)])
                facet(0x324459, edge: 0x829BAA, [(-15,-5,11),(-11,-7,14),(10,-7,14),(15,-3,13),(15,6,11),
                                                  (10,9,12),(-10,9,12),(-15,5,11)])
                facet(0x131E2B, edge: 0x3B4B5F, [(-7,-7,5),(6,-7,5),(6,-7,10),(-7,-7,10)])
                stroke(0xCFDFE1, width: 1.32, [(-4,-7,7.5),(2,-7,7.5),(4,-7,9)])
                let grip: [Vertex] = [(-6,2,14),(-6,2,20),(-4.5,2,23),(4.5,2,23),(6,2,20),(6,2,14)]
                stroke(0x0F1B2A, width: 2.8, grip)
                stroke(0xA7BEC8, width: 1.12, grip)
            }
            let texture = SKTexture(image: image)
            texture.filteringMode = .linear
            return texture
        }()

        init() {
            let bounds = Self.silhouette
            super.init(texture: Self.surface, color: .white, size: bounds.size)
            anchorPoint = CGPoint(x: -bounds.minX / bounds.width, y: -bounds.minY / bounds.height)
            name = "route-salvage-case"
        }

        required init?(coder: NSCoder) { nil }
    }

    @MainActor private final class CampaignRouteNodes {
        let sector: MapID
        let root = SKNode()
        let ground = SKNode()
        let beacon: BeaconMast
        let cache = RouteCacheCase()
        let beaconFill = SKShapeNode()
        let beaconRim = SKShapeNode()
        let beaconSweep = SKShapeNode()
        let cacheRim = SKShapeNode()
        let beaconPulse = SKShapeNode()
        let cachePulse = SKShapeNode()
        var entry: SKNode?
        var labels: [CampaignLabel: RouteLabelNodes] = [:]

        init(sector: MapID, groundScale: CGFloat) {
            self.sector = sector
            beacon = BeaconMast(sector: sector, campaignRustCasting: sector == .rust)
            ground.yScale = groundScale
            for node in [ground, beacon, cache, beaconPulse, cachePulse] as [SKNode] { root.addChild(node) }
            for layer in [beaconFill, beaconRim, beaconSweep, cacheRim] {
                layer.zPosition = 0.50
                layer.strokeColor = .clear
                layer.fillColor = .clear
                ground.addChild(layer)
            }
            for pulse in [beaconPulse, cachePulse] {
                pulse.yScale = groundScale
                pulse.zPosition = 1.16
                pulse.fillColor = .clear
            }
        }
    }

    @MainActor private final class OperationNodes {
        let body = SKSpriteNode()
        let overlay = SKSpriteNode()
        var imageName: String?
    }

    /// One projected chassis, not an atlas swapped at the capture boundary.
    @MainActor private final class RelayRig: SKNode {
        private typealias Point = SIMD3<Double>
        private let groundScale: CGFloat
        private let dishSideCount = 6
        private let sectionCount = 3
        private let crown = SKNode()
        private let lens = SKShapeNode()
        private let feed = SKShapeNode()
        private let stem = SKShapeNode()
        private let footContact = SKShapeNode()
        private let rimContacts = [SKShapeNode(), SKShapeNode()]
        private var sides: [SKShapeNode] = []
        private var chargeSections: [SKShapeNode] = []
        private var lastID: Int?
        private var lastPhase: CampaignRelayPhase?
        private var lastTime: Double?
        private var capturedAt: Double?
        private var yaw: Double = 0.49
        private var lastDish: (yaw: Double, tilt: Double, lift: Double)?
        // Rest geometry has no clock, camera scale or station ID dependency.
        private lazy var dishRestThroat = rings(radius: 5.0, height: 0)
        private lazy var dishRestLip = rings(radius: 15, height: 5)
        private(set) var signalPoint = CGPoint.zero
        static let bounds = CGRect(x: -23, y: -16, width: 46, height: 101)

        init(groundScale: CGFloat) {
            self.groundScale = groundScale
            super.init()
            name = "relay-world-rig"

            let shadow = SKShapeNode(ellipseOf: CGSize(width: 38, height: 31 * groundScale))
            shadow.fillColor = UIColor.black.withAlphaComponent(0.52)
            shadow.strokeColor = .clear
            shadow.lineWidth = 0
            shadow.zPosition = -0.02
            addChild(shadow)

            let low = rings(radius: 17, height: 0), high = rings(radius: 15.5, height: 4)
            let baseFaces = (0..<dishSideCount).sorted {
                let lhs = (low[$0].y + low[($0 + 1) % dishSideCount].y)
                let rhs = (low[$1].y + low[($1 + 1) % dishSideCount].y)
                return lhs == rhs ? $0 < $1 : lhs > rhs
            }
            for (layer, index) in baseFaces.enumerated() {
                let j = (index + 1) % dishSideCount
                let base = plate([low[index], low[j], high[j], high[index]],
                                 ink: index.isMultiple(of: 2) ? 0x101C32 : 0x1C2A42, edge: 0x627EAE)
                base.zPosition = CGFloat(layer) * 0.01
                addChild(base)
            }
            let deck = plate(high, ink: 0x12223B, edge: 0xA7B9FF)
            deck.zPosition = 0.08
            addChild(deck)

            // Closed plinth, one recessed contact. Lift the line just above the
            // near face; it never extends onto the playable capture ring.
            let notch = CGMutablePath()
            notch.addLines(between: [project(Point(-5.4, -14.1, 2.7)), project(Point(-3.9, -14.1, 1.5)),
                                     project(Point(3.9, -14.1, 1.5)), project(Point(5.4, -14.1, 2.7))])
            footContact.path = notch
            footContact.lineWidth = 1.35
            footContact.lineCap = .round
            footContact.lineJoin = .round
            footContact.zPosition = 0.10
            addChild(footContact)

            let legs = (0..<3).map { 0.50 + Double($0) * 2 * .pi / 3 }.sorted { sin($0) > sin($1) }
            let bracing = CGMutablePath()
            for index in legs.indices {
                let a = legs[index], b = legs[(index + 1) % legs.count]
                let c = cos(a), s = sin(a)
                func leg(_ r: Double, _ z: Double, _ offset: Double) -> Point {
                    Point(r * c - offset * s, r * s + offset * c, z)
                }
                let post = plate([leg(13.5, 3.8, -1.6), leg(13.5, 3.8, 1.6),
                                  leg(3.1, 51, 0.9), leg(3.1, 51, -0.9)],
                                 ink: index == 0 ? 0x101929 : 0x283D60, edge: index == 0 ? 0x5979A6 : 0x9AB6F2)
                post.zPosition = 0.13 + CGFloat(index) * 0.02
                addChild(post)
                for section in 0..<sectionCount {
                    let h = 8.0 + Double(section) * 12.5
                    let r0 = 13 - (h - 4) * 10 / 47
                    let r1 = 13 - (h + 10 - 4) * 10 / 47
                    bracing.move(to: project(Point(r0 * cos(b), r0 * sin(b), h)))
                    bracing.addLine(to: project(leg(r1, h + 10, 0)))
                }
            }
            let brace = SKShapeNode(path: bracing)
            brace.strokeColor = UIColor.iskra(0x9AAFFF).withAlphaComponent(0.60)
            brace.lineWidth = 0.7
            brace.zPosition = 0.12
            addChild(brace)

            let front = legs.last ?? -Double.pi / 2
            let x = cos(front), y = sin(front)
            for section in 0..<sectionCount {
                let path = CGMutablePath()
                let z0 = 9.0 + Double(section) * 12
                let z1 = z0 + 7.3
                let r0 = 13.8 - (z0 - 4) * 10 / 47
                let r1 = 13.8 - (z1 - 4) * 10 / 47
                path.addLines(between: [project(Point(x * r0, y * r0, z0)), project(Point(x * r1, y * r1, z1))])
                let channel = SKShapeNode(path: path)
                channel.name = "relay-body-charge"
                channel.lineWidth = 1.6
                channel.lineCap = .round
                channel.zPosition = 0.23
                chargeSections.append(channel)
                addChild(channel)
            }

            crown.zPosition = 0.28
            addChild(crown)
            for index in 0..<dishSideCount {
                let side = SKShapeNode()
                side.fillColor = .iskra(index.isMultiple(of: 2) ? 0x274168 : 0x142A48)
                side.strokeColor = UIColor.iskra(0xA4C0FF).withAlphaComponent(0.76)
                side.lineWidth = 0.88
                side.lineJoin = .round
                sides.append(side)
                crown.addChild(side)
            }
            // A pair of lit inlays, each attached to its own rotating facet.
            // Retain painter order instead of drawing a second ring over the lens.
            for (slot, contact) in rimContacts.enumerated() {
                contact.lineCap = .round
                contact.lineWidth = 1.45
                contact.zPosition = 0.0001
                sides[slot * (dishSideCount / 2)].addChild(contact)
            }
            stem.strokeColor = .iskra(0x7288B1)
            stem.lineWidth = 3.2
            stem.lineCap = .butt
            stem.zPosition = 0.26
            addChild(stem)
            feed.lineCap = .round
            feed.strokeColor = .iskra(0x98B5DB)
            feed.lineWidth = 1.25
            feed.zPosition = 8
            lens.lineWidth = 1.15
            lens.lineJoin = .round
            lens.zPosition = 9
            crown.addChild(feed)
            crown.addChild(lens)
        }

        required init?(coder: NSCoder) { nil }

        func update(_ station: CampaignRelayState, at time: Double, reduceMotion: Bool) {
            if lastID != station.id || lastTime.map({ time < $0 }) == true {
                lastID = station.id
                lastPhase = nil
                lastTime = nil
                capturedAt = nil
                yaw = 0.49
            }
            if station.phase == .captured, lastPhase == .capturing || lastPhase == .idle {
                capturedAt = time
            }
            let delta = max(0, min(time - (lastTime ?? time), 0.10))
            let still = reduceMotion || station.phase == .offline
            let rate: Double = station.phase == .captured ? 0.30 : station.phase == .capturing ? 0.92 : 0.50
            if !still { yaw = (yaw + delta * rate).truncatingRemainder(dividingBy: 2 * .pi) }
            lastPhase = station.phase
            lastTime = time
            guard !isHidden else { return }
            func ease(_ x: Double) -> Double {
                let s = max(0, min(1, x))
                return s * s * (3 - 2 * s)
            }
            let elapsed = capturedAt.map { max(0, time - $0) } ?? 1
            let held = station.phase == .offline ? 0 : ease(station.progress)
            let lock = station.phase == .captured ? (reduceMotion ? 1 : ease(elapsed / 0.62)) : 0
            let lift = reduceMotion ? 0 : lock * 5.5
            let tilt = reduceMotion ? 0.55 : 0.55 - 0.18 * held + 0.35 * lock
            let tint: UIColor = switch station.phase {
            case .idle: .iskra(0xFFD36B)
            case .capturing, .captured: .iskra(0x46E3FF)
            case .offline: .iskra(0x63758C)
            }
            for (index, node) in chargeSections.enumerated() {
                let active = max(0, min(1, station.progress * Double(sectionCount) - Double(index)))
                node.strokeColor = tint.withAlphaComponent(station.phase == .offline ? 0.18 : 0.22 + 0.72 * active)
            }
            let offline = station.phase == .offline
            footContact.strokeColor = tint.withAlphaComponent(offline ? 0.22 : 0.78)
            let liveEdge = tint.withAlphaComponent(offline ? 0.16 : 0.66 + 0.29 * held)
            for contact in rimContacts { contact.strokeColor = liveEdge }
            lens.strokeColor = tint
            lens.fillColor = tint.withAlphaComponent(station.phase == .offline ? 0.17 : 0.76)
            if let lastDish, lastDish.yaw == yaw, lastDish.tilt == tilt, lastDish.lift == lift { return }
            renderDish(tilt: tilt, lift: lift)
            lastDish = (yaw, tilt, lift)
        }

        private func project(_ p: Point) -> CGPoint {
            CGPoint(x: p.x, y: p.y * Double(groundScale) + p.z * cos(0.42))
        }

        private func rings(radius: Double, height: Double) -> [Point] {
            (0..<dishSideCount).map { i in
                let a = Double(i) * 2 * .pi / Double(dishSideCount)
                return Point(radius * cos(a), radius * sin(a), height)
            }
        }

        private func face(_ vertices: [Point]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: vertices.map(project))
            path.closeSubpath()
            return path
        }

        private func plate(_ vertices: [Point], ink: UInt32, edge: UInt32) -> SKShapeNode {
            let node = SKShapeNode(path: face(vertices))
            node.fillColor = .iskra(ink)
            node.strokeColor = UIColor.iskra(edge).withAlphaComponent(0.83)
            node.lineJoin = .round
            node.lineWidth = 0.8
            return node
        }

        private func renderDish(tilt: Double, lift: Double) {
            let c = cos(yaw), s = sin(yaw), ct = cos(tilt), st = sin(tilt)
            func orient(_ p: Point) -> Point {
                let y = p.y * ct - p.z * st
                return Point(p.x * c - y * s, p.x * s + y * c, p.y * st + p.z * ct + 51 + lift)
            }
            let throat = dishRestThroat.map(orient)
            let lip = dishRestLip.map(orient)
            for i in sides.indices {
                let j = (i + 1) % dishSideCount
                let points = [throat[i], throat[j], lip[j], lip[i]]
                let depth = points.reduce(0.0) { $0 + $1.y * cos(0.42) - $1.z * Double(groundScale) } / 4
                sides[i].path = face(points)
                sides[i].zPosition = 4 - CGFloat(depth) * 0.025 + CGFloat(i) * 0.001
            }
            for (slot, contact) in rimContacts.enumerated() {
                let i = slot * (dishSideCount / 2), j = (i + 1) % dishSideCount
                // Fade the back face and edge-on glints using the signed area
                // of the projected panel. No flashing at grazing angles.
                let a = project(lip[i]), b = project(lip[j]), p = project(throat[i])
                let area = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
                contact.alpha = max(0, min(1, (area - 12) / 52))
                guard contact.alpha > 0 else { continue }
                let u = lip[i] + (throat[i] - lip[i]) * 0.16
                let v = lip[j] + (throat[j] - lip[j]) * 0.16
                let trim = CGMutablePath()
                trim.move(to: project(u + (v - u) * 0.18))
                trim.addLine(to: project(v + (u - v) * 0.18))
                contact.path = trim
            }
            let shaft = CGMutablePath()
            shaft.addLines(between: [project(Point(0, 0, 48)), project(Point(0, 0, 53 + lift))])
            stem.path = shaft
            let apex = orient(Point(0, 0, 13))
            let legs = CGMutablePath()
            legs.move(to: project(throat[1]))
            legs.addLine(to: project(apex))
            legs.addLine(to: project(throat[4]))
            feed.path = legs
            lens.path = face([Point(-2.2, 0, 13), Point(0, 0, 15.8), Point(2.2, 0, 13), Point(0, 0, 10.2)].map(orient))
            let tip = project(apex)
            signalPoint = CGPoint(x: tip.x, y: tip.y + 7.2)
        }
    }

    @MainActor private final class RelayNodes {
        let floor = SKNode()
        let rim = SKShapeNode()
        let ticks = SKShapeNode()
        let progress = SKShapeNode()
        let tip = SKShapeNode(circleOfRadius: 3.3)
        let mast: RelayRig
        let plate = SKSpriteNode()
        let signal = SKShapeNode()
        let strike = SKShapeNode()
        let beam = SKShapeNode()
        let locator = SKNode()
        let locatorPlate = SKShapeNode(rectOf: CGSize(width: 122, height: 28), cornerRadius: 6)
        let locatorIcon = SKSpriteNode()
        let locatorText = SKLabelNode(fontNamed: "Menlo-Bold")
        let locatorArrow = SKShapeNode()
        var iconName: String?

        init(groundScale: CGFloat) {
            mast = RelayRig(groundScale: groundScale)
            floor.zPosition = 1.15
            tip.fillColor = .iskra(0xECFCFF)
            tip.strokeColor = .clear
            progress.lineCap = .round
            strike.zPosition = 1.12
            beam.zPosition = 35
            locator.zPosition = 42
            locatorText.fontColor = .white
            locatorText.fontSize = 10
            locatorText.horizontalAlignmentMode = .left
            locatorText.verticalAlignmentMode = .center
            locatorText.position = CGPoint(x: -23, y: 0)
            locatorIcon.position = CGPoint(x: -37, y: 0)
            locatorPlate.fillColor = UIColor.iskra(0x0B1520).withAlphaComponent(0.94)
            locatorPlate.lineWidth = 1
            let arrow = CGMutablePath()
            arrow.addLines(between: [CGPoint(x: -3, y: -4), CGPoint(x: 2, y: 0), CGPoint(x: -3, y: 4)])
            locatorArrow.path = arrow
            locatorArrow.lineWidth = 1.7
            locatorArrow.lineCap = .round
            locatorArrow.lineJoin = .round
            locatorArrow.position = CGPoint(x: -50, y: 0)
            signal.lineWidth = 2
            signal.lineJoin = .round
            signal.lineCap = .round
            for child in [rim, ticks, progress, tip] { floor.addChild(child) }
            for child in [locatorPlate, locatorIcon, locatorText, locatorArrow] as [SKNode] { locator.addChild(child) }
        }

        var layers: [SKNode] { [floor, mast, plate, signal, strike, beam, locator] }
    }

    private static let amber = UIColor.iskra(0xFFB43D)
    private static let hazardWarning = UIColor.iskra(0xFFD08A)
    private static let hazardImpact = UIColor.iskra(0xFFAE98)
    private static let pressImpactCue = 0.35 / 0.8
    private static let frost = UIColor.iskra(0x9FF0FF)
    private static let ice = UIColor.iskra(0x7FD0FF)
    private static let routeSafe = UIColor.iskra(0x84ECFA)
    private static let routeRisk = UIColor.iskra(0xFFC777)
    private static let pressFrame = Frame(readData("RustPressFrame", as: [Double].self))
    private static let cryoFrames = readData("CryoWorldFrames", as: [String: [Double]].self) ?? [:]
    private static let neonFrames = readData("NeonWorldFrames", as: [String: [Double]].self) ?? [:]
    private static let orbitFrames = readData("OrbitWorldFrames", as: [String: [Double]].self) ?? [:]
    private static let hiveFrames = readData("HiveWorldFrames", as: [String: [Double]].self) ?? [:]
    private static let spillwayFrames = readData("SpillwayWorldFrames", as: [String: [Double]].self) ?? [:]
    private static let operationFrames = readData("OperationFrames", as: [String: [Double]].self) ?? [:]
    private static let relayFrames = readData("RelayFrames", as: [String: [Double]].self) ?? [:]
    private static let supplementalFrames = readData("SupplementalArenaFrames", as: [String: [Double]].self) ?? [:]

    private let groundScale: CGFloat
    private var hazardNodes: [Int: HazardNodes] = [:]
    private var obstacleNodes: [Int: ObstacleNodes] = [:]
    private var obstacleLayout: [BattleObstacleState] = []
    private var operationNodes: [OperationMarkerKind: OperationNodes] = [:]
    private var relayNodes: RelayNodes?
    private var supplementalNodes: SupplementalNodes?
    private var campaignRouteNodes: CampaignRouteNodes?
    private var textures: [String: SKTexture] = [:]
    private var solidTextures: [String: SKTexture] = [:]
    private var missingTextures: Set<String> = []

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    /// The viewport and depth callback use projected scene coordinates, with Y up.
    func render(_ snapshot: BattleSnapshot, operation: OperationProgress? = nil, viewport: CGRect,
                warnings: inout GroundWarningCoverage,
                reduceMotion: Bool, cameraScale: CGFloat = 1, hudInsets: (top: CGFloat, bottom: CGFloat) = (0, 0),
                occlusionGround: CGPoint, occlusionBody: CGPoint,
                depth: (CGPoint) -> CGFloat) {
        let visible = viewport.insetBy(dx: -16, dy: -16)
        let hero = project(snapshot.playerPosition)
        renderCampaignRoute(snapshot.campaignRoute, hero: hero, viewport: viewport, gameplayTime: snapshot.hud.elapsed,
                            visualTime: snapshot.visualTime, reduceMotion: reduceMotion, labelScale: cameraScale,
                            labelDepth: depth(hero) - 0.01, depth: depth)
        // Fixture IDs are local to each static layout. A retained offscreen
        // node must not survive a sector change or a supplemental-arena entry.
        let layout: [BattleObstacleState] = snapshot.supplementalArena == nil ? snapshot.obstacles : []
        if layout != obstacleLayout {
            for nodes in obstacleNodes.values {
                nodes.floor.removeFromParent()
                nodes.model.removeFromParent()
            }
            obstacleNodes.removeAll(keepingCapacity: true)
            obstacleLayout = layout
        }
        if let arena = snapshot.supplementalArena {
            renderSupplemental(arena, world: snapshot.supplementalExpeditionWorld, hero: hero, viewport: visible, playerRadius: snapshot.playerRadius,
                               occlusionGround: occlusionGround, occlusionBody: occlusionBody,
                               reduceMotion: reduceMotion, depth: depth)
            return
        }
        supplementalNodes?.root.removeFromParent()
        supplementalNodes = nil
        var visibleHazards: Set<Int> = []
        for hazard in snapshot.hazards {
            if let current = hazard.current {
                if renderCurrent(hazard, current: current, viewport: visible, time: snapshot.visualTime, reduceMotion: reduceMotion) {
                    visibleHazards.insert(hazard.id)
                    if hazard.phase != .idle {
                        warnings.addRectangle(center: hazard.position, heading: current.heading,
                                              halfLength: current.halfLength, halfWidth: current.halfWidth)
                    }
                }
                continue
            }
            if let lane = hazard.lane {
                if renderFence(hazard, lane: lane, playerRadius: snapshot.playerRadius, viewport: visible,
                               reduceMotion: reduceMotion, cameraScale: cameraScale, depth: depth) {
                    visibleHazards.insert(hazard.id)
                    if let nodes = hazardNodes[hazard.id], !nodes.outline.isHidden {
                        warnings.addFence(lane, radius: nodes.radius)
                    }
                }
                continue
            }
            let center = project(hazard.position)
            let padding = hazard.kind == .airlock ? 0 : snapshot.playerRadius * 0.3
            let radius = CGFloat(hazard.radius + padding)
            let reach = hazard.kind == .press ? max(50, radius) : radius
            let frame: Frame? = switch hazard.kind {
            case .press: Self.pressFrame
            case .airlock: Frame(Self.orbitFrames["orbit-beacon-\(hazard.phase.rawValue)"])
            case .geyser: Frame(Self.hiveFrames["hive-geyser"])
            default: Frame(Self.cryoFrames["cryo-vent"])
            }
            let groundBounds = ellipseBounds(radius: reach).offsetBy(dx: center.x, dy: center.y)
            let bounds = groundBounds.union(frame?.bounds(at: center) ?? .null)
            guard visible.intersects(bounds) else { continue }
            visibleHazards.insert(hazard.id)
            if hazardNodes[hazard.id]?.kind != hazard.kind {
                removeHazard(hazard.id)
                hazardNodes[hazard.id] = makeHazard(hazard)
            }
            guard let nodes = hazardNodes[hazard.id] else { continue }
            nodes.floor.position = center
            nodes.model.position = center
            let front = hazard.kind == .press ? 30 * groundScale : 0
            nodes.model.zPosition = depth(CGPoint(x: center.x, y: center.y - front))
            updateHazard(nodes, state: hazard, radius: radius, cameraScale: cameraScale, reduceMotion: reduceMotion)
            if hazard.kind == .cryovent {
                renderCryoBreath(nodes, state: hazard, at: center, reduceMotion: reduceMotion)
            }
            nodes.outline.position = center
            renderRadialHazardOutline(nodes, state: hazard, cameraScale: cameraScale)
            if !nodes.outline.isHidden { warnings.add(.circle(center: hazard.position, radius: radius)) }
        }
        for id in hazardNodes.keys where !visibleHazards.contains(id) { removeHazard(id) }

        // Preserve already-built fixtures just past the draw boundary. A
        // small camera reversal should unhide, not recreate, their art.
        let retainArea = visible.insetBy(dx: -48, dy: -48)
        var retainedObstacles: Set<Int> = []
        for obstacle in snapshot.obstacles {
            let center = project(obstacle.position)
            let footprint = obstacleBounds(obstacle.shape, margin: 5)
            let (sector, frames): (String, [String: [Double]]) = switch obstacle.kind {
            case .billboard, .tower, .kiosk: ("neon", Self.neonFrames)
            case .crate, .console: ("orbit", Self.orbitFrames)
            case .spire, .pod, .arch: ("hive", Self.hiveFrames)
            case .sluicebank: ("spillway", Self.spillwayFrames)
            default: ("cryo", Self.cryoFrames)
            }
            let key = "\(sector)-obstacle-\(obstacle.id)"
            let frame = Self.isProjectedFixture(obstacle.kind) ? nil : Frame(frames[key])
            let markedArea = footprint.offsetBy(dx: center.x, dy: center.y)
            let raisedArea = frame?.bounds(at: center) ?? .null
            let volume = volumeBounds(obstacle.shape, kind: obstacle.kind).offsetBy(dx: center.x, dy: center.y)
            let bounds = markedArea.union(raisedArea).union(volume)
            let existing = obstacleNodes[obstacle.id]
            guard visible.intersects(bounds) else {
                if let existing, retainArea.intersects(bounds) {
                    existing.setVisible(false)
                    retainedObstacles.insert(obstacle.id)
                }
                continue
            }
            retainedObstacles.insert(obstacle.id)
            let nodes = existing ?? makeObstacle(obstacle, footprint: footprint, key: key, frame: frame)
            obstacleNodes[obstacle.id] = nodes
            nodes.setVisible(true)
            nodes.floor.position = center
            nodes.model.position = center
            let frontY = center.y + footprint.minY + 7 * groundScale
            nodes.model.zPosition = depth(CGPoint(x: center.x, y: frontY))
            let drawn = nodes.modelBounds.offsetBy(dx: center.x, dy: center.y)
            nodes.model.alpha = Self.coverAlpha(drawable: drawn, front: frontY,
                                               feet: occlusionGround, body: occlusionBody,
                                               towerCover: nodes.towerCover, origin: center)
        }
        for id in obstacleNodes.keys where !retainedObstacles.contains(id) {
            if let nodes = obstacleNodes.removeValue(forKey: id) {
                nodes.floor.removeFromParent()
                nodes.model.removeFromParent()
            }
        }
        renderOperation(operation, enemies: snapshot.enemies, viewport: visible, time: snapshot.visualTime,
                        reduceMotion: reduceMotion, depth: depth)
        renderRelay(snapshot.relay, hero: hero, playerPosition: snapshot.playerPosition, viewport: viewport,
                    time: snapshot.visualTime, reduceMotion: reduceMotion, hudInsets: hudInsets, depth: depth)
    }

    private func renderCampaignRoute(_ route: CampaignRouteSnapshot?, hero: CGPoint, viewport: CGRect, gameplayTime: Double,
                                     visualTime: Double, reduceMotion: Bool, labelScale: CGFloat, labelDepth: CGFloat,
                                     depth: (CGPoint) -> CGFloat) {
        guard let route else {
            campaignRouteNodes?.root.removeFromParent()
            campaignRouteNodes = nil
            return
        }
        if campaignRouteNodes?.sector != route.sector {
            campaignRouteNodes?.root.removeFromParent()
            let nodes = CampaignRouteNodes(sector: route.sector, groundScale: groundScale)
            configureCampaignRoute(nodes, route: route)
            addChild(nodes.root)
            campaignRouteNodes = nodes
        }
        guard let nodes = campaignRouteNodes else { return }
        nodes.beacon.setConnected(route.beaconReached)
        let beaconArea = nodes.beacon.silhouette.offsetBy(dx: nodes.beacon.position.x, dy: nodes.beacon.position.y)
        let cacheArea = RouteCacheCase.silhouette.offsetBy(dx: nodes.cache.position.x, dy: nodes.cache.position.y)
        nodes.beacon.isHidden = !viewport.intersects(beaconArea)
        nodes.cache.isHidden = route.cacheTaken || !viewport.intersects(cacheArea)
        nodes.beacon.zPosition = depth(nodes.beacon.position)
        nodes.cache.zPosition = depth(nodes.cache.position)

        let showGround = viewport.insetBy(dx: -510, dy: -510 * groundScale).contains(project(route.hazardPosition))
        nodes.ground.isHidden = !showGround
        let showBeacon = route.showsGuidance || route.beaconReached
        nodes.beaconFill.isHidden = !showBeacon
        nodes.beaconRim.isHidden = !showBeacon
        nodes.beaconFill.fillColor = Self.routeSafe.withAlphaComponent(route.beaconReached ? 0.12 : 0.05)
        nodes.beaconRim.strokeColor = Self.routeSafe.withAlphaComponent(route.beaconReached ? 0.60 : 0.83)
        nodes.cacheRim.isHidden = !route.showsGuidance || route.cacheTaken
        nodes.beaconSweep.isHidden = !showGround || !showBeacon || route.beaconReached || reduceMotion
        if !nodes.beaconSweep.isHidden {
            let progress = gameplayTime.truncatingRemainder(dividingBy: 2.8) / 2.8
            let radius = CampaignRouteSnapshot.cacheRadius
                + (CampaignRouteSnapshot.beaconRadius - CampaignRouteSnapshot.cacheRadius) * progress
            nodes.beaconSweep.path = circle(radius: radius)
            nodes.beaconSweep.strokeColor = Self.routeSafe.withAlphaComponent(sin(progress * .pi) * 0.46)
        }
        if let entry = route.bossEntry {
            let pocket = nodes.entry ?? makeCampaignPocket(radius: 36)
            if nodes.entry == nil { nodes.ground.addChild(pocket); nodes.entry = pocket }
            pocket.position = CGPoint(x: entry.x, y: entry.y)
            pocket.isHidden = !showBeacon
        } else {
            nodes.entry?.isHidden = true
        }

        if route.showsGuidance {
            let scale = min(1.6, max(0.8, labelScale))
            let heroArea = CGRect(x: hero.x - 30 * scale, y: hero.y - 12 * scale,
                                  width: 60 * scale, height: 82 * scale)
            let beaconDistance = hypot(nodes.beacon.position.x - hero.x, (nodes.beacon.position.y - hero.y) / groundScale)
            let cacheDistance = hypot(nodes.cache.position.x - hero.x, (nodes.cache.position.y - hero.y) / groundScale)
            let nearBeacon = !nodes.beacon.isHidden && !route.beaconReached && beaconDistance <= 96
            let nearCache = !nodes.cache.isHidden && cacheDistance <= 96
            let showCache = nearCache && (!nearBeacon || cacheDistance <= beaconDistance)
            let beaconLabel = CGPoint(x: nodes.beacon.position.x, y: beaconArea.maxY + 13 * scale)
            let cacheLabel = CGPoint(x: nodes.cache.position.x, y: cacheArea.maxY + 13 * scale)
            renderCampaignLabel(.cache, in: nodes, at: cacheLabel, text: showCache ? "ЗАПАС ЛОМА".gameLocalized : nil,
                                viewport: viewport, heroArea: heroArea, scale: scale, depth: labelDepth)
            renderCampaignLabel(.beacon, in: nodes, at: beaconLabel, text: nearBeacon && !showCache ? "МАЯК".gameLocalized : nil,
                                viewport: viewport, heroArea: heroArea, scale: scale, depth: labelDepth)
        } else {
            for label in nodes.labels.values { label.root.isHidden = true }
        }

        renderCampaignPulse(nodes.beaconPulse, at: route.beaconActivatedAt, time: visualTime, duration: 0.52,
                            radii: (6, 52), tint: Self.routeSafe, viewport: viewport, reduceMotion: reduceMotion)
        renderCampaignPulse(nodes.cachePulse, at: route.cacheCollectedAt, time: visualTime, duration: 0.36,
                            radii: (8, 36), tint: Self.routeRisk, viewport: viewport, reduceMotion: reduceMotion)
    }

    private func configureCampaignRoute(_ nodes: CampaignRouteNodes, route: CampaignRouteSnapshot) {
        let beaconGround = CGPoint(x: route.beacon.x, y: route.beacon.y)
        let cacheGround = CGPoint(x: route.cache.x, y: route.cache.y)
        nodes.beacon.position = project(route.beacon)
        nodes.cache.position = project(route.cache)
        nodes.beaconPulse.position = nodes.beacon.position
        nodes.cachePulse.position = nodes.cache.position
        for layer in [nodes.beaconFill, nodes.beaconRim, nodes.beaconSweep] { layer.position = beaconGround }
        let beaconRadius = CGFloat(CampaignRouteSnapshot.beaconRadius)
        nodes.beaconFill.path = circle(radius: beaconRadius)
        let arcs = CGMutablePath()
        for index in 0..<4 {
            let begin = CGFloat(index) * .pi / 2 + .pi / 8
            arcs.move(to: CGPoint(x: cos(begin) * beaconRadius, y: sin(begin) * beaconRadius))
            arcs.addArc(center: .zero, radius: beaconRadius, startAngle: begin, endAngle: begin + .pi / 4, clockwise: false)
        }
        nodes.beaconRim.path = arcs
        nodes.beaconRim.lineWidth = 2
        nodes.beaconSweep.lineWidth = 1.5
        nodes.cacheRim.position = cacheGround
        configureCacheBrackets(nodes.cacheRim, radius: CGFloat(CampaignRouteSnapshot.cacheRadius), scaleY: 1)
    }

    private func configureCacheBrackets(_ rim: SKShapeNode, radius: CGFloat, scaleY: CGFloat) {
        let path = CGMutablePath()
        for side in [CGFloat(-1), 1] {
            let x = side * radius
            let y = radius * 0.5 * scaleY
            path.move(to: CGPoint(x: x * 0.866, y: -y))
            path.addQuadCurve(to: CGPoint(x: x * 0.866, y: y), control: CGPoint(x: x * 1.134, y: 0))
        }
        rim.path = path
        rim.lineWidth = 1.35
        rim.lineCap = .round
        rim.strokeColor = UIColor.iskra(0xA9BDCD).withAlphaComponent(0.54)
    }

    private func addRouteStroke(_ path: CGPath, in parent: SKNode, width: CGFloat, tint: UIColor, layer: CGFloat) {
        let node = SKShapeNode(path: path)
        node.strokeColor = tint
        node.fillColor = .clear
        node.lineWidth = width
        node.lineCap = .round
        node.lineJoin = .round
        node.zPosition = layer
        parent.addChild(node)
    }

    private func makeCampaignPocket(radius: Double) -> SKNode {
        let width = CGFloat(radius), height = width * 0.75, corner = width * 0.32
        let bounds = CGRect(x: -width, y: -height, width: 2 * width, height: 2 * height)
        let floor = SKShapeNode(path: CGPath(rect: bounds, transform: nil))
        floor.fillColor = Self.routeSafe.withAlphaComponent(0.14)
        floor.strokeColor = .clear
        floor.zPosition = 0.42
        let brackets = CGMutablePath()
        for x: CGFloat in [-1, 1] {
            for y: CGFloat in [-1, 1] {
                brackets.addLines(between: [CGPoint(x: x * (width - corner), y: y * height),
                                            CGPoint(x: x * width, y: y * height),
                                            CGPoint(x: x * width, y: y * (height - corner))])
            }
        }
        addRouteStroke(brackets, in: floor, width: 2.1, tint: Self.routeSafe.withAlphaComponent(0.80), layer: 0.01)
        return floor
    }

    private func renderCampaignLabel(_ id: CampaignLabel, in nodes: CampaignRouteNodes, at point: CGPoint, text: String?,
                                     viewport: CGRect, heroArea: CGRect, scale: CGFloat, depth: CGFloat) {
        guard let text, viewport.contains(point) else {
            nodes.labels[id]?.root.isHidden = true
            return
        }
        let label = nodes.labels[id] ?? RouteLabelNodes(parent: nodes.root, tint: id == .cache ? Self.routeRisk : Self.routeSafe)
        nodes.labels[id] = label
        if label.text.text != text {
            label.text.text = text
            let width = label.text.frame.width + 14
            label.plate.path = CGPath(rect: CGRect(x: -width / 2, y: -9, width: width, height: 18), transform: nil)
        }
        label.root.position = point
        label.root.setScale(scale)
        label.root.zPosition = depth
        let width = (label.text.frame.width + 14) * scale
        let bounds = CGRect(x: point.x - width / 2, y: point.y - 9 * scale, width: width, height: 18 * scale)
        label.root.isHidden = !viewport.contains(bounds) || heroArea.intersects(bounds)
    }

    private func renderCampaignPulse(_ node: SKShapeNode, at start: Double?, time: Double, duration: Double,
                                     radii: (start: Double, end: Double), tint: UIColor, viewport: CGRect,
                                     reduceMotion: Bool) {
        guard !reduceMotion, let start, time >= start, time - start < duration,
              viewport.insetBy(dx: -radii.end, dy: -radii.end * groundScale).contains(node.position) else {
            node.isHidden = true
            return
        }
        let fraction = (time - start) / duration
        let expansion = 1 - pow(1 - fraction, 3)
        node.path = circle(radius: radii.start + (radii.end - radii.start) * expansion)
        node.strokeColor = tint.withAlphaComponent(0.9 * (1 - fraction))
        node.lineWidth = 2 * (1 - fraction * 0.6)
        node.isHidden = false
    }

    private func circle(radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
    }

    private func renderSupplemental(_ arena: SupplementalArenaSnapshot, world: SupplementalExpeditionWorldSnapshot?,
                                    hero: CGPoint, viewport: CGRect,
                                    playerRadius: Double, occlusionGround: CGPoint, occlusionBody: CGPoint,
                                    reduceMotion: Bool, depth: (CGPoint) -> CGFloat) {
        if supplementalNodes?.sector != arena.id {
            supplementalNodes?.root.removeFromParent()
            let nodes = SupplementalNodes(sector: arena.id)
            setupSupplemental(nodes, arena: arena)
            addChild(nodes.root)
            supplementalNodes = nodes
        }
        guard let nodes = supplementalNodes else { return }
        let beaconReached = world?.beaconReached ?? arena.beaconReached
        let cacheTaken = world?.cacheTaken ?? arena.cacheCollected
        let retainArea = viewport.insetBy(dx: -48, dy: -48)
        var retainedProps: Set<Int> = []
        for obstacle in world?.obstacles ?? arena.route.obstacles {
            let center = project(obstacle.position)
            let front = center.y + obstacleBounds(obstacle.shape, margin: 0).minY
            let key: String
            if let cell = obstacle.sourceCell {
                key = "supplemental-\(arena.id.rawValue)-cell-\(cell.x)-\(cell.y)"
            } else {
                key = "supplemental-\(arena.id.rawValue)-obstacle-\(obstacle.id)"
            }
            let frame = Frame(Self.supplementalFrames[key])
            let raised = frame?.bounds(at: center) ?? .null
            let area = obstacleBounds(obstacle.shape, margin: 6).offsetBy(dx: center.x, dy: center.y)
            let volume = volumeBounds(obstacle.shape, kind: nil).offsetBy(dx: center.x, dy: center.y)
            let bounds = area.union(raised).union(volume)
            let existing = nodes.obstacles[obstacle.id]
            guard viewport.intersects(bounds) else {
                if let existing, retainArea.intersects(bounds) {
                    existing.setVisible(false)
                    retainedProps.insert(obstacle.id)
                }
                continue
            }
            retainedProps.insert(obstacle.id)
            let fixture = existing ?? makeSupplementalObstacle(obstacle, key: key, frame: frame,
                                                                palette: arena.palette, parent: nodes.root)
            nodes.obstacles[obstacle.id] = fixture
            fixture.setVisible(true)
            fixture.model.zPosition = depth(CGPoint(x: center.x, y: front))
            let drawn = fixture.modelBounds.offsetBy(dx: center.x, dy: center.y)
            fixture.model.alpha = Self.coverAlpha(drawable: drawn, front: front,
                                                 feet: occlusionGround, body: occlusionBody)
        }
        for id in nodes.obstacles.keys where !retainedProps.contains(id) {
            guard let fixture = nodes.obstacles.removeValue(forKey: id) else { continue }
            fixture.floor.removeFromParent()
            fixture.model.removeFromParent()
        }

        nodes.beacon.setConnected(beaconReached)
        let beaconBounds = nodes.beacon.silhouette.offsetBy(dx: nodes.beacon.position.x, dy: nodes.beacon.position.y)
        nodes.beacon.isHidden = !viewport.intersects(beaconBounds)
        nodes.beacon.zPosition = depth(nodes.beacon.position)
        nodes.beaconRim.fillColor = UIColor.iskra(0x84ECFA).withAlphaComponent(beaconReached ? 0.12 : 0.05)
        nodes.beaconRim.strokeColor = UIColor.iskra(0x84ECFA).withAlphaComponent(beaconReached ? 0.6 : 0.83)
        let cacheBounds = RouteCacheCase.silhouette.offsetBy(dx: nodes.cache.position.x, dy: nodes.cache.position.y)
        nodes.cache.isHidden = cacheTaken || !viewport.intersects(cacheBounds)
        nodes.cacheRim.isHidden = cacheTaken
        nodes.cache.zPosition = depth(nodes.cache.position)

        let hazards = world?.hazards.map { ($0.id, $0.snapshot) } ?? [(0, arena.hazards)]
        var visibleHazards: Set<String> = []
        for (id, hazard) in hazards {
            switch hazard {
            case .inductionPlate(let state):
                let center = project(state.center)
                let bounds = ellipseBounds(radius: CGFloat(state.radius + 22)).offsetBy(dx: center.x, dy: center.y)
                guard viewport.intersects(bounds) else { continue }
                let key = "induction-\(id)"
                visibleHazards.insert(key)
                let fixture = supplementalHazard(key, in: nodes)
                renderInductionPlate(state, nodes: fixture, center: center, reduceMotion: reduceMotion, depth: depth)
            case .dockShutters(let shutters):
                for state in shutters {
                    let key = "shutter-\(id)-\(state.side.rawValue)"
                    visibleHazards.insert(key)
                    let fixture = supplementalHazard(key, in: nodes)
                    renderDockShutter(state, nodes: fixture, viewport: viewport, playerRadius: playerRadius,
                                      reduceMotion: reduceMotion, depth: depth)
                }
            }
        }
        for key in nodes.hazards.keys where !visibleHazards.contains(key) {
            nodes.hazards.removeValue(forKey: key)?.layers.forEach { $0.removeFromParent() }
        }
    }

    private func setupSupplemental(_ nodes: SupplementalNodes, arena: SupplementalArenaSnapshot) {
        let route = arena.route
        let boundaryTint = UIColor.iskra(nodes.sector == .foundry ? 0x5E514A : 0x527084)
        let halfWidth = CGFloat(arena.arenaHalfWidth), halfHeight = CGFloat(arena.arenaHalfHeight) * groundScale
        let boundary = SKShapeNode(rectOf: CGSize(width: halfWidth * 2, height: halfHeight * 2))
        boundary.strokeColor = boundaryTint.withAlphaComponent(0.82)
        boundary.lineWidth = 2
        boundary.zPosition = 0.18
        nodes.root.addChild(boundary)
        nodes.beacon.position = project(route.beacon)
        nodes.beaconRim.position = nodes.beacon.position
        nodes.beaconRim.path = ellipse(radius: CGFloat(route.beaconReach))
        nodes.beaconRim.lineWidth = 2
        nodes.cache.position = project(route.cache)
        nodes.cacheRim.position = nodes.cache.position
        configureCacheBrackets(nodes.cacheRim, radius: CGFloat(route.cacheReach), scaleY: groundScale)
    }

    private func makeSupplementalObstacle(_ obstacle: SupplementalSectorObstacle, key: String, frame: Frame?,
                                         palette: SupplementalSectorPalette, parent: SKNode) -> ObstacleNodes {
        let bounds = obstacleBounds(obstacle.shape, margin: 0)
        let accent = UIColor.iskraHex(palette.structureHex) ?? Self.ice
        let plate: SKShapeNode
        switch obstacle.shape {
        case .circle:
            plate = SKShapeNode(ellipseOf: bounds.size)
        case .posts(let radius, let halfSpan):
            plate = SKShapeNode(path: postFootprint(radius: radius, halfSpan: halfSpan))
        case .rectangle:
            // Make the support footprint read as structure rather than
            // another full, colored hazard outline on expedition floors.
            plate = SKShapeNode(rect: bounds)
            let corners = SKShapeNode(path: fixtureCorners(bounds, maximumLength: 7))
            corners.lineWidth = 1.15
            corners.strokeColor = accent.withAlphaComponent(0.65)
            plate.addChild(corners)
        }
        plate.zPosition = 0.7
        plate.lineWidth = 1.05
        plate.strokeColor = accent.withAlphaComponent(0.35)
        plate.fillColor = UIColor.black.withAlphaComponent(0.27)
        addContactShadows(for: obstacle.shape, to: plate)
        let art = fixtureArt(key: key, frame: frame, shape: obstacle.shape, kind: nil, accent: accent)
        let center = project(obstacle.position)
        plate.position = center
        art.node.position = center
        parent.addChild(plate)
        parent.addChild(art.node)
        return ObstacleNodes(floor: plate, model: art.node, modelBounds: art.bounds)
    }

    private func supplementalHazard(_ key: String, in arena: SupplementalNodes) -> SupplementalHazardNodes {
        if let nodes = arena.hazards[key] { return nodes }
        let nodes = SupplementalHazardNodes(parent: arena.root)
        arena.hazards[key] = nodes
        return nodes
    }

    private func renderInductionPlate(_ state: SupplementalInductionPlateState, nodes: SupplementalHazardNodes,
                                      center: CGPoint, reduceMotion: Bool, depth: (CGPoint) -> CGFloat) {
        nodes.show(true)
        let objects = [nodes.floor, nodes.zone, nodes.hatch, nodes.rim, nodes.signal]
        for layer in objects { layer.position = center }
        let radius = state.radius
        let tint = UIColor.iskra(0xFFB86A)
        let warning = state.phase == .warning, active = state.phase == .active
        let progress = reduceMotion ? 0.5 : CGFloat(min(1, max(0, state.progress)))
        let normal = atan2(state.unsafeNormal.y, state.unsafeNormal.x)
        let half = CGMutablePath()
        half.addLines(between: (0...60).map { offset in
            let angle = normal - .pi / 2 + .pi * Double(offset) / 60
            return project(Vector2(x: radius * cos(angle), y: radius * sin(angle)))
        })
        half.closeSubpath()
        nodes.floor.path = ellipse(radius: CGFloat(radius))
        nodes.floor.lineWidth = 1.5
        nodes.floor.fillColor = UIColor.iskra(0x0C0E10).withAlphaComponent(0.62)
        nodes.floor.strokeColor = tint.withAlphaComponent(0.45)
        nodes.zone.path = warning || active ? half : nil
        nodes.zone.fillColor = tint.withAlphaComponent(warning ? 0.09 + 0.11 * progress : 0.14 + 0.44 * (1 - progress))
        nodes.rim.path = warning || active ? half : nil
        nodes.rim.strokeColor = tint.withAlphaComponent(warning ? 0.82 : 0.55 + 0.42 * (1 - progress))
        nodes.rim.lineWidth = active ? 2.4 : 2
        nodes.hatch.path = warning ? inductionHatch(radius: radius, normal: state.unsafeNormal) : nil
        nodes.hatch.strokeColor = tint.withAlphaComponent(0.26 + 0.20 * progress)
        nodes.hatch.lineWidth = 2.2
        let seam = Vector2(x: cos(state.seamHeading), y: sin(state.seamHeading))
        let axis = CGMutablePath()
        axis.addLines(between: [project(Vector2(x: -seam.x * radius, y: -seam.y * radius)),
                                project(Vector2(x: seam.x * radius, y: seam.y * radius))])
        nodes.signal.path = axis
        nodes.signal.strokeColor = tint.withAlphaComponent(active ? 0.94 : 0.53)
        nodes.signal.lineWidth = 2
        let key = "supplemental-foundry-induction-post"
        if nodes.imageName != key {
            for post in [nodes.model, nodes.secondModel] { configure(post, key: key, frame: Frame(Self.supplementalFrames[key])) }
            nodes.imageName = key
        }
        for (post, side) in [(nodes.model, -1.0), (nodes.secondModel, 1.0)] {
            let distance = (radius + 7) * side
            post.position = project(Vector2(x: state.center.x + seam.x * distance, y: state.center.y + seam.y * distance))
            post.zPosition = depth(post.position)
        }
    }

    private func inductionHatch(radius: Double, normal: Vector2) -> CGPath {
        let pattern = CGMutablePath()
        let diagonal = 1 / sqrt(2.0)
        let headingProjection = (normal.x + normal.y) * diagonal
        for offset in stride(from: -radius, to: radius, by: 12.0) {
            let x = -offset * diagonal, y = offset * diagonal
            let half = sqrt(max(0, radius * radius - offset * offset))
            let projection = x * normal.x + y * normal.y
            var start = -half, end = half
            if abs(headingProjection) < 1e-8 {
                guard projection > 1e-6 else { continue }
            } else {
                let crossing = (1e-6 - projection) / headingProjection
                if headingProjection > 0 { start = max(start, crossing) }
                else { end = min(end, crossing) }
            }
            guard start < end else { continue }
            pattern.addLines(between: [project(Vector2(x: x + start * diagonal, y: y + start * diagonal)),
                                       project(Vector2(x: x + end * diagonal, y: y + end * diagonal))])
        }
        return pattern
    }

    private func renderDockShutter(_ state: SupplementalDockShutterState, nodes: SupplementalHazardNodes, viewport: CGRect,
                                   playerRadius: Double, reduceMotion: Bool, depth: (CGPoint) -> CGFloat) {
        let center = project(state.center)
        let open = state.phase == .open, warning = state.phase == .warning
        let progress = reduceMotion ? 0.5 : min(1, max(0, state.progress))
        let sample = Int((progress * 8).rounded())
        let suffix = warning ? "warning-\(sample)" : state.phase.rawValue
        let key = "supplemental-dock-shutter-" + suffix
        let width = CGFloat(state.halfWidth), height = CGFloat(state.halfDepth) * groundScale
        let rect = CGRect(x: -width, y: -height, width: 2 * width, height: 2 * height)
        let frame = Frame(Self.supplementalFrames[key])
        let bounds = rect.insetBy(dx: -16, dy: -16).offsetBy(dx: center.x, dy: center.y).union(frame?.bounds(at: center) ?? .null)
        let visible = viewport.intersects(bounds)
        nodes.show(visible)
        guard visible else { return }
        nodes.secondModel.isHidden = true
        if nodes.imageName != key {
            nodes.placeEdges(open: open)
            configure(nodes.model, key: key, frame: frame)
            nodes.imageName = key
        }
        for layer in [nodes.floor, nodes.hatch, nodes.keyline, nodes.rim, nodes.signal] { layer.position = center }
        nodes.model.position = center
        nodes.model.zPosition = depth(center)
        let tint = UIColor.iskra(open ? 0x8CEBF0 : warning ? 0xFFC777 : 0xFF707B)
        let footprint = open ? CGPath(rect: rect, transform: nil)
            : shutterContact(halfWidth: state.halfWidth, halfDepth: state.halfDepth, radius: playerRadius * 0.7)
        nodes.floor.path = footprint
        nodes.floor.strokeColor = .clear
        nodes.floor.fillColor = tint.withAlphaComponent(open ? 0.07 : warning ? 0.14 : 0.25)
        nodes.rim.path = warning ? footprint.copy(dashingWithPhase: 0, lengths: [9, 6]) : footprint
        nodes.rim.strokeColor = tint.withAlphaComponent(open ? 0.32 : 1)
        nodes.rim.lineWidth = open ? 1 : 2.2
        let signal = CGMutablePath()
        signal.addLines(between: [CGPoint(x: -9, y: -7), CGPoint(x: 0, y: 7), CGPoint(x: 9, y: -7)])
        nodes.signal.path = open ? signal : nil
        nodes.signal.strokeColor = tint
        nodes.signal.lineWidth = 2.4
        nodes.keyline.path = open ? signal : nodes.rim.path
        nodes.keyline.strokeColor = UIColor.iskra(open ? 0x091720 : 0x190E16)
        nodes.keyline.lineWidth = open ? 5 : 4.5
        let stripes = CGMutablePath()
        if !open {
            for x in stride(from: -width - height, to: width, by: 16) {
                let low = max(0, -width - x), high = min(height, width - x)
                guard low < high else { continue }
                stripes.addLines(between: [CGPoint(x: x + low, y: -height + 2 * low),
                                           CGPoint(x: x + high, y: -height + 2 * high)])
            }
        }
        nodes.hatch.path = stripes
        nodes.hatch.strokeColor = tint.withAlphaComponent(warning ? 0.32 : 0.62)
        nodes.hatch.lineWidth = 3.4
    }

    private func shutterContact(halfWidth: Double, halfDepth: Double, radius: Double) -> CGPath {
        let path = CGMutablePath()
        let corners = [(halfWidth, halfDepth), (-halfWidth, halfDepth), (-halfWidth, -halfDepth), (halfWidth, -halfDepth)]
        for (corner, (x, y)) in corners.enumerated() {
            let points = (0...12).map { step in
                let angle = (Double(corner) + Double(step) / 12) * .pi / 2
                return project(Vector2(x: x + cos(angle) * radius, y: y + sin(angle) * radius))
            }
            if corner == 0 { path.move(to: points[0]) }
            for point in points { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private func renderRelay(_ station: CampaignRelayState?, hero: CGPoint, playerPosition: Vector2, viewport: CGRect,
                             time: Double, reduceMotion: Bool, hudInsets: (top: CGFloat, bottom: CGFloat),
                             depth: (CGPoint) -> CGFloat) {
        guard let station else {
            relayNodes?.layers.forEach { $0.removeFromParent() }
            relayNodes = nil
            return
        }
        let nodes = relayNodes ?? RelayNodes(groundScale: groundScale)
        if relayNodes == nil {
            nodes.layers.forEach(addChild)
            relayNodes = nodes
        }
        let center = project(station.position)
        let radius = CGFloat(station.radius)
        let isLocal = viewport.intersects(ellipseBounds(radius: radius + 16).offsetBy(dx: center.x, dy: center.y))
            || viewport.intersects(RelayRig.bounds.offsetBy(dx: center.x, dy: center.y))
        let tint: UIColor = switch station.phase {
        case .idle: .iskra(0xFFD36B)
        case .capturing, .captured: .iskra(0x83EEFF)
        case .offline: .iskra(0x8A97A8)
        }
        let rewardTint = UIColor.iskra(station.reward.accentHex)
        let icon = "relay-reward-\(station.reward.rawValue)"
        if nodes.iconName != icon {
            let frame = Frame(Self.relayFrames[icon])
            configure(nodes.plate, key: icon, frame: frame)
            configure(nodes.locatorIcon, key: icon, frame: frame)
            nodes.iconName = icon
        }
        nodes.floor.isHidden = !isLocal
        nodes.mast.isHidden = !isLocal
        nodes.mast.alpha = station.opacity
        nodes.mast.update(station, at: time, reduceMotion: reduceMotion)
        nodes.plate.alpha = isLocal && station.phase == .idle ? station.opacity : 0
        nodes.signal.alpha = isLocal ? station.opacity : 0
        if isLocal {
            nodes.floor.position = center
            nodes.floor.alpha = station.opacity
            nodes.mast.position = center
            nodes.mast.zPosition = depth(center)
            nodes.plate.position = CGPoint(x: center.x, y: center.y + 22)
            nodes.plate.zPosition = nodes.mast.zPosition + 0.1
            let head = nodes.mast.signalPoint
            nodes.signal.position = CGPoint(x: center.x + head.x, y: center.y + head.y)
            nodes.signal.zPosition = nodes.plate.zPosition + 0.1
            updateRelayGround(nodes, radius: radius, phase: station.phase, progress: station.progress, tint: tint)
            updateRelaySignal(nodes, phase: station.phase, tint: station.phase == .captured ? rewardTint : tint,
                              lift: 0)
        }
        renderRelayStrike(nodes, station.strike, at: center, viewport: viewport)
        updateRelayLocator(nodes, station: station, tint: rewardTint, hero: hero, playerPosition: playerPosition,
                           viewport: viewport, center: center, hudInsets: hudInsets)
    }

    private func updateRelayGround(_ nodes: RelayNodes, radius: CGFloat, phase: CampaignRelayPhase,
                                   progress: Double, tint: UIColor) {
        let active = phase == .capturing
        let outline = ellipse(radius: radius)
        nodes.rim.path = outline
        nodes.rim.strokeColor = UIColor.iskra(0x0A1219)
        nodes.rim.lineWidth = 5
        nodes.rim.fillColor = tint.withAlphaComponent(active ? 0.10 : 0.05)
        let ticks = CGMutablePath()
        ticks.addPath(outline)
        for corner in 0..<4 {
            let angle = Double(corner) * .pi / 2
            let u = cos(angle), v = sin(angle) * groundScale
            ticks.move(to: CGPoint(x: (radius - 7) * u, y: (radius - 7) * v))
            ticks.addLine(to: CGPoint(x: (radius + 4) * u, y: (radius + 4) * v))
        }
        nodes.ticks.path = ticks
        nodes.ticks.lineWidth = 2.2
        nodes.ticks.strokeColor = tint.withAlphaComponent(active ? 0.44 : 0.72)
        nodes.tip.isHidden = !active || progress <= 0 || progress >= 1
        nodes.progress.path = nil
        if phase != .offline, progress > 0 {
            let start = CGFloat.pi / 2, end = start - CGFloat(2 * .pi * progress)
            let path = CGMutablePath()
            let projection = CGAffineTransform(scaleX: 1, y: groundScale)
            if progress >= 1 {
                path.addPath(outline)
            } else {
                path.addArc(center: .zero, radius: radius, startAngle: start, endAngle: end, clockwise: true,
                            transform: projection)
            }
            nodes.progress.path = path
            nodes.progress.lineWidth = 5.2
            nodes.progress.strokeColor = active || phase == .captured ? tint : .iskra(0x8DBACE)
            nodes.tip.position = CGPoint(x: radius * cos(end), y: radius * sin(end) * groundScale)
        }
    }

    private func updateRelaySignal(_ nodes: RelayNodes, phase: CampaignRelayPhase, tint: UIColor, lift: Double) {
        let path = CGMutablePath()
        switch phase {
        case .capturing:
            path.addLines(between: [CGPoint(x: -4.5, y: lift), CGPoint(x: 0, y: 3 + lift), CGPoint(x: 4.5, y: lift)])
        case .captured:
            path.addLines(between: [CGPoint(x: -4.5, y: 2), CGPoint(x: -1.5, y: -1), CGPoint(x: 4.5, y: 5)])
        case .idle, .offline: break
        }
        nodes.signal.path = path
        nodes.signal.strokeColor = tint
    }

    private func renderRelayStrike(_ nodes: RelayNodes, _ strike: CampaignRelayStrikeState?, at center: CGPoint,
                                   viewport: CGRect) {
        guard let strike, viewport.intersects(ellipseBounds(radius: strike.radius).offsetBy(dx: center.x, dy: center.y)) else {
            nodes.strike.isHidden = true
            nodes.beam.isHidden = true
            return
        }
        let tint = UIColor.iskra(0xBFF6FF)
        nodes.strike.isHidden = false
        nodes.strike.position = center
        let waveRadius = strike.hasImpacted ? 30 + CGFloat(strike.progress) * (strike.radius - 30) : strike.radius
        let border = ellipse(radius: waveRadius)
        nodes.strike.path = border
        nodes.strike.lineWidth = strike.hasImpacted ? 5 : 2
        nodes.strike.strokeColor = tint.withAlphaComponent(strike.hasImpacted ? 1 - strike.progress : 0.55 + strike.progress * 0.4)
        nodes.strike.fillColor = tint.withAlphaComponent(strike.hasImpacted ? 0.1 * (1 - strike.progress) : 0.06)
        nodes.beam.isHidden = !strike.hasImpacted
        if strike.hasImpacted {
            let beam = CGMutablePath()
            beam.addLines(between: [center, CGPoint(x: center.x, y: center.y + 950)])
            nodes.beam.path = beam
            nodes.beam.lineWidth = 62 * (1 - CGFloat(strike.progress))
            nodes.beam.strokeColor = tint.withAlphaComponent(0.75 * (1 - strike.progress))
        }
    }

    private func updateRelayLocator(_ nodes: RelayNodes, station: CampaignRelayState, tint: UIColor, hero: CGPoint,
                                    playerPosition: Vector2, viewport: CGRect, center: CGPoint,
                                    hudInsets: (top: CGFloat, bottom: CGFloat)) {
        let field = CGRect(x: viewport.minX, y: viewport.minY + hudInsets.bottom, width: viewport.width,
                           height: max(0, viewport.height - hudInsets.top - hudInsets.bottom))
        let searching = station.phase == .idle && !field.insetBy(dx: -16, dy: -16).contains(center)
        let capturing = station.phase == .capturing
        let captured = station.phase == .captured && viewport.contains(center)
        let margin = min(82, viewport.height / 3)
        let lowY = max(field.minY + 18, viewport.minY + margin)
        let highY = min(field.maxY - 18, viewport.maxY - margin)
        nodes.locator.isHidden = lowY > highY || (!searching && !capturing && !captured)
        guard !nodes.locator.isHidden else { return }
        let bounds = viewport.insetBy(dx: min(72, viewport.width / 3), dy: 0)
        let target = searching ? center : CGPoint(x: center.x, y: center.y + 71)
        nodes.locator.position = CGPoint(x: min(bounds.maxX, max(bounds.minX, target.x)),
                                         y: min(highY, max(lowY, target.y)))
        nodes.locator.alpha = captured ? station.opacity : 1
        nodes.locatorPlate.strokeColor = tint.withAlphaComponent(0.75)
        nodes.locatorArrow.strokeColor = tint
        nodes.locatorArrow.zRotation = atan2(center.y - hero.y, center.x - hero.x)
        nodes.locatorArrow.isHidden = !searching
        let meters = Int((hypot(station.position.x - playerPosition.x, station.position.y - playerPosition.y) / 10).rounded())
        if captured {
            nodes.locatorText.text = station.reward.shortName
        } else if capturing {
            nodes.locatorText.text = "\(Int((station.progress * 100).rounded()))%"
        } else {
            nodes.locatorText.text = "\(meters) м · \(Int(ceil(station.remaining))) с"
        }
    }

    private func renderOperation(_ mission: OperationProgress?, enemies: [EnemyState], viewport: CGRect,
                                 time: Double, reduceMotion: Bool, depth: (CGPoint) -> CGFloat) {
        var visible = Set<OperationMarkerKind>()
        for marker in mission?.markers ?? [] {
            if marker.kind == .cache && marker.isComplete { continue }
            let center = project(marker.position)
            guard viewport.insetBy(dx: -76, dy: -116).contains(center) else { continue }
            visible.insert(marker.kind)
            let leaderHeading = marker.kind == .raidLeader ? enemies.first { $0.position == marker.position }?.heading : nil
            let heading = leaderHeading.map { (Int(($0 * 4 / .pi).rounded()) % 8 + 8) % 8 } ?? 0
            let key: String = switch marker.kind {
            case .cache: "operation-route-cache"
            case .beacon: marker.isComplete ? "operation-beacon-linked" : "operation-beacon-idle"
            case .raidLeader: "operation-intercept-rim-\(heading)"
            case .holdZone: mission?.flowing == true ? mission?.inZone == true ? "operation-hold-holding" : "operation-hold-flow" : "operation-hold-idle"
            }
            let nodes = operationNodes[marker.kind] ?? OperationNodes()
            if operationNodes[marker.kind] == nil {
                operationNodes[marker.kind] = nodes
                addChild(nodes.body)
                if marker.kind == .raidLeader {
                    let chevron = "operation-intercept-chevron"
                    configure(nodes.overlay, key: chevron, frame: Frame(Self.operationFrames[chevron]))
                    nodes.overlay.zPosition = 37
                    addChild(nodes.overlay)
                }
            }
            if key != nodes.imageName {
                nodes.imageName = key
                configure(nodes.body, key: key, frame: Frame(Self.operationFrames[key]))
            }
            nodes.body.position = center
            nodes.body.zPosition = marker.kind == .holdZone || marker.kind == .raidLeader ? 1.15 : depth(center)
            if marker.kind == .raidLeader {
                nodes.overlay.position = center
                nodes.overlay.alpha = reduceMotion ? 1 : 0.85 + 0.15 * CGFloat(sin(time * 6))
            }
        }
        for id in operationNodes.keys where !visible.contains(id) {
            if let nodes = operationNodes.removeValue(forKey: id) {
                nodes.body.removeFromParent()
                nodes.overlay.removeFromParent()
            }
        }
    }

    private func renderCurrent(_ hazard: BattleHazardState, current: BattleCurrentState, viewport: CGRect,
                               time: Double, reduceMotion: Bool) -> Bool {
        let center = project(hazard.position)
        let length = CGFloat(current.halfLength)
        let width = CGFloat(current.halfWidth)
        let cosine = CGFloat(cos(current.heading))
        let sine = CGFloat(sin(current.heading))
        let forward = CGPoint(x: cosine, y: sine * groundScale)
        let across = CGPoint(x: -sine, y: cosine * groundScale)
        let extent = length + width
        guard viewport.insetBy(dx: -extent, dy: -extent).contains(center) else { return false }
        @MainActor func point(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: forward.x * along + across.x * side, y: forward.y * along + across.y * side)
        }
        if hazardNodes[hazard.id]?.kind != .current {
            removeHazard(hazard.id)
            let nodes = HazardNodes(kind: .current)
            let border = CGMutablePath()
            border.addLines(between: [point(-length, -width), point(length, -width), point(length, width), point(-length, width)])
            border.closeSubpath()
            nodes.solid = border
            nodes.dashed = border.copy(dashingWithPhase: 0, lengths: [5, 6])
            nodes.floor.addChild(spillwayBasin(length: length, width: width, point: point))
            nodes.floor.addChild(nodes.zone)
            nodes.floor.addChild(nodes.signal)
            nodes.floor.position = center
            nodes.floor.zPosition = 1
            nodes.signal.zPosition = 0.02
            nodes.signal.lineCap = .round
            addChild(nodes.floor)
            hazardNodes[hazard.id] = nodes
        }
        guard let nodes = hazardNodes[hazard.id] else { return false }
        let active = hazard.phase == .active
        let warning = hazard.phase == .warning
        let tint = UIColor.iskra(warning ? 0xFFD590 : 0x85EDF5)
        nodes.zone.path = active ? nodes.solid : nodes.dashed
        nodes.zone.fillColor = tint.withAlphaComponent(active ? 0.16 : warning ? 0.09 : 0.035)
        nodes.zone.strokeColor = tint.withAlphaComponent(active ? 0.90 : warning ? 0.84 : 0.33)
        nodes.zone.lineWidth = active ? 2 : 1.3
        if active {
            let flow = CGMutablePath()
            let phase = reduceMotion ? 0 : CGFloat((time * 44).truncatingRemainder(dividingBy: 32))
            for step in stride(from: -length + phase, to: length, by: 32) {
                let start = max(-length, step)
                let end = min(length, step + 16)
                for side in [-width * 0.60, 0, width * 0.60] {
                    flow.move(to: point(start, side))
                    flow.addLine(to: point(end, side))
                }
            }
            nodes.signal.path = flow
            nodes.signal.strokeColor = tint.withAlphaComponent(0.7)
            nodes.signal.lineWidth = 1.6
        } else {
            nodes.signal.path = nil
        }
        return true
    }

    /// Real width lies on the warning stencil; these inward facets are scenery,
    /// not collision or a second telegraph. The low bed preserves the flow marks.
    private func spillwayBasin(length: CGFloat, width: CGFloat,
                              point: @MainActor (CGFloat, CGFloat) -> CGPoint) -> SKNode {
        let basin = SKNode()
        basin.name = "spillway-inset-bed"
        basin.zPosition = -0.07

        func corners(_ u: CGFloat, _ v: CGFloat) -> [CGPoint] {
            [point(-length * u, -width * v), point(length * u, -width * v),
             point(length * u, width * v), point(-length * u, width * v)]
        }
        func polygon(_ points: [CGPoint], into path: CGMutablePath) {
            path.addLines(between: points)
            path.closeSubpath()
        }
        func ink(_ path: CGPath, _ color: UInt32, _ layer: CGFloat) {
            let face = SKShapeNode(path: path)
            face.fillColor = .iskra(color)
            face.strokeColor = .clear
            face.lineWidth = 0
            face.zPosition = layer
            basin.addChild(face)
        }

        let shoulder = corners(0.984, 0.970), lip = corners(0.944, 0.895), bed = corners(0.852, 0.727)
        let foundation = CGMutablePath()
        polygon(shoulder, into: foundation)
        ink(foundation, 0x254048, 0)

        // The near bank is in shadow; the far wall faces the ambient light.
        // Derive near/far from projected Y, not the current's world heading.
        let far = CGMutablePath(), near = CGMutablePath(), reflection = CGMutablePath()
        for i in lip.indices {
            let j = (i + 1) % lip.count
            let sunlit = lip[i].y + lip[j].y > 0
            polygon([lip[i], lip[j], bed[j], bed[i]], into: sunlit ? far : near)
            if sunlit {
                func inset(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
                    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                }
                reflection.move(to: inset(lip[i], lip[j], 0.13))
                reflection.addLine(to: inset(lip[i], lip[j], 0.87))
            }
        }
        ink(far, 0x1A353D, 0.010)
        ink(near, 0x0B1720, 0.011)
        let water = CGMutablePath()
        polygon(bed, into: water)
        ink(water, 0x0B2630, 0.020)

        // Two recessed intake combs. Break the aperture into short cuts:
        // no continuous sill or rail across the part the robot can cross.
        let grates = CGMutablePath()
        for end in [CGFloat(-1), 1] {
            for index in -2...2 {
                let v = CGFloat(index) * 0.19
                let a = end * length * 0.738, b = end * length * 0.821
                let low = width * (v - 0.050), high = width * (v + 0.050)
                polygon([point(a, low), point(b, low), point(b, high), point(a, high)], into: grates)
            }
        }
        ink(grates, 0x07151D, 0.030)
        let bevel = SKShapeNode(path: reflection)
        bevel.strokeColor = UIColor.iskra(0x567D83).withAlphaComponent(0.62)
        bevel.lineWidth = 1.15
        bevel.lineCap = .round
        bevel.zPosition = 0.034
        basin.addChild(bevel)
        return basin
    }

    private func makeHazard(_ hazard: BattleHazardState) -> HazardNodes {
        let nodes = HazardNodes(kind: hazard.kind)
        let terrain = hazard.kind == .press ? pressPad(halfExtent: CGFloat(hazard.radius) + 6)
            : ventPad(radius: CGFloat(hazard.radius) * 0.42, kind: hazard.kind)
        nodes.floor.addChild(terrain)
        nodes.floor.addChild(nodes.shade)
        nodes.floor.addChild(nodes.zone)
        nodes.floor.addChild(nodes.signal)
        nodes.floor.zPosition = 0.9
        nodes.shade.zPosition = -0.02
        nodes.shade.fillColor = UIColor.iskra(0x040910).withAlphaComponent(0.20)
        nodes.shade.strokeColor = .clear
        nodes.zone.zPosition = 0.05
        nodes.signal.zPosition = 0.10
        nodes.signal.lineCap = .round
        addChild(nodes.floor)
        addChild(nodes.model)
        addHazardOutline(nodes)
        return nodes
    }

    private func addHazardOutline(_ nodes: HazardNodes) {
        nodes.outline.zPosition = BattleThreatLayer.floorEdge
        nodes.outlineKeyline.strokeColor = .iskra(0x151014)
        nodes.outlineEdge.zPosition = BattleThreatLayer.detail
        for shape in [nodes.outlineKeyline, nodes.outlineEdge] {
            shape.lineJoin = .round
            nodes.outline.addChild(shape)
        }
        if let mouth = nodes.airlockMouth {
            mouth.lineJoin = .round
            mouth.zPosition = 2 * BattleThreatLayer.detail
            nodes.outline.addChild(mouth)
        }
        addChild(nodes.outline)
    }

    private func renderHazardOutline(_ nodes: HazardNodes, path: CGPath?, active: Bool, cameraScale: CGFloat,
                                     tint: UIColor? = nil, mouth: CGPath? = nil) {
        nodes.outline.isHidden = path == nil
        guard let path else { return }
        if let mouth {
            let keyline = CGMutablePath()
            keyline.addPath(path)
            keyline.addPath(mouth)
            nodes.outlineKeyline.path = keyline
        } else {
            nodes.outlineKeyline.path = path
        }
        nodes.outlineEdge.path = path
        nodes.outlineKeyline.lineWidth = (active ? 4.4 : 4) * cameraScale
        nodes.outlineEdge.lineWidth = (active ? 2 : 1.6) * cameraScale
        let hazardTint = active ? Self.hazardImpact : Self.hazardWarning
        nodes.outlineEdge.strokeColor = tint ?? hazardTint
        nodes.airlockMouth?.path = mouth
        nodes.airlockMouth?.lineWidth = (active ? 2.4 : 1.8) * cameraScale
        nodes.airlockMouth?.strokeColor = hazardTint
    }

    private func renderRadialHazardOutline(_ nodes: HazardNodes, state: BattleHazardState, cameraScale: CGFloat) {
        let warning = state.phase == .warning
        let active = state.phase == .active && (state.kind != .press || state.progress < Self.pressImpactCue)
        let boundary = active ? nodes.solid : warning ? nodes.dashed : nil
        guard let boundary, state.kind == .airlock, let inner = state.innerRadius else {
            renderHazardOutline(nodes, path: boundary, active: active, cameraScale: cameraScale)
            return
        }

        // The outer edge marks a pull, while the independent warm rim marks the opening that deals damage.
        let pull = CGMutablePath()
        pull.addPath(boundary)
        let radius = nodes.radius - min(12 * cameraScale, nodes.radius * 0.12)
        for quarter in 0..<4 {
            let heading = (.pi / 4) + Double(quarter) * (.pi / 2)
            let x = CGFloat(cos(heading))
            let y = CGFloat(sin(heading)) * groundScale
            let length = hypot(x, y)
            let tip = CGPoint(x: x * radius, y: y * radius)
            let dx = x / length * cameraScale
            let dy = y / length * cameraScale
            pull.move(to: CGPoint(x: tip.x + 7 * dx - 4 * dy, y: tip.y + 7 * dy + 4 * dx))
            pull.addLine(to: tip)
            pull.addLine(to: CGPoint(x: tip.x + 7 * dx + 4 * dy, y: tip.y + 7 * dy - 4 * dx))
        }
        let opening = ellipse(radius: CGFloat(inner))
        let mouth = active ? opening : opening.copy(dashingWithPhase: 0, lengths: [5, 6])
        renderHazardOutline(nodes, path: pull, active: active, cameraScale: cameraScale,
                            tint: .iskra(active ? 0xDDE3FF : 0xC6C1FF), mouth: mouth)
    }

    private func renderCryoBreath(_ nodes: HazardNodes, state: BattleHazardState, at center: CGPoint, reduceMotion: Bool) {
        guard state.phase == .active else {
            nodes.cryoBreath?.isHidden = true
            return
        }
        let breath = nodes.cryoBreath ?? CryoVentBreath()
        if nodes.cryoBreath == nil {
            nodes.cryoBreath = breath
            // Separate from the atlas sprite: a missing decoration never hides the vent's depth cue.
            addChild(breath)
        }
        breath.position = center
        breath.zPosition = nodes.model.zPosition + 0.001
        breath.apply(progress: state.progress, reduceMotion: reduceMotion)
    }

    private func removeHazard(_ id: Int) {
        guard let nodes = hazardNodes.removeValue(forKey: id) else { return }
        nodes.cryoBreath?.removeFromParent()
        nodes.floor.removeFromParent()
        nodes.signal.removeFromParent()
        nodes.model.removeFromParent()
        nodes.endpoint.removeFromParent()
        nodes.outline.removeFromParent()
    }

    private func renderFence(_ hazard: BattleHazardState, lane: BattleHazardLane, playerRadius: Double, viewport: CGRect,
                             reduceMotion: Bool, cameraScale: CGFloat, depth: (CGPoint) -> CGFloat) -> Bool {
        let start = project(lane.start)
        let end = project(lane.end)
        let reach = CGFloat(lane.width / 2 + playerRadius * 0.5)
        let bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            .insetBy(dx: -(reach + 36), dy: -(reach + 65))
        guard viewport.intersects(bounds) else { return false }
        if hazardNodes[hazard.id]?.kind != .fence {
            removeHazard(hazard.id)
            let nodes = HazardNodes(kind: .fence)
            let rail = CGMutablePath()
            rail.move(to: start)
            rail.addLine(to: end)
            nodes.signal.path = rail
            let light = CGMutablePath()
            let heading = atan2(lane.end.y - lane.start.y, lane.end.x - lane.start.x)
            let x = cos(heading), y = sin(heading)
            for (origin, side) in [(start, 1.0), (end, -1.0)] {
                for (offset, halfLength, halfWidth) in [(21.0, 9.0, 3.2), (36.0, 4.0, 2.0)] {
                    let plate = [(offset - halfLength, -halfWidth), (offset + halfLength, -halfWidth),
                                 (offset + halfLength - 2, halfWidth), (offset - halfLength - 2, halfWidth)]
                    light.addLines(between: plate.map { along, across in
                        let u = along * side
                        return CGPoint(x: origin.x + u * x - across * y,
                                       y: origin.y + (u * y + across * x) * groundScale)
                    })
                    light.closeSubpath()
                }
            }
            nodes.response.first?.path = light
            nodes.response.first?.fillColor = .iskra(0xF9B8F2)
            nodes.floor.addChild(nodes.zone)
            nodes.floor.zPosition = 1.05
            addChild(nodes.floor)
            addChild(nodes.signal)
            addChild(nodes.model)
            addChild(nodes.endpoint)
            addHazardOutline(nodes)
            nodes.model.position = start
            nodes.endpoint.position = end
            nodes.model.zPosition = depth(start)
            nodes.endpoint.zPosition = depth(end)
            hazardNodes[hazard.id] = nodes
        }
        guard let nodes = hazardNodes[hazard.id] else { return false }
        if nodes.radius != reach {
            nodes.radius = reach
            let dx = lane.end.x - lane.start.x, dy = lane.end.y - lane.start.y
            let heading = atan2(dy, dx)
            let x = CGFloat(cos(heading)), y = CGFloat(sin(heading))
            let projection = CGAffineTransform(a: x, b: y * groundScale, c: -y, d: x * groundScale, tx: start.x, ty: start.y)
            let capsule = CGMutablePath()
            capsule.addArc(center: CGPoint(x: hypot(dx, dy), y: 0), radius: reach, startAngle: .pi / 2,
                           endAngle: -.pi / 2, clockwise: true, transform: projection)
            capsule.addArc(center: .zero, radius: reach, startAngle: -.pi / 2,
                           endAngle: -.pi * 1.5, clockwise: true, transform: projection)
            capsule.closeSubpath()
            nodes.solid = capsule
            nodes.dashed = capsule.copy(dashingWithPhase: 0, lengths: [6, 5])
        }
        let active = hazard.phase == .active
        let warned = hazard.phase == .warning
        let tint = UIColor.iskra(active ? 0xFF82EB : warned ? 0xFFBCFA : 0x7C557D)
        let progress = reduceMotion ? 0.6 : CGFloat(hazard.progress)
        nodes.zone.path = active || warned ? nodes.solid : nodes.dashed
        nodes.zone.strokeColor = active || warned ? .clear : tint.withAlphaComponent(0.38)
        nodes.zone.fillColor = tint.withAlphaComponent(active ? 0.19 : warned ? 0.08 + 0.11 * progress : 0)
        nodes.zone.lineWidth = 1.35
        nodes.signal.strokeColor = active ? .white : tint
        nodes.signal.lineWidth = active ? 2.4 : 1.1
        nodes.signal.alpha = active ? 0.95 : warned ? 0.42 + 0.45 * progress : 0
        let reflection = max(0, 1 - CGFloat(hazard.progress) / (reduceMotion ? 0.31 : 0.46))
        nodes.response.first?.isHidden = !active || reflection <= 0
        nodes.response.first?.alpha = (reduceMotion ? 0.24 : 0.38) * reflection
        renderHazardOutline(nodes, path: active ? nodes.solid : warned ? nodes.dashed : nil,
                            active: active, cameraScale: cameraScale)
        if nodes.imageName != hazard.phase.rawValue {
            nodes.imageName = hazard.phase.rawValue
            // The warning follows the floor. When powered, the beam joins the two raised contacts.
            nodes.signal.position.y = active ? 17 : 0
            nodes.signal.zPosition = active ? 29 : BattleThreatLayer.floorEdge - BattleThreatLayer.detail
            let key = "neon-pylon-\(hazard.phase.rawValue)"
            configure(nodes.model, key: key + "-start", frame: Frame(Self.neonFrames[key + "-start"]))
            configure(nodes.endpoint, key: key + "-end", frame: Frame(Self.neonFrames[key + "-end"]))
        }
        return true
    }

    private func updateHazard(_ nodes: HazardNodes, state: BattleHazardState, radius: CGFloat,
                              cameraScale: CGFloat, reduceMotion: Bool) {
        if nodes.radius != radius {
            nodes.radius = radius
            nodes.solid = ellipse(radius: radius)
            nodes.dashed = nodes.solid.copy(dashingWithPhase: 0, lengths: [5, 6])
            nodes.shade.path = nodes.solid
            prepareRadialResponse(nodes, radius: radius)
        }
        renderRadialResponse(nodes, state: state, radius: radius, cameraScale: cameraScale, reduceMotion: reduceMotion)
        // Lower the floor grid's contrast under the active contact outline.
        nodes.shade.isHidden = state.phase == .idle ||
            (state.kind == .press && state.phase == .active && state.progress >= Self.pressImpactCue)
        // Keep the decorative sweep out of the gaps in the warning edge, including its first frame.
        let warningReach = radius - min(5 * cameraScale / groundScale, radius * 0.2)
        if state.kind == .airlock, let inner = state.innerRadius {
            updateAirlock(nodes, state: state, radius: radius, warningReach: warningReach,
                          inner: CGFloat(inner), reduceMotion: reduceMotion)
            return
        }
        if state.kind == .geyser {
            let active = state.phase == .active
            let warning = state.phase == .warning
            let acid = UIColor.iskra(active ? 0xFF96AF : 0xD85A88)
            let progress = reduceMotion ? 0.6 : CGFloat(state.progress)
            nodes.zone.path = active || warning ? nodes.solid : nodes.dashed
            nodes.zone.strokeColor = active || warning ? .clear : acid.withAlphaComponent(0.42)
            nodes.zone.fillColor = acid.withAlphaComponent(active ? 0.14 : warning ? 0.06 + progress * 0.10 : 0.025)
            nodes.zone.lineWidth = active ? 2.4 : 1.4
            nodes.signal.path = warning ? ellipse(radius: min(warningReach, radius * (1 - 0.46 * progress))) : nil
            nodes.signal.strokeColor = UIColor.iskra(0xFFD4D9)
            nodes.signal.lineWidth = active ? 1.8 : 1.1
            if nodes.imageName == nil {
                nodes.imageName = "hive-geyser"
                configure(nodes.model, key: "hive-geyser", frame: Frame(Self.hiveFrames["hive-geyser"]))
            }
            return
        }
        let press = state.kind == .press
        let accent = press ? Self.amber : Self.frost
        let progress = min(1, max(0, CGFloat(state.progress)))
        nodes.signal.path = nil
        nodes.signal.fillColor = .clear
        nodes.signal.lineWidth = 1.6
        nodes.zone.fillColor = .clear
        nodes.zone.lineWidth = 1.2

        switch state.phase {
        case .idle:
            nodes.zone.path = nodes.dashed
            nodes.zone.strokeColor = accent.withAlphaComponent(0.35)
        case .warning:
            nodes.zone.path = nodes.solid
            nodes.zone.strokeColor = .clear
            let calmPress = press && reduceMotion
            let warningTint = press ? Self.hazardWarning : UIColor.white
            let cueProgress = reduceMotion ? 0.5 : progress
            nodes.zone.fillColor = warningTint.withAlphaComponent(0.09 + cueProgress * 0.10)
            if !calmPress {
                let sweep = radius * (1 - 0.59 * cueProgress)
                nodes.signal.path = ellipse(radius: press ? sweep : min(warningReach, sweep))
            }
            nodes.signal.strokeColor = accent.withAlphaComponent(0.84)
        case .active:
            let intensity = press ? max(0, 1 - progress / CGFloat(Self.pressImpactCue)) : 1 - 0.67 * (reduceMotion ? 0.5 : progress)
            let activeFill = press ? Self.amber : UIColor.iskra(0xDFF8FF)
            nodes.zone.path = intensity > 0 ? nodes.solid : nodes.dashed
            nodes.zone.strokeColor = intensity > 0 ? .clear : activeFill.withAlphaComponent(0.31 + intensity * 0.69)
            nodes.zone.fillColor = activeFill.withAlphaComponent(intensity * (press ? 0.31 : 0.24))
            nodes.zone.lineWidth = 1.2 + intensity * 2.1
        }

        let imageName = press ? pressImage(state, reduceMotion: reduceMotion) : "cryo-vent"
        if nodes.imageName != imageName {
            nodes.imageName = imageName
            let frame = press ? Self.pressFrame : Frame(Self.cryoFrames[imageName])
            configure(nodes.model, key: imageName, frame: frame)
        }
    }

    private func prepareRadialResponse(_ nodes: HazardNodes, radius: CGFloat) {
        switch nodes.kind {
        case .press:
            nodes.response.first?.fillColor = .iskra(0xDFC09A)
        case .cryovent:
            let fractures = CGMutablePath()
            for heading in [0.26, 2.33, 4.28] {
                let axis = CGPoint(x: cos(heading), y: sin(heading))
                func point(_ distance: CGFloat, _ side: CGFloat) -> CGPoint {
                    CGPoint(x: (axis.x * distance - axis.y * side) * radius,
                            y: (axis.y * distance + axis.x * side) * radius * groundScale)
                }
                fractures.addLines(between: [point(0.39, 0), point(0.51, 0.08), point(0.66, -0.02), point(0.83, 0.035)])
                fractures.addLines(between: [point(0.66, -0.02), point(0.72, -0.14)])
            }
            nodes.response.first?.path = fractures
            nodes.response.first?.strokeColor = .iskra(0xBBEEFA)
        case .geyser:
            for (ring, node) in nodes.response.enumerated() {
                let cells = CGMutablePath()
                let reach = radius * (ring == 0 ? 0.49 : 0.77)
                let cell = radius * (ring == 0 ? 0.14 : 0.12)
                for i in 0..<6 {
                    let direction = (CGFloat(i) + (ring == 0 ? 0.0 : 0.5)) * .pi / 3
                    let center = CGPoint(x: cos(direction) * reach, y: sin(direction) * reach)
                    cells.addLines(between: (0..<6).map { side in
                        let angle = CGFloat(side) * .pi / 3
                        return CGPoint(x: center.x + cell * cos(angle), y: (center.y + cell * sin(angle)) * groundScale)
                    })
                    cells.closeSubpath()
                }
                node.path = cells
                node.fillColor = .iskra(0x96334D)
                node.strokeColor = .iskra(0xEB8796)
            }
        case .fence, .airlock, .current:
            break
        }
    }

    private func renderRadialResponse(_ nodes: HazardNodes, state: BattleHazardState, radius: CGFloat,
                                      cameraScale: CGFloat, reduceMotion: Bool) {
        for node in nodes.response { node.isHidden = state.phase != .active }
        guard state.phase == .active else { return }
        let progress = CGFloat(state.progress)
        switch nodes.kind {
        case .press:
            guard let dust = nodes.response.first else { return }
            let life = min(1, progress / 0.79)
            dust.alpha = (reduceMotion ? 0.24 : 0.44) * (1 - life) * (1 - life)
            let reach = radius * (0.89 + 0.29 * (reduceMotion ? 0.25 : life))
            let flecks = CGMutablePath()
            for i in 0..<8 {
                let heading = (CGFloat(i) + 0.4) * .pi / 4
                let x = cos(heading) * reach, y = sin(heading) * reach * groundScale
                let size = radius * (i.isMultiple(of: 3) ? 0.09 : 0.06)
                flecks.addLines(between: [CGPoint(x: x - size, y: y), CGPoint(x: x + size * 0.30, y: y - size * 0.47),
                                          CGPoint(x: x + size, y: y + size * 0.18), CGPoint(x: x, y: y + size * 0.47)])
                flecks.closeSubpath()
            }
            dust.path = flecks
        case .cryovent:
            nodes.response.first?.alpha = (reduceMotion ? 0.35 : 0.59) * (1 - 0.85 * progress)
            nodes.response.first?.lineWidth = 1.25 * cameraScale
        case .geyser:
            for (ring, cells) in nodes.response.enumerated() {
                let peak = ring == 0 ? 0.14 : 0.56
                let glow = max(0, 1 - abs(progress - peak) / 0.48)
                cells.alpha = reduceMotion ? 0.22 * (1 - progress) : 0.58 * glow
                cells.lineWidth = cameraScale
            }
        case .fence, .airlock, .current:
            break
        }
    }

    private func updateAirlock(_ nodes: HazardNodes, state: BattleHazardState, radius: CGFloat, warningReach: CGFloat,
                               inner: CGFloat, reduceMotion: Bool) {
        if nodes.airlockHatch == nil {
            let hatch = OrbitalHatch(radius: inner, groundScale: groundScale)
            nodes.floor.addChild(hatch)
            nodes.airlockHatch = hatch
        }
        nodes.airlockHatch?.apply(phase: state.phase, progress: state.progress, reduceMotion: reduceMotion)
        let active = state.phase == .active
        let warning = state.phase == .warning
        let tint = UIColor.iskra(active ? 0xDDE3FF : warning ? 0xC6C1FF : 0x889DBE)
        let progress = reduceMotion ? 0.6 : CGFloat(state.progress)
        nodes.zone.path = active || warning ? nodes.solid : nodes.dashed
        nodes.zone.strokeColor = active || warning ? .clear : tint.withAlphaComponent(0.31)
        nodes.zone.fillColor = tint.withAlphaComponent(active ? 0.13 : warning ? 0.05 + progress * 0.08 : 0.02)
        nodes.zone.lineWidth = active ? 2.2 : 1.25
        nodes.signal.path = nil
        if active || warning {
            if !reduceMotion {
                let sweep = max(inner * 1.12, radius - (radius - inner) * progress)
                nodes.signal.path = ellipse(radius: warning ? min(warningReach, sweep) : sweep)
            }
        } else {
            nodes.signal.path = ellipse(radius: inner)
        }
        nodes.signal.strokeColor = tint.withAlphaComponent(0.5)
        nodes.signal.fillColor = .clear
        nodes.signal.lineWidth = active ? 2 : 1.15
        let key = "orbit-beacon-\(state.phase.rawValue)"
        if nodes.imageName != key {
            nodes.imageName = key
            configure(nodes.model, key: key, frame: Frame(Self.orbitFrames[key]))
        }
    }

    private func pressImage(_ state: BattleHazardState, reduceMotion: Bool) -> String {
        let amount: Double
        switch state.phase {
        case .idle:
            let lift = state.id == 1 ? min(1, state.progress * (2.8 / 0.52)) : state.progress
            amount = lift * lift * (3 - 2 * lift)
        case .warning:
            return "rust-press-warning"
        case .active:
            amount = reduceMotion ? 0 : max(0, 1 - state.progress * (0.8 / 0.07))
        }
        return "rust-press-\(Int((amount * 8).rounded()))"
    }

    private func pressPad(halfExtent: CGFloat) -> SKNode {
        let halfHeight = halfExtent * groundScale
        let footprint = CGRect(x: -halfExtent, y: -halfHeight, width: 2 * halfExtent, height: 2 * halfHeight)
        let plate = SKShapeNode(rect: footprint)
        plate.strokeColor = Self.amber.withAlphaComponent(0.46)
        plate.lineWidth = 1.3
        let marks = CGMutablePath()
        for offset in stride(from: -2 * halfExtent, through: 2 * halfExtent, by: 18) {
            let minY = max(-halfExtent, -halfExtent - offset)
            let maxY = min(halfExtent, halfExtent - offset)
            marks.move(to: CGPoint(x: minY + offset, y: minY * groundScale))
            marks.addLine(to: CGPoint(x: maxY + offset, y: maxY * groundScale))
        }
        let stripes = SKShapeNode(path: marks)
        stripes.strokeColor = Self.amber.withAlphaComponent(0.16)
        stripes.lineWidth = 4.8
        plate.addChild(stripes)
        return plate
    }

    private func ventPad(radius: CGFloat, kind: BattleHazardKind) -> SKNode {
        // Distinct foundations sit under the hazards and share their fixed model origin.
        let sides = kind == .airlock ? 8 : 6
        let vertices = (0..<sides).map { side in
            let angle = Double(side) * 2 * .pi / Double(sides) + (kind == .airlock ? .pi / 8 : 0)
            let reach = kind == .geyser && !side.isMultiple(of: 2) ? radius * 0.79 : radius
            return CGPoint(x: reach * CGFloat(cos(angle)), y: reach * CGFloat(sin(angle)) * groundScale)
        }
        let footprint = CGMutablePath()
        footprint.addLines(between: vertices)
        footprint.closeSubpath()
        let plate = SKShapeNode(path: footprint)
        let ground: UIColor = switch kind {
        case .airlock: .iskra(0x18202D)
        case .geyser: .iskra(0x331A2B)
        default: .iskra(0x02080E)
        }
        let trim: UIColor = switch kind {
        case .airlock: .iskra(0x9DAFC8)
        case .geyser: .iskra(0xD97799)
        default: Self.frost
        }
        plate.fillColor = ground.withAlphaComponent(0.84)
        plate.strokeColor = trim.withAlphaComponent(0.52)
        plate.lineWidth = 1.4
        let grate = CGMutablePath()
        if kind == .airlock {
            for side in [CGFloat(-1), 1] {
                let center = side * radius * 0.71
                let half = radius * 0.08
                let slot = CGRect(x: center - half, y: -radius * groundScale * 0.28,
                                  width: 2 * half, height: radius * groundScale * 0.56)
                grate.addPath(CGPath(rect: slot, transform: nil))
            }
        } else if kind == .geyser {
            for (index, point) in vertices.enumerated() where index.isMultiple(of: 2) {
                grate.move(to: CGPoint(x: point.x * 0.52, y: point.y * 0.52))
                grate.addLine(to: CGPoint(x: point.x * 0.93, y: point.y * 0.93))
            }
        } else {
            let edge = radius * CGFloat(sqrt(3.0)) / 2
            for x in stride(from: -radius + 6, to: radius, by: 6) {
                let halfHeight = min(edge, (radius - abs(x)) * CGFloat(sqrt(3.0))) * groundScale
                grate.move(to: CGPoint(x: x, y: -halfHeight))
                grate.addLine(to: CGPoint(x: x, y: halfHeight))
            }
        }
        let bars = SKShapeNode(path: grate)
        bars.strokeColor = trim.withAlphaComponent(0.30)
        bars.lineWidth = kind == .geyser ? 3.2 : 1.2
        plate.addChild(bars)
        return plate
    }

    private func makeObstacle(_ obstacle: BattleObstacleState, footprint: CGRect, key: String, frame: Frame?) -> ObstacleNodes {
        let plate: SKShapeNode
        switch obstacle.shape {
        case .circle:
            plate = SKShapeNode(ellipseOf: footprint.size)
        case .posts(let radius, let halfSpan):
            plate = SKShapeNode(path: postFootprint(radius: radius, halfSpan: halfSpan))
        case .rectangle:
            plate = SKShapeNode(rect: footprint)
            let corners = SKShapeNode(path: fixtureCorners(footprint, maximumLength: 8))
            corners.lineWidth = 1.15
            corners.strokeColor = Self.ice.withAlphaComponent(0.76)
            plate.addChild(corners)
        }
        plate.fillColor = UIColor.black.withAlphaComponent(0.42)
        plate.strokeColor = Self.ice.withAlphaComponent(0.4)
        plate.lineWidth = 1
        plate.zPosition = 0.7
        addContactShadows(for: obstacle.shape, to: plate)
        let accent: UIColor = switch obstacle.kind {
        case .crate: .iskra(0xFFB05D)
        case .console: .iskra(0x73EBD9)
        case .billboard, .tower, .kiosk: .iskra(0xB8A0FF)
        case .spire: .iskra(0xE08DA7)
        case .pod, .arch: .iskra(0xABE3A2)
        default: Self.ice
        }
        // A Spillway console and Orbit cargo share obstacle ID 5. Use the
        // physical form for these two bakes, not the sector-atlas lookup key.
        var artKey = key
        if case .rectangle(let hw, let hd) = obstacle.shape, obstacle.kind == .crate || obstacle.kind == .console {
            artKey = "orbital-\(obstacle.kind.rawValue)-\(hw)-\(hd)"
        }
        let art = fixtureArt(key: artKey, frame: frame, shape: obstacle.shape, kind: obstacle.kind, accent: accent)
        addChild(plate)
        addChild(art.node)
        let towerCover: NeonTowerCover? = if obstacle.kind == .tower {
            NeonTowerCover(hull: NeonTowerHull(floor: obstacleBounds(obstacle.shape, margin: 0),
                                               height: volumeHeight(obstacle.shape, kind: .tower)))
        } else { nil }
        return ObstacleNodes(floor: plate, model: art.node, modelBounds: art.bounds, towerCover: towerCover)
    }

    private func postFootprint(radius: Double, halfSpan: Double) -> CGPath {
        let path = CGMutablePath()
        let diameter = CGFloat(radius) * 2
        for dx in [-halfSpan, halfSpan] {
            path.addEllipse(in: CGRect(x: CGFloat(dx - radius), y: -diameter * groundScale / 2,
                                       width: diameter, height: diameter * groundScale))
        }
        return path
    }

    private func fixtureCorners(_ bounds: CGRect, maximumLength: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let length = min(maximumLength, min(bounds.width, bounds.height) * 0.43)
        for sx in [CGFloat(-1), 1] {
            for sy in [CGFloat(-1), 1] {
                let x = sx * bounds.width * 0.5, y = sy * bounds.height * 0.5
                path.move(to: CGPoint(x: x - sx * length, y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y - sy * length))
            }
        }
        return path
    }

    private static func coverAlpha(drawable: CGRect, front: CGFloat, feet: CGPoint, body: CGPoint,
                                   towerCover: NeonTowerCover? = nil, origin: CGPoint = .zero) -> CGFloat {
        guard !drawable.isEmpty, !drawable.isNull else { return 1 }
        func smooth(_ value: CGFloat) -> CGFloat {
            let t = min(1, max(0, value))
            return t * t * (3 - 2 * t)
        }
        let dx = min(body.x - drawable.minX, drawable.maxX - body.x)
        let dy = min(body.y - drawable.minY, drawable.maxY - body.y)
        let crossing = smooth((feet.y - front) / 8)
        let overlap = smooth((dx + 8) / 13) * smooth((dy + 6) / 12)
        if let towerCover, crossing > 0, overlap > 0 {
            let local = CGPoint(x: body.x - origin.x, y: body.y - origin.y)
            return 1 - 0.56 * crossing * overlap * towerCover.weight(for: local)
        }
        return 1 - 0.56 * crossing * overlap
    }

    private static let contactShadowTexture: SKTexture = {
        let size = CGSize(width: 64, height: 64)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { output in
            let colors = [UIColor.black.withAlphaComponent(0.60).cgColor,
                          UIColor.black.withAlphaComponent(0.34).cgColor,
                          UIColor.black.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                            locations: [0, 0.50, 1]) else { return }
            let center = CGPoint(x: 32, y: 32)
            output.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                                endCenter: center, endRadius: 32, options: [])
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }()

    private func addContactShadows(for shape: BattleObstacleShape, to plate: SKShapeNode) {
        let disks: [(CGFloat, CGSize)]
        switch shape {
        case .posts(let radius, let span):
            let size = CGSize(width: CGFloat(radius) * 2.8, height: CGFloat(radius) * groundScale * 2.65)
            disks = [(-CGFloat(span), size), (CGFloat(span), size)]
        default:
            let size = obstacleBounds(shape, margin: 0).size
            disks = [(0, CGSize(width: size.width * 1.28, height: size.height * 1.32))]
        }
        for (x, size) in disks {
            let shadow = SKSpriteNode(texture: Self.contactShadowTexture)
            shadow.size = size
            shadow.position = CGPoint(x: x, y: -2)
            shadow.zPosition = -0.07
            shadow.name = "fixture-contact-shadow"
            plate.addChild(shadow)
        }
    }

    private func volumeHeight(_ shape: BattleObstacleShape, kind: BattleObstacleKind?) -> CGFloat {
        let box = obstacleBounds(shape, margin: 0)
        let span = max(box.width, box.height)
        return switch kind {
        case .crate: min(28, max(10, span * 0.49))
        case .console, .kiosk: min(36, max(16, span * 0.72))
        case .spire: min(104, max(30, span * 1.58))
        case .tower: min(88, max(36, span * 1.52))
        case .arch: min(45, max(26, span * 0.49))
        case .billboard: min(51, max(26, span * 0.72))
        default: min(49, max(11, min(box.width, box.height / groundScale) * 0.57))
        }
    }

    private func volumeBounds(_ shape: BattleObstacleShape, kind: BattleObstacleKind?) -> CGRect {
        let floor = obstacleBounds(shape, margin: 0)
        let aerialClearance: CGFloat = kind == .tower ? 12 : 0
        return CGRect(x: floor.minX, y: floor.minY, width: floor.width,
                      height: floor.height + volumeHeight(shape, kind: kind) + aerialClearance)
            .insetBy(dx: -2, dy: -2)
    }

    private static func isProjectedFixture(_ kind: BattleObstacleKind?) -> Bool {
        switch kind {
        case .crate, .console, .kiosk, .spire, .tower: true
        case .arch, .billboard: true
        case .pod: true
        default: false
        }
    }

    /// Unit model space: ±1 in X/Y spans the collision footprint; 0...1 in Z
    /// spans the existing clearance. Draw back to front once, only on cache miss.
    private struct OrbitalFixture {
        let context: CGContext
        let floor: CGRect
        let height: CGFloat
        let blueprint: Bool

        private typealias Vertex = (x: CGFloat, y: CGFloat, z: CGFloat)

        // Orbit reference: ink glass (#010307–#142238) beneath pale violet
        // structure edges; warm accents are hardware, not general lighting.
        private func glass(_ color: UInt32) -> UInt32 {
            switch color {
            case 0xFFB05D: return 0xFFD36B // paired latch contacts
            case 0xFFC368: return 0x171C37 // rails: dark glass underneath the rim
            case 0xED8D36, 0xA45830: return 0x1B1834
            case 0x96B3BE: return 0x425595 // quiet embossed spark
            case 0x7FE7D4: return 0x9CA8F7 // tactile keycaps
            case 0x095050: return 0x091427 // tinted glass rather than lit pixels
            case 0x187272: return 0x101D3A
            case 0x73EBD9: return 0x394980
            case 0xBFFFF2: return 0x8292D1 // signal survives at small size; bezel adds the glow
            // Opaque cargo inks sampled after the starter hero's blueprintGlass transform.
            case 0x0A1223: return 0x0A1223 // deep shell shadow
            case 0x0B1629: return 0x0B1629 // dark shell
            case 0x111F39: return 0x111F39 // cobalt shell
            case 0x162744: return 0x162744 // lit shell bevel
            case 0x192B4A: return 0x192B4A // grazing pad bevel
            default:
                // Translate the existing facet-light order to colored ink.
                let y = ((color >> 16) * 2 + ((color >> 8) & 255) * 3 + (color & 255)) / 6
                return ((3 + y / 12) << 16) | ((6 + y / 8) << 8) | (14 + y / 5)
            }
        }

        private func rim(_ color: UInt32, _ width: CGFloat, _ strength: CGFloat, _ vertices: [Vertex]) {
            guard blueprint else { return }
            let points = vertices.map { p in
                CGPoint(x: p.x * floor.width * 0.5, y: p.y * floor.height * 0.5 + p.z * height)
            }
            // Two bounded passes, no cropped bloom and no extra SpriteKit nodes.
            let tint = UIColor.iskra(color)
            for (w, alpha) in [(width + 1.15, strength * 0.19), (width, strength)] {
                context.beginPath()
                context.addLines(between: points)
                context.setStrokeColor(tint.withAlphaComponent(alpha).cgColor)
                context.setLineWidth(w)
                context.strokePath()
            }
        }

        private func face(_ color: UInt32, _ vertices: [Vertex]) {
            let points = vertices.map { p in
                CGPoint(x: p.x * floor.width * 0.5, y: p.y * floor.height * 0.5 + p.z * height)
            }
            context.beginPath()
            context.addLines(between: points)
            context.closePath()
            context.setFillColor(UIColor.iskra(blueprint ? glass(color) : color).cgColor)
            context.fillPath()
        }

        // Chamfered extrusion. A full dark backfill prevents transparent seams
        // between adjacent antialiased faces at fractional world coordinates.
        private func slab(_ radius: CGFloat, near: CGFloat, far: CGFloat, bottom: CGFloat, top: CGFloat,
                          bevel: CGFloat, tones: (front: UInt32, lit: UInt32, shade: UInt32, deck: UInt32)) {
            let a = radius - bevel, b = near + bevel, c = far - bevel
            face(tones.front, [(-a, near, bottom), (a, near, bottom), (radius, b, bottom),
                               (radius, c, top), (a, far, top), (-a, far, top),
                               (-radius, c, top), (-radius, b, bottom)])
            face(tones.lit, [(-radius, b, bottom), (-a, near, bottom), (-a, near, top), (-radius, b, top)])
            face(tones.shade, [(a, near, bottom), (radius, b, bottom), (radius, b, top), (a, near, top)])
            face(tones.deck, [(-a, near, top), (a, near, top), (radius, b, top), (radius, c, top),
                              (a, far, top), (-a, far, top), (-radius, c, top), (-radius, b, top)])
            // Structural creases only. Lighting stays on the visible front
            // and upper surfaces and is repainted by any nearer component.
            switch tones.deck {
            case 0x718D9D, 0xA9C6CC:
                rim(0xACB6FF, 0.93, 0.89, [(-a, near, top), (a, near, top), (radius, b, top),
                                           (radius, c, top), (a, far, top), (-a, far, top),
                                           (-radius, c, top), (-radius, b, top), (-a, near, top)])
            case 0x9AB6BF, 0x8FAAB3:
                rim(0x8A96FF, 0.76, 0.58, [(-radius, b, top), (-a, near, top), (a, near, top), (radius, b, top)])
            case 0x637E8B, 0x829CA6:
                rim(0x657CCB, 0.71, 0.49, [(-radius, b, bottom), (-a, near, bottom), (a, near, bottom),
                                           (radius, b, bottom), (radius, c, top)])
            default:
                break
            }
        }

        func cargo() {
            // The low, closed carrier still traces the full collision rectangle.
            // Pull in the upper shell only; its support must not become invisible.
            slab(1.0, near: -1.0, far: 1.0, bottom: 0, top: 0.15, bevel: 0.08,
                 tones: (0x0B1629, 0x111F39, 0x0A1223, 0x111F39))
            rim(0x7796A8, 0.92, 0.72, [(-1.0, -0.92, 0.15), (-0.92, -1.0, 0.15),
                                       (0.92, -1.0, 0.15), (1.0, -0.92, 0.15)])
            rim(0x526E86, 0.70, 0.59, [(-1.0, 0.36, 0.15), (-1.0, 0.92, 0.15), (-0.92, 1.0, 0.15),
                                       (0.92, 1.0, 0.15), (1.0, 0.92, 0.15), (1.0, 0.36, 0.15)])
            slab(0.92, near: -0.53, far: 0.48, bottom: 0.14, top: 0.57, bevel: 0.20,
                 tones: (0x111F39, 0x162744, 0x0B1629, 0x111F39))
            rim(0x88AABD, 0.89, 0.74, [(-0.92, -0.33, 0.15), (-0.92, -0.33, 0.57),
                                       (-0.72, -0.53, 0.57), (-0.45, -0.53, 0.57)])
            rim(0x86A3B8, 0.82, 0.69, [(0.92, -0.33, 0.17), (0.92, -0.33, 0.57),
                                       (0.92, 0.22, 0.57)])
            slab(0.82, near: -0.44, far: 0.42, bottom: 0.55, top: 0.70, bevel: 0.20,
                 tones: (0x111F39, 0x192B4A, 0x0B1629, 0x111F39))
            rim(0x89B4C7, 0.91, 0.81, [(-0.82, -0.24, 0.70), (-0.62, -0.44, 0.70),
                                       (0.62, -0.44, 0.70), (0.82, -0.24, 0.70), (0.82, 0.13, 0.70)])
            // Recessed lock indicator, not a long display across the lid.
            face(0x0A1223, [(-0.25, -0.531, 0.30), (0.22, -0.531, 0.30), (0.28, -0.531, 0.35),
                            (0.28, -0.531, 0.47), (0.20, -0.531, 0.51),
                            (-0.25, -0.531, 0.51), (-0.30, -0.531, 0.45), (-0.30, -0.531, 0.36)])
            rim(0x9DE6EB, 0.95, 0.87, [(-0.14, -0.531, 0.406), (0.10, -0.531, 0.406),
                                       (0.16, -0.531, 0.438)])
        }

        func command() {
            // Broad shoe, narrow neck in shadow, then a cantilevered keyboard.
            slab(0.82, near: -0.96, far: -0.37, bottom: 0, top: 0.13, bevel: 0.21,
                 tones: (0x293F51, 0x627E8D, 0x152433, 0x829CA6))
            rim(0x879CEB, 0.82, 0.70, [(-0.80, -0.75, 0.13), (-0.61, -0.96, 0.13),
                                        (0.61, -0.96, 0.13), (0.80, -0.75, 0.13)])
            slab(0.65, near: -0.80, far: -0.38, bottom: 0.13, top: 0.20, bevel: 0.14,
                 tones: (0x203344, 0x465F70, 0x122330, 0x344A5B))
            slab(0.49, near: -0.65, far: 0.49, bottom: 0.19, top: 0.52, bevel: 0.19,
                 tones: (0x334A5B, 0x5C7688, 0x152534, 0x112230))
            // The console's load path stays inside the original narrow neck.
            face(0x182A38, [(-0.30, -0.65, 0.31), (0.30, -0.65, 0.31), (0.30, -0.65, 0.52), (-0.30, -0.65, 0.52)])
            for x in [CGFloat(-1), CGFloat(1)] {
                face(0xC2D3F9, [(x * 0.48, -0.46, 0.44), (x * 0.30, -0.65, 0.43),
                                 (x * 0.15, -0.65, 0.26), (x * 0.28, -0.65, 0.20), (x * 0.48, -0.46, 0.32)])
                rim(0x8A9DEF, 0.81, 0.71, [(x * 0.47, -0.46, 0.39), (x * 0.24, -0.65, 0.23),
                                           (x * 0.47, -0.79, 0.20)])
            }
            slab(0.93, near: -0.99, far: 0.43, bottom: 0.44, top: 0.56, bevel: 0.24,
                 tones: (0x3B5160, 0x7694A2, 0x1E3040, 0x8FAAB3))
            slab(0.78, near: -0.85, far: 0.21, bottom: 0.56, top: 0.60, bevel: 0.16,
                 tones: (0x203445, 0x4F6A79, 0x0F1E2B, 0x273E4C))
            // The palm rests continue under the two bevels. Raised keys have
            // an unlit front step, so the deck reads even at 35pt across.
            for x in [CGFloat(-1), CGFloat(1)] {
                face(0xBCD8EF, [(x * 0.55, -0.83, 0.58), (x * 0.69, -0.89, 0.58),
                                 (x * 0.89, -0.65, 0.58), (x * 0.81, -0.14, 0.61), (x * 0.67, -0.20, 0.61)])
                rim(0x9BAEFA, 0.86, 0.78, [(x * 0.56, -0.83, 0.58), (x * 0.69, -0.89, 0.58),
                                           (x * 0.87, -0.65, 0.58), (x * 0.81, -0.14, 0.61)])
            }
            for x in [CGFloat(-0.33), CGFloat(0), CGFloat(0.33)] {
                face(0x73EBD9, [(x - 0.12, -0.74, 0.56), (x + 0.12, -0.74, 0.56),
                                 (x + 0.12, -0.74, 0.60), (x - 0.12, -0.74, 0.60)])
                face(0x7FE7D4, [(x - 0.12, -0.74, 0.60), (x + 0.12, -0.74, 0.60),
                                 (x + 0.09, -0.48, 0.61), (x - 0.09, -0.48, 0.61)])
            }
            // Raked glass recessed into a folded case. Its bevel returns under
            // the visor rather than tracing a flat rectangle around the signal.
            face(0x122637, [(-0.73, -0.25, 0.59), (0.73, -0.25, 0.59), (0.97, -0.04, 0.67), (0.97, 0.68, 0.94),
                             (0.78, 0.95, 1), (-0.78, 0.95, 1), (-0.97, 0.68, 0.94), (-0.97, -0.04, 0.67)])
            for x in [CGFloat(-1), CGFloat(1)] {
                face(0x61789A, [(x * 0.66, -0.25, 0.59), (x * 0.97, -0.04, 0.67),
                                 (x * 0.97, 0.68, 0.94), (x * 0.82, 0.56, 0.94), (x * 0.81, 0.03, 0.69)])
                face(0xD6E6FA, [(x * 0.60, -0.25, 0.59), (x * 0.81, 0.03, 0.69),
                                 (x * 0.82, 0.56, 0.94), (x * 0.74, 0.56, 0.94), (x * 0.69, 0.02, 0.69)])
                rim(0x7F95F3, 0.88, 0.72, [(x * 0.94, 0.52, 0.94), (x * 0.94, -0.04, 0.68),
                                           (x * 0.81, 0.03, 0.69), (x * 0.82, 0.56, 0.94)])
                rim(0x8A96FF, 0.81, 0.65, [(x * 0.94, -0.04, 0.68), (x * 0.73, -0.25, 0.59),
                                           (x * 0.61, -0.25, 0.59)])
            }
            rim(0xB6C6FF, 0.91, 0.91, [(-0.74, 0.56, 0.94), (-0.69, 0.02, 0.69), (-0.57, -0.21, 0.60),
                                       (0.57, -0.21, 0.60), (0.69, 0.02, 0.69), (0.74, 0.56, 0.94)])
            face(0x095050, [(-0.52, -0.08, 0.65), (0.52, -0.08, 0.65), (0.61, 0.04, 0.69),
                             (0.65, 0.50, 0.91), (-0.65, 0.50, 0.91), (-0.61, 0.04, 0.69)])
            face(0x187272, [(-0.52, -0.08, 0.65), (-0.30, -0.08, 0.65), (0.25, 0.50, 0.91),
                             (-0.65, 0.50, 0.91), (-0.61, 0.04, 0.69)])
            face(0x73EBD9, [(-0.52, -0.08, 0.65), (0.52, -0.08, 0.65), (0.55, -0.04, 0.67), (-0.55, -0.04, 0.67)])
            face(0xBFFFF2, [(-0.51, 0.19, 0.77), (-0.23, 0.19, 0.77), (-0.08, 0.42, 0.87), (0.10, 0.15, 0.75),
                             (0.20, 0.24, 0.79), (0.51, 0.24, 0.79), (0.51, 0.16, 0.75), (0.24, 0.16, 0.75),
                             (0.09, 0.02, 0.69), (-0.08, 0.27, 0.80), (-0.18, 0.11, 0.73), (-0.51, 0.11, 0.73)])
            rim(0xC4DBFF, 0.80, 0.84, [(-0.49, 0.15, 0.75), (-0.21, 0.15, 0.75), (-0.08, 0.35, 0.83),
                                       (0.09, 0.09, 0.72), (0.22, 0.20, 0.77), (0.49, 0.20, 0.77)])
            rim(0xFFD36B, 0.85, 0.94, [(-0.50, -0.05, 0.66), (-0.21, -0.05, 0.66)])
            slab(0.97, near: 0.36, far: 0.99, bottom: 0.93, top: 1, bevel: 0.18,
                 tones: (0x435F70, 0x87ABB9, 0x20384C, 0xA9C6CC))
            face(0x132A41, [(-0.55, 0.55, 1), (0.55, 0.55, 1), (0.68, 0.80, 1), (-0.68, 0.80, 1)])
            rim(0x788AE0, 0.70, 0.60, [(-0.66, 0.80, 1), (-0.55, 0.55, 1), (0.55, 0.55, 1), (0.66, 0.80, 1)])
        }

        /// These are two separate ground contacts, not a wide wall. Only the
        /// roof connects the posts, leaving projected ground and hero visible.
        func gateway(halfSpan: CGFloat, radius: CGFloat, organic: Bool) {
            let span = halfSpan / (floor.width * 0.5)
            let r = radius / (floor.width * 0.5)
            func foot(_ x: CGFloat, _ tint: UInt32, _ edge: UInt32) {
                face(tint, [(x - r * 0.47, -0.86, 0), (x + r * 0.47, -0.86, 0),
                            (x + r * 0.93, -0.28, 0), (x + r * 0.96, 0.42, 0.13),
                            (x - r * 0.96, 0.42, 0.13), (x - r * 0.93, -0.28, 0)])
                face(edge, [(x - r * 0.93, -0.28, 0.13), (x - r * 0.47, -0.86, 0.13),
                            (x + r * 0.47, -0.86, 0.13), (x + r * 0.93, -0.28, 0.13),
                            (x + r * 0.62, 0.74, 0.13), (x - r * 0.62, 0.74, 0.13)])
            }

            if organic {
                for x in [-span, span] {
                    foot(x, 0x422C41, 0x684354)
                    face(0x714354, [(x - r * 0.64, -0.62, 0.11), (x + r * 0.63, -0.62, 0.11),
                                    (x + r * 0.68, -0.38, 0.42), (x + r * 0.39, -0.34, 0.73),
                                    (x - r * 0.66, 0.33, 0.62), (x - r * 0.86, 0.52, 0.38)])
                    face(0xAEA0A1, [(x - r * 0.83, 0.42, 0.24), (x - r * 0.47, -0.63, 0.15),
                                    (x - r * 0.14, -0.70, 0.40), (x - r * 0.33, -0.48, 0.64),
                                    (x - r * 0.65, 0.42, 0.62)])
                }
                // Load-bearing arch. Near/far bands and a darker underside
                // read as a shell rather than a face painted across the aperture.
                face(0x66566A, [(-0.96, 0.46, 0.69), (-0.78, 0.77, 0.82), (-0.47, 0.81, 0.96),
                                (-0.17, 0.84, 0.99), (0.17, 0.84, 0.99), (0.47, 0.81, 0.96),
                                (0.78, 0.77, 0.82), (0.96, 0.46, 0.69), (0.84, 0.52, 0.57),
                                (0.53, 0.50, 0.75), (0.25, 0.46, 0.84), (-0.25, 0.46, 0.84),
                                (-0.53, 0.50, 0.75), (-0.84, 0.52, 0.57)])
                face(0x482F46, [(-0.99, -0.22, 0.66), (-0.79, -0.58, 0.79), (-0.46, -0.54, 0.93),
                                (-0.16, -0.53, 1), (0.16, -0.53, 1), (0.46, -0.54, 0.93),
                                (0.79, -0.58, 0.79), (0.99, -0.22, 0.66), (0.86, -0.45, 0.54),
                                (0.53, -0.46, 0.72), (0.25, -0.44, 0.82), (-0.25, -0.44, 0.82),
                                (-0.53, -0.46, 0.72), (-0.86, -0.45, 0.54)])
                face(0x9E7F89, [(-0.81, -0.57, 0.77), (-0.47, -0.54, 0.93), (-0.16, -0.53, 1),
                                (0.16, -0.53, 1), (0.46, -0.54, 0.93), (0.79, -0.58, 0.79),
                                (0.78, 0.77, 0.82), (0.47, 0.81, 0.96), (0.17, 0.84, 0.99),
                                (-0.17, 0.84, 0.99), (-0.47, 0.81, 0.96), (-0.78, 0.77, 0.82)])
                face(0x806573, [(-0.79, -0.58, 0.79), (-0.73, -0.58, 0.81), (-0.72, 0.78, 0.85),
                                (-0.78, 0.77, 0.82)])
                face(0xB2989C, [(-0.48, -0.52, 0.92), (-0.44, -0.54, 0.93), (-0.44, 0.78, 0.961),
                                (-0.48, 0.80, 0.954)])
                face(0x806573, [(0.48, -0.52, 0.92), (0.44, -0.54, 0.93), (0.44, 0.78, 0.961),
                                (0.48, 0.80, 0.954)])
                face(0xD6B8A9, [(-0.77, -0.62, 0.65), (-0.56, -0.64, 0.82), (-0.46, -0.52, 0.83),
                                (-0.59, -0.58, 0.67), (-0.74, -0.62, 0.59)])
                face(0xB99896, [(0.77, -0.62, 0.65), (0.56, -0.64, 0.82), (0.46, -0.52, 0.83),
                                (0.59, -0.58, 0.67), (0.74, -0.62, 0.59)])
                face(0x573B50, [(-0.22, -0.55, 0.89), (-0.13, -0.54, 0.97), (0.13, -0.54, 0.97),
                                (0.22, -0.55, 0.89), (0, -0.73, 0.79)])
                face(0xC8BC9C, [(-0.09, -0.67, 0.89), (0, -0.71, 0.93), (0.09, -0.67, 0.89),
                                (0, -0.71, 0.84)])
            } else {
                for x in [-span, span] {
                    foot(x, 0x272D4A, 0x5E6585)
                    face(0x293853, [(x - r * 0.64, -0.60, 0.12), (x + r * 0.66, -0.60, 0.12),
                                    (x + r * 0.66, -0.60, 0.89), (x - r * 0.64, -0.60, 0.89)])
                    face(0x777D9D, [(x - r * 0.91, 0.34, 0.12), (x - r * 0.64, -0.60, 0.12),
                                    (x - r * 0.64, -0.60, 0.89), (x - r * 0.91, 0.34, 0.89)])
                }
                slab(0.99, near: -0.77, far: 0.76, bottom: 0.67, top: 0.95, bevel: 0.19,
                     tones: (0x4C5273, 0x818AAA, 0x272F50, 0x838CAB))
                slab(0.96, near: -0.69, far: 0.70, bottom: 0.94, top: 1, bevel: 0.16,
                     tones: (0x7183A3, 0x9CA9C4, 0x414D73, 0x818C9F))
                face(0x161C36, [(-0.73, -0.78, 0.72), (0.73, -0.78, 0.72),
                                (0.73, -0.78, 0.89), (-0.73, -0.78, 0.89)])
                face(0x563A71, [(-0.68, -0.79, 0.74), (-0.58, -0.79, 0.87),
                                (0.67, -0.79, 0.87), (0.63, -0.79, 0.74)])
                face(0xF5C4F3, [(-0.46, -0.80, 0.78), (-0.40, -0.80, 0.83),
                                (-0.07, -0.80, 0.83), (-0.13, -0.80, 0.78)])
                face(0xC79BE8, [(0.03, -0.80, 0.78), (0.09, -0.80, 0.83),
                                (0.48, -0.80, 0.83), (0.42, -0.80, 0.78)])
            }
        }
    }

    /// Two identical Hive holders share one compact, opaque bake. This shell
    /// stays distinct from eggs and hazards: no pulse, no light on the floor.
    private func paintHiveCocoon(in context: CGContext, radius: CGFloat, height: CGFloat) {
        let depth = radius * groundScale
        func ring(_ span: CGFloat, _ lift: CGFloat) -> [CGPoint] {
            (0..<10).map { i in
                let t = CGFloat(i) * .pi / 5
                return CGPoint(x: cos(t) * radius * span, y: sin(t) * depth * span + height * lift)
            }
        }
        let base = ring(0.984, 0), heel = ring(0.984, 0.13)
        let belly = ring(0.905, 0.43), shoulder = ring(0.650, 0.78)
        let apex = ring(0.235, 0.99)
        func face(_ points: [CGPoint], _ color: UInt32) {
            context.beginPath()
            context.addLines(between: points)
            context.closePath()
            context.setFillColor(UIColor.iskra(color).cgColor)
            context.fillPath()
        }
        func trace(_ points: [CGPoint], _ color: UInt32, _ width: CGFloat, _ alpha: CGFloat) {
            let ink = UIColor.iskra(color)
            for (w, a) in [(width + 1.04, alpha * 0.14), (width, alpha)] {
                context.beginPath()
                context.addLines(between: points)
                context.setStrokeColor(ink.withAlphaComponent(a).cgColor)
                context.setLineWidth(w)
                context.strokePath()
            }
        }
        func blend(_ a: CGPoint, _ b: CGPoint, _ amount: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * amount, y: a.y + (b.y - a.y) * amount)
        }
        // Underpaint removes transparent gaps on fractional pixel boundaries.
        face([base[5], base[6], base[7], base[8], base[9], base[0], heel[0],
              belly[0], shoulder[0], apex[0], apex[1], apex[2], apex[3], apex[4], apex[5],
              shoulder[5], belly[5], heel[5]], 0x170F1D)
        let tiers = [base, heel, belly, shoulder, apex]
        let inks: [[UInt32]] = [
            [0x23182D, 0x291B33, 0x201427, 0x1B1122, 0x160D1B],
            [0x322239, 0x39263F, 0x2E1C35, 0x251729, 0x1B1020],
            [0x402D46, 0x49314D, 0x3B2442, 0x301C39, 0x23152C],
            [0x503455, 0x59385B, 0x462B4C, 0x392143, 0x281830],
        ]
        for n in 0..<inks.count {
            for i in 5..<10 {
                let j = (i + 1) % 10
                face([tiers[n][i], tiers[n][j], tiers[n + 1][j], tiers[n + 1][i]], inks[n][i - 5])
            }
        }
        face(apex, 0x573B59)
        trace([apex[4], apex[3], apex[2], apex[1]], 0xAF718C, 0.92, 0.58)
        trace([base[5], belly[5], shoulder[5], apex[5], apex[4]], 0xDC80A0, 0.94, 0.84)
        trace([apex[0], shoulder[0], belly[0], base[0]], 0xB65A84, 0.88, 0.74)

        // Two recessed meridians, drawn in their own facets rather than sticks
        // or repeated outlines over the silhouette.
        for i in [6, 8] {
            let j = i + 1
            let a = blend(heel[i], heel[j], 0.55), b = blend(heel[i], heel[j], 0.79)
            let c = blend(belly[i], belly[j], 0.55), d = blend(belly[i], belly[j], 0.79)
            let e = blend(shoulder[i], shoulder[j], 0.55), f = blend(shoulder[i], shoulder[j], 0.79)
            face([a, b, d, c], 0x160D1F)
            face([c, d, f, e], 0x211229)
            trace([blend(a,b,0.12), blend(c,d,0.12), blend(e,f,0.12)], 0xB56C8A, 0.70, 0.58)
        }

        // Front face is the central meridian of the dome. Seat the status slit
        // into dark glass so every edge follows the same plane.
        func visor(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            blend(blend(belly[7], belly[8], u), blend(shoulder[7], shoulder[8], u), v)
        }
        face([visor(0.16,0.20), visor(0.72,0.20), visor(0.81,0.34), visor(0.81,0.56),
              visor(0.69,0.67), visor(0.25,0.67), visor(0.16,0.53)], 0x140F1B)
        trace([visor(0.24,0.59), visor(0.69,0.62), visor(0.75,0.54)], 0x956885, 0.78, 0.58)
        trace([visor(0.28,0.41), visor(0.60,0.41), visor(0.69,0.48)], 0xBCD48A, 1.34, 0.93)
        trace([base[7], base[8]], 0x7B526D, 0.77, 0.61)
    }

    private func fixtureArt(key sourceKey: String, frame: Frame?, shape: BattleObstacleShape, kind: BattleObstacleKind?,
                            accent: UIColor) -> (node: SKNode, bounds: CGRect) {
        // Only opt-in fixtures replace authored art. A missing atlas must
        // still leave a visible solid without changing any floor collision.
        if !Self.isProjectedFixture(kind), let frame {
            let sprite = SKSpriteNode()
            configure(sprite, key: sourceKey, frame: frame)
            if !sprite.isHidden { return (sprite, frame.bounds(at: .zero)) }
        }
        let bounds = volumeBounds(shape, kind: kind)
        let key: String
        if case .circle(let radius) = shape, kind == .pod { key = "hive-cocoon-\(radius)" }
        else { key = sourceKey }
        let textureKey = "fixture-volume-" + key
        let model = SKSpriteNode()
        if let texture = solidTextures[textureKey] {
            model.texture = texture
        } else {
            // Bake one nondynamic projected solid per obstacle, not a node
            // tree of faces per frame. Gameplay still uses Core's footprint.
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { output in
                let ctx = output.cgContext
                ctx.translateBy(x: -bounds.minX, y: bounds.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.setLineJoin(.round)
                ctx.setLineCap(.round)
                let floor = obstacleBounds(shape, margin: 0)
                let height = volumeHeight(shape, kind: kind)
                if case .circle(let radius) = shape, kind == .pod {
                    paintHiveCocoon(in: ctx, radius: CGFloat(radius), height: height)
                    return
                }
                if case .rectangle = shape, kind == .crate || kind == .console {
                    let fixture = OrbitalFixture(context: ctx, floor: floor, height: height, blueprint: true)
                    if kind == .crate { fixture.cargo() } else { fixture.command() }
                    return
                }
                if case .posts(let radius, let halfSpan) = shape, kind == .arch || kind == .billboard {
                    OrbitalFixture(context: ctx, floor: floor, height: height, blueprint: false)
                        .gateway(halfSpan: CGFloat(halfSpan), radius: CGFloat(radius), organic: kind == .arch)
                    return
                }
                func octagon(x: CGFloat, rx: CGFloat, ry: CGFloat) -> [CGPoint] {
                    (0..<8).map { index in
                        let angle = (CGFloat(index) + 0.5) * .pi / 4
                        return CGPoint(x: x + cos(angle) * rx, y: sin(angle) * ry)
                    }
                }
                let rings: [[CGPoint]]
                switch shape {
                case .rectangle:
                    let x = floor.width * 0.49, y = floor.height * 0.49
                    let cut = min(x, y) * 0.26
                    rings = [[CGPoint(x: -x + cut, y: -y), CGPoint(x: x - cut, y: -y),
                              CGPoint(x: x, y: -y + cut), CGPoint(x: x, y: y - cut),
                              CGPoint(x: x - cut, y: y), CGPoint(x: -x + cut, y: y),
                              CGPoint(x: -x, y: y - cut), CGPoint(x: -x, y: -y + cut)]]
                case .circle(let r):
                    rings = [octagon(x: 0, rx: CGFloat(r), ry: CGFloat(r) * groundScale)]
                case .posts(let r, let span):
                    rings = [-span, span].map { octagon(x: CGFloat($0), rx: CGFloat(r), ry: CGFloat(r) * groundScale) }
                }
                func paint(_ points: [CGPoint], fill: UIColor, edge: CGFloat) {
                    ctx.beginPath()
                    ctx.addLines(between: points)
                    ctx.closePath()
                    ctx.setFillColor(fill.cgColor)
                    ctx.setStrokeColor(accent.withAlphaComponent(edge).cgColor)
                    ctx.setLineWidth(0.9)
                    ctx.drawPath(using: .fillStroke)
                }
                let taper: CGFloat = switch kind {
                case .crate: 0.96
                case .console, .kiosk: 0.69
                default: 0.91
                }
                for base in rings {
                    let x = base.reduce(0) { $0 + $1.x } / CGFloat(base.count)
                    if kind == .spire {
                        // Hive: dark plum glass and a quiet carmine contour.
                        // Acid-pink warning rings are separate, ground-layer
                        // telegraphs; this relief never paints a ground glow.
                        func glassEdge(_ points: [CGPoint], tint: UInt32, width: CGFloat, opacity: CGFloat) {
                            let color = UIColor.iskra(tint)
                            for (w, alpha) in [(width + 0.94, opacity * 0.16), (width, opacity)] {
                                ctx.beginPath()
                                ctx.addLines(between: points)
                                ctx.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
                                ctx.setLineWidth(w)
                                ctx.strokePath()
                            }
                        }
                        let radius = floor.width * 0.5
                        let depth = floor.height * 0.5
                        let towers: [(offset: CGFloat, width: CGFloat, peak: CGFloat, rear: CGFloat)] =
                            [(-0.57, 0.34, 0.67, 0.14), (0.57, 0.34, 0.58, 0.10), (0, 0.46, 1, -0.07)]
                        for tower in towers {
                            let centerX = x + radius * tower.offset
                            let centerY = depth * tower.rear
                            let base = octagon(x: centerX, rx: radius * tower.width, ry: depth * tower.width)
                                .map { CGPoint(x: $0.x, y: $0.y + centerY) }
                            let shoulder = base.map { CGPoint(x: centerX + ($0.x - centerX) * 0.85,
                                                              y: centerY + ($0.y - centerY) * 0.85 + height * tower.peak * 0.70) }
                            let tip = CGPoint(x: centerX - radius * 0.035, y: centerY + height * tower.peak)
                            func blend(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
                                CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                            }
                            let visible = base.indices.filter {
                                base[($0 + 1) % base.count].x > base[$0].x + 0.01
                            }
                            for i in visible {
                                let j = (i + 1) % base.count
                                let lit = (base[j].y - base[i].y) > 0.01
                                paint([base[i], base[j], shoulder[j], shoulder[i]],
                                      fill: .iskra(lit ? 0x261525 : 0x160D1F), edge: 0)
                                if abs(base[i].x + base[j].x - 2 * centerX) < 1 {
                                    let l = blend(base[i], base[j], 0.42), r = blend(base[i], base[j], 0.58)
                                    let u = blend(shoulder[i], shoulder[j], 0.42), v = blend(shoulder[i], shoulder[j], 0.58)
                                    paint([blend(l, u, 0.15), blend(r, v, 0.15), blend(r, v, 0.82), blend(l, u, 0.82)],
                                          fill: .iskra(0x232433), edge: 0)
                                    let start = blend(blend(l, u, 0.20), blend(r, v, 0.20), 0.5)
                                    let end = blend(blend(l, u, 0.74), blend(r, v, 0.74), 0.5)
                                    glassEdge([start, end], tint: 0xC6FF3D, width: 0.88, opacity: 0.81)
                                }
                            }
                            for i in visible {
                                let j = (i + 1) % shoulder.count
                                paint([shoulder[i], shoulder[j], tip],
                                      fill: .iskra(shoulder[j].y > shoulder[i].y + 0.01 ? 0x341828 : 0x1C1021),
                                      edge: 0)
                            }
                            // The extremes of the projected visible run, not
                            // the sliver seams between its triangles. The
                            // near peak will still occlude both rear peaks.
                            if let first = visible.first, let last = visible.last {
                                let right = (last + 1) % base.count
                                glassEdge([base[first], shoulder[first], tip],
                                          tint: 0xD96B86, width: 0.90, opacity: 0.89)
                                glassEdge([tip, shoulder[right], base[right]],
                                          tint: 0xAB4F77, width: 0.78, opacity: 0.77)
                                glassEdge(visible.map { shoulder[$0] } + [shoulder[right]],
                                          tint: 0xA65274, width: 0.72, opacity: 0.56)
                            }
                        }
                        continue
                    }
                    if kind == .tower {
                        // Distinct from the short neon kiosks: a deep,
                        // beveled relay with one window and a raised aerial.
                        // All elevations originate at the unchanged footprint.
                        let hull = NeonTowerHull(floor: floor, height: height)
                        let (base, plinth, column, collar, crown) = (hull.base, hull.plinth, hull.column, hull.collar, hull.crown)
                        func fascia(_ lower: [CGPoint], _ upper: [CGPoint], face: UInt32, bevel: UInt32) {
                            for i in lower.indices {
                                let j = (i + 1) % lower.count
                                guard lower[j].x > lower[i].x + 0.01 else { continue }
                                let centerFace = abs(lower[i].y - lower[j].y) < 0.01
                                paint([lower[i], lower[j], upper[j], upper[i]],
                                      fill: .iskra(centerFace ? face : bevel), edge: centerFace ? 0.40 : 0.55)
                            }
                        }
                        fascia(base, plinth, face: 0x241F3C, bevel: 0x342B53)
                        fascia(plinth, column, face: 0x18152F, bevel: 0x2C2548)
                        fascia(column, collar, face: 0x221E40, bevel: 0x3E325C)
                        fascia(collar, crown, face: 0x332950, bevel: 0x4C3D68)
                        paint(crown, fill: .iskra(0x443963), edge: 0.75)
                        // Place the emissive window on the front plane (not
                        // at the floor or in front of the upper silhouette).
                        let front = column[0].y - height * 0.12
                        let half = floor.width * 0.5
                        func insetPanel(_ left: CGFloat, _ right: CGFloat, _ low: CGFloat, _ high: CGFloat,
                                        fill: UInt32, edge: CGFloat) {
                            let a = x + left * half, b = x + right * half
                            let c = front + low * height + 1, d = front + high * height + 1
                            paint([CGPoint(x: a, y: c), CGPoint(x: b, y: c),
                                   CGPoint(x: b, y: d), CGPoint(x: a, y: d)], fill: .iskra(fill), edge: edge)
                        }
                        insetPanel(-0.49, 0.30, 0.52, 0.79, fill: 0x130E2A, edge: 0.72)
                        insetPanel(-0.38, 0.19, 0.64, 0.72, fill: 0xC580EC, edge: 0)
                        insetPanel(-0.38, -0.07, 0.57, 0.61, fill: 0x72549E, edge: 0)
                        insetPanel(-0.55, -0.35, 0.23, 0.42, fill: 0x2D264D, edge: 0.40)
                        insetPanel(0.37, 0.55, 0.23, 0.42, fill: 0x2D264D, edge: 0.40)
                        let aerial = hull.aerial
                        let tip = hull.tip
                        ctx.beginPath()
                        ctx.addLines(between: [aerial, tip])
                        ctx.setStrokeColor(UIColor.iskra(0xAA8BEE).cgColor)
                        ctx.setLineWidth(1.6)
                        ctx.strokePath()
                        ctx.setFillColor(UIColor.iskra(0xF5CCFF).cgColor)
                        ctx.fillEllipse(in: CGRect(x: tip.x - 1.4, y: tip.y - 1.4, width: 2.8, height: 2.8))
                        continue
                    }
                    let pitched = kind == .console || kind == .kiosk
                    let pitch: CGFloat = pitched ? min(5, height * 0.18) : 0
                    let roof = base.map { point in
                        let progress = min(1, max(0, (point.y - floor.minY) / max(floor.height, 1)))
                        return CGPoint(x: x + (point.x - x) * taper,
                                       y: point.y * taper + height - pitch * (1 - progress))
                    }
                    for i in base.indices {
                        let j = (i + 1) % base.count
                        guard base[j].x > base[i].x + 0.01 else { continue }
                        let lit = (base[j].y - base[i].y) > 0.01
                        paint([base[i], base[j], roof[j], roof[i]],
                              fill: .iskra(lit ? 0x283A44 : 0x14232F), edge: lit ? 0.52 : 0.33)
                    }
                    paint(roof, fill: .iskra(0x395461), edge: 0.78)
                    func roofPoint(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                        let halfWidth = ((roof.map(\.x).max() ?? x) - x)
                        let roofCenter = height - pitch * 0.5
                        let halfDepth = ((roof.map(\.y).max() ?? roofCenter) - roofCenter)
                        return CGPoint(x: x + u * halfWidth, y: roofCenter + v * halfDepth)
                    }
                    func roofPanel(_ left: CGFloat, _ bottom: CGFloat, _ right: CGFloat, _ top: CGFloat,
                                   inset: CGFloat, fill: UIColor, edge: CGFloat) {
                        paint([roofPoint(left + inset, bottom), roofPoint(right - inset, bottom),
                               roofPoint(right, bottom + inset), roofPoint(right, top - inset),
                               roofPoint(right - inset, top), roofPoint(left + inset, top),
                               roofPoint(left, top - inset), roofPoint(left, bottom + inset)],
                              fill: fill, edge: edge)
                    }
                    switch kind {
                    case .crate:
                        // Cargo has two structural braces, not a row of console lights.
                        roofPanel(-0.74, -0.65, 0.74, 0.65, inset: 0.15,
                                  fill: .iskra(0x233440), edge: 0.47)
                        for side in [CGFloat(-1), CGFloat(1)] {
                            roofPanel(side * 0.51 - 0.09, -0.76, side * 0.51 + 0.09, 0.76, inset: 0.04,
                                      fill: .iskra(0x926031), edge: 0.75)
                        }
                    case .kiosk:
                        // Street signage, not another orbital instrument:
                        // two bold rails in the district's violet palette.
                        roofPanel(-0.74, -0.62, 0.74, 0.69, inset: 0.16,
                                  fill: .iskra(0x191B3D), edge: 0.67)
                        roofPanel(-0.46, 0.04, 0.48, 0.38, inset: 0.08,
                                  fill: .iskra(0xE973D1), edge: 0)
                        roofPanel(-0.46, -0.38, 0.12, -0.16, inset: 0.05,
                                  fill: accent.withAlphaComponent(0.49), edge: 0)
                    case .console:
                        // Recessed display and a separate control row face the pilot.
                        roofPanel(-0.61, -0.10, 0.61, 0.74, inset: 0.13,
                                  fill: .iskra(0x112A37), edge: 0.89)
                        ctx.beginPath()
                        ctx.addLines(between: [roofPoint(-0.41, 0.16), roofPoint(-0.15, 0.16),
                                               roofPoint(-0.03, 0.45), roofPoint(0.10, 0.19), roofPoint(0.40, 0.19)])
                        ctx.setStrokeColor(accent.withAlphaComponent(0.90).cgColor)
                        ctx.setLineWidth(0.85)
                        ctx.strokePath()
                        for n in -1...1 {
                            let u = CGFloat(n) * 0.21
                            roofPanel(u - 0.055, -0.65, u + 0.055, -0.46, inset: 0.024,
                                      fill: accent.withAlphaComponent(n == 0 ? 0.90 : 0.38), edge: 0)
                        }
                    default:
                        paint(roof.map { CGPoint(x: x + ($0.x - x) * 0.66, y: height + ($0.y - height) * 0.53) },
                              fill: .iskra(0x172A37), edge: 0.52)
                    }
                }
            }
            let texture = SKTexture(image: image)
            texture.filteringMode = .linear
            if solidTextures.count >= 72, let stale = solidTextures.keys.first { solidTextures.removeValue(forKey: stale) }
            solidTextures[textureKey] = texture
            model.texture = texture
        }
        model.size = bounds.size
        model.anchorPoint = CGPoint(x: -bounds.minX / bounds.width, y: -bounds.minY / bounds.height)
        model.name = "world-solid-" + (kind?.rawValue ?? "route-fixture")
        // The projected shell fits inside the original opacity envelope.
        // Leave the fade threshold identical for a robot behind a Hive pod.
        if kind == .pod, let legacy = Frame(Self.hiveFrames[sourceKey]) { return (model, legacy.bounds(at: .zero)) }
        return (model, bounds)
    }

    private func obstacleBounds(_ shape: BattleObstacleShape, margin: CGFloat) -> CGRect {
        switch shape {
        case .circle(let radius):
            return ellipseBounds(radius: CGFloat(radius) + margin)
        case .rectangle(let halfWidth, let halfDepth):
            let width = CGFloat(halfWidth) + margin
            let depth = (CGFloat(halfDepth) + margin) * groundScale
            return CGRect(x: -width, y: -depth, width: 2 * width, height: 2 * depth)
        case .posts(let radius, let halfSpan):
            let width = CGFloat(radius + halfSpan) + margin
            let depth = (CGFloat(radius) + margin) * groundScale
            return CGRect(x: -width, y: -depth, width: 2 * width, height: 2 * depth)
        }
    }

    private func configure(_ model: SKSpriteNode, key: String, frame: Frame?) {
        guard let frame else {
            model.isHidden = true
            return
        }
        if let texture = textures[key] {
            model.texture = texture
        } else if !missingTextures.contains(key) {
            if let image = UIImage(named: key) {
                let texture = SKTexture(image: image)
                texture.filteringMode = .linear
                textures[key] = texture
                model.texture = texture
            } else {
                missingTextures.insert(key)
            }
        }
        model.size = frame.size
        model.anchorPoint = frame.anchor
        model.isHidden = model.texture == nil
    }

    private func ellipseBounds(radius: CGFloat) -> CGRect {
        CGRect(x: -radius, y: -radius * groundScale, width: 2 * radius, height: 2 * radius * groundScale)
    }

    private func ellipse(radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: ellipseBounds(radius: radius), transform: nil)
    }

    private func project(_ position: Vector2) -> CGPoint {
        CGPoint(x: position.x, y: CGFloat(position.y) * groundScale)
    }

    private static func readData<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let bytes = NSDataAsset(name: name)?.data else { return nil }
        return try? JSONDecoder().decode(type, from: bytes)
    }
}
