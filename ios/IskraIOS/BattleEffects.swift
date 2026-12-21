import IskraCore
import SpriteKit
import UIKit

/// SpriteKit equivalents of the original burst stars, projected rings, and contour shards.
/// The simulation supplies impact coordinates while this layer uses its own bounded node pool.
@MainActor
final class BattleEffects: SKNode {
    struct OrbitalPose {
        let ground: CGPoint
        let lift: CGFloat
        let isOverdriven: Bool
        let turn: CGFloat
        let wingBearing: CGFloat?
        let engine: CGPoint?
    }

    private enum Artwork {
        case ring(CGFloat, CGFloat)
        case spiderTakeoff
        case assemblyRing(start: CGFloat, finish: CGFloat, width: CGFloat, flourish: Bool)
        case star(CGFloat)
        case shard(length: CGFloat, angle: CGFloat, travel: CGFloat, reverse: Bool)
        case spark(velocity: CGPoint)
        case smoke(radius: CGFloat, velocity: CGPoint)
        case rustHiveDeparture(CGPath)
        case hammerCrest(CGPath)
        case contour(CGPath, expansion: CGFloat, persistent: Bool)

        var isDecorative: Bool {
            switch self {
            case .shard, .spark, .smoke, .rustHiveDeparture, .hammerCrest: true
            case .assemblyRing(_, _, _, let flourish): flourish
            default: false
            }
        }
    }

    private struct Burst {
        let node: SKShapeNode
        let art: Artwork
        let start: Double
        let duration: Double
        let origin: CGPoint
    }

    private struct CrystalTrailArt {
        let container: SKNode
        let sheath: SKShapeNode
        let core: SKShapeNode
        let fragment: SKShapeNode
    }

    private struct CrystalDrainArt {
        let container: SKNode
        let outlet: SKShapeNode
        let intake: SKShapeNode
        let trails: [CrystalTrailArt]
    }

    private struct AssemblyChargeArt {
        let container: SKNode
        let grains: [SKShapeNode]
        let sheath: SKShapeNode
        let keyline: SKShapeNode
    }

    private struct AssemblyLockArt {
        let container: SKNode
        let halo: SKSpriteNode
        let rays: SKShapeNode
        let core: SKShapeNode
    }

    private static let cyan = UIColor(red: 0.75, green: 0.96, blue: 1, alpha: 1)
    private static let plasma = UIColor(red: 0.33, green: 0.89, blue: 1, alpha: 1)
    private static let magenta = UIColor(red: 1, green: 0.31, blue: 0.60, alpha: 1)
    private static let gold = UIColor(red: 1, green: 0.83, blue: 0.42, alpha: 1)
    private static let droneGreen = UIColor(red: 0.36, green: 1, blue: 0.68, alpha: 1)
    private static let tetherLime = UIColor.iskra(0xE4F2AA)
    private static let crystalAmber = UIColor.iskra(0xFFD79C)
    private static let shardBaseLength = 3
    private static let shardLengthVariants = 6
    private static let shardLineWidth: CGFloat = 1.4
    private static let hiveDepartureDuration = 0.16
    // The ordinary wingdrone atlas locates its hull at 73% of a four-radius sprite, above the 27% ground anchor.
    private static let wingdroneDepartureLift = CGFloat(EnemyKind.wingdrone.data.radius * 4 * (0.73 - 0.27))
    private static let assemblyLightTexture = SKTexture(imageNamed: "hive-core-soft-glow")
    private let groundScale: CGFloat
    private var active: [Burst] = []
    private var pool: [SKShapeNode] = []
    private var impacts = ImpactFrame()
    private var enemyBreaks = [DetonationArt]()
    private var contactSprites = [SKSpriteNode]()
    private var contactTextures = [ImpactTextureKey: SKTexture]()
    private var lastEvent = -1
    private var reactions = [ReactionFlash]()
    private var slag = [Slag]()
    private var airborneWebGlobs = Set<Int>()
    private var hadProtocolPulse = false
    private var wasInDashPose = false
    private var activePhaseBlink: Double?
    private var lastAssemblyCommit = -1
    private var trophyOnly = false
    private var activeHammerFissures: Set<Int> = []
    private var assemblyGroundGlow: SKSpriteNode?
    private var assemblyChargeArt: AssemblyChargeArt?
    private var assemblyLockArt: AssemblyLockArt?
    private var lastSpiderTakeoff: Double?
    private var lastSpiderTouchdown: Double?
    private var landedAsSpider = false
    private var wasOverdriven = false
    private var overdriveArt: OverdriveArt?
    private var wardenBeamNodes: (sheath: SKShapeNode, core: SKShapeNode)?
    private var wardenBeamAnchor: (id: Int, point: CGPoint)?
    private var hiveCoreSweepNodes: (sheath: SKShapeNode, core: SKShapeNode)?
    private var hiveCoreSweepLine: (start: CGPoint, end: CGPoint)?
    private var hiveSpiderTetherNodes: (anchor: SKShapeNode, keyline: SKShapeNode, thread: SKShapeNode)?
    private var crystalDrainArt: CrystalDrainArt?
    private var hiveBroodCullLabel: SKLabelNode?
    private var newestHiveBroodCull = -1
    private lazy var orbitalTrails = [Self.droneGreen, Self.gold].map { tint in
        (0..<3).map { segment in
            let node = SKShapeNode()
            node.strokeColor = tint
            node.lineWidth = 0.6 + CGFloat(segment) * 0.45
            node.alpha = 0.14 + CGFloat(segment) * 0.17
            node.zPosition = 3
            addChild(node)
            return node
        }
    }

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func render(snapshot: BattleSnapshot, heroAt: CGPoint, orbitals: [OrbitalPose], viewport: CGRect,
                reduceMotion: Bool, wardenPulseOrigin: CGPoint? = nil, hiveBaySocket: ((Double) -> CGPoint?)? = nil,
                hiveSpiderTetherEnd: CGPoint? = nil,
                phaseBlink: PhaseBlinkSplit? = nil, assemblyAnchor: CGPoint? = nil, hammerUsesFrost: Bool = false,
                hammerTelegraphs: [TelegraphState], hammerStrikeOrigin: CGPoint?, visualTime: Double? = nil,
                bossWreckEventIDs: Set<Int> = [], warnings: GroundWarningCoverage = .init(),
                contacts: [WeaponEffectState] = [], projections: [Int: ShotCorrection] = [:],
                heroLift: CGFloat = 0, buildScale: CGFloat = 1, heroSockets:[String:CGPoint] = [:],
               finale: Bool = false) {
        let time = visualTime ?? snapshot.visualTime
        if finale && !trophyOnly {
            // Combat stopped on the killing shot. Its contact lights and
            // shards must not flash a second time when the new lock fires.
            trophyOnly = true
            for effect in active { effect.node.removeFromParent() }
            active.removeAll()
            for node in children { node.isHidden = true }
        }
        recycleBursts(at: time, removeShards: reduceMotion)
        defer {
            for effect in active {
                animate(effect, progress: CGFloat(min(1, max(0, (time - effect.start) / effect.duration))))
            }
        }
        if trophyOnly {
            renderAssemblyCharge(snapshot.chassisAssembly, focus: assemblyAnchor, ground: heroAt,
                                 viewport: viewport, reduceMotion: reduceMotion)
            renderAssemblyCommit(snapshot.chassisAssemblyCommit, anchor: assemblyAnchor, time: time,
                                 viewport: viewport, reduceMotion: reduceMotion)
            return
        }
        let body = CGFloat(snapshot.chassis?.form.scale ?? 1) * buildScale
        let safe = CGRect(x: heroAt.x - 26 * body, y: heroAt.y + heroLift - 11 * body,
                          width: 52 * body, height: 74 * body)
        impacts.sample(events: snapshot.visualEvents, contacts: contacts, time: time, groundScale: groundScale,
                       viewport: viewport, hero: safe, warnings: warnings, reduceMotion: reduceMotion,
                       projections: projections)
        renderContacts()
        renderBreaks(snapshot.visualEvents,at:time,in:viewport,avoiding:safe,warnings:warnings,quiet:reduceMotion)
        renderHammerFissures(hammerTelegraphs, strikeOrigin: hammerStrikeOrigin, at: time, viewport: viewport,
                            reduceMotion: reduceMotion, frost: hammerUsesFrost)
        renderAssemblyCharge(snapshot.chassisAssembly, focus: assemblyAnchor, ground: heroAt,
                             viewport: viewport, reduceMotion: reduceMotion)
        renderAssemblyCommit(snapshot.chassisAssemblyCommit, anchor: assemblyAnchor, time: time,
                             viewport: viewport, reduceMotion: reduceMotion)
        renderPhaseBlink(phaseBlink, heroAt: heroAt, time: time, viewport: viewport,
                         reduceMotion: reduceMotion, canEmit: snapshot.result == nil)
        renderOrbitalTrails(orbitals, around: heroAt, reduceMotion: reduceMotion)
        renderReactions(snapshot.statusReactions, now: time, viewport: viewport, reduceMotion: reduceMotion,
                        avoiding:safe,warnings:warnings)
        renderWebLandings(snapshot, viewport: viewport, reduceMotion: reduceMotion)
        renderWardenBeam(snapshot, muzzle: wardenPulseOrigin, viewport: viewport, reduceMotion: reduceMotion)
        renderHiveCoreSweep(snapshot, viewport: viewport, reduceMotion: reduceMotion)
        renderHiveSpiderTether(snapshot, heroAt: heroAt, end: hiveSpiderTetherEnd, viewport: viewport, reduceMotion: reduceMotion)
        renderCrystalDrain(snapshot, at: time, viewport: viewport, reduceMotion: reduceMotion)
        renderHiveBroodCull(snapshot, at: time, viewport: viewport, reduceMotion: reduceMotion)
        let protocolPulse = snapshot.campaignProtocolPulseRemaining > 0
        if protocolPulse && !hadProtocolPulse {
            let tint = UIColor(red: 0.49, green: 0.90, blue: 0.98, alpha: 1)
            ring(at: heroAt, now: time, from: 19, to: reduceMotion ? 82 : 115, duration: 0.42, tint: tint, width: 2.5)
            if !reduceMotion {
                let panels = segmentedRing(radius: 37, divisions: 6, opening: 0.24)
                outline(panels, at: heroAt, now: time, duration: 0.42, tint: tint, width: 2, expansion: 1.65)
            }
        }
        hadProtocolPulse = protocolPulse
        let reveal = snapshot.overdriveTransitionElapsed
        if reveal != nil, overdriveArt == nil {
            let item = OverdriveArt(groundScale:groundScale)
            addChild(item)
            overdriveArt = item
        }
        let intro = reveal.map { max(0,$0-(snapshot.visualTime-time)) }
        overdriveArt?.apply(intro:intro, active:snapshot.isOverdriven, time:time, hero:heroAt,
                            sockets:heroSockets, quiet:reduceMotion, coverage:warnings)
        if reveal == nil, snapshot.isDashPoseActive, !wasInDashPose { landedAsSpider = false }
        if let touchdown = snapshot.spiderGait?.touchdownAt, touchdown != lastSpiderTouchdown {
            lastSpiderTouchdown = touchdown
            landedAsSpider = true
        }
        if let leap = snapshot.spiderLeap, lastSpiderTakeoff != leap.takeoffAt {
            lastSpiderTakeoff = leap.takeoffAt
            landedAsSpider = false
            let origin = project(leap.origin)
            if snapshot.result == nil, leap.elapsed < 0.25, viewport.insetBy(dx: -37, dy: -37).contains(origin) {
                add(.spiderTakeoff, at: origin, now: time - leap.elapsed, duration: 0.25,
                    tint: .iskra(0xC6FF3D), width: 2, layer: 0)
            }
        }
        if reveal == nil, snapshot.isDashPoseActive != wasInDashPose, snapshot.result == nil {
            if snapshot.isDashPoseActive {
                if snapshot.spiderLeap == nil, !landedAsSpider {
                    ring(at: heroAt, now: time, from: 6, to: 40, duration: 0.25, tint: Self.cyan, width: 2)
                    if !reduceMotion {
                        addShards(at: heroAt, now: time, tint: Self.cyan, count: 6, spread: 38,
                                  duration: 0.35, salt: 5)
                    }
                }
            } else if !landedAsSpider {
                // The split pose settles after travel ends. Release the landing effect when the pieces seat.
                ring(at: heroAt, now: time, from: 4, to: 64, duration: 0.30, tint: Self.cyan, width: 2.5)
                if !reduceMotion {
                    addShards(at: heroAt, now: time, tint: Self.cyan, count: 12, spread: 70,
                              duration: 0.35, salt: 11)
                }
            }
        }
        if !snapshot.isOverdriven, wasOverdriven, snapshot.phase == .playing, !reduceMotion {
            ventOverdrive(at: CGPoint(x: heroAt.x, y: heroAt.y + 10), now: time)
        }
        if reveal == nil { wasInDashPose = snapshot.isDashPoseActive }
        wasOverdriven = snapshot.isOverdriven

        for collision in snapshot.visualEvents where collision.id > lastEvent && collision.time <= time {
            lastEvent = collision.id
            let place = project(collision.position)
            let radius = CGFloat(collision.radius)
            switch collision.kind {
            case .hiveBayOpened, .matriarchTakeoff, .dockkeeperShutterCharge, .dockkeeperShutterClose,
                 .reaperSwing, .reaperDash, .wardenPulseCharge, .wardenPulseFire, .tunnelEaterLunge:
                break
            case .hiveSpiderTetherAttached:
                guard time - collision.time < 0.58,
                      viewport.insetBy(dx: -radius, dy: -radius).contains(place) else { continue }
                let path = tetherHexagon(radius: reduceMotion ? 8 : 4)
                outline(path, at: place, now: collision.time, duration: 0.58, tint: Self.tetherLime,
                        width: 1.9, expansion: reduceMotion ? 0 : radius / 4 - 1)
            case .hiveSpiderTetherBroken:
                guard !reduceMotion, time - collision.time < 0.42,
                      viewport.insetBy(dx: -34, dy: -34).contains(place) else { continue }
                tetherBreakSparks(at: place, heading: collision.heading, time: collision.time, id: collision.id)
            case .hiveBayLaunch:
                guard !reduceMotion, time - collision.time < 0.22 else { continue }
                let heading = hiveBaySocket == nil ? OrbitHiveArt.paintedHeading(collision.heading) : collision.heading
                let delta = OrbitHiveArt.mouthAdjustment(from: collision.heading, to: heading, radius: collision.radius)
                let mouth = hiveBaySocket?(heading)
                    ?? CGPoint(x: place.x + delta.x, y: place.y + delta.y + CGFloat(collision.altitude))
                guard viewport.insetBy(dx: -23, dy: -23).contains(mouth) else { continue }
                hiveLaunchSparks(at: mouth, heading: heading, time: collision.time, id: collision.id)
            case .rustHiveBayDeparture:
                guard !reduceMotion, time - collision.time < Self.hiveDepartureDuration,
                      let mouth = hiveBaySocket?(collision.heading) else { continue }
                let hull = CGPoint(x: place.x, y: place.y + Self.wingdroneDepartureLift)
                rustHiveDeparture(from: mouth, to: hull, at: collision.time, viewport: viewport)
            case .matriarchLand:
                let area = radius * 2
                let reach = area * (reduceMotion ? 1.1 : 1.8) + 2
                guard time - collision.time < 0.45,
                      viewport.insetBy(dx: -reach, dy: -reach).contains(place) else { continue }
                matriarchImpact(at: place, area: area, time: collision.time, id: collision.id, reduceMotion: reduceMotion)
            case .playerHit:
                break // Already sampled with the mounted weapons above.
            case .hiveCoreNodeBreak:
                guard time - collision.time < 0.25,
                      viewport.insetBy(dx: -50, dy: -50).contains(place) else { continue }
                let accent = UIColor.iskra(0xA77BFF)
                if reduceMotion {
                    star(at: place, now: collision.time, radius: 5, tint: accent, duration: 0.16)
                } else {
                    addShards(at: place, now: collision.time, tint: .iskra(0xFF7A2A), count: 3, spread: 38,
                              duration: 0.53, salt: collision.id)
                    for index in 0..<3 {
                        let seed = (collision.id % 17 + 7 * index) % 17
                        let heading = Double(index) * 2 * .pi / 3 + Double(seed) * 0.29
                        let speed = 160 * (0.4 + 0.7 * Double((seed * 11) % 17) / 16)
                        let duration = 0.35 * (0.6 + 0.6 * Double((seed * 5) % 17) / 16)
                        spark(at: place, heading: heading, speed: speed, time: collision.time, duration: duration, tint: accent)
                    }
                }
            case .enemyBreak, .bossBreak:
                guard collision.bossBreak != nil || collision.kind == .bossBreak else { continue }
                let major = collision.kind == .bossBreak
                // The live wreck already owns its pressure wave and ignition.
                if major && bossWreckEventIDs.contains(collision.id) { continue }
                let showsShards = !reduceMotion && !bossWreckEventIDs.contains(collision.id)
                let tint = major ? Self.gold : Self.plasma
                let area = major ? radius * 1.6 : radius * 1.35
                let ringWidth: CGFloat = major ? 2.3 : 1.4
                let starRadius = min(major ? 20 : 10, 4 + radius * 0.26)
                let shardSpread = area * 1.3
                let ringReach = area * max(1, groundScale) + ringWidth / 2
                let coreReach = max(ringReach, starRadius)
                let reach = showsShards ? max(coreReach, shardReach(spread: shardSpread)) : coreReach
                guard viewport.insetBy(dx: -reach, dy: -reach).contains(place) else { continue }
                ring(at: place, now: collision.time, from: radius * 0.25, to: area,
                     duration: major ? 0.45 : 0.24, tint: tint, width: ringWidth)
                star(at: place, now: collision.time, radius: starRadius, tint: tint, duration: 0.12)
                if showsShards {
                    addShards(at: place, now: collision.time, tint: tint, count: major ? 18 : 5, spread: shardSpread,
                              duration: major ? 0.44 : 0.26, salt: collision.id)
                }
            }
        }
    }

