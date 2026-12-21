import IskraCore
import SpriteKit
import UIKit
#if canImport(os)
import os

@MainActor
enum BattleRenderTiming {
    static let signposter = OSSignposter(subsystem: "com.verbario.iskra", category: "Battle Rendering")
}
#endif

/// World-space effects sit under gameplay hazards. In an assembly close-up
/// the actor itself is lifted above the dimmer. Keep the wide light and
/// fragments behind that actor, with one short contact glint at the socket.
enum BattleAssemblyLayers {
    static let worldEffects: CGFloat = 3
    static let exposure: CGFloat = 75
    static let actor: CGFloat = 77
    // Coordinates of children of BattleEffects.
    static let charge = actor - worldEffects - 1.65
    static let wave = actor - worldEffects - 0.9
    static let fragments = actor - worldEffects - 0.45
    static let contact = actor - worldEffects + 0.15
}

enum BattleThreatLayer {
    // Scene depths. Markings belong between floor effects and the first actor shadows (10.1).
    static let ground: CGFloat = 2
    static let floorEdge: CGFloat = 5
    static let floorSafety: CGFloat = 5.1
    static let detail: CGFloat = 0.01

    // Children of the projected threats node have a shared ground offset.
    static let secondary = floorEdge - ground - 0.2
    static let boundary = floorEdge - ground
    static let shelter = floorSafety - ground
    static let heroLocator = floorSafety - ground + 0.1
    // The twins' actual fire and ice leave elevated emitters.
    static let twinStream: CGFloat = 47.11 - ground
}

@MainActor
final class BattleScene: SKScene {
    private static let tick = 1.0 / 60.0
    static let groundScale: CGFloat = 0.74
    private static let gridTileSize: CGFloat = 320
    private static let floorTileSize: CGFloat = 512
    private static let joystickRadius: CGFloat = 49
    private static let joystickThumbRadius: CGFloat = 16
    private static let aimHoldDuration = 0.13
    private static let muzzleFlashDuration = 0.09
    private static let recoilDuration = 0.075
    private static let shotProjectionDuration = 0.10
    private static let phaseCameraFollowRate = 8.0
    private static let checkpointInterval: Double = 6
    // Inside actors at z 10. Hostile shots stay above weapon cores and floor markings.
    private static let hostileFlightLayer: CGFloat = 37.5
    private static let actorTextureBudget = 24 * 1024 * 1024
    private static let wardenTurnAngles: [Double] = [0, 0.48, 0.50, .pi / 4, .pi / 2, 3 * .pi / 4,
                                                      .pi, -3 * .pi / 4, -.pi / 2, -.pi / 4, -0.50, -0.48]
    private static let wardenPoseColumns = 7
    private static let tunnelEaterJawColumns = 6

    private let battle: Battle
    private let mapID: MapID
    private let robotID: RobotID
    private let bossAssetSector: String
    private let enemyAssetSector: String
    private let gridColors: SectorLighting
    private let floorTextureName: String
    private let showsPracticePerimeter: Bool
    private let feedback = BattleFeedback()
    private var gameSettings = GameSettings()
    var prefersReducedMotion: Bool { gameSettings.motion.reducesMotion(system: UIAccessibility.isReduceMotionEnabled) }
    private let battleCamera = SKCameraNode()
    private let floorTiles = BattleGroundTiles(side: BattleScene.floorTileSize, groundScale: BattleScene.groundScale)
    private let grid = BattleGroundTiles(side: BattleScene.gridTileSize, groundScale: BattleScene.groundScale)
    private let floorLight = SKSpriteNode()
    private var bounce = ProjectileReflections()
    private var reflectedShots = [SKSpriteNode]()
    private var reflectedColors = [UInt32]()
    private let worldPresentation = BattleWorldPresentation(groundScale: BattleScene.groundScale)
    private var groundWarnings = GroundWarningCoverage(groundScale: BattleScene.groundScale)
    private let threats = SKNode()
    private let hammerDriveArt = HammerDriveArt()
    private let snakeDriveArt = SnakeDriveArt()
    private let snakeDrivePickup = SnakeDriveArt()
    private var snakeStrikeArt: SnakeDriveStrikeArt?
    private var snakeDriveMountedAt: Double?
    private var snakeDriveTravelOrigin: CGPoint?
    private let spiderDriveArt = SpiderDriveArt()
    private let spiderDrivePickup = SpiderDriveArt()
    private var spiderWebArt: SpiderDriveWebArt?
    private var spiderDriveFit: (origin: CGPoint, startedAt: Double)?
    private let hammerDrivePickup = HammerDriveArt()
    private let hammerDriveFootprint = SKShapeNode(ellipseOf: CGSize(width: 25, height: 15))
    private var hammerCrackNodes: [Int: HammerCrackArt] = [:]
    private var hammerDriveMountedAt: Double?
    private var hammerDriveTravelOrigin: CGPoint?
    private let dashAfterimagePresentation = DashAfterimagePresentation(groundScale: BattleScene.groundScale)
    private let phaseBlinkArt = PhaseBlinkArt(groundScale: BattleScene.groundScale)
    private let phaseBlinkEffects = PhaseBlinkEffects(groundScale: BattleScene.groundScale)
    private let assemblyArt: AssemblyArt
    private let assemblyDim = SKSpriteNode(texture: nil, color: UIColor.iskra(0x02040A), size: .zero)
    private let assemblyExposure = SKSpriteNode(texture: nil, color: .white, size: .zero)
    private let battleEffects = BattleEffects(groundScale: BattleScene.groundScale)
    private let bossWrecks = BattleBossWreckPresentation()
    private let armoryPresentation: BattleArmoryPresentation
    private let rocketPresentation = BattleRocketPresentation()
    private let chassisPresentation: BattleChassisPresentation
    private let liveMixedHero = LiveHeroMeshPresentation(family: .mixedHero)
    private let liveEnemies = LiveEnemyMeshPresentation()
    private var combatLighting = CombatLighting()
    private let escorts = LiveEnemyMeshPresentation()
    private let liveHammer = LiveHammerMeshPresentation()
    private let liveSerpent = LiveSerpentMeshPresentation()
    private let liveWarden = LiveWardenMeshPresentation()
    private let liveSluice = LiveSluiceMeshPresentation()
    private let liveDockkeeper = LiveDockkeeperMeshPresentation()
    private let liveHive = LiveHiveMeshPresentation()
    private let liveReaper = LiveReaperMeshPresentation()
    private lazy var standardChassis = ChassisBuild(robot: robotID)
    private let actors = SKNode()
    private let uiOverlay = SKNode()
    private let skyguardTargetLockNode = SKShapeNode()
    private var skyguardTargetLockRadius: CGFloat = 0
    private let airRaidWake = SKShapeNode()
    private var sluiceCorridorGuide: SKShapeNode?
    private var sluiceCorridorLayout: (start: CGPoint, end: CGPoint, pixel: CGFloat)?
    private let muzzleSpark = SKShapeNode()
    private let muzzleCore = SKShapeNode()
    private let heroShadow = SKShapeNode(ellipseOf: CGSize(width: 40, height: 15))
    private let heroGroundLight = SKSpriteNode()
    private let exhaustLight = SKSpriteNode()
    private var exhaustPower:CGFloat = 0
    private let evolutionArt = EvolutionGroundArt()
    private let fittingLight = SKSpriteNode()
    private let heroRing = SKShapeNode(ellipseOf: CGSize(width: 44, height: 30))
    private let heroLocator = SKNode()
    private let heroLocatorKeyline = SKShapeNode()
    private let heroLocatorEdge = SKShapeNode()
    private let joystickTrack = SKShapeNode(circleOfRadius: BattleScene.joystickRadius)
    private let joystickThumb = SKShapeNode(circleOfRadius: BattleScene.joystickThumbRadius)

    private var didPrepareHammer = false
    private lazy var floorTexture = SKTexture(imageNamed: floorTextureName)
    private lazy var gridTexture = Self.makeGridTexture(palette: gridColors)
    private var characters = [Int: SKSpriteNode]()
    private var workshopBosses = [Int: WorkshopBossModel]()
    private var shadows = [Int: SKShapeNode]()
    private var skitterGaits = [Int: SkitterGait]()
    private var eliteRings = [Int: SKShapeNode]()
    private var frozenMarkers = [Int: SKShapeNode]()
    private var variantMarks = [Int: SKShapeNode]()
    private var coreShieldLinkNodes = [Int: BattleCoreShieldLinkNode]()
    private var hiveShieldNodes = [Int: HiveShieldNodeArt]()
    private var hiveCoreShield: SKShapeNode?
    private var hiveCoreShieldRadius: CGFloat?
    private lazy var hiveCoreArt = HiveCoreArt.make()
    private var hiveCoreArtMounted = false
    private var paintedHiveCoreID: Int?
    private lazy var arachnaWalkArt = ArachnaWalkArt.make(sector: bossAssetSector)
    private var arachnaWalkArtMounted = false
    private var paintedArachnaID: Int?
    private var fieldCaches = [Int: SKSpriteNode]()
    private var shots = [Int: SKSpriteNode]()
    private var heroProjectiles = [Int: BattlePlayerProjectileNode]()
    private var shotCorrections = [Int: ShotCorrection]()
    private let contactTrails=ContactTrails()
    private var webGlobs = [Int: BattleWebGlobNode]()
    private var rewards = [Int: FieldLootArt]()
    private var lootFocus = LootFocus()
    private var warningRings = [Int: BattleWarningNode]()
    private var dockkeeperGates = [DockkeeperShutterSide: BattleDockkeeperGateNode]()
    private var reaperGhosts = [Int: BattleReaperGhostNode]()
    private let projectionHero = LiveHeroMeshPresentation(family: .mixedHero)
    private var afterimagePose: LiveHeroMeshPresentation.Pose?
    private var activeDashSilhouette: (action: DashSilhouetteAction, fit: LiveMixedHeroFit,
                                       hidden: Set<LiveHeroMeshPresentation.MountPart>, art: HeroProjection)?
    private var dashMotionPreferenceObserver: NSObjectProtocol?
    private var tunnelEaterAcidTrail: BattleGroundTrailNode?
    private var hammerHotTrail: BattleGroundTrailNode?
    private var orbitalBossFittings = [BossID: OrbitalBossFitting]()
    private var textures = [String: SKTexture]()
    private var poseTextures = [String: CachedActorPose]()
    private var poseRecency = [String]()
    private var poseBytes = 0
    private var missingTextures = Set<String>()
    private lazy var actorFrames = Self.textureData(named: "ActorFrames")
    private lazy var orbitHiveRotorFrames = Self.textureData(named: "OrbitHiveRotorFrames")
    private lazy var hiveBroodRotorFrames = Self.textureData(named: "HiveBroodRotorFrames")
    private lazy var orbitMatriarchLeapFrames = Self.textureData(named: "OrbitMatriarchLeapFrames")
    private lazy var hiveColonySpiderLeapFrames = Self.textureData(named: "HiveColonySpiderLeapFrames")
    private lazy var hiveSerpentJawFrames = Self.textureData(named: "HiveSerpentJawFrames")
    private lazy var orbitDockkeeperGateFrames = Self.textureData(named: "OrbitDockkeeperGateFrames")
    private lazy var orbitReaperRoutineFrames = Self.textureData(named: "OrbitReaperRoutineFrames")
    private lazy var hiveCoreBladeRoutineFrames = Self.textureData(named: "HiveCoreBladeRoutineFrames")
    private lazy var orbitWardenRoutineFrames = Self.textureData(named: "OrbitWardenRoutineFrames")

    private var previousSpread = [Int: CGPoint]()
    private var currentSpread = [Int: CGPoint]()
    private var previous: BattleSnapshot {
        didSet {
            interpolationFrame = nil
            previousSpread = currentSpread
        }
    }
    private var interpolationFrame: InterpolationFrame?
    private var latest: BattleSnapshot {
        didSet { currentSpread = FieldLootSpread.offsets(for: latest.pickups, player: latest.playerPosition) }
    }
    private var phaseCameraOffset = CGPoint.zero
    private var suspendedCinematicSubframe: Double?
    private var frameTime: TimeInterval?
    private var remainder = 0.0
    private var lastHUDTime = -1.0
    private var lastCheckpointTime = 0.0
    private var lastWreckEventID = 0
    /// Keep the breach visible when the reward immediately schedules a
    /// close-up. The encounter clock is stopped during this one presentation beat.
    private struct TrophyHandoff {
        static let duration = 0.72
        let origin: CGPoint
        let radius: CGFloat
        let isFinal: Bool
        private(set) var elapsed = 0.0
        var playing: Bool { elapsed < Self.duration }

        @MainActor init?(snapshot: BattleSnapshot, previous: BattleSnapshot, map: MapID, quiet: Bool) {
            // The salvage picker already provides its own readable hold.
            // Only interrupt instant upgrades that would hide the explosion.
            let weapon: Bool
            if case .weapon? = snapshot.evolutionReward?.item {
                weapon = snapshot.evolutionReward?.boss != previous.evolutionReward?.boss
            } else { weapon = false }
            guard !quiet, snapshot.phase == .playing, !snapshot.bossSalvagePending,
                  previous.chassisAssembly == nil, snapshot.chassisAssembly != nil || weapon,
                  snapshot.hud.bossesDefeated == previous.hud.bossesDefeated + 1,
                  let event = snapshot.visualEvents.last(where: {
                      $0.kind == .bossBreak && $0.bossBreak != nil && $0.bossBreak?.parentID == nil
                          && $0.id > (previous.visualEvents.last?.id ?? -1)
                  }) else { return nil }
            isFinal = snapshot.hud.bossesDefeated == (snapshot.isQuickSortie
                ? BattleConfiguration.quickSortieBosses.count : map.data.bosses.count)
            origin = BattleScene.project(event.position)
            radius = CGFloat(event.radius)
        }

        mutating func advance(by delta: TimeInterval, quiet: Bool) {
            elapsed = quiet ? Self.duration : min(Self.duration, elapsed + min(1.0/12.0, max(0,delta)))
        }

        /// The player stays on screen, even for an off-screen kill. Pan briefly
        /// into the blast, then return to the exact framing the upgrade expects.
        func framing(ground: CGPoint, width: CGFloat, height: CGFloat) -> (pan: CGPoint, scale: CGFloat) {
            func smooth(_ v: Double) -> Double {
                let t = min(1,max(0,v))
                return t*t*(3-2*t)
            }
            let x = origin.x - ground.x
            let y = origin.y + 0.66*radius - ground.y
            let weight = CGFloat(smooth(elapsed/0.18)*smooth((Self.duration-elapsed)/0.31))
            let dx = max(-0.31*width,min(0.31*width,0.41*x))
            let dy = max(-0.30*height,min(0.30*height,0.41*y))
            let padding = min(0.23*width,1.52*radius)
            let extent = max((abs(x-dx)+padding)*2/max(1,width),(abs(y-dy)+padding)*2/max(1,height))
            let scale = 1 + weight*min(0.32,max(0,extent-1))
            return (CGPoint(x:dx*weight,y:dy*weight), scale)
        }
    }

    private var trophyShot: TrophyHandoff?
    // Short, already presented flashes must not be replayed on the frozen
    // contact frame when a reward hands the camera back to combat.
    private var consumedVolleyAt: Double?
    private func liveEffects(at time: Double) -> [WeaponEffectState] {
        guard let end = consumedVolleyAt else { return latest.weaponEffects }
        guard time < end + TrophyHandoff.duration else {
            consumedVolleyAt = nil
            return latest.weaponEffects
        }
        return latest.weaponEffects.filter { effect in
            WeaponVisualBudget.carriesOver(effect.kind, start: effect.time, duration: effect.duration,
                                            after: end, heldFor: TrophyHandoff.duration)
        }
    }
    private var liveChassisEffects: [ChassisEffectState] {
        guard let end = consumedVolleyAt else { return latest.chassisEffects }
        return latest.chassisEffects.filter {
            WeaponVisualBudget.carriesOver($0.kind, start: $0.time, duration: $0.duration,
                                            after: end, heldFor: TrophyHandoff.duration)
        }
    }
    var showsTrophyWreck: Bool { trophyShot?.playing == true && latest.phase == .playing }
    private var victoryWreckElapsed: Double?
    private var suspended = false
    // Opt in from Xcode. No overlay or work per pixel in a normal build.
    private var cadenceLog: SceneFramePacing? = ProcessInfo.processInfo.arguments.contains("-IskraFrameReport")
        ? SceneFramePacing() : nil
    private var dashQueued = false
    private var overdriveQueued = false
    private var joystickTouch: UITouch?
    private var joystickOrigin = CGPoint.zero
    private var combatHeaderInset: CGFloat = 0
    private var combatDockInset: CGFloat = 0
    private var joystickCurrent = CGPoint.zero
    private var movement = Vector2.zero
    private var chassisGait = ChassisGait()
    private var previousChassisGait = ChassisGait()
    private var serpentineMotion = SerpentineTail()
    private var previousSerpentineMotion = SerpentineTail()
    private var mixedHeroSelection: (chassis: ChassisBuild, form: ChassisForm, loadout: RobotLoadout,
                                     wrist: MountSlot?, fit: LiveMixedHeroFit?, sockets: Set<String>)?
    private var heroSockets: [String: CGPoint] = [:]
    private var preparedAssemblyID: Int?
    private var weaponFitting: WeaponFitting?
    var fittingMount: EquippedWeapon? { weaponFitting?.mount }
    var fittingBeforeMount: EquippedWeapon? {
        guard let stage = weaponFitting else { return nil }
        return stage.before[stage.mount.slot]
    }
    private var chassisDynamics = ChassisDynamics()
    private var mixedHeroRackLaunches: [MountSlot: Double] = [:]

    private struct CachedActorPose {
        let textures: [SKTexture]
        let estimatedBytes: Int
    }

    private enum DashSilhouetteAction: Equatable {
        case leap(Double)
        case blink(Double)
    }

    private struct InterpolationFrame {
        let enemies: [Int: EnemyState]
        let projectiles: [Int: ProjectileState]
        let webs: [Int: WebGlobFlightState]
        let pickups: [Int: Vector2]

        init(_ snapshot: BattleSnapshot) {
            enemies = Dictionary(uniqueKeysWithValues: snapshot.enemies.map { ($0.id, $0) })
            projectiles = Dictionary(uniqueKeysWithValues: snapshot.projectiles.map { ($0.id, $0) })
            webs = Dictionary(uniqueKeysWithValues: snapshot.webGlobFlights.map { ($0.id, $0) })
            pickups = Dictionary(uniqueKeysWithValues: snapshot.pickups.map { ($0.id, $0.position) })
        }
    }

    private struct SkitterGait {
        private static let strideLength = 24.0
        private static let hopDuration = 0.17
        private var position: Vector2
        private var course: Double
        private var previousDistance: Double
        private var distance: Double
        private var turnAt: Double?
        private var moving = false

        init(_ enemy: EnemyState) {
            position = enemy.position
            course = enemy.heading
            distance = Double(enemy.id % 4) * Self.strideLength / 4
            previousDistance = distance
        }

        mutating func advance(_ enemy: EnemyState, at time: Double) {
            let travel = hypot(enemy.position.x - position.x, enemy.position.y - position.y)
            position = enemy.position
            previousDistance = distance
            moving = travel > 0.001 && !enemy.activeStatuses.contains(.frozen)
            guard moving else {
                course = enemy.heading
                turnAt = nil
                return
            }
            distance += travel
            let turn = enemy.heading - course
            if abs(atan2(sin(turn), cos(turn))) >= 0.62, time - (turnAt ?? -.infinity) >= 0.24 {
                course = enemy.heading
                turnAt = time
            }
        }

        func pose(heading: Int, at time: Double, fraction: CGFloat, reduceMotion: Bool)
            -> (frame: Int, spread: CGFloat, lift: CGFloat) {
            // These are the widest planted poses in the authored mirrored headings.
            let planted = [0, 1, 1, 3, 0][heading]
            guard moving, !reduceMotion else { return (planted, 1.08, 0) }
            let phase = stridePhase(fraction: fraction)
            // Hold the footfall slightly longer so the extended legs read at phone scale.
            let step = phase < 0.32 ? 0 : min(3, 1 + Int((phase - 0.32) * 3 / 0.68))
            let spread = 1.05 + 0.05 * CGFloat(1 - sin(.pi * phase))
            let hop = (time - (turnAt ?? -.infinity)) / Self.hopDuration
            let lift = hop >= 0 && hop < 1 ? 2.8 * CGFloat(sin(.pi * hop)) : 0
            return ((planted + step) % 4, spread, lift)
        }

        func stridePhase(fraction: CGFloat) -> Double {
            let walked = previousDistance + (distance - previousDistance) * Double(fraction)
            return (walked / Self.strideLength).truncatingRemainder(dividingBy: 1)
        }
    }

    private var lastPlayerShotID = 0

    var onSnapshot: ((BattleSnapshot) -> Void)?
    var onCheckpoint: ((BattleCheckpoint, Bool) -> Void)?
    var pollGamepad: (() -> Vector2)?
    var currentSnapshot: BattleSnapshot { latest }
    var showsVictoryWreck: Bool { victoryWreckElapsed != nil }
    private(set) var encounterViewport: PrototypeOverdriveViewport?
    var chassisWeaponMovesRemaining: Int { battle.chassisWeaponMovesRemaining }

    init(map: MapID, robot: RobotID, seed: UInt64, configuration: BattleConfiguration = .init(),
         startingLoadout: RobotLoadout? = nil,
         sandbox: Bool = false, permanentUpgrades: PermanentBonuses = PermanentBonuses(),
         startingChassis: ChassisBuild? = nil, chassisAchievements: Set<String> = [],
         startingPracticeScenario: WorkshopPracticeScenario? = nil, startingDuelArmor: WorkshopDuelArmor = .standard,
         startingOperation: OperationID? = nil,
         startingBuildGoal: BuildGoal? = nil, startingCampaignProtocol: CampaignProtocol? = nil,
         unlockedCampaignProtocols: Set<CampaignProtocol> = [], startingAbilityTrial: WorkshopAbilityTrial? = nil,
         startingSupplementalArena: SupplementalSectorID? = nil,
         startingSupplementalExpedition: SupplementalSectorID? = nil,
         discoveredChassisAssemblies: Set<String> = [], startingModulePractice: WorkshopModulePractice? = nil,
         restoredBattle: Battle? = nil, checkpointSetup: BattleCheckpoint.Setup? = nil, checkpointRunID: UUID? = nil) {
        let battle: Battle
        if let restoredBattle {
            battle = restoredBattle
        } else if let checkpointSetup, let checkpointRunID {
            battle = checkpointSetup.makeBattle(runID: checkpointRunID)
        } else {
            battle = Battle(map: map, robot: robot, seed: seed, configuration: configuration, armoryEnabled: true,
                            startingLoadout: startingLoadout, sandbox: sandbox, permanentUpgrades: permanentUpgrades,
                            startingChassis: startingChassis, chassisAchievements: chassisAchievements,
                            startingPracticeScenario: startingPracticeScenario, startingDuelArmor: startingDuelArmor,
                            startingOperation: startingOperation,
                            startingBuildGoal: startingBuildGoal, startingCampaignProtocol: startingCampaignProtocol,
                            unlockedCampaignProtocols: unlockedCampaignProtocols, startingAbilityTrial: startingAbilityTrial,
                            startingSupplementalArena: startingSupplementalArena,
                            startingSupplementalExpedition: startingSupplementalExpedition,
                            discoveredChassisAssemblies: discoveredChassisAssemblies,
                            startingModulePractice: startingModulePractice)
        }
        self.battle = battle
        let supplementalSector = startingSupplementalExpedition ?? startingSupplementalArena
        let selectedMap = supplementalSector == nil ? startingOperation?.data.map ?? map : map
        mapID = selectedMap
        robotID = robot
        bossAssetSector = startingSupplementalExpedition?.rawValue ?? selectedMap.rawValue
        enemyAssetSector = supplementalSector?.rawValue ?? selectedMap.rawValue
        let usesOperationFloor = supplementalSector == nil && (startingOperation == .beacon || startingOperation == .intercept)
        gridColors = SectorLighting.forArena(selectedMap, supplemental: supplementalSector, operation: usesOperationFloor)
        let floorSuffix = usesOperationFloor ? "-operation" : ""
        floorTextureName = "arena-floor-\(supplementalSector?.rawValue ?? selectedMap.rawValue)\(floorSuffix)"
        showsPracticePerimeter = supplementalSector == nil && startingOperation == nil
            && (startingPracticeScenario != nil || startingAbilityTrial != nil)
        armoryPresentation = BattleArmoryPresentation(robot: robot, groundScale: Self.groundScale)
        chassisPresentation = BattleChassisPresentation(robot: robot, groundScale: Self.groundScale)
        assemblyArt = AssemblyArt(robot: robot)
        let initial = battle.snapshot
        latest = initial
        previous = initial
        let initialSpread = FieldLootSpread.offsets(for: initial.pickups, player: initial.playerPosition)
        currentSpread = initialSpread
        previousSpread = initialSpread
        super.init(size: CGSize(width: 390, height: 844))
        scaleMode = .resizeFill
        backgroundColor = .iskra(gridColors.ground)
        isUserInteractionEnabled = true
        if restoredBattle != nil {
            suspended = true
            feedback.setSuspended(true)
            // Old break events belong to the previous scene that supplied their geometry.
            lastWreckEventID = initial.visualEvents.last?.id ?? 0
            lastPlayerShotID = initial.playerShot?.id ?? 0
            if initial.chassis?.hasBranch(.legs, .g) == true {
                serpentineMotion.reset(at: initial.playerPosition, heading: initial.playerOrientation.legsHeading)
                previousSerpentineMotion = serpentineMotion
            }
        }
        lastCheckpointTime = initial.visualTime
        battle.setChassisAssemblyReducedMotion(prefersReducedMotion)
        configureLayers()
        FieldLootArt.prepare()
        sizeCameraAndGrid()
        let initialBuild = initial.chassisAssembly?.displayChassis ?? initial.chassis
        if let mixed = LiveMixedHeroFit.match(robot: robot, chassis: initialBuild, loadout: initial.loadout,
                                              displayForm: initial.chassisAssembly?.displayForm) {
            LiveHeroMeshPresentation.prepareMixedHero(mixed)
        }
        let scheduledBosses = startingSupplementalExpedition?.definition.bossSchedule.map(\.id) ?? selectedMap.data.bosses
        if scheduledBosses.contains(.hammer) {
            // Queue every motion while the hero is still in the opening wave.
            // Waiting for contact here used to request seven assets at once.
            LiveHammerMeshPresentation.prepare(sector: bossAssetSector)
            didPrepareHammer = true
        }
        if scheduledBosses.contains(.serpent) { LiveSerpentMeshPresentation.prepare(sector: bossAssetSector) }
        if scheduledBosses.contains(.warden) { LiveWardenMeshPresentation.prepare(sector: bossAssetSector) }
        if scheduledBosses.contains(.sluice) { LiveSluiceMeshPresentation.prepare(sector: bossAssetSector) }
        if scheduledBosses.contains(.dockkeeper) { LiveDockkeeperMeshPresentation.prepare(sector: bossAssetSector) }
        if scheduledBosses.contains(.hive) { LiveHiveMeshPresentation.prepare(sector: bossAssetSector) }
        if scheduledBosses.contains(.reaper) { LiveReaperMeshPresentation.prepare(sector: bossAssetSector) }
        renderWorld(fraction: 1)
    }

    required init?(coder: NSCoder) { return nil }

    override func didMove(to view: SKView) {
        let openingHulls = ["bug", "tank", "gunner", "kami", "wingdrone", "spitter", "charger",
                            "charger-wind", "charger-dash", "blinker", "medic", "mini", "shielder"]
        LiveHeroMeshPresentation.warmEnemyModels(openingHulls.map { enemyAssetSector + "-" + $0 }
            + VanguardKind.allCases.map { "vanguard-" + $0.rawValue }
            + ["escort-pair","escort-orbiter","escort-halo","escort-wasp"])
        view.isMultipleTouchEnabled = true
        battle.setChassisAssemblyReducedMotion(prefersReducedMotion)
        feedback.prepare()
        feedback.observe(snapshot: latest)
        if dashMotionPreferenceObserver == nil {
            dashMotionPreferenceObserver = NotificationCenter.default.addObserver(
                forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshMotionPreference() }
            }
        }
        resetClock()
        sizeCameraAndGrid()
        renderWorld(fraction: 1)
    }

    override func willMove(from view: SKView) {
        finishVictoryWreck()
        stopInput()
        resetClock()
        liveEnemies.removeAll()
        liveHammer.hide()
        liveSerpent.removeAll()
        liveWarden.hide()
        liveSluice.hide()
        liveDockkeeper.hide()
        liveHive.hide()
        liveReaper.hide()
        bossWrecks.clear()
        if let dashMotionPreferenceObserver {
            NotificationCenter.default.removeObserver(dashMotionPreferenceObserver)
            self.dashMotionPreferenceObserver = nil
        }
        dashAfterimagePresentation.render([], time: latest.visualTime, viewport: .zero, reduceMotion: true, silhouette: nil)
        phaseBlinkArt.isHidden = true
        phaseBlinkEffects.speedLines.isHidden = true
        assemblyArt.isHidden = true
        assemblyArt.speedLines.isHidden = true
        assemblyDim.isHidden = true
        assemblyExposure.isHidden = true
        activeDashSilhouette = nil
        afterimagePose = nil
        projectionHero.recycle()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        if oldSize != size, joystickTouch != nil { releaseJoystick() }
        sizeCameraAndGrid()
        renderWorld(fraction: suspendedCinematicSubframe.map { CGFloat($0 / Self.tick) } ?? 1,
                    subframe: suspendedCinematicSubframe ?? 0)
    }

    override func update(_ currentTime: TimeInterval) {
        if cadenceLog != nil { sampleCadence(at: currentTime) }
        let controllerMovement = pollGamepad?() ?? .zero
        guard !suspended else {
            resetClock()
            return
        }
        if showsTrophyWreck {
            let dt = currentTime - (frameTime ?? currentTime)
            frameTime = currentTime
            let start = trophyShot?.elapsed ?? 0
            trophyShot?.advance(by: dt, quiet: prefersReducedMotion)
            bossWrecks.advanceHeldClock(by: (trophyShot?.elapsed ?? start) - start)
            if !showsTrophyWreck {
                consumedVolleyAt = latest.visualTime
                fitEvolutionReward()
                if trophyShot?.isFinal == false { trophyShot = nil }
            }
            renderWorld(fraction: 1)
            if !showsTrophyWreck { publishSnapshot() }
            return
        }
        // The next hand may already be queued. Keep its choices hidden until
        // the attachment is seated, without advancing combat or the replay.
        if var stage = weaponFitting {
            let previousProgress = stage.progress
            let dt = min(5 * Self.tick, max(0, currentTime - (frameTime ?? currentTime)))
            bossWrecks.advanceHeldClock(by: dt)
            stage.advance(seconds: dt, cinematic: true)
            feedback.observeInstallation(stage, from: previousProgress)
            weaponFitting = stage.isComplete ? nil : stage
            frameTime = currentTime
            renderWorld(fraction: 1)
            if stage.isComplete {
                stopInput()
                resetClock()
                publishSnapshot()
            }
            return
        }
        guard latest.phase == .playing else {
            if showsVictoryWreck { advanceVictoryWreck(to: currentTime) } else { resetClock() }
            return
        }
        defer { frameTime = currentTime }
        guard let frameTime else { return }

        liveEnemies.recordFrame(at: currentTime)

        // Bound catch-up after a stall. Foregrounding always starts with a fresh clock.
        let activeThrust = latest.isDashing && latest.dashLaunchPoint != nil
            && latest.overdriveTransitionElapsed == nil && latest.chassisAssembly == nil && !latest.bossSalvagePending
        let playbackRate = activeThrust && !prefersReducedMotion ? PhaseBlinkSplit.dashPlaybackRate : 1
        remainder += min(max(currentTime - frameTime, 0), 5 * Self.tick) * playbackRate
        var advanced = false
        let wasMorphing = latest.overdriveTransitionElapsed != nil
        let previousAssembly = latest.chassisAssembly?.id
        let previousAssemblyCommit = latest.chassisAssemblyCommit?.id
        let previousSalvagePending = latest.bossSalvagePending
        let previousBoss = latest.hud.boss
        let previousBossPhase = latest.hud.bossPhase
        while remainder + 1e-8 >= Self.tick, latest.phase == .playing {
            let stepMovement = joystickTouch == nil ? controllerMovement : movement
            previous = latest
            battle.step(seconds: Self.tick, movement: stepMovement, dash: dashQueued, overdrive: overdriveQueued)
            dashQueued = false
            overdriveQueued = false
            latest = battle.snapshot
            advanceSkitterGaits()
            let visualStep = latest.visualTime - previous.visualTime
            advancePhaseCamera(seconds: visualStep)
            if previous.chassisAssembly == nil, latest.chassisAssembly != nil { stopInput() }
            if !previous.bossSalvagePending, latest.bossSalvagePending { stopInput() }
            let distance = hypot(latest.playerPosition.x - previous.playerPosition.x,
                                 latest.playerPosition.y - previous.playerPosition.y)
            if latest.chassis?.hasBranch(.legs, .g) == true {
                let heading = latest.playerOrientation.legsHeading
                previousSerpentineMotion = serpentineMotion
                if beginsPhaseBlink || previous.chassis?.hasBranch(.legs, .g) != true {
                    serpentineMotion.reset(at: latest.playerPosition, heading: heading)
                    previousSerpentineMotion = serpentineMotion
                } else {
                    serpentineMotion.advance(to: latest.playerPosition, heading: heading)
                }
            }
            let before = chassisGait.footfall
            previousChassisGait = chassisGait
            chassisGait.advance(seconds: Self.tick, movement: stepMovement, distance: distance, speed: battle.undilatedWalkingSpeed,
                                 build: latest.chassis, robot: robotID,
                                 walkingAllowed: !latest.isDashPoseActive && latest.phaseBlinkSplit == nil
                                     && latest.overdriveTransitionElapsed == nil && latest.chassisAssembly == nil,
                                 backpedaling: latest.playerOrientation.isBackpedaling)
            let legs = latest.chassis?[.legs]
            let hasFeet = latest.chassis?.hovers != true
                && ((legs?.rank ?? 0) < ChassisBuild.branchRank || legs?.branch == .d || legs?.branch == .f)
            if hasFeet, before != chassisGait.footfall, distance > 0.001, !prefersReducedMotion {
                let side: CGFloat = chassisGait.footfall == 1 ? -1 : 1
                let facing = latest.playerOrientation.legsHeading
                let position = Self.project(latest.playerPosition)
                let foot = CGPoint(x: position.x + side * CGFloat(sin(facing)) * 5,
                                   y: position.y - side * CGFloat(cos(facing)) * 4)
                battleEffects.footfall(at: foot, time: latest.visualTime)
            }
            feedback.observe(snapshot: latest)
            remainder = max(0, remainder - Self.tick)
            advanced = true
            if latest.hud.bossesDefeated != previous.hud.bossesDefeated,
               let shot = TrophyHandoff(snapshot: latest, previous: previous, map: mapID, quiet: prefersReducedMotion) {
                trophyShot = shot
                // Keep the result and checkpoint intact. Both clocks are
                // stopped until the camera is back at the fitting origin.
                stopInput()
                remainder = 0
                break
            }
            fitEvolutionReward()
            if weaponFitting != nil { stopInput(); remainder = 0; break }
        }
        let phaseChanged = latest.phase != .playing
        if phaseChanged { stopInput() }
        renderWorld(fraction: phaseChanged || showsTrophyWreck ? 1 : CGFloat(remainder / Self.tick),
                    subframe: phaseChanged || showsTrophyWreck ? 0 : remainder)
        if advanced {
            let morphChanged = wasMorphing != (latest.overdriveTransitionElapsed != nil)
            let assemblyChanged = previousAssembly != latest.chassisAssembly?.id
                || previousAssemblyCommit != latest.chassisAssemblyCommit?.id
            let salvageChanged = previousSalvagePending != latest.bossSalvagePending
            let bossChanged = previousBoss != latest.hud.boss || previousBossPhase != latest.hud.bossPhase
            let checkpointBoundary = phaseChanged || assemblyChanged || salvageChanged || bossChanged
            if checkpointBoundary || latest.visualTime - lastCheckpointTime >= Self.checkpointInterval {
                saveCheckpoint(immediate: false)
            }
            if phaseChanged || morphChanged || assemblyChanged || salvageChanged || showsTrophyWreck ||
                weaponFitting != nil || latest.visualTime - lastHUDTime >= 0.099 {
                publishSnapshot()
            }
        }
    }

    func requestDash() {
        guard !suspended, !showsTrophyWreck, weaponFitting == nil, latest.phase == .playing, latest.overdriveTransitionElapsed == nil,
              latest.chassisAssembly == nil, !latest.bossSalvagePending else { return }
        dashQueued = true
    }

    func requestOverdrive() {
        guard !suspended, !showsTrophyWreck, weaponFitting == nil, latest.phase == .playing, latest.overdriveTransitionElapsed == nil,
              latest.chassisAssembly == nil, !latest.bossSalvagePending else { return }
        overdriveQueued = true
    }

    func setSuspended(_ suspended: Bool) {
        guard self.suspended != suspended else { return }
        if suspended, latest.phase == .playing,
           latest.phaseBlinkSplit != nil || phaseCameraOffset != .zero || latest.chassisAssembly != nil {
            suspendedCinematicSubframe = remainder
        }
        self.suspended = suspended
        feedback.setSuspended(suspended)
        if suspended { finishVictoryWreck() }
        stopInput()
        resetClock()
        if let subframe = suspendedCinematicSubframe {
            // Freeze the frame the player saw, including the time between simulation ticks.
            if !suspended {
                remainder = subframe
                suspendedCinematicSubframe = nil
            }
            renderWorld(fraction: CGFloat(subframe / Self.tick), subframe: subframe)
        } else {
            previous = latest
            renderWorld(fraction: 1)
        }
        if suspended { flushCheckpoint() }
    }

    func flushCheckpoint() { saveCheckpoint(immediate: true) }

    private func saveCheckpoint(immediate: Bool) {
        guard latest.result == nil, let onCheckpoint else { return }
        lastCheckpointTime = latest.visualTime
        guard let checkpoint = battle.makeCheckpoint() else { return }
        onCheckpoint(checkpoint, immediate)
    }

    func applyGameSettings(_ settings: GameSettings) {
        gameSettings = settings
        feedback.setVolume(settings.effectsVolume)
        refreshMotionPreference()
    }

    private func refreshMotionPreference() {
        let reducedMotion = prefersReducedMotion
        battle.setChassisAssemblyReducedMotion(reducedMotion)
        let endFitting = reducedMotion && weaponFitting?.quiet == false
        if endFitting {
            weaponFitting = nil
            resetClock()
            publishSnapshot()
        }
        let redraw = endFitting || latest.phaseBlinkSplit != nil || latest.chassisAssembly != nil || latest.bossSalvagePending
        if redraw {
            let subframe = suspendedCinematicSubframe ?? (!suspended && latest.phase == .playing ? remainder : nil)
            renderWorld(fraction: subframe.map { CGFloat($0 / Self.tick) } ?? 1, subframe: subframe ?? 0)
        }
        if reducedMotion {
            bossWrecks.clear()
            finishVictoryWreck()
            dashAfterimagePresentation.render([], time: latest.visualTime, viewport: .zero, reduceMotion: true, silhouette: nil)
        }
    }

    func chooseUpgrade(_ upgrade: Upgrade) {
        guard latest.phase == .choosingUpgrade, weaponFitting == nil else { return }
        battle.choose(upgrade)
        finishCommand()
    }

    var additionalMountChoices: [ArmoryChoice] {
        weaponFitting == nil ? battle.additionalMountChoices : []
    }

    func rankOptions(for choice: ArmoryChoice) -> [ArmoryChoice] {
        weaponFitting == nil ? battle.rankOptions(for: choice) : []
    }

    func accepts(_ choice: ArmoryChoice) -> Bool {
        guard weaponFitting == nil, latest.phase == .choosingUpgrade else { return false }
        return latest.armoryChoices.contains(choice) || battle.additionalMountChoices.contains(choice)
            || battle.alternateRankChoices.contains(choice)
    }

    func chooseArmory(_ choice: ArmoryChoice) {
        guard accepts(choice) else { return }
        battle.choose(choice)
        finishCommand(revealing: choice.weapon, slot: choice.slot)
    }

    func cancelChassisBranch() {
        guard latest.choosingChassisPart != nil else { return }
        battle.cancelChassisBranchChoice()
        finishCommand()
    }

    func installEditionReserve() {
        guard suspended, battle.installCampaignEditionReserve() else { return }
        finishCommand()
    }

    func installHammerDrive(_ mount: BossSalvageMount) {
        guard suspended || latest.hammerSalvagePending else { return }
        let pickup = latest.hammerSalvageOrigin.map { Self.project($0) }
        guard battle.installHammerDrive(mount) else { return }
        hammerDriveMountedAt = latest.visualTime
        hammerDriveTravelOrigin = pickup
        finishCommand()
        feedback.hammerDriveInstalled()
    }

    func installSnakeDrive(_ mount: SnakeSalvageMount) {
        guard suspended || latest.snakeSalvagePending else { return }
        let pickup = latest.snakeSalvageOrigin.map { Self.project($0) }
        guard battle.installSnakeDrive(mount) else { return }
        snakeDriveMountedAt = latest.visualTime
        snakeDriveTravelOrigin = pickup
        finishCommand()
        feedback.hammerDriveInstalled()
    }

    func storeSnakeDrive() {
        guard battle.storeSnakeDrive() else { return }
        finishCommand()
    }

    func installSpiderDrive(_ mount: SpiderSalvageMount) {
        guard suspended || latest.spiderSalvagePending else { return }
        let pickup = latest.spiderSalvageOrigin.map(Self.project)
        guard battle.installSpiderDrive(mount) else { return }
        spiderDriveFit = pickup.map { ($0, latest.visualTime) }
        finishCommand()
        feedback.hammerDriveInstalled()
    }

    func storeSpiderDrive() {
        guard battle.storeSpiderDrive() else { return }
        finishCommand()
    }

    func repositionChassisWeapon(from origin: MountSlot, to slot: MountSlot) {
        guard suspended, battle.repositionChassisWeapon(from: origin, to: slot) else { return }
        finishCommand()
    }

    func selectChassisFamily(_ family: ChassisFamily) {
        guard suspended, battle.selectChassisFamily(family) else { return }
        finishCommand()
    }

    func selectChassisFormProfile(_ profile: ChassisFormPath) {
        guard suspended, battle.selectChassisFormProfile(profile) else { return }
        finishCommand()
    }

    func buildGoalProgress(for goal: BuildGoal) -> BuildGoalProgress? { battle.buildGoalProgress(for: goal) }

    func setBuildGoal(_ goal: BuildGoal?) -> Bool {
        guard suspended, battle.setBuildGoal(goal) else { return false }
        finishCommand()
        return true
    }

    func setEvolutionPlan(_ evolution: EvolutionID, at slot: MountSlot? = nil) -> Bool {
        guard suspended, battle.setEvolutionPlan(evolution, at: slot) else { return false }
        finishCommand()
        return true
    }

    func rerollArmory() {
        guard latest.phase == .choosingUpgrade, weaponFitting == nil, battle.rerollArmoryChoices() else { return }
        finishCommand()
    }

    func banishArmory(_ choice: ArmoryChoice) {
        guard latest.phase == .choosingUpgrade, weaponFitting == nil, battle.banish(choice) else { return }
        finishCommand()
    }

    func withdraw() {
        guard latest.result == nil else { return }
        battle.withdraw()
        finishCommand()
    }

    private func fitEvolutionReward() {
        guard latest.evolutionReward?.boss != previous.evolutionReward?.boss,
              case .weapon(let mount)? = latest.evolutionReward?.item, let prior = previous.loadout else { return }
        beginFitting(from: prior, weapon: mount.weapon, slot: mount.slot)
    }

    private func beginFitting(from prior: RobotLoadout, weapon: WeaponID, slot: MountSlot?) {
        guard let next = latest.loadout, let chassis = latest.chassis,
              latest.result == nil, !latest.bossSalvagePending, latest.chassisAssembly == nil,
              let stage = WeaponFitting(before: prior, after: next, weapon: weapon, slot: slot, quiet: prefersReducedMotion) else { return }
        weaponFitting = stage
        if let fit = LiveMixedHeroFit.match(robot: robotID, chassis: chassis, loadout: next, isolating: stage.mount.slot) {
            LiveHeroMeshPresentation.prepareMixedHero(fit)
        }
    }

    private func finishCommand(revealing weapon: WeaponID? = nil, slot: MountSlot? = nil) {
        let prior = latest.loadout
        latest = battle.snapshot
        // The player can alter a mount or redeem a reserve from the pause
        // screen. Never resume the close-up with a stale set of sockets.
        if let stage = weaponFitting, latest.loadout != stage.after || latest.result != nil ||
            latest.chassisAssembly != nil || latest.bossSalvagePending {
            weaponFitting = nil
        }
        if let weapon, let prior { beginFitting(from: prior, weapon: weapon, slot: slot) }
        previous = latest
        stopInput()
        resetClock()
        renderWorld(fraction: 1)
        feedback.observe(snapshot: latest)
        saveCheckpoint(immediate: suspended)
        publishSnapshot()
    }

    private func sampleCadence(at time: TimeInterval) {
        let stage: SceneFramePacing.Phase
        if suspended { return }
        if weaponFitting != nil { stage = .fitting }
        else if showsVictoryWreck || showsTrophyWreck { stage = .wreck }
        else if latest.phase != .playing || latest.bossSalvagePending { return }
        else if latest.chassisAssembly != nil { stage = .chassis }
        else if let boss = latest.hud.boss { stage = .boss(boss) }
        else { stage = .wave(afterBosses: latest.hud.bossesDefeated) }
        if let report = cadenceLog?.record(at: time, phase: stage, enemies: latest.enemies.count,
                                           projectiles: latest.projectiles.count) {
            logCadence(report)
        }
    }

    private func logCadence(_ report: SceneFramePacing.Report) {
        let section: String = switch report.phase {
        case .boss(let id): "boss-" + id.rawValue
        case .wave(let cleared): "wave-\(cleared)"
        case .fitting: "weapon"
        case .chassis: "chassis"
        case .wreck: "wreck"
        }
        let heat: String
        #if os(iOS)
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: heat = "nominal"
        case .fair: heat = "fair"
        case .serious: heat = "serious"
        case .critical: heat = "critical"
        @unknown default: heat = "unknown"
        }
        #else
        heat = "unknown"
        #endif
        let stats = String(format: "avg=%.2f p95=%.2f max=%.2f", locale: Locale(identifier: "en_US_POSIX"),
                           report.meanMS, report.p95MS, report.worstMS)
        let line = "IskraFrame \(section) n=\(report.count) \(stats) ms overBudget=\(report.overBudget)"
            + " over25=\(report.over25MS) over33=\(report.over33MS) over50=\(report.over50MS)"
            + " peakEnemies=\(report.peakEnemies) peakShots=\(report.peakProjectiles)"
            + " worstEnemies=\(report.enemiesAtWorst) worstShots=\(report.projectilesAtWorst) thermal=\(heat)"
        NSLog("%@", line)
    }

    private func resetClock() {
        if let report = cadenceLog?.finish() { logCadence(report) }
        frameTime = nil
        remainder = 0
    }

    private func publishSnapshot() {
        lastHUDTime = latest.visualTime
        onSnapshot?(latest)
    }

    private func advanceVictoryWreck(to currentTime: TimeInterval) {
        guard let elapsed = victoryWreckElapsed else { return }
        let frameDelta = min(max(currentTime - (frameTime ?? currentTime), 0), 5 * Self.tick)
        frameTime = currentTime
        let advanced = elapsed + frameDelta
        victoryWreckElapsed = advanced
        // Combat is sealed. Keep sampling the mounted machinery, wakes and
        // lighting on a visual-only clock until the last panels have cooled.
        renderWorld(fraction: 1)
        if advanced >= BattleBossWreckPresentation.endingHold || !bossWrecks.isActive { finishVictoryWreck() }
    }

    private func finishVictoryWreck() {
        guard showsVictoryWreck else { return }
        victoryWreckElapsed = nil
        bossWrecks.clear()
        resetClock()
        publishSnapshot()
    }

    private func configureLayers() {
        grid.zPosition = 0.1
        dashAfterimagePresentation.zPosition = 1.75
        armoryPresentation.groundCueLayer.zPosition = 1.6
        phaseBlinkArt.zPosition = 1.8
        phaseBlinkEffects.zPosition = 1.9
        threats.zPosition = BattleThreatLayer.ground
        battleEffects.zPosition = BattleAssemblyLayers.worldEffects
        actors.zPosition = 10
        addChild(floorTiles)
        addChild(grid)
        addChild(worldPresentation)
        if showsPracticePerimeter {
            let width = CGFloat(WorkshopPracticeScenario.halfWidth)
            let height = CGFloat(WorkshopPracticeScenario.halfHeight) * Self.groundScale
            let rect = CGRect(x: -width, y: -height, width: 2 * width, height: 2 * height)
            let perimeter = SKShapeNode(rect: rect)
            perimeter.strokeColor = UIColor.iskraCyan.withAlphaComponent(0.47)
            perimeter.lineWidth = 1.6
            perimeter.zPosition = 1
            addChild(perimeter)
        }
        addChild(armoryPresentation.groundCueLayer)
        addChild(dashAfterimagePresentation)
        addChild(phaseBlinkArt)
        addChild(phaseBlinkEffects)
        addChild(threats)
        hammerDriveFootprint.name = "hammer-drive-footprint"
        hammerDriveFootprint.fillColor = UIColor.iskra(0x895B36).withAlphaComponent(0.19)
        hammerDriveFootprint.strokeColor = UIColor.iskra(0xFFC186)
        hammerDriveFootprint.lineWidth = 1.1
        hammerDriveFootprint.zPosition = BattleThreatLayer.secondary
        hammerDriveFootprint.isHidden = true
        threats.addChild(hammerDriveFootprint)
        addChild(battleEffects)
        addChild(actors)
        addChild(battleCamera)
        camera = battleCamera
        floorLight.texture = battleTexture(gridColors.lightMap(), width: SectorLighting.width, height: SectorLighting.height)
        floorLight.isHidden = floorLight.texture == nil
        floorLight.zPosition = 0.15
        addChild(floorLight)
        battleCamera.addChild(uiOverlay)
        battleCamera.addChild(phaseBlinkEffects.speedLines)
        uiOverlay.zPosition = 100

        // The chamber darkens the arena and enemies behind the staged robot.
        assemblyDim.zPosition = 70
        assemblyDim.isHidden = true
        battleCamera.addChild(assemblyDim)
        assemblyExposure.texture = Self.makeAssemblyExposureTexture()
        assemblyExposure.blendMode = .add
        assemblyExposure.zPosition = BattleAssemblyLayers.exposure
        assemblyExposure.isHidden = true
        battleCamera.addChild(assemblyExposure)
        assemblyArt.zPosition = BattleAssemblyLayers.actor
        addChild(assemblyArt)
        assemblyArt.speedLines.zPosition = 90
        battleCamera.addChild(assemblyArt.speedLines)

        for pool in [heroGroundLight, fittingLight, exhaustLight] {
            pool.texture = assemblyExposure.texture
            pool.color = UIColor.iskra(0x46E3FF)
            pool.colorBlendFactor = 1
            pool.blendMode = .add
            pool.isHidden = true
        }
        addChild(heroGroundLight)
        // The soft contact reflection is below every painted hazard.
        exhaustLight.color = UIColor.iskra(0xaddefe)
        exhaustLight.zPosition = 0.32
        addChild(exhaustLight)
        addChild(evolutionArt)
        evolutionArt.zPosition = 0.36
        actors.addChild(fittingLight)
        heroGroundLight.zPosition = 0.30
        liveMixedHero.enableCombatRim()
        heroShadow.fillColor = UIColor.black.withAlphaComponent(0.52)
        heroShadow.lineWidth = 0
        heroShadow.zPosition = 0.2
        actors.addChild(heroShadow)
        heroRing.fillColor = UIColor.iskra(0xFF4F9A).withAlphaComponent(0.08)
        heroRing.strokeColor = UIColor.iskra(0xFF4F9A).withAlphaComponent(0.82)
        heroRing.lineWidth = 1.4
        heroRing.zPosition = 0.4
        actors.addChild(heroRing)
        configureHeroLocator()
        liveMixedHero.isHidden = true
        actors.addChild(liveMixedHero)
        hammerDriveArt.name = "hammer-drive-mounted"
        hammerDriveArt.isHidden = true
        actors.addChild(hammerDriveArt)
        hammerDrivePickup.name = "hammer-drive-loot"
        hammerDrivePickup.isHidden = true
        actors.addChild(hammerDrivePickup)
        snakeDriveArt.name = "snake-drive-mounted"
        snakeDriveArt.isHidden = true
        actors.addChild(snakeDriveArt)
        snakeDrivePickup.name = "snake-drive-loot"
        snakeDrivePickup.isHidden = true
        actors.addChild(snakeDrivePickup)
        spiderDriveArt.name = "spider-drive-mounted"
        spiderDriveArt.isHidden = true
        actors.addChild(spiderDriveArt)
        spiderDrivePickup.name = "spider-drive-loot"
        spiderDrivePickup.isHidden = true
        actors.addChild(spiderDrivePickup)
        actors.addChild(chassisPresentation)
        actors.addChild(armoryPresentation)
        actors.addChild(contactTrails)
        actors.addChild(rocketPresentation)
        actors.addChild(bossWrecks)
        skyguardTargetLockNode.strokeColor = UIColor.iskra(0x8DE8EB).withAlphaComponent(0.92)
        skyguardTargetLockNode.lineWidth = 1.25
        skyguardTargetLockNode.zPosition = 30
        skyguardTargetLockNode.isHidden = true
        actors.addChild(skyguardTargetLockNode)
        let wake = CGMutablePath()
        wake.addLines(between: [CGPoint(x: -17, y: 3), CGPoint(x: -29, y: 5)])
        wake.addLines(between: [CGPoint(x: -17, y: -3), CGPoint(x: -25, y: -5)])
        airRaidWake.name = "air-raid-wake"
        airRaidWake.path = wake
        airRaidWake.strokeColor = UIColor.iskra(0xEFC4AB).withAlphaComponent(0.65)
        airRaidWake.lineCap = .round
        airRaidWake.isHidden = true
        actors.addChild(airRaidWake)
        muzzleSpark.path = Self.makeMuzzleSpark()
        muzzleSpark.fillColor = .iskraCyan
        muzzleSpark.lineWidth = 0
        muzzleSpark.isHidden = true
        muzzleCore.path = Self.makeMuzzleCore()
        muzzleCore.fillColor = .iskra(0xEFFFFF)
        muzzleCore.lineWidth = 0
        muzzleCore.zPosition = 1
        muzzleSpark.addChild(muzzleCore)
        actors.addChild(muzzleSpark)

        joystickTrack.lineWidth = 1.4
        joystickTrack.strokeColor = UIColor.iskraCyan.withAlphaComponent(0.56)
        joystickTrack.fillColor = UIColor.iskraCyan.withAlphaComponent(0.06)
        joystickThumb.lineWidth = 1.5
        joystickThumb.strokeColor = UIColor.iskraCyan.withAlphaComponent(0.8)
        joystickThumb.fillColor = UIColor.iskraCyan.withAlphaComponent(0.17)
        joystickThumb.zPosition = 1
        uiOverlay.addChild(joystickTrack)
        uiOverlay.addChild(joystickThumb)
        layoutJoystick()
    }

    private func sizeCameraAndGrid() {
        guard size.width > 0, size.height > 0 else { return }
        // Allocate for the widest view so cinematic zoom only moves the camera.
        let neutralScale = max(0.79, 400 / size.width)
        let visibleSize = CGSize(width: size.width * neutralScale, height: size.height * neutralScale)
        floorTiles.cover(visibleSize, texture: floorTexture, lighting: gridColors)
        grid.cover(visibleSize, texture: gridTexture)
        floorTiles.place(around: battleCamera.position)
        grid.place(around: battleCamera.position)
    }

    private var beginsPhaseBlink: Bool {
        guard let blink = latest.phaseBlinkSplit else { return false }
        return blink.startedAt != previous.phaseBlinkSplit?.startedAt
    }

    private func advancePhaseCamera(seconds: Double) {
        if latest.phaseBlinkSplit != nil {
            let previousPosition = Self.project(previous.playerPosition)
            let target = Self.project(latest.playerPosition)
            phaseCameraOffset.x += previousPosition.x - target.x
            phaseCameraOffset.y += previousPosition.y - target.y
        }
        guard phaseCameraOffset != .zero else { return }
        // After the split, ease out its remaining offset while normal walking follows as before.
        let retention = CGFloat(exp(-seconds * Self.phaseCameraFollowRate))
        phaseCameraOffset.x *= retention
        phaseCameraOffset.y *= retention
        if hypot(phaseCameraOffset.x, phaseCameraOffset.y) < 0.125 { phaseCameraOffset = .zero }
    }

    private var installationHeight: CGFloat {
        // Use the area between the actual HUD and controls, including narrow phones
        // in landscape. A first layout pass can still have the previous HUD's insets.
        max(size.height * 0.35, size.height - combatHeaderInset - combatDockInset - 20)
    }

    private func assemblyZoom(_ state: ChassisAssembly?, frame: AssemblyArt.Frame) -> CGFloat {
        guard let state else { return 1 }
        let base = max(0.79, 400 / max(1, size.width))
        let usableHeight = installationHeight
        let zoom = state.closeUpZoom(robot: robotID, viewportWidth: Double(size.width * base),
                                     viewportHeight: Double(usableHeight * base))
        let peak = HeroAttachmentMotion.chassisZoom(state, robot:robotID, loadout:latest.loadout,
                                                     requested:zoom, width:Double(size.width * base),
                                                     height:Double(usableHeight * base))
        return 1 + CGFloat(peak - 1) * frame.focus
    }

    private func assemblyFocus(_ state: ChassisAssembly?, elapsed: Double?, frame: AssemblyArt.Frame,
                               reduceMotion: Bool) -> CGFloat {
        guard let state, let elapsed else { return 0 }
        let installed = reduceMotion ? 1 : min(1, max(0, (elapsed - state.commitTime) / 0.20))
        let formScale = state.beforeForm.scale + (state.afterForm.scale - state.beforeForm.scale) * installed
        let bodyCenter = 29 * robotID.prototype.buildScale * formScale
        return (CGFloat(bodyCenter) + frame.subjectLift) * frame.focus
    }

    private func assemblyImpact(subframe: Double, scale: CGFloat, reduceMotion: Bool)
        -> (zoom: CGFloat, offset: CGPoint, exposure: CGFloat) {
        guard !reduceMotion, let commit = latest.chassisAssemblyCommit, !commit.compact,
              latest.chassisAssembly?.id == commit.id else { return (1, .zero, 0) }
        let age = latest.visualTime + subframe - commit.visualTime
        guard age >= 0, age < 0.24 else { return (1, .zero, 0) }
        let fullForm = commit.kind == .form
        let push = CGFloat(exp(-age * 17) * min(1, (0.24 - age) / 0.06))
        let amplitude = (fullForm ? CGFloat(8) : 3.5) * push * scale
        let offset = CGPoint(x: amplitude * CGFloat(sin(age * 64)) * 0.28,
                             y: amplitude * CGFloat(cos(age * 53)))
        let glow = CGFloat(pow(max(0, 1 - age / 0.15), 2)) * (fullForm ? 0.12 : 0.05)
        return (1 + (fullForm ? 0.045 : 0.02) * push, offset, glow)
    }

    private func assemblyElapsed(_ state: ChassisAssembly?, subframe: Double, reduceMotion: Bool) -> Double? {
        guard let state else { return nil }
        let next = state.elapsed + subframe * state.playbackRate(reducesMotion: reduceMotion)
        // Never paint a completed fitting before the authoritative strike arrives.
        let limit = state.hasCommitted ? state.duration : state.commitTime.nextDown
        return min(next, limit)
    }

    private func renderWorld(fraction: CGFloat, subframe: Double = 0) {
        #if canImport(os)
        let renderInterval = BattleRenderTiming.signposter.beginInterval("Prepare battle frame")
        defer { BattleRenderTiming.signposter.endInterval("Prepare battle frame", renderInterval) }
        #endif
        let reducedMotion = prefersReducedMotion
        let assembly = showsTrophyWreck ? nil : latest.chassisAssembly
        let assemblyTime = assemblyElapsed(assembly, subframe: subframe, reduceMotion: reducedMotion)
        let framing = AssemblyArt.framing(assembly, elapsed: assemblyTime, reduceMotion: reducedMotion)
        let latestPosition = Self.project(latest.playerPosition)
        // Collision resolves the teleport immediately. Never interpolate a physical player across it.
        let position = beginsPhaseBlink
            ? latestPosition
            : Self.interpolate(previous.playerPosition, latest.playerPosition, fraction: fraction)
        let elapsed = renderTime(fraction: fraction) + (victoryWreckElapsed ?? 0)
        assemblyArt.renderSpeedLines(speed: framing.speed, time: elapsed, size: size)
        let battleTime = gameplayTime(fraction: fraction)
        let spiderLeap = assembly == nil && weaponFitting == nil ? heroSpiderLeap(at: battleTime) : nil
        let blink = latest.phaseBlinkSplit
        let isMorphing = latest.overdriveTransitionElapsed != nil || assembly != nil || weaponFitting != nil
        let armoryArt = liveEffects(at: elapsed)
        combatLighting.update(isMorphing ? [] : armoryArt, time: elapsed, quiet: reducedMotion)
        let splitElapsed = (blink?.elapsed ?? 0) + (isMorphing ? 0 : subframe)
        let activeSplit = splitElapsed < PhaseBlinkSplit.duration ? blink : nil
        // The live rig and its ribbons sample one trajectory. Only true
        // teleports get a camera jump, twin endpoint bursts and six ghosts.
        let thrust: PhaseBlinkSplit?
        if !isMorphing, !reducedMotion, blink == nil, spiderLeap == nil, latest.isDashPoseActive,
           let origin = latest.dashLaunchPoint {
            let from = previous.isDashPoseActive && previous.dashProgress <= latest.dashProgress
                ? previous.dashProgress : 0
            let progress = from + (latest.dashProgress - from) * Double(fraction)
            let current = Vector2(x: Double(position.x), y: Double(position.y / Self.groundScale))
            thrust = PhaseBlinkSplit.thrust(origin: origin, current: current, progress: progress)
        } else {
            thrust = nil
        }
        let heroSplit: PhaseBlinkSplit? = reducedMotion || isMorphing ? nil : (activeSplit ?? thrust).flatMap {
            $0.origin == $0.destination ? nil : $0
        }
        let heroSplitElapsed = thrust?.elapsed ?? splitElapsed
        let cameraTarget = blink == nil ? position : latestPosition
        let retention = CGFloat(exp(-subframe * Self.phaseCameraFollowRate))
        let assemblyLiftTarget = assemblyFocus(assembly, elapsed: assemblyTime, frame: framing,
                                               reduceMotion: reducedMotion)
        // The eased framing curve is sampled at render time. A second camera
        // filter would leave the player zoomed in after the next reward opens.
        let cinematicLift: CGFloat
        let cinematicZoom: CGFloat
        if let stage = weaponFitting {
            let frameScale = latest.chassis?.form.scale ?? 1
            let modelScale = ChassisGait.modelScale(robot: robotID, formScale: frameScale)
            let base = max(0.79, 400 / max(1, size.width))
            let height = installationHeight
            let focusHeight: Double = switch stage.mount.slot {
            case .shL, .shR: 35
            case .back: 33
            case .armL, .armR, .chest: 28
            }
            cinematicLift = CGFloat(focusHeight * robotID.prototype.buildScale * frameScale * stage.focus)
            cinematicZoom = CGFloat(HeroAttachmentMotion.installationZoom(stage, chassis: latest.chassis,
                                                        scale: modelScale, width: Double(size.width * base),
                                                        height: Double(height * base)))
        } else {
            cinematicLift = assemblyLiftTarget
            cinematicZoom = assemblyZoom(assembly, frame: framing)
        }
        let cameraOffset: CGPoint = reducedMotion ? .zero : phaseCameraOffset
        let groundCamera = CGPoint(x: cameraTarget.x + cameraOffset.x * retention,
                                   y: cameraTarget.y + cameraOffset.y * retention)
        let lensScale = cameraScale(at: elapsed, reduceMotion: reducedMotion) / cinematicZoom
        // Move only the cinematic camera. The encounter viewport and all physical
        // hit tests keep their original ground centre. Camera y increases upwards.
        let focus = weaponFitting.map { CGFloat($0.focus) } ?? framing.focus
        let reserved = min(size.height * 0.14, max(-size.height * 0.14, (combatHeaderInset - combatDockInset) / 2))
        let followSocket = weaponFitting.map {
            $0.lateralFocus * ChassisGait.modelScale(robot: robotID, formScale: latest.chassis?.form.scale ?? 1)
        } ?? 0
        let centeredCamera = CGPoint(x: groundCamera.x + CGFloat(followSocket),
                                     y: groundCamera.y + cinematicLift + reserved * focus * lensScale)
        let impact = assemblyImpact(subframe: subframe, scale: lensScale, reduceMotion: reducedMotion)
        let baseScale = lensScale / impact.zoom
        let shot = showsTrophyWreck && !reducedMotion
            ? trophyShot?.framing(ground: groundCamera, width: size.width*baseScale, height: installationHeight*baseScale) : nil
        let scale = baseScale * (shot?.scale ?? 1)
        if battleCamera.xScale != scale { battleCamera.setScale(scale) }
        let visibleWidth = size.width * scale
        let visibleHeight = size.height * scale
        let groundedView = CGRect(x: centeredCamera.x - visibleWidth / 2, y: centeredCamera.y - visibleHeight / 2,
                                  width: visibleWidth, height: visibleHeight)
        let bossJolt = assembly == nil && weaponFitting == nil
            ? matriarchLandingJolt(at: elapsed, within: groundedView, scale: scale, reduceMotion: reducedMotion) : .zero
        let heroJolt = assembly == nil && weaponFitting == nil
            ? spiderLandingJolt(at: battleTime, scale: scale, reduceMotion: reducedMotion) : .zero
        let jolt = CGPoint(x: bossJolt.x + heroJolt.x + impact.offset.x,
                           y: bossJolt.y + heroJolt.y + impact.offset.y)
        let offset = shot?.pan ?? .zero
        battleCamera.position = CGPoint(x: centeredCamera.x + jolt.x + offset.x, y: centeredCamera.y + jolt.y + offset.y)
        floorTiles.place(around: battleCamera.position)
        grid.place(around: battleCamera.position)
        let viewport = groundedView.offsetBy(dx: jolt.x + offset.x, dy: jolt.y + offset.y)
        let dim = weaponFitting.map { CGFloat($0.focus * 0.82) } ?? framing.dim
        assemblyDim.isHidden = dim <= 0
        if !assemblyDim.isHidden {
            assemblyDim.alpha = dim
            if assemblyDim.size != size { assemblyDim.size = size }
        }
        if !reducedMotion, latest.chassis?.hasBranch(.legs, .b, minimumRank: 5) == true {
            phaseBlinkEffects.prepare(texture: { texture(named: $0) })
        }
        let showsPhaseBursts = phaseBlinkEffects.render(split: blink, time: elapsed, viewport: viewport, size: size,
                                                        motion: activeSplit != nil && !isMorphing,
                                                        reduceMotion: reducedMotion, cameraScale: scale)
        floorLight.position = battleCamera.position
        if floorLight.size != viewport.size { floorLight.size = viewport.size }
        let interpolation = interpolationFrame ?? InterpolationFrame(previous)
        interpolationFrame = interpolation
        let battleViewport = PrototypeOverdriveViewport(
            center: Vector2(x: Double(groundCamera.x), y: Double(groundCamera.y / Self.groundScale)),
            halfExtent: Vector2(x: Double(size.width * lensScale / 2),
                                y: Double(size.height * lensScale / (2 * Self.groundScale)))
        )
        if weaponFitting == nil && !showsTrophyWreck {
            encounterViewport = battleViewport
            battle.setPrototypeOverdriveViewport(battleViewport)
        }
        groundWarnings.removeAll()
        worldPresentation.render(latest, operation: latest.operation, viewport: viewport, warnings: &groundWarnings,
                                 reduceMotion: reducedMotion, cameraScale: scale,
                                 hudInsets: (combatHeaderInset * scale, combatDockInset * scale)) { actors.zPosition + depth(at: $0) }
        let lift = assembly == nil
            ? CGFloat(spiderLeap?.lift ?? previous.chassisLift + (latest.chassisLift - previous.chassisLift) * Double(fraction)) : 0
        let heading = latest.playerOrientation
        let fitting = assemblyArt.motion(assembly, elapsed: assemblyTime, torso: heading.torsoHeading,
                                         legs: heading.legsHeading, reduceMotion: reducedMotion)
        let showsAssembly = fitting != nil || weaponFitting != nil
        let demo = assembly.flatMap { stage in
            stage.demonstration(at: assemblyTime ?? stage.elapsed, origin: latest.playerPosition,
                                heading: fitting?.torso ?? heading.torsoHeading,
                                scale: ChassisGait.modelScale(robot: robotID, formScale: stage.displayForm.scale),
                                reduced: reducedMotion)
        }
        let maneuver = demo ?? (showsAssembly || activeSplit != nil ? nil : latest.evolutionPose)
        heroSockets = renderHero(at: position, time: elapsed, fraction: fraction, lift: lift, spiderLeap: spiderLeap,
                                 split: heroSplit, splitElapsed: heroSplitElapsed,
                                 assembly: assembly, fitting: fitting, maneuver: maneuver, reduceMotion: reducedMotion)
        // The exhibit comes above the curtain but below the live rig. Actual field
        // marks always stay in the floor layer, including during a paused frame.
        evolutionArt.zPosition = demo == nil ? 0.36 : assemblyArt.zPosition - 1
        evolutionArt.render(maneuver, ground: position, zoom: scale, reduceMotion: reducedMotion,
                            demonstration: demo != nil, sockets: heroSockets, loadout: latest.loadout)
        let phasePose = phaseBlinkArt.render(split: heroSplit, elapsed: heroSplitElapsed,
                                             heroAt: position, robot: robotID, formScale: latest.chassis?.form.scale ?? 1,
                                             sockets: heroSockets)
        assemblyArt.render(assembly, elapsed: assemblyTime, heroAt: position, motion: reducedMotion ? nil : fitting,
                           sockets: heroSockets, weapon: weaponFitting, loadout: latest.loadout, viewport: viewport)
        fittingLight.isHidden = true
        if let stage = weaponFitting, stage.light > 0, let seat = assemblyArt.installationAnchor {
            fittingLight.position = seat
            let priming = CGFloat(stage.startup?.brightness ?? 0)
            fittingLight.alpha = CGFloat(stage.light) * (1 - 0.78 * priming)
            fittingLight.size = CGSize(width: 26, height: 26)
            fittingLight.zPosition = assemblyArt.zPosition - actors.zPosition + 0.02
            fittingLight.isHidden = false
        }
        assemblyExposure.isHidden = impact.exposure == 0
        if !assemblyExposure.isHidden {
            let anchor = assemblyArt.installationAnchor ?? centeredCamera
            assemblyExposure.alpha = impact.exposure
            assemblyExposure.position = CGPoint(x: (anchor.x - battleCamera.position.x) / scale,
                                                y: (anchor.y - battleCamera.position.y) / scale)
            assemblyExposure.size = CGSize(width: size.width, height: min(size.height, size.width * 1.15))
        }
        renderHammerSalvage(at: position, lift: lift, visualTime: elapsed, battleTime: battleTime,
                            showsHero: !showsAssembly && phasePose == nil, reducedMotion: reducedMotion,
                            viewport: viewport, zoom: scale)
        renderSnakeSalvage(at: position, lift: lift, visualTime: elapsed, battleTime: battleTime,
                           showsHero: !showsAssembly && phasePose == nil, reducedMotion: reducedMotion, zoom: scale)
        renderSpiderSalvage(at: position, lift: lift, visualTime: elapsed, battleTime: battleTime,
                            showsHero: !showsAssembly && phasePose == nil, reducedMotion: reducedMotion, zoom: scale)
        heroShadow.alpha = heroSplit == nil && assembly == nil ? 1 : 0.26
        let showsBlinkAfterimages = renderDashAfterimages(at: elapsed, viewport: viewport, reduceMotion: reducedMotion)
        renderCoreShieldLinks(from: interpolation.enemies, fraction: fraction, viewport: viewport, reduceMotion: reducedMotion)
        captureBossWrecks(reduceMotion: reducedMotion)
        let heroRadius = CGFloat(latest.playerRadius)
        let heroBody = CGPoint(x: position.x, y: position.y + lift + heroRadius * 0.92)
        let silhouette = PilotClearance(ground:position,radius:heroRadius,sockets:heroSockets)
        let protectHero = !showsAssembly && phasePose == nil && latest.phase == .playing
        let enemyArt = renderEnemies(from: interpolation.enemies, fraction: fraction, time: elapsed,
                                     heroAt: position, heroBody: protectHero ? heroBody : nil, clearance: silhouette,
                                     viewport: viewport, reduceMotion: reducedMotion)
        bossWrecks.render(time: elapsed, viewport: viewport, floor: Self.groundScale,
                          heroDepth: depth(at: position), reduceMotion: reducedMotion)
        renderFieldCaches(viewport: viewport)
        chassisPresentation.renderAllies(latest.chassisAllies, previous: previous.chassisAllies, fraction: fraction,
                                       viewport: viewport, reduceMotion: reducedMotion, cameraScale: scale,
                                       hacker: latest.chassis?.parameters(for: .hacker), depth: depth(at:),
                                       decoy: decoyProjection(facing:),
                                       texture: { texture(named: $0) })
        lootFocus.begin()
        let orbitals = renderShots(from: interpolation.projectiles, heroAt: position, fraction: fraction,
                                    viewport: viewport, reduceMotion: reducedMotion, clearance: silhouette)
        renderWebGlobs(from: interpolation.webs, fraction: fraction, viewport: viewport)
        renderTelegraphs(at: elapsed, in: viewport, reduceMotion: reducedMotion)
        renderDockkeeperShutters(at: elapsed, in: viewport)
        renderRewards(from: interpolation.pickups, hero: position, fraction: fraction, viewport: viewport,
                      time: battleTime, reduceMotion: reducedMotion)
        renderReaperGhosts(in: viewport, fraction: fraction)
        // The coverage includes this frame's hazards, boss attacks and shelters.
        renderReflections()
        let suppressPhaseBeam = blink != nil || showsBlinkAfterimages
        let chassisEffects = liveChassisEffects.filter {
            guard $0.mechanic == .phaseBlink else { return true }
            return !(($0.kind == .beam && suppressPhaseBeam) || ($0.kind == .blast && showsPhaseBursts))
        }
        armoryPresentation.renderNanites(showsAssembly || phasePose != nil ? [] : latest.naniteSwarms,
                                          at: position, lift: lift, depth: depth(at: position), time: battleTime,
                                          reduceMotion: reducedMotion, warnings: groundWarnings)
        armoryPresentation.renderEffects(armoryArt, chassis: chassisEffects,
                                         editions: latest.editionEvents, prototype: latest.prototypeOverdriveEffects, time: elapsed,
                                         reducedMotion: reducedMotion, zoom: scale,
                                         siegeAims: latest.siegeAims,
                                         warnings: groundWarnings,
                                         heroDepth: depth(at: position),
                                         protectedFlameArea: protectHero ? silhouette.body : nil,
                                         chassisEmitter: heroChassisEmitter(named:))
        contactTrails.zPosition = depth(at:position)-0.055
        contactTrails.sample(armoryPresentation.contactEvents,time:elapsed,scale:scale,floor:Self.groundScale,
                             corrections:shotCorrections,warnings:groundWarnings,
                             quiet:reducedMotion || showsAssembly || phasePose != nil,
                             emitter:{ slot,port in armoryPresentation.emitter(at:slot,port:port) })
        let hiveBaySocket: ((Double) -> CGPoint?)?
        if enemyArt.usesLiveHive {
            hiveBaySocket = { [liveHive] heading in liveHive.baySocket(matchingHeading: heading) }
        } else {
            hiveBaySocket = nil
        }
        battleEffects.render(snapshot: latest, heroAt: position, orbitals: orbitals, viewport: viewport,
                             reduceMotion: reducedMotion, wardenPulseOrigin: enemyArt.wardenPulseOrigin,
                             hiveBaySocket: hiveBaySocket,
                             hiveSpiderTetherEnd: hiveSpiderTetherEnd(at: position, lift: lift), phaseBlink: activeSplit,
                             assemblyAnchor: assembly == nil ? nil : assemblyArt.installationAnchor,
                             hammerUsesFrost: mapID == .cryo,
                             hammerTelegraphs: (elapsed < latest.visualTime ? previous : latest).telegraphs,
                             hammerStrikeOrigin: liveHammer.socket(named: "hammerStrike"),
                             visualTime: elapsed, bossWreckEventIDs: bossWrecks.activeEventIDs,
                             warnings: groundWarnings, contacts: armoryPresentation.contactEvents,
                             projections: shotCorrections, heroLift: lift, buildScale: CGFloat(robotID.prototype.buildScale),
                             heroSockets: heroSockets, finale: trophyShot != nil && !showsTrophyWreck)
        // Suppress frozen tracers in the close-up, preserving enemy
        // warnings and live ordnance whenever a fight can still resume.
        let tail = CGFloat(max(0,1 - (victoryWreckElapsed ?? trophyShot?.elapsed ?? 0) / 0.165))
        let visibility = min(tail,CGFloat(1 - (weaponFitting?.focus ?? 0)))
        armoryPresentation.alpha = visibility
        armoryPresentation.groundCueLayer.alpha = visibility
        contactTrails.alpha = visibility
        rocketPresentation.alpha = visibility
        if victoryWreckElapsed != nil || trophyShot?.isFinal == true {
            for warning in warningRings.values { warning.alpha = tail }
            hammerHotTrail?.alpha = tail
            tunnelEaterAcidTrail?.alpha = tail
            sluiceCorridorGuide?.alpha = tail
            battleEffects.alpha = trophyShot != nil && !showsTrophyWreck ? 1 : tail
            for shot in heroProjectiles.values { shot.alpha = tail }
            for shot in shots.values { shot.alpha = tail }
            for glob in webGlobs.values { glob.alpha = tail }
        }
        layoutJoystick()
    }

    private func captureBossWrecks(reduceMotion: Bool) {
        guard let newest = latest.visualEvents.last?.id, newest > lastWreckEventID else { return }
        let seen = lastWreckEventID
        lastWreckEventID = newest
        guard !reduceMotion else { return }
        var serpentLinks: [Int: Int] = [:]
        // The retiring renderer still owns the frame that was visible before the lethal hit.
        for event in latest.visualEvents where event.id > seen {
            guard let source = event.bossBreak else { continue }
            let duration: Double?
            if source.boss == .serpent, let head = source.parentID {
                let index = serpentLinks[head, default: 0]
                serpentLinks[head] = index + 1
                duration = 1.1 + 0.04 * Double(index)
            } else {
                duration = nil
            }
            let pieces = wreckPieces(for: source)
            let burst = event.kind == .bossBreak
                ? ReactorBreak(source: source, radius: CGFloat(event.radius), cryo: mapID == .cryo) : nil
            guard bossWrecks.begin(id: event.id, pieces: pieces, origin: Self.project(event.position),
                                   radius: CGFloat(event.radius), time: event.time,
                                   duration: duration, reactor: burst) else { continue }
            if latest.result?.isVictory == true, event.kind == .bossBreak, source.parentID == nil, !suspended {
                victoryWreckElapsed = 0
            }
        }
    }

    private func wreckPieces(for source: BossBreakPresentation) -> [BossWreckPiece] {
        let id = source.actorID
        switch source.boss {
        case .hammer: return liveHammer.wreckPieces(for: id)
        case .dockkeeper: return liveDockkeeper.wreckPieces(for: id)
        case .warden: return liveWarden.wreckPieces(for: id)
        case .serpent: return liveSerpent.wreckPieces(for: id)
        case .hive: return liveHive.wreckPieces(for: id)
        case .sluice: return liveSluice.wreckPieces(for: id)
        case .arachna:
            guard paintedArachnaID == id, let art = arachnaWalkArt else { return [] }
            var pieces = art.wreckPieces()
            if !pieces.isEmpty, let fitting = orbitalBossFittings[.arachna]?.wreckPiece() { pieces.append(fitting) }
            return pieces
        case .reaper: return liveReaper.wreckPieces(for: id)
        case .core: return paintedHiveCoreID == id ? hiveCoreArt?.wreckPieces() ?? [] : []
        case .twins, .breaker: return workshopBosses[id]?.wreckPieces() ?? []
        @unknown default: return []
        }
    }

    private func configureHeroLocator() {
        let path = CGMutablePath()
        for side: CGFloat in [-1, 1] {
            path.addLines(between: [CGPoint(x: side * 0.45, y: -0.65),
                                    CGPoint(x: side * 0.97, y: -0.39),
                                    CGPoint(x: side, y: -0.07)])
        }
        heroLocator.name = "hero-occlusion-footing"
        heroLocator.zPosition = BattleThreatLayer.heroLocator
        heroLocator.isHidden = true
        for layer in [heroLocatorKeyline, heroLocatorEdge] {
            layer.path = path
            layer.lineCap = .round
            layer.lineJoin = .round
            heroLocator.addChild(layer)
        }
        heroLocatorEdge.name = "hero-occlusion-footing-edge"
        heroLocatorKeyline.strokeColor = .iskra(0x12232D)
        heroLocatorEdge.strokeColor = .iskra(0xC7F5F1)
        heroLocatorEdge.zPosition = BattleThreatLayer.detail
        threats.addChild(heroLocator)
    }

    private func renderHeroLocator(at position: CGPoint, opacity: CGFloat) {
        heroLocator.isHidden = opacity <= 0
        guard opacity > 0 else { return }
        let radius = max(15 * battleCamera.xScale, CGFloat(latest.playerRadius) * 1.23)
        let pixel = battleCamera.xScale / radius
        heroLocator.position = position
        heroLocator.setScale(radius)
        heroLocatorKeyline.lineWidth = 3.3 * pixel
        heroLocatorEdge.lineWidth = 1.25 * pixel
        heroLocator.alpha = opacity
    }

    private static func bossOcclusion(at ground: CGPoint, radius: CGFloat, heroBody: CGPoint) -> CGFloat {
        // The tall chassis rises above its projected footprint. Fade only when
        // its body, rather than the edge of a limb, obscures the pilot.
        let x = (heroBody.x - ground.x) / (radius * 1.28)
        let y = (heroBody.y - ground.y - radius * 1.12) / (radius * 1.53)
        let coverage = min(1, max(0, (1 - hypot(x, y)) / 0.64))
        return coverage * coverage * (3 - 2 * coverage)
    }

    private func matriarchLandingJolt(at time: Double, within viewport: CGRect, scale: CGFloat,
                                     reduceMotion: Bool) -> CGPoint {
        guard mapID == .orbit || mapID == .hive, !reduceMotion,
              let landing = latest.visualEvents.last(where: { $0.kind == .matriarchLand && $0.time <= time }),
              viewport.contains(Self.project(landing.position)) else { return .zero }
        return Self.landingJolt(age: time - landing.time, duration: 0.20, scale: scale)
    }

    private func spiderLandingJolt(at time: Double, scale: CGFloat, reduceMotion: Bool) -> CGPoint {
        guard !reduceMotion, !latest.isDashing, latest.overdriveTransitionElapsed == nil,
              let touchdown = latest.spiderGait?.touchdownAt else { return .zero }
        return Self.landingJolt(age: time - touchdown, duration: SpiderGaitPose.touchdownDuration, scale: scale)
    }

    private static func landingJolt(age: Double, duration: Double, scale: CGFloat) -> CGPoint {
        guard age >= 0, age < duration else { return .zero }
        let remaining = 1 - age / duration
        // The small decaying push affects the view only, so aim and encounter placement stay grounded.
        let magnitude = CGFloat(4 * remaining * remaining) * scale
        return CGPoint(x: CGFloat(sin(age * 72)) * magnitude * 0.42, y: CGFloat(sin(age * 88)) * magnitude)
    }

    private func hiveSpiderTetherEnd(at position: CGPoint, lift: CGFloat) -> CGPoint? {
        guard latest.hiveSpiderTether != nil else { return nil }
        if let socket = heroSockets["waist"] ?? heroSockets["part_core"] { return socket }
        let body = CGFloat(latest.playerRadius * 0.5 * cos(0.42))
        return CGPoint(x: position.x, y: position.y + lift + body)
    }

    private func renderTime(fraction: CGFloat) -> Double {
        previous.visualTime + (latest.visualTime - previous.visualTime) * Double(fraction)
    }

    private func gameplayTime(fraction: CGFloat) -> Double {
        previous.hud.elapsed + (latest.hud.elapsed - previous.hud.elapsed) * Double(fraction)
    }

    private func renderDashAfterimages(at time: Double, viewport: CGRect, reduceMotion: Bool) -> Bool {
        guard !reduceMotion else {
            dashAfterimagePresentation.render([], time: time, viewport: viewport, reduceMotion: true, silhouette: nil)
            return false
        }
        let current = latest.dashAfterimages
        let prior = previous.dashAfterimages.filter { sample in
            !current.contains(where: { $0.id == sample.id })
        }
        // A sample may expire on the latest tick while still visible at the interpolated time.
        let active = (prior + current).filter { time >= $0.startedAt && time - $0.startedAt < $0.duration }
        let silhouette: HeroProjection?
        if let newest = active.last {
            silhouette = dashSilhouette(for: newest)
        } else {
            activeDashSilhouette = nil
            silhouette = nil
        }
        dashAfterimagePresentation.render(active, time: time, viewport: viewport, reduceMotion: false, silhouette: silhouette)
        return silhouette != nil && active.contains { $0.kind == .phaseBlink }
    }

    private func dashSilhouette(for sample: PlayerDashAfterimage) -> HeroProjection? {
        guard let fit = mixedHeroSelection?.fit, let pose = afterimagePose else { return nil }
        let action: DashSilhouetteAction
        if sample.kind == .phaseBlink {
            action = .blink(sample.startedAt)
        } else if let leap = latest.spiderLeap ?? previous.spiderLeap {
            action = .leap(leap.takeoffAt)
        } else if case .leap(let start)? = activeDashSilhouette?.action {
            action = .leap(start)
        } else {
            action = .leap(sample.startedAt)
        }
        if let active = activeDashSilhouette, active.action == action, active.fit == fit,
           active.hidden == pose.hiddenMountParts { return active.art }
        // Capture the complete pose before the blink scatters its groups. A preview
        // produces an immutable texture, so later live paints cannot change the trail.
        guard let art = projectHero(fit: fit, pose: pose) else { return nil }
        activeDashSilhouette = (action, fit, pose.hiddenMountParts, art)
        return art
    }

    /// The bait stays where it landed and retains the parts fitted at launch.
    /// Use the same mesh and ground projection as the player without copying
    /// the dash lean, a blinking pose or the player's current turn.
    private func decoyProjection(facing: Double) -> HeroProjection? {
        guard let fit = mixedHeroSelection?.fit else { return nil }
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: facing, legsHeading: facing,
                                                 headHeading: facing, stridePhase: 0,
                                                 strideWeight: 0, recoil: 0)
        return projectHero(fit: fit, pose: pose)
    }

    private func projectHero(fit: LiveMixedHeroFit, pose: LiveHeroMeshPresentation.Pose) -> HeroProjection? {
        defer { projectionHero.recycle() }
        let name = LiveHeroMeshPresentation.AssetFamily.mixedHero.spriteName
        guard projectionHero.renderPreview(fit: fit, pose: pose, at: .zero, depth: 0),
              let bounds = projectionHero.previewBounds,
              let sprite = projectionHero.childNode(withName: name) as? SKSpriteNode,
              let texture = sprite.texture else { return nil }
        return HeroProjection(texture: texture, size: sprite.size, anchor: sprite.anchorPoint, bounds: bounds)
    }

    private func heroSpiderLeap(at time: Double) -> SpiderLeapPose? {
        guard latest.overdriveTransitionElapsed == nil, latest.chassis?.hasBranch(.legs, .c, minimumRank: 5) == true else { return nil }
        if let latest = latest.spiderLeap { return latest.sample(at: time) }
        guard let touchdown = latest.spiderGait?.touchdownAt, time < touchdown else { return nil }
        return previous.spiderLeap?.sample(at: time)
    }

    private func cameraScale(at time: Double, reduceMotion: Bool) -> CGFloat {
        let base = max(0.79, 400 / max(1, size.width))
        guard !reduceMotion, let transition = latest.overdriveTransitionElapsed else { return base }
        let elapsed = transition - (latest.visualTime - time)
        let approach = min(1, max(0, elapsed / 0.30))
        let returnToArena = min(1, max(0, (elapsed - 0.60) / 0.25))
        let easeOut = 1 - pow(1 - approach, 3)
        return base / CGFloat(1 + 0.40 * easeOut * (1 - returnToArena))
    }

    private var usesHeroDashPose: Bool {
        let spiderHasLanded = !latest.isDashing && latest.spiderGait?.touchdownAt != nil && latest.chassisLift <= 0
        return latest.isDashPoseActive && !spiderHasLanded
    }

    private func playerShot(at time: Double) -> PlayerShotState? {
        if let shot = latest.playerShot, shot.time <= time { return shot }
        if let shot = previous.playerShot, shot.time <= time { return shot }
        return nil
    }

    private static func interpolatedHeading(_ from: Double, _ to: Double, fraction: CGFloat) -> Double {
        let delta = to - from
        return from + atan2(sin(delta), cos(delta)) * Double(fraction)
    }

    private static func facingIndex(_ direction: Double) -> Int {
        (Int((direction * 4 / .pi).rounded()) % 8 + 8) % 8
    }

    private func spiderMotion(fraction: CGFloat) -> (phase: Double, weight: Double, compression: Double)? {
        guard let current = latest.spiderGait else { return nil }
        let prior = previous.spiderGait ?? current
        let travel = prior.travel + (current.travel - prior.travel) * Double(fraction)
        let weight = prior.weight + (current.weight - prior.weight) * Double(fraction)
        let landedAt = current.touchdownAt ?? prior.touchdownAt
        let time = gameplayTime(fraction: fraction)
        let compression = landedAt.map { SpiderGaitPose.touchdownCompression(age: time - $0) } ?? 0
        let direction = latest.playerOrientation.isBackpedaling ? -1.0 : 1.0
        return (travel * direction / SpiderGaitPose.stepLength, weight, compression)
    }

    private func renderHero(at position: CGPoint, time: Double, fraction: CGFloat, lift: CGFloat,
                            spiderLeap: SpiderLeapPose?, split: PhaseBlinkSplit?, splitElapsed: Double,
                            assembly: ChassisAssembly?, fitting: AssemblyArt.Motion?, maneuver: EvolutionPose?,
                            reduceMotion: Bool) -> [String: CGPoint] {
        let displayed = showsTrophyWreck ? previous : latest
        let build = fitting?.build ?? assembly?.displayChassis ?? displayed.chassis ?? standardChassis
        let loadout = weaponFitting?.loadout ?? displayed.loadout ?? RobotLoadout()
        // A rank installs before its separate form reveal. Keep trim and scale
        // on the staged form until its own strike, including on a resumed run.
        let displayForm = assembly?.displayForm ?? build.form
        if preparedAssemblyID != assembly?.id {
            preparedAssemblyID = assembly?.id
            if let assembly, let next = LiveMixedHeroFit.match(robot: robotID, chassis: assembly.after, loadout: loadout,
                                                              displayForm: assembly.afterForm) {
                LiveHeroMeshPresentation.prepareMixedHero(next)
            }
        }
        let wrist = weaponFitting?.mount.slot
        if mixedHeroSelection?.chassis != build || mixedHeroSelection?.form != displayForm ||
            mixedHeroSelection?.loadout != loadout || mixedHeroSelection?.wrist != wrist {
            let fit = LiveMixedHeroFit.match(robot: robotID, chassis: build, loadout: loadout,
                                             displayForm: displayForm, isolating: wrist)
            mixedHeroSelection = (build, displayForm, loadout, wrist, fit, BattleArmoryPresentation.requiredLiveSockets(for: loadout))
            mixedHeroRackLaunches.removeAll(keepingCapacity: true)
            chassisDynamics = ChassisDynamics()
        }

        heroShadow.position = position
        heroGroundLight.isHidden = split != nil
        exhaustLight.isHidden = true
        heroGroundLight.position = position
        let footprint = CGFloat(displayForm.scale)
        heroGroundLight.size = CGSize(width: 148 * footprint, height: 96 * footprint)
        heroRing.position = position
        heroRing.isHidden = !latest.isOverdriven || assembly != nil || weaponFitting != nil
        heroRing.setScale(CGFloat(latest.playerRadius / 14))
        muzzleSpark.isHidden = true
        guard let selection = mixedHeroSelection, let fit = selection.fit else { return [:] }
        let before = previous.playerOrientation
        let current = latest.playerOrientation
        let blend = Double(fraction)
        let modelScale = ChassisGait.modelScale(robot: robotID, formScale: build.form.scale)
        let formScale = displayForm.scale
        let displayScale = formScale / build.form.scale
        let transitioning = latest.overdriveTransitionElapsed != nil
        let dashing = assembly == nil && weaponFitting == nil && (split == nil || split?.isThrust == true)
            && !transitioning && (spiderLeap != nil || usesHeroDashPose)
        let shot = latest.loadout == nil ? playerShot(at: time) : nil
        let shotAge = shot.map { time - $0.time } ?? .infinity
        let aim = latest.loadout == nil
            ? (shotAge < Self.aimHoldDuration ? shot?.heading : nil) ?? latest.playerHeading
            : Self.interpolatedHeading(before.torsoHeading, current.torsoHeading, fraction: fraction)
        let walkingLegs = Self.interpolatedHeading(before.legsHeading, current.legsHeading, fraction: fraction)
        var torso = fitting?.torso ?? aim
        var legs = fitting?.legs ?? walkingLegs
        var head = reduceMotion || assembly != nil || latest.loadout == nil
            ? torso : Self.interpolatedHeading(before.headHeading, current.headHeading, fraction: fraction)
        if let stage = weaponFitting {
            torso = stage.heading(from: torso)
            legs = stage.heading(from: legs)
            head = stage.heading(from: head)
        }
        var lean = 0.0
        if dashing, spiderLeap == nil, !reduceMotion {
            let prior = previous.isDashPoseActive && previous.dashProgress <= latest.dashProgress
                ? previous.dashProgress : 0
            let progress = prior + (latest.dashProgress - prior) * blend
            lean = sin(.pi * max(0, min(1, progress)))
            // Turn into the thrust and release the aim back to the live tracker
            // during recovery. The independent head never spins through the neck.
            let turn = CGFloat(min(1, lean * 2))
            let headTurn = atan2(sin(head - torso), cos(head - torso))
            torso = Self.interpolatedHeading(torso, latest.dashHeading, fraction: turn)
            legs = Self.interpolatedHeading(legs, latest.dashHeading, fraction: turn)
            head = torso + headTurn * (1 - Double(turn))
        }
        let stride = chassisGait.walkMotion(from: previousChassisGait, fraction: blend)
        let walking = !reduceMotion && assembly == nil && weaponFitting == nil && !transitioning && split == nil && !dashing
        let spider = walking && build.hasBranch(.legs, .c) && !build.hovers ? spiderMotion(fraction: fraction) : nil
        let weight = walking ? (spider?.weight ?? stride.weight) : 0
        let recoil = reduceMotion ? 0 : max(0, 1 - shotAge / Self.recoilDuration)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: torso, legsHeading: legs, headHeading: head,
                                                 stridePhase: weight > 0 ? (spider?.phase ?? stride.phase) : 0,
                                                 strideWeight: weight, recoil: recoil)
        pose.isFitting = assembly != nil || weaponFitting != nil
        if fit.retrofit != nil, !reduceMotion {
            // The recovered motor feeds the new socket for the first half
            // of the transfer. Each collar locks under its own power.
            let started:Double?
            if build.hammerDrive != nil { started = hammerDriveMountedAt }
            else if build.snakeDrive != nil { started = snakeDriveMountedAt }
            else { started = spiderDriveFit?.startedAt }
            if let started {
                pose.sleeveLock = min(1,max(0,((time-started)-0.16)/0.31))
            }
            let now = gameplayTime(fraction:fraction)
            if build.hammerDrive != nil, dashing {
                pose.sleeveLoad = sin(.pi * min(1,max(0,latest.dashProgress)))
            } else if let strike = latest.snakeDriveStrike, strike.mount == build.snakeDrive, now < strike.endsAt {
                let t = min(1,max(0,(now-strike.startedAt)/max(0.001,strike.hitsAt-strike.startedAt)))
                let release = min(1,max(0,(strike.endsAt-now)/max(0.001,strike.endsAt-strike.hitsAt)))
                pose.sleeveLoad = (0.25+0.75*t)*release
                if strike.mount == .legs {
                    pose.sleeveSweep = strike.halfAngle*(2*t-1)*min(1,t*5)*release
                }
            } else if let web = latest.spiderDriveWeb, build.spiderDrive != nil {
                let t = min(1,max(0,(now-web.startedAt)/0.53))
                pose.sleeveLoad = sin(.pi*t)
            }
        }
        pose.armorLight = combatLighting.sample(at: latest.playerPosition, pilot: true)
        pose.dashLean = lean
        pose.spiderFold = reduceMotion ? 0 : (spiderLeap?.fold ?? 0)
        if !reduceMotion, build.hasBranch(.legs, .a) {
            pose.mixedTreadPhase = chassisGait.treadMotion(from: previousChassisGait, fraction: blend)
        }
        if let field = maneuver, field.move == .serpent, !field.tailJoints.isEmpty, build.hasBranch(.legs, .g) {
            let last = previous.evolutionPose?.tailJoints ?? []
            let current = field.tailJoints
            let start = assembly == nil && last.count == current.count ? last : current
            pose.mixedTailJoints = zip(start, current).map { old, new in
                SIMD2(old.x + (new.x - old.x) * blend,
                      (old.y + (new.y - old.y) * blend) * Double(Self.groundScale))
            }
        } else if !reduceMotion, fitting == nil, weaponFitting == nil, build.hasBranch(.legs, .g) {
            let earlier = previousSerpentineMotion.joints(heading: before.legsHeading, scale: modelScale)
            let later = serpentineMotion.joints(heading: current.legsHeading, scale: modelScale)
            pose.mixedTailJoints = zip(earlier, later).map { old, new in
                SIMD2(old.x + (new.x - old.x) * blend,
                      (old.y + (new.y - old.y) * blend) * Double(Self.groundScale))
            }
        }
        let activeMechanics = liveChassisEffects
        if !reduceMotion {
            pose.sampleArms(build[.arms], effects: activeMechanics, at: time)
            if assembly == nil, weaponFitting == nil, fitting == nil {
                pose.auxiliaryGuns = latest.chassisGuns
            }
        }
        if !reduceMotion, assembly == nil, weaponFitting == nil {
            pose.sampleHelmet(build[.head].branch, effects: activeMechanics, at: time)
        }
        if !reduceMotion, let maneuver, maneuver.strength > 0 {
            pose.fieldMove = maneuver.move
            pose.fieldStrength = maneuver.strength
            if maneuver.move == .lighthouse {
                pose.radarSweep = sin(.pi * maneuver.phase * 2) * maneuver.strength
                pose.helmetSignal = max(pose.helmetSignal, maneuver.strength)
            }
            if assembly != nil { HeroAttachmentMotion.demonstrate(maneuver, on: &pose) }
        }
        if robotID == .goliath {
            let turn = atan2(sin(head - torso), cos(head - torso))
            pose.mixedHeadLift = 0.65 * min(2 * abs(turn), 1)
        }
        // Preview the complete installation even if a saw or
        // rocket happened to be in flight when the choice opened.
        if weaponFitting == nil {
            applyMountMotion(to: &pose, loadout: loadout, time: time, reduceMotion: reduceMotion)
        }
        if walking {
            pose.articulation = chassisDynamics.pose(at: time, phase: pose.stridePhase, weight: pose.strideWeight,
                                                     build: build, loadout: loadout)
        }
        let overdrive = overdriveMotion(at: time, fraction: fraction, reduceMotion: reduceMotion)
        pose.driveBoost = max(overdrive.boost, assembly == nil ? 0 : (maneuver?.strength ?? 0))
        // Use the simulation clock and real charge. A paused or restored run
        // does not keep spinning on the display clock.
        let feedback = pose.hullResponse(build[.core].branch, effects: activeMechanics, at: time)
        pose.reactor = .active(time: time, charge: latest.hud.overdriveProgress,
                               impact: max(recoil, feedback, pose.dashLean, pose.weaponRecoil.values.max() ?? 0),
                               boost: pose.driveBoost, firing: latest.isOverdriven, reduceMotion: reduceMotion)
        if let shot = trophyShot, shot.playing, !reduceMotion {
            // Complete one full turn while the camera holds. The rotor
            // rejoins its combat phase at the first fitting sample.
            let t = shot.elapsed / TrophyHandoff.duration
            pose.reactor.wheel += 2 * .pi * (t*t*(3-2*t))
        }
        if build.hasBranch(.core, .e), !pose.isFitting {
            let from = previous.chassisBraceProgress
            pose.reactorBrace = reduceMotion ? 0 : from + (latest.chassisBraceProgress - from) * blend
        }
        var offsets = fitting?.offsets ?? HeroAttachmentMotion.spread(overdrive.spread, torso: torso, legs: legs, scale: modelScale)
        if let spider, spider.compression > 0 {
            // Compress the suspension above the planted feet on touchdown.
            let drop = HeroAttachmentMotion.project(SIMD3(0, 0, -2.45 * spider.compression), heading: legs, scale: modelScale)
            for group in PhaseBlinkGroup.allCases where group != .legs { offsets[group, default: .zero] += drop }
        }
        pose.attachmentOffsets = HeroAttachmentMotion.attachments(offsets)
        if let stage = weaponFitting {
            HeroAttachmentMotion.install(stage, on: &pose, scale: modelScale, heavyArms: build.hasBranch(.arms, .a))
        } else if let fitting {
            pose.assemblyStroke = fitting.mechanics
            pose.exchange = fitting.exchange
            pose.attachmentRotations = HeroAttachmentMotion.attachments(fitting.rotations)
            // Allow extra travel only where it is used. Oversized empty
            // margins spend the texture budget on transparent pixels.
            let room: Double = switch assembly?.kind {
            case .module(.legs), .module(.core): 9
            case .module: 18
            default: 26
            }
            pose.attachmentMargin = ceil(room * modelScale)
            if let assembly, !reduceMotion {
                let t = min(1, max(0, assembly.elapsed / assembly.duration))
                let spin = t*t*(3-2*t)
                let lock = (assembly.elapsed - assembly.commitTime) / 0.24
                let pulse = max(0, 1-abs(lock - 0.29)*1.6)
                if !assembly.compact { pose.reactor.wheel += 2 * .pi * spin }
                pose.reactor.output += (1-pose.reactor.output) * max(0.5 * sin(t * .pi), pulse)
                pose.reactor.visor = max(pose.reactor.visor, pulse)
            }
        } else if overdrive.boost > 0 || transitioning {
            pose.attachmentMargin = ceil(7 * modelScale)
        }

        let hoverHeight = ChassisGait.hoverHeight(build: build, time: reduceMotion || assembly != nil ? nil : time)
        if let height = hoverHeight { pose.jetTravel = height-fit.restLift }
        afterimagePose = !reduceMotion && (!latest.dashAfterimages.isEmpty || !previous.dashAfterimages.isEmpty) ? pose : nil
        let hoverDelta = hoverHeight.map { height in
            ChassisGait.projectedHeight(height - fit.restLift, robot: robotID, formScale: formScale)
        } ?? 0
        var origin = CGPoint(x: position.x, y: position.y + lift + CGFloat(hoverDelta) + (fitting?.lift ?? 0))
        if let split {
            origin = applyPhaseSplit(split, elapsed: splitElapsed, ground: position,
                                     origin: origin, modelScale: modelScale, pose: &pose)
        }
        // The assembly overlay sits above the dimmer. Its socket marks and orbits
        // bracket the same live mesh that was at normal battle depth last frame.
        let z = fitting == nil && weaponFitting == nil ? depth(at: position) : assemblyArt.zPosition - actors.zPosition
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit mixed hero")
        defer { BattleRenderTiming.signposter.endInterval("Submit mixed hero", interval) }
        #endif
        _ = liveMixedHero.render(fit: fit, pose: pose, at: origin, depth: z, scale: CGFloat(displayScale),
                                 requiredSockets: selection.sockets)
        liveMixedHero.setHitFlash(fitting?.flash ?? 0)
        // Take one snapshot of the painted pose for every effect, dock and salvage
        // fitting. SpriteKit may finish another queued paint later in this frame.
        let sockets = liveMixedHero.sockets()
        if split == nil, fitting == nil, weaponFitting == nil,
           build.hasBranch(.legs,.e), let jet = sockets["jet"] {
            // Trace the two pins to locate the pool when the engine tilts.
            let gimbal = sockets["gimbal"] ?? jet
            let side = min(9,max(-9,(jet.x-gimbal.x)*1.48))
            let pulse = reduceMotion ? 0.5 : 0.5+0.5*sin(pose.reactor.wheel*7+0.91)
            let power = max(pose.dashLean,pose.driveBoost,0.5*pose.strideWeight)
            let span = CGFloat(37+7*pulse+12*power)*footprint
            exhaustPower = CGFloat(0.39+0.11*pulse+0.14*power)
            exhaustLight.size = CGSize(width:span,height:span*0.49)
            exhaustLight.position = CGPoint(x:jet.x+side,y:position.y+lift)
            exhaustLight.isHidden = false
        }
        armoryPresentation.useLiveSockets(sockets, loadout: loadout, modelScale: CGFloat(modelScale * displayScale))
        if assembly == nil, latest.loadout == nil,
           let muzzle = sockets["armR"] ?? sockets["socket_armR"] ?? sockets["chestSeat"] {
            if let latestShot = latest.playerShot { observeEmittedShot(latestShot, emitter: muzzle, ground: position) }
            if let shot, shotAge < Self.muzzleFlashDuration, latest.phase == .playing {
                let age = CGFloat(shotAge / Self.muzzleFlashDuration)
                muzzleSpark.isHidden = false
                muzzleSpark.position = muzzle
                muzzleSpark.zRotation = atan2(CGFloat(sin(shot.heading)) * Self.groundScale, CGFloat(cos(shot.heading)))
                muzzleSpark.zPosition = z + 0.5
                let scale = age < 0.3 ? 0.55 + age * 1.5 : 1 - (age - 0.3) * 0.85
                muzzleSpark.setScale(scale * (reduceMotion ? 0.70 : 1))
                muzzleSpark.alpha = (1 - age * 0.78) * (reduceMotion ? 0.62 : 1)
            }
        }
        return sockets
    }

    private func overdriveMotion(at time: Double, fraction: CGFloat, reduceMotion: Bool) -> (boost: Double, spread: Double) {
        guard latest.isOverdriven || latest.overdriveTransitionElapsed != nil else { return (0, 0) }
        guard !reduceMotion else { return latest.isOverdriven ? (1, 0.11) : (0, 0) }
        let active = 0.11 + 0.025 * sin(gameplayTime(fraction: fraction) * 9)
        guard let transition = latest.overdriveTransitionElapsed else { return (1, active) }
        let elapsed = transition - (latest.visualTime - time)
        if elapsed < 0.55 {
            let q = max(0, (elapsed - 0.10) / 0.45)
            let heat = q < 0.5 ? 4 * q * q * q : 1 - 4 * pow(1 - q, 3)
            return (heat, 0.05 * q)
        }
        let rebound = min(1, (elapsed - 0.55) / 0.30) - 1
        return (1, active - 0.22 * rebound * rebound * (2.70158 * rebound + 1.70158))
    }

    private func applyPhaseSplit(_ split: PhaseBlinkSplit, elapsed: Double, ground: CGPoint, origin: CGPoint,
                                 modelScale: Double, pose: inout LiveHeroMeshPresentation.Pose) -> CGPoint {
        // Center the canvas on the travelling pieces. Only the spread between
        // their staggered paths needs padding, independent of the teleport itself.
        var centers = HeroAttachmentMotion.Groups()
        var rotations: [PhaseBlinkGroup: SIMD4<Double>] = [:]
        var bounds = CGRect.null
        for group in PhaseBlinkGroup.allCases {
            let sample = split.pose(for: group, elapsed: elapsed)
            let point = Self.project(sample.position)
            let lift = sample.lift * modelScale
            let center = SIMD3(Double(point.x), Double(point.y) + lift * cos(0.42), lift * sin(0.42))
            centers[group] = center
            if sample.angle != 0 { rotations[group] = SIMD4(sample.axisX, sample.axisY, sample.axisZ, sample.angle) }
            bounds = bounds.union(CGRect(x: center.x, y: center.y, width: 0, height: 0))
        }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let offsets = centers.mapValues { point -> SIMD3<Double> in
            let dx = point.x - Double(center.x), dy = point.y - Double(center.y)
            let groundY = dy - point.z / tan(0.42)
            return SIMD3(dx, dy, point.z - groundY / tan(0.42))
        }
        for (key, delta) in HeroAttachmentMotion.attachments(offsets) {
            pose.attachmentOffsets[key, default: .zero] += delta
        }
        pose.attachmentRotations = HeroAttachmentMotion.attachments(rotations)
        let length = hypot(split.destination.x - split.origin.x, split.destination.y - split.origin.y)
        // The maximum delay is 10% of travel and cubic easing peaks at 3x.
        // Leave room for the lateral bend and for each casting's rotating envelope.
        // A dash against a wall shortens every frame. Keep the texture
        // dimensions stable even while the effective distance is changing.
        pose.attachmentMargin = split.isThrust ? ceil(30 + 13 * modelScale)
            : ceil(32 + 0.15 * length + 16 * modelScale)
        // Walking can continue during the teleport. Close any distance to the
        // moving pilot in the final settle so the next ordinary frame joins cleanly.
        let destination = Self.project(split.destination)
        let q = min(1, max(0, (elapsed - PhaseBlinkSplit.travelDuration) / PhaseBlinkSplit.settleDuration))
        let settle = CGFloat(q * q * (3 - 2 * q))
        return CGPoint(x: origin.x + center.x - ground.x + (ground.x - destination.x) * settle,
                       y: origin.y + center.y - ground.y + (ground.y - destination.y) * settle)
    }

    private func applyMountMotion(to pose: inout LiveHeroMeshPresentation.Pose, loadout: RobotLoadout,
                                  time: Double, reduceMotion: Bool) {
        let sawsAway = sawCradlesAway
        if !reduceMotion, loadout.weapons.contains(where: { $0.weapon == .saw }) { pose.mixedSawAngle = time * 2.8 }
        pose.hiddenMountParts = Set(sawsAway.map { .saw(slot: $0.rawValue) })
        if !reduceMotion && !pose.isFitting && pose.dashLean == 0 &&
           (!latest.mountSwivels.isEmpty || !previous.mountSwivels.isEmpty) {
            let span = latest.visualTime - previous.visualTime
            let blend = span > 0 ? max(0, min(1, (time - previous.visualTime) / span)) : 1
            for mount in loadout.weapons {
                let slot = mount.slot
                let start = previous.mountSwivels[slot] ?? 0
                let end = latest.mountSwivels[slot] ?? 0
                let turn = start + (end - start) * blend
                if abs(turn) > 0.001 { pose.mountSwivels[slot.rawValue] = turn }
            }
        }
        if !reduceMotion && !latest.rotaryAngles.isEmpty {
            let span = latest.visualTime - previous.visualTime
            let blend = span > 0 ? max(0, min(1, (time - previous.visualTime) / span)) : 1
            for (slot, end) in latest.rotaryAngles where loadout[slot]?.weapon == .beltgun {
                let start = previous.rotaryAngles[slot] ?? end
                pose.drumAngles[slot.rawValue, default: 0] += start + (end - start) * blend
            }
        }
        for signal in previous.weaponMountSignals + latest.weaponMountSignals where signal.startedAt <= time {
            guard let weapon = loadout[signal.slot], weapon.weapon == signal.weapon, weapon.evolution == signal.evolution else { continue }
            if !reduceMotion && !pose.isFitting { chassisDynamics.record(signal, at: time) }
            let progress = signal.progress(at: time)
            switch signal.action {
            case .spin(let speed) where !reduceMotion && weapon.evolution == .supernova:
                // The three apertures and their emission sockets share one
                // axle and clock. Do not accumulate duplicate prior signals.
                pose.drumAngles[signal.slot.rawValue] = speed * time
                pose.weaponRecoil[signal.slot.rawValue] = 0.63 + 0.19 * cos(time*25)
            case .recoil(let port) where !reduceMotion && progress < 1:
                let channel = if weapon.weapon == .beltgun {
                    (port ?? .belt(0)).sourceAnchor(in: signal.slot) ?? signal.slot.rawValue
                } else { signal.slot.rawValue }
                pose.weaponRecoil[channel] = 1 - progress
            case .ignite where !reduceMotion && progress < 1:
                let open = min(1, progress * 10) * min(1, (1 - progress) * 7)
                let pulse = 0.71 + 0.14 * sin((time - signal.startedAt) * 27)
                pose.weaponRecoil[signal.slot.rawValue] = open * pulse
            case .charge where weapon.weapon == .cannon && progress < 1:
                pose.weaponRecoil[signal.slot.rawValue + "Charge"] = reduceMotion ? 0.35 : progress
            case .reloadTube(let tube):
                if progress < 0.55 { pose.hiddenMountParts.insert(.rocket(slot: signal.slot.rawValue, port: tube)) }
                mixedHeroRackLaunches[signal.slot] = max(mixedHeroRackLaunches[signal.slot] ?? signal.startedAt, signal.startedAt)
            default:
                break
            }
        }
        if !reduceMotion {
            for (slot, launch) in mixedHeroRackLaunches {
                let progress = (time - launch) / 0.30
                guard progress > 0, progress < 1 else { continue }
                let amount = sin(.pi * progress) * (1 - progress) / (sin(.pi * 0.30) * 0.70)
                pose.weaponRecoil[slot.rawValue] = min(1, amount)
            }
        }
    }

    private func heroChassisEmitter(named key: String) -> CGPoint? {
        if let socket = heroSockets[key] { return socket }
        switch key {
        case "lancet":
            return HeroAttachmentMotion.lancePort(loadout: latest.loadout, sockets: heroSockets)
        case "repulsorEmitter":
            guard let left = heroSockets["repulsorL"] ?? heroSockets["repulsorCenterL"],
                  let right = heroSockets["repulsorR"] ?? heroSockets["repulsorCenterR"]
            else { return nil }
            return CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
        case "cryoFieldEmitter": return heroSockets["cryoFieldPort"]
        case "mineLayerPort": return heroSockets["mineLayerDrop"]
        // Rank three has only one actuator but can issue both side cues.
        case "interruptPadL": return heroSockets["interruptPadR"]
        case "shovePadL": return heroSockets["shovePadR"]
        default: return nil
        }
    }

    // The pickup is free in the world only until its last piece reaches
    // the frame. From that instant the entire assembly is depth-tested.
    private func transfer(_ item: SKNode, from origin: CGPoint?, to anchor: CGPoint?,
                          startedAt: Double?, at time:Double, quiet:Bool) -> Bool {
        guard let origin, let anchor, let startedAt, !quiet else { item.isHidden=true; return false }
        let t = min(1,max(0,(time-startedAt)/0.47))
        guard t < 1 else { item.isHidden=true; return false }
        let step = CGFloat(t*t*(3-2*t))
        let closing = CGFloat(min(1,max(0,(t-0.42)/0.44)))
        item.position = CGPoint(x:origin.x+(anchor.x-origin.x)*step,
                                y:origin.y+(anchor.y-origin.y)*step+14*sin(.pi*step))
        item.setScale(1-0.78*closing)
        item.alpha = 1-closing*closing
        item.isHidden = closing == 1
        return true
    }

    private func renderHammerSalvage(at ground: CGPoint, lift: CGFloat, visualTime: Double, battleTime: Double,
                                     showsHero: Bool, reducedMotion: Bool, viewport: CGRect, zoom: CGFloat) {
        if let pickup = latest.hammerSalvageOrigin.map(Self.project), Self.isVisible(pickup, in: viewport, margin: 24) {
            hammerDrivePickup.position = CGPoint(x: pickup.x, y: pickup.y + 9)
            hammerDrivePickup.zPosition = depth(at: pickup) + 0.001
            hammerDrivePickup.isHidden = false
            hammerDrivePickup.render(heading: reducedMotion ? 0.3 : visualTime * 0.9, scale: 1.3, glow: 0.7)
            hammerDriveFootprint.position = pickup
            hammerDriveFootprint.isHidden = false
        } else {
            hammerDrivePickup.isHidden = true
            hammerDriveFootprint.isHidden = true
        }

        if let build = latest.chassis, let mount = build.hammerDrive, showsHero,
           transfer(hammerDriveArt, from: hammerDriveTravelOrigin, to: heroSockets[mount == .arms ? "armDrive" : "hipDrive"],
                    startedAt: hammerDriveMountedAt, at: visualTime, quiet: reducedMotion) {
            let scale = CGFloat(ChassisGait.modelScale(robot: robotID, formScale: build.form.scale))
            let heading = latest.playerOrientation.torsoHeading
            hammerDriveArt.zPosition = depth(at: ground) + 0.003
            hammerDriveArt.render(heading: heading, scale: scale*0.88, glow: 0.9)
        } else {
            hammerDriveArt.isHidden = true
            hammerDriveTravelOrigin = nil
            hammerDriveMountedAt = nil
        }
        var visible: Set<Int> = []
        for crack in latest.hammerCracks where battleTime < crack.endTime {
            let start = Self.project(crack.start)
            let end = Self.project(crack.end)
            let coverage = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                  width: abs(start.x - end.x), height: abs(start.y - end.y))
                .insetBy(dx: -CGFloat(crack.width), dy: -CGFloat(crack.width))
            guard viewport.intersects(coverage) else { continue }
            visible.insert(crack.id)
            let art: HammerCrackArt
            if let existing = hammerCrackNodes[crack.id] {
                art = existing
            } else {
                art = HammerCrackArt(crack, groundScale: Self.groundScale)
                hammerCrackNodes[crack.id] = art
                threats.addChild(art)
            }
            art.render(time: battleTime, zoom: zoom, reducedMotion: reducedMotion)
        }
        removeHidden(&hammerCrackNodes, visible: visible)
    }

    private func renderSnakeSalvage(at ground: CGPoint, lift: CGFloat, visualTime: Double, battleTime: Double,
                                    showsHero: Bool, reducedMotion: Bool, zoom: CGFloat) {
        if let pickup = latest.snakeSalvageOrigin.map(Self.project) {
            snakeDrivePickup.position = CGPoint(x: pickup.x, y: pickup.y + 13)
            snakeDrivePickup.zPosition = depth(at: pickup) + 0.002
            snakeDrivePickup.isHidden = false
            snakeDrivePickup.render(rearHeading: reducedMotion ? 0.35 : visualTime * 0.95, scale: 1.24,
                                    dorsal: true, phase: 0, glow: 1)
        } else {
            snakeDrivePickup.isHidden = true
        }
        if let build = latest.chassis, let mount = build.snakeDrive, showsHero,
           transfer(snakeDriveArt, from: snakeDriveTravelOrigin, to: heroSockets[mount == .back ? "armDrive" : "hipDrive"],
                    startedAt: snakeDriveMountedAt, at: visualTime, quiet: reducedMotion) {
            let scale = CGFloat(ChassisGait.modelScale(robot: robotID, formScale: build.form.scale))
            let heading = latest.playerOrientation.torsoHeading + .pi
            snakeDriveArt.zPosition = depth(at: ground) + 0.003
            snakeDriveArt.render(rearHeading: heading, scale: scale, dorsal: mount == .back, phase: visualTime*4.2, glow: 1)
        } else {
            snakeDriveArt.isHidden = true
            snakeDriveTravelOrigin = nil
            snakeDriveMountedAt = nil
        }
        guard let strike = latest.snakeDriveStrike, battleTime < strike.endsAt else {
            snakeStrikeArt?.removeFromParent()
            snakeStrikeArt = nil
            return
        }
        if snakeStrikeArt?.strike.id != strike.id {
            snakeStrikeArt?.removeFromParent()
            let art = SnakeDriveStrikeArt(strike)
            threats.addChild(art)
            snakeStrikeArt = art
        }
        snakeStrikeArt?.render(time: battleTime, zoom: zoom, reducedMotion: reducedMotion)
    }

    private func renderSpiderSalvage(at ground: CGPoint, lift: CGFloat, visualTime: Double, battleTime: Double,
                                     showsHero: Bool, reducedMotion: Bool, zoom: CGFloat) {
        spiderDrivePickup.isHidden = latest.spiderSalvageOrigin == nil
        if let pickup = latest.spiderSalvageOrigin.map(Self.project) {
            spiderDrivePickup.position = CGPoint(x: pickup.x, y: pickup.y + 13)
            spiderDrivePickup.zPosition = depth(at: pickup) + 0.002
            spiderDrivePickup.render(heading: reducedMotion ? 0.35 : visualTime * 0.9, scale: 1.18, mount: .back, charge: 1)
        }
        let web = latest.spiderDriveWeb
        if let build = latest.chassis, let mount = build.spiderDrive, showsHero,
           transfer(spiderDriveArt, from: spiderDriveFit?.origin, to: heroSockets[mount == .back ? "armDrive" : "hipDrive"],
                    startedAt: spiderDriveFit?.startedAt, at: visualTime, quiet: reducedMotion) {
            let scale = CGFloat(ChassisGait.modelScale(robot: robotID, formScale: build.form.scale))
            let heading = latest.playerOrientation.torsoHeading
            spiderDriveArt.zPosition = depth(at: ground) + 0.003
            spiderDriveArt.render(heading: heading, scale: scale, mount: mount, charge: 1)
        } else {
            spiderDriveArt.isHidden = true
            spiderDriveFit = nil
        }
        guard let web, battleTime < web.endsAt else {
            spiderWebArt?.removeFromParent()
            spiderWebArt = nil
            return
        }
        if spiderWebArt?.webID != web.id {
            spiderWebArt?.removeFromParent()
            let art = SpiderDriveWebArt(web)
            threats.addChild(art)
            spiderWebArt = art
        }
        spiderWebArt?.render(web, at: battleTime, zoom: zoom, reducedMotion: reducedMotion)
    }

    private var sawCradlesAway: Set<MountSlot> {
        guard let loadout = latest.loadout, loadout[.saw] != nil else { return [] }
        return Set(latest.projectiles.compactMap { blade in
            guard blade.sawFlight != nil, blade.side == .player, let slot = blade.slot,
                  loadout[slot]?.weapon == .saw, loadout[slot]?.evolution == blade.evolution else { return nil }
            return slot
        })
    }

    private func observeEmittedShot(_ shot: PlayerShotState, emitter: CGPoint, ground: CGPoint) {
        guard shot.id > lastPlayerShotID else { return }
        lastPlayerShotID = shot.id
        guard let projectile = latest.projectiles.first(where: { $0.id == shot.id }),
              projectile.age > 0, projectile.slot == nil else { return }
        let start = Self.project(shot.position)
        let emitter = CGPoint(x: start.x + emitter.x - ground.x, y: start.y + emitter.y - ground.y)
        let origin = Self.project(shot.projectileOrigin)
        let delta = CGPoint(x: emitter.x - origin.x, y: emitter.y - origin.y)
        let ending = Self.project(projectile.position)
        let dx = ending.x - origin.x, dy = ending.y - origin.y
        let distanceSquared = dx * dx + dy * dy
        // A barrel ahead of the simulated origin must not make the shot stall while it converges.
        let timeAhead = distanceSquared > 0 ? Double((delta.x * dx + delta.y * dy) / distanceSquared) * projectile.age : 0
        let duration = max(Self.shotProjectionDuration, 2 * timeAhead)
        shotCorrections[shot.id] = ShotCorrection(originDelta: delta, projectileOrigin: shot.projectileOrigin,
                                                    duration: duration, holdsElevation: true)
    }

    private func renderCoreShieldLinks(from prior: [Int: EnemyState], fraction: CGFloat, viewport: CGRect, reduceMotion: Bool) {
        guard !latest.coreShieldLinks.isEmpty || !coreShieldLinkNodes.isEmpty else { return }
        let earlierTime = previous.hud.elapsed
        let time = earlierTime + (latest.hud.elapsed - earlierTime) * Double(fraction)
        var visible = Set<Int>()
        for link in latest.coreShieldLinks {
            let pylon = Self.interpolate(prior[link.id]?.position ?? link.nodePosition, link.nodePosition, fraction: fraction)
            let host = Self.interpolate(prior[link.hostID]?.position ?? link.hostPosition, link.hostPosition, fraction: fraction)
            let bounds = CGRect(x: min(pylon.x, host.x), y: min(pylon.y, host.y),
                                width: abs(pylon.x - host.x), height: abs(pylon.y - host.y))
                .insetBy(dx: -2, dy: -2)
            guard bounds.intersects(viewport) else { continue }
            visible.insert(link.id)
            let line = coreShieldLinkNodes[link.id] ?? BattleCoreShieldLinkNode(groundScale: Self.groundScale)
            if coreShieldLinkNodes[link.id] == nil {
                coreShieldLinkNodes[link.id] = line
                actors.addChild(line)
            }
            line.zPosition = depth(at: pylon) - 0.01
            line.apply(from: pylon, to: host, id: link.id, time: time, reduceMotion: reduceMotion)
        }
        removeHidden(&coreShieldLinkNodes, visible: visible)
    }

    private func renderHiveShieldNode(_ link: CoreShieldLinkState, radius: Double, at position: CGPoint,
                                      lift: CGFloat, time: Double, reduceMotion: Bool) {
        let art: HiveShieldNodeArt
        if let existing = hiveShieldNodes[link.id] {
            art = existing
        } else {
            art = HiveShieldNodeArt()
            hiveShieldNodes[link.id] = art
            actors.addChild(art)
            let shadow = SKShapeNode(ellipseOf: CGSize(width: 28, height: 14))
            shadow.fillColor = UIColor.black.withAlphaComponent(0.54)
            shadow.lineWidth = 0
            shadow.zPosition = 0.1
            shadows[link.id] = shadow
            actors.addChild(shadow)
        }
        // The link and the neutral 3D center share the simulation position.
        art.position = CGPoint(x: position.x, y: position.y + lift)
        art.zPosition = depth(at: position)
        art.apply(id: link.id, radius: radius, time: time, hitFlashRemaining: link.hitFlashRemaining,
                  reduceMotion: reduceMotion)
        shadows[link.id]?.position = CGPoint(x: position.x, y: position.y - 22 * radius / 16 * cos(0.42))
    }

    private func renderHiveCoreShield(at ground: CGPoint, radius: Double, time: Double, reduceMotion: Bool) {
        let ring: SKShapeNode
        if let existing = hiveCoreShield {
            ring = existing
        } else {
            ring = SKShapeNode()
            ring.yScale = Self.groundScale
            ring.strokeColor = .iskra(0x46E3FF)
            ring.lineWidth = 2
            ring.blendMode = .add
            ring.zPosition = BattleThreatLayer.secondary
            threats.addChild(ring)
            hiveCoreShield = ring
        }
        let reach = CGFloat(radius)
        if hiveCoreShieldRadius != reach {
            ring.path = CGPath(ellipseIn: CGRect(x: -reach, y: -reach, width: 2 * reach, height: 2 * reach), transform: nil)
            hiveCoreShieldRadius = reach
        }
        ring.position = ground
        ring.alpha = reduceMotion ? 0.5 : CGFloat(0.5 + sin(time * 8) * 0.2)
        ring.isHidden = false
    }

    private func renderHiveCore(_ pose: HiveCorePoseState, enemy: EnemyState, at ground: CGPoint,
                                fraction: CGFloat, transition: (kind: BossTransitionKind, progress: Double)?,
                                reduceMotion: Bool) -> Bool {
        guard let art = hiveCoreArt else { return false }
        let prior = previous.hiveCorePose.flatMap { $0.actorID == pose.actorID && $0.phase == pose.phase ? $0 : nil } ?? pose
        let blend = Double(fraction)
        let time = prior.modelTime + (pose.modelTime - prior.modelTime) * blend
        let rotation = prior.rotation + (pose.rotation - prior.rotation) * blend
        let vent = prior.vent + (pose.vent - prior.vent) * blend
        let armorGap = prior.armorGap + (pose.armorGap - prior.armorGap) * blend
        let facing = Self.interpolatedHeading(prior.eyeHeading, pose.eyeHeading, fraction: fraction)
        let lifecycle = transition.map {
            HiveCoreArt.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure,
                                   progress: $0.progress, seed: enemy.id)
        }
        if !hiveCoreArtMounted {
            actors.addChild(art)
            hiveCoreArtMounted = true
        }
        art.position = ground
        art.zPosition = depth(at: ground)
        art.alpha = enemy.isPhased && reduceMotion ? 0.78 : 1
        art.isHidden = false
        art.apply(radius: enemy.radius, time: time, rotation: rotation, phase: pose.phase, armorGap: armorGap,
                  exposure: vent, heading: facing, laser: pose.laserOn, reduceMotion: reduceMotion,
                  transition: lifecycle)
        return true
    }

    private func renderArachna(_ enemy: EnemyState, from prior: EnemyState, pose: BossPoseState?,
                               transition: (kind: BossTransitionKind, progress: Double)?,
                               at ground: CGPoint, lift: CGFloat, fraction: CGFloat, time: Double,
                               showsLatest: Bool, reduceMotion: Bool) -> Bool {
        guard let art = arachnaWalkArt else { return false }
        let frozen = latest.hud.fieldFreezeRemaining > 0 || enemy.activeStatuses.contains(.frozen)
        let heading = frozen ? enemy.heading
            : liveBossHeading(enemy, from: prior, start: prior.arachnaGait?.heading ?? prior.heading,
                              target: enemy.arachnaGait?.heading ?? enemy.heading, fraction: fraction)
        if let transition {
            guard art.applyLifecycle(radius: enemy.radius, heading: heading,
                                     kind: transition.kind == .arrival ? .arrival : .reconfigure,
                                     progress: transition.progress, seed: enemy.id, time: time) else { return false }
        } else {
            let blend = Double(fraction)
            let initialPhase = prior.arachnaGait?.phase ?? enemy.arachnaGait?.phase ?? 0
            let phase = initialPhase + ((enemy.arachnaGait?.phase ?? initialPhase) - initialPhase) * blend
            let initialWeight = prior.arachnaGait?.weight ?? 0
            let weight = frozen ? 0 : initialWeight + ((enemy.arachnaGait?.weight ?? 0) - initialWeight) * blend
            let combat = arachnaCombatPose(from: pose, showsLatest: showsLatest, fraction: fraction, lift: lift,
                                          reduceMotion: reduceMotion)
            art.apply(radius: enemy.radius, heading: heading, phase: phase, weight: weight,
                      time: time, frozen: frozen, combat: combat, reduceMotion: reduceMotion)
        }
        if !arachnaWalkArtMounted {
            actors.addChild(art)
            arachnaWalkArtMounted = true
        }
        art.position = ground
        art.zPosition = depth(at: ground)
        art.alpha = enemy.isPhased && transition == nil ? 0.78 : 1
        art.isHidden = false
        return true
    }

    private func arachnaCombatPose(from pose: BossPoseState?, showsLatest: Bool, fraction: CGFloat, lift: CGFloat,
                                   reduceMotion: Bool) -> ArachnaWalkArt.CombatPose? {
        let blend = Double(fraction)
        let earlierPose = previous.bossPose.flatMap { $0.boss == .arachna ? $0 : nil }
        let shown = showsLatest ? pose : earlierPose
        let progress: Double
        if let earlierPose, let pose, earlierPose.stage == pose.stage, earlierPose.arachnaAction == pose.arachnaAction,
           pose.progress >= earlierPose.progress {
            progress = earlierPose.progress + (pose.progress - earlierPose.progress) * blend
        } else {
            progress = shown?.progress ?? 0
        }
        return Self.arachnaCombatPose(shown, progress: progress, lift: lift, reduceMotion: reduceMotion)
    }

    private static func arachnaCombatPose(_ pose: BossPoseState?, progress: Double, lift: CGFloat,
                                         reduceMotion: Bool) -> ArachnaWalkArt.CombatPose? {
        guard let pose else { return lift > 0 ? .init(projectedLift: lift) : nil }
        let q = min(1, max(0, progress))
        let action = pose.arachnaAction
        let projectedLift = reduceMotion ? 0 : lift
        let easeOut = 1 - pow(1 - q, 3)
        switch pose.stage {
        case .wind:
            let brace = action == .brood ? nil : (reduceMotion ? 0.8 : easeOut)
            return .init(brace: brace, projectedLift: projectedLift, releasingEggs: action == .brood)
        case .active:
            let brace: Double?
            if action == .brood {
                brace = nil
            } else if action == .leap {
                // Release the loaded knees as the body lifts; the landing starts with planted feet.
                brace = reduceMotion ? 0 : pow(1 - min(1, q / 0.22), 3)
            } else {
                brace = reduceMotion ? 0.56 : 1 - 0.44 * easeOut
            }
            return .init(brace: brace, projectedLift: projectedLift, releasingEggs: action == .brood)
        case .recover:
            let exposure = reduceMotion ? 1 : bossDriveExposure(at: q)
            let settle = min(1, q / 0.22)
            let brace: Double?
            if reduceMotion || action == .brood {
                brace = nil
            } else if action == .leap {
                brace = 1.2 * exposure + (1 - exposure) * 0.35 * pow(sin(.pi * settle), 2)
            } else {
                brace = 1.2 * exposure + (1 - exposure) * 0.56 * pow(1 - settle, 3)
            }
            return .init(brace: brace, exposure: exposure, projectedLift: projectedLift)
        }
    }

    private func advanceSkitterGaits() {
        guard mapID == .rust else { return }
        var living = [Int: SkitterGait](minimumCapacity: skitterGaits.count)
        for enemy in latest.enemies where enemy.kind == .skitter {
            var gait = skitterGaits[enemy.id] ?? SkitterGait(enemy)
            gait.advance(enemy, at: latest.hud.elapsed)
            living[enemy.id] = gait
        }
        skitterGaits = living
    }

    private func renderEnemies(from prior: [Int: EnemyState], fraction: CGFloat, time: Double,
                               heroAt: CGPoint, heroBody: CGPoint?, clearance: PilotClearance,
                               viewport: CGRect, reduceMotion: Bool)
        -> (wardenPulseOrigin: CGPoint?, usesLiveHive: Bool) {
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Render enemies")
        defer { BattleRenderTiming.signposter.endInterval("Render enemies", interval) }
        #endif
        if !didPrepareHammer, latest.hud.boss == .hammer {
            didPrepareHammer = true
            LiveHammerMeshPresentation.prepare(sector: bossAssetSector)
        }
        let battleTime = previous.hud.elapsed + (latest.hud.elapsed - previous.hud.elapsed) * Double(fraction)
        let liveModels = nearbyEnemyModels(from: prior, fraction: fraction, heroAt: heroAt, viewport: viewport)
        armoryPresentation.magnetic.begin(at: heroAt)
        liveSerpent.beginFrame()
        var attemptedLiveHammer = false
        var attemptedLiveWarden = false
        var attemptedLiveSluice = false
        var attemptedLiveDockkeeper = false
        var attemptedLiveHive = false
        var attemptedLiveReaper = false
        var heroOcclusion: CGFloat = 0
        defer {
            liveEnemies.endFrame()
            liveSerpent.endFrame()
            if !attemptedLiveHammer { liveHammer.hide() }
            if !attemptedLiveWarden { liveWarden.hide() }
            if !attemptedLiveSluice { liveSluice.hide() }
            if !attemptedLiveDockkeeper { liveDockkeeper.hide() }
            if !attemptedLiveHive { liveHive.hide() }
            if !attemptedLiveReaper { liveReaper.hide() }
            renderHeroLocator(at: heroAt, opacity: heroOcclusion)
        }
        var visible = Set<Int>()
        var hiveShieldIDs = Set<Int>()
        var eliteIDs = Set<Int>()
        var frozenIDs = Set<Int>()
        var variantIDs = Set<Int>()
        var skyguardTargetVisible = false
        var airRaidWakeVisible = false
        var hiveCoreArtVisible = false
        var arachnaWalkArtVisible = false
        paintedHiveCoreID = nil
        paintedArachnaID = nil
        hiveCoreShield?.isHidden = true
        for fitting in orbitalBossFittings.values { fitting.isHidden = true }
        let showsLatest = time >= latest.visualTime
        let visibleSnapshot = showsLatest ? latest : previous
        var wardenPulseOrigin: CGPoint?
        var usesLiveHive = false
        for enemy in latest.enemies {
            let earlier = prior[enemy.id] ?? enemy
            let position = Self.interpolate(earlier.position, enemy.position, fraction: fraction)
            let transition = latest.hud.bossTransition.flatMap { $0.actorID == enemy.id ? $0 : nil }
            let pose = enemy.boss.flatMap { boss in latest.bossPose.flatMap { $0.boss == boss ? $0 : nil } }
            let pylonLink = enemy.kind == .coreNode ? latest.coreShieldLinks.first { $0.id == enemy.id } : nil
            let reaperFrame = enemy.boss == .reaper && transition == nil
                ? reaperRoutineFrame(actorID: enemy.id, shown: visibleSnapshot.reaperPose,
                                    fraction: fraction, reduceMotion: reduceMotion) : nil
            let linkAssembly = enemy.serpentBody.map {
                serpentLinkAssembly($0, from: earlier.serpentBody ?? $0, fraction: fraction)
            }
            let lift = if let linkAssembly, !reduceMotion {
                pow(1 - linkAssembly, 2) * 29
            } else {
                enemyLift(enemy, pose: pose, fraction: fraction, reduceMotion: reduceMotion)
                    + CGFloat(enemy.magneticCapture?.lift ?? 0) * (reduceMotion ? 0.48 : 1)
            }
            let leapFrame = transition == nil
                ? arachnaLeapFrame(pose: pose, enemy: enemy, lift: lift, reduceMotion: reduceMotion) : nil
            let serpentFrame = enemy.boss == .serpent && transition == nil
                ? tunnelEaterJawFrame(pose: pose, heading: enemy.heading, reduceMotion: reduceMotion) : nil
            let playsLiveTransition = switch enemy.boss {
            case .hammer, .arachna, .serpent, .warden, .sluice, .dockkeeper, .hive, .reaper, .core: true
            default: false
            }
            let liveTransition = playsLiveTransition && !reduceMotion
                ? bossTransitionFrame(for: enemy.id, current: transition, fraction: fraction, showsLatest: showsLatest)
                : nil
            let shownTransition: BossTransitionKind? = if reduceMotion { nil }
                else if playsLiveTransition { liveTransition?.kind }
                else { transition?.kind }
            let variant = pose?.variant
            let anchorY = reaperFrame?.anchorY ?? 0.27
            let bounds = Self.enemyBounds(enemy, at: position, lift: lift, transition: shownTransition, variant: variant, anchorY: anchorY)
            guard bounds.intersects(viewport) || enemy.workshopBoss?.parts.contains(where: {
                viewport.insetBy(dx: -55, dy: -75).contains(Self.project($0.position))
            }) == true else { continue }
            let linkedHiveShield = latest.hiveCoreShieldHalo.flatMap { $0.ownerID == enemy.id ? $0 : nil }
            if let linkedHiveShield {
                renderHiveCoreShield(at: position, radius: linkedHiveShield.radius, time: battleTime, reduceMotion: reduceMotion)
            }
            visible.insert(enemy.id)
            if let pylonLink {
                hiveShieldIDs.insert(enemy.id)
                renderHiveShieldNode(pylonLink, radius: enemy.radius, at: position, lift: lift, time: battleTime,
                                     reduceMotion: reduceMotion)
                if frozenIDs.count < 36, enemy.activeStatuses.contains(.frozen) {
                    frozenIDs.insert(enemy.id)
                    renderFrozenMarker(id: enemy.id, at: position, radius: CGFloat(enemy.radius))
                }
                continue
            }
            if let workshopBoss = enemy.workshopBoss {
                let shown = visibleSnapshot.enemies.first { $0.id == enemy.id } ?? enemy
                renderWorkshopBoss(shown.workshopBoss ?? workshopBoss, enemy: shown, at: position,
                                   time: time, reduceMotion: reduceMotion)
                if enemy.activeStatuses.contains(.frozen) {
                    frozenIDs.insert(enemy.id)
                    renderFrozenMarker(id: enemy.id, at: position, radius: CGFloat(enemy.radius))
                }
                continue
            }
            if let joint = enemy.serpentBody, let linkAssembly {
                renderSerpentJoint(joint, enemy: enemy, from: earlier, at: position, fraction: fraction,
                                   assembly: linkAssembly, lift: lift, time: time, reduceMotion: reduceMotion)
                continue
            }
            let enemyName = enemy.kind?.rawValue ?? "skitter"
            let liveModel = liveModels[enemy.id]
            var regionalEnemyName = liveModel == nil ? enemy.kind.flatMap(regionalEnemyTextureName) : nil
            let node: SKSpriteNode
            if let existing = characters[enemy.id] {
                node = existing
            } else {
                let tint = enemy.boss.flatMap { UIColor.iskraHex(mapID.bossDefinition($0).accentHex) }
                    ?? enemy.kind.flatMap { UIColor.iskraHex($0.data.accentHex) } ?? .iskraEnemy
                // A live actor needs a transform and a shadow. Resolve the
                // legacy texture only after a real mesh failure below, never
                // at the moment a boss spawns or changes animation.
                let source: SKTexture?
                if liveModel != nil || enemy.boss != nil {
                    source = nil
                } else {
                    let name = regionalEnemyName ?? "enemy-\(enemyName)"
                    source = texture(named: name) ?? cached("fallback-\(name)") {
                        Self.makeEnemyFallback(kind: enemy.kind, boss: nil, accent: tint)
                    }
                }
                node = SKSpriteNode(texture: source)
                node.anchorPoint = CGPoint(x: 0.5, y: 0.27)
                let factor: Double = enemy.boss == .reaper ? 6.25 : enemy.boss == nil ? 4 : 5
                let diameter = CGFloat(enemy.radius * factor)
                node.size = CGSize(width: diameter, height: diameter)
                node.color = tint
                characters[enemy.id] = node
                actors.addChild(node)
                let shadowRadius = enemy.kind == .eater ? EnemyKind.eater.data.radius : enemy.radius
                let shadow = SKShapeNode(ellipseOf: CGSize(width: shadowRadius * 2.45, height: shadowRadius * 0.86))
                shadow.fillColor = UIColor.black.withAlphaComponent(0.54)
                shadow.lineWidth = 0
                shadow.strokeColor = UIColor.iskraCyan.withAlphaComponent(0.7)
                shadow.zPosition = 0.1
                if mapID == .orbit && enemy.kind == .saucer {
                    let radius = CGFloat(shadowRadius)
                    let footprint = CGMutablePath()
                    footprint.addLines(between: [(-1.36, 0), (-0.94, 0.40), (-0.55, 0.40), (-0.36, 0.54),
                                                  (0.36, 0.54), (0.55, 0.40), (0.94, 0.40), (1.36, 0),
                                                  (0.82, -0.39), (-0.82, -0.39)].map { x, y in
                        CGPoint(x: x * radius, y: y * radius * Self.groundScale)
                    })
                    footprint.closeSubpath()
                    let cast = SKShapeNode(path: footprint)
                    cast.name = "orbital-saucer-shadow"
                    cast.fillColor = UIColor.black.withAlphaComponent(0.46)
                    cast.strokeColor = .clear
                    // This cast lies on the deck below the danger edges, with the status outline at its usual height.
                    cast.zPosition = BattleThreatLayer.ground - actors.zPosition - shadow.zPosition
                    shadow.fillColor = .clear
                    shadow.addChild(cast)
                }
                actors.addChild(shadow)
                shadows[enemy.id] = shadow
            }
            node.position = CGPoint(x: position.x, y: position.y + lift)
            if enemy.boss == .reaper, node.anchorPoint.y != anchorY {
                node.anchorPoint = CGPoint(x: 0.5, y: anchorY)
            }
            node.zPosition = depth(at: position)
            node.alpha = enemy.isPhased ? 0.28 : 1
            if enemy.boss != nil, let heroBody, transition == nil, !enemy.isPhased, position.y < heroAt.y {
                let overlap = Self.bossOcclusion(at: node.position, radius: CGFloat(enemy.radius), heroBody: heroBody)
                node.alpha = 1 - 0.72 * overlap
                heroOcclusion = max(heroOcclusion, overlap)
            } else if enemy.boss == nil, heroBody != nil, !enemy.isPhased, position.y <= heroAt.y {
                // Flyers can pass in front even when their ground circles
                // have ample separation. Let the pilot win the depth tie
                // only as far as the opponent's upper shell can reach.
                let r = CGFloat(enemy.radius)
                let upper = CGPoint(x: node.position.x, y: node.position.y + 0.62*r)
                let near = clearance.overlaps(upper, pad: r*0.68)
                if near, upper.y + r*0.72 > clearance.body.minY + 6 {
                    node.zPosition = depth(at: heroAt)-0.011
                }
            }
            var drawsLiveDockkeeper = false
            if enemy.boss == .dockkeeper {
                attemptedLiveDockkeeper = true
                let alpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                drawsLiveDockkeeper = renderLiveDockkeeper(enemy, shown: visibleSnapshot.bossPose, transition: liveTransition,
                                                           at: node.position, depth: node.zPosition, fraction: fraction,
                                                           alpha: alpha, reduceMotion: reduceMotion)
            }
            let gateFrame = enemy.boss == .dockkeeper && !drawsLiveDockkeeper && transition == nil
                ? orbitDockkeeperGateFrame(pose: visibleSnapshot.bossPose, shutters: visibleSnapshot.dockkeeperShutters,
                                          reduceMotion: reduceMotion) : nil
            var drawsLiveHive = false
            if enemy.boss == .hive {
                attemptedLiveHive = true
                let alpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                drawsLiveHive = renderLiveHive(enemy, shown: visibleSnapshot.hiveCarrierPose, transition: liveTransition,
                                               at: node.position, depth: node.zPosition, fraction: fraction,
                                               time: battleTime, alpha: alpha, reduceMotion: reduceMotion)
                usesLiveHive = usesLiveHive || drawsLiveHive
            }
            let hiveFrame = enemy.boss == .hive && !drawsLiveHive && transition == nil
                ? hiveRotorFrame(pose: pose, fraction: fraction, reduceMotion: reduceMotion) : nil
            if hiveFrame != nil && !reduceMotion { node.position.y += OrbitHiveArt.bob(at: battleTime, radius: enemy.radius) }
            let orientedFrame = hiveFrame ?? leapFrame ?? gateFrame
            var drawsLiveWarden = false
            var wardenFrame: (name: String, bytes: Int, column: Int, port: CGPoint, heading: Double)? = nil
            if enemy.boss == .warden {
                attemptedLiveWarden = true
                let beam = liveTransition == nil && transition == nil ? activeWardenBeam(for: enemy.id) : nil
                let alpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                drawsLiveWarden = renderLiveWarden(enemy, from: earlier, firing: beam, transition: liveTransition,
                                                   at: node.position, depth: node.zPosition, fraction: fraction,
                                                   alpha: alpha, reduceMotion: reduceMotion)
                if drawsLiveWarden {
                    if let beam { wardenPulseOrigin = liveWarden.socket(named: "wardenPort", matchingTurretHeading: beam.heading) }
                } else if transition == nil {
                    wardenFrame = orbitWardenFrame(actorID: enemy.id, reduceMotion: reduceMotion)
                    if beam != nil, let frame = wardenFrame {
                        let scale = CGFloat(enemy.radius / 36)
                        wardenPulseOrigin = CGPoint(x: node.position.x + frame.port.x * scale,
                                                    y: node.position.y + frame.port.y * scale)
                    }
                }
            }
            let keepsAuthoredFacing = orientedFrame != nil || reaperFrame != nil || wardenFrame != nil || serpentFrame != nil
            node.xScale = !keepsAuthoredFacing && cos(enemy.heading) < 0 ? -1 : 1
            let corePose = latest.hiveCorePose.flatMap { $0.actorID == enemy.id ? $0 : nil }
            let drawsHiveCore = corePose.map {
                renderHiveCore($0, enemy: enemy, at: position, fraction: fraction, transition: liveTransition, reduceMotion: reduceMotion)
            } == true
            let drawsArachna: Bool
            if enemy.boss == .arachna {
                drawsArachna = renderArachna(enemy, from: earlier, pose: pose, transition: liveTransition,
                                             at: position, lift: lift,
                                             fraction: fraction, time: battleTime, showsLatest: showsLatest,
                                             reduceMotion: reduceMotion)
            } else {
                drawsArachna = false
            }
            hiveCoreArtVisible = hiveCoreArtVisible || drawsHiveCore
            arachnaWalkArtVisible = arachnaWalkArtVisible || drawsArachna
            if drawsHiveCore {
                paintedHiveCoreID = enemy.id
                if !enemy.isPhased { hiveCoreArt?.alpha = node.alpha }
            }
            if drawsArachna {
                paintedArachnaID = enemy.id
                if !enemy.isPhased { arachnaWalkArt?.alpha = node.alpha }
            }
            node.isHidden = drawsHiveCore || drawsArachna || drawsLiveWarden || drawsLiveDockkeeper || drawsLiveHive
            if enemy.boss == .hammer {
                attemptedLiveHammer = true
                let hammerAlpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                node.isHidden = renderLiveHammer(enemy, from: earlier, pose: pose, shown: visibleSnapshot,
                                                 transition: liveTransition, at: node.position, depth: node.zPosition,
                                                 fraction: fraction, time: battleTime, alpha: hammerAlpha,
                                                 reduceMotion: reduceMotion)
            }
            if enemy.boss == .serpent {
                let serpentAlpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                node.isHidden = renderLiveSerpent(enemy, from: earlier, pose: pose, shown: visibleSnapshot.bossPose,
                                                  transition: liveTransition, at: node.position, depth: node.zPosition,
                                                  fraction: fraction, time: battleTime, alpha: serpentAlpha, reduceMotion: reduceMotion)
            }
            if enemy.boss == .sluice {
                attemptedLiveSluice = true
                let alpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                node.isHidden = renderLiveSluice(enemy, from: earlier, shown: visibleSnapshot.bossPose, transition: liveTransition,
                                                 at: node.position, depth: node.zPosition, fraction: fraction,
                                                 alpha: alpha, reduceMotion: reduceMotion)
            }
            if enemy.boss == .reaper {
                attemptedLiveReaper = true
                let alpha: CGFloat = if liveTransition != nil { 1 } else if transition != nil { 0.78 } else { node.alpha }
                node.isHidden = renderLiveReaper(enemy, from: earlier, shown: visibleSnapshot.reaperPose,
                                                 transition: liveTransition, at: node.position, depth: node.zPosition,
                                                 fraction: fraction, time: battleTime, alpha: alpha,
                                                 reduceMotion: reduceMotion)
                if !node.isHidden, reaperFrame != nil, !reduceMotion {
                    node.position.y += CGFloat(2 * sin(battleTime * 2) * 1.55 * (enemy.radius / 28) * cos(0.42))
                }
            }
            if !node.isHidden, let boss = enemy.boss {
                let mapped = "boss-\(bossAssetSector)-\(boss.rawValue)"
                let generic = "boss-\(boss.rawValue)"
                let baseName = texture(named: mapped) != nil ? mapped : generic
                let oriented = wardenFrame.map {
                    poseTexture(named: $0.name, estimatedBytes: $0.bytes, column: $0.column, columns: Self.wardenPoseColumns)
                } ?? serpentFrame.map {
                    poseTexture(named: $0.name, estimatedBytes: $0.bytes, column: $0.column, columns: Self.tunnelEaterJawColumns)
                } ?? reaperFrame.map {
                    poseTexture(named: $0.name, estimatedBytes: $0.bytes, column: $0.column, columns: $0.columns)
                } ?? orientedFrame.map { poseTexture(named: $0.name, estimatedBytes: $0.bytes) }
                let building = transition.flatMap { motion -> (texture: SKTexture, scale: Double)? in
                    guard !reduceMotion else { return nil }
                    let arrival = motion.kind == .arrival
                    let frame = Int((motion.progress * (arrival ? 7 : 4)).rounded())
                    let name = "\(baseName)-\(motion.kind.rawValue)-\(frame)"
                    let pixels = arrival ? 672 : 480
                    return (poseTexture(named: name, estimatedBytes: pixels * pixels * 4), arrival ? 2.5 : 1.4)
                }
                let posing = pose.flatMap { pose -> (texture: SKTexture, scale: Double)? in
                    guard oriented == nil else { return nil }
                    let frame = Self.bossActionFrame(pose, reduceMotion: reduceMotion)
                    let phase = "\(pose.stage.rawValue)-\(frame)"
                    if let variant = pose.variant,
                       let action = texture(named: "\(baseName)-\(variant.rawValue)-\(phase)")
                        ?? texture(named: "\(generic)-\(variant.rawValue)-\(phase)") {
                        return (action, variant == .fissures ? 4.0 / 3.0 : 1)
                    }
                    return (texture(named: "\(baseName)-\(phase)") ?? texture(named: "\(generic)-\(phase)")).map { ($0, 1) }
                }
                let opening = enemy.isVulnerable ? (texture(named: "\(baseName)-opening") ?? texture(named: "\(generic)-opening")) : nil
                if let texture = building?.texture ?? oriented ?? posing?.texture ?? opening ?? texture(named: baseName), node.texture !== texture {
                    let diameter = enemy.radius * (boss == .reaper && baseName == mapped ? 6.25 : 5) * (building?.scale ?? posing?.scale ?? 1)
                    node.texture = texture
                    node.size = CGSize(width: diameter, height: diameter)
                }
                if node.texture == nil {
                    node.texture = cached("fallback-\(generic)") {
                        Self.makeEnemyFallback(kind: nil, boss: boss, accent: node.color)
                    }
                }
                if let transition {
                    node.alpha = building == nil ? 0.78 : shownTransition == .arrival ? CGFloat(min(1, transition.progress * 5)) : 1
                }
                node.colorBlendFactor = enemy.isVulnerable && oriented == nil && posing == nil && opening == nil ? 0.38 : 0
            } else if let kind = enemy.kind {
                if kind == .charger {
                    let forward = CGFloat(cos(enemy.heading))
                    switch enemy.chargerPose {
                    case .windup:
                        node.yScale = 0.80
                        node.zRotation = -0.17 * forward
                    case .dash:
                        node.xScale *= 1.12
                        node.yScale = 0.94
                        node.zRotation = -0.08 * forward
                    case .recovery:
                        node.yScale = 1.06
                        node.zRotation = 0.13 * forward
                    case nil:
                        node.yScale = 1
                        node.zRotation = 0
                    }
                }
                let canvasAngle = -enemy.heading
                let folded = cos(canvasAngle) < 0 ? .pi - canvasAngle : canvasAngle
                let yaw = atan2(sin(folded), cos(folded))
                let heading = min(4, max(0, Int(((yaw + .pi / 2) / (.pi / 4)).rounded())))
                let frame: Int
                if kind == .skitter, mapID == .rust, enemy.vanguard == nil {
                    let gait = skitterGaits[enemy.id] ?? SkitterGait(enemy)
                    let pose = gait.pose(heading: heading, at: battleTime, fraction: fraction, reduceMotion: reduceMotion)
                    frame = pose.frame
                    node.xScale *= pose.spread
                    node.yScale = 0.92
                    node.position.y += pose.lift
                } else {
                    frame = reduceMotion || enemy.chargerPose != nil ? 0 : animatedEnemyFrame(kind, id: enemy.id)
                }
                var bodyHeight = Self.skyguardBodyHeight(for: kind, raidPose: enemy.airRaidPose)
                let flightOrigin = node.position.y
                let expandDrone = kind == .wingdrone || kind == .drone
                let flightScale: CGFloat = 1.20
                if expandDrone {
                    node.xScale *= flightScale
                    node.yScale = flightScale
                    node.position.y -= node.size.height * (bodyHeight - node.anchorPoint.y) * (flightScale - 1)
                }
                if let model = liveModel {
                    node.isHidden = renderLiveEnemy(enemy, kind: kind, from: earlier, model: model, matching: node,
                                                    fraction: fraction, time: battleTime, reduceMotion: reduceMotion)
                }
                if !node.isHidden {
                    // Only a missing/corrupt mesh or an unmodelled prop reaches this path.
                    if liveModel != nil { regionalEnemyName = regionalEnemyTextureName(kind) }
                    let baseName = regionalEnemyName ?? "enemy-\(enemyName)"
                    let source = heading == 3 ? baseName : "\(baseName)-heading-\(heading)"
                    let raidPose = enemy.airRaidPose.flatMap { pose in
                        kind.isAirborne ? texture(named: "\(baseName)-\(pose.rawValue)-\(heading)") : nil
                    }
                    let visual = raidPose ?? texture(named: "\(source)-walk-\(frame)") ?? texture(named: "\(baseName)-walk-\(frame)")
                        ?? texture(named: baseName)
                    if let visual, node.texture !== visual { node.texture = visual }
                    if node.texture == nil {
                        node.texture = cached("fallback-\(baseName)") {
                            Self.makeEnemyFallback(kind: kind, boss: nil, accent: node.color)
                        }
                    }
                    let shownRaidPose = raidPose == nil ? nil : enemy.airRaidPose
                    bodyHeight = visual == nil ? 0.5 : Self.skyguardBodyHeight(for: kind, raidPose: shownRaidPose)
                    if expandDrone {
                        let shift = node.size.height * (bodyHeight - node.anchorPoint.y) * (flightScale - 1)
                        node.position.y = flightOrigin - shift
                    }
                }
                if let mark = enemy.magneticCapture {
                    let socket = node.isHidden ? liveEnemies.socket(named: "hull", id: enemy.id) : nil
                    let center = socket ?? CGPoint(x: node.position.x, y: node.position.y + CGFloat(enemy.radius) * 0.58)
                    armoryPresentation.magnetic.include(mark, ground: position, hull: center, radius: CGFloat(enemy.radius))
                }
                let showsWake = kind == .saucer && enemy.airRaidPose == .strike && !reduceMotion && !enemy.isPhased
                    && latest.hud.fieldFreezeRemaining <= 0 && !enemy.activeStatuses.contains(.frozen)
                let lock = latest.skyguardTargetLock.flatMap { $0.targetID == enemy.id ? $0 : nil }
                if showsWake || lock != nil {
                    let liveHull = node.isHidden ? liveEnemies.socket(named: "hull", id: enemy.id) : nil
                    let hull = liveHull ?? Self.enemyHullCenter(of: node, bodyHeight: bodyHeight)
                    if showsWake {
                        airRaidWake.position = hull
                        airRaidWake.zRotation = atan2(CGFloat(sin(enemy.heading)) * Self.groundScale, CGFloat(cos(enemy.heading)))
                        airRaidWake.zPosition = node.zPosition - 0.02
                        airRaidWake.lineWidth = 1.15 * battleCamera.xScale
                        airRaidWakeVisible = true
                    }
                    if let lock {
                        showSkyguardTargetLock(at: hull, radius: max(14, CGFloat(enemy.radius) + 6),
                                               opacity: lock.opacity(at: battleTime))
                        skyguardTargetVisible = true
                    }
                }
                if let variant = enemy.variant {
                    node.color = .iskra(variant.kind.accentHex)
                    // The marker keeps its tactical color while the authored panels retain their material.
                    node.colorBlendFactor = regionalEnemyName == nil ? 0.38 : 0
                    if variant.kind != .shield || variant.shieldFraction > 0 {
                        variantIDs.insert(enemy.id)
                        renderVariantMark(variant, id: enemy.id, at: position, radius: enemy.radius, reduceMotion: reduceMotion)
                    }
                } else {
                    node.colorBlendFactor = 0
                }
                if kind == .eater, node.size.width != enemy.radius * 4 {
                    node.size = CGSize(width: enemy.radius * 4, height: enemy.radius * 4)
                }
            }
            let lifecycleFitting = drawsArachna ? arachnaWalkArt?.lifecycleFittingPose : nil
            if mapID == .orbit, !drawsLiveWarden, shownTransition == nil || lifecycleFitting != nil, let boss = enemy.boss,
               boss == .warden || boss == .arachna {
                let atlasHeading = -Double.pi / 2 + 0.55
                let heading: Double
                let crouch: Double
                if boss == .warden {
                    heading = wardenFrame?.heading ?? atlasHeading
                    crouch = 0
                } else if let lifecycleFitting {
                    heading = lifecycleFitting.heading
                    crouch = 0
                } else if drawsArachna, let live = arachnaWalkArt?.fittingPose {
                    heading = live.heading
                    crouch = live.crouch
                } else if leapFrame != nil {
                    heading = Double(Self.facingIndex(enemy.heading)) * .pi / 4
                    crouch = pose?.stage == .wind ? 5 : 0
                } else {
                    heading = atlasHeading
                    crouch = Self.arachnaAtlasCrouch(for: pose, reduceMotion: reduceMotion)
                }
                let fitting = orbitalBossFittings[boss] ?? OrbitalBossFitting(boss: boss)
                if orbitalBossFittings[boss] == nil {
                    orbitalBossFittings[boss] = fitting
                    actors.addChild(fitting)
                }
                let liveLift = drawsArachna ? arachnaWalkArt?.fittingPose?.projectedLift : nil
                fitting.position = if lifecycleFitting != nil { position }
                    else { liveLift.map { CGPoint(x: position.x, y: position.y + $0) } ?? node.position }
                fitting.zPosition = node.zPosition + 0.00029
                fitting.xScale = drawsArachna ? 1 : node.xScale
                fitting.alpha = lifecycleFitting?.opacity ?? (drawsArachna ? arachnaWalkArt?.alpha ?? node.alpha : node.alpha)
                fitting.isHidden = false
                let port = wardenFrame.map {
                    CGPoint(x: $0.port.x * enemy.radius / 36, y: $0.port.y * enemy.radius / 36)
                }
                fitting.apply(heading: heading, radius: enemy.radius, crouch: crouch, port: port, motion: lifecycleFitting?.motion)
            }
            if let shadow = shadows[enemy.id] {
                shadow.position = position
                if enemy.kind == .saucer, let cast = shadow.children.first {
                    let descent: CGFloat = reduceMotion ? 0 : (enemy.airRaidPose == .strike ? 1 : 0)
                    let earlierDescent: CGFloat = reduceMotion ? 0 : (earlier.airRaidPose == .strike ? 1 : 0)
                    let shade = earlierDescent + (descent - earlierDescent) * fraction
                    let throwDistance = CGFloat(enemy.radius) * (0.62 - shade * 0.16)
                    cast.position = CGPoint(x: -throwDistance, y: -throwDistance * 0.44)
                    cast.alpha = enemy.isPhased ? 0.34 : 0.78 + shade * 0.18
                }
                if enemy.kind == .eater { shadow.setScale(CGFloat(enemy.radius / EnemyKind.eater.data.radius)) }
                if playsLiveTransition {
                    let scale = if let liveTransition, liveTransition.kind == .arrival {
                        CGFloat(0.4 + 0.6 * liveTransition.progress)
                    } else { CGFloat(1) }
                    if shadow.xScale != scale { shadow.setScale(scale) }
                }
                let usesStatusOutline = latest.hiveCorePose?.actorID != enemy.id
                shadow.lineWidth = usesStatusOutline && (enemy.isVulnerable || enemy.isGuarded) ? 1.6 : 0
                shadow.strokeColor = enemy.isGuarded ? .iskra(0xB1BBFF) : .iskraCyan
            }
            if let elite = enemy.elite {
                eliteIDs.insert(enemy.id)
                renderEliteRing(elite, id: enemy.id, at: position, radius: CGFloat(enemy.radius))
            }
            if frozenIDs.count < 36, enemy.activeStatuses.contains(.frozen) {
                frozenIDs.insert(enemy.id)
                renderFrozenMarker(id: enemy.id, at: position, radius: CGFloat(enemy.radius))
            }
        }
        removeHidden(&characters, visible: visible)
        removeHidden(&workshopBosses, visible: visible)
        removeHidden(&shadows, visible: visible)
        removeHidden(&eliteRings, visible: eliteIDs)
        removeHidden(&variantMarks, visible: variantIDs)
        removeHidden(&frozenMarkers, visible: frozenIDs)
        removeHidden(&hiveShieldNodes, visible: hiveShieldIDs)
        skyguardTargetLockNode.isHidden = !skyguardTargetVisible
        airRaidWake.isHidden = !airRaidWakeVisible
        if hiveCoreArtMounted { hiveCoreArt?.isHidden = !hiveCoreArtVisible }
        if arachnaWalkArtMounted { arachnaWalkArt?.isHidden = !arachnaWalkArtVisible }
        return (wardenPulseOrigin, usesLiveHive)
    }

    private func renderLiveReaper(_ enemy: EnemyState, from prior: EnemyState, shown: ReaperPoseState?,
                                  transition: (kind: BossTransitionKind, progress: Double)?,
                                  at position: CGPoint, depth: CGFloat, fraction: CGFloat, time: Double,
                                  alpha: CGFloat, reduceMotion: Bool) -> Bool {
        guard let current = latest.reaperPose, current.actorID == enemy.id else {
            liveReaper.hide()
            return false
        }
        let earlier = previous.reaperPose.flatMap { $0.actorID == enemy.id ? $0 : nil } ?? current
        let visible = shown.flatMap { $0.actorID == enemy.id ? $0 : nil } ?? current
        let continuesRoutine = earlier.kind == current.kind && earlier.progress <= current.progress
        let blend = Double(fraction)
        let heading = continuesRoutine
            ? liveBossHeading(enemy, from: prior, start: earlier.heading, target: current.heading, fraction: fraction)
            : visible.heading
        let progress = continuesRoutine ? earlier.progress + (current.progress - earlier.progress) * blend : visible.progress
        let spin = continuesRoutine ? earlier.spin + (current.spin - earlier.spin) * blend : visible.spin
        let isRecovering = visible.kind == .brake || visible.kind == .signatureRecovery
        let exposure = isRecovering ? (reduceMotion ? 1 : Self.bossDriveExposure(at: progress)) : 0
        let lifecycle = transition.map {
            LiveReaperMeshPresentation.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure, progress: $0.progress)
        }
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Reaper")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Reaper", interval) }
        #endif
        return liveReaper.render(id: enemy.id, sector: current.sector.rawValue, heading: heading,
                                 spin: reduceMotion ? 0 : spin, motion: visible.kind, progress: progress,
                                 exposure: exposure, time: time, leftScytheAway: visible.awayScythes.contains(.negativeX),
                                 rightScytheAway: visible.awayScythes.contains(.positiveX), at: position, depth: depth,
                                 radius: enemy.radius, alpha: alpha, reduceMotion: reduceMotion, transition: lifecycle, in: actors)
    }

    private func renderLiveHive(_ enemy: EnemyState, shown: HiveCarrierPose?,
                                transition: (kind: BossTransitionKind, progress: Double)?, at position: CGPoint, depth: CGFloat,
                                fraction: CGFloat, time: Double, alpha: CGFloat, reduceMotion: Bool) -> Bool {
        guard let to = latest.hiveCarrierPose else { return false }
        let from = previous.hiveCarrierPose ?? to
        let visible = shown ?? to
        let amount = Double(fraction)
        let rotor = Self.interpolatedHeading(from.rotation, to.rotation, fraction: fraction)
        let opening = from.opening + (to.opening - from.opening) * amount
        let fire = from.fire + (to.fire - from.fire) * amount
        let exposure = from.exposure + (to.exposure - from.exposure) * amount
        let lifecycle = transition.map {
            LiveHiveMeshPresentation.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure, progress: $0.progress)
        }
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Hive")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Hive", interval) }
        #endif
        return liveHive.render(id: enemy.id, sector: bossAssetSector, rotor: reduceMotion ? (visible.baysLocked ? visible.rotation : 0) : rotor,
                               hatch: reduceMotion ? (visible.opening >= 0.5 ? 1 : 0) : opening,
                               fire: reduceMotion ? (visible.fire > 0.5 ? 0.5 : 0) : fire,
                               exposure: reduceMotion ? (visible.exposure >= 0.5 ? 1 : 0) : exposure,
                               launching: visible.isLaunching, time: time, at: position, depth: depth, radius: enemy.radius,
                               alpha: alpha, reduceMotion: reduceMotion, transition: lifecycle, in: actors)
    }

    private func activeWardenBeam(for actorID: Int) -> OrbitWardenBeamState? {
        guard let beam = latest.orbitWardenBeam, let pulse = latest.orbitWardenPulse,
              beam.actorID == actorID, pulse.actorID == actorID, pulse.stage == .active,
              pulse.turretHeading == beam.heading, pulse.portGround == beam.origin else { return nil }
        return beam
    }

    private func renderLiveDockkeeper(_ enemy: EnemyState, shown: BossPoseState?,
                                      transition: (kind: BossTransitionKind, progress: Double)?,
                                      at position: CGPoint, depth: CGFloat, fraction: CGFloat, alpha: CGFloat,
                                      reduceMotion: Bool) -> Bool {
        let body = shown?.dockkeeperBody
        let from = previous.bossPose?.dockkeeperBody
        let to = latest.bossPose?.dockkeeperBody
        let continuesStage = previous.bossPose?.stage == latest.bossPose?.stage && from?.side == to?.side
        let amount = Double(fraction)
        let press = continuesStage ? (from?.pressure ?? 0) * (1 - amount) + (to?.pressure ?? 0) * amount : body?.pressure ?? 0
        let exposure = continuesStage ? (from?.exposure ?? 0) * (1 - amount) + (to?.exposure ?? 0) * amount : body?.exposure ?? 0
        let closed = body?.isClosed == true
        let renderedPress: Double = if reduceMotion {
            if closed { 1 } else if body?.side != nil { 0.15 } else { 0 }
        } else { press }
        // The source body faces down the arena. Its local +X hoist is on the arena's left.
        let hoist: LiveDockkeeperMeshPresentation.HoistSide? = switch body?.side {
        case .left: .localRight
        case .right: .localLeft
        case nil: nil
        }
        let lifecycle = transition.map {
            LiveDockkeeperMeshPresentation.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure, progress: $0.progress)
        }
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Dockkeeper")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Dockkeeper", interval) }
        #endif
        return liveDockkeeper.render(id: enemy.id, sector: bossAssetSector, heading: -.pi / 2,
                                     press: renderedPress, exposure: reduceMotion ? (exposure >= 0.5 ? 1 : 0) : exposure,
                                     hoistSide: hoist, closed: closed, at: position, depth: depth, radius: enemy.radius,
                                     alpha: alpha, transition: lifecycle, in: actors)
    }

    private func renderLiveSluice(_ enemy: EnemyState, from prior: EnemyState, shown: BossPoseState?,
                                  transition: (kind: BossTransitionKind, progress: Double)?,
                                  at position: CGPoint, depth: CGFloat, fraction: CGFloat, alpha: CGFloat,
                                  reduceMotion: Bool) -> Bool {
        let from = previous.bossPose?.sluice
        let to = latest.bossPose?.sluice
        let amount = Double(fraction)
        let heading = liveBossHeading(enemy, from: prior, start: from?.heading ?? prior.heading,
                                      target: to?.heading ?? enemy.heading, fraction: fraction)
        let flowHeading = shown?.stage == .active && shown?.sluice?.flowPulse != nil ? shown?.sluice?.heading : nil
        let pressure = (from?.pressure ?? 0) * (1 - amount) + (to?.pressure ?? 0) * amount
        let exposure = (from?.exposure ?? 0) * (1 - amount) + (to?.exposure ?? 0) * amount
        let lifecycle = transition.map {
            LiveSluiceMeshPresentation.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure, progress: $0.progress)
        }
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Sluice")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Sluice", interval) }
        #endif
        return liveSluice.render(id: enemy.id, sector: bossAssetSector, heading: flowHeading ?? heading,
                                 press: reduceMotion ? (pressure >= 0.5 ? 1 : 0) : pressure,
                                 exposure: reduceMotion ? (exposure >= 0.5 ? 1 : 0) : exposure,
                                 at: position, depth: depth, radius: enemy.radius, alpha: alpha, transition: lifecycle, in: actors)
    }

    private func renderLiveWarden(_ enemy: EnemyState, from prior: EnemyState, firing beam: OrbitWardenBeamState?,
                                  transition: (kind: BossTransitionKind, progress: Double)?,
                                  at position: CGPoint, depth: CGFloat, fraction: CGFloat, alpha: CGFloat,
                                  reduceMotion: Bool) -> Bool {
        func sample(_ snapshot: BattleSnapshot, actor: EnemyState)
            -> (chassis: Double, turret: Double, charge: Double, opening: Double) {
            if let pulse = snapshot.orbitWardenPulse, pulse.actorID == actor.id {
                let charge = reduceMotion && pulse.stage == .wind ? 2.0 / 3.0 : pulse.lensCharge
                return (pulse.chassisHeading, pulse.turretHeading, charge, pulse.opening)
            }
            guard let pose = snapshot.bossPose, pose.boss == .warden else { return (actor.heading, actor.heading, 0, 0) }
            let charge: Double = switch pose.stage {
            case .wind: reduceMotion ? 2.0 / 3.0 : pose.progress
            case .active: 1
            case .recover: 0
            }
            return (actor.heading, pose.wardenAim ?? actor.heading, charge, pose.wardenOpening)
        }

        let from = sample(previous, actor: prior)
        let to = sample(latest, actor: enemy)
        let amount = Double(fraction)
        let chassis = liveBossHeading(enemy, from: prior, start: from.chassis, target: to.chassis, fraction: fraction)
        let turret = beam?.heading ?? liveBossHeading(enemy, from: prior, start: from.turret, target: to.turret, fraction: fraction)
        let charge = beam != nil ? 1 : from.charge + (to.charge - from.charge) * amount
        let opening = reduceMotion ? (to.opening >= 0.5 ? 1 : 0) : from.opening + (to.opening - from.opening) * amount
        let lifecycle = transition.map {
            LiveWardenMeshPresentation.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure, progress: $0.progress)
        }
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Warden")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Warden", interval) }
        #endif
        return liveWarden.render(id: enemy.id, sector: bossAssetSector, chassisHeading: chassis, turretHeading: turret,
                                 charge: charge, opening: opening, at: position, depth: depth, radius: enemy.radius,
                                 alpha: alpha, transition: lifecycle, in: actors)
    }

    private func bossTransitionFrame(for actorID: Int, current: BossTransitionState?, fraction: CGFloat,
                                     showsLatest: Bool) -> (kind: BossTransitionKind, progress: Double)? {
        let earlier = previous.hud.bossTransition.flatMap { $0.actorID == actorID ? $0 : nil }
        let blend = Double(fraction)
        if let current, let earlier, earlier.kind == current.kind {
            return (current.kind, earlier.progress + (current.progress - earlier.progress) * blend)
        }
        if showsLatest { return current.map { ($0.kind, $0.progress) } }
        if let earlier {
            let end = current == nil ? 1 : earlier.progress
            return (earlier.kind, earlier.progress + (end - earlier.progress) * blend)
        }
        // Draw the arrival at its empty start if the actor first enters between display ticks.
        return current?.kind == .arrival ? (.arrival, 0) : nil
    }

    private func renderLiveHammer(_ enemy: EnemyState, from prior: EnemyState, pose: BossPoseState?,
                                  shown: BattleSnapshot, transition: (kind: BossTransitionKind, progress: Double)?,
                                  at position: CGPoint, depth: CGFloat, fraction: CGFloat,
                                  time: Double, alpha: CGFloat, reduceMotion: Bool) -> Bool {
        let motion: LiveHammerMeshPresentation.Motion
        let progress: Double
        if let transition {
            motion = transition.kind == .arrival ? .arrival : .reconfigure
            progress = transition.progress
        } else {
            (motion, progress) = hammerCombatMotion(pose: pose, shown: shown.bossPose, fraction: fraction, reduceMotion: reduceMotion)
        }

        let heading = liveBossHeading(enemy, from: prior, start: prior.heading, target: enemy.heading, fraction: fraction)
        let moving = hypot(enemy.position.x - prior.position.x, enemy.position.y - prior.position.y) > 0.001
            && !enemy.activeStatuses.contains(.frozen) && latest.hud.fieldFreezeRemaining <= 0
        let cycle = time * (motion == .charge ? 9 : 4.2) / (2 * .pi)
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Hammer")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Hammer", interval) }
        #endif
        return liveHammer.render(sector: bossAssetSector, motion: motion, progress: progress, cycle: cycle,
                                 heading: heading, radius: enemy.radius, at: position, depth: depth, alpha: alpha,
                                 moving: moving, reduceMotion: reduceMotion, seed: enemy.id, in: actors)
    }

    private func liveBossHeading(_ enemy: EnemyState, from prior: EnemyState, start: Double, target: Double,
                                 fraction: CGFloat) -> Double {
        // The simulation locks steering during assembly. Aim the pieces at the player
        // so the last pose of the arrival matches the first steering update.
        func facing(_ snapshot: BattleSnapshot, actor: EnemyState, fallback: Double) -> Double {
            guard let arrival = snapshot.hud.bossTransition, arrival.actorID == actor.id, arrival.kind == .arrival else {
                return fallback
            }
            let x = snapshot.playerPosition.x - actor.position.x, y = snapshot.playerPosition.y - actor.position.y
            return x == 0 && y == 0 ? fallback : atan2(y, x)
        }
        return Self.interpolatedHeading(facing(previous, actor: prior, fallback: start),
                                        facing(latest, actor: enemy, fallback: target), fraction: fraction)
    }

    private func renderLiveSerpent(_ enemy: EnemyState, from prior: EnemyState, pose: BossPoseState?,
                                   shown: BossPoseState?, transition: (kind: BossTransitionKind, progress: Double)?,
                                   at position: CGPoint, depth: CGFloat, fraction: CGFloat,
                                   time: Double, alpha: CGFloat, reduceMotion: Bool) -> Bool {
        let heading = liveBossHeading(enemy, from: prior, start: prior.heading, target: enemy.heading, fraction: fraction)
        let earlier = previous.bossPose.flatMap { $0.boss == .serpent ? $0 : nil }
        let shown = shown.flatMap { $0.boss == .serpent ? $0 : nil }
        let progress: Double
        if let earlier, let pose, earlier.stage == pose.stage, earlier.serpentUsesLunge == pose.serpentUsesLunge,
           pose.progress >= earlier.progress {
            progress = earlier.progress + (pose.progress - earlier.progress) * Double(fraction)
        } else {
            progress = shown?.progress ?? 0
        }
        let frozen = latest.hud.fieldFreezeRemaining > 0 || enemy.activeStatuses.contains(.frozen)
        let idle = reduceMotion || frozen ? 0.15 : 0.15 + 0.1 * sin(time * 5)
        let mouth = Self.serpentMouth(for: shown, progress: progress, idle: idle, reduceMotion: reduceMotion)
        let lifecycle = transition.map {
            LiveSerpentMeshPresentation.Transition(kind: $0.kind == .arrival ? .arrival : .reconfigure,
                                                   progress: $0.progress)
        }
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Serpent head")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Serpent head", interval) }
        #endif
        return liveSerpent.renderHead(id: enemy.id, sector: bossAssetSector, heading: heading, jaw: mouth.jaw,
                                     exposure: mouth.exposure, time: time, at: position, depth: depth,
                                     radius: enemy.radius, alpha: alpha, reduceMotion: reduceMotion, frozen: frozen,
                                     transition: lifecycle, in: actors)
    }

    private static func serpentMouth(for pose: BossPoseState?, progress: Double, idle: Double,
                                     reduceMotion: Bool) -> (jaw: Double, exposure: Double) {
        guard let pose else { return (idle, 0) }
        let advance = min(1, max(0, progress))
        switch pose.stage {
        case .wind:
            let opening = pose.serpentUsesLunge ? 1 - pow(1 - min(1, advance / 0.22), 3) : advance
            let target = pose.serpentUsesLunge ? 1.0 : 1.02
            return (reduceMotion ? target : idle + (target - idle) * opening, 0)
        case .active:
            return (pose.serpentUsesLunge ? 1 : 1.02, 0)
        case .recover:
            if reduceMotion { return (pose.serpentUsesLunge ? 1.22 : 1.10, 1) }
            let exposure = bossDriveExposure(at: advance)
            if pose.serpentUsesLunge {
                let close = min(1, max(0, (advance - 0.72) / 0.28))
                let seal = close < 0.5 ? 4 * pow(close, 3) : 1 - pow(2 - 2 * close, 3) / 2
                return (1 + (idle - 1) * seal + 0.22 * exposure, exposure)
            }
            let shown = idle + (1.10 - idle) * exposure
            let settle = min(1, advance / 0.19)
            return (1.02 + (shown - 1.02) * settle, exposure)
        }
    }

    private func hammerCombatMotion(pose: BossPoseState?, shown: BossPoseState?, fraction: CGFloat,
                                    reduceMotion: Bool) -> (LiveHammerMeshPresentation.Motion, Double) {
        let shownPose = shown.flatMap { $0.boss == .hammer ? $0 : nil }
        let earlierPose = previous.bossPose.flatMap { $0.boss == .hammer ? $0 : nil }
        let progress: Double
        if reduceMotion {
            progress = switch shownPose?.stage {
            case .wind: shownPose?.variant == .fissures ? 0.62 : 0.90
            case .active, nil: 0
            case .recover: 0.42
            }
        } else if let earlierPose, let pose, pose.stage == earlierPose.stage, pose.variant == earlierPose.variant,
                  pose.progress >= earlierPose.progress {
            progress = earlierPose.progress + (pose.progress - earlierPose.progress) * Double(fraction)
        } else {
            // On the attack boundary, show the same snapshot as the ground warning.
            progress = shownPose?.progress ?? 0
        }

        return switch (shownPose?.variant, shownPose?.stage) {
        case (.fissures, .wind): (.slam, progress)
        case (.fissures, .active): (.slam, 1)
        case (.fissures, .recover): (.slamRecover, progress)
        case (.bays, .wind): (.summon, progress)
        case (.bays, .active): (.summon, 1)
        case (_, .wind): (.wind, progress)
        case (_, .active): (.charge, progress)
        case (_, .recover): (.recover, progress)
        case (_, nil): (.walk, 0)
        }
    }

    private func nearbyEnemyModels(from prior: [Int: EnemyState], fraction: CGFloat, heroAt: CGPoint,
                                   viewport: CGRect) -> [Int: String] {
        // Distance selects joint cadence only. A packed arena never swaps live
        // rigs for flat sprites, including enemies touching a screen edge.
        let nearby = latest.enemies.compactMap { enemy -> (id: Int, model: String, distance: CGFloat)? in
            guard enemy.boss == nil, enemy.workshopBoss == nil, enemy.serpentBody == nil,
                  let kind = enemy.kind, let name = Self.liveEnemyName(for: kind) else { return nil }
            let position = Self.interpolate(prior[enemy.id]?.position ?? enemy.position, enemy.position, fraction: fraction)
            // The same culling as renderEnemies. A wing or raised weapon often
            // enters the frame several ticks before the centre of its hull.
            guard Self.enemyBounds(enemy, at: position, lift: 0, transition: nil, variant: nil,
                                   anchorY: 0.27).intersects(viewport) else { return nil }
            let x = position.x - heroAt.x, y = position.y - heroAt.y
            let distance = (x * x + y * y) * (liveEnemies.isActive(id: enemy.id) ? 0.82 : 1)
            if let drive = enemy.vanguard {
                // A telegraphed attack always gets the foreground joint cadence.
                return (enemy.id, "vanguard-" + drive.kind.rawValue, -1)
            }
            let pose: String
            if let raid = enemy.airRaidPose {
                pose = "-" + raid.rawValue
            } else {
                pose = switch enemy.chargerPose {
                case .windup: "-wind"
                case .dash: "-dash"
                default: ""
                }
            }
            let hull = "\(enemyAssetSector)-\(name)\(pose)"
            if let elite = enemy.elite {
                let kit = elite.affix?.rawValue ?? "captain"
                return (enemy.id, hull + "+" + kit, -0.5)
            }
            return (enemy.id, hull, distance)
        }
        let nearest = nearby.sorted {
            $0.distance == $1.distance ? $0.id < $1.id : $0.distance < $1.distance
        }
        let selected = Dictionary(uniqueKeysWithValues: nearest.map { ($0.id, $0.model) })
        let foreground = Set(nearest.prefix(LiveEnemyMeshPresentation.foregroundLimit).map { $0.id })
        liveEnemies.beginFrame(preferredIDs: Set(selected.keys), foreground: foreground)
        return selected
    }

    private static func liveEnemyName(for kind: EnemyKind) -> String? {
        switch kind {
        case .skitter: "bug"
        case .brute: "tank"
        case .swarm: "kami"
        case .drone, .wingdrone: "wingdrone"
        case .coreNode: nil
        default: kind.rawValue
        }
    }

    private func renderLiveEnemy(_ enemy: EnemyState, kind: EnemyKind, from prior: EnemyState, model: String,
                                 matching sprite: SKSpriteNode, fraction: CGFloat, time: Double,
                                 reduceMotion: Bool) -> Bool {
        let isFrozen = enemy.activeStatuses.contains(.frozen) || latest.hud.fieldFreezeRemaining > 0
        let heading = Self.interpolatedHeading(prior.heading, enemy.heading, fraction: fraction)
        let light = combatLighting.sample(at: enemy.position)
        let contact = LiveEnemyMeshPresentation.Contact(time: time, health: enemy.health, maximum: enemy.maxHealth,
            bearing: Vector2(x: latest.playerPosition.x-enemy.position.x, y: latest.playerPosition.y-enemy.position.y))
        if let drive = enemy.vanguard {
            let previous = prior.vanguard ?? drive
            let blend = Double(fraction)
            let cycle = previous.cycle + (drive.cycle - previous.cycle) * blend
            let t = previous.phase == drive.phase ? previous.progress + (drive.progress - previous.progress) * blend : drive.progress
            let opening: Double
            switch drive.phase {
            case .pursue: opening = 0
            case .aim: opening = drive.kind == .fork ? 0 : 0.18 * t * t
            case .strike: opening = drive.kind == .ram ? 0 : min(1, t * 5)
            case .vent:
                let spread = drive.kind == .ram ? min(1, t * 8) : 1
                let lock = min(1, 5 * (1 - t))
                opening = spread * lock * lock * (3 - 2 * lock)
            }
            let period = LiveEnemyMeshPresentation.cyclePeriod(for: model) ?? 1
            let rotating = drive.kind == .rotor
            let stride = drive.phase == .pursue || (drive.phase == .strike && drive.kind == .ram)
            let weight: Double = reduceMotion ? 0 : rotating || stride ? 1 : 0
            return liveEnemies.render(id: enemy.id, model: model, heading: heading, stridePhase: cycle / period,
                                      strideWeight: weight, at: sprite.position, depth: sprite.zPosition,
                                      radius: enemy.radius, alpha: sprite.alpha, opening: opening,
                                      integrity: CGFloat(enemy.health / max(1, enemy.maxHealth)), drive: drive,
                                      progress: t, quiet: reduceMotion, frozen: isFrozen,
                                      light: light, contact: contact, in: actors)
        }
        let travel = abs(enemy.position.x - prior.position.x) + abs(enemy.position.y - prior.position.y)
        let idlesInMotion = kind.isAirborne || kind == .swarm || kind == .medic || kind == .blinker || kind == .nest
        let striding = !reduceMotion && !isFrozen && enemy.chargerPose == nil && enemy.airRaidPose == nil
            && (idlesInMotion || travel > 8 * Self.tick)
        let phase: Double
        if !striding {
            phase = 0
        } else if kind == .skitter, mapID == .rust, let gait = skitterGaits[enemy.id] {
            phase = gait.stridePhase(fraction: fraction)
        } else {
            let period = LiveEnemyMeshPresentation.cyclePeriod(for: model) ?? 1
            phase = (time / period + Double(enemy.id % 13) / 13).truncatingRemainder(dividingBy: 1)
        }
        let scale: CGFloat = kind == .drone || kind == .wingdrone ? 1.20 : 1
        let integrity = enemy.health / max(1,enemy.maxHealth)
        let opening = enemy.elite?.deployment(at: time, integrity: integrity, quiet: reduceMotion) ?? 0
        return liveEnemies.render(id: enemy.id, model: model, heading: heading, stridePhase: phase,
                                  strideWeight: striding ? 1 : 0, at: sprite.position, depth: sprite.zPosition,
                                  radius: enemy.radius, scale: scale, alpha: sprite.alpha, opening: opening,
                                  quiet: reduceMotion, frozen: isFrozen, light: light, contact: contact, in: actors)
    }

    private func renderWorkshopBoss(_ pose: WorkshopBossPresentation, enemy: EnemyState, at position: CGPoint,
                                    time: Double, reduceMotion: Bool) {
        let model = workshopBosses[enemy.id] ?? WorkshopBossModel(role: pose.role, groundScale: Self.groundScale)
        if workshopBosses[enemy.id] == nil {
            workshopBosses[enemy.id] = model
            actors.addChild(model)
        }
        model.position = position
        model.zPosition = depth(at: position)
        model.alpha = enemy.isPhased ? 0.28 : 1
        model.apply(heading: enemy.heading, pose: pose, vulnerable: enemy.isVulnerable, reduceMotion: reduceMotion,
                    pilot: heroShadow.position,
                    stroke: BattleWarningNode.strokeScale(for:battleCamera.xScale), time: time,
                    health: enemy.health, maximum: enemy.maxHealth, light: combatLighting.sample(at:enemy.position),
                    bearing: Vector2(x: latest.playerPosition.x-enemy.position.x, y: latest.playerPosition.y-enemy.position.y),
                    depth: depth(at:))

        let shadow = shadows[enemy.id] ?? SKShapeNode(ellipseOf: CGSize(width: enemy.radius * 2.45,
                                                                       height: enemy.radius * 0.86))
        if shadows[enemy.id] == nil {
            shadows[enemy.id] = shadow
            shadow.fillColor = UIColor.black.withAlphaComponent(0.54)
            shadow.zPosition = 0.1
            actors.addChild(shadow)
        }
        shadow.position = position
        shadow.lineWidth = enemy.isVulnerable ? 1.4 * battleCamera.xScale : 0
        shadow.strokeColor = UIColor.iskra(0xDBF5FF).withAlphaComponent(0.78)
    }

    private func regionalEnemyTextureName(_ kind: EnemyKind) -> String? {
        // Legacy drone and raid escort are the same source model and share the regional family.
        let family = kind == .drone ? EnemyKind.wingdrone : kind
        let name = "enemy-\(bossAssetSector)-\(family.rawValue)"
        return texture(named: name) == nil ? nil : name
    }

    private static func skyguardBodyHeight(for kind: EnemyKind, raidPose: EnemyAirRaidPose?) -> CGFloat {
        // The airborne textures leave transparent space beneath the hull for their ground origin.
        switch (kind, raidPose) {
        case (.drone, .windup), (.wingdrone, .windup): 0.805
        case (.drone, .strike), (.wingdrone, .strike): 0.69
        case (.drone, _), (.wingdrone, _): 0.73
        case (.saucer, .strike): 0.54
        case (.saucer, _): 0.575
        default: 0.5
        }
    }

    private func showSkyguardTargetLock(at hull: CGPoint, radius: CGFloat, opacity: Double) {
        if skyguardTargetLockRadius != radius {
            let path = CGMutablePath()
            for x in [-radius, radius] {
                for y in [-radius, radius] {
                    path.move(to: CGPoint(x: x * 0.60, y: y * 0.58))
                    path.addLine(to: CGPoint(x: x, y: y * 0.58))
                    path.addLine(to: CGPoint(x: x, y: y * 0.30))
                }
            }
            skyguardTargetLockNode.path = path
            skyguardTargetLockRadius = radius
        }
        skyguardTargetLockNode.position = hull
        skyguardTargetLockNode.alpha = CGFloat(opacity)
    }

    private static func enemyHullCenter(of sprite: SKSpriteNode, bodyHeight: CGFloat) -> CGPoint {
        CGPoint(x: sprite.position.x, y: sprite.position.y + sprite.size.height * sprite.yScale * (bodyHeight - sprite.anchorPoint.y))
    }

    private func enemyLift(_ enemy: EnemyState, pose: BossPoseState?, fraction: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        guard let boss = enemy.boss else { return 0 }
        let earlier = previous.bossPose.flatMap { $0.boss == boss ? $0.lift : nil } ?? 0
        return CGFloat(earlier + ((pose?.lift ?? 0) - earlier) * Double(fraction))
    }

    private func hiveRotorFrame(pose: BossPoseState?, fraction: CGFloat, reduceMotion: Bool) -> (name: String, bytes: Int)? {
        let isBrood = bossAssetSector == MapID.hive.rawValue
        guard let rotation = isBrood ? latest.hiveBroodRotation : latest.orbitHiveRotation else { return nil }
        let state: String
        if let pose {
            let frame = Int((max(0, min(pose.progress, 1)) * 3).rounded())
            switch pose.variant {
            case .hiveHatches:
                state = switch pose.stage {
                case .wind: reduceMotion ? "closed" : "wind-\(frame)"
                case .active: "open"
                case .recover: reduceMotion ? "closed" : "seal-\(frame)"
                }
            case .hiveSpiral, .hiveVolley:
                state = pose.stage == .active ? "fire" : "closed"
            default:
                return nil
            }
        } else {
            state = "closed"
        }
        let priorRotation = isBrood ? previous.hiveBroodRotation : previous.orbitHiveRotation
        let angle = reduceMotion && pose?.variant != .hiveHatches ? 0
            : Self.interpolatedHeading(priorRotation ?? rotation, rotation, fraction: fraction)
        let sector = isBrood ? MapID.hive : .orbit
        let name = "boss-\(sector.rawValue)-hive-rotor-\(OrbitHiveArt.rotorFrame(angle))-\(state)"
        let frames = isBrood ? hiveBroodRotorFrames : orbitHiveRotorFrames
        guard let size = frames[name], size.count == 2, size[0] > 0, size[1] > 0 else { return nil }
        return (name, Int(size[0] * size[1] * 4))
    }

    private func arachnaLeapFrame(pose: BossPoseState?, enemy: EnemyState, lift: CGFloat,
                                  reduceMotion: Bool) -> (name: String, bytes: Int)? {
        guard let pose else { return nil }
        let sector: MapID
        let frames: [String: [Double]]
        switch pose.variant {
        case .matriarchLeap:
            sector = .orbit
            frames = orbitMatriarchLeapFrames
        case .colonySpiderLeap:
            sector = .hive
            frames = hiveColonySpiderLeapFrames
        default:
            return nil
        }
        let direction = Self.facingIndex(enemy.heading)
        let action: String
        switch pose.stage {
        case .wind:
            action = "brace"
        case .recover:
            // Contact starts the recovery clock. Keep the planted feet for its first tenth of a second.
            guard pose.progress < 0.08 else { return nil }
            action = "land"
        case .active:
            let modelHeight = (reduceMotion ? pose.lift : Double(lift)) / (1.3 * (enemy.radius / 40) * cos(0.42))
            switch modelHeight {
            case ...4: action = "land"
            case _ where reduceMotion: action = "flight-2"
            case ..<20: action = "flight-0"
            case ..<50: action = "flight-1"
            case ..<80: action = "flight-2"
            default: action = "flight-3"
            }
        }
        let name = "boss-\(sector.rawValue)-arachna-leap-\(direction)-\(action)"
        guard let size = frames[name], size.count == 2, size[0] > 0, size[1] > 0 else { return nil }
        return (name, Int(size[0] * size[1] * 4))
    }

    private func orbitDockkeeperGateFrame(pose: BossPoseState?, shutters: DockkeeperShutterPresentation?,
                                         reduceMotion: Bool) -> (name: String, bytes: Int)? {
        guard bossAssetSector == MapID.orbit.rawValue else { return nil }
        var state = "idle"
        if let pose, pose.variant == .dockkeeperShutters || pose.variant == .dockkeeperSignature {
            if pose.stage == .recover {
                let exposure = pose.dockkeeperBody?.exposure ?? 0
                let frame = reduceMotion ? 3 : Int((exposure * 3).rounded())
                if frame > 0 { state = "recover-\(frame)" }
            } else if let side = pose.dockkeeperShutterSide?.rawValue {
                if pose.variant == .dockkeeperSignature {
                    let frame = reduceMotion ? 2 : Int((min(1, max(0, pose.progress)) * 3).rounded())
                    if pose.stage == .active {
                        state = "\(side)-closed-0"
                    } else {
                        state = frame == 0 ? "\(side)-warning-0" : "\(side)-signature-warning-\(frame)"
                    }
                } else if let gate = shutters {
                    let closed = pose.stage == .active
                    let frame = reduceMotion ? (closed ? 0 : 2) : Int((gate.poseProgress * 3).rounded())
                    state = "\(side)-\(closed ? "closed" : "warning")-\(frame)"
                }
            }
        }
        let name = "boss-orbit-dockkeeper-gate-\(state)"
        guard let size = orbitDockkeeperGateFrames[name], size.count == 2, size[0] > 0, size[1] > 0 else { return nil }
        return (name, Int(size[0] * size[1] * 4))
    }

    private static func bossDriveExposure(at progress: Double) -> Double {
        let opening = min(1, max(0, progress / 0.19))
        let closing = min(1, max(0, (progress - 0.78) / 0.22))
        let release = closing < 0.5 ? 4 * pow(closing, 3) : 1 - pow(-2 * closing + 2, 3) / 2
        return (1 - pow(1 - opening, 3)) * (1 - release)
    }

    private static func bossActionFrame(_ pose: BossPoseState, reduceMotion: Bool) -> Int {
        // The first fissure deals damage on entry to the active stage. The wrist stays down as the crack travels.
        if pose.variant == .fissures, pose.stage == .active { return 3 }
        guard reduceMotion else { return Int((max(0, min(pose.progress, 1)) * 3).rounded()) }
        switch pose.stage {
        case .wind: return 3
        case .active: return 0
        case .recover: return 1
        }
    }

    private static func arachnaAtlasCrouch(for pose: BossPoseState?, reduceMotion: Bool) -> Double {
        guard let pose else { return 0 }
        let frame = bossActionFrame(pose, reduceMotion: reduceMotion)
        if pose.stage == .recover { return 6 * bossDriveExposure(at: [0.08, 0.42, 0.83, 0.94][frame]) }
        let sample = [0.08, 0.32, 0.62, 0.90][frame]
        return pose.stage == .wind ? 5 * (1 - pow(1 - sample, 3)) : 5 * (1 - 0.44 * sample)
    }

    private func reaperRoutineFrame(actorID: Int, shown: ReaperPoseState?, fraction: CGFloat, reduceMotion: Bool)
        -> (name: String, bytes: Int, column: Int, columns: Int, anchorY: CGFloat)? {
        guard let pose = shown, pose.actorID == actorID, pose.sector == .hive || pose.sector == .orbit else { return nil }
        let isHive = pose.sector == .hive
        let shownHeading = pose.heading + (reduceMotion ? 0 : pose.spin)
        let heading: Double
        if let prior = previous.reaperPose, let current = latest.reaperPose,
           prior.actorID == actorID, current.actorID == actorID, prior.kind == current.kind {
            heading = Self.interpolatedHeading(prior.heading + (reduceMotion ? 0 : prior.spin),
                                               current.heading + (reduceMotion ? 0 : current.spin), fraction: fraction)
        } else {
            heading = shownHeading
        }
        let headings = pose.kind == .whirl ? 16 : 8
        let step = 2 * Double.pi / Double(headings)
        let facing = Int((heading / step).rounded())
        let direction = (facing % headings + headings) % headings
        let frame = reduceMotion ? 2 : Int((min(1, max(0, pose.progress)) * 3).rounded())
        let action: (name: String, frame: Int?)
        switch pose.kind {
        case .walk: action = ("idle", nil)
        case .throwScythes: action = ("throw", frame)
        case .wind: action = ("wind", frame)
        case .dash: action = ("dash", nil)
        case .whirl: action = ("whirl", nil)
        case .brake:
            // Stow the scythes in the first part of the opening and keep the drive exposed until it closes.
            switch reduceMotion ? 0.5 : pose.progress {
            case ..<0.08: action = ("brake", 0)
            case ..<0.27: action = ("brake", 1)
            case ..<0.83: action = ("brake", 2)
            case ..<0.94: action = ("brake", 3)
            default: action = ("idle", nil)
            }
        case .signatureRecovery:
            let phase = reduceMotion ? 3 : Int((Self.bossDriveExposure(at: pose.progress) * 3).rounded())
            action = phase == 0 ? ("idle", nil) : ("signature-recover", phase)
        @unknown default: action = ("idle", nil)
        }
        if isHive {
            let name = "boss-hive-reaper-routine-\(direction)-\(action.name)"
            guard let size = hiveCoreBladeRoutineFrames[name], size.count == 4,
                  size[0] > 0, size[1] > 0, (0...1).contains(size[3]) else { return nil }
            let columns = Int(size[2])
            let sample = (action.frame ?? 0) - (action.name == "signature-recover" ? 1 : 0)
            let column = sample * 2 + (pose.scythesAway ? 1 : 0)
            guard column >= 0, column < columns else { return nil }
            return (name, Int(size[0] * size[1] * Double(columns) * 4), column, columns, CGFloat(size[3]))
        }
        let arms = pose.scythesAway ? "detached" : "held"
        let stance = action.frame.map { "\(action.name)-\($0)" } ?? action.name
        let name = "boss-orbit-reaper-routine-\(direction)-\(stance)-\(arms)"
        guard let size = orbitReaperRoutineFrames[name], size.count == 2, size[0] > 0, size[1] > 0 else { return nil }
        return (name, Int(size[0] * size[1] * 4), 0, 1, 0.27)
    }

    private func orbitWardenFrame(actorID: Int, reduceMotion: Bool)
        -> (name: String, bytes: Int, column: Int, port: CGPoint, heading: Double)? {
        guard let pose = latest.orbitWardenPulse, pose.actorID == actorID else { return nil }
        let bodyStep = Double.pi / 4
        let facing = Int((pose.chassisHeading / bodyStep).rounded())
        let body = (facing % 8 + 8) % 8
        let delta = pose.turretHeading - Double(body) * bodyStep
        let relative = atan2(sin(delta), cos(delta))
        func distance(from angle: Double) -> Double {
            let separation = abs(relative - angle)
            return min(separation, 2 * .pi - separation)
        }
        let turns = Self.wardenTurnAngles
        guard let turn = turns.indices.min(by: { distance(from: turns[$0]) < distance(from: turns[$1]) }) else { return nil }
        let name = "boss-orbit-warden-routine-\(body)-\(turn)"
        guard let data = orbitWardenRoutineFrames[name], data.count == 4, data[0] > 0, data[1] > 0 else { return nil }
        let opening = pose.stage == .recover
        let amplitude = min(1, max(0, opening ? pose.opening : pose.lensCharge))
        let frame = reduceMotion ? (pose.stage == .wind ? 2 : 3) : Int((amplitude * 3).rounded())
        let column = opening && frame > 0 ? frame + 3 : frame
        return (name, Int(data[0] * data[1] * Double(Self.wardenPoseColumns) * 4), column,
                CGPoint(x: data[2], y: data[3]), Double(body) * bodyStep + turns[turn])
    }

    private func tunnelEaterJawFrame(pose: BossPoseState?, heading: Double, reduceMotion: Bool) -> (name: String, bytes: Int, column: Int)? {
        guard let pose, pose.variant == .tunnelEaterLunge else { return nil }
        let name = "boss-hive-serpent-jaw-\(Self.facingIndex(heading))"
        guard let data = hiveSerpentJawFrames[name], data.count == 4, data[0] > 0, data[1] > 0 else { return nil }
        let column: Int
        if pose.stage != .recover {
            column = 1
        } else {
            switch reduceMotion ? 0.5 : pose.progress {
            case ..<0.04: column = 1
            case ..<0.135: column = 2
            case ..<0.78: column = 3
            case ..<0.83: column = 4
            case ..<0.94: column = 5
            default: column = 0
            }
        }
        return (name, Int(data[0] * data[1] * Double(Self.tunnelEaterJawColumns) * 4), column)
    }

    private static func enemyBounds(_ enemy: EnemyState, at position: CGPoint, lift: CGFloat,
                                    transition: BossTransitionKind?, variant: BossPoseVariant?, anchorY: CGFloat) -> CGRect {
        let radius = CGFloat(enemy.radius)
        let margin = radius * 3
        var halfWidth = margin
        var above = margin
        var below = margin
        // A boss sprite is anchored at the feet; its high edge and ground shadow can be visible independently.
        if let boss = enemy.boss {
            let transitionScale: CGFloat = switch transition {
            case .arrival: 2.5
            case .reconfigure: 1.4
            case nil: variant == .fissures ? 4.0 / 3.0 : 1
            }
            let diameter = radius * (boss == .reaper ? 6.25 : 5) * transitionScale
            halfWidth = max(margin, diameter / 2)
            above = max(margin, diameter * (1 - anchorY) + lift)
            below = max(margin, diameter * anchorY - lift)
        } else if enemy.serpentBody != nil {
            halfWidth = max(margin, 40)
            above = max(margin, 40 + lift)
            below = max(margin, 40 - lift)
        } else if let variant = enemy.variant, variant.kind != .shield {
            above = max(margin, radius * 2.45 + 8)
        }
        return CGRect(x: position.x - halfWidth, y: position.y - below, width: 2 * halfWidth, height: above + below)
    }

    private func renderFrozenMarker(id: Int, at position: CGPoint, radius: CGFloat) {
        let marker: SKShapeNode
        if let existing = frozenMarkers[id] {
            marker = existing
        } else {
            let path = CGMutablePath()
            for side: CGFloat in [-1, 1] {
                // Break the footprint up into crystals. The long facet
                // points up the outside edge, leaving the face and feet clear.
                path.move(to: CGPoint(x: side * 3, y: -7))
                for (x,y): (CGFloat,CGFloat) in [(12,-6), (17,-2), (20,6), (16,3), (14,10), (11,-4)] {
                    path.addLine(to: CGPoint(x: side*x, y:y))
                }
                path.closeSubpath()
                path.move(to: CGPoint(x: side * 12, y: -6))
                path.addLine(to: CGPoint(x: side * 16, y: 3))
            }
            marker = SKShapeNode(path: path)
            marker.name = "frost-cleats"
            marker.strokeColor = UIColor.iskra(0xBFF9FF)
            marker.lineJoin = .round
            marker.fillColor = UIColor.iskra(0x51D7FF).withAlphaComponent(0.44)
            marker.zPosition = 1.2
            actors.addChild(marker)
            frozenMarkers[id] = marker
        }
        marker.position = position
        let size = max(0.63,radius/14)
        marker.setScale(size)
        marker.lineWidth = max(0.4,0.84/size)
    }

    private func renderVariantMark(_ variant: EnemyVariantState, id: Int, at position: CGPoint, radius: Double,
                                   reduceMotion: Bool) {
        let isShield = variant.kind == .shield
        let mark = variantMarks[id] ?? SKShapeNode(path: Self.variantMark(variant.kind, radius: radius))
        if variantMarks[id] == nil {
            mark.lineJoin = .round
            mark.lineCap = .round
            variantMarks[id] = mark
            actors.addChild(mark)
        }
        mark.position = CGPoint(x: position.x, y: position.y + radius * (isShield ? 0.85 : 2.45))
        mark.zPosition = depth(at: position) + 0.45
        let accent = UIColor.iskra(variant.kind.accentHex)
        if isShield {
            let flash = variant.isShieldFlashing && !reduceMotion
            mark.zRotation = reduceMotion ? 0 : latest.hud.elapsed * 0.8 + Double(id)
            mark.lineWidth = flash ? 2 : 1.2
            mark.strokeColor = (flash ? UIColor.white : accent).withAlphaComponent(0.35 + 0.4 * variant.shieldFraction + (flash ? 0.25 : 0))
            mark.fillColor = accent.withAlphaComponent(flash ? 0.15 : 0.05)
        } else {
            mark.lineWidth = 1.35
            mark.strokeColor = accent
            mark.fillColor = UIColor.iskra(0x101524).withAlphaComponent(0.92)
        }
    }

    private static func variantMark(_ variant: EnemyVariant, radius: Double) -> CGPath {
        let shape = CGMutablePath()
        switch variant {
        case .ice:
            shape.addLines(between: [CGPoint(x: 0, y: 6), CGPoint(x: 4, y: 0), CGPoint(x: 0, y: -6), CGPoint(x: -4, y: 0)])
            shape.closeSubpath()
            shape.move(to: CGPoint(x: -2.7, y: 0))
            shape.addLine(to: CGPoint(x: 2.7, y: 0))
        case .acid:
            shape.move(to: CGPoint(x: 0, y: 5.5))
            shape.addQuadCurve(to: CGPoint(x: 4.2, y: -1), control: CGPoint(x: 4.2, y: 1.5))
            shape.addQuadCurve(to: CGPoint(x: 0, y: -4.7), control: CGPoint(x: 4.2, y: -4.7))
            shape.addQuadCurve(to: CGPoint(x: -4.2, y: -1), control: CGPoint(x: -4.2, y: -4.7))
            shape.addQuadCurve(to: CGPoint(x: 0, y: 5.5), control: CGPoint(x: -4.2, y: 1.5))
            shape.closeSubpath()
        case .shield:
            let span = radius * 1.5 + 3
            shape.addLines(between: (0..<6).map { side in
                let angle = Double(side) * .pi / 3
                return CGPoint(x: cos(angle) * span, y: sin(angle) * span * 0.92)
            })
            shape.closeSubpath()
        case .blink:
            shape.addLines(between: [CGPoint(x: -4, y: 5), CGPoint(x: 1, y: 0), CGPoint(x: -4, y: -5)])
            shape.addLines(between: [CGPoint(x: 0, y: 5), CGPoint(x: 5, y: 0), CGPoint(x: 0, y: -5)])
        case .volatile:
            shape.addEllipse(in: CGRect(x: -4.5, y: -5, width: 9, height: 9))
            shape.addLines(between: [CGPoint(x: 0, y: 4), CGPoint(x: 1, y: 6), CGPoint(x: 4, y: 6)])
        }
        return shape
    }

    private func renderSerpentJoint(_ joint: SerpentBodyState, enemy: EnemyState, from earlier: EnemyState,
                                    at position: CGPoint, fraction: CGFloat, assembly: CGFloat, lift: CGFloat,
                                    time: Double, reduceMotion: Bool) {
        let node: SKSpriteNode
        if let existing = characters[enemy.id] {
            node = existing
        } else {
            node = SKSpriteNode()
            node.size = CGSize(width: 80, height: 80)
            node.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            node.color = UIColor.white
            actors.addChild(node)
            characters[enemy.id] = node
            let diameter = enemy.radius * 2.3
            let shadow = SKShapeNode(ellipseOf: CGSize(width: diameter, height: diameter * 0.47))
            shadow.fillColor = UIColor.black.withAlphaComponent(0.54)
            shadow.lineWidth = 0
            shadow.zPosition = 0.1
            actors.addChild(shadow)
            shadows[enemy.id] = shadow
        }
        let before = earlier.serpentBody ?? joint
        let blend = Double(fraction)
        node.position = CGPoint(x: position.x, y: position.y + lift)
        node.zPosition = depth(at: position) - CGFloat(joint.joint + 1) * 0.001
        node.alpha = assembly
        let flash = before.hitFlash + (joint.hitFlash - before.hitFlash) * blend
        node.colorBlendFactor = CGFloat(flash * 0.4)
        shadows[enemy.id]?.position = CGPoint(x: position.x, y: position.y - 7)
        shadows[enemy.id]?.alpha = assembly
        let heading = Self.interpolatedHeading(earlier.heading, enemy.heading, fraction: fraction)
        let frozen = latest.hud.fieldFreezeRemaining > 0 || enemy.activeStatuses.contains(.frozen)
        node.isHidden = liveSerpent.renderLink(id: enemy.id, sector: bossAssetSector, index: joint.joint,
                                               heading: heading, time: time, hitFlash: flash, at: node.position,
                                               depth: node.zPosition, radius: enemy.radius, alpha: assembly,
                                               reduceMotion: reduceMotion, frozen: frozen, in: actors)
        if !node.isHidden {
            let visual = serpentJointTexture(joint, heading: enemy.heading, time: time, reduceMotion: reduceMotion)
            if node.texture !== visual { node.texture = visual }
        }
    }

    private func serpentLinkAssembly(_ joint: SerpentBodyState, from earlier: SerpentBodyState,
                                     fraction: CGFloat) -> CGFloat {
        let initial = serpentLinkAssembly(earlier, in: previous.hud)
        let current = serpentLinkAssembly(joint, in: latest.hud)
        return CGFloat(initial + (current - initial) * Double(fraction))
    }

    private func serpentLinkAssembly(_ joint: SerpentBodyState, in hud: BattleHUD) -> Double {
        guard let assembly = joint.assembly else { return 1 }
        guard hud.boss == .serpent, let arrival = hud.bossTransition, arrival.kind == .arrival else { return assembly }
        // The last links begin later. Seat them over the end of the arrival so the chain
        // is fully on the ground on the same tick that the head enters combat.
        let release = min(1, max(0, (arrival.progress - 0.84) / 0.16))
        let finish = release * release * (3 - 2 * release)
        return assembly + (1 - assembly) * finish
    }

    private func serpentJointTexture(_ joint: SerpentBodyState, heading: Double, time: Double,
                                     reduceMotion: Bool) -> SKTexture? {
        let headings = 8
        let samples = 6
        let angle = Int((heading / (2 * .pi) * Double(headings)).rounded())
        let column = (angle % headings + headings) % headings
        let sample = reduceMotion ? 0 : joint.gaitFrame(at: time, count: samples)
        let row = sample + (joint.hasTurret ? samples : 0)
        let atlas = texture(named: "serpent-body-\(mapID.rawValue)") ?? texture(named: "serpent-body-rust")
        return atlas.map { atlas in
            cached("serpent-segment-\(row)-\(column)") {
                let columns = CGFloat(headings)
                let rows = CGFloat(samples * 2)
                let tile = CGRect(x: CGFloat(column) / columns, y: CGFloat(samples * 2 - 1 - row) / rows,
                                  width: 1 / columns, height: 1 / rows)
                let texture = SKTexture(rect: tile, in: atlas)
                texture.filteringMode = .linear
                return texture
            }
        }
    }

    private func renderEliteRing(_ status: CampaignEliteStatus, id: Int, at position: CGPoint, radius: CGFloat) {
        let ring: SKShapeNode
        if let existing = eliteRings[id] {
            ring = existing
        } else {
            // Short arcs distinguish the officer's contact patch from
            // the unbroken perimeter of a real damage zone.
            let stroke = CGMutablePath()
            for sector in 0..<4 {
                let mid = CGFloat(sector)*CGFloat.pi/2
                for tick in 0...10 {
                    let a = mid + (CGFloat(tick)/10-0.5)*1.06
                    let p = CGPoint(x:1.28*cos(a), y:1.28*sin(a)*Self.groundScale)
                    if tick == 0 { stroke.move(to:p) } else { stroke.addLine(to:p) }
                }
            }
            ring = SKShapeNode(path:stroke)
            eliteRings[id] = ring
            ring.zPosition = 1.1
            ring.lineCap = .round
            ring.fillColor = .clear
            actors.addChild(ring)
        }
        ring.position = position
        ring.setScale(radius)
        let accent: UIColor = switch status.affix {
        case .armored: .iskra(0xB8E7FF)
        case .overclock: .iskra(0xFF8994)
        case .brood: .iskra(0xD6A7FF)
        case .volatile: .iskra(0xFFC083)
        case nil: .iskraGold
        }
        let spent = status.affix == .armored && !status.armorActive
        ring.strokeColor = accent.withAlphaComponent(spent ? 0.35 : status.armorActive ? 0.91 : 0.72)
        ring.lineWidth = (status.armorActive ? 1.6 : 1.15) / max(1,radius)
    }

    private func renderFieldCaches(viewport: CGRect) {
        var visible = Set<Int>()
        for cache in latest.fieldCaches {
            let position = Self.project(cache.position)
            guard Self.isVisible(position, in: viewport, margin: 20) else { continue }
            visible.insert(cache.id)
            let node = fieldCaches[cache.id] ?? SKSpriteNode(texture: FieldLootArt.texture(.cache, frame: 0))
            if fieldCaches[cache.id] == nil {
                // Floor hatch centered on its 13 pt hit radius. Stay under feet and pickups.
                let side = CGFloat(FieldLootFigure.cache.side)
                node.size = CGSize(width: side, height: side)
                node.zPosition = 0.05
                node.color = .iskraGold
                fieldCaches[cache.id] = node
                actors.addChild(node)
            }
            node.position = position
            node.colorBlendFactor = 0.30 * CGFloat(1 - cache.health / max(1, cache.maxHealth))
        }
        removeHidden(&fieldCaches, visible: visible)
    }

    private func animatedEnemyFrame(_ kind: EnemyKind, id: Int) -> Int {
        // Same frame counts and cadences as the authored web enemy cycles.
        let cycle: (frames: Int, fps: Double) = switch kind {
        case .skitter: (4, 11)
        case .brute: (4, 6)
        case .gunner: (4, 7)
        case .swarm: (2, 14)
        case .drone, .wingdrone: (2, 6)
        case .charger: (4, 7)
        case .shielder: (4, 6)
        case .medic: (2, 10)
        case .egg: (2, 3)
        case .mini: (4, 13)
        case .blinker: (2, 8)
        case .saucer: (2, 4)
        case .splitter: (4, 6)
        case .spitter: (4, 7)
        case .eater: (4, 8)
        case .nest: (6, 5)
        case .coreNode: (4, 6)
        @unknown default: (1, 0)
        }
        return (Int(latest.hud.elapsed * cycle.fps) + id % cycle.frames) % cycle.frames
    }

    /// Companion craft fly in the same 3D projection as the hull and the
    /// enemy squad. Resolve the outlets before the projectile pass. Their
    /// IDs are reserved by Core, independent of bullet list order.
    private func renderEscorts(from prior: [Int:ProjectileState], hero: CGPoint,
                               fraction: CGFloat, viewport: CGRect, time: Double,
                               quiet: Bool) -> [BattleEffects.OrbitalPose] {
        var trails = [BattleEffects.OrbitalPose]()
        escorts.beginFrame()
        armoryPresentation.beginEscortFrame()
        for craft in latest.projectiles where craft.isOrbital {
            let previous = prior[craft.id] ?? craft
            let ground = Self.interpolate(previous.position,craft.position,fraction:fraction)
            guard Self.isVisible(ground,in:viewport,margin:46) else { continue }
            let heading = Self.interpolatedHeading(previous.heading,craft.heading,fraction:fraction)
            let wing = craft.evolution == .wingpair
            let halo = craft.evolution == .halo
            let fury = craft.isOverdriveOrbital
            let model = wing ? "escort-pair" : halo ? "escort-halo" : fury ? "escort-wasp" : "escort-orbiter"
            let lift = CGFloat(max(7,craft.altitude)) + (quiet ? 0 : CGFloat(sin(time*6+Double(craft.id)*0.7)))
            let contact = CGPoint(x:ground.x,y:ground.y+lift)
            let period = LiveEnemyMeshPresentation.cyclePeriod(for:model) ?? 0.74
            let phase = time / period + Double(craft.id%11)/11
            let occludes = ground.y > hero.y-6 && abs(ground.x-hero.x) < 33
            let layer = occludes ? depth(at:hero)-0.02 : depth(at:ground)+0.003
            let size:CGFloat = wing ? 2.08 : halo ? 1.53 : 1.68
            let lit = escorts.render(id:craft.id,model:model,heading:heading,stridePhase:phase,strideWeight:quiet ? 0:1,
                                     at:contact,depth:layer,radius:craft.radius,scale:size,in:actors)
            guard lit else { continue }
            if let slot=craft.slot, case .escort(let port)=craft.mountPort,
               let outlet=escorts.socket(named:"outlet",id:craft.id) {
                armoryPresentation.useEscortOutlet(outlet,at:slot,port:port)
            }
            guard !quiet else { continue }
            let dx=ground.x-hero.x, dy=(ground.y-hero.y)/Self.groundScale
            let turn:CGFloat = dx*CGFloat(sin(heading)) - dy*CGFloat(cos(heading)) < 0 ? -1:1
            let tail=escorts.socket(named:"engine",id:craft.id)
            trails.append(.init(ground:ground,lift:lift,isOverdriven:fury,turn:turn,
                                wingBearing:wing ? CGFloat(heading):nil,engine:tail))
        }
        escorts.endFrame()
        return trails
    }

    private func renderShots(from prior: [Int: ProjectileState], heroAt heroGround: CGPoint, fraction: CGFloat, viewport: CGRect,
                             reduceMotion: Bool, clearance: PilotClearance) -> [BattleEffects.OrbitalPose] {
        let cameraScale = battleCamera.xScale
        let visualTime = renderTime(fraction: fraction)
        let previousTime = previous.hud.elapsed
        let elapsed = previousTime + (latest.hud.elapsed - previousTime) * Double(fraction)
        var visible = Set<Int>()
        var correctionIDs = Set<Int>()
        var rocketIDs = Set<Int>()
        bounce.begin(reduceMotion: reduceMotion || latest.chassisAssembly != nil || weaponFitting != nil)
        var heroProjectileIDs = Set<Int>()
        let orbitals = renderEscorts(from:prior,hero:heroGround,fraction:fraction,viewport:viewport,
                                     time:elapsed,quiet:reduceMotion)
        for projectile in latest.projectiles where !projectile.isOrbital && projectile.triangleFlight == nil && projectile.reaperScythe == nil {
            let earlier = prior[projectile.id]
            let sawDock: (center: CGPoint, scale: CGFloat)? = projectile.sawFlight == nil ? nil : projectile.slot.flatMap { slot in
                guard latest.loadout?[slot]?.evolution == projectile.evolution else { return nil }
                return armoryPresentation.sawDock(at: slot)
            }
            if shotCorrections[projectile.id] == nil, projectile.age < 0.06,
               let launch = projectile.launchOrigin,
               let location = sawDock?.center ?? projectile.chassisEmitter.flatMap(heroChassisEmitter(named:))
                ?? projectile.slot.flatMap({ armoryPresentation.emitter(at: $0, port: projectile.mountPort) }) {
                let raw = Self.project(launch), endpoint = Self.project(projectile.position)
                var port = location
                var rail: ShotCorrection.Rail?
                if projectile.style == .rocket, projectile.side != .hostile, let slot = projectile.slot,
                   case .rocket(let index)? = projectile.mountPort {
                    let stem = slot.rawValue
                    port = heroSockets[stem + "Nose" + String(index)] ?? location
                    rail = ShotCorrection.Rail(port:port,base:heroSockets[stem + "Cup" + String(index)],
                                               pilot:clearance.chest,side:slot == .armR || slot == .shR ? -1 : 1)
                }
                let delta = CGPoint(x: port.x - raw.x, y: port.y - raw.y)
                let dx = endpoint.x - raw.x, dy = endpoint.y - raw.y
                let travel = dx * dx + dy * dy
                let ahead = travel > 0 ? Double((delta.x * dx + delta.y * dy) / travel) * projectile.age : 0
                let holdsElevation = switch projectile.style {
                case nil, .bolt, .tracer, .shell, .disc: true
                default: false
                }
                shotCorrections[projectile.id] = ShotCorrection(originDelta: delta, projectileOrigin: launch,
                                                               duration: max(Self.shotProjectionDuration, 2 * ahead),
                                                               holdsElevation: holdsElevation, aim: projectile.projectedAim,
                                                               groundScale: Self.groundScale, rail: rail)
            }
            let correction = shotCorrections[projectile.id]
            let before = earlier?.position ?? correction?.projectileOrigin ?? projectile.position
            let ground = Self.interpolate(before, projectile.position, fraction: fraction)
            let earlierAge = earlier?.age ?? (correction == nil ? projectile.age : 0)
            let age = earlierAge + (projectile.age - earlierAge) * Double(fraction)
            var position = ground
            if let correction, correction.holdsElevation || age < correction.duration {
                correctionIDs.insert(projectile.id)
                let shift = correction.offset(at: age)
                position.x += shift.x
                position.y += shift.y
            }
            let previousAltitude = earlier?.altitude ?? 0
            position.y += CGFloat(previousAltitude + (projectile.altitude - previousAltitude) * Double(fraction))
            let fit = CGFloat(max(2, projectile.radius))
            let style = projectile.style
            let hostile = projectile.side == .hostile
            var heading = correction?.heading(projectile.heading, at: age, floor: Self.groundScale) ?? projectile.heading
            if let earlier, style == .rocket || projectile.chassisMechanic == .pulseBank {
                let turn = atan2(sin(heading - earlier.heading), cos(heading - earlier.heading))
                heading = earlier.heading + turn * Double(fraction)
            }
            var projectedHeading = atan2(CGFloat(sin(heading)) * Self.groundScale, CGFloat(cos(heading)))
            if style == .rocket, !hostile, let correction {
                projectedHeading = correction.projectedCourse(
                    from: Self.project(before), to: Self.project(projectile.position),
                    ascent: CGFloat(projectile.altitude-previousAltitude), over: projectile.age-earlierAge,
                    age: age, fallback: projectedHeading)
            }
            var sawPose: BattlePlayerProjectileNode.SawPose?
            if let saw = projectile.sawFlight {
                let speed = CGFloat(saw.speed)
                let duration = BattlePlayerProjectileNode.SawPose.resizeDuration
                var span = CGFloat(min(1, age / duration))
                if saw.isReturning, let dock = sawDock {
                    // The simulation collects the disc near the pilot. Draw the final approach to the actual axle.
                    let distance = hypot(ground.x - heroGround.x, (ground.y - heroGround.y) / Self.groundScale)
                    let remaining = max(0, distance - CGFloat(SawFlightPresentation.catchRadius))
                    let approach = min(1, remaining / max(1, speed * duration))
                    span = min(span, approach)
                    position = CGPoint(x: dock.center.x + (position.x - dock.center.x) * approach,
                                       y: dock.center.y + (position.y - dock.center.y) * approach)
                }
                let scale = sawDock?.scale ?? CGFloat(ChassisGait.modelScale(robot: robotID, formScale: latest.chassis?.form.scale ?? 1))
                let wrist: CGFloat? = projectile.slot.flatMap { slot in
                    guard let seat = heroSockets["socket_" + slot.rawValue], let dock = sawDock else { return nil }
                    return atan2((dock.center.y-seat.y) / Self.groundScale, dock.center.x-seat.x)
                }
                sawPose = BattlePlayerProjectileNode.SawPose(scale: scale, span: span, speed: speed,
                                                           dockHeading: wrist, returning: saw.isReturning)
            }
            let rocketBody = style == .rocket && !hostile
                ? BattleRocketPresentation.bodySize(radius: fit, cameraScale: cameraScale) : nil
            if let rocketBody {
                rocketIDs.insert(projectile.id)
                rocketPresentation.render(id: projectile.id, evolution: projectile.evolution, center: position,
                                          heading: projectedHeading, bodyWidth: rocketBody.width,
                                          clearance: clearance, heroDepth: depth(at: heroGround),
                                          age: age, time: elapsed, viewport: viewport, cameraScale: cameraScale,
                                          reduceMotion: reduceMotion)
            }
            guard Self.isVisible(position, in: viewport, margin: max(65, 12 + fit * 4)) else { continue }
            // The thrown unit moves with its projectile in Core, so it already has a body in renderEnemies.
            if !hostile && style == .thrown { continue }
            if let art = BattlePlayerProjectileNode.Style(projectile) {
                heroProjectileIDs.insert(projectile.id)
                let node: BattlePlayerProjectileNode
                if let existing = heroProjectiles[projectile.id] {
                    node = existing
                } else {
                    let color = projectile.weaponLink?.colorHex ?? projectile.evolution?.colorHex
                        ?? projectile.weapon?.colorHex
                    let accent = art == .pulse ? robotID.data.accentHex : color
                    let mount = projectile.slot.flatMap { latest.loadout?[$0] }
                    node = BattlePlayerProjectileNode(style: art, projectile: projectile, color: accent, mount: mount)
                    heroProjectiles[projectile.id] = node
                    actors.addChild(node)
                }
                if art != .saw {
                    // Follow the painted horizontal position, but keep the
                    // reflection on the ground even while a grenade is aloft.
                    bounce.offer(at: CGPoint(x: position.x, y: ground.y), color: node.emission,
                                 radius: fit, age: age, altitude: projectile.altitude)
                }
                // A shot lifted from the far arm must pass behind the pilot.
                // Keep the entire tracer there until its tail clears the helmet.
                // Hostile shots deliberately stay on the alert layer.
                let farSide = ground.y > heroGround.y + 5 || (sin(heading) > 0.12 && ground.y > heroGround.y - 16)
                let nearPilot = abs(position.x - heroGround.x) < 113 && position.y - heroGround.y < 156
                let length = min(45, max(14, fit*6))
                let tail = CGPoint(x: position.x-cos(projectedHeading)*length, y: position.y-sin(projectedHeading)*length)
                let crosses = nearPilot && clearance.crosses(from:position,to:tail,pad:2)
                node.zPosition = (nearPilot && farSide) || crosses ? depth(at: heroGround) - 0.065 : 32
                node.render(center: position, worldHeading: CGFloat(heading), projectedHeading: projectedHeading,
                            age: age, time: elapsed, altitude: CGFloat(projectile.altitude), cameraScale: cameraScale, saw: sawPose,
                            reduceMotion: reduceMotion)
                continue
            }
            if rocketBody != nil {
                bounce.offer(at: CGPoint(x: position.x, y: ground.y), color: 0xFFA356, radius: fit, age: age, altitude: projectile.altitude)
            }
            visible.insert(projectile.id)
            let node: SKSpriteNode
            if let existing = shots[projectile.id] {
                node = existing
            } else {
                let color = projectile.weaponLink?.colorHex ?? projectile.evolution?.definition.colorHex
                    ?? projectile.weapon?.definition.colorHex
                let shotTexture: SKTexture
                if hostile {
                    let appearance = projectile.isSerpentVenom ? "venom" : projectile.isVariantFrost ? "frost"
                        : projectile.hostileVisual?.rawValue ?? "shell"
                    shotTexture = texture(named: "projectile-hostile-" + appearance) ?? cached("shot-hostile-fallback") {
                        Self.makeShot(hostile:true)
                    }
                } else if let style {
                    shotTexture = cached("shot-\(style)-\(color ?? "")") {
                        Self.makeWeaponProjectile(style, accent: color.flatMap(UIColor.iskraHex) ?? .iskraCyan)
                    }
                } else {
                    shotTexture = cached("player-pulse") { Self.makeShot(hostile:false) }
                }
                let dimensions: CGSize
                if hostile {
                    let canvas: CGFloat = switch projectile.hostileVisual {
                    case .needle: 24 * fit / 5
                    default: 24 * fit / 6
                    }
                    dimensions = CGSize(width: canvas, height: canvas)
                } else {
                    dimensions = rocketBody ?? CGSize(width: fit * 3.6, height: fit * 2.6)
                }
                node = SKSpriteNode(texture: shotTexture, color: .white, size: dimensions)
                shots[projectile.id] = node
                actors.addChild(node)
            }
            node.position = position
            if hostile {
                lootFocus.register(position, hostile: true)
                // Match the source's minimum visible radius without changing contact geometry.
                node.setScale(max(1, 3.2 * cameraScale / fit))
            } else if let rocketBody, node.size != rocketBody {
                node.size = rocketBody
            }
            // The leading bevel of every hostile round points into its
            // actual trajectory, including a frost payload.
            node.zRotation = projectedHeading
            let flightLayer: CGFloat = hostile ? Self.hostileFlightLayer : 32
            if let rocketBody, clearance.overlaps(position, pad:rocketBody.width*0.25) {
                node.zPosition = depth(at:heroGround)-0.043
            } else {
                node.zPosition = flightLayer
            }
        }
        renderReaperFlights(from: prior, fraction: fraction, showsLatest: visualTime >= latest.visualTime,
                            in: viewport, reduceMotion: reduceMotion, visible: &visible)
        removeHidden(&shots, visible: visible)
        // The simulation has already consumed a round on the tick of contact.
        // On a display between ticks the flash is still in the future. Advance
        // the existing sprite along its last (swept) segment until then, even
        // on a 120 Hz screen. Do not retain a second copy of a piercing shot.
        if visualTime < latest.visualTime, !heroProjectiles.isEmpty {
            for event in latest.weaponEffects where event.kind == .impact && event.time > visualTime
                && (event.weapon == .beltgun || event.weapon == .blaster) {
                guard let id = event.impactProjectileID, !heroProjectileIDs.contains(id),
                      let before = prior[id], let node = heroProjectiles[id] else { continue }
                let correction = shotCorrections[id]
                let first = Self.project(before.position)
                let delta = correction?.offset(at: before.age) ?? .zero
                let from = CGPoint(x: first.x + delta.x, y: first.y + delta.y + CGFloat(before.altitude))
                let to = event.projectedImpact(correction: correction, floor: Self.groundScale)
                let t = max(0, min(1, (visualTime - previous.visualTime) / (event.time - previous.visualTime)))
                let center = CGPoint(x: from.x + (to.x-from.x)*CGFloat(t), y: from.y + (to.y-from.y)*CGFloat(t))
                let heading = correction?.heading(before.heading, at: before.age, floor: Self.groundScale) ?? before.heading
                let bearing = atan2(CGFloat(sin(heading)) * Self.groundScale, CGFloat(cos(heading)))
                node.render(center: center, worldHeading: CGFloat(heading), projectedHeading: bearing,
                            age: before.age + (event.impactAge-before.age) * t, time: elapsed,
                            altitude: CGFloat(before.altitude), cameraScale: cameraScale, saw: nil, reduceMotion: reduceMotion)
                heroProjectileIDs.insert(id)
            }
        }
        removeHidden(&heroProjectiles, visible: heroProjectileIDs)
        rocketPresentation.keep(live: rocketIDs)
        // A swept impact can outlive the projectile that generated it.
        // Retain its exact mounting correction until the last visible sample.
        if !shotCorrections.isEmpty {
            for event in latest.weaponEffects where event.kind == .impact && visualTime < event.time + event.duration {
                if let source = event.impactProjectileID { correctionIDs.insert(source) }
            }
        }
        for id in shotCorrections.keys where !correctionIDs.contains(id) { shotCorrections.removeValue(forKey: id) }
        return orbitals
    }

    private func renderReflections() {
        let footprint = groundWarnings.opacity(at: heroGroundLight.position, radius: 34)
        heroGroundLight.alpha = footprint * (latest.isOverdriven ? 0.24 : 0.16)
        if !exhaustLight.isHidden { exhaustLight.alpha = footprint*exhaustPower }
        // All sprites share one small radial texture. Only their transforms
        // change in flight. They never enter the actors or warning layers.
        for (index, light) in bounce.lights.enumerated() {
            if index == reflectedShots.count {
                let pool = SKSpriteNode(texture: assemblyExposure.texture, color: .white, size: .zero)
                pool.blendMode = .add
                pool.colorBlendFactor = 1
                pool.zPosition = 0.24
                addChild(pool)
                reflectedShots.append(pool)
                reflectedColors.append(0xFFFFFFFF)
            }
            let pool = reflectedShots[index]
            if light.tint != reflectedColors[index] {
                pool.color = UIColor.iskra(light.tint)
                reflectedColors[index] = light.tint
            }
            pool.isHidden = false
            pool.position = light.center
            pool.alpha = bounce.opacity(light, warnings: groundWarnings)
            let diameter = light.radius * 2
            if pool.size.width != diameter {
                pool.size = CGSize(width: diameter, height: diameter * Self.groundScale)
            }
        }
        for unused in reflectedShots.dropFirst(bounce.lights.count) where !unused.isHidden { unused.isHidden = true }
    }

    private func renderReaperFlights(from prior: [Int: ProjectileState], fraction: CGFloat, showsLatest: Bool,
                                     in viewport: CGRect, reduceMotion: Bool, visible: inout Set<Int>) {
        let shown = showsLatest ? latest : previous
        for projectile in shown.projectiles {
            guard let flight = projectile.reaperScythe else { continue }
            let before = prior[projectile.id] ?? projectile
            let after = showsLatest ? projectile : latest.projectiles.first { $0.id == projectile.id } ?? projectile
            let blend = Double(fraction)
            var center = Self.interpolate(before.position, after.position, fraction: fraction)
            let age = before.age + (after.age - before.age) * blend
            if let grip = liveReaper.scytheSocket(id: flight.ownerID, side: flight.side.rawValue) {
                // Meet the rendered grip at departure and return. The path between the two is the simulation path.
                let beforeProgress = before.reaperScythe?.progress ?? flight.progress
                let afterProgress = after.reaperScythe?.progress ?? flight.progress
                let remaining = (1 - beforeProgress - (afterProgress - beforeProgress) * blend) * flight.duration
                let fromGrip = max(0, age - Self.tick)
                let blendDuration = 0.075
                let part = min(1, max(0, min(fromGrip, remaining - Self.tick) / blendDuration))
                let travel = CGFloat(part * part * (3 - 2 * part))
                center = CGPoint(x: grip.x + (center.x - grip.x) * travel, y: grip.y + (center.y - grip.y) * travel)
            }
            let fit = CGFloat(max(2, projectile.radius))
            guard Self.isVisible(center, in: viewport, margin: max(65, 12 + fit * 4)) else { continue }
            visible.insert(projectile.id)
            let node: SKSpriteNode
            if let existing = shots[projectile.id] {
                node = existing
            } else {
                let art = texture(named: "projectile-hostile-reaper-scythe") ?? cached("shot-hostile-fallback") {
                    Self.makeShot(hostile:true)
                }
                let size = 36 * fit / 13
                node = SKSpriteNode(texture: art, color: .white, size: CGSize(width: size, height: size))
                node.name = "reaper-scythe-flight-\(projectile.id)"
                node.zPosition = Self.hostileFlightLayer
                shots[projectile.id] = node
                actors.addChild(node)
            }
            node.position = center
            node.setScale(max(1, 3.2 * battleCamera.xScale / fit))
            node.zRotation = reduceMotion ? 0 : -CGFloat(age * 16)
        }
    }

    private func renderWebGlobs(from prior: [Int: WebGlobFlightState], fraction: CGFloat, viewport: CGRect) {
        guard !latest.webGlobFlights.isEmpty || !webGlobs.isEmpty else { return }
        var visible = Set<Int>()
        for glob in latest.webGlobFlights {
            let earlier = prior[glob.id] ?? glob
            var center = Self.interpolate(earlier.position, glob.position, fraction: fraction)
            // v34 subtracts flight height from world Y before projecting the ground plane.
            let lift = earlier.altitude + (glob.altitude - earlier.altitude) * Double(fraction)
            center.y += CGFloat(lift) * Self.groundScale
            guard Self.isVisible(center, in: viewport, margin: 18) else { continue }
            visible.insert(glob.id)
            let node = webGlobs[glob.id] ?? BattleWebGlobNode(layer: Self.hostileFlightLayer)
            if webGlobs[glob.id] == nil {
                webGlobs[glob.id] = node
                actors.addChild(node)
            }
            node.position = center
            node.fit(cameraScale: battleCamera.xScale)
        }
        removeHidden(&webGlobs, visible: visible)
    }

    private func renderRewards(from prior: [Int: Vector2], hero: CGPoint, fraction: CGFloat, viewport: CGRect,
                               time: Double, reduceMotion: Bool) {
        guard !latest.pickups.isEmpty || !rewards.isEmpty else { return }
        // Count only nearby common drops. A dispersed field stays fully lit.
        if latest.pickups.count > 2 {
            let outer = viewport.insetBy(dx:-110,dy:-110)
            for item in latest.pickups where item.kind == .experience || item.kind == .scrap {
                let p = Self.interpolate(prior[item.id] ?? item.position, item.position, fraction:fraction)
                if outer.contains(p) { lootFocus.register(p, hostile:false) }
            }
        }
        var visible = Set<Int>()
        visible.reserveCapacity(rewards.count)
        for pickup in latest.pickups {
            let start = prior[pickup.id]
            let point = Self.interpolate(start ?? pickup.position, pickup.position, fraction: fraction)
            guard Self.isVisible(point, in: viewport, margin: 40) else { continue }
            visible.insert(pickup.id)
            let node: FieldLootArt
            if let existing = rewards[pickup.id] {
                node = existing
            } else {
                node = FieldLootArt(figure: FieldLootFigure(pickup), shadow: assemblyExposure.texture)
                rewards[pickup.id] = node
                actors.addChild(node)
            }
            let offset = currentSpread[pickup.id] ?? .zero
            let from = start == nil ? offset : (previousSpread[pickup.id] ?? .zero)
            let anchor = CGPoint(x: point.x + from.x + (offset.x - from.x) * fraction,
                                 y: point.y + from.y + (offset.y - from.y) * fraction)
            node.position = anchor
            let opacity = lootFocus.opacity(pickup.kind, at:anchor, hero:hero)
            if abs(node.alpha-opacity) > 0.003 { node.alpha = opacity }
            let coverage = groundWarnings.opacity(at: anchor, radius: 12)
            node.render(id: pickup.id, time: time, reduceMotion: reduceMotion, coverage: coverage)
        }
        removeHidden(&rewards, visible: visible)
    }

    private func renderTelegraphs(at time: Double, in viewport: CGRect, reduceMotion: Bool) {
        let snapshot = time < latest.visualTime ? previous : latest
        let cameraScale = battleCamera.xScale
        // Include strokes, arrowheads, and safety marks that extend past their footprint.
        let margin = 12 * max(cameraScale, BattleWarningNode.strokeScale(for: cameraScale))
        let visibleBounds = viewport.insetBy(dx: -margin, dy: -margin)
        let hiveBounds = viewport.insetBy(dx: -28 * cameraScale, dy: -28 * cameraScale)
        let webLandings = Set(snapshot.webGlobFlights.map(\.id))
        let sweepRays = snapshot.hiveCoreSweep?.rays ?? []
        let sluicePulse = snapshot.bossPose?.sluice?.flowPulse
        renderSluiceCorridor(snapshot.telegraphs, hasFlow: sluicePulse != nil, viewport: visibleBounds, cameraScale: cameraScale)
        let raidEntryID = snapshot.telegraphs.lazy.compactMap { mark -> (id: Int, width: Double)? in
            guard mark.kind == .airRaid, !mark.isActive, mark.progress >= 0.55,
                  case .lane(_, _, let width) = mark.shape else { return nil }
            return (mark.id, width)
        }.max { $0.width < $1.width }?.id
        var visible = Set<Int>()
        var trailCenters = [BattleGroundTrailNode.Vent]()
        var trailRadius = 0.0
        var hotTrailCenters = [BattleGroundTrailNode.Vent]()
        var hotTrailRadius = 0.0
        for telegraph in snapshot.telegraphs {
            if telegraph.kind == .tunnelEaterAcid || telegraph.kind == .hotTrack,
               case let .circle(center, radius) = telegraph.shape {
                let contact = radius + snapshot.playerRadius - 4
                if Self.isVisible(Self.project(center), in: viewport, margin: CGFloat(contact * 3)) {
                    groundWarnings.add(.circle(center: center, radius: contact))
                    let vent = BattleGroundTrailNode.Vent(place:center, id:telegraph.id,
                                                             seconds:telegraph.activeTimeRemaining ?? 1)
                    if telegraph.kind == .hotTrack {
                        hotTrailCenters.append(vent)
                        hotTrailRadius = contact
                    } else {
                        trailCenters.append(vent)
                        trailRadius = contact
                    }
                }
                continue
            }
            let bounds = BattleWarningNode.usesHiveGlyph(telegraph) ? hiveBounds : visibleBounds
            let lift: CGFloat = if telegraph.isActive {
                switch telegraph.kind {
                case .twinFlame: CGFloat(WorkshopTwinWeapon.flame.muzzleHeight * 0.9)
                case .twinCryo: CGFloat(WorkshopTwinWeapon.cryo.muzzleHeight * 0.9)
                default: 0
                }
            } else { 0 }
            guard BattleWarningNode.intersects(telegraph.shape, viewport: bounds, groundScale: Self.groundScale,
                                               lift: lift) else { continue }
            visible.insert(telegraph.id)
            let node = warningRings[telegraph.id] ?? BattleWarningNode(groundScale: Self.groundScale, coldHammer: mapID == .cryo,
                                                                     hammerCharge: BattleWarningNode.isHammerCharge(telegraph, in: snapshot))
            if warningRings[telegraph.id] == nil {
                warningRings[telegraph.id] = node
                threats.addChild(node)
            }
            let flowPulse: Double? = if telegraph.kind == .waterBasin, case .lane = telegraph.shape { sluicePulse } else { nil }
            if telegraph.kind == .twinFlame || telegraph.kind == .twinCryo {
                node.twinLayer = actors.zPosition + depth(at:heroShadow.position) - threats.zPosition - 0.042
            }
            node.apply(telegraph, cameraScale: cameraScale, reduceMotion: reduceMotion,
                       webGlobLanding: webLandings.contains(telegraph.id),
                       coreSweepOptics: telegraph.isActive && sweepRays.contains { $0.id == telegraph.id },
                       raidEntry: telegraph.id == raidEntryID, sluicePulse: flowPulse)
            if node.marksDangerOrShelter { groundWarnings.add(telegraph.shape) }
        }
        removeHidden(&warningRings, visible: visible)
        tunnelEaterAcidTrail = renderGroundTrail(tunnelEaterAcidTrail, centers: trailCenters, radius: trailRadius,
                                                cameraScale: cameraScale, tint: .iskra(0x8DFF6A), fractures: false, quiet: reduceMotion)
        hammerHotTrail = renderGroundTrail(hammerHotTrail, centers: hotTrailCenters, radius: hotTrailRadius,
                                           cameraScale: cameraScale, tint: .iskra(0xFF9068), fractures: true, quiet: reduceMotion)
    }

    private func renderSluiceCorridor(_ telegraphs: [TelegraphState], hasFlow: Bool, viewport: CGRect, cameraScale: CGFloat) {
        sluiceCorridorGuide?.isHidden = true
        guard hasFlow else { return }
        // The middle of the two authoritative lanes stays dry as the flow switches direction.
        let lanes = telegraphs.compactMap { mark -> (start: Vector2, end: Vector2)? in
            guard mark.kind == .waterBasin, case .lane(let start, let end, _) = mark.shape else { return nil }
            return (start, end)
        }
        guard lanes.count == 2 else { return }
        let start = Self.interpolate(lanes[0].start, lanes[1].start, fraction: 0.5)
        let end = Self.interpolate(lanes[0].end, lanes[1].end, fraction: 0.5)
        let bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        guard bounds.insetBy(dx: -1, dy: -1).intersects(viewport) else { return }
        let pixel = BattleWarningNode.strokeScale(for: cameraScale)
        let guide = sluiceCorridorGuide ?? SKShapeNode()
        if sluiceCorridorGuide == nil {
            guide.name = "sluice-dry-corridor"
            guide.strokeColor = .iskra(0xE2EEE8).withAlphaComponent(0.82)
            guide.zPosition = BattleThreatLayer.boundary - BattleThreatLayer.detail
            threats.addChild(guide)
            sluiceCorridorGuide = guide
        }
        if sluiceCorridorLayout?.start != start || sluiceCorridorLayout?.end != end || sluiceCorridorLayout?.pixel != pixel {
            let dx = end.x - start.x, dy = end.y - start.y
            let inset = min(0.5, 6 * pixel / max(1, hypot(dx, dy)))
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: start.x + dx * inset, y: start.y + dy * inset),
                                    CGPoint(x: end.x - dx * inset, y: end.y - dy * inset)])
            guide.path = path.copy(dashingWithPhase: 0, lengths: [3 * pixel, 9 * pixel])
            sluiceCorridorLayout = (start, end, pixel)
        }
        guide.lineWidth = cameraScale
        guide.isHidden = false
    }

    private func renderGroundTrail(_ previous: BattleGroundTrailNode?, centers: [BattleGroundTrailNode.Vent], radius: Double,
                                   cameraScale: CGFloat, tint: UIColor, fractures: Bool, quiet: Bool) -> BattleGroundTrailNode? {
        guard !centers.isEmpty else {
            previous?.removeFromParent()
            return nil
        }
        let trail = previous ?? BattleGroundTrailNode(groundScale: Self.groundScale, tint: tint, fractures: fractures)
        if previous == nil { threats.addChild(trail) }
        trail.apply(vents:centers, radius:radius, cameraScale:cameraScale, quiet:quiet)
        return trail
    }

    private func renderDockkeeperShutters(at time: Double, in viewport: CGRect) {
        let snapshot = time < latest.visualTime ? previous : latest
        let cameraScale = battleCamera.xScale
        let contact = snapshot.playerRadius * 0.7
        var visible = Set<DockkeeperShutterSide>()
        if let gates = snapshot.dockkeeperShutters {
            for lane in gates.lanes {
                let center = Self.project(lane.center)
                let width = CGFloat(lane.halfWidth + contact)
                let depth = CGFloat(lane.halfDepth + contact) * Self.groundScale
                let bounds = CGRect(x: center.x - width, y: center.y - depth, width: 2 * width, height: 2 * depth)
                guard viewport.insetBy(dx: -4 * cameraScale, dy: -4 * cameraScale).intersects(bounds) else { continue }
                groundWarnings.addRectangle(center: lane.center, heading: 0, halfLength: width, halfWidth: lane.halfDepth + contact)
                let node = dockkeeperGates[lane.side] ?? BattleDockkeeperGateNode(groundScale: Self.groundScale)
                if dockkeeperGates[lane.side] == nil {
                    dockkeeperGates[lane.side] = node
                    threats.addChild(node)
                }
                visible.insert(lane.side)
                node.position = center
                node.apply(lane, contact: CGFloat(contact), cameraScale: cameraScale)
            }
        }
        for side in dockkeeperGates.keys where !visible.contains(side) {
            dockkeeperGates.removeValue(forKey: side)?.removeFromParent()
        }
    }

    private func renderReaperGhosts(in viewport: CGRect, fraction: CGFloat) {
        let ghosts = mapID == .hive ? latest.hiveReaperDashGhosts : latest.orbitReaperDashGhosts
        guard !ghosts.isEmpty || !reaperGhosts.isEmpty else { return }
        let priorGhosts = mapID == .hive ? previous.hiveReaperDashGhosts : previous.orbitReaperDashGhosts
        let cameraScale = battleCamera.xScale
        let bounds = viewport.insetBy(dx: -3 * cameraScale, dy: -3 * cameraScale)
        var visible = Set<Int>()
        for ghost in ghosts {
            let prior = priorGhosts.first { $0.id == ghost.id }?.position ?? ghost.position
            let center = Self.interpolate(prior, ghost.position, fraction: fraction)
            let radius = CGFloat(ghost.radius), depth = radius * Self.groundScale
            let contact = CGRect(x: center.x - radius, y: center.y - depth, width: radius * 2, height: depth * 2)
            guard bounds.intersects(contact) else { continue }
            let node = reaperGhosts[ghost.id] ?? BattleReaperGhostNode(groundScale: Self.groundScale)
            if reaperGhosts[ghost.id] == nil {
                reaperGhosts[ghost.id] = node
                threats.addChild(node)
            }
            visible.insert(ghost.id)
            node.position = center
            node.apply(radius: radius, heading: ghost.heading, cameraScale: cameraScale)
        }
        removeHidden(&reaperGhosts, visible: visible)
    }

    private func depth(at position: CGPoint) -> CGFloat {
        12 - position.y / CGFloat(max(1, Battle.halfArena))
    }

    private static func isVisible(_ position: CGPoint, in viewport: CGRect, margin: CGFloat) -> Bool {
        abs(position.x - viewport.midX) <= viewport.width / 2 + margin
            && abs(position.y - viewport.midY) <= viewport.height / 2 + margin
    }

    private func removeHidden<Node: SKNode>(_ nodes: inout [Int: Node], visible: Set<Int>) {
        for id in nodes.keys where !visible.contains(id) {
            nodes.removeValue(forKey: id)?.removeFromParent()
        }
    }

    private static func project(_ vector: Vector2) -> CGPoint {
        CGPoint(x: CGFloat(vector.x), y: CGFloat(vector.y) * groundScale)
    }

    private static func interpolate(_ from: Vector2, _ to: Vector2, fraction: CGFloat) -> CGPoint {
        let a = project(from), b = project(to)
        return CGPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
    }

    private func texture(named name: String) -> SKTexture? {
        if let texture = textures[name] { return texture }
        guard !missingTextures.contains(name) else { return nil }
        if name.hasPrefix("mechanism-"), let frame = BattleArmoryPresentation.mechanismFrame(named: name) {
            return actorTexture(named: name, frame: [Double(frame.width), Double(frame.height), Double(frame.anchorX), Double(frame.anchorY)])
        }
        if name.hasPrefix("armory-"), let frame = ArmoryArt.frame(named: name) {
            return actorTexture(named: name, frame: [Double(frame.width), Double(frame.height), Double(frame.anchorX), Double(frame.anchorY)])
        }
        if (name.hasPrefix("chassis-") || name.hasPrefix("roster-") || name.hasPrefix("form-trim-")),
           let frame = BattleChassisPresentation.frame(named: name) {
            return actorTexture(named: name, frame: [Double(frame.width), Double(frame.height), Double(frame.anchorX), Double(frame.anchorY)])
        }
        if let frame = actorFrames[name], frame.count == 4 { return actorTexture(named: name, frame: frame) }
        guard let image = UIImage(named: name) else {
            missingTextures.insert(name)
            return nil
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        textures[name] = texture
        return texture
    }

    private func actorTexture(named name: String, frame: [Double]) -> SKTexture {
        // The source exporter stores three texels per world unit, in RGBA.
        let estimated = Int((frame[0] * 3).rounded(.up)) * Int((frame[1] * 3).rounded(.up)) * 4
        return poseTexture(named: name, estimatedBytes: estimated)
    }

    private func poseTexture(named name: String, estimatedBytes: Int, column: Int = 0, columns: Int = 1) -> SKTexture {
        if let cached = poseTextures[name] {
            if let index = poseRecency.firstIndex(of: name) { poseRecency.remove(at: index) }
            poseRecency.append(name)
            return cached.textures[column]
        }
        let texture = SKTexture(imageNamed: name)
        texture.filteringMode = .linear
        let frames: [SKTexture]
        if columns == 1 {
            frames = [texture]
        } else {
            let width = 1 / CGFloat(columns)
            frames = (0..<columns).map { index in
                let frame = SKTexture(rect: CGRect(x: CGFloat(index) * width, y: 0, width: width, height: 1), in: texture)
                frame.filteringMode = .linear
                return frame
            }
        }
        while poseBytes + estimatedBytes > Self.actorTextureBudget, !poseRecency.isEmpty {
            let oldest = poseRecency.removeFirst()
            poseBytes -= poseTextures.removeValue(forKey: oldest)?.estimatedBytes ?? 0
        }
        poseTextures[name] = CachedActorPose(textures: frames, estimatedBytes: estimatedBytes)
        poseRecency.append(name)
        poseBytes += estimatedBytes
        return frames[column]
    }

    private static func textureData(named name: String) -> [String: [Double]] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [Double]].self, from: data)) ?? [:]
    }

    private func cached(_ key: String, build: () -> SKTexture) -> SKTexture {
        if let texture = textures[key] { return texture }
        let texture = build()
        textures[key] = texture
        return texture
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !suspended, !showsTrophyWreck, weaponFitting == nil, latest.phase == .playing, latest.chassisAssembly == nil, !latest.bossSalvagePending, joystickTouch == nil,
              let view, let touch = touches.first(where: { $0.location(in: view).x <= view.bounds.width * 0.66 }) else { return }
        joystickTouch = touch
        let local = cameraOverlay(locationOf: touch, in: view)
        joystickOrigin = local
        joystickCurrent = local
        movement = .zero
        layoutJoystick()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = joystickTouch, touches.contains(touch), let view else { return }
        let point = cameraOverlay(locationOf: touch, in: view)
        let dx = point.x - joystickOrigin.x, dy = point.y - joystickOrigin.y
        let distance = hypot(dx, dy)
        let radius = Self.joystickRadius
        if distance > radius {
            joystickOrigin = CGPoint(x: point.x - radius * dx / distance, y: point.y - radius * dy / distance)
        }
        joystickCurrent = point
        if distance < 6 {
            movement = .zero
        } else {
            let magnitude = Double((min(distance, radius) - 6) / (radius - 6))
            movement = Vector2(x: Double(dx / distance) * magnitude, y: Double(dy / distance) * magnitude)
        }
        layoutJoystick()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = joystickTouch, touches.contains(touch) { releaseJoystick() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = joystickTouch, touches.contains(touch) { releaseJoystick() }
    }

    private func cameraOverlay(locationOf touch: UITouch, in view: SKView) -> CGPoint {
        let point = touch.location(in: view)
        return CGPoint(x: point.x - view.bounds.midX, y: view.bounds.midY - point.y)
    }

    func setCombatControlInsets(top: CGFloat, bottom: CGFloat) {
        guard combatHeaderInset != top || combatDockInset != bottom else { return }
        combatHeaderInset = top
        combatDockInset = bottom
        layoutJoystick()
    }

    private func layoutJoystick() {
        let radius = Self.joystickRadius
        let edge = radius + 3
        let left = -size.width / 2 + edge
        let right = size.width / 2 - edge
        let bottom = -size.height / 2 + combatDockInset + edge
        let top = size.height / 2 - combatHeaderInset - edge
        guard joystickTouch != nil, !suspended, latest.phase == .playing, latest.chassisAssembly == nil,
              combatDockInset > 0, combatHeaderInset > 0, bottom <= top, left <= right else {
            uiOverlay.isHidden = true
            return
        }

        // Keep the indicator between the HUD panels and leave the actual drag origin under the thumb.
        let center = CGPoint(x: min(max(joystickOrigin.x, left), right), y: min(max(joystickOrigin.y, bottom), top))
        let thumbScale = (radius - Self.joystickThumbRadius - 2) / radius
        joystickTrack.position = center
        joystickThumb.position = CGPoint(x: center.x + (joystickCurrent.x - joystickOrigin.x) * thumbScale,
                                         y: center.y + (joystickCurrent.y - joystickOrigin.y) * thumbScale)
        joystickTrack.alpha = 0.82
        joystickThumb.alpha = 0.9
        uiOverlay.isHidden = false
    }

    private func releaseJoystick() {
        joystickTouch = nil
        movement = .zero
        layoutJoystick()
    }

    private func stopInput() {
        dashQueued = false
        overdriveQueued = false
        releaseJoystick()
    }
}

enum OrbitHiveArt {
    private static let rotorStep = Double.pi / 24
    private static let modelScale = 1.45 / 42.0
    private static let pitch = 0.42

    static func rotorFrame(_ angle: Double) -> Int {
        let frame = Int((angle / rotorStep).rounded())
        return (frame % 8 + 8) % 8
    }

    static func paintedHeading(_ heading: Double) -> Double {
        (heading / rotorStep).rounded() * rotorStep
    }

    static func bob(at time: Double, radius: Double) -> CGFloat {
        CGFloat(2 * sin(time * 1.4) * modelScale * radius * cos(pitch))
    }

    // The effect starts at the painted socket. The drone's simulation retains the continuous heading.
    static func mouthAdjustment(from heading: Double, to painted: Double, radius: Double) -> CGPoint {
        let reach = 31 * modelScale * radius
        // The event uses the web's zc=28 origin while the native atlas is anchored at ground level.
        let artOrigin = 28 * modelScale * radius * cos(pitch)
        return CGPoint(x: reach * (cos(painted) - cos(heading)),
                       y: artOrigin + reach * (sin(painted) - sin(heading)) * sin(pitch))
    }
}

@MainActor
struct HeroProjectileAtlas {
    struct Layout: Decodable {
        let columns: Int
        let rows: Int
        let frames: Int
        let width: CGFloat
        let height: CGFloat
        let anchorX: CGFloat
        let anchorY: CGFloat
    }

    let layout: Layout
    let frames: [SKTexture]

    private static let layouts: [String: Layout] = {
        guard let data = NSDataAsset(name: "HeroProjectileAtlases")?.data else { return [:] }
        return (try? JSONDecoder().decode([String: Layout].self, from: data)) ?? [:]
    }()
    private static var atlases = [String: Self]()

    static func named(_ name: String) -> Self? {
        if let atlas = atlases[name] { return atlas }
        guard let layout = layouts[name], let image = UIImage(named: "hero-projectile-\(name)") else { return nil }
        let sheet = SKTexture(image: image)
        sheet.filteringMode = .linear
        let tile = CGSize(width: 1 / CGFloat(layout.columns), height: 1 / CGFloat(layout.rows))
        let frames = (0..<layout.frames).map { index in
            let x = CGFloat(index % layout.columns) * tile.width
            let y = CGFloat(layout.rows - 1 - index / layout.columns) * tile.height
            return SKTexture(rect: CGRect(origin: CGPoint(x: x, y: y), size: tile), in: sheet)
        }
        let atlas = Self(layout: layout, frames: frames)
        atlases[name] = atlas
        return atlas
    }
}

/// Core generates device-independent RGBA once. Never read a framebuffer
/// or blur the whole scene for bloom.
@MainActor
private func battleTexture(_ bytes: [UInt8], width: Int, height: Int) -> SKTexture? {
    guard let image = CGImage.iskraRGBA(bytes, width: width, height: height) else { return nil }
    let texture = SKTexture(cgImage: image)
    texture.filteringMode = .linear
    return texture
}

/// One orthographic page per kind, independent of the number of items on the field.
/// The contact shadow stays on the floor while the solid turns and rises above it.
@MainActor
private final class FieldLootArt: SKNode {
    private static var pages = [FieldLootFigure: [SKTexture]]()
    private static var preparing = false

    static func prepare() {
        guard !preparing else { return }
        preparing = true
        // Build sequentially off the scene thread. Only SpriteKit objects are made on main.
        Task { @MainActor in
            for kind in FieldLootFigure.allCases where kind.poseCount > 1 {
                let renderer = FieldLootRenderer(kind)
                let bytes = await Task.detached(priority: .utility) { renderer.strip() }.value
                guard let sheet = battleTexture(bytes, width: renderer.size * kind.poseCount,
                                                height: renderer.size) else { continue }
                let width = 1 / CGFloat(kind.poseCount)
                pages[kind] = (0..<kind.poseCount).map { frame in
                    let rect = CGRect(x: CGFloat(frame) * width, y: 0, width: width, height: 1)
                    let sample = SKTexture(rect: rect, in: sheet)
                    sample.filteringMode = .linear
                    return sample
                }
            }
        }
    }

    static func texture(_ kind: FieldLootFigure, frame: Int) -> SKTexture? {
        if let page = pages[kind] { return page.count == 1 ? page.first : page[frame] }
        // A restored battle can be visible before the page arrives. Draw the same
        // mesh at rest once. The crate and hatch only ever need this fixed view.
        let renderer = FieldLootRenderer(kind)
        guard let sample = battleTexture(renderer.pixels(frame: kind.restingPose),
                                         width: renderer.size, height: renderer.size) else { return nil }
        pages[kind] = [sample]
        return sample
    }

    private let figure: FieldLootFigure
    private let solid: SKSpriteNode
    private let contact: SKSpriteNode

    init(figure: FieldLootFigure, shadow: SKTexture?) {
        self.figure = figure
        let side = CGFloat(figure.side)
        solid = SKSpriteNode(texture: nil, color: .white, size: CGSize(width: side, height: side))
        contact = SKSpriteNode(texture: shadow, color: .black, size: CGSize(width: side * 0.78, height: side * 0.32))
        super.init()
        contact.colorBlendFactor = 1
        contact.zPosition = 0.06
        addChild(contact)
        solid.zPosition = figure == .experience ? 1 : 1.1 + side * 0.001
        addChild(solid)
    }

    required init?(coder: NSCoder) { return nil }

    func render(id: Int, time: Double, reduceMotion: Bool, coverage: CGFloat) {
        let pose = figure.pose(id: id, time: time, reduceMotion: reduceMotion)
        let sample = Self.texture(figure, frame: pose.frame)
        if solid.texture !== sample { solid.texture = sample }
        solid.position.y = CGFloat(pose.lift)
        // Give projected hazard edges priority over reflections and pickup glows.
        solid.alpha = 0.3 + 0.7 * coverage
        contact.alpha = 0.55 * coverage
    }
}

@MainActor
private final class BattlePlayerProjectileNode: SKNode {
    struct SawPose {
        static let resizeDuration = FlyingSawPose.dockDuration
        let scale: CGFloat
        let span: CGFloat
        let speed: CGFloat
        let dockHeading: CGFloat?
        let returning: Bool
    }

    enum Style: String {
        case bolt, belt, shell, charge, saw, orb, shard, pulse

        init?(_ projectile: ProjectileState) {
            guard projectile.side == .player, !projectile.isOrbital else { return nil }
            if projectile.chassisMechanic == .pulseBank { self = .pulse; return }
            if projectile.evolution == .annihilator { self = .orb; return }
            switch projectile.style {
            case .bolt where projectile.weapon == .cryo: self = .shard
            case nil, .bolt, .reflect: self = .bolt
            case .tracer: self = .belt
            case .shell: self = .shell
            case .grenade: self = .charge
            case .disc: self = .saw
            case .rocket, .triangle, .drone, .thrown: return nil
            }
        }

        var fallbackColor: UInt32 {
            switch self {
            case .bolt: 0x46E3FF
            case .belt: 0xFFB85D
            case .shell: 0xFF9361
            case .charge: 0xFFE09A
            case .saw: 0xFF9A3D
            case .orb: 0xBFF6FF
            case .shard: 0x8FE8FF
            case .pulse: 0xFF4F9A
            }
        }
    }

    private static var flightTextures = [UInt64: SKTexture]()

    private let style: Style
    let emission: UInt32
    private let radius: CGFloat
    private let tint: UIColor
    private let heat: UIColor
    private let heavy: Bool
    private let secondary: Bool
    private let charged: Bool
    private let sphere: Bool
    private let focused: Bool
    private let sawStage: Int
    private let relay: Bool
    private let flightDuration: Double
    private let model = SKNode()
    private let trail = SKNode()
    private let layers: [SKShapeNode]
    private let atlas: HeroProjectileAtlas?
    private var mesh: SKSpriteNode?
    private var flightBlade: LiveHeroMeshPresentation?
    private var bladeKey: String?
    private var leftBlade = false
    private var sawCatch = FlyingSawPose.Catch()
    private var cutTrail = [CutSample]()
    private var outlineScale: CGFloat?
    private var beltReach: CGFloat?
    private var shellTrail: CGFloat?
    private var propellant: SKSpriteNode?

    init(style: Style, projectile: ProjectileState, color: String?, mount: EquippedWeapon?) {
        self.style = style
        radius = CGFloat(projectile.radius)
        heavy = projectile.evolution == .siegeSlug || projectile.evolution == .sawmill
        secondary = projectile.mountPort == .chamber(1)
        charged = projectile.weapon == .volt
        sphere = projectile.evolution == .longcurve
        focused = projectile.evolution == .pinpoint
        sawStage = min(4, max(1, projectile.sawFlight?.stage ?? 1))
        relay = projectile.evolution == .relaySaw
        flightDuration = max(0.1, mount?.stats.number("flight") ?? 0.6)
        let hex: UInt32
        if style == .saw, !relay {
            hex = heavy ? 0xFFB36B : 0xFF9A3D
        } else if projectile.chassisMechanic == .miniGuns {
            hex = 0x9FF0FF
        } else {
            hex = color.flatMap { UInt32($0.drop(while: { $0 == "#" }), radix: 16) } ?? style.fallbackColor
        }
        emission = hex
        tint = .iskra(hex)
        heat = Self.shellHeat(hex, mix: secondary ? 0.64 : 0.44)
        switch style {
        case .saw: atlas = nil
        case .orb, .shard: atlas = HeroProjectileAtlas.named(style.rawValue)
        default: atlas = nil
        }
        let layerCount: Int = switch style {
        case .bolt: projectile.weapon == .volt ? 2 : 0
        case .shard, .belt: 0
        case .pulse: 2
        case .orb: 0
        case .shell: 5
        case .charge: 6
        case .saw: 5
        }
        layers = (0..<layerCount).map { _ in SKShapeNode() }
        super.init()
        name = "hero-projectile-\(style.rawValue)"
        zPosition = 32
        model.zPosition = 0.004
        addChild(trail)
        addChild(model)
        for (index, layer) in layers.enumerated() {
            layer.strokeColor = .clear
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.zPosition = CGFloat(index) * 0.001
            let hasTail = style == .shell || style == .charge
            let onTrail = style == .orb || style == .saw || (hasTail && index == 0)
            (onTrail ? trail : model).addChild(layer)
        }
        if style == .shell || style == .charge {
            let slug = style == .shell
            let recipe = ProjectileLight(slug ? .plasma : .tracer, tint: slug ? 0xFF7423 : 0xFFC845,
                                         headFraction: slug ? 0.19 : 0.24)
            let ribbon = SKSpriteNode(texture: Self.texture(recipe), color: tint,
                                      size: ProjectileLight.paddedSize(length: radius * (slug ? 5.3 : 4),
                                                                      diameter: radius * (slug ? 1.33 : 0.72)))
            ribbon.anchorPoint = CGPoint(x: CGFloat(recipe.anchor), y: 0.5)
            ribbon.blendMode = .add
            ribbon.zPosition = -0.002
            propellant = ribbon
            trail.addChild(ribbon)
            let corona = SKSpriteNode(texture: DetonationArt.bloom)
            corona.colorBlendFactor = 1
            corona.color = .iskra(slug ? 0xFF812B : 0xFFC858)
            corona.blendMode = .add
            corona.zPosition = -0.003
            corona.alpha = slug ? 0.77 : 0.49
            corona.size = CGSize(width: radius * 6.8, height: radius * 5.1)
            trail.addChild(corona)
        }
        if style == .orb {
            let recipe = ProjectileLight(.plasma, tint: 0x49CFFF, headFraction: 0.16)
            let size = ProjectileLight.paddedSize(length: radius * 4.45, diameter: radius * 1.51)
            let tail = SKSpriteNode(texture: Self.texture(recipe), color: tint, size: size)
            tail.anchorPoint = CGPoint(x: CGFloat(recipe.anchor), y: 0.5)
            tail.blendMode = .add
            tail.alpha = 0.87
            trail.addChild(tail)
        }
        if style == .bolt || style == .belt {
            let tracer = style == .belt
            let needle = projectile.evolution == .needleline
            let head = needle ? radius * 1.64 : tracer ? min(2.1, radius * 0.74) : charged ? radius * 0.92 : 0.8 + radius * 0.61
            let tail: CGFloat = needle ? 36 : tracer ? max(21, radius * 6.3) : sphere ? 23 : (13 + radius * 3.85).rounded()
            let recipe = ProjectileLight(needle ? .needle : tracer ? .tracer : .bolt, tint: needle ? 0x52EFFF : hex, headFraction: Double(head / (tail + head)))
            let texture = Self.texture(recipe)
            let size = ProjectileLight.paddedSize(length: tail + head, diameter: needle ? 6.85 : tracer ? 3.06 : 2 * head)
            let sprite = SKSpriteNode(texture: texture, color: tint, size: size)
            sprite.anchorPoint = CGPoint(x: CGFloat(recipe.anchor), y: 0.5)
            sprite.blendMode = .add
            mesh = sprite
            model.addChild(sprite)
            if !tracer && !charged { yScale = BattleScene.groundScale }
            if charged {
                // Both paths are built once. A cracked electric halo travels
                // with the shot and rotates independently of the trailing ray.
                let rim = CGMutablePath(), filament = CGMutablePath()
                let ringSize = radius * (sphere ? 1.06 : 1.21)
                let pieces = sphere ? 3 : 2
                for piece in 0..<pieces {
                    let phase = CGFloat(piece) * 2 * CGFloat.pi / CGFloat(pieces)
                    for i in 0...6 {
                        let angle = phase + CGFloat(i) * 1.48 * CGFloat.pi / CGFloat(6 * pieces)
                        let r = ringSize * (i == 3 ? 0.75 : i == 2 ? 1.14 : 1)
                        let dot = CGPoint(x: r * cos(angle), y: r * sin(angle))
                        if i == 0 { rim.move(to: dot) } else { rim.addLine(to: dot) }
                    }
                }
                let span = radius * 0.77
                filament.move(to: CGPoint(x: -span, y: -span * 0.24))
                filament.addLine(to: CGPoint(x: span * 0.14, y: span * 0.48))
                filament.addLine(to: CGPoint(x: -span * 0.15, y: -span * 0.44))
                filament.addLine(to: CGPoint(x: span, y: span * 0.22))
                stroke(0, rim, tint, width: sphere ? 1.59 : 1.0, additive: true)
                stroke(1, filament, .white, width: sphere ? 1.7 : 1.06, additive: true)
            }
        } else if style == .pulse {
            fill(0, polygon([(-4.5, 1.7), (2.2, 1.7), (4.5, 0.85), (4.5, -0.85), (2.2, -1.7), (-4.5, -1.7)]),
                 tint.withAlphaComponent(0.93))
            bar(1, from: -2.5, to: 3, halfWidth: 0.5, color: .white)
            yScale = BattleScene.groundScale
        } else if style == .saw {
            let mount = projectile.slot ?? .armL
            leftBlade = mount == .armL
            let stage = projectile.evolution?.rawValue ?? String(sawStage)
            bladeKey = "flight-tool-\(mount.rawValue)-saw-\(stage)"
            let blade = LiveHeroMeshPresentation(family: .mixedHero)
            model.addChild(blade)
            flightBlade = blade
            let light = SKSpriteNode(texture: DetonationArt.bloom)
            light.blendMode = .add
            light.colorBlendFactor = 1
            light.color = .iskra(relay ? 0xFFD25B : 0xFF742C)
            light.zPosition = -0.003
            propellant = light
            trail.addChild(light)
            layers[0].blendMode = .add
            layers[4].zPosition = 0.012
            layers[4].blendMode = .add
        } else if let atlas, let first = atlas.frames.first {
            let sprite = SKSpriteNode(texture: first)
            sprite.anchorPoint = CGPoint(x: atlas.layout.anchorX, y: atlas.layout.anchorY)
            sprite.size = CGSize(width: atlas.layout.width, height: atlas.layout.height)
            mesh = sprite
            model.addChild(sprite)
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(center: CGPoint, worldHeading: CGFloat, projectedHeading: CGFloat, age: Double, time: Double,
                altitude: CGFloat, cameraScale: CGFloat, saw: SawPose?, reduceMotion: Bool) {
        position = center
        let age = max(0, age)
        let px = cameraScale
        switch style {
        case .bolt:
            model.zRotation = charged ? projectedHeading : worldHeading
            model.xScale = 0.38 + 0.62 * CGFloat(min(1, age / 0.064))
            if charged {
                let phase: CGFloat = reduceMotion ? 0 : CGFloat(age) * (sphere ? 7.8 : 13)
                layers[0].zRotation = phase
                layers[1].zRotation = -phase * 0.56
                layers[0].setScale(1 + 0.072 * sin(phase * 2.8))
            }
        case .pulse:
            model.zRotation = worldHeading
        case .belt:
            model.zRotation = projectedHeading
            let reach = max(21 * px, radius * 6.3) * CGFloat(max(0.4, min(1, age / 0.032))) * (reduceMotion ? 0.78 : 1)
            guard beltReach != reach || outlineScale != px else { return }
            beltReach = reach
            outlineScale = px
            let nose = min(2.1 * px, radius * 0.74)
            mesh?.size = ProjectileLight.paddedSize(length: reach + nose, diameter: 3.06 * px)
        case .shell:
            model.zRotation = projectedHeading
            trail.zRotation = projectedHeading
            if heavy {
                model.xScale = 1.55; model.yScale = 0.86
                trail.xScale = 1.55; trail.yScale = 0.86
            }
            renderShell(age: age, px: px, quiet: reduceMotion)
        case .charge:
            let travel = CGFloat(min(1, age / flightDuration))
            let wobble = reduceMotion ? 0 : (0.5 - travel) * 0.92
            model.zRotation = projectedHeading + wobble
            trail.zRotation = model.zRotation
            renderCharge(altitude: altitude, px: px, quiet: reduceMotion)
        case .orb:
            trail.zRotation = projectedHeading
            // Camera motion and heading can never reverse the spin.
            let phase: CGFloat = reduceMotion ? 0 : CGFloat(age) * 16
            trail.xScale = (reduceMotion ? 0.70 : 0.32 + 0.68 * CGFloat(min(1, age / 0.078)))
            trail.yScale = 1 + sin(phase) * 0.17
            renderMesh(frame: reduceMotion ? 0 : Int(floor(age * 19)), scale: radius / 5 * 1.25)
        case .saw:
            guard let saw else { return }
            let meshRadius: CGFloat = relay ? 9.5 : [6.8, 9.3, 10.6, 12.1][sawStage - 1]
            let dockRadius = meshRadius * saw.scale
            let visualRadius = dockRadius + (radius * (heavy ? 1.25 : 1.5) - dockRadius) * saw.span
            let dx = cos(worldHeading)
            let dy = sin(worldHeading)
            let floor = BattleScene.groundScale
            let turn = FlyingSawPose(heading: Double(worldHeading), dock: saw.dockHeading.map { Double($0) },
                                     returning: saw.returning, left: leftBlade, age: age, time: time,
                                     span: Double(saw.span), heavy: heavy, quiet: reduceMotion, floor: Double(floor),
                                     docking: &sawCatch)
            if let bladeKey, let flightBlade {
                var pose = LiveHeroMeshPresentation.Pose(torsoHeading: turn.heading, legsHeading: turn.heading,
                                                         headHeading: turn.heading, stridePhase: 0, strideWeight: 0, recoil: 0)
                pose.mixedSawAngle = turn.spin
                pose.sawBank = turn.bank
                _ = flightBlade.render(model: bladeKey, pose: pose, at: .zero, depth: 0,
                                       scale: visualRadius / meshRadius)
            }
            renderCut(center: center, wing: CGPoint(x: CGFloat(turn.wing.x), y: CGFloat(turn.wing.y)),
                      edge: flightBlade?.socket(named: "flightTooth"), speed: saw.speed,
                      forward: CGPoint(x: dx, y: dy * floor), span: saw.span, px: px, radius: visualRadius,
                      quiet: reduceMotion, time: time)
        case .shard:
            let frame = Int((worldHeading * 16 / (2 * .pi)).rounded())
            renderMesh(frame: frame, scale: 1.35)
        }
    }

    private func renderShell(age: Double, px: CGFloat, quiet: Bool) {
        let burn = CGFloat(min(1, age / 0.055))
        propellant?.xScale = (0.36 + 0.64 * burn) * (quiet ? 0.62 : 1)
        propellant?.alpha = quiet ? 0.44 : 0.89
        let tail = radius * (secondary ? 1.68 : 2.89) * burn * (quiet ? 0.62 : 1)
        if shellTrail != tail {
            shellTrail = tail
            fill(0, polygon([(-radius * 0.62 - tail, 0), (-radius * 0.56, 0.24 * radius),
                             (-radius * 0.56, -0.24 * radius)]), .iskra(0xFFE9A7))
        }
        guard outlineScale != px else { return }
        outlineScale = px
        // Three planes and a hot edge read as a moving penetrator at game scale.
        let hull = polygon([(-0.88, 0.39), (-0.48, 0.55), (0.32, 0.51), (1.29, 0),
                            (0.32, -0.51), (-0.48, -0.55), (-0.88, -0.39)], scale: radius)
        casing(hull, fill: heat, dark: .iskra(0x9F3719), darkWidth: 1.28 * px,
               edge: .iskra(0xFFD474), edgeWidth: 0.82 * px)
        fill(3, polygon([(-0.74, 0.32), (0.32, 0.42), (1.08, 0), (-0.63, -0.01)], scale: radius),
             .iskra(0xFFBE43))
        fill(4, polygon([(-0.68, 0.11), (0.33, 0.29), (1.18, 0), (0.27, -0.22), (-0.68, -0.12)], scale: radius),
             .iskra(0xFFF9E5))
    }

    private struct CutSample {
        let center: CGPoint
        let wing: CGPoint
        let time: Double
    }

    /// Keep a short record in stage coordinates. It follows the bend at
    /// each ricochet rather than rotating a straight streak through the wrist.
    private func renderCut(center: CGPoint, wing: CGPoint, edge: CGPoint?, speed: CGFloat,
                           forward: CGPoint, span: CGFloat, px: CGFloat, radius r: CGFloat,
                           quiet: Bool, time: Double) {
        let lifetime = quiet ? 0.045 : heavy ? 0.134 : relay ? 0.100 : 0.108
        if let prior = cutTrail.last {
            let dt = time - prior.time
            let distance = hypot(center.x - prior.center.x, center.y - prior.center.y)
            if dt < 0 || dt > lifetime || distance > max(38, 2 * CGFloat(dt) * speed) {
                cutTrail.removeAll(keepingCapacity: true)
            } else if dt < 0.002 { cutTrail.removeLast() }
        }
        let offset = CGPoint(x: wing.x * r * 0.74, y: wing.y * r * 0.74)
        cutTrail.append(CutSample(center: center, wing: offset, time: time))
        while cutTrail.count > 19 || time - (cutTrail.first?.time ?? time) > lifetime {
            cutTrail.removeFirst()
        }
        let open = span * (quiet ? 0.46 : 1)
        let ink = CGMutablePath(), line = CGMutablePath()
        let roll = CGMutablePath()
        if cutTrail.count > 1 {
            for sign: CGFloat in [-1, 1] {
                func point(_ sample: CutSample, spread: CGFloat) -> CGPoint {
                    let t = CGFloat((time - sample.time) / lifetime)
                    let side = (0.95 - 0.71 * t + spread * (1 - t)) * sign
                    return CGPoint(x: sample.center.x - center.x + sample.wing.x * side,
                                   y: sample.center.y - center.y + sample.wing.y * side)
                }
                // A broad, translucent strip and a sharp short leading edge.
                if let tail = cutTrail.first { ink.move(to: point(tail, spread: 0)) }
                for sample in cutTrail { ink.addLine(to: point(sample, spread: -0.37)) }
                for sample in cutTrail.reversed() { ink.addLine(to: point(sample, spread: 0.19)) }
                ink.closeSubpath()
                line.move(to: CGPoint(x: offset.x * sign, y: offset.y * sign))
                for sample in cutTrail.reversed() {
                    guard time - sample.time <= lifetime * 0.68 else { break }
                    line.addLine(to: point(sample, spread: 0.03))
                }
            }
        }
        // Two opposed hot edges, in the plane of the actual wheel.
        for sign: CGFloat in [-1, 1] {
            for i in 0...6 {
                let angle = CGFloat(i) * 0.196 + 0.31
                let x = cos(angle), y = sin(angle) * sign
                let p = CGPoint(x: (x * forward.x + y * wing.x) * r,
                                y: (x * forward.y + y * wing.y) * r)
                if i == 0 { roll.move(to: p) } else { roll.addLine(to: p) }
            }
        }
        fill(0, ink, tint.withAlphaComponent((heavy ? 0.37 : 0.31) * open))
        stroke(1, line, heat.withAlphaComponent(0.82 * open), width: 1.25 * px, additive: true)
        stroke(2, roll, tint.withAlphaComponent(0.50 * open), width: 4.1 * px, additive: true)
        stroke(3, roll, UIColor.iskra(0xFFF9E5).withAlphaComponent(0.90 * open), width: 1.3 * px, additive: true)
        let point = edge ?? CGPoint(x: forward.x * r, y: forward.y * r)
        let hot = CGMutablePath()
        for sign: CGFloat in [-1, 1] {
            let x = point.x * sign, y = point.y * sign
            let a = px * (heavy ? 2 : 1.65)
            hot.move(to: CGPoint(x: x - a, y: y))
            hot.addLine(to: CGPoint(x: x, y: y + a))
            hot.addLine(to: CGPoint(x: x + a, y: y))
            hot.addLine(to: CGPoint(x: x, y: y - a))
            hot.closeSubpath()
        }
        fill(4, hot, UIColor.iskra(0xFFF3B5).withAlphaComponent(open))
        propellant?.position = CGPoint(x: forward.x * r * 0.55, y: forward.y * r * 0.55)
        propellant?.size = CGSize(width: r * 3.8, height: r * 3.8)
        propellant?.alpha = (heavy ? 0.74 : 0.61) * open
    }

    private func renderCharge(altitude: CGFloat, px: CGFloat, quiet: Bool) {
        let r = max((focused ? 7 : secondary ? 4.8 : 6) * px, focused ? 7.3 : secondary ? 5.1 : 6.3)
        propellant?.alpha = quiet ? 0.18 : min(0.82, 0.21 + altitude * 0.028)
        propellant?.xScale = quiet ? 0.47 : min(1.2, 0.54 + altitude * 0.021)
        layers[0].isHidden = quiet || altitude <= 3
        guard outlineScale != px else { return }
        outlineScale = px
        let marks = line([(-1.0, 0), (-1.95, 0)], scale: r)
        marks.move(to: CGPoint(x: -1.05 * r, y: -0.29 * r))
        marks.addLine(to: CGPoint(x: -1.58 * r, y: -0.36 * r))
        stroke(0, marks, tint.withAlphaComponent(0.43), width: 1.1 * px)
        let capsule = polygon([(-1, 0.37), (-0.53, 0.66), (0.59, 0.66), (1, 0.34),
                               (1, -0.34), (0.59, -0.66), (-0.53, -0.66), (-1, -0.37)], scale: r)
        casing(capsule, fill: .iskra(0xAC5A2A), dark: .iskra(0x673928), darkWidth: 1.47 * px,
               edge: .iskra(0xFFE396), edgeWidth: 0.93 * px)
        bar(3, from: -0.27 * r, to: 0.27 * r, halfWidth: 0.65 * r, color: .iskra(0xFFE698))
        bar(4, from: -0.69 * r, to: 0.46 * r, halfWidth: 0.10 * r, color: .iskra(0xFFF7D6))
        layers[4].position.y = 0.37 * r
        if focused { bar(5, from: 0.40 * r, to: 0.59 * r, halfWidth: 0.53 * r, color: .iskra(0xFFF3D3)) }
    }

    private func renderMesh(frame: Int, scale: CGFloat) {
        guard let atlas, let mesh else { return }
        let count = atlas.frames.count
        mesh.texture = atlas.frames[(frame % count + count) % count]
        mesh.setScale(scale)
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], scale: CGFloat = 1) -> CGPath {
        let path = line(points, scale: scale)
        path.closeSubpath()
        return path
    }

    private func line(_ points: [(CGFloat, CGFloat)], scale: CGFloat = 1) -> CGMutablePath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0 * scale, y: $0.1 * scale) })
        return path
    }

    private func fill(_ index: Int, _ path: CGPath, _ color: UIColor) {
        layers[index].path = path
        layers[index].fillColor = color
    }

    private func stroke(_ index: Int, _ path: CGPath, _ color: UIColor, width: CGFloat, additive: Bool = false) {
        let layer = layers[index]
        layer.path = path
        layer.strokeColor = color
        layer.lineWidth = width
        if additive { layer.blendMode = .add }
    }

    private func bar(_ index: Int, from: CGFloat, to: CGFloat, halfWidth: CGFloat, color: UIColor) {
        fill(index, polygon([(from, -halfWidth), (to, -halfWidth), (to, halfWidth), (from, halfWidth)]), color)
    }

    private func casing(_ path: CGPath, fill: UIColor, dark: UIColor, darkWidth: CGFloat, edge: UIColor, edgeWidth: CGFloat) {
        self.fill(1, path, fill)
        stroke(1, path, dark, width: darkWidth)
        stroke(2, path, edge, width: edgeWidth)
    }

    fileprivate static func texture(_ recipe: ProjectileLight) -> SKTexture? {
        let key = recipe.cacheKey
        if let texture = flightTextures[key] { return texture }
        guard let texture = battleTexture(recipe.pixels(), width: ProjectileLight.width, height: ProjectileLight.height)
        else { return nil }
        if flightTextures.count >= 48 { flightTextures.removeAll(keepingCapacity: true) }
        flightTextures[key] = texture
        return texture
    }

    private static func channels(_ hex: UInt32) -> [CGFloat] {
        [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    }

    private static func shellHeat(_ tint: UInt32, mix: CGFloat) -> UIColor {
        let channels = zip(channels(0xFF5832), channels(tint)).map { $0.0 + ($0.1 - $0.0) * mix }
        return UIColor(red: channels[0], green: channels[1], blue: channels[2], alpha: 1)
    }
}

@MainActor
private final class BattleRocketPresentation: SKNode {
    private var histories = [Int: RocketTrailHistory]()
    private var visibleNodes = [Int: BattleRocketWakeNode]()

    static func bodySize(radius: CGFloat, cameraScale: CGFloat) -> CGSize {
        CGSize(width: max(radius * 3.6, 21 * cameraScale),
               height: max(radius * 2.6, 14 * cameraScale))
    }

    func render(id: Int, evolution: EvolutionID?, center: CGPoint, heading: CGFloat, bodyWidth: CGFloat,
                clearance: PilotClearance, heroDepth: CGFloat,
                age: Double, time: Double, viewport: CGRect, cameraScale: CGFloat, reduceMotion: Bool) {
        let style = RocketWakeStyle(evolution)
        let axis = CGPoint(x: cos(heading), y: sin(heading))
        // The procedural hull is centered at x=20; its rear face starts at x=11 on the 40-unit canvas.
        let tail = bodyWidth * 9 / 40
        let nozzle = CGPoint(x: center.x - axis.x * tail, y: center.y - axis.y * tail)
        let points = histories[id, default: RocketTrailHistory()].record(nozzle, age: age,
            ignition: WeaponProjectileStyle.rocketIgnitionDelay(for: evolution), limit: style.pointLimit(reduceMotion: reduceMotion),
            reach: style.trailReach * cameraScale * (reduceMotion ? 0.65 : 1))
        guard !points.isEmpty else {
            removeVisible(id)
            return
        }

        let scale = bodyWidth * (28.0 / 40.0) / 14.4
        let flicker = reduceMotion ? 0.52 : 0.82 + 0.15 * sin(time * 36 + Double(id % 107) * 2.4)
        let length = CGFloat(6 + 9 * flicker) * scale
        let tip = CGPoint(x: nozzle.x - axis.x * length, y: nozzle.y - axis.y * length)
        var left = tip.x, right = tip.x, bottom = tip.y, top = tip.y
        for sample in points {
            left = min(left, sample.x)
            right = max(right, sample.x)
            bottom = min(bottom, sample.y)
            top = max(top, sample.y)
        }
        let padding = max(5, scale * 6)
        let bounds = CGRect(x: left - padding, y: bottom - padding,
                            width: right - left + 2 * padding, height: top - bottom + 2 * padding)
        guard bounds.intersects(viewport) else {
            removeVisible(id)
            return
        }

        let wake = visibleNodes[id] ?? BattleRocketWakeNode(style: style)
        if visibleNodes[id] == nil {
            visibleNodes[id] = wake
            addChild(wake)
        }
        var crosses = false
        if bounds.intersects(clearance.body) {
            var a = tip
            for b in points {
                if clearance.crosses(from:a,to:b,pad:padding) { crosses = true; break }
                a = b
            }
        }
        // All five visible pieces (including the old plume) move together.
        wake.zPosition = crosses ? heroDepth-0.123 : 31.7
        wake.render(points: points, heading: heading, flameLength: length, flameWidth: 1.65 * scale,
                    trailWidth: max(0.90 * cameraScale, scale * style.trailWidth), calm: reduceMotion)
    }

    func keep(live: Set<Int>) {
        for id in histories.keys where !live.contains(id) {
            histories.removeValue(forKey: id)
            removeVisible(id)
        }
    }

    private func removeVisible(_ id: Int) {
        visibleNodes.removeValue(forKey: id)?.removeFromParent()
    }
}

private enum RocketWakeStyle {
    case standard, carpet, interceptor

    init(_ evolution: EvolutionID?) {
        self = switch evolution {
        case .carpet: .carpet
        case .skyguard: .interceptor
        default: .standard
        }
    }

    func pointLimit(reduceMotion: Bool) -> Int {
        switch self {
        case .standard: 18
        case .carpet: 12
        case .interceptor: reduceMotion ? 9 : 13
        }
    }

    var trailReach: CGFloat {
        switch self {
        case .standard: 61
        case .carpet: 48
        case .interceptor: 73
        }
    }

    var trailWidth: CGFloat { self == .interceptor ? 1.04 : 1.22 }
    var hot: UInt32 { self == .interceptor ? 0xEFFFFF : 0xFFF0C8 }
    var cool: UInt32 { self == .interceptor ? 0x4994FF : self == .carpet ? 0xFF6066 : 0xFF7739 }
    var flame: UInt32 {
        switch self {
        case .standard: 0xFF8A1F
        case .carpet: 0xFFBC1F
        case .interceptor: 0x29EEF5
        }
    }
}

private struct RocketTrailHistory {
    private struct Sample {
        let point: CGPoint
        let age: Double
    }

    private var previous: Sample?
    private var lastTick: Int?
    private var samples = [Sample]()

    mutating func record(_ nozzle: CGPoint, age: Double, ignition: Double, limit: Int, reach: CGFloat) -> [CGPoint] {
        var last = previous
        previous = Sample(point: nozzle, age: age)
        if let observed = last, age < observed.age - 1e-8
            || abs(nozzle.x - observed.point.x) + abs(nozzle.y - observed.point.y) > 60 {
            samples.removeAll(keepingCapacity: true)
            lastTick = nil
            last = nil
        }
        guard age >= ignition else { return [] }

        // Keep a simulation-time window independent of how often the scene renders.
        let tick = Int(((age - ignition) * 60 + 1e-8).rounded(.down))
        let firstObserved = last.map { max(0, Int((($0.age - ignition) * 60).rounded(.up))) } ?? tick
        let first = max(lastTick.map { $0 + 1 } ?? firstObserved, tick - limit + 1)
        if first <= tick {
            for index in first...tick {
                let sampleAge = ignition + Double(index) / 60
                let point: CGPoint
                if let last, age > last.age {
                    let fraction = CGFloat(min(1, max(0, (sampleAge - last.age) / (age - last.age))))
                    point = CGPoint(x: last.point.x + (nozzle.x - last.point.x) * fraction,
                                    y: last.point.y + (nozzle.y - last.point.y) * fraction)
                } else {
                    point = nozzle
                }
                samples.append(Sample(point: point, age: sampleAge))
            }
            lastTick = tick
        }
        if samples.count > limit { samples.removeFirst(samples.count - limit) }
        var points = [nozzle]
        var distance: CGFloat = 0
        var previousPoint = nozzle
        for sample in samples.reversed() where sample.age < age - 1e-8 {
            guard points.count < limit else { break }
            let dx = sample.point.x - previousPoint.x, dy = sample.point.y - previousPoint.y
            let span = hypot(dx, dy)
            guard span > 0 else { continue }
            if distance + span >= reach {
                let fraction = (reach - distance) / span
                points.append(CGPoint(x: previousPoint.x + dx * fraction, y: previousPoint.y + dy * fraction))
                break
            }
            points.append(sample.point)
            distance += span
            previousPoint = sample.point
        }
        return points
    }
}

@MainActor
private final class BattleRocketWakeNode: SKNode {
    private let flame = SKShapeNode()
    private let core = SKShapeNode()
    private let light = SKSpriteNode(texture: DetonationArt.bloom)
    private let plume = SKShapeNode()
    private let filament = SKShapeNode()

    init(style: RocketWakeStyle) {
        super.init()
        zPosition = 31.7
        light.color = .iskra(style.flame)
        light.blendMode = .add
        light.colorBlendFactor = 1
        light.zPosition = 0.01
        addChild(light)
        let diamond = CGMutablePath()
        diamond.addLines(between: [CGPoint(x: 0.02, y: -0.82), CGPoint(x: -0.30, y: -1.11),
                                   CGPoint(x: -1, y: 0), CGPoint(x: -0.30, y: 1.11),
                                   CGPoint(x: 0.02, y: 0.82)])
        diamond.closeSubpath()
        for (index, shape) in [plume, filament, flame, core].enumerated() {
            shape.lineWidth = 0
            shape.blendMode = .add
            shape.zPosition = 0.02 + CGFloat(index) * 0.01
            addChild(shape)
        }
        flame.path = diamond
        core.path = diamond
        plume.fillColor = .iskra(style.cool)
        filament.fillColor = .iskra(style.hot)
        flame.fillColor = .iskra(style.flame)
        core.fillColor = .white
        core.alpha = 0.95
    }

    required init?(coder: NSCoder) { return nil }

    func render(points: [CGPoint], heading: CGFloat, flameLength: CGFloat, flameWidth: CGFloat,
                trailWidth: CGFloat, calm: Bool) {
        guard let nozzle = points.first else { return }
        flame.position = nozzle
        core.position = nozzle
        flame.zRotation = heading
        core.zRotation = heading
        flame.xScale = flameLength
        flame.yScale = flameWidth
        core.xScale = flameLength * 0.65
        core.yScale = flameWidth * 0.61
        let travel = flameLength * 0.4
        light.position = CGPoint(x: nozzle.x - cos(heading) * travel, y: nozzle.y - sin(heading) * travel)
        light.size = CGSize(width: flameLength * 2.6, height: flameWidth * 12)
        light.zRotation = heading
        light.alpha = calm ? 0.34 : 0.91
        guard points.count > 1 else {
            plume.path = nil
            filament.path = nil
            return
        }
        // Two continuous ribbons share the *actual* curved flight path. A
        // width based on distance keeps the retarded tail narrow when a
        // missile turns; repeated ticks never create a knot at the nozzle.
        var length: CGFloat = 0
        for i in 1..<points.count {
            length += hypot(points[i].x - points[i-1].x, points[i].y - points[i-1].y)
        }
        guard length > 0.1 else {
            plume.path = nil
            filament.path = nil
            return
        }
        var side = [CGPoint]()
        side.reserveCapacity(points.count)
        var at: CGFloat = 0
        for i in points.indices {
            let a = points[max(0, i-1)], b = points[min(points.count-1, i+1)]
            if i > 0 { at += hypot(points[i].x-a.x, points[i].y-a.y) }
            let dx = a.x - b.x, dy = a.y - b.y
            let k = max(0, 1-at/length)
            let width = trailWidth * (0.32 + 1.38*k) * min(1, k*5)
            let inv = width / max(0.01, hypot(dx, dy))
            side.append(CGPoint(x: -dy * inv, y: dx * inv))
        }
        func ribbon(_ factor: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: nozzle.x + side[0].x * factor, y: nozzle.y + side[0].y * factor))
            for i in 1..<points.count {
                path.addLine(to: CGPoint(x: points[i].x + side[i].x * factor,
                                         y: points[i].y + side[i].y * factor))
            }
            for i in stride(from: points.count - 2, through: 0, by: -1) {
                path.addLine(to: CGPoint(x: points[i].x - side[i].x * factor,
                                         y: points[i].y - side[i].y * factor))
            }
            path.closeSubpath()
            return path
        }
        plume.path = ribbon(1)
        plume.alpha = calm ? 0.29 : 0.5
        filament.path = ribbon(0.38)
        filament.alpha = calm ? 0.38 : 0.69
    }
}

@MainActor
private final class BattleCoreShieldLinkNode: SKNode {
    private let groundScale: CGFloat
    private let line = SKShapeNode()
    private var lastLength: CGFloat?

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
        // Stretch the whole stroke after dashing, as the source does with its ground transform.
        yScale = groundScale
        line.lineWidth = 2
        line.strokeColor = .iskra(0x46E3FF)
        line.blendMode = .add
        addChild(line)
    }

    required init?(coder: NSCoder) { return nil }

    func apply(from pylon: CGPoint, to host: CGPoint, id: Int, time: Double, reduceMotion: Bool) {
        position = pylon
        let dx = host.x - pylon.x
        let dy = (host.y - pylon.y) / groundScale
        let length = hypot(dx, dy)
        line.zRotation = atan2(dy, dx)
        if length != lastLength {
            lastLength = length
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: length, y: 0))
            line.path = path.copy(dashingWithPhase: 0, lengths: [6, 5])
        }
        alpha = reduceMotion ? 0.35 : CGFloat(0.35 + sin(time * 9 + Double(id)) * 0.15)
    }
}

@MainActor
private final class BattleWebGlobNode: SKNode {
    private static let radius: CGFloat = 5
    private let casing = SKShapeNode()
    private let threads = SKShapeNode()

    init(layer: CGFloat) {
        super.init()
        let radius = Self.radius
        let diamond = CGMutablePath()
        diamond.addLines(between: [CGPoint(x: 0, y: radius), CGPoint(x: radius, y: 0),
                                   CGPoint(x: 0, y: -radius), CGPoint(x: -radius, y: 0)])
        diamond.closeSubpath()
        casing.path = diamond
        casing.strokeColor = .iskra(0x131221)
        casing.fillColor = .iskra(0x625976)
        casing.lineJoin = .round
        addChild(casing)

        let detail = CGMutablePath()
        detail.addPath(diamond)
        let span = radius * 0.62
        detail.move(to: CGPoint(x: -span, y: 0))
        detail.addLine(to: CGPoint(x: span, y: 0))
        detail.move(to: CGPoint(x: 0, y: -span))
        detail.addLine(to: CGPoint(x: 0, y: span))
        threads.path = detail
        threads.strokeColor = .iskra(0xF0E5FC)
        threads.lineJoin = .round
        threads.lineCap = .round
        threads.zPosition = 0.01
        addChild(threads)
        zPosition = layer
    }

    required init?(coder: NSCoder) { nil }

    func fit(cameraScale: CGFloat) {
        let scale = max(1, 3.2 * cameraScale / Self.radius)
        setScale(scale)
        let pixel = cameraScale / scale
        casing.lineWidth = 2.45 * pixel
        threads.lineWidth = 1.18 * pixel
    }
}

@MainActor
private final class OrbitalBossFitting: SKNode {
    private typealias Point = SIMD3<Double>

    private struct Face {
        let corners: [Point]
        let fill: UInt32
        var outline = true
    }

    private struct Pose: Equatable {
        let heading: Double
        let radius: Double
        let crouch: Double
        let port: CGPoint?
        let motion: LiveMeshPieceAnimation.Transform?
    }

    private let faces: [Face]
    private let shapes: [SKShapeNode]
    private let meshScale: Double
    private var lastPose: Pose?

    init(boss: BossID) {
        meshScale = boss == .warden ? 1.4 / 36 : 1.3 / 40
        faces = boss == .warden ? Self.wardenHousing() : Self.matriarchCollar()
        shapes = faces.map { face in
            let shape = SKShapeNode()
            shape.fillColor = .iskra(face.fill)
            shape.strokeColor = face.outline ? .iskra(0x9CAAB9) : .clear
            shape.lineWidth = face.outline ? 0.65 : 0
            shape.lineJoin = .round
            return shape
        }
        super.init()
        name = boss == .warden ? "orbital-warden-housing" : "orbital-matriarch-collar"
        for shape in shapes { addChild(shape) }
    }

    required init?(coder: NSCoder) { nil }

    func wreckPiece() -> BossWreckPiece? {
        guard !isHidden else { return nil }
        return BossWreckPiece.capturing(fills: shapes, strokes: Array(repeating: nil, count: shapes.count),
                                       origin: position, depth: zPosition, alpha: alpha)
    }

    func apply(heading: Double, radius: Double, crouch: Double, port: CGPoint?,
               motion: LiveMeshPieceAnimation.Transform? = nil) {
        let pose = Pose(heading: heading, radius: radius, crouch: crouch, port: port, motion: motion)
        guard pose != lastPose else { return }
        lastPose = pose
        let scale = meshScale * radius
        let yawSin = sin(heading), yawCos = cos(heading)
        let pitchSin = sin(0.42), pitchCos = cos(0.42)
        func project(_ local: Point) -> (point: CGPoint, depth: Double) {
            let x = local.x * yawSin + local.y * yawCos
            let y = -local.x * yawCos + local.y * yawSin
            let rotated = Point(x, y, local.z - crouch)
            let point = motion?.apply(rotated) ?? rotated
            return (CGPoint(x: point.x * scale, y: (point.y * pitchSin + point.z * pitchCos) * scale),
                    (-point.y * pitchCos + point.z * pitchSin) * scale)
        }
        let lens = project(Point(0, 26, 24)).point
        let offset = port.map { CGPoint(x: $0.x - lens.x, y: $0.y - lens.y) } ?? .zero
        for (face, shape) in zip(faces, shapes) {
            let vertices = face.corners.map(project)
            let points = vertices.map(\.point)
            var area: CGFloat = 0
            var previous = points[points.count - 1]
            for point in points {
                area += previous.x * point.y - point.x * previous.y
                previous = point
            }
            shape.isHidden = area <= 0.05
            guard !shape.isHidden else { continue }
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) })
            path.closeSubpath()
            shape.path = path
            shape.zPosition = vertices.reduce(0) { $0 + $1.depth } / Double(vertices.count) * 0.000002
        }
    }

    private static func wardenHousing() -> [Face] {
        var faces: [Face] = []
        for side in [-1.0, 1.0] {
            // Stacked side casings sit behind the shutters and leave the pulse lens unobstructed.
            let bottom = [Point(9, -15.5, 43), Point(20, -15.5, 43), Point(23, -8, 41),
                          Point(21, 7, 42), Point(10, 7, 45)].map { Point($0.x * side, $0.y, $0.z) }
            let top = [Point(9, -15.5, 55), Point(18, -15.5, 55), Point(23, -8, 52),
                       Point(20, 7, 50), Point(10, 7, 52)].map { Point($0.x * side, $0.y, $0.z) }
            let upper = side > 0 ? top : Array(top.reversed())
            let lower = side > 0 ? bottom : Array(bottom.reversed())
            faces.append(Face(corners: upper, fill: 0x626D7B))
            for index in upper.indices {
                let next = (index + 1) % upper.count
                faces.append(Face(corners: [lower[index], lower[next], upper[next], upper[index]], fill: 0x293544))
            }
        }
        return faces
    }

    private static func matriarchCollar() -> [Face] {
        func octagon(x: Double, y: Double, height: Double) -> [Point] {
            (0..<8).map { index in
                let angle = Double(index) * .pi / 4 + .pi / 8
                return Point(x * cos(angle), -18 + y * sin(angle), height)
            }
        }
        // The large rear collar surrounds the existing reactor. The aperture leaves its center uncovered.
        let base = octagon(x: 12, y: 12, height: 32)
        let outer = octagon(x: 15, y: 15, height: 37)
        let inner = octagon(x: 7.5, y: 7.5, height: 37)
        let mouth = octagon(x: 6, y: 6, height: 33)
        return outer.indices.flatMap { index in
            let next = (index + 1) % outer.count
            return [Face(corners: [base[index], base[next], outer[next], outer[index]], fill: 0x344351),
                    Face(corners: [outer[index], outer[next], inner[next], inner[index]], fill: 0x65727D, outline: false),
                    Face(corners: [inner[index], inner[next], mouth[next], mouth[index]], fill: 0x283541)]
        }
    }
}

@MainActor
private final class BattleGroundTrailNode: SKNode {
    struct Vent {
        let place: Vector2
        let id: Int
        let seconds: Double
    }

    private let groundScale: CGFloat
    private let fractures: Bool
    private let floor = SKShapeNode()
    private let keyline = SKShapeNode()
    private let edge = SKShapeNode()
    private var lastCenters = [Vector2]()
    private var lastRadius = 0.0
    private var lastQuiet = false

    init(groundScale: CGFloat, tint: UIColor, fractures: Bool) {
        self.groundScale = groundScale
        self.fractures = fractures
        super.init()
        floor.lineWidth = 0
        floor.fillColor = tint.withAlphaComponent(0.12)
        keyline.strokeColor = .iskra(0x141321)
        keyline.zPosition = BattleThreatLayer.boundary
        edge.strokeColor = tint
        edge.zPosition = BattleThreatLayer.boundary + BattleThreatLayer.detail
        bed.fillColor = .iskra(fractures ? 0x7C251C : 0x155435)
        bed.alpha = 0.72
        hot.fillColor = .iskra(fractures ? 0xFF6724 : 0x66D867)
        hot.alpha = 0.86
        core.fillColor = .iskra(fractures ? 0xFFE6A5 : 0xECFFBA)
        core.blendMode = .add
        for (i,node) in [bed,hot,core].enumerated() {
            node.lineWidth = 0
            node.zPosition = 1.10+CGFloat(i)*0.04
        }
        for layer in [floor,bed,hot,core,keyline,edge] { addChild(layer) }
    }

    required init?(coder: NSCoder) { return nil }

    // Three batched paths for a whole trail. Keep the outside exactly on
    // the contact boundary. The inner plates and cinders can cool, while
    // their still-dangerous edge remains visible to the last tick.
    private let bed = SKShapeNode()
    private let hot = SKShapeNode()
    private let core = SKShapeNode()

    private func drawVents(_ samples: [Vent], radius: Double, quiet: Bool) {
        let stain = CGMutablePath(), field = CGMutablePath(), light = CGMutablePath()
        for (index,v) in samples.enumerated() {
            guard let pulse = TrailHeat(remaining:v.seconds, id:v.id, heat:fractures, quiet:quiet) else { continue }
            let p = v.place
            let axis = 0.44 + sin(Double(v.id%691)*1.17)*0.36
            let c = cos(axis), s = sin(axis)
            // World-floor polygon with an optional small vertical flame.
            func point(_ x: Double, _ y: Double, _ rise: Double = 0) -> CGPoint {
                CGPoint(x:p.x+(x*c-y*s)*radius,
                        y:(p.y+(x*s+y*c)*radius)*Double(groundScale)+rise*radius)
            }
            func make(_ path: CGMutablePath, _ points: [CGPoint]) {
                path.addLines(between:points)
                path.closeSubpath()
            }
            let w = pulse.glow, h = pulse.lift * (fractures ? (1.42+0.49*sin(Double(v.id%183)*1.99)) : 1)
            if fractures {
                // Join only touching footprints. The incandescent current
                // breaks and cools inside the exact union of the hit circles.
                if index > 0 {
                    let prior = samples[index-1].place
                    let dx = p.x-prior.x, dy = p.y-prior.y
                    let length = hypot(dx,dy)
                    if length > 0.00001, length < radius*1.999 {
                        let cross = sqrt(max(0,1-pow(length/(2*radius),2)))
                        let thickness = min(radius*cross*0.56,length*0.28)
                        func seam(_ along:Double,_ side:Double) -> CGPoint {
                            let slip = side*thickness/length
                            let x = prior.x + dx*along - dy*slip
                            let y = prior.y + dy*along + dx*slip
                            return CGPoint(x:x,y:y*Double(groundScale))
                        }
                        let flip = v.id.isMultiple(of:2) ? 1.0:-1.0
                        let rock = sin(Double(v.id%697)*0.91)*0.24
                        let shift = rock + 0.14*flip
                        make(stain,[seam(0,-0.75),seam(0.52,rock-1),seam(1.02,-0.64),
                                    seam(1,0.81),seam(0.73,1-shift),seam(0.44,rock+1),seam(0,0.83)])
                        make(field,[seam(0,-0.43),seam(0.44,shift-0.44),seam(0.78,-0.51),
                                    seam(1,0.29),seam(0.61,shift+0.28),seam(0.32,0.46),seam(0,0.38)])
                        make(light,[seam(0.06,0),seam(0.54,shift-0.15*w),
                                    seam(0.88,0),seam(0.49,shift+0.22*w)])
                    }
                }
                // Dark broken forge crust at the impact point, under a
                // single stream of heat. Use a short upstroke and one cap.
                make(stain, [point(-0.74,0.12),point(-0.33,-0.43),point(0.39,-0.46),
                             point(0.73,0.01),point(0.34,0.44),point(-0.48,0.51)])
                make(field, [point(-0.58,0.18),point(-0.21,-0.26),point(0.54,-0.18),
                             point(0.22,0.20),point(-0.24,0.29)])
                let shift = sin(Double(v.id%337)*0.63)*0.21
                make(field, [point(-0.36,0),point(-0.21,0,h*0.49),point(-0.20,0,h),
                             point(0.13+shift,0,h*0.52),point(0.23,0,h*0.77),
                             point(0.31,0,h*0.21),point(0.24,-0.12),point(0.03,-0.19)])
                make(light, [point(-0.32*w,-0.06),point(-0.08,-0.11,h*0.62),
                             point(0.28*w,-0.13),point(0.12*w,-0.23)])
                if !quiet {
                    let a = pulse.bubble
                    let x = 0.41+shift+0.12*a, y = h+a*0.42
                    let scale = sin(.pi*a)*w
                    make(light, [point(x,0,y),point(x+0.042*scale,0,y+0.23*scale),
                                 point(x-0.058*scale,0,y+0.16*scale)])
                }
            } else {
                // A flat pool has a sodium-green meniscus and a single
                // rising bubble. It cannot be mistaken for a floating gem.
                make(stain,[point(-0.76,0.14),point(-0.43,-0.45),point(0.21,-0.61),
                            point(0.76,-0.16),point(0.55,0.43),point(-0.21,0.63)])
                make(field,[point(-0.66,0.14),point(-0.39,-0.38),point(0.21,-0.52),
                            point(0.61,-0.20),point(0.23,-0.26),point(-0.31,-0.20)])
                make(light,[point(-0.35,-0.30),point(-0.46,-0.12),point(-0.30,-0.19),
                            point(0.10*w,-0.29)])
                let b = pulse.bubble, r = (0.12+0.08*h)*sin(b * .pi)
                let bubble = point(0.17,0.04,b*h)
                let size = CGFloat(r*radius)
                field.addEllipse(in:CGRect(x:bubble.x-size,y:bubble.y-size*0.8,width:2*size,height:1.6*size))
                light.addEllipse(in:CGRect(x:bubble.x-size*0.5,y:bubble.y,width:size*0.64,height:size*0.49))
            }
        }
        bed.path = stain
        hot.path = field
        core.path = light
    }

    func apply(vents: [Vent], radius: Double, cameraScale: CGFloat, quiet: Bool) {
        keyline.lineWidth = 3.2 * cameraScale
        edge.lineWidth = 1.14 * cameraScale
        let centers = vents.map(\.place)
        let changed = centers != lastCenters || radius != lastRadius
        if !quiet || !lastQuiet || changed { drawVents(vents, radius:radius, quiet:quiet) }
        lastQuiet = quiet
        guard changed else { return }
        lastCenters = centers
        lastRadius = radius

        let fill = CGMutablePath(), outline = CGMutablePath()
        let reach = CGFloat(radius), depth = reach * groundScale, fullTurn = 2 * Double.pi
        for (index, center) in centers.enumerated() {
            let origin = CGPoint(x: center.x, y: CGFloat(center.y) * groundScale)
            fill.addEllipse(in: CGRect(x: origin.x - reach, y: origin.y - depth, width: 2 * reach, height: 2 * depth))
            let projection = CGAffineTransform(a: 1, b: 0, c: 0, d: groundScale, tx: origin.x, ty: origin.y)
            func expose(from a: Double, to b: Double) {
                guard b - a > 1e-6 else { return }
                outline.move(to: CGPoint(x: origin.x + reach * CGFloat(cos(a)), y: origin.y + depth * CGFloat(sin(a))))
                outline.addRelativeArc(center: .zero, radius: reach, startAngle: CGFloat(a), delta: CGFloat(b - a), transform: projection)
            }
            // Strokes follow only the exposed parts of each actual contact circle.
            var covered: [(start: Double, end: Double)] = []
            for (otherIndex, other) in centers.enumerated() where otherIndex != index {
                let dx = other.x - center.x, dy = other.y - center.y
                let distanceSquared = dx * dx + dy * dy
                if distanceSquared < 1e-12 {
                    if otherIndex < index {
                        covered = [(0, fullTurn)]
                        break
                    }
                    continue
                }
                guard distanceSquared < 4 * radius * radius else { continue }
                let half = acos(sqrt(distanceSquared) / (radius * 2))
                let start = (atan2(dy, dx) - half + fullTurn).truncatingRemainder(dividingBy: fullTurn)
                let end = start + 2 * half
                covered.append((start, min(end, fullTurn)))
                if end > fullTurn { covered.append((0, end - fullTurn)) }
            }
            var cursor = 0.0
            for interval in covered.sorted(by: { $0.start < $1.start }) {
                expose(from: cursor, to: interval.start)
                cursor = max(cursor, interval.end)
            }
            expose(from: cursor, to: fullTurn)
        }
        floor.path = fill
        keyline.path = outline
        edge.path = outline
    }
}

@MainActor
private final class BattleReaperGhostNode: SKNode {
    private let groundScale: CGFloat
    private let footprint = SKShapeNode()
    private let rimKeyline = SKShapeNode()
    private let rim = SKShapeNode()
    private let chevronKeyline = SKShapeNode()
    private let chevron = SKShapeNode()
    private var lastRadius: CGFloat?
    private var lastHeading: Double?

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
        footprint.lineWidth = 0
        footprint.fillColor = UIColor.iskra(0xED8CCD).withAlphaComponent(0.14)
        rimKeyline.strokeColor = .iskra(0x141321)
        rimKeyline.zPosition = BattleThreatLayer.boundary
        rim.strokeColor = .iskra(0xED8CCD)
        rim.zPosition = BattleThreatLayer.boundary + BattleThreatLayer.detail
        chevronKeyline.strokeColor = .iskra(0x141321)
        chevronKeyline.lineJoin = .round
        chevronKeyline.zPosition = BattleThreatLayer.boundary + 2 * BattleThreatLayer.detail
        chevron.strokeColor = .iskra(0xF3A5DB)
        chevron.lineJoin = .round
        chevron.zPosition = BattleThreatLayer.boundary + 3 * BattleThreatLayer.detail
        for layer in [footprint, rimKeyline, rim, chevronKeyline, chevron] { addChild(layer) }
    }

    required init?(coder: NSCoder) { return nil }

    func apply(radius: CGFloat, heading: Double, cameraScale: CGFloat) {
        rimKeyline.lineWidth = 3.9 * cameraScale
        rim.lineWidth = 1.7 * cameraScale
        chevronKeyline.lineWidth = 4 * cameraScale
        chevron.lineWidth = 1.8 * cameraScale
        if lastRadius != radius {
            let depth = radius * groundScale
            let outline = CGPath(ellipseIn: CGRect(x: -radius, y: -depth, width: radius * 2, height: depth * 2), transform: nil)
            footprint.path = outline
            rimKeyline.path = outline
            rim.path = outline
        }
        if lastRadius != radius || lastHeading != heading {
            let x = cos(heading) * radius, y = sin(heading) * radius
            func point(_ travel: CGFloat, _ across: CGFloat) -> CGPoint {
                CGPoint(x: x * travel - y * across, y: (y * travel + x * across) * groundScale)
            }
            let arrow = CGMutablePath()
            arrow.addLines(between: [point(-0.34, 0.30), point(0.36, 0), point(-0.34, -0.30)])
            chevronKeyline.path = arrow
            chevron.path = arrow
        }
        lastRadius = radius
        lastHeading = heading
    }
}

@MainActor
private final class BattleDockkeeperGateNode: SKNode {
    private struct Layout: Equatable {
        let halfWidth: CGFloat
        let halfDepth: CGFloat
        let contact: CGFloat
        let state: DockkeeperShutterState
        let pixel: CGFloat
    }

    private let groundScale: CGFloat
    private let floor = SKShapeNode()
    private let hatch = SKShapeNode()
    private let keyline = SKShapeNode()
    private let edge = SKShapeNode()
    private var lastLayout: Layout?

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
        floor.lineWidth = 0
        hatch.lineWidth = 0
        hatch.zPosition = 0.1
        for layer in [floor, hatch, keyline, edge] { addChild(layer) }
    }

    required init?(coder: NSCoder) { return nil }

    func apply(_ lane: DockkeeperShutterLaneState, contact: CGFloat, cameraScale: CGFloat) {
        let pixel = BattleWarningNode.strokeScale(for: cameraScale)
        let layout = Layout(halfWidth: CGFloat(lane.halfWidth), halfDepth: CGFloat(lane.halfDepth),
                            contact: contact, state: lane.state, pixel: pixel)
        let open = layout.state == .open, warning = layout.state == .warning
        keyline.lineWidth = (open ? 5 : 4.5) * cameraScale
        edge.lineWidth = (open ? 2.4 : 2.2) * cameraScale
        guard layout != lastLayout else { return }
        lastLayout = layout
        keyline.zPosition = open ? BattleThreatLayer.shelter : BattleThreatLayer.boundary
        edge.zPosition = keyline.zPosition + BattleThreatLayer.detail

        let width = layout.halfWidth + contact, depth = layout.halfDepth + contact
        let height = depth * groundScale
        let bounds = CGRect(x: -width, y: -height, width: 2 * width, height: 2 * height)
        // Contact expands the axis-aligned rectangle by the player's collision radius before projection.
        let footprint = CGPath(roundedRect: bounds, cornerWidth: contact,
                               cornerHeight: contact * groundScale, transform: nil)
        let tint = UIColor.iskra(open ? 0x8CEBF0 : warning ? 0xFFC777 : 0xFF707B)
        floor.path = footprint
        floor.fillColor = tint.withAlphaComponent(open ? 0.07 : warning ? 0.14 : 0.25)
        if open {
            let arrow = CGMutablePath()
            let rise = 7 * pixel * groundScale
            arrow.addLines(between: [CGPoint(x: -9 * pixel, y: -rise), CGPoint(x: 0, y: rise),
                                     CGPoint(x: 9 * pixel, y: -rise)])
            edge.path = arrow
            hatch.path = nil
        } else {
            let stripes = CGMutablePath()
            for x in stride(from: -width - depth * 1.4, to: width + depth * 1.4, by: 16) {
                stripes.addLines(between: [CGPoint(x: x - depth * 0.65, y: -height),
                                           CGPoint(x: x + depth * 0.65, y: height)])
            }
            let strokes = stripes.copy(strokingWithWidth: 3.4 * pixel, lineCap: .butt, lineJoin: .round, miterLimit: 2)
            hatch.path = strokes.intersection(footprint)
            hatch.fillColor = tint.withAlphaComponent(warning ? 0.32 : 0.62)
            edge.path = warning ? footprint.copy(dashingWithPhase: 0, lengths: [9 * pixel, 6 * pixel]) : footprint
        }
        keyline.path = edge.path
        keyline.strokeColor = .iskra(open ? 0x091720 : 0x190E16)
        edge.strokeColor = tint
    }
}

@MainActor
private final class BattleWarningNode: SKNode {
    @MainActor
    private struct TwinWeaponLayers {
        let glow = SKSpriteNode(texture:BattleArmoryPresentation.cryoLightTexture)
        let socket = SKSpriteNode(texture:DetonationArt.bloom)
        let frost = SKSpriteNode(texture:DetonationArt.bloom)
        let casing = SKShapeNode()
        let facets = SKShapeNode()
        let core = SKShapeNode()
        let impact = SKShapeNode()

        var all: [SKNode] { [glow,socket,frost,casing,facets,core,impact] }

        init() {
            for node in [glow,socket,frost] {
                node.colorBlendFactor = 1
                node.color = .iskra(0x5DDFFF)
                node.blendMode = .add
            }
            for node in [casing,facets,core,impact] {
                node.lineWidth = 0
                node.blendMode = .add
            }
            core.lineCap = .round
            core.strokeColor = .white
            core.fillColor = .clear
            casing.fillColor = UIColor.iskra(0x39BFFF).withAlphaComponent(0.82)
            facets.fillColor = UIColor.iskra(0xA6FAFF).withAlphaComponent(0.92)
            impact.fillColor = UIColor.iskra(0xC5F5FF)
        }
    }

    private let groundScale: CGFloat
    private let coldHammer: Bool
    private let hammerCharge: Bool
    private let footprint = SKShapeNode()
    private let countdown = SKShapeNode()
    private let keyline = SKShapeNode()
    private let edge = SKShapeNode()
    private let interiorMarks = SKShapeNode()
    private var rotorStrike: DetonationArt?
    private var twinWeaponLayers: TwinWeaponLayers?
    private var twinFlame: FlameStreamArt?
    var twinLayer: CGFloat = BattleThreatLayer.twinStream {
        didSet {
            twinFlame?.zPosition = twinLayer
            if let layers = twinWeaponLayers {
                for (i, layer) in layers.all.enumerated() {
                    layer.zPosition = twinLayer + CGFloat(i)*BattleThreatLayer.detail*0.28
                }
            }
        }
    }
    private var lastState: TelegraphState?
    private var lastCameraScale: CGFloat?
    private var lastReducedMotion = false
    private var lastStrokeScale: CGFloat?
    private var lastWebGlobLanding = false
    private var lastCoreSweepOptics = false
    private var lastRaidEntry = false
    private var lastSluicePulse: Double?
    private enum CountdownShape: Equatable {
        case disk(Double)
        case notches(Int)
    }
    private var countdownShape: CountdownShape?
    private var safe = false

    var marksDangerOrShelter: Bool { edge.zPosition >= BattleThreatLayer.boundary }

    init(groundScale: CGFloat, coldHammer: Bool = false, hammerCharge: Bool = false) {
        self.groundScale = groundScale
        self.coldHammer = coldHammer
        self.hammerCharge = hammerCharge
        super.init()
        footprint.lineWidth = 0
        countdown.lineWidth = 0
        countdown.zPosition = 0.5
        countdown.isHidden = true
        keyline.strokeColor = UIColor.iskra(0x141321).withAlphaComponent(0.66)
        keyline.lineJoin = .round
        edge.lineJoin = .round
        interiorMarks.lineJoin = .round
        addChild(footprint)
        addChild(countdown)
        addChild(keyline)
        addChild(edge)
        addChild(interiorMarks)
    }

    required init?(coder: NSCoder) { return nil }

    static func strokeScale(for cameraScale: CGFloat) -> CGFloat { (cameraScale * 32).rounded() / 32 }

    static func isHammerCharge(_ state: TelegraphState, in snapshot: BattleSnapshot) -> Bool {
        guard state.kind == .attack, case .lane = state.shape, snapshot.bossPose?.boss == .hammer,
              snapshot.bossPose?.variant == nil else { return false }
        // Ordinary chargers share this cue but use their actor ID. Boss attacks own a warning ID.
        return !snapshot.enemies.contains { $0.id == state.id }
    }

    // Both phases share the same ground projection. The broad striking face splits
    // the floor into four broken seams, the ice chisel leaves six straight facets.
    private func hammerMarks(radius: CGFloat, struck: Bool) -> CGPath {
        let marks = CGMutablePath()
        let count = coldHammer ? 6 : 4
        for index in 0..<count {
            let angle = (coldHammer ? 0 : CGFloat.pi / 6) + CGFloat(index) * 2 * .pi / CGFloat(count)
            let dx = cos(angle), dy = sin(angle)
            func point(_ forward: CGFloat, _ side: CGFloat) -> CGPoint {
                CGPoint(x: (dx * forward - dy * side) * radius,
                        y: (dy * forward + dx * side) * radius * groundScale)
            }
            if !struck {
                marks.addLines(between: [point(0.78, -0.13), point(0.90, 0), point(0.78, 0.13)])
            } else if coldHammer {
                marks.addLines(between: [point(0.10, 0), point(0.41, -0.058),
                                         point(index.isMultiple(of: 2) ? 0.86 : 0.66, 0), point(0.41, 0.038)])
                marks.closeSubpath()
            } else {
                let tip: CGFloat = index.isMultiple(of: 2) ? 0.86 : 0.72
                marks.addLines(between: [point(0.08, -0.04), point(0.33, 0.035), point(0.52, -0.11),
                                         point(tip, 0.045), point(0.54, -0.04), point(0.35, 0.15)])
                marks.closeSubpath()
            }
        }
        return marks
    }

    static func usesHiveGlyph(_ state: TelegraphState) -> Bool {
        guard case .lane = state.shape else { return false }
        return state.kind == .hiveHatch || state.kind == .hiveFire
    }

    static func intersects(_ shape: TelegraphShape, viewport: CGRect, groundScale: CGFloat, lift: CGFloat = 0) -> Bool {
        let start: Vector2
        let end: Vector2
        let extent: CGFloat
        switch shape {
        case .lane(let a, let b, let width):
            (start, end, extent) = (a, b, CGFloat(abs(width) / 2))
        case .fan(let a, let b, let nearWidth, let farWidth):
            (start, end, extent) = (a, b, CGFloat(max(abs(nearWidth), abs(farWidth)) / 2))
        case .circle(let center, let radius), .safe(let center, let radius),
             .ring(let center, _, let radius), .cross(let center, let radius, _):
            (start, end, extent) = (center, center, CGFloat(abs(radius)))
        }
        let projectedExtent = extent * groundScale
        return CGFloat(min(start.x, end.x)) - extent <= viewport.maxX
            && CGFloat(max(start.x, end.x)) + extent >= viewport.minX
            && CGFloat(min(start.y, end.y)) * groundScale - projectedExtent <= viewport.maxY
            && CGFloat(max(start.y, end.y)) * groundScale + projectedExtent + lift >= viewport.minY
    }

    func apply(_ state: TelegraphState, cameraScale: CGFloat, reduceMotion: Bool,
               webGlobLanding: Bool = false, coreSweepOptics: Bool = false, raidEntry: Bool = false,
               sluicePulse: Double? = nil) {
        guard state != lastState || cameraScale != lastCameraScale || reduceMotion != lastReducedMotion
                || webGlobLanding != lastWebGlobLanding || coreSweepOptics != lastCoreSweepOptics
                || raidEntry != lastRaidEntry || sluicePulse != lastSluicePulse else { return }
        let strokeScale = Self.strokeScale(for: cameraScale)
        let signatureShutter = state.kind == .shutter && state.isActive && state.activeTimeRemaining != nil
        let predictiveSight = state.kind == .hiveReaperSight
        rotorStrike?.isHidden = true
        let hammerFracture = state.kind == .hammerFissure && state.isActive
        let twinWeapon = state.kind == .twinFlame || state.kind == .twinCryo
        let workshopThreat = twinWeapon || state.kind == .breakerStrike
        // Dash lengths need only update at perceptibly different scales during the reveal.
        let rebuildOutline = state.vanguard != lastState?.vanguard || state.shape != lastState?.shape || state.isActive != lastState?.isActive || state.kind != lastState?.kind
            || strokeScale != lastStrokeScale || webGlobLanding != lastWebGlobLanding || coreSweepOptics != lastCoreSweepOptics
            || raidEntry != lastRaidEntry
        lastState = state
        lastCameraScale = cameraScale
        lastReducedMotion = reduceMotion
        lastWebGlobLanding = webGlobLanding
        lastCoreSweepOptics = coreSweepOptics
        lastRaidEntry = raidEntry
        lastSluicePulse = sluicePulse
        renderTwinWeapon(state, cameraScale: cameraScale, reduceMotion: reduceMotion)
        if Self.usesHiveGlyph(state), case let .lane(start, end, span) = state.shape {
            let hatch = state.kind == .hiveHatch
            if rebuildOutline {
                lastStrokeScale = strokeScale
                let path = hiveGlyph(from: start, toward: end, pixel: strokeScale, hatch: hatch)
                keyline.path = path
                edge.path = path
                placeBorders(for: state.kind, shelter: false)
                footprint.path = nil
                countdown.isHidden = true
                countdownShape = nil
                interiorMarks.path = nil
            }
            let width: CGFloat = hatch ? 1.65 : CGFloat(min(2, max(1.45, span)))
            edge.strokeColor = .iskra(0xFFD08A)
            edge.lineWidth = width * cameraScale
            keyline.lineWidth = (width + 2.2) * cameraScale
            edge.alpha = 1
            keyline.alpha = 1
            return
        }
        if rebuildOutline {
            lastStrokeScale = strokeScale
            let shape = CGMutablePath()
            var shelter: CGPath?
            safe = false
            interiorMarks.path = nil
            switch state.shape {
            case let .circle(center, radius):
                if state.kind == .support || state.kind == .brood {
                    addBeacon(shape, center: center, radius: radius)
                    interiorMarks.path = beaconMark(at: project(center), scale: strokeScale)
                } else {
                    shape.addEllipse(in: circle(center, radius))
                    if webGlobLanding {
                        let glyph = CGMutablePath()
                        addBeacon(glyph, center: center, radius: Double(6 * strokeScale))
                        interiorMarks.path = glyph
                    } else if state.kind == .waterBasin && state.isActive {
                        interiorMarks.path = inwardArrows(around: center, reach: radius * 0.67, scale: strokeScale)
                    } else if state.kind == .hammerFissure {
                        interiorMarks.name = hammerFracture ? "hammer-split" : "hammer-windup"
                        interiorMarks.path = hammerMarks(radius: CGFloat(radius), struck: hammerFracture)
                        interiorMarks.position = project(center)
                    }
                }
            case let .ring(center, inner, outer):
                addRingContour(shape, around: center, radius: outer, reverse: false)
                if inner > 0 { addRingContour(shape, around: center, radius: inner, reverse: true) }
            case let .fan(start, end, nearWidth, farWidth):
                addLane(shape, start: start, end: end, nearWidth: nearWidth, farWidth: farWidth)
                if twinWeapon {
                    name = "workshop-warning-\(state.kind.rawValue)"
                    if !state.isActive {
                        interiorMarks.path = workshopLaneLead(from: start, to: end, scale: strokeScale)
                    }
                }
            case let .lane(start, end, width):
                if state.kind == .needle || state.kind == .repair || state.kind == .variantBlink {
                    shape.move(to: project(start))
                    shape.addLine(to: project(end))
                } else {
                    addLane(shape, start: start, end: end, nearWidth: width, farWidth: width)
                    if state.kind == .airRaid {
                        if raidEntry { interiorMarks.path = airRaidEntry(from: start, to: end, scale: strokeScale) }
                    } else if hammerCharge {
                        interiorMarks.name = "hammer-charge"
                        interiorMarks.path = hammerLane(from: start, to: end, width: width, scale: strokeScale)
                    } else if workshopThreat {
                        name = "workshop-warning-\(state.kind.rawValue)"
                        if !state.isActive {
                            interiorMarks.path = workshopLaneLead(from: start, to: end, scale: strokeScale)
                        }
                    } else if signatureShutter {
                        interiorMarks.path = shutterBars(from: start, to: end, width: width, pixel: strokeScale)
                    } else if !coreSweepOptics && (!state.isActive || (state.kind != .liveRail && state.kind != .cryoField)) {
                        interiorMarks.path = laneIndicators(start: start, end: end, width: width, active: state.isActive, scale: strokeScale)
                    }
                }
            case let .cross(center, reach, width):
                addCross(shape, center: center, reach: CGFloat(reach), halfWidth: CGFloat(width / 2))
            case let .safe(center, radius):
                safe = true
                shape.addEllipse(in: circle(center, radius))
                shelter = shelterContour(around: center, radius: radius, scale: strokeScale)
            }
            footprint.path = shape
            let solid = state.isActive || state.kind == .needle
            let dash: CGFloat = predictiveSight ? 5 : 6
            let border = shelter ?? (solid ? shape : shape.copy(dashingWithPhase: 0, lengths: [dash * strokeScale, 4 * strokeScale]))
            let outline = CGMutablePath()
            outline.addPath(border)
            let decorativeMarks = signatureShutter || state.kind == .hammerFissure
            if !decorativeMarks, let marks = interiorMarks.path { outline.addPath(marks) }
            keyline.path = outline
            edge.path = border

            footprint.zPosition = safe ? 1 : 0
            placeBorders(for: state.kind, shelter: safe)
            if decorativeMarks { interiorMarks.zPosition = 1 }
        }
        let weight: CGFloat = webGlobLanding ? 1.5 : safe ? 1.7 : state.isActive ? 2 : predictiveSight ? 1.6 : 1.65
        let width: CGFloat = state.kind == .needle ? 1.10 : weight
        keyline.lineWidth = (width + 1.5) * cameraScale
        edge.lineWidth = width * cameraScale
        interiorMarks.lineWidth = (signatureShutter ? 1.35 : webGlobLanding ? 1.2 : 1.45) * cameraScale
        let tint: UIColor
        if webGlobLanding {
            tint = .iskra(0xEEE5FA)
        } else if safe {
            tint = .iskra(0x95F6E5)
        } else {
            tint = switch state.kind {
            case .attack where hammerCharge && coldHammer: .iskra(state.isActive ? 0xDEFDFF : 0x91E6FF)
            case .attack: .iskra(state.isActive ? 0xFFAE98 : 0xFFD08A)
            case .hammerFissure: .iskra(coldHammer ? 0x91E6FF : 0xFFAE63)
            case .hotTrack: .iskra(0xFFAE63)
            case .hammerBay: .iskra(0xFFCD83)
            case .cryoField: .iskra(state.isActive ? 0xBDFAFF : 0x7EDDF8)
            case .waterBasin: .iskra(0x71E6DB)
            case .brood, .support: .iskra(0x8FEDFF)
            case .liveRail: .iskra(0xFFC080)
            case .hotSeam: .iskra(state.isActive ? 0xFF8E69 : 0xFFAC63)
            case .hiveFire, .hiveHatch: .iskra(state.isActive ? 0xFFE581 : 0xFFD23F)
            case .hiveReaperSight: .iskra(0xA5BACA)
            case .twinFlame: .iskra(state.isActive ? 0xFFAD62 : 0xFFC288)
            case .twinCryo: .iskra(state.isActive ? 0xACF1FF : 0x8ADCF4)
            case .breakerStrike: .iskra(state.isActive ? 0xFF9C91 : 0xFFC096)
            case .web: .iskra(state.isActive ? 0xF0C5FD : 0xBA8CE4)
            case .gravityWell: .iskra(state.isActive ? 0xD3D7FF : 0x9DABFE)
            case .shutter: .iskra(signatureShutter ? 0xC8A9FF : state.isActive ? 0xFFBC89 : 0xFFD895)
            case .airRaid: .iskra(state.isActive ? 0xFFCDD4 : 0xFF9F9F)
            case .acid: .iskra(state.isActive ? 0xFFD1DD : 0xFF89AF)
            case .tunnelEaterAcid: .iskra(0x8DFF6A)
            case .coreRay: .iskra(state.isActive ? 0xFFE0EC : 0xFFADBF)
            case .needle: .iskra(0xFFD0EC)
            case .detonation: .iskra(state.isActive ? 0xFF845A : 0xFF5555)
            case .repair: .iskra(0x5DFF9B)
            case .bossArrival: .iskra(0xFFBD74)
            case .variantIce: .iskra(0x7FD8FF)
            case .variantAcid: .iskra(0x7DFF3A)
            case .variantShield: .iskra(0xFFE680)
            case .variantBlink: .iskra(0xB56BFF)
            case .variantVolatile: .iskra(state.isActive ? 0xFF8A1F : 0xFFD08A)
            @unknown default: .iskra(state.isActive ? 0xFFAE98 : 0xFFD08A)
            }
        }
        let urgency = reduceMotion ? 0.5 : CGFloat(min(1, max(0, state.progress)))
        if reduceMotion, !state.isActive, state.progress < 1,
           let anchor = notchAnchor(for: state, pixel: strokeScale) {
            // Use each warning's own clock, including the staggered impacts of Hammer's fissures.
            let count = 3 - Int(max(0, state.progress) * 3)
            if countdownShape != .notches(count) {
                let path = CGMutablePath()
                for index in 0..<count {
                    let x = CGFloat(index - 1) * 6
                    // Slanted floor hashes keep the two remaining marks distinct from pause.
                    path.addLines(between: [CGPoint(x: x - 3, y: -4), CGPoint(x: x, y: -4),
                                            CGPoint(x: x + 3, y: 4), CGPoint(x: x, y: 4)])
                    path.closeSubpath()
                }
                countdown.path = path
                countdownShape = .notches(count)
            }
            countdown.position = anchor
            countdown.xScale = strokeScale
            countdown.yScale = strokeScale * groundScale
            countdown.zPosition = BattleThreatLayer.boundary - BattleThreatLayer.detail
            countdown.isHidden = false
            countdown.fillColor = tint
        } else if !reduceMotion, !state.isActive, urgency > 0, state.kind == .attack || predictiveSight,
           case let .circle(center, radius) = state.shape {
            if countdownShape != .disk(radius) {
                countdown.path = CGPath(ellipseIn: circle(.zero, radius), transform: nil)
                countdownShape = .disk(radius)
            }
            countdown.position = project(center)
            countdown.setScale(urgency)
            countdown.zPosition = 0.5
            countdown.isHidden = false
            countdown.fillColor = tint.withAlphaComponent(0.12)
        } else {
            countdown.isHidden = true
        }
        if state.isEliteBurst, case let .circle(center, radius) = state.shape {
            let at = project(center)
            let armed = UIColor.iskra(0xff6742)
            let t = CGFloat(max(0,min(1,state.progress)))
            // The outer edge is the damage radius. A three-part fuse
            // closes in on the same core that was visible on the officer.
            countdown.isHidden = true
            edge.strokeColor = state.isActive ? UIColor.iskra(0xffbd86) : armed
            edge.lineWidth = strokeScale * (1.13+0.47*t)
            if state.isActive {
                let impact = rotorStrike ?? DetonationArt()
                if rotorStrike == nil {
                    rotorStrike = impact
                    impact.zPosition = 0.18
                    addChild(impact)
                }
                let age = t
                impact.sample(.grenade,at:at,radius:CGFloat(radius),floor:groundScale,life:age,
                              seed:state.id,angle:0,quiet:reduceMotion,crowded:false,exposure:0.91)
                footprint.fillColor = armed.withAlphaComponent((1-age)*0.23)
                interiorMarks.path = nil
            } else {
                footprint.fillColor = armed.withAlphaComponent(0.055+0.065*t)
                let fuse = CGMutablePath()
                let distance = reduceMotion ? 0.51 : max(0.08,0.82*(1-t*t))
                let r = CGFloat(radius)*distance
                for part in 0..<3 {
                    let mid = CGFloat(part)*2*CGFloat.pi/3-CGFloat.pi/2
                    for i in 0...12 {
                        let theta = mid + (CGFloat(i)/12-0.5)*1.46
                        let p = CGPoint(x:at.x+cos(theta)*r,y:at.y+sin(theta)*r*groundScale)
                        if i==0 { fuse.move(to:p) } else { fuse.addLine(to:p) }
                    }
                }
                interiorMarks.path = fuse
                interiorMarks.lineWidth = (1.08+0.64*t)*strokeScale
                interiorMarks.strokeColor = UIColor.iskra(0xffcd87).withAlphaComponent(0.54+0.40*t)
            }
            return
        }
        if state.vanguard == .rotor, case let .circle(center, radius) = state.shape {
            let at = project(center)
            let t = min(1, max(0, CGFloat(state.progress)))
            let rose = UIColor.iskra(0xFF427B)
            let white = UIColor.iskra(0xFFE6FA)
            keyline.alpha = state.isActive ? 0.26 : 0.82
            edge.strokeColor = state.isActive ? white.withAlphaComponent(1-t) : rose
            edge.lineWidth = strokeScale * (state.isActive ? 1.65 : 1.23)
            footprint.fillColor = rose.withAlphaComponent(state.isActive ? 0.21*(1-t) : 0.066+0.078*t)
            if state.isActive {
                let impact = rotorStrike ?? DetonationArt()
                if rotorStrike == nil {
                    rotorStrike = impact
                    impact.zPosition = 0.18
                    addChild(impact)
                }
                impact.sample(.electric, at: at, radius: CGFloat(radius), floor: groundScale,
                              life: t, seed: state.id, angle: 0, quiet: reduceMotion, crowded: false,
                              exposure: 0.88, wave: false)
                if !reduceMotion {
                    let forks = CGMutablePath()
                    for i in 0..<5 {
                        let theta = CGFloat(i)*1.256637 + CGFloat(state.id % 17)*0.371
                        let r = CGFloat(radius) * (i.isMultiple(of:2) ? 0.74 : 0.89)
                        let end = CGPoint(x: at.x + r*cos(theta), y: at.y + r*sin(theta)*groundScale)
                        let arc = DischargeArt(start: at, end: end, seed: state.id &+ i, progress: t,
                                               strength: 0.64, quiet: false, crowded: true)
                        if !arc.conductor.isEmpty { forks.addLines(between: arc.conductor) }
                    }
                    interiorMarks.path = forks
                    interiorMarks.strokeColor = white.withAlphaComponent(0.94*(1-t))
                    interiorMarks.lineWidth = strokeScale * max(0.75, 1.34-t)
                } else { interiorMarks.path = nil }
            } else if !reduceMotion {
                // One smooth, projected ring closes on the exact landing
                // point. The outer contour keeps the actual damage radius.
                let r = radius * Double(0.05 + 0.87 * (1-t))
                interiorMarks.path = CGPath(ellipseIn: circle(center, r), transform: nil)
                interiorMarks.strokeColor = white.withAlphaComponent(0.24 + 0.67*t)
                interiorMarks.lineWidth = strokeScale * (0.89 + 0.48*t)
            } else { interiorMarks.path = nil }
            return
        }
        if state.kind == .needle, case let .lane(start,end,_) = state.shape {
            // Fixed rose line = lane. Hot tracer = time to fire. All
            // three strokes stay below the actors, including a twin lane.
            let fork = state.vanguard == .fork
            footprint.fillColor = .clear
            keyline.alpha = 0.67
            edge.lineWidth = (fork ? 1.38 : 0.94) * cameraScale
            edge.strokeColor = UIColor.iskra(0xff657c).withAlphaComponent(0.47 + urgency * 0.45)
            interiorMarks.path = needlePrimer(start:start, end:end, scale:strokeScale,
                                              at:reduceMotion ? 1 : urgency, fork:fork)
            interiorMarks.lineWidth = (fork ? 1.74 : 1.35) * cameraScale
            interiorMarks.strokeColor = UIColor.iskra(0xffdfd4).withAlphaComponent(0.78+urgency*0.21)
            return
        }
        if state.kind == .repair {
            footprint.fillColor = .clear
            keyline.alpha = 0
            edge.strokeColor = tint.withAlphaComponent(1 - urgency * 0.85)
            return
        }
        if state.kind == .variantAcid {
            let remaining = CGFloat(max(0, min(1, state.progress)))
            footprint.fillColor = tint.withAlphaComponent(0.20 * remaining)
            edge.strokeColor = tint.withAlphaComponent(0.7 * remaining)
            keyline.alpha = remaining
            return
        }
        if state.kind == .variantBlink || state.kind == .variantIce || state.kind == .variantShield
            || state.kind == .variantVolatile && state.isActive {
            let fade = 1 - CGFloat(max(0, min(1, state.progress)))
            footprint.fillColor = tint.withAlphaComponent(0.12 * fade)
            edge.strokeColor = tint.withAlphaComponent(fade)
            keyline.alpha = 0
            return
        }
        keyline.alpha = 1
        if let sluicePulse {
            let strength = reduceMotion ? 0.5 : state.isActive ? CGFloat(sluicePulse) : urgency
            let fill = UIColor.iskra(state.isActive ? 0x6FD9E8 : 0xFF9C52)
            let outline = UIColor.iskra(state.isActive ? 0xA4F5EF : 0xFFD08A)
            footprint.fillColor = fill.withAlphaComponent((state.isActive ? 0.22 : 0.10) + 0.09 * strength)
            edge.strokeColor = outline
            interiorMarks.strokeColor = outline
            return
        }
        if coreSweepOptics {
            footprint.fillColor = .clear
            keyline.alpha = 0.58
            edge.strokeColor = tint.withAlphaComponent(0.62)
            return
        }
        if predictiveSight {
            footprint.fillColor = tint.withAlphaComponent(state.isActive ? 0.23 : 0.08 + urgency * 0.10)
            edge.strokeColor = tint
            return
        }
        if signatureShutter {
            footprint.fillColor = tint.withAlphaComponent(0.31)
            edge.strokeColor = tint
            interiorMarks.strokeColor = tint.withAlphaComponent(0.62)
            return
        }
        if hammerCharge {
            footprint.fillColor = tint.withAlphaComponent(state.isActive ? 0.26 : 0.10 + 0.12 * urgency)
            edge.strokeColor = tint.withAlphaComponent(state.isActive ? 1 : 0.76 + 0.24 * urgency)
            interiorMarks.strokeColor = tint.withAlphaComponent(state.isActive ? 1 : 0.55 + 0.45 * urgency)
            return
        }
        if state.kind == .hammerFissure {
            // Each circle has its own time to impact. Only the four/six interior
            // marks advance, leaving the true contact radius fixed at all times.
            let progress = CGFloat(min(1, max(0, state.progress)))
            let scale: CGFloat = hammerFracture || reduceMotion ? 1 : 0.38 + 0.62 * progress * progress
            interiorMarks.setScale(scale)
            interiorMarks.lineWidth = (hammerFracture ? 1 : 1.65) * cameraScale / scale
            interiorMarks.fillColor = hammerFracture ? .iskra(coldHammer ? 0x429DC9 : 0xF46932) : .clear
            interiorMarks.strokeColor = hammerFracture ? .iskra(coldHammer ? 0xDEFDFF : 0xFFE1A8)
                : tint.withAlphaComponent(0.34 + 0.66 * progress)
            footprint.fillColor = tint.withAlphaComponent(hammerFracture ? 0.20 : 0.08 + 0.09 * progress)
            edge.strokeColor = tint.withAlphaComponent(hammerFracture ? 1 : 0.68 + 0.32 * progress)
            return
        }
        if state.kind == .gravityWell, state.isActive, let remaining = state.activeTimeRemaining,
           case .circle(let center, let radius) = state.shape {
            let strength = CGFloat(0.45 + 0.55 * min(1, max(0, remaining) / 0.24))
            let reach = radius * (reduceMotion ? 0.67 : 0.62 + 0.06 * sin(remaining * 5))
            let accent = UIColor.iskra(0x91B9FF)
            let arrows = inwardArrows(around: center, reach: reach, scale: strokeScale)
            let outline = CGMutablePath()
            if let border = edge.path { outline.addPath(border) }
            outline.addPath(arrows)
            interiorMarks.path = arrows
            interiorMarks.lineWidth = 1.6 * cameraScale
            interiorMarks.strokeColor = accent.withAlphaComponent(strength)
            keyline.path = outline
            keyline.alpha = strength
            edge.strokeColor = accent.withAlphaComponent(strength)
            footprint.fillColor = accent.withAlphaComponent(0.23 * strength)
            return
        }
        if webGlobLanding {
            footprint.fillColor = .clear
            edge.strokeColor = tint
            interiorMarks.strokeColor = tint
            return
        }
        if workshopThreat {
            if state.kind == .twinFlame, state.isActive, case let .fan(a,b,near,far) = state.shape {
                let dx = b.x-a.x, dy = b.y-a.y
                let t = WorkshopTwinWeapon.flame.heatedFraction(range:hypot(dx,dy),progress:state.progress)
                let front = Vector2(x:a.x+dx*t,y:a.y+dy*t)
                let heat = CGMutablePath()
                if t > 0 {
                    addLane(heat,start:a,end:front,nearWidth:near,farWidth:near+(far-near)*t)
                }
                footprint.path = heat
            }
            footprint.fillColor = tint.withAlphaComponent(state.isActive ? 0.15 : (twinWeapon ? 0.055 : 0.025) + urgency * 0.05)
            edge.strokeColor = tint.withAlphaComponent(state.isActive ? 1 : 0.72 + urgency * 0.22)
            interiorMarks.strokeColor = tint.withAlphaComponent(state.isActive ? 0.94 : 0.78)
            return
        }
        let fill: CGFloat = state.kind == .airRaid ? (state.isActive ? 0.15 : 0.055 + urgency * 0.06)
            : (state.isActive ? 0.27 : 0.075 + urgency * 0.11)
        footprint.fillColor = safe ? UIColor.iskra(0x183C43).withAlphaComponent(0.87) : tint.withAlphaComponent(fill)
        edge.strokeColor = tint.withAlphaComponent(safe || state.isActive ? 1 : 0.68 + urgency * 0.32)
        interiorMarks.strokeColor = tint.withAlphaComponent(state.isActive ? 0.88 : 0.62 + urgency * 0.21)
    }

    private func notchAnchor(for state: TelegraphState, pixel: CGFloat) -> CGPoint? {
        switch state.shape {
        case let .circle(center, radius):
            guard state.kind == .attack || state.kind == .hiveReaperSight || state.kind == .hammerFissure,
                  radius >= 14 * pixel else { return nil }
            // Leave room for the four or six perimeter marks, away from a robot standing at center.
            return project(Vector2(x: center.x, y: center.y - 0.32 * radius))
        case let .lane(start, end, width):
            guard hammerCharge, width >= 44 * pixel, hypot(end.x - start.x, end.y - start.y) >= 28 * pixel else { return nil }
            return project(Vector2(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2))
        default: return nil
        }
    }

    private func placeBorders(for kind: BattleTelegraphKind, shelter: Bool) {
        let boundary: CGFloat
        if shelter {
            boundary = BattleThreatLayer.shelter
        } else {
            switch kind {
            case .support, .repair, .brood, .hiveHatch, .hammerBay, .bossArrival, .variantIce, .variantShield, .variantBlink:
                // Secondary signals should not compete with the boundaries players react to.
                boundary = BattleThreatLayer.secondary
            default:
                boundary = BattleThreatLayer.boundary
            }
        }
        keyline.zPosition = boundary
        edge.zPosition = boundary + BattleThreatLayer.detail
        interiorMarks.zPosition = boundary + 2 * BattleThreatLayer.detail
    }

    private func project(_ vector: Vector2) -> CGPoint {
        CGPoint(x: CGFloat(vector.x), y: CGFloat(vector.y) * groundScale)
    }

    private func hiveGlyph(from start: Vector2, toward end: Vector2, pixel: CGFloat, hatch: Bool) -> CGPath {
        let path = CGMutablePath()
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return path }
        let origin = project(start)
        let x = CGFloat(dx / length) * pixel, y = CGFloat(dy / length) * pixel
        func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * along - y * across,
                    y: origin.y + (y * along + x * across) * groundScale)
        }
        if hatch {
            path.addLines(between: [point(4, 4), point(10, 0), point(4, -4)])
        } else {
            path.addLines(between: [origin, point(CGFloat(length), 0)])
        }
        return path
    }

    private func circle(_ center: Vector2, _ radius: Double) -> CGRect {
        let p = project(center), r = CGFloat(radius)
        return CGRect(x: p.x - r, y: p.y - r * groundScale, width: 2 * r, height: 2 * r * groundScale)
    }

    private func addRingContour(_ shape: CGMutablePath, around center: Vector2, radius: Double, reverse: Bool) {
        addArc(shape, around: center, radius: radius, start: 0, delta: reverse ? -2 * .pi : 2 * .pi)
        shape.closeSubpath()
    }

    private func workshopLaneLead(from start: Vector2, to end: Vector2, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let origin = project(start), finish = project(end)
        let delta = CGPoint(x: finish.x - origin.x, y: finish.y - origin.y)
        let length = hypot(delta.x, delta.y)
        guard length > 24 * scale else { return path }
        let lead = min(length * 0.52, 33 * scale)
        let tip = CGPoint(x: origin.x + delta.x * lead / length, y: origin.y + delta.y * lead / length)
        let x = delta.x * scale / length, y = delta.y * scale / length
        path.addLines(between: [CGPoint(x: tip.x - 7 * x - 5 * y, y: tip.y - 7 * y + 5 * x), tip,
                                CGPoint(x: tip.x - 7 * x + 5 * y, y: tip.y - 7 * y - 5 * x)])
        return path
    }

    private func addArc(_ path: CGMutablePath, around center: Vector2, radius: Double, start: Double, delta: Double) {
        let origin = project(center)
        let transform = CGAffineTransform(a: 1, b: 0, c: 0, d: groundScale, tx: origin.x, ty: origin.y)
        path.move(to: project(Vector2(x: center.x + cos(start) * radius, y: center.y + sin(start) * radius)))
        path.addRelativeArc(center: .zero, radius: CGFloat(radius), startAngle: CGFloat(start), delta: CGFloat(delta), transform: transform)
    }

    private func shelterContour(around center: Vector2, radius: Double, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for quadrant in 0..<4 {
            addArc(path, around: center, radius: radius, start: Double(quadrant) * .pi / 2 + .pi / 8, delta: .pi / 4)
        }
        let origin = project(center)
        path.move(to: CGPoint(x: origin.x - 5 * scale, y: origin.y))
        path.addLine(to: CGPoint(x: origin.x - scale, y: origin.y - 4 * scale))
        path.addLine(to: CGPoint(x: origin.x + 6 * scale, y: origin.y + 4 * scale))
        return path
    }

    private func addBeacon(_ path: CGMutablePath, center: Vector2, radius: Double) {
        path.addLines(between: [
            project(Vector2(x: center.x, y: center.y + radius)),
            project(Vector2(x: center.x + radius, y: center.y)),
            project(Vector2(x: center.x, y: center.y - radius)),
            project(Vector2(x: center.x - radius, y: center.y)),
        ])
        path.closeSubpath()
    }

    private func beaconMark(at center: CGPoint, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: center.x - 5 * scale, y: center.y + 5 * scale),
                                CGPoint(x: center.x, y: center.y - 5 * scale),
                                CGPoint(x: center.x + 5 * scale, y: center.y + 5 * scale)])
        return path
    }

    private func inwardArrows(around center: Vector2, reach: Double, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let wing = Double(6 * scale), tip = Double(7 * scale)
        for quadrant in 0..<4 {
            let angle = Double(quadrant) * .pi / 2 + .pi / 4
            let x = cos(angle), y = sin(angle)
            let baseX = center.x + x * reach, baseY = center.y + y * reach
            path.move(to: project(Vector2(x: baseX - y * wing, y: baseY + x * wing)))
            path.addLine(to: project(Vector2(x: baseX - x * tip, y: baseY - y * tip)))
            path.addLine(to: project(Vector2(x: baseX + y * wing, y: baseY - x * wing)))
        }
        return path
    }

    private func shutterBars(from start: Vector2, to end: Vector2, width: Double, pixel: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy), step = Double(pixel)
        let side = width / 2 - 2 * step
        guard length > 20 * step, side > 0 else { return path }
        let x = dx / length, y = dy / length
        func point(_ travel: Double, _ across: Double) -> CGPoint {
            project(Vector2(x: start.x + x * travel - y * across, y: start.y + y * travel + x * across))
        }
        for distance in stride(from: 10 * step, to: length - 10 * step, by: 18 * step) {
            path.addLines(between: [point(distance - 5 * step, -side), point(distance + 5 * step, side)])
        }
        return path
    }

    private func addLane(_ shape: CGMutablePath, start: Vector2, end: Vector2, nearWidth: Double, farWidth: Double) {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return }
        let nearX = -dy / length * nearWidth / 2, nearY = dx / length * nearWidth / 2
        let farX = -dy / length * farWidth / 2, farY = dx / length * farWidth / 2
        shape.addLines(between: [
            project(Vector2(x: start.x + nearX, y: start.y + nearY)),
            project(Vector2(x: end.x + farX, y: end.y + farY)),
            project(Vector2(x: end.x - farX, y: end.y - farY)),
            project(Vector2(x: start.x - nearX, y: start.y - nearY))
        ])
        shape.closeSubpath()
    }

    private func renderTwinWeapon(_ state: TelegraphState, cameraScale: CGFloat, reduceMotion: Bool) {
        twinFlame?.isHidden = true
        for layer in twinWeaponLayers?.all ?? [] { layer.isHidden = true }
        guard state.isActive else {
            return
        }
        let weapon: WorkshopTwinWeapon
        let start: Vector2
        let end: Vector2
        let beamWidth: Double
        switch (state.kind, state.shape) {
        case let (.twinFlame, .fan(origin, finish, _, width)):
            (weapon, start, end, beamWidth) = (.flame, origin, finish, width)
        case let (.twinCryo, .lane(origin, finish, width)):
            (weapon, start, end, beamWidth) = (.cryo, origin, finish, width)
        default:
            return
        }
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.001 else { return }
        let lift = weapon.muzzleHeight * 0.9
        let progress = min(1, max(0, state.progress))
        if weapon == .flame {
            let flame = twinFlame ?? FlameStreamArt()
            if twinFlame == nil {
                flame.name = "workshop-twinFlame-stream"
                flame.zPosition = twinLayer
                addChild(flame)
                twinFlame = flame
            }
            flame.isHidden = false
            let release = weapon.activeDuration
            let lip = CGPoint(x: start.x, y: start.y * Double(groundScale) + lift)
            let hit = project(end)
            flame.renderFlow(from:lip,vector:CGPoint(x:hit.x-lip.x,y:hit.y-lip.y),
                             radius:min(39,CGFloat(beamWidth)*0.51),floor:groundScale,
                             time:progress*release,ignition:0,shutoff:release,seed:state.id,
                             quiet:reduceMotion,warnings:GroundWarningCoverage(),fixedRange:length)
            return
        }
        let layers = twinWeaponLayers ?? TwinWeaponLayers()
        let names = ["light","lens","contact","casing","facets","core","ice"]
        for (i,node) in layers.all.enumerated() {
            if twinWeaponLayers == nil {
                node.zPosition = twinLayer + CGFloat(i)*BattleThreatLayer.detail*0.28
                node.name = "workshop-twinCryo-\(names[i])"
                addChild(node)
            }
            node.isHidden = false
        }
        twinWeaponLayers = layers
        let tick = reduceMotion ? 0 : CGFloat(progress*weapon.activeDuration)
        let pulse = 0.5 + 0.5*sin(tick*19)
        let pixel = min(1.35,max(0.72,cameraScale))
        let lip = CGPoint(x:start.x,y:start.y*groundScale+lift)
        let tip = project(end)
        let vx = tip.x-lip.x, vy = tip.y-lip.y
        let scale = min(2.42,CGFloat(beamWidth)*0.094)
        let width = pixel*scale
        let path = BattleArmoryPresentation.prismPaths(from:lip,to:tip,tick:tick,pixel:pixel,weight:scale,
                                                       radius:CGFloat(beamWidth)*0.5,auxiliary:false,quiet:reduceMotion)
        layers.casing.path = path.casing
        layers.facets.path = reduceMotion ? nil:path.crystals
        layers.core.lineWidth = width*0.94
        let spine = CGMutablePath()
        spine.move(to:lip)
        spine.addLine(to:tip)
        layers.core.path = spine
        layers.glow.position = CGPoint(x:(lip.x+tip.x)*0.5,y:(lip.y+tip.y)*0.5)
        layers.glow.zRotation = atan2(vy,vx)
        layers.glow.size = CGSize(width:hypot(vx,vy),height:width*(13+2.6*pulse))
        layers.glow.alpha = 0.64
        let diameter = (16+4*pulse)*width
        layers.socket.size = CGSize(width:diameter,height:diameter)
        layers.socket.position = lip
        layers.socket.alpha = 0.85
        layers.frost.size = CGSize(width:diameter*1.07,height:diameter*groundScale)
        layers.frost.position = tip
        layers.frost.alpha = 0.79
        // Cold chips are ejected in the board plane and rise above the cap.
        let chips = CGMutablePath()
        for i in 0..<(reduceMotion ? 3 : 7) {
            let phase = (tick*3.48+CGFloat(i)*0.618).truncatingRemainder(dividingBy:1)
            let angle = atan2(vy,vx)+1.16+CGFloat(i%4)*1.24+CGFloat(i/4)*0.39
            let dx=cos(angle),dy=sin(angle)
            let r = (2+12*phase)*pixel
            let size = (1-phase)*width
            let x = tip.x+r*dx
            let y = tip.y+r*dy*groundScale+6*sin(phase * .pi)*pixel
            chips.move(to:CGPoint(x:x-dy*size,y:y+dx*size))
            chips.addLine(to:CGPoint(x:x+dx*size*4,y:y+dy*size*4))
            chips.addLine(to:CGPoint(x:x+dy*size,y:y-dx*size))
            chips.addLine(to:CGPoint(x:x-dx*size,y:y-dy*size))
            chips.closeSubpath()
        }
        layers.impact.path = chips
    }

    private func needlePrimer(start: Vector2, end: Vector2, scale: CGFloat, at t: CGFloat, fork: Bool) -> CGPath {
        let path = CGMutablePath()
        let dx = end.x-start.x, dy = end.y-start.y
        let span = hypot(dx,dy)
        guard span > 0.01 else { return path }
        let x=dx/span, y=dy/span
        let unit=Double(scale)
        func point(_ travel:Double, _ side:Double = 0) -> CGPoint {
            project(Vector2(x:start.x+travel*x-side*y,y:start.y+travel*y+side*x))
        }
        let d = min(span,span * (0.12 + 0.88 * Double(t)))
        let trail = min(d,unit * (fork ? 26 : 13))
        path.move(to:point(max(0,d-trail)))
        path.addLine(to:point(d))
        if fork {
            // The converging sights frame the gap between the twin guns.
            let back = min(3.2*unit,d)
            path.move(to:point(d-back,-2.5*unit))
            path.addLine(to:point(d))
            path.addLine(to:point(d-back,2.5*unit))
        }
        return path
    }

    private func airRaidEntry(from start: Vector2, to end: Vector2, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let entry = project(start), exit = project(end)
        let length = hypot(exit.x - entry.x, exit.y - entry.y)
        guard length > 26 * scale else { return path }
        let x = (exit.x - entry.x) / length * scale
        let y = (exit.y - entry.y) / length * scale
        for distance: CGFloat in [12, 20] {
            let tip = CGPoint(x: entry.x + distance * x, y: entry.y + distance * y)
            path.addLines(between: [CGPoint(x: tip.x - 6 * x - 5 * y, y: tip.y - 6 * y + 5 * x),
                                    tip,
                                    CGPoint(x: tip.x - 6 * x + 5 * y, y: tip.y - 6 * y - 5 * x)])
        }
        return path
    }

    // Paired bevels sit alongside the tracks. Leave the middle of the ram free for the player.
    private func hammerLane(from start: Vector2, to end: Vector2, width: Double, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let length = hypot(end.x - start.x, end.y - start.y)
        let unit = Double(scale)
        guard length > 24 * unit, width > 28 * unit else { return path }
        let dx = (end.x - start.x) / length, dy = (end.y - start.y) / length
        func point(_ travel: Double, _ offset: Double) -> CGPoint {
            project(Vector2(x: start.x + dx * travel - dy * offset, y: start.y + dy * travel + dx * offset))
        }
        for travel in stride(from: 16 * unit, to: length - 6 * unit, by: 68 * unit) {
            for side in [-1.0, 1.0] {
                let rail = side * (width / 2 - 5 * unit)
                path.addLines(between: [point(travel - 10 * unit, rail), point(travel, rail),
                                        point(travel - 5 * unit, rail - side * 6 * unit)])
            }
        }
        return path
    }

    private func laneIndicators(start: Vector2, end: Vector2, width: Double, active: Bool, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let length = hypot(end.x - start.x, end.y - start.y)
        let unit = Double(scale)
        guard length > 28 * unit else { return path }
        let dx = (end.x - start.x) / length, dy = (end.y - start.y) / length
        let wing = min(7 * unit, width * 0.28)
        for distance in stride(from: 22 * unit, to: length - 10 * unit, by: 48 * unit) {
            let x = start.x + distance * dx, y = start.y + distance * dy
            if active {
                path.move(to: project(Vector2(x: x - dx * wing, y: y - dy * wing)))
                path.addLine(to: project(Vector2(x: x + dx * wing, y: y + dy * wing)))
            } else {
                path.move(to: project(Vector2(x: x - dy * wing, y: y + dx * wing)))
                path.addLine(to: project(Vector2(x: x + dx * wing * 0.72, y: y + dy * wing * 0.72)))
                path.addLine(to: project(Vector2(x: x + dy * wing, y: y - dx * wing)))
            }
        }
        return path
    }

    private func addCross(_ shape: CGMutablePath, center: Vector2, reach: CGFloat, halfWidth: CGFloat) {
        let r = reach, w = min(halfWidth, reach)
        let outline: [(CGFloat, CGFloat)] = [
            (-w, r), (w, r), (w, w), (r, w), (r, -w), (w, -w),
            (w, -r), (-w, -r), (-w, -w), (-r, -w), (-r, w), (-w, w)
        ]
        shape.addLines(between: outline.map { CGPoint(x: CGFloat(center.x) + $0.0, y: (CGFloat(center.y) + $0.1) * groundScale) })
        shape.closeSubpath()
    }
}

/// A fixed-size tile pool that follows the camera only at world cell boundaries.
@MainActor
private final class BattleGroundTiles: SKNode {
    private let tileSize: CGSize
    private var columns = 0
    private var rows = 0
    private var firstTile: CGPoint?
    private var tiles: [SKSpriteNode] = []

    init(side: CGFloat, groundScale: CGFloat) {
        tileSize = CGSize(width: side, height: side * groundScale)
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func cover(_ visible: CGSize, texture: SKTexture, lighting: SectorLighting? = nil) {
        let columns = Int(ceil(visible.width / tileSize.width)) + 2
        let rows = Int(ceil(visible.height / tileSize.height)) + 2
        guard columns != self.columns || rows != self.rows else { return }
        self.columns = columns
        self.rows = rows
        firstTile = nil
        let count = rows * columns
        while tiles.count > count { tiles.removeLast().removeFromParent() }
        while tiles.count < count {
            let tile = SKSpriteNode(texture: texture, color: .white, size: tileSize)
            if let lighting {
                tile.color = .iskra(lighting.ground)
                tile.colorBlendFactor = CGFloat(lighting.mix)
            }
            tile.anchorPoint = .zero
            tiles.append(tile)
            addChild(tile)
        }
    }

    func place(around center: CGPoint) {
        let origin = CGPoint(
            x: (floor(center.x / tileSize.width) - CGFloat(columns / 2)) * tileSize.width,
            y: (floor(center.y / tileSize.height) - CGFloat(rows / 2)) * tileSize.height
        )
        guard origin != firstTile else { return }
        firstTile = origin
        for row in 0..<rows {
            for column in 0..<columns {
                tiles[row * columns + column].position = CGPoint(x: origin.x + CGFloat(column) * tileSize.width,
                                                                 y: origin.y + CGFloat(row) * tileSize.height)
            }
        }
    }
}

@MainActor
private extension BattleScene {
    static func makeGridTexture(palette: SectorLighting) -> SKTexture {
        let dimension = gridTileSize
        let options = UIGraphicsImageRendererFormat()
        options.scale = 2
        options.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: dimension, height: dimension), format: options).image { renderer in
            let ctx = renderer.cgContext
            func lattice(spacing: Int, tint: UInt32, width: CGFloat) {
                ctx.setStrokeColor(UIColor.iskra(tint).cgColor)
                ctx.setLineWidth(width)
                for position in stride(from: 0, through: Int(dimension), by: spacing) {
                    let coordinate = CGFloat(position)
                    ctx.move(to: CGPoint(x: coordinate, y: 0))
                    ctx.addLine(to: CGPoint(x: coordinate, y: dimension))
                    ctx.move(to: CGPoint(x: 0, y: coordinate))
                    ctx.addLine(to: CGPoint(x: dimension, y: coordinate))
                }
                ctx.strokePath()
            }
            // The broad level stays legible when moving. Smaller squares
            // remain orientation cues instead of competing with the hull.
            ctx.setAlpha(0.55)
            lattice(spacing: 32, tint: palette.minor, width: 0.85)
            ctx.setAlpha(0.75)
            lattice(spacing: 160, tint: palette.major, width: 1.2)
            ctx.setAlpha(0.83)
            let mark = UIColor.iskra(palette.cross)
            ctx.setStrokeColor(mark.cgColor)
            ctx.setLineWidth(1.15)
            let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [mark.withAlphaComponent(0.29).cgColor,
                                           mark.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])
            for y in [CGFloat.zero, 160, dimension] {
                for x in [CGFloat.zero, 160, dimension] {
                    if let halo {
                        let p = CGPoint(x: x, y: y)
                        ctx.drawRadialGradient(halo, startCenter: p, startRadius: 0,
                                               endCenter: p, endRadius: 10, options: [])
                    }
                    ctx.move(to: CGPoint(x: x - 5, y: y))
                    ctx.addLine(to: CGPoint(x: x + 5, y: y))
                    ctx.move(to: CGPoint(x: x, y: y - 5))
                    ctx.addLine(to: CGPoint(x: x, y: y + 5))
                }
            }
            ctx.strokePath()
        }
        return SKTexture(image: image)
    }

    private static func makeAssemblyExposureTexture() -> SKTexture {
        let diameter = 48
        let radius = CGFloat(diameter) / 2
        let options = UIGraphicsImageRendererFormat()
        options.scale = 1
        options.opaque = false
        let size = CGSize(width: diameter, height: diameter)
        let image = UIGraphicsImageRenderer(size: size, format: options).image { renderer in
            let context = renderer.cgContext
            for y in 0..<diameter {
                for x in 0..<diameter {
                    let distance = hypot(CGFloat(x) + 0.5 - radius, CGFloat(y) + 0.5 - radius) / radius
                    guard distance < 1 else { continue }
                    let fade = 1 - distance * distance
                    context.setFillColor(UIColor.white.withAlphaComponent(fade * fade * fade).cgColor)
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return SKTexture(image: image)
    }

    static func makeMuzzleSpark() -> CGPath {
        let shape = CGMutablePath()
        shape.addLines(between: [
            CGPoint(x: 15, y: 0), CGPoint(x: 0, y: 2.3),
            CGPoint(x: -3, y: 0), CGPoint(x: 0, y: -2.3)
        ])
        shape.closeSubpath()
        shape.addLines(between: [
            CGPoint(x: 0, y: 5.8), CGPoint(x: -1.5, y: 0),
            CGPoint(x: 0, y: -5.8), CGPoint(x: 1.5, y: 0)
        ])
        shape.closeSubpath()
        return shape
    }

    static func makeMuzzleCore() -> CGPath {
        let shape = CGMutablePath()
        shape.addLines(between: [
            CGPoint(x: 7.8, y: 0), CGPoint(x: 0, y: 1.05),
            CGPoint(x: -1.7, y: 0), CGPoint(x: 0, y: -1.05)
        ])
        shape.closeSubpath()
        return shape
    }

    static func makeShot(hostile: Bool) -> SKTexture {
        let edge: UIColor = hostile ? .iskraImpact : .iskraCyan
        return paintTexture(40) { ctx in
            if hostile {
                paint(ctx, points: [CGPoint(x: 30, y: 20), CGPoint(x: 22, y: 26.3), CGPoint(x: 13.5, y: 25.7),
                                    CGPoint(x: 11.2, y: 20), CGPoint(x: 13.5, y: 14.3), CGPoint(x: 22, y: 13.7)],
                      fill: edge, stroke: .iskra(0x131221), thickness: 2.7)
                ctx.setStrokeColor(UIColor.iskra(0xFFF3DE).cgColor)
                ctx.setLineWidth(1.7)
                ctx.move(to: CGPoint(x: 14.8, y: 18.7))
                ctx.addLine(to: CGPoint(x: 24.1, y: 18.7))
                ctx.strokePath()
            } else {
                paint(ctx, points: [CGPoint(x: 0, y: 20), CGPoint(x: 32, y: 1), CGPoint(x: 38, y: 6),
                                    CGPoint(x: 40, y: 20), CGPoint(x: 38, y: 34), CGPoint(x: 32, y: 39)], fill: edge.withAlphaComponent(0.33))
                paint(ctx, points: [CGPoint(x: 7, y: 20), CGPoint(x: 33, y: 5), CGPoint(x: 38, y: 10),
                                    CGPoint(x: 40, y: 20), CGPoint(x: 38, y: 30), CGPoint(x: 33, y: 35)], fill: edge.withAlphaComponent(0.69))
                paint(ctx, points: [CGPoint(x: 17, y: 20), CGPoint(x: 34, y: 11), CGPoint(x: 39, y: 14),
                                    CGPoint(x: 40, y: 20), CGPoint(x: 39, y: 26), CGPoint(x: 34, y: 29)], fill: .iskra(0xF5FAFF))
            }
        }
    }

    static func makeWeaponProjectile(_ style: WeaponProjectileStyle, accent: UIColor) -> SKTexture {
        let white = UIColor.iskra(0xF5FAFF)
        let dark = UIColor.iskra(0x182D42)
        return paintTexture(40) { ctx in
            @MainActor func plate(_ vertices: [(CGFloat, CGFloat)], _ fill: UIColor, edge: UIColor? = nil, width: CGFloat = 1.7) {
                paint(ctx, points: vertices.map { CGPoint(x: $0.0, y: $0.1) }, fill: fill, stroke: edge, thickness: width)
            }
            switch style {
            case .bolt, .tracer:
                plate([(0, 20), (30, 2), (40, 20), (30, 38)], accent.withAlphaComponent(0.55))
                let edge: CGFloat = style == .tracer ? 4 : 7
                plate([(12, 20), (34, 20 - edge), (40, 20), (34, 20 + edge)], white)
            case .triangle:
                break // Only present inside checkpoint replay, never presented.
            case .rocket:
                // The rack, the flying shell and the cooled frame use the
                // same graphite alloy and one bright bevel on the top face.
                plate([(11, 9), (18, 12), (21, 14), (29, 14), (39, 20), (29, 26),
                       (21, 26), (18, 28), (11, 31), (11, 25), (13, 20), (11, 15)],
                      dark, edge: .iskra(0xBBD8F0), width: 1.65)
                plate([(11, 10), (18, 13), (21, 16), (12, 16)], accent)
                plate([(12, 24), (21, 24), (18, 27), (11, 30)], accent)
                plate([(15, 16), (29, 15), (29, 20), (15, 20)], .iskra(0xA7CAE7))
                plate([(15, 20), (29, 20), (29, 25), (15, 24)], .iskra(0x42618A))
                plate([(29, 15), (39, 20), (29, 25)], accent)
                plate([(19, 16), (30, 15), (37, 20), (28, 18)], white)
                plate([(11, 16), (15, 16), (15, 24), (11, 24)], white)
            case .shell, .reflect:
                plate([(3, 14), (26, 10), (38, 20), (26, 30), (3, 26)], dark, edge: accent)
                plate([(10, 13), (15, 12), (15, 28), (10, 27)], accent)
                plate([(27, 13), (36, 20), (27, 20)], white)
            case .grenade, .drone:
                plate([(4, 19), (11, 10), (28, 10), (36, 19), (31, 29), (10, 29)], dark, edge: accent, width: 2.4)
                plate([(12, 12), (27, 12), (24, 17), (12, 17)], accent)
                plate([(17, 18), (25, 18), (25, 23), (17, 23)], white)
            case .disc, .thrown:
                let rim: [(CGFloat, CGFloat)] = (0..<16).map { tooth in
                    let angle = Double(tooth) * .pi / 8
                    let radius: Double = tooth.isMultiple(of: 2) ? 17 : 13
                    return (CGFloat(20 + cos(angle) * radius), CGFloat(20 + sin(angle) * radius))
                }
                plate(rim, dark, edge: accent, width: 2.3)
                plate([(14, 14), (27, 14), (27, 25), (14, 25)], accent)
                plate([(18, 17), (23, 17), (23, 22), (18, 22)], white)
            }
        }
    }

    static func makeEnemyFallback(kind: EnemyKind?, boss: BossID?, accent: UIColor) -> SKTexture {
        paintTexture(80) { ctx in
            let hull: [CGPoint]
            switch (kind, boss) {
            case (_, .some(.hammer)):
                hull = [CGPoint(x: 13, y: 49), CGPoint(x: 17, y: 24), CGPoint(x: 33, y: 20), CGPoint(x: 42, y: 12), CGPoint(x: 58, y: 19), CGPoint(x: 66, y: 27), CGPoint(x: 67, y: 46), CGPoint(x: 52, y: 59), CGPoint(x: 23, y: 59)]
            case (_, .some(.hive)), (.some(.drone), _), (.some(.wingdrone), _):
                hull = [CGPoint(x: 4, y: 41), CGPoint(x: 16, y: 29), CGPoint(x: 29, y: 29), CGPoint(x: 34, y: 21), CGPoint(x: 47, y: 21), CGPoint(x: 55, y: 29), CGPoint(x: 65, y: 29), CGPoint(x: 76, y: 41), CGPoint(x: 59, y: 50), CGPoint(x: 20, y: 50)]
            case (.some(.brute), _), (.some(.gunner), _), (_, .some(.warden)), (_, .some(.dockkeeper)):
                hull = [CGPoint(x: 14, y: 42), CGPoint(x: 23, y: 25), CGPoint(x: 59, y: 25), CGPoint(x: 68, y: 42), CGPoint(x: 61, y: 57), CGPoint(x: 21, y: 57)]
            default:
                hull = [CGPoint(x: 10, y: 43), CGPoint(x: 28, y: 24), CGPoint(x: 66, y: 30), CGPoint(x: 56, y: 55), CGPoint(x: 25, y: 59)]
            }
            paint(ctx, points: hull, fill: accent.withAlphaComponent(0.28), stroke: accent, thickness: 2.0)
            paint(ctx, points: [CGPoint(x: 25, y: 39), CGPoint(x: 37, y: 31), CGPoint(x: 55, y: 37), CGPoint(x: 51, y: 44), CGPoint(x: 36, y: 45)], fill: .iskra(0x3E172B), stroke: accent, thickness: 1.4)
            paint(ctx, points: rectangle(39, 38, 11, 4), fill: .iskra(0xFFDE9C))
        }
    }

    static func paintTexture(_ size: CGFloat, draw: (CGContext) -> Void) -> SKTexture {
        let options = UIGraphicsImageRendererFormat()
        options.scale = 2
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: options).image { renderer in
            draw(renderer.cgContext)
        }
        return SKTexture(image: image)
    }

    static func paint(_ ctx: CGContext, points: [CGPoint], fill: UIColor, stroke: UIColor? = nil, thickness: CGFloat = 1.5) {
        guard !points.isEmpty else { return }
        ctx.beginPath()
        ctx.addLines(between: points)
        ctx.closePath()
        ctx.setFillColor(fill.cgColor)
        if let stroke {
            ctx.setLineWidth(thickness)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(stroke.cgColor)
            ctx.drawPath(using: .fillStroke)
        } else {
            ctx.fillPath()
        }
    }

    static func rectangle(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
    }
}

/// Amber piston with a steel retaining ring. The same piece is shown in the wreck and on the pilot.
@MainActor
final class HammerDriveArt: SKNode {
    private struct Vertex {
        let x: CGFloat
        let y: CGFloat
        let z: CGFloat
    }

    private struct Facet {
        let vertices: [Vertex]
        let color: UInt32
        var lit = false
    }

    private static let outline = UIColor.iskra(0xEBC599)
    private static let facets: [Facet] = {
        let edges = 6
        func ring(radius: CGFloat, height: CGFloat) -> [Vertex] {
            (0..<edges).map { index in
                let angle = CGFloat(index) * .pi / 3
                return Vertex(x: cos(angle) * radius, y: sin(angle) * radius, z: height)
            }
        }
        var facets: [Facet] = []
        func addPrism(radius: CGFloat, bottom: CGFloat, top: CGFloat, steel: Bool) {
            let from = ring(radius: radius, height: bottom)
            let to = ring(radius: radius, height: top)
            let colors: [UInt32] = steel
                ? [0x60717C, 0x485764, 0x36444F, 0x45535F, 0x5D6B77, 0x72818A]
                : [0xC58A49, 0x8E5934, 0x67452D, 0x885533, 0xB57944, 0xE6A25A]
            for i in 0..<edges {
                let next = (i + 1) % edges
                facets.append(.init(vertices: [from[i], from[next], to[next], to[i]], color: colors[i]))
            }
            facets.append(.init(vertices: to, color: steel ? 0x8C9CA7 : 0xFFC789, lit: !steel && top == 10))
        }
        addPrism(radius: 5.8, bottom: -6, top: -2, steel: true)
        addPrism(radius: 4.6, bottom: -2, top: 6, steel: false)
        addPrism(radius: 5.2, bottom: 6, top: 8, steel: true)
        addPrism(radius: 2.6, bottom: 8, top: 10, steel: false)
        return facets
    }()

    // The four prisms are rigid and already snapped to five-degree steps.
    // Share each exact projected pose across the dropped and mounted drive.
    // Only the exposed top cap pulses independently during installation.
    private struct Projection {
        let surface: SKTexture
        let lights: CGPath
    }
    private static var poses: [Int: Projection] = [:]
    private static let size = CGSize(width: 14, height: 24)
    private lazy var surface: SKSpriteNode = {
        let node = SKSpriteNode(texture: nil, color: .clear, size: Self.size)
        addChild(node)
        return node
    }()
    private lazy var lights: SKShapeNode = {
        let node = SKShapeNode()
        node.lineWidth = 0.7
        node.lineJoin = .round
        node.strokeColor = Self.outline
        node.zPosition = 0.00003
        addChild(node)
        return node
    }()
    private var poseID = -1

    private static func project(_ id: Int) -> Projection {
        if let pose = poses[id] { return pose }
        let rotation = CGFloat(id) * .pi / 36
        let sine = sin(rotation), cosine = cos(rotation)
        let lights = CGMutablePath()
        var faces: [(path: CGPath, depth: CGFloat, tint: UIColor)] = []
        for facet in facets {
            var depth: CGFloat = 0
            let points = facet.vertices.map { vertex -> CGPoint in
                let x = vertex.x * cosine - vertex.y * sine
                let y = vertex.x * sine + vertex.y * cosine
                depth += -y + vertex.z * 0.6
                return CGPoint(x: x, y: y * BattleScene.groundScale + vertex.z * 0.91)
            }
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            if facet.lit { lights.addPath(path) }
            faces.append((path, depth / CGFloat(points.count), UIColor.iskra(facet.color)))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 5
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: 1, y: -1)
            ctx.setLineJoin(.round)
            ctx.setLineWidth(0.7)
            ctx.setStrokeColor(outline.withAlphaComponent(0.66).cgColor)
            for face in faces.sorted(by: { $0.depth < $1.depth }) {
                ctx.setFillColor(face.tint.cgColor)
                ctx.addPath(face.path)
                ctx.drawPath(using: .fillStroke)
            }
        }
        let pose = Projection(surface: SKTexture(image: image), lights: lights)
        poses[id] = pose
        return pose
    }

    func render(heading: Double, scale: CGFloat, glow: CGFloat = 0) {
        guard heading.isFinite else { return }
        if xScale != scale { setScale(scale) }
        let step = Int((heading.truncatingRemainder(dividingBy: 2 * .pi) * 36 / .pi).rounded())
        let id = (step + 72) % 72
        if id != poseID {
            let frame = Self.project(id)
            surface.texture = frame.surface
            lights.path = frame.lights
            poseID = id
        }
        let intensity = min(1, max(0, glow))
        if lights.isHidden != (intensity == 0) { lights.isHidden = intensity == 0 }
        if intensity > 0 { lights.alpha = intensity * 0.94 }
    }
}

@MainActor
final class SpiderDriveArt: SKNode {
    static let light = UIColor.iskra(0x9DEED2)
    private let caseWall = SKShapeNode()
    private let caseTop = SKShapeNode()
    private let jaws = [SKShapeNode(), SKShapeNode()]
    private let indicator = SKShapeNode()

    override init() {
        super.init()
        caseWall.fillColor = UIColor.iskra(0x26373C)
        caseWall.strokeColor = UIColor.iskra(0x819A9B)
        caseTop.fillColor = UIColor.iskra(0x43575D)
        caseTop.strokeColor = UIColor.iskra(0xBCD0D2)
        for jaw in jaws {
            jaw.fillColor = UIColor.iskra(0x467469)
            jaw.strokeColor = Self.light
        }
        indicator.strokeColor = Self.light
        for (index, node) in ([caseWall, caseTop] + jaws + [indicator]).enumerated() {
            node.lineJoin = .round
            node.lineCap = .round
            node.lineWidth = 0.8
            node.zPosition = CGFloat(index) * 0.00001
            addChild(node)
        }
    }

    required init?(coder: NSCoder) { nil }

    static func attachment(at socket: CGPoint, heading: Double, scale: CGFloat, mount: SpiderSalvageMount) -> CGPoint {
        let offset: CGFloat = mount == .back ? 3 : 1
        return CGPoint(x: socket.x - CGFloat(cos(heading)) * offset * scale,
                       y: socket.y - CGFloat(sin(heading)) * offset * BattleScene.groundScale * scale)
    }

    func render(heading: Double, scale: CGFloat, mount: SpiderSalvageMount, charge: CGFloat = 0) {
        if xScale != scale { setScale(scale) }
        let dorsal = mount == .back
        let c = CGFloat(cos(heading)), s = CGFloat(sin(heading))
        func point(_ forward: CGFloat, _ across: CGFloat, _ up: CGFloat) -> CGPoint {
            CGPoint(x: c * forward - s * across,
                    y: (s * forward + c * across) * BattleScene.groundScale + up)
        }
        func face(_ vertices: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: vertices)
            path.closeSubpath()
            return path
        }
        let halfWidth: CGFloat = dorsal ? 7 : 9
        let rear: CGFloat = dorsal ? -8 : -5
        let crown: CGFloat = dorsal ? 6 : 3
        let front: CGFloat = dorsal ? 1 : 3
        let near: CGFloat = c < 0 ? 1 : -1
        caseWall.path = face([point(front, near * halfWidth, 0), point(rear, near * halfWidth, 0),
                              point(rear, near * halfWidth, crown), point(front, near * halfWidth, crown - 1)])
        caseTop.path = face([point(front, -halfWidth, crown - 1), point(rear, -halfWidth, crown),
                             point(rear, halfWidth, crown), point(front, halfWidth, crown - 1)])
        let flange: CGFloat = dorsal ? 3 + charge * 2 : 5 + charge * 2
        for (index, jaw) in jaws.enumerated() {
            let side: CGFloat = index == 0 ? -1 : 1
            let outer = side * (halfWidth + flange)
            jaw.path = face([point(front - 1, side * (halfWidth - 1), crown - 1),
                             point(rear + 4, outer, crown + 1),
                             point(rear - 3, outer, crown - 1),
                             point(rear + 1, side * (halfWidth - 1), crown)])
        }
        let signal = CGMutablePath()
        signal.addLines(between: [point(rear + 1, -3, crown + 0.3), point(rear + 1, 3, crown + 0.3)])
        indicator.path = signal
        indicator.lineWidth = 1.15 + charge * 0.45
        indicator.alpha = 0.76 + charge * 0.24
    }
}

@MainActor
private final class SpiderDriveWebArt: SKNode {
    let webID: Int
    private let edge = SKShapeNode()
    private let filament = SKShapeNode()
    private let deployment = SKShapeNode()

    init(_ web: SpiderDriveWeb) {
        webID = web.id
        super.init()
        zPosition = BattleThreatLayer.secondary
        let angle = atan2(web.end.y - web.start.y, web.end.x - web.start.x)
        func point(_ p: Vector2, _ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: p.x + x, y: (p.y + y) * BattleScene.groundScale)
        }
        let outline = CGMutablePath()
        let radius = web.radius
        let ends = [(web.end, angle - .pi / 2), (web.start, angle + .pi / 2)]
        var vertices: [CGPoint] = []
        for (end, startAngle) in ends {
            for step in 0...8 {
                let heading = startAngle + .pi * Double(step) / 8
                vertices.append(point(end, cos(heading) * radius, sin(heading) * radius))
            }
        }
        outline.addLines(between: vertices)
        outline.closeSubpath()
        edge.path = outline
        edge.strokeColor = SpiderDriveArt.light
        edge.fillColor = UIColor.iskra(0x55C6A0).withAlphaComponent(0.13)
        edge.lineJoin = .round
        addChild(edge)
        let lines = CGMutablePath()
        let normalX = -sin(angle), normalY = cos(angle)
        for offset in [-2.4, 2.4] {
            lines.move(to: point(web.start, normalX * offset, normalY * offset))
            lines.addLine(to: point(web.end, normalX * offset, normalY * offset))
        }
        for end in [web.start, web.end] {
            lines.addLines(between: [point(end, 0, 5), point(end, 5, 0), point(end, 0, -5), point(end, -5, 0)])
            lines.closeSubpath()
        }
        filament.path = lines
        filament.strokeColor = SpiderDriveArt.light
        filament.lineJoin = .round
        filament.zPosition = BattleThreatLayer.detail
        addChild(filament)
        if web.mount == .back {
            let cast = CGMutablePath()
            cast.addLines(between: [point(web.start, 0, 0), point(web.origin, 0, 0), point(web.end, 0, 0)])
            deployment.path = cast
            deployment.strokeColor = SpiderDriveArt.light
            deployment.lineCap = .round
            addChild(deployment)
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(_ web: SpiderDriveWeb, at time: Double, zoom: CGFloat, reducedMotion: Bool) {
        let charge = CGFloat(max(0, min(1, (time - web.startedAt) / (web.armedAt - web.startedAt))))
        let fade = CGFloat(max(0, min(1, (web.endsAt - time) / 0.18)))
        let contact = reducedMotion ? 0 : CGFloat(web.lastCatchAt.map { max(0, 1 - (time - $0) * 9) } ?? 0)
        let scale = max(0.58, zoom)
        edge.alpha = (0.32 + charge * 0.25 + contact * 0.22) * fade
        edge.lineWidth = 1.0 / scale
        filament.alpha = (0.38 + charge * 0.39 + contact * 0.23) * fade
        filament.lineWidth = (1 + contact * 0.48) / scale
        deployment.lineWidth = 1 / scale
        deployment.alpha = (1 - charge) * 0.45
    }
}

@MainActor
final class SnakeDriveArt: SKNode {
    @MainActor
    private struct Plate {
        let body = SKShapeNode()
        let shell = SKShapeNode()
        let joint = SKShapeNode(ellipseOf: CGSize(width: 4, height: 4))
    }

    static let light = UIColor.iskra(0xD6E99C)
    private let plates = (0..<4).map { _ in Plate() }

    override init() {
        super.init()
        for (index, plate) in plates.enumerated() {
            plate.joint.fillColor = UIColor.iskra(0x454F57)
            plate.joint.strokeColor = UIColor.iskra(0x738472)
            plate.body.fillColor = UIColor.iskra(0x2F403E)
            plate.body.strokeColor = UIColor.iskra(0xA9BE95)
            plate.shell.fillColor = UIColor.iskra(index == plates.count - 1 ? 0xA1BC5D : 0x70874C)
            plate.shell.strokeColor = Self.light
            for (kind, node) in [plate.joint, plate.body, plate.shell].enumerated() {
                node.lineJoin = .round
                node.lineWidth = 0.7
                node.zPosition = CGFloat(index * 3 + kind) * 0.00001
                addChild(node)
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    static func attachment(at socket: CGPoint, heading: Double, scale: CGFloat, dorsal: Bool) -> CGPoint {
        let rearOffset: CGFloat = dorsal ? 3 : 7
        let lift: CGFloat = dorsal ? 4 : -5
        return CGPoint(x: socket.x - CGFloat(cos(heading)) * rearOffset * scale,
                       y: socket.y + (lift - CGFloat(sin(heading)) * rearOffset * BattleScene.groundScale) * scale)
    }

    func render(rearHeading: Double, scale: CGFloat, dorsal: Bool, phase: Double, glow: CGFloat = 0) {
        if xScale != scale { setScale(scale) }
        var root = CGPoint.zero
        let stride = dorsal ? 5.2 : 7 + glow * 2.8
        for (index, plate) in plates.enumerated() {
            let bend = Double(index) * (dorsal ? 0.51 : 0.12) + sin(phase - Double(index) * 0.6) * (dorsal ? 0.08 : 0.18)
            let heading = CGFloat(rearHeading + bend)
            let across = CGPoint(x: -sin(heading), y: cos(heading) * BattleScene.groundScale)
            let next = CGPoint(x: root.x + CGFloat(stride) * cos(heading),
                               y: root.y + CGFloat(stride) * sin(heading) * BattleScene.groundScale + (dorsal ? 2.8 : -0.5))
            let width = 4.7 - CGFloat(index) * 0.61
            func point(_ anchor: CGPoint, _ lateral: CGFloat, _ height: CGFloat = 0) -> CGPoint {
                CGPoint(x: anchor.x + across.x * lateral, y: anchor.y + across.y * lateral + height)
            }
            let body = CGMutablePath()
            body.addLines(between: [point(root, -width), point(next, -width * 0.76),
                                    point(next, width * 0.76), point(root, width)])
            body.closeSubpath()
            let shell = CGMutablePath()
            shell.addLines(between: [point(root, -width * 0.78, 3.2), point(next, -width * 0.61, 2.7),
                                     point(next, width * 0.68, 2.7), point(root, width * 0.85, 3.2)])
            shell.closeSubpath()
            plate.joint.position = next
            plate.body.path = body
            plate.shell.path = shell
            plate.shell.strokeColor = Self.light.withAlphaComponent(0.62 + 0.38 * glow)
            root = next
        }
    }
}

@MainActor
private final class SnakeDriveStrikeArt: SKNode {
    let strike: SnakeDriveStrike
    private let edge = SKShapeNode()
    private let shell = SKShapeNode()
    private let glob = SKShapeNode(ellipseOf: CGSize(width: 11, height: 6))
    private let center: CGPoint
    private let origin: CGPoint

    init(_ strike: SnakeDriveStrike) {
        self.strike = strike
        let target = strike.mount == .legs ? strike.origin : strike.target
        center = CGPoint(x: target.x, y: CGFloat(target.y) * BattleScene.groundScale)
        origin = CGPoint(x: strike.origin.x, y: CGFloat(strike.origin.y) * BattleScene.groundScale)
        super.init()
        name = "snake-drive-strike"
        zPosition = BattleThreatLayer.secondary
        let edgePath = CGMutablePath()
        let fillPath = CGMutablePath()
        let arc = (0...32).map { point in
            let angle = strike.heading + strike.halfAngle * (Double(point) / 16 - 1)
            return CGPoint(x: center.x + CGFloat(cos(angle) * strike.radius),
                           y: center.y + CGFloat(sin(angle) * strike.radius) * BattleScene.groundScale)
        }
        edgePath.addLines(between: arc)
        fillPath.addLines(between: (strike.mount == .legs ? [center] : []) + arc)
        fillPath.closeSubpath()
        edge.path = edgePath
        edge.fillColor = .clear
        edge.strokeColor = strike.ignited ? UIColor.iskra(0xFFC189) : SnakeDriveArt.light
        shell.path = fillPath
        shell.fillColor = UIColor.iskra(strike.ignited ? 0xD47831 : 0x91B551)
        shell.strokeColor = .clear
        glob.fillColor = UIColor.iskra(0xB8D875)
        glob.strokeColor = SnakeDriveArt.light
        edge.zPosition = BattleThreatLayer.detail
        glob.zPosition = BattleThreatLayer.detail * 2
        addChild(shell)
        addChild(edge)
        addChild(glob)
    }

    required init?(coder: NSCoder) { nil }

    func render(time: Double, zoom: CGFloat, reducedMotion: Bool) {
        let impact = time >= strike.hitsAt
        let fade = CGFloat(max(0, min(1, (strike.endsAt - time) / (strike.endsAt - strike.hitsAt))))
        edge.alpha = (impact ? 0.91 * fade : 0.67)
        edge.lineWidth = (impact ? 1.6 : 1.0) * zoom
        shell.alpha = (impact ? (reducedMotion ? 0.16 : 0.27) * fade : 0.08)
        glob.isHidden = strike.mount != .back || impact
        if !glob.isHidden {
            let t = CGFloat(min(1, max(0, (time - strike.startedAt) / (strike.hitsAt - strike.startedAt))))
            let lift = (1 - t) * 18 + (reducedMotion ? 0 : 13 * sin(.pi * t))
            glob.position = CGPoint(x: origin.x + (center.x - origin.x) * t,
                                    y: origin.y + (center.y - origin.y) * t + lift)
            glob.zRotation = atan2(center.y - origin.y, center.x - origin.x)
            glob.lineWidth = zoom
        }
    }
}

@MainActor
private final class HammerCrackArt: SKNode {
    private let boundary = SKShapeNode()
    private let endHighlights = SKShapeNode()
    private let impulse = SKShapeNode()
    private let split = SKShapeNode()
    private let plates = [SKShapeNode(), SKShapeNode()]
    private let travel: CGPoint
    private let crack: HammerCrackState

    init(_ crack: HammerCrackState, groundScale: CGFloat) {
        self.crack = crack
        let dx = crack.end.x - crack.start.x, dy = crack.end.y - crack.start.y
        let length = hypot(dx, dy)
        let angle = atan2(dy, dx)
        let radius = crack.width * 0.5
        let tangent = (x: cos(angle), y: sin(angle))
        let normal = (x: -tangent.y, y: tangent.x)
        travel = CGPoint(x: 0.16 * radius * normal.x, y: 0.16 * radius * normal.y * Double(groundScale))
        super.init()
        name = "hammer-drive-crack"
        zPosition = BattleThreatLayer.secondary

        func floor(_ along: Double, _ side: Double) -> CGPoint {
            CGPoint(x: CGFloat(crack.start.x + along * tangent.x + side * normal.x),
                    y: CGFloat(crack.start.y + along * tangent.y + side * normal.y) * groundScale)
        }
        func roundedEnd(at center: Double, from heading: Double) -> [CGPoint] {
            (0...16).map { index in
                let arc = heading + Double(index) * .pi / 16
                return floor(center + radius * cos(arc), radius * sin(arc))
            }
        }
        let roundEnd = roundedEnd(at: length, from: -.pi / 2)
        let roundStart = roundedEnd(at: 0, from: .pi / 2)
        let capsule = CGMutablePath()
        capsule.addLines(between: roundEnd + roundStart)
        capsule.closeSubpath()
        boundary.path = capsule
        boundary.fillColor = UIColor.iskra(0xDFA877).withAlphaComponent(0.12)
        let edgeColor = UIColor.iskra(0xF5C693)
        boundary.strokeColor = edgeColor.withAlphaComponent(0.42)
        boundary.name = "hammer-drive-warning"

        // The highlight follows the rim through the same projected points.
        let ends = CGMutablePath()
        let inset = min(length * 0.15, radius * 0.35)
        ends.addLines(between: [floor(length - inset, -radius)] + roundEnd + [floor(length - inset, radius)])
        ends.addLines(between: [floor(inset, radius)] + roundStart + [floor(inset, -radius)])
        endHighlights.path = ends
        endHighlights.strokeColor = edgeColor.withAlphaComponent(0.88)
        endHighlights.lineCap = .round
        endHighlights.zPosition = BattleThreatLayer.detail

        impulse.path = capsule
        impulse.fillColor = UIColor.iskra(0xF7B46E)
        impulse.strokeColor = .clear
        impulse.name = "hammer-drive-impact"

        let bed = CGMutablePath()
        bed.addLines(between: [floor(0, 0), floor(length * 0.15, radius * 0.42),
                               floor(length * 0.88, radius * 0.31), floor(length, 0),
                               floor(length * 0.84, radius * -0.39), floor(length * 0.12, radius * -0.29)])
        bed.closeSubpath()
        split.path = bed
        split.fillColor = UIColor.iskra(0x1C140F)
        split.strokeColor = .clear
        split.zPosition = BattleThreatLayer.detail

        // Broad metal facets stay in the projected footprint. Only the two rows move.
        let count = max(2, min(6, Int(length / 18)))
        let spacing = length / Double(count)
        for (index, plate) in plates.enumerated() {
            let side = index == 0 ? -radius : radius
            let facets = CGMutablePath()
            for segment in 0..<count {
                let start = Double(segment) * spacing
                let bevel = (segment + index).isMultiple(of: 2) ? 0.22 : 0.32
                facets.addLines(between: [floor(start + spacing * bevel, side * 0.06),
                                          floor(start + spacing * 0.87, side * 0.16),
                                          floor(start + spacing * 0.73, side * 0.69),
                                          floor(start + spacing * 0.21, side * 0.76),
                                          floor(start + spacing * 0.06, side * 0.48)])
                facets.closeSubpath()
            }
            plate.path = facets
            plate.fillColor = UIColor.iskra(0xAE733F)
            plate.strokeColor = UIColor.iskra(0xFFD49D)
            plate.zPosition = BattleThreatLayer.detail * 2
        }
        for node in [boundary, endHighlights, impulse, split] + plates {
            node.lineJoin = .round
            addChild(node)
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(time: Double, zoom: CGFloat, reducedMotion: Bool) {
        let active = time >= crack.triggerTime
        boundary.alpha = active ? 0 : 1
        boundary.lineWidth = zoom
        endHighlights.alpha = boundary.alpha
        endHighlights.lineWidth = 1.4 * zoom
        let age = max(0, time - crack.triggerTime)
        let remaining = active ? max(0, 1 - age / (crack.endTime - crack.triggerTime)) : 0
        let pulse = active ? max(0, 1 - age / 0.105) : 0
        let slide = reducedMotion ? 0 : 1 - pow(max(0, 1 - age / 0.15), 2)
        impulse.alpha = CGFloat(pulse) * (reducedMotion ? 0.17 : 0.38)
        split.alpha = CGFloat(remaining) * 0.88
        for (index, plate) in plates.enumerated() {
            let direction: CGFloat = index == 0 ? -1 : 1
            plate.position = CGPoint(x: travel.x * direction * slide, y: travel.y * direction * slide)
            plate.lineWidth = 1.1 * zoom
            plate.alpha = CGFloat(remaining * (0.64 + 0.36 * pulse))
        }
    }
}

extension UIColor {
    static var iskraRust: UIColor { iskra(0x23170F) }
    static var iskraCyan: UIColor { iskra(0x64E5F4) }
    static var iskraGold: UIColor { iskra(0xFFCA7C) }
    static var iskraImpact: UIColor { iskra(0xFF5574) }
    static var iskraEnemy: UIColor { iskra(0xFF667E) }

    static func iskra(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func iskraHex(_ color: String) -> UIColor? {
        UInt32(color.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16).map(iskra)
    }
}

/// Player bearings stay on the ground, behind enemy warnings and all actors.
/// Construct the paths in combat space and project once. The direction of a
/// dash and the direction in which a turret aims are independent.
@MainActor
private final class EvolutionGroundArt: SKNode {
    private let rim = SKShapeNode()
    private let halo = SKShapeNode()
    private var thread: SpiderDriveWebArt?
    private var threadStart: Double?

    override init() {
        super.init()
        for node in [halo, rim] {
            node.lineCap = .round
            node.lineJoin = .round
            node.fillColor = .clear
            node.blendMode = .add
            addChild(node)
        }
        halo.strokeColor = UIColor(red: 0.12, green: 0.67, blue: 1, alpha: 0.24)
        rim.strokeColor = UIColor(red: 0.54, green: 0.95, blue: 1, alpha: 0.97)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func render(_ sample: EvolutionPose?, ground: CGPoint, zoom: CGFloat, reduceMotion: Bool,
                demonstration: Bool, sockets: [String: CGPoint], loadout: RobotLoadout?) {
        if let shot = sample?.web, let sample {
            if thread?.webID != shot.id || shot.startedAt != threadStart {
                thread?.removeFromParent()
                let art = SpiderDriveWebArt(shot)
                art.zPosition = 0
                addChild(art)
                thread = art
                threadStart = shot.startedAt
            }
            thread?.render(shot, at: shot.startedAt + (shot.endsAt-shot.startedAt) * sample.phase,
                           zoom: zoom, reducedMotion: reduceMotion)
        } else if let old = thread {
            old.removeFromParent()
            thread = nil
            threadStart = nil
        }
        guard let sample, sample.strength > 0, sample.move != .trapper, sample.move != .carousel || demonstration else {
            rim.isHidden = true
            halo.isHidden = true
            return
        }
        let path = CGMutablePath()
        let depth = Double(BattleScene.groundScale)
        let local = sample.move == .interceptor || sample.move == .lancet
        let cx = local ? Double(ground.x) : sample.origin.x
        let cy = local ? Double(ground.y) : sample.origin.y * depth
        let c = cos(sample.heading), s = sin(sample.heading)
        let strength = reduceMotion ? 1 : sample.strength
        func point(_ axial: Double, _ lateral: Double) -> CGPoint {
            CGPoint(x: cx + axial*c - lateral*s, y: cy + (axial*s + lateral*c)*depth)
        }
        switch sample.move {
        case .fort:
            // Match the exact plate that catches bullets, 62 wide, 28 in front.
            path.move(to: point(28, -31))
            path.addLine(to: point(28, 31))
            for sign in [-1.0, 1] {
                path.move(to: point(21, 28*sign))
                path.addLine(to: point(28, 31*sign))
                path.addLine(to: point(32, 29*sign))
                path.move(to: point(23, 3*sign))
                path.addLine(to: point(23, (4 + 19*strength)*sign))
            }
        case .serpent:
            let tip = CGPoint(x: sample.target.x, y: sample.target.y * depth)
            if !reduceMotion, sample.tailTrail.count > 1 {
                path.addLines(between: sample.tailTrail.map { CGPoint(x: $0.x, y: $0.y * depth) })
            }
            // The marker follows the last pin, never a pre-recorded arc.
            path.addEllipse(in: CGRect(x: tip.x - 2, y: tip.y - 2 * CGFloat(depth),
                                      width: 4, height: 4 * CGFloat(depth)))
        case .interceptor:
            for x in [-25.0, -17.0] {
                let offset = x - (1-strength)*5
                path.move(to: point(offset, -9))
                path.addLine(to: point(offset + 7, 0))
                path.addLine(to: point(offset, 9))
            }
        case .lancet:
            for sign in [-1.0, 1] {
                path.move(to: point(19, sign * (13 - 6*strength)))
                path.addLine(to: point(24 + 15*strength, sign * 2.8))
            }
            if demonstration, sample.phase >= 0.40, sample.phase <= 0.83 {
                let flight = (sample.phase - 0.40) / 0.43
                if let a = HeroAttachmentMotion.lancePort(loadout: loadout, sockets: sockets) {
                    let distance = 33.0 * flight
                    let tail = max(0, distance - 13)
                    path.move(to: CGPoint(x: Double(a.x) + c * tail, y: Double(a.y) + s * tail * sin(0.42)))
                    path.addLine(to: CGPoint(x: Double(a.x) + c * distance, y: Double(a.y) + s * distance * sin(0.42)))
                }
            }
        case .carousel:
            for i in 0..<6 {
                guard let tip = sockets["mg" + String(i)],
                      let wrist = sockets["auxWrist" + String(i % 4)] else { continue }
                let delta = CGPoint(x: tip.x - wrist.x, y: tip.y - wrist.y)
                let length = max(0.1, hypot(delta.x, delta.y))
                let beat = (sample.phase * 2.5 + Double(i) * 0.42).truncatingRemainder(dividingBy: 1)
                let start = CGFloat(max(0, beat - 0.32)) * 17 / length
                let finish = CGFloat(beat + 0.05) * 17 / length
                path.move(to: CGPoint(x: tip.x + delta.x * start, y: tip.y + delta.y * start))
                path.addLine(to: CGPoint(x: tip.x + delta.x * finish, y: tip.y + delta.y * finish))
            }
        case .lighthouse:
            // Three low split rings follow live target positions. While charging,
            // only the two arcs at the pilot's feet are visible.
            if sample.marks.isEmpty && sample.phase == 0 {
                for side in [0.0, Double.pi] {
                    for i in 0...9 {
                        let angle = side + Double(i) * 0.165
                        let p = CGPoint(x: Double(ground.x) + 18 * cos(angle),
                                        y: Double(ground.y) + 18 * sin(angle) * depth)
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                }
            }
            for mark in sample.marks {
                let r = 9 + (reduceMotion ? 0 : (1 - strength) * 5)
                for side in [0.0, Double.pi] {
                    for i in 0...10 {
                        let angle = side - 0.97 + Double(i) * 0.194
                        let p = CGPoint(x: mark.x + r * cos(angle), y: (mark.y + r * sin(angle)) * depth)
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                }
            }
        case .trapper: return
        }
        rim.isHidden = false
        halo.isHidden = reduceMotion
        rim.lineWidth = max(0.9, 1.25 * zoom)
        halo.lineWidth = rim.lineWidth * 4.1
        rim.alpha = CGFloat(0.34 + 0.63 * strength)
        halo.alpha = CGFloat(strength)
        rim.path = path
        halo.path = path
    }
}

/// Reuses a maximum of eight small light textures. This is separate from
/// the flying bullet because a hit can be reported on its very first tick.
@MainActor
private final class ContactTrails: SKNode {
    private var origins: [Int:CGPoint]=[:]
    private var sprites=[SKSpriteNode]()

    func sample(_ hits:[WeaponEffectState], time:Double, scale:CGFloat, floor:CGFloat,
                corrections:[Int:ShotCorrection], warnings:GroundWarningCoverage, quiet:Bool,
                emitter:(MountSlot,WeaponMountPort?)->CGPoint?) {
        guard !quiet, !hits.isEmpty else {
            origins.removeAll(keepingCapacity:true)
            isHidden=true
            return
        }
        var active=[Int:CGPoint](minimumCapacity:6)
        var used=0
        for hit in hits.reversed() where hit.weapon == .beltgun || hit.weapon == .blaster {
            guard let projectile=hit.impactProjectileID, hit.evolution != .annihilator,
                  hit.time<=time, time-hit.time<0.132 else {continue}
            let correction=corrections[projectile]
            let source:CGPoint
            if let stored=origins[hit.id] {source=stored}
            else if let c=correction {
                source=CGPoint(x:c.projectileOrigin.x+c.originDelta.x,
                               y:c.projectileOrigin.y*floor+c.originDelta.y)
            } else if hit.impactAge<0.058,let instant=emitter(hit.slot,hit.mountPort) {
                source=instant
            } else {continue}
            guard let pulse=ShotAfterglow(hit,time:time,origin:source,correction:correction,floor:floor,quiet:quiet),
                  pulse.energy>0.035 else {continue}
            let dx=pulse.contact.x-pulse.tail.x,dy=pulse.contact.y-pulse.tail.y
            let length=hypot(dx,dy)
            guard length>2 else {continue}
            if used==sprites.count {
                let glow=SKSpriteNode()
                glow.name="spent-tracer"
                glow.blendMode = .add
                addChild(glow)
                sprites.append(glow)
            }
            let sprite=sprites[used]
            let belt=hit.weapon == .beltgun
            let hex:UInt32 = belt ? hit.evolution == .burstBelt ? 0xFFA133:0xFFCE55 : 0x49DBFF
            let recipe=ProjectileLight(.tracer,tint:hex,headFraction:0.03)
            sprite.texture=BattlePlayerProjectileNode.texture(recipe)
            sprite.anchorPoint=CGPoint(x:CGFloat(recipe.anchor),y:0.5)
            sprite.position=pulse.contact
            sprite.size=ProjectileLight.paddedSize(length:length,diameter:pulse.thickness*scale*1.72)
            sprite.zRotation=atan2(dy,dx)
            let priority=warnings.opacity(from:pulse.tail,to:pulse.contact,radius:2)
            sprite.alpha=pulse.energy*(0.62+0.38*priority)*(used>3 ? 0.69:1)
            sprite.isHidden=false
            active[hit.id]=source
            used+=1
            if used==8 {break}
        }
        origins=active
        isHidden=used==0
        for node in sprites.dropFirst(used) where !node.isHidden {node.isHidden=true}
    }
}
