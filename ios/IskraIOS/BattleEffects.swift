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
    }

    struct DriveIntakeAnchor {
        let core: CGPoint
        let relativeDepth: CGFloat
        let zoom: CGFloat
    }

    private enum BossRuptureKind: Equatable { case seal, core, floor, vent }

    private enum Artwork {
        case ring(CGFloat, CGFloat)
        case dashRing(CGFloat, CGFloat)
        case drivePulse(CGPath, endScale: CGFloat, line: CGFloat, peak: CGFloat)
        case spiderTakeoff
        case assemblyRing(start: CGFloat, finish: CGFloat, width: CGFloat, flourish: Bool)
        case star(CGFloat)
        case shard(length: CGFloat, angle: CGFloat, travel: CGFloat, reverse: Bool)
        case spark(velocity: CGPoint)
        case smoke(radius: CGFloat, velocity: CGPoint)
        case rustHiveDeparture(CGPath)
        case hammerCrest(CGPath, telegraphID: Int, moving: Bool)
        case matriarchContact(CGPath, recoil: Bool)
        case contour(CGPath, expansion: CGFloat, persistent: Bool)
        case bossRupture(CGPath, kind: BossRuptureKind)

        var isMovingDrivePulse: Bool {
            if case let .drivePulse(_, endScale, _, _) = self { return endScale > 1 }
            return false
        }

        var isDecorative: Bool {
            switch self {
            case .shard, .spark, .smoke, .rustHiveDeparture: true
            case .hammerCrest(_, _, let moving): moving
            case .assemblyRing(_, _, _, let flourish): flourish
            case .matriarchContact(_, let recoil): recoil
            case .bossRupture(_, let kind): kind != .seal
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
    private static let matriarchContactDuration = 0.28
    // The ordinary wingdrone atlas locates its hull at 73% of a four-radius sprite, above the 27% ground anchor.
    private static let wingdroneDepartureLift = CGFloat(EnemyKind.wingdrone.data.radius * 4 * (0.73 - 0.27))
    private static let assemblyDepth: CGFloat = 79
    private static let assemblyLightTexture = SKTexture(imageNamed: "hive-core-soft-glow")
    private static let dashRingDivisions = 64
    private static let dashRingSteps = (0...dashRingDivisions).map { index -> (edge: CGPoint, middle: CGPoint) in
        let step = 2 * CGFloat.pi / CGFloat(dashRingDivisions)
        let angle = CGFloat(index) * step
        let middle = angle + step * 0.5
        return (CGPoint(x: cos(angle), y: sin(angle)), CGPoint(x: cos(middle), y: sin(middle)))
    }
    private let groundScale: CGFloat
    private var active: [Burst] = []
    private var victoryRuptureBursts: [Burst] = []
    private var victoryRuptureID: Int?
    private var lookedUpVictoryRupture = false
    private var pool: [SKShapeNode] = []
    private var lastEvent = -1
    private var lastReactionPulse = -1
    private var shownReactionPools = Set<Int>()
    private var airborneWebGlobs = Set<Int>()
    private var hadProtocolPulse = false
    private var wasInDashPose = false
    private var activePhaseBlink: Double?
    private var lastAssemblyCommit = -1
    private var activeHammerFissures: Set<Int> = []
    private var frostDashWarnings: [(center: CGPoint, radius: CGFloat)] = []
    private var frostDashGap: CGFloat = 0
    private var dashClipBudget = 2
    private var hammerRoute: (ids: Set<Int>, angle: CGFloat)?
    private var hammerNextCue: SKShapeNode?
    private var assemblyGroundGlow: SKSpriteNode?
    private var assemblyChargeArt: AssemblyChargeArt?
    private var assemblyLockArt: AssemblyLockArt?
    private var lastSpiderTakeoff: Double?
    private var lastSpiderTouchdown: Double?
    private var landedAsSpider = false
    private var wasOverdriven = false
    private var driveIntake: (back: SKShapeNode, front: SKShapeNode)?
    private var bossLock: BossLock?
    private var wardenCue: WardenCue?
    private var wardenBeamNodes: (sheath: SKShapeNode, core: SKShapeNode)?
    private struct WardenBeamPathKey: Equatable {
        let startX, startY, endX, endY: UInt64

        init(start: CGPoint, end: CGPoint) {
            startX = Double(start.x).bitPattern
            startY = Double(start.y).bitPattern
            endX = Double(end.x).bitPattern
            endY = Double(end.y).bitPattern
        }
    }

    private var wardenBeamPathKey: WardenBeamPathKey?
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

    func seedRestoredDrivePulse(from snapshot: BattleSnapshot) {
        // An established drive is not a fresh ignition when its scene is rebuilt.
        // Leave the authored reveal route and genuine future entry/exit untouched.
        guard snapshot.overdriveTransitionElapsed == nil else { return }
        wasOverdriven = snapshot.isOverdriven
    }

    func render(snapshot: BattleSnapshot, heroAt: CGPoint, orbitals: [OrbitalPose], viewport: CGRect,
                reduceMotion: Bool, wardenPulseOrigin: CGPoint? = nil, hiveBaySocket: ((Double) -> CGPoint?)? = nil,
                hiveSpiderTetherEnd: CGPoint? = nil,
                phaseBlink: PhaseBlinkSplit? = nil, assemblyAnchor: CGPoint? = nil, hammerUsesFrost: Bool = false,
                hammerTelegraphs: [TelegraphState], hammerStrikeOrigin: CGPoint?, visualTime: Double? = nil,
                bossWreckEventIDs: Set<Int> = [], driveIntakeAnchor: DriveIntakeAnchor? = nil,
                bossVisualSnapshot: BattleSnapshot? = nil) {
        let time = visualTime ?? snapshot.visualTime
        let hammerMarks = hammerTelegraphs.filter { snapshot.result == nil && $0.kind == .hammerFissure }
        let hammerActiveIDs = Set(hammerMarks.lazy.filter(\.isActive).map(\.id))
        // Re-use the exact visible warning snapshot, never a synthesized hitbox.
        frostDashWarnings = hammerUsesFrost ? hammerMarks.prefix(3).compactMap {
            guard case let .circle(center, radius) = $0.shape, radius.isFinite, radius > 0 else { return nil }
            return (center: project(center), radius: CGFloat(radius))
        } : []
        frostDashGap = max(3, viewport.width * 3 / 320) / groundScale
        dashClipBudget = 2
        recycleBursts(at: time, removeShards: reduceMotion, hammerActiveIDs: hammerActiveIDs)
        let bossFrame = snapshot.result == nil ? (bossVisualSnapshot ?? snapshot) : snapshot
        renderBossLock(bossFrame, viewport: viewport, reduceMotion: reduceMotion)
        renderHammerFissures(hammerMarks, activeIDs: hammerActiveIDs, strikeOrigin: hammerStrikeOrigin,
                            at: time, viewport: viewport, reduceMotion: reduceMotion, frost: hammerUsesFrost)
        renderAssemblyCharge(snapshot.chassisAssembly, focus: assemblyAnchor, ground: heroAt,
                             viewport: viewport, reduceMotion: reduceMotion)
        renderAssemblyCommit(snapshot.chassisAssemblyCommit, anchor: assemblyAnchor, time: time,
                             viewport: viewport, reduceMotion: reduceMotion)
        renderPhaseBlink(phaseBlink, heroAt: heroAt, time: time, viewport: viewport,
                         reduceMotion: reduceMotion, canEmit: snapshot.result == nil)
        renderOrbitalTrails(orbitals, around: heroAt, reduceMotion: reduceMotion)
        renderReactions(snapshot.statusReactions, now: time, viewport: viewport, reduceMotion: reduceMotion)
        renderWebLandings(snapshot, viewport: viewport, reduceMotion: reduceMotion)
        renderWardenCue(snapshot, viewport: viewport, reduceMotion: reduceMotion)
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
        renderDriveIntake(anchor: driveIntakeAnchor, ground: heroAt,
                          age: reveal.map { $0 - (snapshot.visualTime - time) },
                          viewport: viewport, suppressed: reduceMotion || snapshot.result != nil)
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
                    add(.dashRing(6, 40), at: heroAt, now: time, duration: 0.25, tint: Self.cyan, width: 2, layer: 0)
                    if !reduceMotion {
                        addShards(at: heroAt, now: time, tint: Self.cyan, count: 6, spread: 38,
                                  duration: 0.35, salt: 5)
                    }
                }
            } else if !landedAsSpider {
                // The split pose settles after travel ends. Release the landing effect when the pieces seat.
                add(.dashRing(4, 64), at: heroAt, now: time, duration: 0.30, tint: Self.cyan, width: 2.5, layer: 0)
                if !reduceMotion {
                    addShards(at: heroAt, now: time, tint: Self.cyan, count: 12, spread: 70,
                              duration: 0.35, salt: 11)
                }
            }
        }
        if snapshot.isOverdriven != wasOverdriven, snapshot.result == nil {
            if snapshot.isOverdriven {
                driveFloorPulse(at: heroAt, now: time, entering: true, reduceMotion: reduceMotion)
                if !reduceMotion {
                    addShards(at: heroAt, now: time, tint: Self.gold, count: 12, spread: 90,
                              duration: 0.41, salt: 8)
                }
            } else if snapshot.phase == .playing {
                driveFloorPulse(at: heroAt, now: time, entering: false, reduceMotion: reduceMotion)
                if !reduceMotion {
                    ventOverdrive(at: CGPoint(x: heroAt.x, y: heroAt.y + 10), now: time)
                }
            }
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
                let reach = area * max(1, groundScale) + 2
                guard time - collision.time < Self.matriarchContactDuration,
                      viewport.insetBy(dx: -reach, dy: -reach).contains(place) else { continue }
                matriarchImpact(at: place, area: area, heading: collision.heading,
                                time: collision.time, displayTime: time, reduceMotion: reduceMotion)
            case .playerHit:
                let starRadius = min(7, 2.5 + radius * 0.55)
                let shardSpread: CGFloat = 26
                let reach = reduceMotion ? starRadius : max(starRadius, shardReach(spread: shardSpread))
                guard viewport.insetBy(dx: -reach, dy: -reach).contains(place) else { continue }
                star(at: place, now: collision.time, radius: starRadius, tint: Self.plasma, duration: 0.09)
                if !reduceMotion {
                    let angle = atan2(CGFloat(sin(collision.heading)) * groundScale, CGFloat(cos(collision.heading))) + .pi
                    addShards(at: place, now: collision.time, tint: Self.cyan, count: 3, spread: shardSpread,
                              duration: 0.14, salt: collision.id, angle: angle)
                }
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
            case .enemyBreak:
                if let birthSites = collision.splitterBirthSites,
                   splitterRelease(from: place, to: birthSites, at: collision.time, now: time,
                                   viewport: viewport, reduceMotion: reduceMotion) {
                    continue
                }
                let showsShards = !reduceMotion && !bossWreckEventIDs.contains(collision.id)
                let tint = Self.plasma
                let area = radius * 1.35
                let ringWidth: CGFloat = 1.4
                let starRadius = min(10, 4 + radius * 0.26)
                let shardSpread = area * 1.3
                let ringReach = area * max(1, groundScale) + ringWidth / 2
                let coreReach = max(ringReach, starRadius)
                let reach = showsShards ? max(coreReach, shardReach(spread: shardSpread)) : coreReach
                guard viewport.insetBy(dx: -reach, dy: -reach).contains(place) else { continue }
                ring(at: place, now: collision.time, from: radius * 0.25, to: area,
                     duration: 0.24, tint: tint, width: ringWidth)
                star(at: place, now: collision.time, radius: starRadius, tint: tint, duration: 0.12)
                if showsShards {
                    addShards(at: place, now: collision.time, tint: tint, count: 5, spread: shardSpread,
                              duration: 0.26, salt: collision.id)
                }
            case .bossBreak:
                if snapshot.result?.isVictory == true, !reduceMotion,
                   let source = collision.bossBreak, source.parentID == nil, bossWreckEventIDs.contains(collision.id) {
                    // The held victory display owns this event and uses its own clock below.
                    continue
                }
                renderBossRupture(at: place, radius: radius, heading: collision.heading, boss: collision.bossBreak?.boss,
                                 collisionTime: collision.time, now: time, viewport: viewport,
                                 bossWreckPresent: bossWreckEventIDs.contains(collision.id),
                                 holdsVictory: snapshot.result?.isVictory == true, reduceMotion: reduceMotion,
                                 isLinked: collision.bossBreak?.parentID != nil)
            }
        }
        // Newest two conflicting cosmetic echoes have first claim on the clipping budget.
        for effect in active.reversed() {
            animate(effect, progress: CGFloat(min(1, max(0, (time - effect.start) / effect.duration))))
        }
    }

    // A ground fitting, not a damage boundary. Keep open corners and a clear centre.
    // The second row identifies reconfiguration even without colour or animation.
    @MainActor
    private final class BossLock: SKNode {
        static let seat: CGFloat = 64
        static let extent: CGFloat = 89 // Includes the outer row's shoulders and keyline.
        let first = SKShapeNode()
        let second = SKShapeNode()
        private let facet = SKShapeNode()

        override init() {
            super.init()
            name = "boss-phase-lock"
            first.path = Self.plates(offset: 0)
            second.path = Self.plates(offset: 11)
            facet.path = Self.plates(offset: 0, bevel: true)
            for plate in [first, second] {
                plate.strokeColor = .iskra(0x261E25)
                plate.lineWidth = 1.6
                plate.lineJoin = .round
                addChild(plate)
            }
            first.fillColor = .iskra(0xFFA63F)
            second.fillColor = .iskra(0xFF5869)
            facet.zPosition = 0.02
            facet.fillColor = .iskra(0xFFF2C8)
            facet.strokeColor = .clear
            facet.lineWidth = 0
            addChild(facet)
        }

        required init?(coder: NSCoder) { nil }

        private static func plates(offset: CGFloat, bevel: Bool = false) -> CGPath {
            let path = CGMutablePath()
            let facePoints: [CGPoint] = bevel
                ? [CGPoint(x: 65, y: -9), CGPoint(x: 68, y: -12),
                   CGPoint(x: 68, y: 12), CGPoint(x: 65, y: 9)]
                : [CGPoint(x: 64, y: -10), CGPoint(x: 68, y: -15), CGPoint(x: 74, y: -12),
                   CGPoint(x: 74, y: 12), CGPoint(x: 68, y: 15), CGPoint(x: 64, y: 10)]
            for face in 0..<4 {
                let angle = CGFloat(face) * .pi / 2
                let c = cos(angle), s = sin(angle)
                let points = facePoints.map { point -> CGPoint in
                    let x = point.x + offset
                    return CGPoint(x: c * x - s * point.y, y: s * x + c * point.y)
                }
                path.move(to: points[0])
                for point in points.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
            }
            return path
        }
    }

    func clearBossLock() {
        // A detached scene must never keep its previous encounter's fitting.
        bossLock?.removeFromParent()
        bossLock = nil
    }

    private func renderBossLock(_ snapshot: BattleSnapshot, viewport: CGRect, reduceMotion: Bool) {
        bossLock?.isHidden = true
        guard snapshot.result == nil, let cue = snapshot.hud.bossTransition, cue.progress.isFinite,
              let boss = snapshot.enemies.first(where: { $0.id == cue.actorID && $0.boss != nil }),
              boss.radius.isFinite, boss.radius > 0 else { return }
        let progress = CGFloat(min(1, max(0, cue.progress)))
        let envelope = min(1, progress / 0.12, (1 - progress) / 0.24)
        guard envelope > 0 else { return }
        let arrival = cue.kind == .arrival
        let center = project(boss.position)
        let approach = max(0, 1 - progress / 0.72)
        let travel: CGFloat = reduceMotion ? 0 : 18 * approach * approach
        let scale = (CGFloat(boss.radius) * 1.17 + 12 + travel) / BossLock.seat
        let reach = BossLock.extent * scale * max(1, groundScale)
        guard viewport.insetBy(dx: -reach, dy: -reach).contains(center) else { return }
        if bossLock == nil {
            let lock = BossLock()
            lock.zPosition = 0.35 // Scene depth 3.35, under secondary threats (4.8).
            addChild(lock)
            bossLock = lock
        }
        guard let lock = bossLock else { return }
        lock.position = center
        lock.xScale = scale
        lock.yScale = scale * groundScale
        lock.second.isHidden = arrival
        lock.alpha = envelope * (reduceMotion ? 0.68 : 0.91)
        lock.isHidden = false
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

    // Open charging scales and bright, continuous guides share the same emitter axis.
    // These are chassis cues: the authoritative safe and dangerous edges are drawn above them.
    @MainActor
    private final class WardenCue: SKNode {
        static let extent: CGFloat = 54
        private let scale = SKNode()
        private let live = SKNode()
        private let aim = SKNode()
        private var segments: [SKShapeNode] = []

        override init() {
            super.init()
            name = "warden-emitter-state"
            addChild(aim)
            aim.addChild(scale)
            aim.addChild(live)
            for index in 0..<3 {
                let x = CGFloat(index)
                let path = Self.chippedSides(length: (13 + x * 12, 21 + x * 12), width: 3.2)
                let housing = Self.plate(path, fill: .iskra(0x301E24), edge: .iskra(0xC97D3A), line: 0.9)
                scale.addChild(housing)
                let segment = Self.plate(path, fill: .iskra(0xFFC665), edge: .clear, line: 0)
                segment.zPosition = 0.02
                scale.addChild(segment)
                segments.append(segment)
            }
            let rail = Self.plate(Self.chippedSides(length: (13, 49), width: 3.8),
                                  fill: .iskra(0xFF881F), edge: .iskra(0x43222D), line: 1.65)
            let facet = Self.plate(Self.chippedSides(length: (18, 46), width: 1.5),
                                   fill: .iskra(0xFFF4CB), edge: .clear, line: 0)
            facet.zPosition = 0.02
            live.addChild(rail)
            live.addChild(facet)
        }

        required init?(coder: NSCoder) { nil }

        private static func plate(_ path: CGPath, fill: UIColor, edge: UIColor, line: CGFloat) -> SKShapeNode {
            let node = SKShapeNode(path: path)
            node.fillColor = fill
            node.strokeColor = edge
            node.lineJoin = .round
            node.lineWidth = line
            return node
        }

        private static func chippedSides(length: (CGFloat, CGFloat), width: CGFloat) -> CGPath {
            let (start, end) = length
            let points: [(CGFloat, CGFloat)] = [
                (start, 0), (start + 2, width), (end - 2, width), (end, 0)
            ]
            let path = CGMutablePath()
            for side in [-1, 1] {
                let corners = points.map { x, y in CGPoint(x: x, y: CGFloat(side) * (8 + y)) }
                path.move(to: corners[0])
                for corner in corners.dropFirst() { path.addLine(to: corner) }
                path.closeSubpath()
            }
            return path
        }

        func update(wind: Bool, charge: Double, heading: CGFloat, reducedMotion: Bool) {
            aim.zRotation = heading
            live.isHidden = wind
            scale.isHidden = !wind
            guard wind else { return }
            let fill = reducedMotion ? 0.58 : CGFloat(min(1, max(0, charge)))
            for (index, segment) in segments.enumerated() {
                segment.isHidden = fill < CGFloat(index + 1) / 3
            }
        }
    }

    private func renderWardenCue(_ snapshot: BattleSnapshot, viewport: CGRect, reduceMotion: Bool) {
        wardenCue?.isHidden = true
        guard snapshot.result == nil, let pulse = snapshot.orbitWardenPulse,
              pulse.turretHeading.isFinite, pulse.lensCharge.isFinite else { return }
        let wind = pulse.stage == .wind
        if !wind {
            guard pulse.stage == .active, let beam = snapshot.orbitWardenBeam, beam.progress < 1,
                  beam.actorID == pulse.actorID, beam.origin == pulse.portGround,
                  beam.heading == pulse.turretHeading else { return }
        }

        let center = project(pulse.portGround)
        let reach = WardenCue.extent * max(1, groundScale)
        guard viewport.insetBy(dx: -reach, dy: -reach).contains(center) else { return }
        if wardenCue == nil {
            let art = WardenCue()
            art.zPosition = 0.42 // Scene depth 3.42, below secondary threats (4.8).
            art.yScale = groundScale
            addChild(art)
            wardenCue = art
        }
        guard let art = wardenCue else { return }
        art.position = center
        art.update(wind: wind, charge: pulse.lensCharge, heading: CGFloat(pulse.turretHeading),
                   reducedMotion: reduceMotion)
        art.isHidden = false
    }

    func advanceVictoryRupture(from events: [BattleVisualEvent], wreckEventIDs: Set<Int>,
                              at time: Double, viewport: CGRect, reduceMotion: Bool) {
        guard !reduceMotion else { clearVictoryRupture(); return }
        guard time.isFinite else { return }
        if !lookedUpVictoryRupture {
            lookedUpVictoryRupture = true
            let victim = events.filter {
                guard $0.kind == .bossBreak && wreckEventIDs.contains($0.id),
                      let source = $0.bossBreak, source.parentID == nil else { return false }
                return $0.time <= time && time - $0.time < 0.50
            }.reduce(nil as BattleVisualEvent?) { candidate, event in
                guard let candidate else { return event }
                return event.id > candidate.id ? event : candidate
            }
            if let event = victim {
                victoryRuptureID = event.id
                renderBossRupture(at: project(event.position), radius: CGFloat(event.radius), heading: event.heading,
                                  boss: event.bossBreak?.boss, collisionTime: event.time, now: time,
                                  viewport: viewport, bossWreckPresent: true,
                                  holdsVictory: false, reduceMotion: false, isLinked: false, victoryLocal: true)
            }
        }
        guard let id = victoryRuptureID, wreckEventIDs.contains(id) else {
            // Do not select another boss if this victim's captured wreck has expired.
            discardVictoryRuptureNodes()
            return
        }
        for index in victoryRuptureBursts.indices.reversed() {
            let effect = victoryRuptureBursts[index]
            if time - effect.start >= effect.duration {
                effect.node.removeFromParent()
                if pool.count < 90 { pool.append(effect.node) }
                victoryRuptureBursts.remove(at: index)
            } else {
                animate(effect, progress: CGFloat(min(1, max(0, (time - effect.start) / effect.duration))))
            }
        }
    }

    private func discardVictoryRuptureNodes() {
        for effect in victoryRuptureBursts {
            effect.node.removeFromParent()
            if pool.count < 90 { pool.append(effect.node) }
        }
        victoryRuptureBursts.removeAll(keepingCapacity: true)
    }

    func clearVictoryRupture() {
        discardVictoryRuptureNodes()
        victoryRuptureID = nil
        lookedUpVictoryRupture = false
    }

    private func renderBossRupture(at point: CGPoint, radius: CGFloat, heading: Double, boss: BossID?,
                                   collisionTime: Double, now: Double, viewport: CGRect,
                                   bossWreckPresent: Bool, holdsVictory: Bool, reduceMotion: Bool, isLinked: Bool,
                                   victoryLocal: Bool = false) {
        let age = now - collisionTime
        guard age >= 0, age < 0.50, radius.isFinite, radius > 0, heading.isFinite else { return }
        let reach = radius * 1.52 * max(1, groundScale) + 18
        guard viewport.insetBy(dx: -reach, dy: -reach).contains(point) else { return }

        let bossRuptureLimit = 12
        var remainingSlots = victoryLocal ? 5 - victoryRuptureBursts.count : bossRuptureLimit - active.lazy.filter {
            if case .bossRupture = $0.art { return true }
            return false
        }.count
        let tint = Self.bossRuptureTint(for: boss)
        let compact = reduceMotion || holdsVictory || isLinked
        func put(_ path: CGPath, kind: BossRuptureKind, anchor: CGPoint, delay: Double = 0, duration: Double,
                 stroke: UIColor, width: CGFloat, layer: CGFloat, fill: UIColor = .clear) {
            guard remainingSlots > 0, age < delay + duration else { return }
            remainingSlots -= 1
            add(.bossRupture(path, kind: kind), at: anchor, now: collisionTime + delay, duration: duration,
                tint: stroke, width: width, layer: layer, fill: fill, victoryLocal: victoryLocal)
        }
        let hole = radius * (isLinked ? 0.38 : 0.54)
        let seam = bossRuptureBolts(radius: hole, heading: 0, vented: false)
        put(seam, kind: .seal, anchor: point, duration: 0.28,
            stroke: tint.withAlphaComponent(0.68), width: 1.25, layer: 0.63)
        // The end-of-run render clock only advances captured wreck pieces. Keep a
        // quiet static stamp there, rather than a full-strength FX frozen on contact.
        guard !compact else { return }

        let focal = CGPoint(x: point.x, y: point.y + radius * 0.53)
        let coreRadius = min(16, max(5, radius * 0.31))
        let core = CGMutablePath()
        core.addLines(between: [(0, -1.0), (0.78, -0.22), (0.42, 0.42), (0, 0.90),
                                (-0.55, 0.28), (-0.60, -0.28)].map { x, y in
            CGPoint(x: x * coreRadius, y: y * coreRadius)
        })
        core.closeSubpath()
        put(core, kind: .core, anchor: focal, duration: 0.10,
            stroke: tint, width: 1.35, layer: 5.80, fill: .iskra(0xFFF9E8))
        let angle = CGFloat(heading)
        put(bossRuptureBolts(radius: radius, heading: angle, vented: false), kind: .floor,
            anchor: point, duration: 0.35, stroke: tint, width: 1.55, layer: 0.72)
        put(bossRuptureBolts(radius: radius * 0.73, heading: angle, vented: true), kind: .vent,
            anchor: focal, delay: 0.035, duration: 0.25, stroke: tint, width: 1.4, layer: 6,
            fill: tint.withAlphaComponent(0.17))
        let upper = CGPoint(x: focal.x, y: focal.y + min(9, radius * 0.16))
        put(bossRuptureBolts(radius: radius * 0.83, heading: angle + .pi / 3, vented: true), kind: .vent,
            anchor: upper, delay: 0.15, duration: 0.28, stroke: tint, width: 1.25, layer: 6,
            fill: tint.withAlphaComponent(0.12))
        if !bossWreckPresent {
            // Fallback gives a few hot corners, not a second cloud on top of a mesh wreck.
            put(bossRuptureBolts(radius: radius * 1.02, heading: angle + .pi / 6, vented: true), kind: .vent,
                anchor: focal, delay: 0.22, duration: 0.25, stroke: tint, width: 0.95, layer: 6)
        }
    }

    private static func bossRuptureTint(for boss: BossID?) -> UIColor {
        // BOSSES[bid].color in the pinned web reference.
        switch boss {
        case .hammer: .iskra(0xFF8A3D)
        case .hive: .iskra(0xFFD23F)
        case .serpent: .iskra(0x8DFF6A)
        case .reaper: .iskra(0xFF4FD8)
        case .arachna: .iskra(0xC6FF3D)
        case .core: .iskra(0xFF3D5A)
        default: Self.gold
        }
    }

    private func bossRuptureBolts(radius: CGFloat, heading: CGFloat, vented: Bool) -> CGPath {
        let path = CGMutablePath()
        let count = vented ? 3 : 4
        for index in 0..<count {
            let angle = heading + CGFloat(index) * 2 * .pi / CGFloat(count) + (vented ? 0.22 : 0.33)
            let c = cos(angle), s = sin(angle)
            func projectBolt(_ r: CGFloat, _ tangent: CGFloat) -> CGPoint {
                CGPoint(x: (c * r - s * tangent) * radius, y: (s * r + c * tangent) * radius * groundScale)
            }
            if vented {
                path.move(to: projectBolt(0.49, -0.09))
                path.addLine(to: projectBolt(0.71, -0.14))
                path.addLine(to: projectBolt(0.91, 0.01))
                path.addLine(to: projectBolt(0.65, 0.11))
                path.closeSubpath()
            } else {
                path.move(to: projectBolt(0.93, -0.16))
                path.addLine(to: projectBolt(0.74, -0.11))
                path.addLine(to: projectBolt(0.56, 0.10))
                path.addLine(to: projectBolt(0.74, 0.11))
                path.addLine(to: projectBolt(0.93, 0.16))
            }
        }
        return path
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
            wardenBeamPathKey = nil
        }
        guard let nodes = wardenBeamNodes else { return }
        // Hold the exact contour only while both projected endpoints are unchanged.
        let key = WardenBeamPathKey(start: start, end: end)
        let finite = start.x.isFinite && start.y.isFinite && end.x.isFinite && end.y.isFinite
        if wardenBeamPathKey != key || !finite || nodes.sheath.path == nil || nodes.core.path == nil {
            let path = CGMutablePath()
            path.addLines(between: [start, end])
            nodes.sheath.path = path
            nodes.core.path = path
            wardenBeamPathKey = finite ? key : nil
        }
        let remaining = 1 - CGFloat(max(0, beam.progress))
        let width = CGFloat(beam.width) * groundScale / hypot(headingX, headingY * groundScale)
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

    private func matriarchImpact(at point: CGPoint, area: CGFloat, heading: Double, time: Double,
                                 displayTime: Double, reduceMotion: Bool) {
        guard area.isFinite, area > 0, heading.isFinite else { return }
        func matriarchCount(recoil: Bool) -> Int {
            active.lazy.filter {
                guard case let .matriarchContact(_, moving) = $0.art else { return false }
                return moving == recoil
            }.count
        }

        let drawsContact = active.count < 144 && matriarchCount(recoil: false) < 4
        let drawsRecoil = !reduceMotion && displayTime - time < 0.18 && active.count < 96
            && matriarchCount(recoil: true) < 2
        guard drawsContact || drawsRecoil else { return }

        // Match the eight feet with separate paired cuts, not an outer perimeter.
        let directions: [CGFloat] = [-2.57, -1.96, -1.19, -0.57, 0.57, 1.19, 1.96, 2.57]
        let floor = CGMutablePath(), edges = CGMutablePath()
        for (index, direction) in directions.enumerated() {
            let angle = direction + CGFloat(heading)
            let c = cos(angle), s = sin(angle)
            let side: CGFloat = index < 4 ? -1 : 1
            let length = index.isMultiple(of: 2) ? 1 : CGFloat(0.9)
            func projection(_ radius: CGFloat, _ tangential: CGFloat) -> CGPoint {
                let x = radius * length
                let y = tangential * side
                return CGPoint(x: (x * c - y * s) * area, y: (x * s + y * c) * area * groundScale)
            }
            floor.move(to: projection(0.42, -0.038))
            floor.addLine(to: projection(0.57, 0.027))
            floor.addLine(to: projection(0.76, -0.013))
            floor.addLine(to: projection(0.72, 0.021))
            floor.addLine(to: projection(0.55, 0.048))
            floor.closeSubpath()
            edges.move(to: projection(0.54, 0.048))
            edges.addLine(to: projection(0.68, 0.051))
            edges.addLine(to: projection(0.78, 0.016))
        }

        // Scene depths 3.48/3.61: preserve the tactical contours (4.8 and higher).
        if drawsContact {
            add(.matriarchContact(floor, recoil: false), at: point, now: time, duration: Self.matriarchContactDuration,
                tint: .iskra(0x9CA860), width: 0.84, layer: 0.48, fill: .iskra(0x192926))
        }
        guard drawsRecoil else { return }
        add(.matriarchContact(edges, recoil: true), at: point, now: time, duration: 0.18,
            tint: .iskra(0xCEDB86), width: 1.15, layer: 0.61)
    }

    private func renderReactions(_ pulses: [StatusReactionPulse], now: Double, viewport: CGRect, reduceMotion: Bool) {
        let visible = viewport.insetBy(dx: -150, dy: -100)
        if !shownReactionPools.isEmpty { shownReactionPools.formIntersection(pulses.map(\.id)) }
        for pulse in pulses where pulse.impactTime <= now {
            let origin = project(pulse.origin)
            let tint = UIColor.iskraHex(pulse.reaction.colorHex) ?? Self.cyan
            let time = pulse.impactTime
            if let poolRadius = pulse.poolRadius, let poolDuration = pulse.poolDuration,
               visible.contains(origin), shownReactionPools.insert(pulse.id).inserted {
                let radius = CGFloat(poolRadius)
                let foundation = CGPath(ellipseIn: CGRect(x: -radius, y: -radius * groundScale,
                                                         width: 2 * radius, height: 2 * radius * groundScale), transform: nil)
                add(.contour(foundation, expansion: 0, persistent: true), at: origin, now: time, duration: poolDuration,
                    tint: tint.withAlphaComponent(0.43), width: 1, layer: 0,
                    fill: tint.withAlphaComponent(0.15))
                outline(segmentedRing(radius: radius * 0.83, divisions: 9, opening: 0.64), at: origin, now: time,
                        duration: poolDuration, tint: tint.withAlphaComponent(0.72), width: 1.6, persistent: true)
            }
            guard pulse.id > lastReactionPulse else { continue }
            lastReactionPulse = pulse.id
            guard visible.contains(origin) || pulse.targetPoints.contains(where: { visible.contains(project($0)) }) else { continue }
            let spread = min(150, max(20, CGFloat(pulse.radius)))
            let duration = min(0.43, pulse.duration)

            switch pulse.reaction {
            case .plasma, .superconductor:
                let chain = pulse.reaction == .superconductor
                let path = lightning(from: origin, through: pulse.targetPoints, chained: chain, smooth: reduceMotion)
                outline(path, at: origin, now: time, duration: duration, tint: tint.withAlphaComponent(0.50), width: 5)
                outline(path, at: origin, now: time, duration: duration, tint: chain ? Self.cyan : tint, width: 1.5)
                if !reduceMotion {
                    for target in pulse.targetPoints.prefix(5) {
                        star(at: project(target), now: time, radius: 5, tint: tint, duration: 0.20)
                    }
                }
            case .thermo:
                ring(at: origin, now: time, from: reduceMotion ? spread : 8, to: spread, duration: duration, tint: tint, width: 2)
                if !reduceMotion {
                    outline(segmentedRing(radius: spread * 0.55, divisions: 4, opening: 0.37), at: origin, now: time,
                            duration: duration, tint: Self.cyan, width: 1.8, expansion: 0.62)
                    addShards(at: origin, now: time, tint: Self.cyan, count: 8, spread: spread,
                              duration: duration, salt: pulse.id)
                    addShards(at: origin, now: time, tint: tint, count: 6, spread: spread * 0.78,
                              duration: duration, salt: pulse.id + 4)
                }
            case .thermite:
                star(at: origin, now: time, radius: reduceMotion ? 5 : 10, tint: tint, duration: 0.18)
                if !reduceMotion {
                    addShards(at: origin, now: time, tint: tint, count: 9, spread: spread,
                              duration: duration, salt: pulse.id)
                }
            case .brittle:
                outline(segmentedRing(radius: spread * 0.64, divisions: 6, opening: 0.53), at: origin, now: time,
                        duration: duration, tint: tint, width: 2, expansion: reduceMotion ? 0 : 0.7)
                if !reduceMotion {
                    addShards(at: origin, now: time, tint: tint, count: 10, spread: spread,
                              duration: duration, salt: pulse.id)
                    star(at: origin, now: time, radius: 12, tint: Self.cyan, duration: 0.17)
                }
            case .short:
                ring(at: origin, now: time, from: reduceMotion ? spread : 8, to: spread, duration: duration, tint: tint, width: 2.2)
                if !reduceMotion {
                    let spokes = (0..<4).map { index -> Vector2 in
                        let angle = Double(index) * .pi / 2 + Double(pulse.id % 17) * 0.14
                        return Vector2(x: pulse.origin.x + cos(angle) * Double(spread) * 0.77,
                                       y: pulse.origin.y + sin(angle) * Double(spread) * 0.77)
                    }
                    outline(lightning(from: origin, through: spokes, chained: false, smooth: false), at: origin, now: time,
                            duration: 0.18, tint: tint, width: 1.7)
                }
            }
        }
    }

    private func project(_ point: Vector2) -> CGPoint {
        CGPoint(x: point.x, y: CGFloat(point.y) * groundScale)
    }

    private func renderHammerFissures(_ marks: [TelegraphState], activeIDs: Set<Int>, strikeOrigin: CGPoint?,
                                      at time: Double, viewport: CGRect, reduceMotion: Bool, frost: Bool) {
        defer { activeHammerFissures = activeIDs }
        renderNextHammerFissure(marks, viewport: viewport, frost: frost)
        if marks.isEmpty { hammerRoute = nil; return }

        // Stable attack order comes from the same IDs already used for ground warnings.
        let ids = Set(marks.map(\.id))
        if let first = marks.min(by: { $0.id < $1.id }), let last = marks.max(by: { $0.id < $1.id }),
           first.id != last.id, case .circle(let from, _) = first.shape, case .circle(let end, _) = last.shape {
            let dx = CGFloat(end.x - from.x), dy = CGFloat(end.y - from.y)
            if hypot(dx, dy) > 0.001 { hammerRoute = (ids, atan2(dy, dx)) }
        }
        let angle = hammerRoute.flatMap { $0.ids.isDisjoint(with: ids) ? nil : $0.angle } ?? 0

        for impact in marks where impact.isActive && !activeHammerFissures.contains(impact.id) {
            guard case let .circle(center, radius) = impact.shape, radius.isFinite, radius > 0 else { continue }
            let origin = project(center), reach = CGFloat(radius)
            guard viewport.insetBy(dx: -reach, dy: -reach * groundScale).contains(origin) else { continue }
            // The projected wrist can sit outside the first footprint. Keep its brief sparks separate.
            if !reduceMotion, radius > 60, let strikeOrigin {
                addShards(at: strikeOrigin, now: time, tint: .iskra(frost ? 0xD5F9FF : 0xFFE0A4),
                          count: 3, spread: 11, duration: 0.12, salt: impact.id, layer: 21)
            }
            guard active.lazy.filter({
                if case .hammerCrest = $0.art { return true }
                return false
            }).count < 3 else { continue }
            let crease = hammerPlateCrease(radius: reach, angle: angle)
            add(.hammerCrest(crease, telegraphID: impact.id, moving: !reduceMotion), at: origin, now: time,
                duration: 0.16, tint: .iskra(frost ? 0xBCEEFF : 0xFFC17A), width: reduceMotion ? 1.65 : 2.7,
                layer: 0.67)
        }
    }

    private func renderNextHammerFissure(_ marks: [TelegraphState], viewport: CGRect, frost: Bool) {
        hammerNextCue?.isHidden = true
        // At time zero all bars can be equal. The lowest original ID is first in that case.
        guard let mark = marks.filter({ !$0.isActive && $0.progress.isFinite }).max(by: {
            $0.progress == $1.progress ? $0.id > $1.id : $0.progress < $1.progress
        }), case let .circle(center, radius) = mark.shape, radius.isFinite, radius > 0 else { return }
        let origin = project(center), reach = CGFloat(radius)
        guard viewport.insetBy(dx: -reach, dy: -reach * groundScale).contains(origin) else { return }
        if hammerNextCue == nil {
            let path = CGMutablePath()
            for side in [CGFloat(-1), CGFloat(1)] {
                path.move(to: CGPoint(x: side * 0.42, y: -0.09))
                path.addLine(to: CGPoint(x: side * 0.30, y: 0))
                path.addLine(to: CGPoint(x: side * 0.42, y: 0.09))
            }
            let node = SKShapeNode(path: path)
            node.name = "hammer-next-fissure"
            node.zPosition = 0.52 // Under the tactical outlines; this does not change size or deal damage.
            node.lineCap = .round
            node.lineJoin = .round
            node.alpha = 0.72
            addChild(node)
            hammerNextCue = node
        }
        guard let node = hammerNextCue else { return }
        node.position = origin
        node.xScale = reach
        node.yScale = reach * groundScale
        node.lineWidth = 2.1 / reach
        node.strokeColor = .iskra(frost ? 0xB2DCEE : 0xF5C98B)
        node.isHidden = false
    }

    private func hammerPlateCrease(radius: CGFloat, angle: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let c = cos(angle), s = sin(angle)
        let points: [(CGFloat, CGFloat)] = [
            (-0.15, -0.54), (0.06, -0.31), (-0.07, -0.19), (0.17, 0.02),
            (0.01, 0.17), (0.14, 0.37), (-0.10, 0.54)
        ]
        for (index, point) in points.enumerated() {
            let (x, y) = point
            let projected = CGPoint(x: (c * x - s * y) * radius, y: (s * x + c * y) * radius * groundScale)
            if index == 0 { path.move(to: projected) } else { path.addLine(to: projected) }
        }
        return path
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
        container.zPosition = Self.assemblyDepth - 3
        let grains = [0x46E3FF, 0xFFD36B, 0xFF4F9A, 0xFFFFFF].map { tint in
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
        let focus = anchor ?? (isForm ? CGPoint(x: origin.x, y: origin.y + 30) : origin)
        let accent = Self.assemblyAccent(for: commit.kind)
        renderAssemblyLock(at: focus, age: age, isForm: isForm, tint: accent,
                           visible: !compact && viewport.insetBy(dx: -46, dy: -46).contains(focus))
        let glowRadius: CGFloat = isForm ? 420 : 160
        renderAssemblyGlow(at: origin, radius: glowRadius, age: age, isForm: isForm,
                           visible: !compact && viewport.insetBy(dx: -glowRadius, dy: -glowRadius * groundScale).contains(origin))
        guard commit.id > lastAssemblyCommit, age >= 0 else { return }
        lastAssemblyCommit = commit.id
        let reach: CGFloat = compact ? (isForm ? 95 : 45) : (isForm ? 424 : 164)
        let center = isForm ? origin : socket
        guard age < 0.9, viewport.insetBy(dx: -reach, dy: -reach * groundScale).contains(center) else { return }

        let cyan = UIColor.iskra(0x46E3FF)
        if isForm {
            assemblyRing(at: origin, from: 5, to: compact ? 95 : 200, duration: compact ? 0.27 : 0.5,
                         tint: cyan, width: 3, time: commit.visualTime)
            if !compact {
                assemblyRing(at: origin, from: 20, to: 420, duration: 0.9, tint: .white, width: 8,
                             time: commit.visualTime, flourish: true)
                assemblyRing(at: origin, from: 10, to: 300, duration: 0.7, tint: .iskra(0xFFD36B), width: 5,
                             time: commit.visualTime, flourish: true)
                let raised = CGPoint(x: origin.x, y: origin.y + 8 * groundScale)
                addShards(at: raised, now: commit.visualTime, tint: .iskra(0xFFD36B), count: 32, spread: 112,
                          duration: 0.9, salt: commit.id, layer: Self.assemblyDepth + 1)
                for index in 0..<40 {
                    let salt = (commit.id % 17 + 7 * index) % 17
                    let heading = Double(index) * 2 * .pi / 40 + Double(salt) * 0.022
                    let speed = 520 * (0.4 + 0.7 * Double((salt * 11) % 17) / 16)
                    let duration = 0.7 * (0.6 + 0.6 * Double((salt * 5) % 17) / 16)
                    spark(at: raised, heading: heading, speed: speed, time: commit.visualTime,
                          duration: duration, tint: .white, layer: Self.assemblyDepth + 1)
                }
            }
        } else {
            assemblyRing(at: socket, from: 6, to: compact ? 45 : 90, duration: compact ? 0.26 : 0.45,
                         tint: cyan, width: 3, time: commit.visualTime)
            if !compact {
                assemblyRing(at: origin, from: 10, to: 130, duration: 0.55, tint: .iskra(0xEAF6FF), width: 2,
                             time: commit.visualTime, flourish: true)
                addShards(at: socket, now: commit.visualTime, tint: accent, count: 16, spread: 52,
                          duration: 0.6, salt: commit.id, layer: Self.assemblyDepth + 1)
            }
        }
    }

    private static func assemblyAccent(for kind: ChassisAssembly.Kind) -> UIColor {
        switch kind {
        case .form: .iskra(0xFFD36B)
        case .module(.core): .iskra(0xFF5D73)
        case .module(.legs): .iskra(0x5DFF9B)
        case .module(.arms): .iskra(0xFFB43D)
        case .module(.head): .iskra(0xB38BFF)
        case .module(.back): .iskra(0x3FE0FF)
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
        let radius: CGFloat = isForm ? 30 : 16
        art.container.position = point
        art.container.isHidden = false
        art.halo.size = CGSize(width: radius * (1.45 + progress), height: radius * (1.06 + progress * 0.7))
        art.halo.color = tint
        art.halo.alpha = 0.72 * fade * fade
        art.rays.setScale(radius * (0.65 + 0.58 * progress))
        art.rays.alpha = fade * 0.94
        art.core.setScale(radius * (0.30 - 0.16 * progress))
        art.core.alpha = fade
    }

    private func makeAssemblyLockArt() -> AssemblyLockArt {
        let container = SKNode()
        container.zPosition = Self.assemblyDepth + 3
        let halo = SKSpriteNode(texture: Self.assemblyLightTexture)
        halo.colorBlendFactor = 1
        halo.blendMode = .add
        container.addChild(halo)
        let rays = SKShapeNode(path: Self.starPath)
        rays.fillColor = .iskra(0xFFF2DE)
        rays.lineWidth = 0
        rays.zRotation = .pi / 4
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
        glow.color = isForm ? .iskra(0xFFD36B) : .iskra(0x46E3FF)
        glow.alpha = CGFloat((isForm ? 0.9 : 0.5) * (1 - age / duration))
        glow.isHidden = false
    }

    private func assemblyRing(at point: CGPoint, from: CGFloat, to: CGFloat, duration: Double,
                              tint: UIColor, width: CGFloat, time: Double, flourish: Bool = false) {
        add(.assemblyRing(start: from, finish: to, width: width, flourish: flourish), at: point,
            now: time, duration: duration, tint: tint, width: width, layer: Self.assemblyDepth)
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

    private func lightning(from origin: CGPoint, through targets: [Vector2], chained: Bool, smooth: Bool) -> CGPath {
        let path = CGMutablePath()
        var source = CGPoint.zero
        for (index, target) in targets.prefix(5).enumerated() {
            let point = project(target)
            let end = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
            let dx = end.x - source.x, dy = end.y - source.y
            let length = hypot(dx, dy)
            guard length > 2 else { continue }
            path.move(to: source)
            if !smooth {
                let offset = min(7, length * 0.14) * (index.isMultiple(of: 2) ? 1 : -1)
                path.addLine(to: CGPoint(x: source.x + dx * 0.34 - dy / length * offset,
                                         y: source.y + dy * 0.34 + dx / length * offset))
                path.addLine(to: CGPoint(x: source.x + dx * 0.68 + dy / length * offset,
                                         y: source.y + dy * 0.68 - dx / length * offset))
            }
            path.addLine(to: end)
            if chained { source = end }
        }
        return path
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

    private func splitterRelease(from center: CGPoint, to births: [Vector2], at start: Double, now: Double,
                                 viewport: CGRect, reduceMotion: Bool) -> Bool {
        let duration = reduceMotion ? 0.17 : 0.23
        guard now - start < duration else { return true }
        let path = CGMutablePath()
        var drawn: [CGPoint] = []
        let visible = viewport.insetBy(dx: -3, dy: -3)
        for birth in births.prefix(3) {
            let tip = project(birth)
            let dx = tip.x - center.x, dy = tip.y - center.y
            let length = hypot(dx, dy)
            guard length.isFinite, (4...38).contains(length),
                  !drawn.contains(where: { hypot(tip.x - $0.x, tip.y - $0.y) < 3 }) else { continue }
            drawn.append(tip)
            let wing = min(3.2, 0.22 * length)
            let side = CGPoint(x: -dy / length * wing, y: dx / length * wing)
            func point(_ travel: CGFloat, _ lateral: CGFloat = 0) -> CGPoint {
                CGPoint(x: dx * travel + side.x * lateral, y: dy * travel + side.y * lateral)
            }
            let corners = [point(0.18), point(0.56, 1), point(1), point(0.56, -1)]
            // This cosmetic contour points to the born model's position;
            // it is not a second hit zone or an estimated spawn.
            path.addLines(between: corners)
            path.closeSubpath()
        }
        guard !drawn.isEmpty else { return false }
        let bounds = path.boundingBoxOfPath.offsetBy(dx: center.x, dy: center.y)
        guard visible.intersects(bounds) else { return true }
        outline(path, at: center, now: start, duration: duration, tint: .iskra(0xCFFFA2), width: 1.65)
        return true
    }

    private func recycleBursts(at time: Double, removeShards: Bool, hammerActiveIDs: Set<Int>) {
        for index in active.indices.reversed() {
            let effect = active[index]
            let lostHammerImpact: Bool
            if case let .hammerCrest(_, id, _) = effect.art { lostHammerImpact = !hammerActiveIDs.contains(id) }
            else { lostHammerImpact = false }
            if time - effect.start >= effect.duration || lostHammerImpact
                || (removeShards && (effect.art.isDecorative || effect.art.isMovingDrivePulse)) {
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
                for sample in 0...5 {
                    let phase = angle - 0.62 + CGFloat(segment) * 0.19 + CGFloat(sample) * 0.034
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
        case let .ring(start, finish), let .dashRing(start, finish):
            let radius = start + (finish - start) * (1 - remaining * remaining)
            let halfHeight = radius * groundScale
            let bounds = CGRect(x: -radius, y: -halfHeight, width: radius * 2, height: halfHeight * 2)
            if case .dashRing = effect.art {
                node.path = dashRingPath(at: effect.origin, radius: radius, width: node.lineWidth, bounds: bounds)
            } else {
                node.path = CGPath(ellipseIn: bounds, transform: nil)
            }
            node.alpha = remaining * remaining * 0.86
        case let .drivePulse(_, endScale, line, peak):
            // Scale the baked outline only; divide its width by the scale
            // so the ground echo never turns into a heavy area warning.
            let scale = 1 + (endScale - 1) * (1 - remaining * remaining)
            node.setScale(scale)
            node.lineWidth = line * (0.65 + 0.35 * remaining) / scale
            node.alpha = peak * min(1, progress / 0.12) * remaining * remaining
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
            node.alpha = remaining * 0.9
            node.lineWidth = width * (1 - progress * 0.6)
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
        case let .hammerCrest(_, _, moving):
            node.setScale(moving ? 0.90 + 0.20 * (1 - remaining * remaining) : 1)
            node.alpha = (moving ? 0.88 : 0.72) * remaining * remaining
        case let .matriarchContact(_, recoil):
            node.setScale(recoil ? 0.66 + 0.42 * (1 - remaining * remaining) : 1)
            node.alpha = (recoil ? 0.68 : 0.90) * remaining * remaining
        case let .bossRupture(_, kind):
            switch kind {
            case .seal:
                node.alpha = 0.68 * remaining * remaining
            case .core:
                node.setScale(0.85 + 0.15 * progress)
                node.alpha = 0.86 * remaining * remaining
            case .floor:
                node.setScale(0.62 + 0.58 * (1 - remaining * remaining))
                node.alpha = 0.77 * remaining * remaining
            case .vent:
                node.setScale(0.70 + 0.46 * (1 - remaining * remaining))
                node.alpha = 0.72 * remaining * min(1, progress / 0.10)
            }
        case let .contour(_, expansion, persistent):
            node.setScale(1 + expansion * (1 - remaining * remaining))
            node.alpha = persistent ? min(1, remaining * 5) : remaining * 0.98
        }
    }

    private func dashRingPath(at origin: CGPoint, radius: CGFloat, width: CGFloat, bounds: CGRect) -> CGPath? {
        guard !frostDashWarnings.isEmpty else { return CGPath(ellipseIn: bounds, transform: nil) }
        let gap = frostDashGap + max(0, width) * 0.5 / groundScale
        let offsets = frostDashWarnings.map {
            (x: $0.center.x - origin.x, y: ($0.center.y - origin.y) / groundScale, radius: $0.radius)
        }
        func canCross(_ radius: CGFloat) -> Bool {
            offsets.contains {
                let distance = hypot($0.x, $0.y)
                return abs(distance - radius) <= $0.radius + gap && distance + radius >= $0.radius - gap
            }
        }

        guard canCross(radius) else { return CGPath(ellipseIn: bounds, transform: nil) }
        guard dashClipBudget > 0 else { return nil } // Never spend a third set on a cosmetic echo.
        dashClipBudget -= 1

        func clipped(_ span: CGFloat) -> CGPath {
            let path = CGMutablePath()
            let step = 2 * CGFloat.pi / CGFloat(Self.dashRingDivisions)
            let halfArc = span * step / 2
            // The midpoint's distance bounds the whole chord by its half arc length.
            let bands = offsets.map {
                (x: $0.x, y: $0.y, lo: pow(max(0, $0.radius - gap - halfArc), 2),
                 hi: pow($0.radius + gap + halfArc, 2))
            }
            var connected = false
            for index in 0..<Self.dashRingDivisions {
                let sample = Self.dashRingSteps[index]
                let x = sample.middle.x * span, y = sample.middle.y * span
                let masked = bands.contains {
                    let dx = x - $0.x, dy = y - $0.y
                    let distance = dx * dx + dy * dy
                    return distance >= $0.lo && distance <= $0.hi
                }
                if masked { connected = false; continue }
                let edge = CGPoint(x: sample.edge.x * span, y: sample.edge.y * span * groundScale)
                if !connected { path.move(to: edge) }
                let end = Self.dashRingSteps[index + 1].edge
                path.addLine(to: CGPoint(x: end.x * span, y: end.y * span * groundScale))
                connected = true
            }
            return path
        }

        let main = clipped(radius)
        if !main.isEmpty { return main }
        // Coincident contours leave no room at the original radius. Keep a smaller
        // concentric cosmetic echo only wherever the exact same clearance allows it.
        return clipped(radius * 0.64)
    }

    private func ring(at point: CGPoint, now: Double, from: CGFloat, to: CGFloat, duration: Double, tint: UIColor, width: CGFloat) {
        add(.ring(from, to), at: point, now: now, duration: duration, tint: tint, width: width, layer: 0)
    }

    private func star(at point: CGPoint, now: Double, radius: CGFloat, tint: UIColor, duration: Double) {
        add(.star(radius), at: point, now: now, duration: duration, tint: tint, width: 0, layer: 31)
    }

    private static let driveIntakeDuration = 0.50
    private static let driveIntakeTintBack = UIColor.iskra(0xB357AE)
    private static let driveIntakeTintFront = UIColor.iskra(0xFFABD0)

    func clearDriveIntake() {
        guard let held = driveIntake else { return }
        driveIntake = nil
        for node in [held.back, held.front] {
            node.path = nil
            node.removeFromParent()
            if pool.count < 90 { pool.append(node) }
        }
    }

    // The intake travels in a lifted spiral around the existing hero, past
    // both sides of its body and into the *painted* reactor (not its shadow).
    // Samples are pure functions of the intro clock and the presented anchor.
    private func renderDriveIntake(anchor: DriveIntakeAnchor?, ground: CGPoint, age: Double?,
                                   viewport: CGRect, suppressed: Bool) {
        guard !suppressed, let anchor, let age, age >= 0, age < Self.driveIntakeDuration,
              anchor.core.x.isFinite, anchor.core.y.isFinite, anchor.relativeDepth.isFinite,
              anchor.zoom.isFinite, viewport.insetBy(dx: -72, dy: -72).contains(anchor.core),
              abs(anchor.core.x - ground.x) <= 48, anchor.core.y - ground.y >= 2,
              anchor.core.y - ground.y <= 112 else {
            clearDriveIntake()
            return
        }
        let behind = CGMutablePath(), above = CGMutablePath()
        let floor = min(0.99, max(0.01, groundScale))
        let rise = sqrt(1 - floor * floor)
        let height = anchor.core.y - ground.y
        let q = CGFloat(age)
        func ease(_ x: CGFloat) -> CGFloat {
            let t = min(1, max(0, x))
            return t * t * (3 - 2 * t)
        }
        func sample(_ lane: Int, progress u: CGFloat) -> (point: CGPoint, depth: CGFloat) {
            let around = CGFloat(lane) * .pi / 3 + 0.29
            let turn: CGFloat = lane.isMultiple(of: 2) ? 1 : -1
            let theta = around + turn * (1.14 * u + 0.12 * sin(u * .pi))
            let radius = (52 + CGFloat(lane % 3) * 7) * pow(1 - u, 1.22)
            let x = cos(theta) * radius
            let y = sin(theta) * radius
            let ascent = ease(u)
            let bow = CGFloat(8 + lane % 3 * 3)
            let z = (3 + CGFloat(lane % 3) * 4) * (1 - ascent) + height * ascent + bow * sin(u * .pi)
            return (CGPoint(x: anchor.core.x + x, y: ground.y + y * floor + z),
                    -y * rise + (z - height) * floor / rise)
        }
        func append(_ a: (point: CGPoint, depth: CGFloat), _ b: (point: CGPoint, depth: CGFloat)) {
            let startsBehind = a.depth < 0, endsBehind = b.depth < 0
            let first = startsBehind ? behind : above, last = endsBehind ? behind : above
            if startsBehind == endsBehind {
                first.move(to: a.point); first.addLine(to: b.point)
            } else {
                // Both paths meet at exactly the same projected crossing.
                let t = a.depth / (a.depth - b.depth)
                let joint = CGPoint(x: a.point.x + (b.point.x - a.point.x) * t,
                                    y: a.point.y + (b.point.y - a.point.y) * t)
                first.move(to: a.point); first.addLine(to: joint)
                last.move(to: joint); last.addLine(to: b.point)
            }
        }
        for lane in 0..<6 {
            let starts = CGFloat(lane % 3) * 0.026
            let ends = 0.40 + CGFloat(lane) * 0.016
            let span = ends - starts
            let head = min(1, (q - starts) / span)
            let tail = max(0, (q - starts - 0.075) / span)
            guard head > tail else { continue }
            // Short tails bend in real projection and never grow into a
            // closed floor contour that could be mistaken for a warning.
            var old = sample(lane, progress: tail)
            for segment in 1...4 {
                let t = tail + (head - tail) * CGFloat(segment) / 4
                let current = sample(lane, progress: t)
                append(old, current)
                old = current
            }
        }
        guard !behind.isEmpty || !above.isEmpty else { clearDriveIntake(); return }
        if driveIntake == nil {
            guard active.count <= 94 else { return }
            func lease(_ name: String, tint: UIColor) -> SKShapeNode {
                let node = pool.popLast() ?? SKShapeNode()
                node.name = name
                node.path = nil
                node.position = .zero
                node.setScale(1)
                node.zRotation = 0
                node.strokeColor = tint
                node.fillColor = .clear
                node.glowWidth = 0
                node.blendMode = .alpha
                node.lineCap = .round
                node.isHidden = false
                addChild(node)
                return node
            }
            driveIntake = (lease("overdrive-intake-back", tint: Self.driveIntakeTintBack),
                           lease("overdrive-intake-front", tint: Self.driveIntakeTintFront))
        }
        guard let held = driveIntake else { return }
        let pixel = min(1.45, max(0.65, anchor.zoom))
        let alpha = ease(q / 0.075) * ease((CGFloat(Self.driveIntakeDuration) - q) / 0.105)
        held.back.path = behind
        held.back.zPosition = anchor.relativeDepth - 0.04
        held.back.alpha = 0.57 * alpha
        held.back.lineWidth = 0.90 * pixel
        held.front.path = above
        held.front.zPosition = anchor.relativeDepth + 0.04
        held.front.alpha = 0.83 * alpha
        held.front.lineWidth = 1.18 * pixel
    }

    private func driveFloorPulse(at ground: CGPoint, now: Double, entering: Bool, reduceMotion: Bool) {
        let start: CGFloat = entering ? 28 : 23
        let band = segmentedRing(radius: start, divisions: 8, opening: 0.48)
        let end: CGFloat = entering ? 4.65 : 2.45
        add(.drivePulse(band, endScale: reduceMotion ? 1 : end, line: 1.65,
                        peak: reduceMotion ? 0.38 : 0.72),
            at: ground, now: now, duration: reduceMotion ? 0.30 : entering ? 0.52 : 0.36,
            tint: Self.magenta, width: 1.65, layer: 0)
        if entering && !reduceMotion {
            // The close pulse is the same warm accent as the emitted sparks.
            let keyline = segmentedRing(radius: 17, divisions: 4, opening: 0.63)
            add(.drivePulse(keyline, endScale: 2.8, line: 1.15, peak: 0.68),
                at: ground, now: now, duration: 0.24, tint: Self.gold, width: 1.15, layer: 0.03)
        }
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
                     tint: UIColor, width: CGFloat, layer: CGFloat, fill: UIColor = .clear, victoryLocal: Bool = false) {
        // Keep capacity for hit flashes, reassembly and boss defeat even in dense fights.
        if victoryLocal {
            guard victoryRuptureBursts.count < 5 else { return }
        } else {
            guard active.count < (art.isDecorative ? 96 : 144) else { return }
            if driveIntake != nil, active.count + 2 >= (art.isDecorative ? 96 : 144) { return }
        }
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
        case .ring, .dashRing, .spiderTakeoff:
            break
        case let .drivePulse(path, _, _, _):
            node.name = "overdrive-floor-pulse"
            node.path = path
            node.lineCap = .round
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
        case let .hammerCrest(path, _, _):
            node.name = "hammer-fissure-contact"
            node.path = path
            node.lineCap = .round
        case let .matriarchContact(path, recoil):
            node.name = recoil ? "matriarch-deck-recoil" : "matriarch-foot-contact"
            node.path = path
            node.lineCap = .round
        case let .bossRupture(path, _):
            node.name = "boss-core-rupture"
            node.path = path
            node.lineCap = .round
        case let .contour(path, _, _):
            node.path = path
        }
        let burst = Burst(node: node, art: art, start: now, duration: duration, origin: point)
        if case .dashRing = art {
            // The normal render loop will animate this newly allocated node once.
            node.path = nil
            node.alpha = 0
        } else {
            animate(burst, progress: 0)
        }
        addChild(node)
        if victoryLocal { victoryRuptureBursts.append(burst) } else { active.append(burst) }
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

struct DashAfterimageSilhouette {
    let texture: SKTexture
    let size: CGSize
    let anchor: CGPoint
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
                silhouette: DashAfterimageSilhouette?) {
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