    private struct ImpactTextureKey: Hashable {
        let shape: ImpactFrame.Shape
        let color: String
    }

    /// Maximum 12 accents and 24 slivers, reusing the same sprites across
    /// frames. Floor reflections sit below the warning edge at scene depth 5.
    private func renderBreaks(_ events:[BattleVisualEvent], at time:Double, in viewport:CGRect,
                              avoiding pilot:CGRect, warnings:GroundWarningCoverage, quiet:Bool) {
        var count=0
        if !quiet {
            for event in events.reversed() where event.kind == .enemyBreak && event.bossBreak == nil {
                let t = (time-event.time)/0.31
                guard t>=0, t<1 else { continue }
                let p=CGPoint(x:event.position.x,y:event.position.y*groundScale+event.altitude)
                guard viewport.insetBy(dx:-18,dy:-18).contains(p), !pilot.insetBy(dx:-4,dy:-4).contains(p) else { continue }
                let visibility=warnings.opacity(at:p,radius:14)
                guard visibility > 0.46 else { continue }
                if count == enemyBreaks.count {
                    let burst=DetonationArt()
                    burst.zPosition=0.27
                    addChild(burst)
                    enemyBreaks.append(burst)
                }
                enemyBreaks[count].sample(.breakdown,at:p,radius:min(31,11+CGFloat(event.radius)*0.82),floor:groundScale,
                                          life:CGFloat(t),seed:event.id,angle:event.heading,quiet:false,crowded:count>1,
                                          exposure:visibility,wave:false)
                count+=1
                if count == 5 { break }
            }
        }
        for item in enemyBreaks.dropFirst(count) { item.isHidden=true }
    }

    private func renderContacts() {
        var index = 0
        for stamps in [impacts.lights, impacts.fragments] {
            for stamp in stamps {
                if index == contactSprites.count {
                    let node = SKSpriteNode()
                    node.blendMode = .add
                    addChild(node)
                    contactSprites.append(node)
                }
                let node = contactSprites[index]
                index += 1
                let key = ImpactTextureKey(shape: stamp.shape, color: stamp.color)
                let texture: SKTexture
                if let cached = contactTextures[key] {
                    texture = cached
                } else {
                    texture = Self.contactTexture(key)
                    contactTextures[key] = texture
                }
                if node.texture !== texture { node.texture = texture }
                node.position = stamp.point
                node.size = stamp.size
                node.zRotation = stamp.angle
                node.zPosition = stamp.shape == .breakup ? 0.3 : stamp.shape == .splinter ? 25 : 31
                // A penetrator has a separate pressure front on the floor.
                // Reserve its tiny surface glint for the actual contact.
                switch stamp.shape {
                case .breakup: node.alpha = stamp.alpha * 0.53
                case .shell, .rocket: node.alpha = stamp.alpha * 0.56
                default: node.alpha = stamp.alpha
                }
                node.isHidden = false
            }
        }
        for node in contactSprites.dropFirst(index) where !node.isHidden { node.isHidden = true }
    }

