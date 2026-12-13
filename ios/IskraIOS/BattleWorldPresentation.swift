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

    private struct ObstacleNodes {
        let floor: SKNode
        let model: SKSpriteNode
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
        let cache = SKSpriteNode()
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

        init(sector: MapID) {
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
            let edge = UIColor.iskraHex(sector.data.accentHex) ?? .iskra(0xBCCCD8)
            addPlate([(-half + 4, -6), (half - 4, -6), (half, -2), (half - 4, 5),
                      (-half + 4, 5), (-half, -2)], fill: .iskra(0x17232C), edge: edge.withAlphaComponent(0.55), layer: 0)
            addPlate([(-neck, 0), (neck, 0), (neck, foot), (half, shoulder),
                      (neck, top), (-neck, top), (-half, shoulder), (-neck, foot)],
                     fill: .iskra(style.body), edge: edge.withAlphaComponent(0.72), layer: 0.01)
            addPlate([(neck, 0), (neck - 4, foot), (half - 6, shoulder), (neck - 4, top),
                      (neck, top), (half, shoulder), (neck, foot)],
                     fill: .iskra(0x15222B).withAlphaComponent(0.75), edge: .clear, layer: 0.02)
            lens.zPosition = 0.03
            lens.lineWidth = 1.65
            addChild(lens)
            setConnected(false)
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

    @MainActor private final class CampaignRouteNodes {
        let sector: MapID
        let root = SKNode()
        let ground = SKNode()
        let beacon: BeaconMast
        let cache = SKSpriteNode()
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
            beacon = BeaconMast(sector: sector)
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

    @MainActor private final class RelayNodes {
        let floor = SKNode()
        let rim = SKShapeNode()
        let ticks = SKShapeNode()
        let progress = SKShapeNode()
        let tip = SKShapeNode(circleOfRadius: 3.3)
        let mast = SKSpriteNode()
        let plate = SKSpriteNode()
        let signal = SKShapeNode()
        let strike = SKShapeNode()
        let beam = SKShapeNode()
        let locator = SKNode()
        let locatorPlate = SKShapeNode(rectOf: CGSize(width: 122, height: 28), cornerRadius: 6)
        let locatorIcon = SKSpriteNode()
        let locatorText = SKLabelNode(fontNamed: "Menlo-Bold")
        let locatorArrow = SKShapeNode()
        var imageName: String?
        var iconName: String?

        init() {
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
    private var operationNodes: [OperationMarkerKind: OperationNodes] = [:]
    private var relayNodes: RelayNodes?
    private var supplementalNodes: SupplementalNodes?
    private var campaignRouteNodes: CampaignRouteNodes?
    private var textures: [String: SKTexture] = [:]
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
                depth: (CGPoint) -> CGFloat) {
        let visible = viewport.insetBy(dx: -16, dy: -16)
        let hero = project(snapshot.playerPosition)
        renderCampaignRoute(snapshot.campaignRoute, hero: hero, viewport: viewport, gameplayTime: snapshot.hud.elapsed,
                            visualTime: snapshot.visualTime, reduceMotion: reduceMotion, labelScale: cameraScale,
                            labelDepth: depth(hero) - 0.01, depth: depth)
        if let arena = snapshot.supplementalArena {
            renderSupplemental(arena, world: snapshot.supplementalExpeditionWorld, hero: hero, viewport: visible, playerRadius: snapshot.playerRadius,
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
            nodes.outline.position = center
            renderRadialHazardOutline(nodes, state: hazard, cameraScale: cameraScale)
            if !nodes.outline.isHidden { warnings.add(.circle(center: hazard.position, radius: radius)) }
        }
        for id in hazardNodes.keys where !visibleHazards.contains(id) { removeHazard(id) }

        var visibleObstacles: Set<Int> = []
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
            let frame = Frame(frames[key])
            let markedArea = footprint.offsetBy(dx: center.x, dy: center.y)
            let raisedArea = frame?.bounds(at: center) ?? .null
            guard visible.intersects(markedArea.union(raisedArea)) else { continue }
            visibleObstacles.insert(obstacle.id)
            let nodes = obstacleNodes[obstacle.id] ?? makeObstacle(obstacle, footprint: footprint, key: key, frame: frame)
            obstacleNodes[obstacle.id] = nodes
            nodes.floor.position = center
            nodes.model.position = center
            let frontY = center.y + footprint.minY + 7 * groundScale
            nodes.model.zPosition = depth(CGPoint(x: center.x, y: frontY))
            let heroBody = CGPoint(x: hero.x, y: hero.y + 23)
            // Frosted barriers remain readable when the pilot passes behind them.
            let obscuresPilot = hero.y > frontY && raisedArea.insetBy(dx: -9, dy: -8).contains(heroBody)
            nodes.model.alpha = obscuresPilot ? 0.44 : 1
        }
        for id in obstacleNodes.keys where !visibleObstacles.contains(id) {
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
        let cacheArea = Frame(Self.supplementalFrames["supplemental-route-cache"])?.bounds(at: nodes.cache.position) ?? .null
        nodes.beacon.isHidden = !viewport.intersects(beaconArea)
        nodes.cache.isHidden = route.cacheTaken || nodes.cache.texture == nil || !viewport.intersects(cacheArea)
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
        configureCache(nodes.cache)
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
        nodes.cacheRim.path = circle(radius: CGFloat(CampaignRouteSnapshot.cacheRadius))
        nodes.cacheRim.lineWidth = 1.6
        nodes.cacheRim.strokeColor = Self.routeRisk.withAlphaComponent(0.72)
    }

    private func configureCache(_ cache: SKSpriteNode) {
        let key = "supplemental-route-cache"
        configure(cache, key: key, frame: Frame(Self.supplementalFrames[key]))
        let seal = SKShapeNode(rectOf: CGSize(width: 8, height: 7), cornerRadius: 1)
        seal.position.y = 2.3
        seal.strokeColor = .iskra(0x51341D)
        seal.fillColor = .iskra(0x231A18)
        seal.lineWidth = 0.6
        let stamp = CGMutablePath()
        for step in 0..<16 {
            let angle = Double(step) * .pi / 8
            let radius = step.isMultiple(of: 2) ? 2.5 : 1.8
            let tip = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if step == 0 { stamp.move(to: tip) }
            else { stamp.addLine(to: tip) }
        }
        stamp.closeSubpath()
        let glyph = SKShapeNode(path: stamp)
        glyph.fillColor = .iskra(0xFFC777)
        glyph.strokeColor = .clear
        glyph.zPosition = 0.002
        seal.zPosition = 0.001
        seal.addChild(glyph)
        cache.addChild(seal)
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
                                    playerRadius: Double, reduceMotion: Bool, depth: (CGPoint) -> CGFloat) {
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
        var visibleProps: Set<Int> = []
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
            guard viewport.intersects(area.union(raised)) else { continue }
            visibleProps.insert(obstacle.id)
            let fixture = nodes.obstacles[obstacle.id] ?? makeSupplementalObstacle(obstacle, key: key, frame: frame,
                                                                                 palette: arena.palette, parent: nodes.root)
            nodes.obstacles[obstacle.id] = fixture
            fixture.model.zPosition = depth(CGPoint(x: center.x, y: front))
            let behindFixture = hero.y > front && raised.insetBy(dx: -8, dy: -7).contains(CGPoint(x: hero.x, y: hero.y + 23))
            fixture.model.alpha = behindFixture ? 0.44 : 1
        }
        for id in nodes.obstacles.keys where !visibleProps.contains(id) {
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
        let cacheBounds = Frame(Self.supplementalFrames["supplemental-route-cache"])?.bounds(at: nodes.cache.position) ?? .null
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
        let risk = UIColor.iskra(0xFFC777)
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
        nodes.cacheRim.path = ellipse(radius: CGFloat(route.cacheReach))
        nodes.cacheRim.strokeColor = risk.withAlphaComponent(0.72)
        nodes.cacheRim.lineWidth = 1.6
        configureCache(nodes.cache)
    }

    private func makeSupplementalObstacle(_ obstacle: SupplementalSectorObstacle, key: String, frame: Frame?,
                                         palette: SupplementalSectorPalette, parent: SKNode) -> ObstacleNodes {
        let bounds = obstacleBounds(obstacle.shape, margin: 0)
        let path: CGPath = switch obstacle.shape {
        case .circle: CGPath(ellipseIn: bounds, transform: nil)
        default: CGPath(rect: bounds, transform: nil)
        }
        let plate = SKShapeNode(path: path)
        plate.zPosition = 0.7
        plate.lineWidth = 1.1
        plate.strokeColor = (UIColor.iskraHex(palette.structureHex) ?? Self.ice).withAlphaComponent(0.65)
        plate.fillColor = UIColor.black.withAlphaComponent(0.42)
        let model = SKSpriteNode()
        configure(model, key: key, frame: frame)
        let center = project(obstacle.position)
        plate.position = center
        model.position = center
        parent.addChild(plate)
        parent.addChild(model)
        return ObstacleNodes(floor: plate, model: model)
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
        let nodes = relayNodes ?? RelayNodes()
        if relayNodes == nil {
            nodes.layers.forEach(addChild)
            relayNodes = nodes
        }
        let center = project(station.position)
        let radius = CGFloat(station.radius)
        let isLocal = viewport.intersects(ellipseBounds(radius: radius + 16).offsetBy(dx: center.x, dy: center.y))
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
        let shell: String = switch station.phase {
        case .capturing: "capturing"
        case .offline: "offline"
        case .idle, .captured: station.reward.rawValue
        }
        let mast = "relay-mast-\(shell)"
        if nodes.imageName != mast {
            configure(nodes.mast, key: mast, frame: Frame(Self.relayFrames[mast]))
            nodes.imageName = mast
        }
        nodes.floor.isHidden = !isLocal
        nodes.mast.alpha = isLocal ? station.opacity : 0
        nodes.plate.alpha = isLocal && station.phase == .idle ? station.opacity : 0
        nodes.signal.alpha = isLocal ? station.opacity : 0
        if isLocal {
            nodes.floor.position = center
            nodes.floor.alpha = station.opacity
            nodes.mast.position = center
            nodes.mast.zPosition = depth(center)
            nodes.plate.position = CGPoint(x: center.x, y: center.y + 22)
            nodes.plate.zPosition = nodes.mast.zPosition + 0.1
            nodes.signal.position = CGPoint(x: center.x, y: center.y + 48 * cos(0.42))
            nodes.signal.zPosition = nodes.plate.zPosition + 0.1
            updateRelayGround(nodes, radius: radius, phase: station.phase, progress: station.progress, tint: tint)
            updateRelaySignal(nodes, phase: station.phase, tint: station.phase == .captured ? rewardTint : tint,
                              lift: reduceMotion ? 0 : 1 + sin(time * 4))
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

    private func removeHazard(_ id: Int) {
        guard let nodes = hazardNodes.removeValue(forKey: id) else { return }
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
            let posts = CGMutablePath()
            let diameter = CGFloat(radius) * 2
            for dx in [-halfSpan, halfSpan] {
                posts.addEllipse(in: CGRect(x: CGFloat(dx - radius), y: -diameter * groundScale / 2,
                                            width: diameter, height: diameter * groundScale))
            }
            plate = SKShapeNode(path: posts)
        case .rectangle:
            plate = SKShapeNode(rect: footprint)
            let ends = CGMutablePath()
            for sx in [CGFloat(-1), 1] {
                for sy in [CGFloat(-1), 1] {
                    let x = sx * footprint.width * 0.5, y = sy * footprint.height * 0.5
                    ends.move(to: CGPoint(x: x - sx * 8, y: y))
                    ends.addLine(to: CGPoint(x: x, y: y))
                    ends.addLine(to: CGPoint(x: x, y: y - sy * 8))
                }
            }
            let corners = SKShapeNode(path: ends)
            corners.lineWidth = 1.15
            corners.strokeColor = Self.ice.withAlphaComponent(0.76)
            plate.addChild(corners)
        }
        plate.fillColor = UIColor.black.withAlphaComponent(0.42)
        plate.strokeColor = Self.ice.withAlphaComponent(0.4)
        plate.lineWidth = 1
        plate.zPosition = 0.7
        let model = SKSpriteNode()
        configure(model, key: key, frame: frame)
        addChild(plate)
        addChild(model)
        return ObstacleNodes(floor: plate, model: model)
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