    /// One tiny texture per authored weapon/tint. A soft skirt stays attached
    /// to the solid facets without a blur pass over the scene.
    private static func contactTexture(_ key: ImpactTextureKey) -> SKTexture {
        let tint = UIColor.iskraHex(key.color) ?? Self.plasma
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let side: CGFloat = key.shape == .splinter ? 32 : 112
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            context.translateBy(x: side * 0.5, y: side * 0.5)
            context.scaleBy(x: side / 100, y: -side / 100)
            func facet(_ vertices: [(CGFloat, CGFloat)], _ ink: UIColor) {
                context.setFillColor(ink.cgColor)
                context.addLines(between: vertices.map { CGPoint(x: $0.0, y: $0.1) })
                context.closePath()
                context.fillPath()
            }
            if key.shape == .splinter {
                facet([(-48, -9), (22, -44), (47, 0), (12, 42)], tint)
                facet([(-25, 0), (16, 29), (44, 0)], .white)
                return
            }
            let colors = [tint.withAlphaComponent(0.86).cgColor, tint.withAlphaComponent(0.32).cgColor,
                          tint.withAlphaComponent(0).cgColor] as CFArray
            if let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                      locations: [0, 0.32, 1]) {
                context.drawRadialGradient(light, startCenter: .zero, startRadius: 0,
                                           endCenter: .zero, endRadius: 50, options: [])
            }
            switch key.shape {
            case .bolt:
                facet([(-39, 0), (-6, 6), (0, 30), (6, 6), (31, 0), (6, -6), (0, -30), (-6, -6)], tint)
            case .shell:
                facet([(-46, 0), (-8, 8), (0, 32), (7, 7), (25, 0), (7, -7), (0, -32), (-8, -8)], tint)
                facet([(-34, 0), (1, 4), (13, 0), (1, -4)], .white)
            case .tracer:
                facet([(-46, 0), (1, 13), (26, 0), (1, -13)], tint)
            case .rocket:
                for _ in 0..<3 {
                    facet([(-39, 0), (0, 6), (39, 0), (0, -6)], tint)
                    context.rotate(by: .pi / 3)
                }
            case .saw:
                facet([(-22, -9), (-11, -16), (39, 23), (23, 19)], tint)
                facet([(-22, 9), (-11, 16), (39, -23), (23, -19)], tint)
            case .breakup:
                // The actual armour fragments are emitted once in renderBreaks.
                // A wreck leaves only a low reflection underneath them.
                return
            case .drone:
                let points = (0..<6).map { index -> CGPoint in
                    let angle = CGFloat(index) * .pi / 3
                    return CGPoint(x: cos(angle) * 24, y: sin(angle) * 24)
                }
                context.addLines(between: points)
                context.closePath()
                context.setLineWidth(5)
                context.setStrokeColor(tint.cgColor)
                context.strokePath()
            case .splinter: return
            }
            facet([(-16, 0), (0, 8), (15, 0), (0, -8)], .white)
        }
        return SKTexture(image: image)
    }

    private func renderWebLandings(_ snapshot: BattleSnapshot, viewport: CGRect, reduceMotion: Bool) {
        let previousFlights = airborneWebGlobs
        airborneWebGlobs = Set(snapshot.webGlobFlights.map(\.id))
        guard !reduceMotion, !previousFlights.isEmpty else { return }
        let visible = viewport.insetBy(dx: -30, dy: -30)
        for mark in snapshot.telegraphs where mark.isActive && previousFlights.contains(mark.id) {
            guard mark.kind == .web, case .circle(let center, _) = mark.shape else { continue }
            let point = project(center)
            guard visible.contains(point) else { continue }
            addShards(at: point, now: snapshot.visualTime, tint: .iskra(0xE8FFE0), count: 6, spread: 27,
                      duration: 0.30, salt: mark.id)
        }
    }

    private func renderWardenBeam(_ snapshot: BattleSnapshot, muzzle: CGPoint?, viewport: CGRect, reduceMotion: Bool) {
        wardenBeamNodes?.sheath.isHidden = true
        wardenBeamNodes?.core.isHidden = true
        guard let beam = snapshot.orbitWardenBeam, beam.progress < 1 else {
            wardenBeamAnchor = nil
            return
        }
        if let muzzle { wardenBeamAnchor = (beam.id, muzzle) }
        let headingX = CGFloat(cos(beam.heading))
        let headingY = CGFloat(sin(beam.heading))
        let ground = project(beam.origin)
        let pitch: CGFloat = 0.42
        // The source emitter is 26 units forward and 24 units high before model scaling.
        let depthCorrection = (26.0 / 24.0) * headingY * (sin(pitch) - groundScale)
        let unpaintedLift = CGFloat(beam.portHeight) * (cos(pitch) + depthCorrection)
        let start = wardenBeamAnchor.flatMap { $0.id == beam.id ? $0.point : nil }
            ?? CGPoint(x: ground.x, y: ground.y + unpaintedLift)
        let end = project(beam.end)
        let bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                            width: abs(end.x - start.x), height: abs(end.y - start.y))
        guard bounds.insetBy(dx: -22, dy: -22).intersects(viewport) else { return }

        if wardenBeamNodes == nil {
            let sheath = SKShapeNode(), core = SKShapeNode()
            sheath.strokeColor = .iskra(0xFF911F)
            core.strokeColor = .white
            sheath.zPosition = 29
            core.zPosition = 30
            for node in [sheath, core] {
                node.lineCap = .butt
                addChild(node)
            }
            wardenBeamNodes = (sheath, core)
        }
        guard let nodes = wardenBeamNodes else { return }
        let path = CGMutablePath()
        path.addLines(between: [start, end])
        let remaining = 1 - CGFloat(max(0, beam.progress))
        let width = CGFloat(beam.width) * groundScale / hypot(headingX, headingY * groundScale)
        nodes.sheath.path = path
        nodes.core.path = path
        nodes.sheath.lineWidth = width * (0.4 + 0.6 * remaining) * (reduceMotion ? 1.15 : 2.2)
        nodes.core.lineWidth = width * remaining * (reduceMotion ? 0.48 : 0.7)
        nodes.sheath.alpha = remaining * (reduceMotion ? 0.70 : 1)
        nodes.core.alpha = remaining
        nodes.sheath.isHidden = false
        nodes.core.isHidden = false
    }

    private func renderHiveCoreSweep(_ snapshot: BattleSnapshot, viewport: CGRect, reduceMotion: Bool) {
        hiveCoreSweepNodes?.sheath.isHidden = true
        hiveCoreSweepNodes?.core.isHidden = true
        guard let sweep = snapshot.hiveCoreSweep, sweep.rays.count == 2 else { return }
        // The two rays share a ground origin. One stroke avoids a brighter seam at the reactor.
        let start = project(sweep.rays[0].end), end = project(sweep.rays[1].end)
        let dx = end.x - start.x, dy = end.y - start.y
        let bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(dx), height: abs(dy))
        guard bounds.insetBy(dx: -17, dy: -17).intersects(viewport) else { return }
        let projection = groundScale * hypot(dx, dy / groundScale) / hypot(dx, dy)

        if hiveCoreSweepNodes == nil {
            let sheath = SKShapeNode(), core = SKShapeNode()
            sheath.strokeColor = UIColor.iskra(0xFF3D5A).withAlphaComponent(0.7)
            core.strokeColor = .white
            sheath.zPosition = 29
            core.zPosition = 30
            for node in [sheath, core] {
                node.lineCap = .round
                node.blendMode = .add
                addChild(node)
            }
            hiveCoreSweepNodes = (sheath, core)
        }
        guard let nodes = hiveCoreSweepNodes else { return }
        if hiveCoreSweepLine?.start != start || hiveCoreSweepLine?.end != end {
            let path = CGMutablePath()
            path.addLines(between: [start, end])
            nodes.sheath.path = path
            nodes.core.path = path
            nodes.core.lineWidth = 8 * projection
            hiveCoreSweepLine = (start, end)
        }
        nodes.sheath.lineWidth = CGFloat(reduceMotion ? 30 : sweep.opticalWidth) * projection
        nodes.sheath.isHidden = false
        nodes.core.isHidden = false
    }

    private func renderHiveSpiderTether(_ snapshot: BattleSnapshot, heroAt: CGPoint, end: CGPoint?, viewport: CGRect,
                                        reduceMotion: Bool) {
        hiveSpiderTetherNodes?.anchor.isHidden = true
        hiveSpiderTetherNodes?.keyline.isHidden = true
        hiveSpiderTetherNodes?.thread.isHidden = true
        guard let tether = snapshot.hiveSpiderTether else { return }
        let start = project(tether.anchor)
        let bodyHeight = snapshot.playerRadius * 0.5 * cos(0.42) + snapshot.chassisLift
        let target = end ?? CGPoint(x: heroAt.x, y: heroAt.y + CGFloat(bodyHeight))
        let bounds = CGRect(x: min(start.x, target.x), y: min(start.y, target.y),
                            width: abs(target.x - start.x), height: abs(target.y - start.y))
        guard bounds.insetBy(dx: -11, dy: -11).intersects(viewport) else { return }

        if hiveSpiderTetherNodes == nil {
            let anchor = SKShapeNode(path: tetherHexagon(radius: 7))
            anchor.strokeColor = Self.tetherLime
            anchor.fillColor = UIColor.iskra(0x1C291C)
            anchor.lineWidth = 1.7
            anchor.zPosition = 3
            let keyline = SKShapeNode(), thread = SKShapeNode()
            keyline.strokeColor = .iskra(0x141C19)
            keyline.lineWidth = 4
            keyline.zPosition = 26
            thread.strokeColor = Self.tetherLime
            thread.lineWidth = 1.8
            thread.zPosition = 27
            for node in [anchor, keyline, thread] {
                node.lineCap = .round
                addChild(node)
            }
            hiveSpiderTetherNodes = (anchor, keyline, thread)
        }
        guard let nodes = hiveSpiderTetherNodes else { return }
        let path = CGMutablePath()
        path.addLines(between: [start, target])
        let cycle = max(0, snapshot.visualTime - tether.attachedAt).truncatingRemainder(dividingBy: 0.1)
        nodes.anchor.position = start
        nodes.keyline.path = path
        nodes.thread.path = path
        nodes.thread.alpha = reduceMotion ? 0.93 : CGFloat(1 - cycle * 2.7)
        nodes.anchor.isHidden = false
        nodes.keyline.isHidden = false
        nodes.thread.isHidden = false
    }

    private func tetherHexagon(radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: (0..<6).map { vertex in
            let heading = CGFloat(vertex) * .pi / 3
            return CGPoint(x: radius * cos(heading), y: radius * sin(heading) * groundScale)
        })
        path.closeSubpath()
        return path
    }

    private func renderCrystalDrain(_ snapshot: BattleSnapshot, at time: Double, viewport: CGRect, reduceMotion: Bool) {
        guard let pulse = snapshot.hiveSerpentDrainPulse, time >= pulse.startedAt else {
            crystalDrainArt?.container.isHidden = true
            return
        }
        if crystalDrainArt == nil { crystalDrainArt = makeCrystalDrainArt() }
        guard let art = crystalDrainArt else { return }
        art.container.isHidden = false

        let age = time - pulse.startedAt
        let outlet = project(pulse.anchor)
        let boss = project(pulse.bossPosition)
        let intake = CGPoint(x: boss.x, y: boss.y + CGFloat(pulse.bossRadius * 0.5 * cos(0.42)))
        let progress = CGFloat(min(1, age / pulse.ringDuration))
        let ringRadius = CGFloat(pulse.radius)
        let radius = reduceMotion ? ringRadius : 6 + (ringRadius - 6) * pow(1 - progress, 3)
        let height = radius * groundScale
        art.outlet.isHidden = !viewport.insetBy(dx: -radius, dy: -height).contains(outlet)
        art.outlet.position = outlet
        art.outlet.path = CGPath(ellipseIn: CGRect(x: -radius, y: -height, width: radius * 2, height: height * 2), transform: nil)
        art.outlet.lineWidth = 2 * (1 - progress * 0.6)
        art.outlet.alpha = (1 - progress) * 0.9

        let remaining = CGFloat(max(0, 1 - age / pulse.trailDuration))
        art.intake.isHidden = pulse.healed <= 0 || remaining == 0 || !viewport.insetBy(dx: -10, dy: -10).contains(intake)
        art.intake.position = intake
        art.intake.alpha = remaining * (reduceMotion ? 0.50 : 0.82)
        art.intake.setScale(reduceMotion ? 1 : 1 + (1 - remaining) * 0.65)
        for (index, nodes) in art.trails.enumerated() {
            nodes.container.isHidden = true
            guard remaining > 0, index < pulse.trails.count else { continue }
            let origin = project(pulse.trails[index].origin)
            let dx = intake.x - origin.x, dy = intake.y - origin.y
            let bounds = CGRect(x: min(origin.x, intake.x), y: min(origin.y, intake.y), width: abs(dx), height: abs(dy))
            guard bounds.insetBy(dx: -5, dy: -5).intersects(viewport) else { continue }
            let path = CGMutablePath()
            path.addLines(between: [origin, intake])
            nodes.container.isHidden = false
            nodes.sheath.path = path
            nodes.sheath.lineWidth = 1.4 * (0.4 + remaining * 0.6) * 2.2
            nodes.sheath.alpha = remaining
            nodes.core.path = path
            nodes.core.lineWidth = 1.4 * remaining * 0.7
            nodes.core.alpha = remaining
            let travel = (1 - remaining) * (1 - remaining)
            nodes.fragment.position = CGPoint(x: origin.x + dx * travel, y: origin.y + dy * travel)
            nodes.fragment.alpha = min(1, remaining * 3)
            nodes.fragment.isHidden = reduceMotion
        }
    }

    private func makeCrystalDrainArt() -> CrystalDrainArt {
        let container = SKNode()
        let outlet = SKShapeNode()
        outlet.strokeColor = Self.crystalAmber
        outlet.zPosition = 3
        let intake = SKShapeNode(ellipseOf: CGSize(width: 11, height: 7))
        intake.strokeColor = Self.crystalAmber
        intake.lineWidth = 1.25
        intake.zPosition = 29
        let fragmentPath = CGMutablePath()
        fragmentPath.addLines(between: [CGPoint(x: 0, y: 3.5), CGPoint(x: 2.5, y: 0),
                                       CGPoint(x: 0, y: -3.5), CGPoint(x: -2.5, y: 0)])
        fragmentPath.closeSubpath()
        let trails = (0..<3).map { _ in
            let trail = SKNode()
            let sheath = SKShapeNode(), core = SKShapeNode()
            sheath.strokeColor = .iskra(0xFFA41F)
            core.strokeColor = .white
            sheath.lineCap = .round
            core.lineCap = .round
            sheath.zPosition = 26
            core.zPosition = 27
            let fragment = SKShapeNode(path: fragmentPath)
            fragment.strokeColor = .iskra(0x463120)
            fragment.fillColor = Self.crystalAmber
            fragment.lineWidth = 0.85
            fragment.zPosition = 28
            for node in [sheath, core, fragment] { trail.addChild(node) }
            container.addChild(trail)
            return CrystalTrailArt(container: trail, sheath: sheath, core: core, fragment: fragment)
        }
        container.addChild(outlet)
        container.addChild(intake)
        addChild(container)
        return CrystalDrainArt(container: container, outlet: outlet, intake: intake, trails: trails)
    }

    private func renderHiveBroodCull(_ snapshot: BattleSnapshot, at time: Double, viewport: CGRect, reduceMotion: Bool) {
        hiveBroodCullLabel?.isHidden = true
        guard let pulse = snapshot.hiveBroodCullPulse, time >= pulse.startedAt else { return }
        let age = time - pulse.startedAt
        if pulse.id > newestHiveBroodCull {
            newestHiveBroodCull = pulse.id
            if !reduceMotion && age < 0.26 {
                let nearby = viewport.insetBy(dx: -29, dy: -29)
                for impact in pulse.impacts {
                    let ground = project(impact.position)
                    let point = CGPoint(x: ground.x, y: ground.y + CGFloat(impact.radius * 0.5 * cos(0.42)))
                    guard nearby.contains(point) else { continue }
                    for index in 0..<3 {
                        let seed = (pulse.id % 17 + impact.id % 17 + 7 * index) % 17
                        let angle = Double(index) * 2 * .pi / 3 + Double(seed) * 0.29
                        let speed = 91 * (0.4 + 0.7 * Double((seed * 11) % 17) / 16)
                        let duration = 0.35 * (0.6 + 0.6 * Double((seed * 5) % 17) / 16)
                        spark(at: point, heading: angle, speed: speed, time: pulse.startedAt,
                              duration: duration, tint: .iskra(0xFFD697))
                    }
                }
            }
        }

        guard age < pulse.textDuration else { return }
        let center = project(pulse.center)
        let rise = reduceMotion ? 0 : CGFloat(age * 38) * groundScale
        let position = CGPoint(x: center.x, y: center.y + 28 + rise)
        guard viewport.insetBy(dx: -85, dy: -16).contains(position) else { return }
        if hiveBroodCullLabel == nil {
            let label = SKLabelNode(fontNamed: "Menlo-Bold")
            label.text = "РОЙ ПОД УДАРОМ"
            label.fontSize = 11
            label.fontColor = .iskra(0xFFE6AD)
            label.zPosition = 35
            addChild(label)
            hiveBroodCullLabel = label
        }
        hiveBroodCullLabel?.position = position
        hiveBroodCullLabel?.alpha = CGFloat(min(1, (1 - age / pulse.textDuration) * 2))
        hiveBroodCullLabel?.isHidden = false
    }

    private func matriarchImpact(at point: CGPoint, area: CGFloat, time: Double, id: Int, reduceMotion: Bool) {
        let lime = UIColor.iskra(0xC6FF3D)
        ring(at: point, now: time, from: area * (reduceMotion ? 0.95 : 0.25),
             to: area * (reduceMotion ? 1.1 : 1.6), duration: 0.34, tint: lime, width: 1.6)
        guard !reduceMotion else { return }
        ring(at: point, now: time, from: area * 0.2, to: area * 1.8, duration: 0.45,
             tint: .white.withAlphaComponent(0.72), width: 1)
        star(at: point, now: time, radius: min(area * 0.6, 26), tint: lime, duration: 0.10)
        star(at: point, now: time, radius: min(area * 0.35, 16), tint: .white, duration: 0.06)
        addShards(at: point, now: time, tint: lime, count: 6, spread: area * 1.4, duration: 0.43, salt: id)
        addShards(at: point, now: time, tint: .white, count: 14, spread: area * 1.2, duration: 0.27, salt: id + 3)
    }

    /// One slot per *reaction*, never one per fragment or struck enemy.
    /// The local pressure flash, travelling contact and colored plates share
    /// the same timeline on every display refresh. Floor edges stay in front.
    @MainActor private final class ReactionFlash: SKNode {
        private let core = DetonationArt()
        private let aura = SKShapeNode()
        private let line = SKShapeNode()
        private let glass = SKShapeNode()
        private let ridges = SKShapeNode()

        override init() {
            super.init()
            name="elemental-contact"
            addChild(core)
            for (i,p) in [aura,glass,line,ridges].enumerated() {
                p.zPosition = 0.006+CGFloat(i)*0.001
                p.lineJoin = .round
                p.lineCap = .round
                p.lineWidth = 0
                p.blendMode = .add
                addChild(p)
            }
            glass.blendMode = .alpha
            aura.lineWidth=4.0
            line.lineWidth=1.04
        }

        required init?(coder:NSCoder) { nil }

        func paint(_ pulse: StatusReactionPulse, time: Double, floor: CGFloat, near: Bool, quiet: Bool,
                   crowded: Bool, visibility: CGFloat) {
            let frame=StatusPulseArt(event:pulse,time:time,floor:floor,quiet:quiet,crowded:crowded)
            let kind=pulse.reaction
            isHidden=false
            let frost = kind == .brittle || kind == .superconductor || kind == .thermo
            let transfer = kind == .plasma || kind == .superconductor
            let short = kind == .short
            let hot = kind == .thermo || kind == .thermite || kind == .plasma
            let tint = UIColor.iskra(frost ? 0x45D7FF : short ? 0xA488FF : 0xFF8421)
            let face = UIColor.iskra(frost ? 0xC4FBFF : short ? 0xD6CEFF : 0xFFE589)
            let amount: CGFloat = (near ? 0.68 : 1) * (crowded ? 0.77 : 1)
            let r = min(CGFloat(pulse.radius),transfer ? 20 : short ? 36 : 43)
            let style: RadiantBurst.Style = !hot ? .plasma : kind == .thermo ? .grenade : .mine
            let exposure = visibility*amount
            core.sample(style, at: frame.origin, radius: r, floor: floor, life: min(1,frame.phase*1.35),
                        seed:pulse.id, angle: Double(pulse.id%101)*2.39996323,
                        quiet:quiet, crowded:crowded, exposure:exposure, wave:false)
            let large=CGMutablePath(), lit=CGMutablePath()
            let stripe=CGMutablePath(), fringe=CGMutablePath()
            for item in frame.flakes {
                large.move(to:item.root)
                large.addLine(to:item.left)
                large.addLine(to:item.tip)
                large.addLine(to:item.right)
                large.closeSubpath()
                lit.move(to:item.root)
                lit.addLine(to:item.left)
                lit.addLine(to:item.tip)
                lit.closeSubpath()
            }
            var energy: CGFloat = 0
            var hasLinks=false
            for arc in frame.links {
                let v=arc.trace
                guard !v.conductor.isEmpty else { continue }
                energy=max(energy,v.energy)
                hasLinks=true
                stripe.addLines(between:v.conductor)
                fringe.addLines(between:v.conductor)
                for branch in v.forks { fringe.addLines(between:branch) }
                if arc.damage, v.contact>0 {
                    let p=arc.target
                    let size=(quiet ? 2 : 5.2)*v.contact
                    let twist=frame.phase*0.49
                    for i in 0..<4 {
                        let a=twist + .pi/2*CGFloat(i)
                        let span=size*(i.isMultiple(of:2) ? 1:1.55)
                        let dx=cos(a),dy=sin(a)
                        lit.move(to:CGPoint(x:p.x-dy*size*0.28,y:p.y+dx*size*0.28))
                        lit.addLine(to:CGPoint(x:p.x+span*dx,y:p.y+span*dy))
                        lit.addLine(to:CGPoint(x:p.x+dy*size*0.28,y:p.y-dx*size*0.28))
                        lit.closeSubpath()
                    }
                }
            }
            if hasLinks {
                aura.path=fringe
                aura.strokeColor=tint.withAlphaComponent(energy*0.52*exposure)
                line.path=stripe
                line.strokeColor=face.withAlphaComponent(energy*0.96*amount)
            }
            aura.isHidden = !hasLinks
            line.isHidden = !hasLinks
            glass.path=large
            glass.fillColor=tint.withAlphaComponent(frame.ash*0.95*exposure)
            ridges.path=lit
            ridges.fillColor=face.withAlphaComponent(frame.ash*0.94*amount)
        }
    }

    /// The exact damage radius survives until the pool actually expires.
    /// Solidified facets recede inside that outline. All are in floor space.
    @MainActor private final class Slag: SKNode {
        private let rim=SKShapeNode()
        private let cells=SKShapeNode()
        private let cracks=SKShapeNode()
        private var size:CGFloat = 0
        private var ageSample = -1
        private var lastID:Int?
        override init() {
            super.init()
            name="thermite-bed"
            rim.lineWidth=0.9
            rim.strokeColor=UIColor.iskra(0xFFA146).withAlphaComponent(0.78)
            rim.fillColor=UIColor.iskra(0xC23A06).withAlphaComponent(0.24)
            cells.lineWidth=0
            cells.fillColor=UIColor.iskra(0xF7660C)
            cells.zPosition=0.001
            cracks.lineWidth=0.8
            cracks.strokeColor=UIColor.iskra(0xFFDD63)
            cracks.blendMode = .add
            cracks.zPosition=0.002
            addChild(rim)
            addChild(cells)
            addChild(cracks)
        }
        required init?(coder:NSCoder) { nil }
        func paint(id:Int, age:Double, at p:CGPoint, radius:CGFloat, floor:CGFloat,
                   quiet:Bool, visibility:CGFloat) {
            isHidden=false
            position=p
            alpha=visibility
            if radius != size {
                size=radius
                rim.path=CGPath(ellipseIn:CGRect(x:-radius,y:-radius*floor,width:radius*2,height:radius*floor*2),transform:nil)
                lastID=nil
            }
            let t=CGFloat(age)
            let intensity=0.28+0.72*(1-t*t)
            cells.alpha=0.67*intensity
            cracks.alpha=intensity
            let sample=quiet ? 0 : Int(age*36)
            guard sample != ageSample || lastID != id else {return}
            ageSample=sample
            lastID=id
            let phase=CGFloat(sample)/36
            let plates=CGMutablePath()
            let heat=CGMutablePath()
            func point(_ angle: CGFloat,_ r: CGFloat) -> CGPoint {
                CGPoint(x:radius*r*cos(angle),y:radius*r*floor*sin(angle))
            }
            for i in 0..<7 {
                let theta=CGFloat(id%53)+CGFloat(i)*2*CGFloat.pi/7
                let h=0.68+0.13*sin(4*theta+7*phase)
                let shift=0.21+0.12*cos(theta*1.43)
                let a=point(theta,shift+0.33*phase)
                let b=point(theta+0.15,h*0.79)
                let c=point(theta+0.38,h+0.07)
                let d=point(theta+0.71,h*0.67)
                plates.addLines(between:[a,b,c,d])
                plates.closeSubpath()
                heat.move(to:c)
                heat.addLine(to:d)
                if i.isMultiple(of:2) { heat.addLine(to:a) }
            }
            cells.path=plates
            cracks.path=heat
        }
    }

    private func renderReactions(_ pulses: [StatusReactionPulse], now: Double, viewport: CGRect, reduceMotion: Bool,
                                 avoiding pilot:CGRect, warnings:GroundWarningCoverage) {
        let visible = viewport.insetBy(dx:-155,dy:-125)
        var used=0
        var pools=0
        var occupied = [CGPoint]()
        for pulse in pulses.reversed() where pulse.impactTime<=now {
            let t=now-pulse.impactTime
            let origin=project(pulse.origin)
            if let r=pulse.poolRadius, let duration=pulse.poolDuration, t<duration,
               visible.contains(origin),pools<12 {
                if slag.count==pools {
                    let bed=Slag()
                    bed.zPosition = -1.32
                    addChild(bed)
                    slag.append(bed)
                }
                let radius=CGFloat(r)
                slag[pools].paint(id:pulse.id,age:t/duration,at:origin,radius:radius,floor:groundScale,
                                  quiet:reduceMotion,visibility:warnings.opacity(at:origin,radius:radius))
                pools+=1
            }
            guard t<StatusPulseArt.lifetime,used<5,
                  visible.contains(origin) || pulse.targetPoints.contains(where:{ visible.contains(project($0)) })
            else {continue}
            // In a chain kill keep only one bloom per nearby group, while
            // retaining transfers to other machines.
            let close = occupied.contains { abs($0.x-origin.x)<17 && abs($0.y-origin.y)<14 }
            if close && pulse.targetPoints.isEmpty { continue }
            if reactions.count==used {
                let art=ReactionFlash()
                art.zPosition=0.54
                addChild(art)
                reactions.append(art)
            }
            let coverage=warnings.opacity(at:origin,radius:min(43,CGFloat(pulse.radius)))
            reactions[used].paint(pulse,time:now,floor:groundScale,near:pilot.contains(origin),
                                  quiet:reduceMotion,crowded:used>1 || close,
                                  visibility:coverage*(close ? 0.6:1))
            occupied.append(origin)
            used+=1
        }
        for item in reactions.dropFirst(used) { item.isHidden=true }
        for item in slag.dropFirst(pools) { item.isHidden=true }
    }

    private func project(_ point: Vector2) -> CGPoint {
        CGPoint(x: point.x, y: CGFloat(point.y) * groundScale)
    }

    private func renderHammerFissures(_ telegraphs: [TelegraphState], strikeOrigin: CGPoint?, at time: Double, viewport: CGRect,
                                       reduceMotion: Bool, frost: Bool) {
        let impacts = telegraphs.filter { $0.kind == .hammerFissure && $0.isActive }
        defer { activeHammerFissures = Set(impacts.map(\.id)) }
        guard !reduceMotion else { return }
        for impact in impacts where !activeHammerFissures.contains(impact.id) {
            guard case let .circle(center, radius) = impact.shape else { continue }
            let origin = project(center), reach = CGFloat(radius)
            guard viewport.insetBy(dx: -reach, dy: -reach * groundScale).contains(origin) else { continue }
            // The projected wrist can sit outside the first footprint. Keep its
            // brief metallic sparks separate from the ground wave in each circle.
            if radius > 60, let strikeOrigin {
                addShards(at: strikeOrigin, now: time, tint: .iskra(frost ? 0xD5F9FF : 0xFFE0A4),
                          count: 3, spread: 11, duration: 0.12, salt: impact.id, layer: 21)
            }
            // Travel from 32% to 84% of the gameplay radius. The broken crest
            // settles before the 0.20 s impact ends, below every actor.
            let crest = segmentedRing(radius: reach, divisions: frost ? 6 : 4, opening: 0.48)
            add(.hammerCrest(crest), at: origin, now: time, duration: 0.17,
                tint: .iskra(frost ? 0xBCEEFF : 0xFFC17A), width: 5, layer: 1)
        }
    }

    private func renderAssemblyCharge(_ state: ChassisAssembly?, focus: CGPoint?, ground: CGPoint,
                                      viewport: CGRect, reduceMotion: Bool) {
        guard let state, state.kind == .form, !state.compact, !reduceMotion,
              state.elapsed > 0.3, state.elapsed < state.commitTime,
              viewport.insetBy(dx: -192, dy: -144).contains(ground) else {
            assemblyChargeArt?.container.isHidden = true
            return
        }
        let art = assemblyChargeArt ?? makeAssemblyChargeArt()
        let time = state.elapsed
        let focus = focus ?? CGPoint(x: ground.x, y: ground.y + 32)
        let tick = Int(time * 60)
        let paths = art.grains.map { _ in CGMutablePath() }
        // The dust gathers for 0.55 s, using the authored 110–190 point spawn radius and inward speed.
        for spawn in max(18, tick - 32)...tick {
            let age = time - Double(spawn) / 60
            let u = Self.assemblyNoise(spawn, state.id, 3)
            let angle: CGFloat = u * 2 * .pi
            let inward = CGFloat(1 - 8 * (1 - exp(-0.2 * age)))
            let radius = (110 + Self.assemblyNoise(spawn, state.id, 7) * 80) * inward
            let blend = CGFloat(min(1, age / 0.55))
            let size = 1.2 + 2.8 * (1 - blend) * Self.assemblyNoise(spawn, state.id, 11)
            let direction = CGPoint(x: cos(angle), y: sin(angle) * groundScale)
            let point = CGPoint(x: focus.x + direction.x * radius, y: focus.y + direction.y * radius)
            let path = paths[spawn % paths.count]
            path.move(to: CGPoint(x: point.x + direction.x * size * 2.2, y: point.y + direction.y * size * 2.2))
            path.addLine(to: CGPoint(x: point.x + direction.y * size, y: point.y - direction.x * size))
            path.addLine(to: CGPoint(x: point.x - direction.x * size, y: point.y - direction.y * size))
            path.addLine(to: CGPoint(x: point.x - direction.y * size, y: point.y + direction.x * size))
            path.closeSubpath()
        }
        let gain = min(1, (time - 0.3) / 0.16)
        for (index, node) in art.grains.enumerated() {
            node.path = paths[index]
            node.alpha = CGFloat(gain * 0.78)
        }

        let interval = 0.13
        let beat = Int((time - 0.3) / interval)
        let age = time - 0.3 - Double(beat) * interval
        let fade = CGFloat(1 - 0.72 * age / interval) * CGFloat(gain)
        let path = CGMutablePath()
        for side in [-1, 1] {
            let spread = 38 + 28 * Self.assemblyNoise(beat, state.id, 13 + side)
            let height = 88 + 31 * Self.assemblyNoise(beat, state.id, 19 + side)
            let start = CGPoint(x: ground.x + CGFloat(side) * spread, y: ground.y + height * groundScale)
            path.move(to: start)
            for piece in 1...4 {
                let u = CGFloat(piece) / 5
                let offset = (Self.assemblyNoise(piece * side, beat, state.id) * 2 - 1) * 12
                path.addLine(to: CGPoint(x: start.x + (focus.x - start.x) * u + offset,
                                         y: start.y + (focus.y - start.y) * u))
            }
            path.addLine(to: focus)
        }
        art.sheath.path = path
        art.keyline.path = path
        art.sheath.alpha = fade * 0.4
        art.keyline.alpha = fade * 0.95
        art.container.isHidden = false
    }

    private func makeAssemblyChargeArt() -> AssemblyChargeArt {
        let container = SKNode()
        container.zPosition = BattleAssemblyLayers.charge
        let grains = [0x46E3FF, 0xB4F7FF, 0x81C4DC, 0xEAF6FF].map { tint in
            let node = SKShapeNode()
            node.fillColor = .iskra(UInt32(tint))
            node.lineWidth = 0
            node.blendMode = .add
            container.addChild(node)
            return node
        }
        let sheath = SKShapeNode()
        sheath.strokeColor = .iskra(0x46E3FF)
        sheath.lineWidth = 3.8
        let keyline = SKShapeNode()
        keyline.strokeColor = .iskra(0xEAF6FF)
        keyline.lineWidth = 1.4
        for stroke in [sheath, keyline] {
            stroke.blendMode = .add
            stroke.lineJoin = .round
            stroke.lineCap = .round
            container.addChild(stroke)
        }
        addChild(container)
        let art = AssemblyChargeArt(container: container, grains: grains, sheath: sheath, keyline: keyline)
        assemblyChargeArt = art
        return art
    }

    private static func assemblyNoise(_ x: Int, _ y: Int, _ seed: Int) -> CGFloat {
        let a = UInt32(truncatingIfNeeded: x) &* 374_761_393
        let b = UInt32(truncatingIfNeeded: y) &* 668_265_263
        let c = (UInt32(truncatingIfNeeded: seed) &+ 1013) &* 1_442_695_041
        let bits = a ^ b ^ c
        let mixed = (bits ^ (bits >> 13)) &* 1_274_126_177
        return CGFloat(Double(mixed ^ (mixed >> 16)) / 4_294_967_296)
    }

    private func renderAssemblyCommit(_ commit: ChassisAssemblyCommit?, anchor: CGPoint?, time: Double,
                                      viewport: CGRect, reduceMotion: Bool) {
        guard let commit else {
            assemblyGroundGlow?.isHidden = true
            assemblyLockArt?.container.isHidden = true
            return
        }
        let age = time - commit.visualTime
        let origin = project(commit.position)
        let isForm = commit.kind == .form
        let compact = commit.compact || reduceMotion
        let socket = anchor ?? origin
        var focus = anchor ?? (isForm ? CGPoint(x: origin.x, y: origin.y + 30) : origin)
        if case .module(.head) = commit.kind { focus.y -= 5.2 }
        let accent = UIColor.iskra(isForm ? 0xC5F8FF : 0x78E5FD)
        renderAssemblyLock(at: focus, age: age, isForm: isForm, tint: accent,
                           visible: !compact && viewport.insetBy(dx: -46, dy: -46).contains(focus))
        let glowRadius: CGFloat = isForm ? 246 : 110
        renderAssemblyGlow(at: origin, radius: glowRadius, age: age, isForm: isForm,
                           visible: !compact && viewport.insetBy(dx: -glowRadius, dy: -glowRadius * groundScale).contains(origin))
        guard commit.id > lastAssemblyCommit, age >= 0 else { return }
        lastAssemblyCommit = commit.id
        let reach: CGFloat = compact ? (isForm ? 76 : 38) : (isForm ? 250 : 116)
        let center = isForm ? origin : socket
        guard age < 0.9, viewport.insetBy(dx: -reach, dy: -reach * groundScale).contains(center) else { return }

        let cyan = UIColor.iskra(0x65DAF9)
        // The socket itself supplies the contact. Leave the intake and the
        // new silhouette uncovered. Full and compact bursts both end before
        // the player resumes control.
        if reduceMotion {
            let radius: CGFloat = isForm ? 45 : 17
            assemblyRing(at: center, from: radius, to: radius, duration: 0.14,
                         tint: cyan, width: 1.25, time: commit.visualTime)
        } else if isForm {
            assemblyRing(at: origin, from: 12, to: compact ? 76 : 148, duration: compact ? 0.26 : 0.54,
                         tint: cyan, width: 2, time: commit.visualTime)
            if !compact {
                assemblyRing(at: origin, from: 19, to: 242, duration: 0.78, tint: accent, width: 1.4,
                             time: commit.visualTime, flourish: true)
                let raised = CGPoint(x: origin.x, y: origin.y + 8 * groundScale)
                addShards(at: raised, now: commit.visualTime, tint: cyan, count: 16, spread: 99,
                          duration: 0.72, salt: commit.id, layer: BattleAssemblyLayers.fragments)
                for index in 0..<18 {
                    let salt = (commit.id % 17 + 7 * index) % 17
                    let heading = Double(index) * 2 * .pi / 18 + Double(salt) * 0.012
                    let speed = 398 * (0.4 + 0.7 * Double((salt * 11) % 17) / 16)
                    let duration = 0.58 * (0.6 + 0.6 * Double((salt * 5) % 17) / 16)
                    spark(at: raised, heading: heading, speed: speed, time: commit.visualTime,
                          duration: duration, tint: accent, layer: BattleAssemblyLayers.fragments)
                }
            }
        } else {
            // The coupling discharges at the socket, the shock front expands
            // on the floor. A second wave at helmet height obscures the rig.
            assemblyRing(at: origin, from: 12, to: compact ? 34 : 92, duration: compact ? 0.21 : 0.52,
                         tint: cyan, width: compact ? 0.66 : 0.95, time: commit.visualTime)
            if !compact {
                addShards(at: focus, now: commit.visualTime, tint: accent, count: 6, spread: 27,
                          duration: 0.29, salt: commit.id, layer: BattleAssemblyLayers.fragments)
            }
        }
    }

    private func renderAssemblyLock(at point: CGPoint, age: Double, isForm: Bool, tint: UIColor, visible: Bool) {
        let duration = isForm ? 0.20 : 0.14
        guard visible, age >= 0, age < duration else {
            assemblyLockArt?.container.isHidden = true
            return
        }
        let art = assemblyLockArt ?? makeAssemblyLockArt()
        let progress = CGFloat(age / duration)
        let fade = 1 - progress
        let radius: CGFloat = isForm ? 12 : 7
        art.container.position = point
        art.container.isHidden = false
        art.halo.size = CGSize(width: radius * (1.45 + progress), height: radius * (1.06 + progress * 0.7))
        art.halo.color = tint
        art.halo.alpha = 0.48 * fade * fade
        art.rays.xScale = radius * (0.46 + 0.69 * progress)
        art.rays.yScale = radius * (0.12 + 0.18 * fade)
        art.rays.alpha = fade * 0.78
        art.core.xScale = radius * (0.25 + 0.18 * fade)
        art.core.yScale = radius * (0.10 + 0.13 * fade)
        art.core.alpha = fade
    }

    private func makeAssemblyLockArt() -> AssemblyLockArt {
        let container = SKNode()
        container.zPosition = BattleAssemblyLayers.contact
        let halo = SKSpriteNode(texture: Self.assemblyLightTexture)
        halo.colorBlendFactor = 1
        halo.blendMode = .add
        container.addChild(halo)
        let rays = SKShapeNode(path: Self.starPath)
        rays.fillColor = .iskra(0xC9F7FF)
        rays.lineWidth = 0
        rays.zRotation = 0
        rays.zPosition = 1
        rays.blendMode = .add
        container.addChild(rays)
        let core = SKShapeNode(path: Self.starPath)
        core.fillColor = .white
        core.lineWidth = 0
        core.zPosition = 2
        core.blendMode = .add
        container.addChild(core)
        addChild(container)
        let art = AssemblyLockArt(container: container, halo: halo, rays: rays, core: core)
        assemblyLockArt = art
        return art
    }

    private func renderAssemblyGlow(at point: CGPoint, radius: CGFloat, age: Double, isForm: Bool, visible: Bool) {
        let duration = 0.3
        guard visible, age >= 0, age < duration else {
            assemblyGroundGlow?.isHidden = true
            return
        }
        let glow: SKSpriteNode
        if let existing = assemblyGroundGlow {
            glow = existing
        } else {
            glow = SKSpriteNode(texture: Self.assemblyLightTexture)
            glow.blendMode = .add
            glow.colorBlendFactor = 1
            glow.zPosition = 0
            assemblyGroundGlow = glow
            addChild(glow)
        }
        glow.size = CGSize(width: 2 * radius, height: 2 * radius * groundScale)
        glow.position = point
        glow.color = isForm ? .iskra(0xA9E8FA) : .iskra(0x46E3FF)
        glow.alpha = CGFloat((isForm ? 0.54 : 0.36) * (1 - age / duration))
        glow.isHidden = false
    }

    private func assemblyRing(at point: CGPoint, from: CGFloat, to: CGFloat, duration: Double,
                              tint: UIColor, width: CGFloat, time: Double, flourish: Bool = false) {
        add(.assemblyRing(start: from, finish: to, width: width, flourish: flourish), at: point,
            now: time, duration: duration, tint: tint, width: width, layer: BattleAssemblyLayers.wave)
    }

    private func renderPhaseBlink(_ split: PhaseBlinkSplit?, heroAt: CGPoint, time: Double,
                                  viewport: CGRect, reduceMotion: Bool, canEmit: Bool) {
        let previous = activePhaseBlink
        activePhaseBlink = split?.startedAt
        guard activePhaseBlink != previous, canEmit, !reduceMotion else { return }
        if let split {
            let origin = project(split.origin)
            if viewport.insetBy(dx: -50, dy: -50).contains(origin) {
                addShards(at: origin, now: time, tint: .iskra(0xBFF6FF), count: 6, spread: 49,
                          duration: 0.35, salt: 5)
            }
        } else if viewport.insetBy(dx: -86, dy: -86).contains(heroAt) {
            ring(at: heroAt, now: time, from: 4, to: 64, duration: 0.30, tint: .iskra(0xEAF6FF), width: 2.5)
            addShards(at: heroAt, now: time, tint: .iskra(0xBFF6FF), count: 12, spread: 84,
                      duration: 0.35, salt: 11)
        }
    }

    private func segmentedRing(radius: CGFloat, divisions: Int, opening: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let angle = 2 * CGFloat.pi / CGFloat(divisions)
        for index in 0..<divisions {
            let start = CGFloat(index) * angle + angle * opening * 0.5
            for step in 0...5 {
                let theta = start + angle * (1 - opening) * CGFloat(step) / 5
                let point = CGPoint(x: cos(theta) * radius, y: sin(theta) * radius * groundScale)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }

    private func outline(_ path: CGPath, at point: CGPoint, now: Double, duration: Double, tint: UIColor,
                         width: CGFloat, expansion: CGFloat = 0, persistent: Bool = false) {
        add(.contour(path, expansion: expansion, persistent: persistent), at: point, now: now,
            duration: duration, tint: tint, width: width, layer: persistent ? 1 : 24)
    }

    private func recycleBursts(at time: Double, removeShards: Bool) {
        for index in active.indices.reversed() {
            let effect = active[index]
            if time - effect.start >= effect.duration || (removeShards && effect.art.isDecorative) {
                effect.node.removeFromParent()
                if pool.count < 90 { pool.append(effect.node) }
                active.remove(at: index)
            }
        }
    }

    func footfall(at point: CGPoint, time: Double) {
        ring(at: point, now: time, from: 1.5, to: 9, duration: 0.32, tint: Self.plasma, width: 1)
    }

    private func renderOrbitalTrails(_ drones: [OrbitalPose], around center: CGPoint, reduceMotion: Bool) {
        if drones.isEmpty || reduceMotion {
            for ring in orbitalTrails { for node in ring { node.isHidden = true } }
            return
        }
        let paths = (0..<2).map { _ in (0..<3).map { _ in CGMutablePath() } }
        for drone in drones {
            let x = drone.ground.x - center.x
            let y = (drone.ground.y - center.y) / groundScale
            let radius = hypot(x, y)
            let angle = atan2(y, x)
            let orbit = drone.isOverdriven ? 1 : 0
            for segment in 0..<3 {
                let path = paths[orbit][segment]
                if let heading = drone.wingBearing, let tail = drone.engine {
                    // A fixed wing leaves a short jet along its engine, never
                    // a false circular path around the pilot.
                    let back:CGFloat=CGFloat(3-segment)*4.8
                    let dir = CGPoint(x:cos(heading),y:sin(heading)*groundScale)
                    path.move(to:CGPoint(x:tail.x-dir.x*back,y:tail.y-dir.y*back))
                    path.addLine(to:CGPoint(x:tail.x-dir.x*(back-4.8),y:tail.y-dir.y*(back-4.8)))
                    continue
                }
                for sample in 0...5 {
                    let phase = angle + drone.turn * (-0.62 + CGFloat(segment) * 0.19 + CGFloat(sample) * 0.034)
                    let point = CGPoint(x: center.x + cos(phase) * radius,
                                        y: center.y + sin(phase) * radius * groundScale + drone.lift)
                    if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
        }
        for orbit in 0..<2 {
            for segment in 0..<3 {
                let node = orbitalTrails[orbit][segment]
                node.path = paths[orbit][segment]
                node.isHidden = false
            }
        }
    }

    private func animate(_ effect: Burst, progress: CGFloat) {
        let remaining = 1 - progress
        let node = effect.node
        switch effect.art {
        case let .ring(start, finish):
            let radius = start + (finish - start) * (1 - remaining * remaining)
            let halfHeight = radius * groundScale
            node.path = CGPath(ellipseIn: CGRect(x: -radius, y: -halfHeight, width: radius * 2, height: halfHeight * 2), transform: nil)
            node.alpha = remaining * remaining * 0.86
        case .spiderTakeoff:
            let radius = 6 + 30 * (1 - remaining * remaining * remaining)
            let halfHeight = radius * groundScale
            node.path = CGPath(ellipseIn: CGRect(x: -radius, y: -halfHeight, width: radius * 2, height: halfHeight * 2), transform: nil)
            node.alpha = remaining * 0.9
            node.lineWidth = 2 * (1 - progress * 0.6)
        case let .assemblyRing(start, finish, width, _):
            let radius = start + (finish - start) * (1 - remaining * remaining * remaining)
            let halfHeight = radius * groundScale
            node.path = CGPath(ellipseIn: CGRect(x: -radius, y: -halfHeight, width: radius * 2, height: halfHeight * 2), transform: nil)
            node.alpha = remaining * remaining * 0.67
            node.lineWidth = width * (1 - progress * 0.48)
        case let .star(radius):
            node.setScale(radius * (0.50 + 0.50 * remaining))
            node.alpha = remaining * 0.98
        case let .shard(length, angle, travel, reverse):
            let distance = travel * (reverse ? remaining * remaining : 1 - remaining * remaining)
            node.position = CGPoint(x: effect.origin.x + cos(angle) * distance,
                                    y: effect.origin.y + sin(angle) * distance * groundScale)
            node.xScale = length * (0.33 + 0.67 * remaining)
            node.alpha = remaining * (reverse ? 0.6 : 0.92)
        case let .spark(velocity):
            let drag = exp(-4 * progress * CGFloat(effect.duration))
            let distance = (1 - drag) / 4
            node.position = CGPoint(x: effect.origin.x + velocity.x * distance,
                                    y: effect.origin.y + velocity.y * distance)
            node.xScale = hypot(velocity.x, velocity.y) * drag * 0.035
            node.alpha = CGFloat(min(3, Int(remaining * 4)) + 1) / 4
        case let .smoke(radius, velocity):
            let elapsed = progress * CGFloat(effect.duration)
            let distance = (1 - exp(-2 * elapsed)) / 2
            node.position = CGPoint(x: effect.origin.x + velocity.x * distance,
                                    y: effect.origin.y + velocity.y * distance)
            node.setScale(radius + 14 * elapsed)
            node.alpha = remaining * CGFloat(effect.duration / 1.1) * 0.5
        case .rustHiveDeparture:
            node.alpha = remaining * remaining * 0.92
            node.lineWidth = 0.72 * (0.55 + 0.45 * remaining)
        case .hammerCrest:
            node.setScale(0.84 - 0.52 * remaining * remaining)
            node.alpha = 0.90 * remaining
        case let .contour(_, expansion, persistent):
            node.setScale(1 + expansion * (1 - remaining * remaining))
            node.alpha = persistent ? min(1, remaining * 5) : remaining * 0.98
        }
    }

    private func ring(at point: CGPoint, now: Double, from: CGFloat, to: CGFloat, duration: Double, tint: UIColor, width: CGFloat) {
        add(.ring(from, to), at: point, now: now, duration: duration, tint: tint, width: width, layer: 0)
    }

    private func star(at point: CGPoint, now: Double, radius: CGFloat, tint: UIColor, duration: Double) {
        add(.star(radius), at: point, now: now, duration: duration, tint: tint, width: 0, layer: 31)
    }

    private func ventOverdrive(at point: CGPoint, now: Double) {
        let tint = UIColor.iskra(0xc8ccd6)
        let count = 14
        for index in 0..<count {
            let angle = CGFloat(index) * (2 * .pi / CGFloat(count))
            let speed = 10 + CGFloat(index * 13 % 31)
            let position = CGPoint(x: point.x + CGFloat(index * 7 % 17 - 8) * 0.5,
                                   y: point.y + CGFloat(index * 11 % 17 - 8) * 0.5)
            let velocity = CGPoint(x: cos(angle) * speed, y: sin(angle) * speed + 10)
            let radius = 7 + CGFloat(index * 13 % count) * 6 / CGFloat(count - 1)
            let lifetime = 0.5 + Double(index * 11 % count) * 0.6 / Double(count - 1)
            add(.smoke(radius: radius, velocity: velocity), at: position, now: now,
                duration: lifetime, tint: tint, width: 0, layer: 1)
        }
    }

    private func shardReach(spread: CGFloat) -> CGFloat {
        // The unit shard path and its stroke are scaled by the fragment's length.
        let longest = CGFloat(Self.shardBaseLength + Self.shardLengthVariants - 1)
        return spread * max(1, groundScale) + longest * (1 + Self.shardLineWidth / 2)
    }

    private func addShards(at point: CGPoint, now: Double, tint: UIColor, count: Int, spread: CGFloat,
                           duration: Double, salt: Int, reverse: Bool = false, angle: CGFloat? = nil, layer: CGFloat = 25) {
        for index in 0..<count {
            let turn = CGFloat(index) / CGFloat(count) * 2 * .pi + CGFloat(salt % 19) * 0.33
            let direction = angle.map { $0 + (CGFloat(index) - CGFloat(count - 1) / 2) * 0.52 } ?? turn
            let distance = spread * (0.45 + 0.55 * CGFloat((index * 17 + salt % 23) % 23) / 22)
            let length = CGFloat(Self.shardBaseLength + (index * 11 + salt % Self.shardLengthVariants) % Self.shardLengthVariants)
            add(.shard(length: length, angle: direction, travel: distance, reverse: reverse),
                at: point, now: now, duration: duration, tint: tint, width: Self.shardLineWidth, layer: layer)
        }
    }

    private func hiveLaunchSparks(at mouth: CGPoint, heading: Double, time: Double, id: Int) {
        let outward = atan2(sin(heading) * sin(0.42), cos(heading))
        // The source emits three short sparks within a .55-radian fan from the projected hatch mouth.
        for index in 0..<3 {
            let salt = (id % 17 + 7 * index) % 17
            let angle = outward + Double(index - 1) * 0.38 + Double(salt - 8) * 0.014
            let speed = 95 * (0.4 + 0.7 * Double((salt * 11) % 17) / 16)
            spark(at: mouth, heading: angle, speed: speed, time: time, duration: 0.22, tint: .iskra(0xFFD27E))
        }
    }

    private func rustHiveDeparture(from mouth: CGPoint, to hull: CGPoint, at time: Double, viewport: CGRect) {
        let dx = hull.x - mouth.x, dy = hull.y - mouth.y
        let length = hypot(dx, dy)
        let bounds = CGRect(x: min(mouth.x, hull.x), y: min(mouth.y, hull.y), width: abs(dx), height: abs(dy))
        guard length > 4, bounds.insetBy(dx: -4, dy: -4).intersects(viewport) else { return }
        let forward = CGPoint(x: dx / length, y: dy / length)
        let path = CGMutablePath()
        func point(_ travel: CGFloat, _ width: CGFloat = 0) -> CGPoint {
            CGPoint(x: forward.x * travel - forward.y * width, y: forward.y * travel + forward.x * width)
        }
        func facet(from start: CGFloat, through shoulder: CGFloat, to end: CGPoint, halfWidth: CGFloat) {
            path.move(to: point(start))
            path.addLine(to: point(shoulder, halfWidth))
            path.addLine(to: end)
            path.addLine(to: point(shoulder, -halfWidth))
            path.closeSubpath()
        }
        facet(from: -3.2, through: 0, to: point(3.2), halfWidth: 2.45)
        facet(from: length * 0.20, through: length * 0.30, to: point(length * 0.56), halfWidth: 1.5)
        facet(from: length * 0.65, through: length * 0.73, to: CGPoint(x: dx, y: dy), halfWidth: 0.85)
        add(.rustHiveDeparture(path), at: mouth, now: time, duration: Self.hiveDepartureDuration,
            tint: .iskra(0xFFE0A4), width: 0.72, layer: 25, fill: .iskra(0xFFAB54))
    }

    private func tetherBreakSparks(at point: CGPoint, heading: Double, time: Double, id: Int) {
        for index in 0..<6 {
            let salt = (id % 17 + 7 * index) % 17
            let angle = heading + Double(index) * .pi / 3 + Double(salt - 8) * 0.024
            let speed = 117 * (0.4 + 0.7 * Double((salt * 11) % 17) / 16)
            let duration = 0.35 * (0.6 + 0.6 * Double((salt * 5) % 17) / 16)
            spark(at: point, heading: angle, speed: speed, time: time, duration: duration, tint: Self.tetherLime)
        }
    }

    private func spark(at point: CGPoint, heading: Double, speed: Double, time: Double, duration: Double, tint: UIColor,
                       layer: CGFloat = 25) {
        let x = CGFloat(cos(heading)), y = CGFloat(sin(heading)) * groundScale
        let velocity = CGPoint(x: x * speed, y: y * speed)
        let width = 1.3 * groundScale / hypot(x, y)
        add(.spark(velocity: velocity), at: point, now: time, duration: duration, tint: tint, width: width, layer: layer)
    }

    private func add(_ art: Artwork, at point: CGPoint, now: Double, duration: Double,
                     tint: UIColor, width: CGFloat, layer: CGFloat, fill: UIColor = .clear) {
        // Keep capacity for hit flashes, reassembly and boss defeat even in dense fights.
        guard active.count < (art.isDecorative ? 96 : 144) else { return }
        let node = pool.popLast() ?? SKShapeNode()
        node.name = nil
        node.position = point
        node.zPosition = layer
        node.setScale(1)
        node.zRotation = 0
        node.lineWidth = width
        node.strokeColor = tint
        node.fillColor = fill
        node.glowWidth = 0
        node.blendMode = .alpha
        node.lineCap = .butt
        switch art {
        case .ring, .spiderTakeoff:
            break
        case .assemblyRing:
            node.blendMode = .add
        case .star:
            node.path = Self.starPath
            node.fillColor = tint
        case let .shard(_, angle, _, _):
            node.path = Self.shardPath
            node.zRotation = atan2(sin(angle) * groundScale, cos(angle))
        case let .spark(velocity):
            node.path = Self.shardPath
            node.zRotation = atan2(velocity.y, velocity.x)
            node.blendMode = .add
            node.lineCap = .round
        case .smoke:
            node.path = Self.smokePath
            node.fillColor = tint
        case let .rustHiveDeparture(path):
            node.name = "rust-hive-departure-trace"
            node.path = path
        case let .hammerCrest(path):
            node.name = "hammer-crest"
            node.path = path
        case let .contour(path, _, _):
            node.path = path
        }
        let burst = Burst(node: node, art: art, start: now, duration: duration, origin: point)
        animate(burst, progress: 0)
        addChild(node)
        active.append(burst)
    }

    private static let starPath: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 1))
        for (x, y) in [(0.23, 0.20), (1.0, 0), (0.23, -0.20), (0, -1.0),
                       (-0.23, -0.20), (-1.0, 0), (-0.23, 0.20)] {
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.closeSubpath()
        return path
    }()

    private static let shardPath: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -1, y: 0))
        path.addLine(to: .zero)
        return path
    }()

    private static let smokePath = CGPath(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2), transform: nil)
}

struct HeroProjection {
    let texture: SKTexture
    let size: CGSize
    let anchor: CGPoint
    let bounds: CGRect
}

@MainActor
final class DashAfterimagePresentation: SKNode {
    private static let capacity = 32
    private static let cyan = UIColor.iskra(0x46E3FF)
    private let groundScale: CGFloat
    private var sprites: [SKSpriteNode] = []

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func render(_ samples: [PlayerDashAfterimage], time: Double, viewport: CGRect, reduceMotion: Bool,
                silhouette: HeroProjection?) {
        guard !reduceMotion, let silhouette else {
            hideSprites(startingAt: 0)
            return
        }
        var visibleCount = 0
        for sample in samples.suffix(Self.capacity) {
            let age = time - sample.startedAt
            // The authored blink emits all six stamps before the first FX update.
            let visibleAge = age + (sample.kind == .phaseBlink ? 1.0 / 60 : 0)
            guard age >= 0, visibleAge < sample.duration else { continue }
            let point = CGPoint(x: sample.position.x, y: sample.position.y * groundScale)
            let bounds = CGRect(x: point.x - silhouette.size.width * silhouette.anchor.x,
                                y: point.y - silhouette.size.height * silhouette.anchor.y,
                                width: silhouette.size.width, height: silhouette.size.height)
            guard viewport.intersects(bounds) else { continue }

            if visibleCount == sprites.count {
                let sprite = SKSpriteNode()
                sprite.color = Self.cyan
                sprite.colorBlendFactor = 1
                sprite.blendMode = .add
                sprites.append(sprite)
                addChild(sprite)
            }
            let sprite = sprites[visibleCount]
            visibleCount += 1
            if sprite.texture !== silhouette.texture {
                sprite.texture = silhouette.texture
                sprite.size = silhouette.size
                sprite.anchorPoint = silhouette.anchor
            }
            sprite.position = point
            sprite.alpha = CGFloat(sample.opacity * (1 - visibleAge / sample.duration))
            sprite.isHidden = false
        }
        hideSprites(startingAt: visibleCount)
    }

    private func hideSprites(startingAt index: Int) {
        for sprite in sprites.dropFirst(index) where !sprite.isHidden {
            sprite.isHidden = true
            sprite.texture = nil
        }
    }
}

/// A single release anchored to the live intake. Charging follows the
/// machine. Once it fires, the pressure front stays at the impact point.
@MainActor
private final class OverdriveArt: SKNode {
    private let bloom = SKSpriteNode(texture:SKTexture(imageNamed:"hive-core-soft-glow"))
    private let arcs = SKShapeNode()
    private let conductor = SKShapeNode()
    private let fins = SKShapeNode()
    private let front = SKShapeNode()
    private let rim = SKShapeNode()
    private let ground: CGFloat
    private var releasedAt: Double?
    private var anchor = CGPoint.zero
    private var lastRadius: CGFloat = 0

    init(groundScale:CGFloat) {
        ground = groundScale
        super.init()
        // The entire release is below the warning edge and every 3D shell.
        zPosition = 0.18
        bloom.color = .iskra(0x7C84FF)
        bloom.colorBlendFactor = 1
        bloom.blendMode = .add
        addChild(bloom)
        for node in [arcs,conductor,fins,front,rim] {
            node.fillColor = .clear
            node.blendMode = .add
            addChild(node)
        }
        arcs.strokeColor = .iskra(0xAE5CFF)
        arcs.lineWidth = 3.4
        conductor.strokeColor = .iskra(0xE2FCFF)
        conductor.lineWidth = 0.85
        fins.lineWidth = 0
        fins.fillColor = .iskra(0x93CDFF)
        front.strokeColor = .iskra(0xB7F6FF)
        rim.strokeColor = .iskra(0xC184FF)
        rim.lineWidth = 1
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func apply(intro:Double?, active:Bool, time:Double, hero:CGPoint, sockets:[String:CGPoint],
               quiet:Bool, coverage:GroundWarningCoverage) {
        let age:Double
        if let intro {
            age = intro - DrivePulse.warmup
            if age < 0 {
                releasedAt = nil
                anchor = hero
            } else if releasedAt == nil {
                releasedAt = time-age
                anchor = hero
            }
        } else if let start = releasedAt, active {
            age = time - start
        } else {
            releasedAt = nil
            isHidden = true
            return
        }
        guard let pulse = DrivePulse(age:age, quiet:quiet) else {
            isHidden = true
            return
        }
        isHidden = false
        let strength = CGFloat(pulse.energy)
        let radius = CGFloat(pulse.radius)
        let charging = age < 0
        let source = sockets["reactor"] ?? CGPoint(x:hero.x,y:hero.y+25)
        let signal = coverage.opacity(at:anchor,radius:36)
        let gain = 0.49+signal*0.51
        let activeWave = CGFloat(pulse.wave)
        func reach(_ angle:Double, _ distance:Double) -> CGPoint {
            CGPoint(x:anchor.x+CGFloat(cos(angle)*distance), y:anchor.y+ground*CGFloat(sin(angle)*distance))
        }
        func ellipse(_ distance: CGFloat) -> CGPath {
            CGPath(ellipseIn:CGRect(x:anchor.x-distance,y:anchor.y-ground*distance,
                                     width:distance*2,height:ground*distance*2),transform:nil)
        }
        bloom.position = charging ? source : anchor
        let span = charging ? 85+strength*60 : 134+radius*activeWave
        bloom.size = CGSize(width:span,height:span*(charging ? 0.83:ground))
        bloom.alpha = (quiet ? 0.19 : 0.66)*strength*gain
        front.isHidden = charging
        rim.isHidden = charging || quiet
        if !charging {
            // The outside contact flashes once, neither expanding after
            // the damage nor suggesting the hazard persists.
            if rim.isHidden == false, lastRadius == 0 || lastRadius != radius || activeWave < 0.38 {
                rim.path = ellipse(radius)
                lastRadius = radius
            }
            rim.alpha = max(0,0.58-activeWave*0.94)*gain
            front.path = ellipse(CGFloat(pulse.crest))
            front.lineWidth = quiet ? 1:1.75-0.8*activeWave
            front.alpha = strength*gain*(quiet ? 0.42:0.76)
        } else {
            lastRadius = 0
        }
        for item in [conductor,arcs,fins] { item.isHidden = quiet }
        guard !quiet else { return }
        let line = CGMutablePath(), fringe = CGMutablePath(), facets = CGMutablePath()
        let count = charging ? 6:11
        for i in 0..<count {
            guard let vane = pulse.stroke(index:i,blades:count) else { continue }
            let a = vane.angle, n = vane.nose
            if charging {
                // All intake filaments terminate at the real rotor. A narrow
                // luminous front travels down a dim, continuous curved path.
                let stagger = 0.11*Double((i%5)*3%5)/4
                let t = min(1,max(0,(pulse.charge-stagger)/(1-stagger)))
                let extent = vane.tail*(i.isMultiple(of:2) ? 0.97:0.76)
                let pitch = a - 0.65
                func feed(_ k: Double, _ offset: Double = 0) -> CGPoint {
                    let distance = extent*(1-k)
                    let heading = pitch + k*0.88
                    return CGPoint(x:source.x+cos(heading)*distance-sin(heading)*offset,
                                   y:source.y+(sin(heading)*distance+cos(heading)*offset)*ground)
                }
                let span = max(0.1,min(1,extent/75))
                var path: [CGPoint] = []
                for j in 0...10 {
                    let u = Double(j)*0.1
                    let shake = (j == 0 || j == 10) ? 0 : (sin(Double(17*j+i*9)+t*8)*3.1*span)
                    path.append(feed(u,shake))
                }
                let head = min(1,0.12+t*1.14)
                let tail = max(0,head-0.18-0.32*t)
                func onCurve(_ v:Double) -> CGPoint {
                    let b = min(9,Int(v*10))
                    let u = v*10-Double(b)
                    let p = path[b], q = path[b+1]
                    return CGPoint(x:p.x+(q.x-p.x)*u,y:p.y+(q.y-p.y)*u)
                }
                fringe.addLines(between:path)
                line.move(to:onCurve(tail))
                for j in 1...9 where Double(j)*0.1 > tail && Double(j)*0.1 < head {
                    line.addLine(to:path[j])
                }
                line.addLine(to:onCurve(head))
                let flare = 2.45*span*vane.opacity
                let peak = max(0,head-0.093)
                facets.addLines(between:[feed(tail),feed(peak,flare),onCurve(head),feed(peak,-flare)])
                facets.closeSubpath()
                continue
            }
            let start = reach(a-0.082,vane.tail)
            let tip = reach(a,n)
            let mid = reach(a-0.064, (vane.tail+n)*0.51)
            let wire = DischargeArt(start:start, end:tip, seed:i+36, progress:activeWave,
                                    strength:0.63,quiet:false,crowded:true)
            if wire.conductor.count > 1 {
                line.addLines(between:wire.conductor)
                fringe.addLines(between:wire.conductor)
                for twig in wire.forks { fringe.addLines(between:twig) }
            }
            let w = CGFloat(vane.opacity) * 2.55
            let tangent = CGPoint(x:-CGFloat(sin(a))*w, y:CGFloat(cos(a))*w*ground)
            facets.addLines(between:[start,CGPoint(x:mid.x+tangent.x,y:mid.y+tangent.y),
                                     tip,CGPoint(x:mid.x-tangent.x,y:mid.y-tangent.y)])
            facets.closeSubpath()
        }
        if charging, strength > 0.28 {
            // Fork only between real attachments. The mesh itself masks
            // the section which passes through the body.
            let ports = ["bearing_shL","bearing_shR","waist"]
            for (i,key) in ports.enumerated() {
                guard let end = sockets[key] else { continue }
                let wire = DischargeArt(start:source,end:end,seed:i+102,progress:strength*0.94,
                                        strength:1,quiet:false,crowded:true)
                if wire.conductor.count > 1 {
                    line.addLines(between:wire.conductor)
                    fringe.addLines(between:wire.conductor)
                }
            }
        }
        let hot = charging ? sin(CGFloat(pulse.charge)*CGFloat.pi*0.83) : strength*(1-0.7*activeWave)
        arcs.path = fringe
        arcs.lineWidth = charging ? 1.44 : 3.4
        arcs.alpha = (charging ? 0.55:0.48)*gain*hot
        conductor.path = line
        conductor.alpha = hot*gain
        fins.path = facets
        fins.alpha = (charging ? 0.68:0.54)*hot*gain
    }
}
