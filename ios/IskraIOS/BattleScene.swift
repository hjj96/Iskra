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
    private let gridColors: GridPalette
    private let floorTextureName: String
    private let showsPracticePerimeter: Bool
    private let feedback = BattleFeedback()
    private var gameSettings = GameSettings()
    var prefersReducedMotion: Bool { gameSettings.motion.reducesMotion(system: UIAccessibility.isReduceMotionEnabled) }
    private let battleCamera = SKCameraNode()
    private let floorTiles = BattleGroundTiles(side: BattleScene.floorTileSize, groundScale: BattleScene.groundScale)
    private let grid = BattleGroundTiles(side: BattleScene.gridTileSize, groundScale: BattleScene.groundScale)
    private let farFloorHaze = SKSpriteNode()
    private let worldPresentation = BattleWorldPresentation(groundScale: BattleScene.groundScale)
    private var groundWarnings = GroundWarningCoverage(groundScale: BattleScene.groundScale)
    private var paintedHammerFissureReducedMotion: Bool?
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
    private let trigonPresentation = BattleTrigonPresentation()
    private let rocketPresentation = BattleRocketPresentation()
    private let chassisPresentation: BattleChassisPresentation
    private let liveMixedHero = LiveHeroMeshPresentation(family: .mixedHero)
    private let liveEnemies = LiveEnemyMeshPresentation()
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
    private var expeditionBeaconGuide: ExpeditionBeaconGuide?
    private let skyguardTargetLockNode = SKShapeNode()
    private var skyguardTargetLockRadius: CGFloat = 0
    private let airRaidWake = SKShapeNode()
    private var sluiceCorridorGuide: SKShapeNode?
    private var sluiceCorridorLayout: (start: CGPoint, end: CGPoint, pixel: CGFloat)?
    private let muzzleSpark = SKShapeNode()
    private let muzzleCore = SKShapeNode()
    private let heroShadow = SKShapeNode(ellipseOf: CGSize(width: 40, height: 15))
    private let driveAura = SKNode()
    private let heroRing = SKShapeNode()
    private let driveOuterRing = SKShapeNode()
    private let driveWarmTicks = SKShapeNode()
    private var driveAuraEndsAt: Double?
    private let seatedSawRotor = SawRotorArt()
    private let grenadeFlightShadows = SKShapeNode()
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
    private var frostShotSpins = [Int: FrostShotSpin]()
    private var heroProjectiles = [Int: BattlePlayerProjectileNode]()
    private var shotCorrections = [Int: ShotCorrection]()
    private var sampledMountedShotOrigins = Set<Int>()
    private var webGlobs = [Int: BattleWebGlobNode]()
    private var rewards = [Int: SKSpriteNode]()
    private var warningRings = [Int: BattleWarningNode]()
    private var dockkeeperGates = [DockkeeperShutterSide: BattleDockkeeperGateNode]()
    private var reaperGhosts = [Int: BattleReaperGhostNode]()
    private let afterimageHero = LiveHeroMeshPresentation(family: .mixedHero)
    private var afterimagePose: LiveHeroMeshPresentation.Pose?
    private var activeDashSilhouette: (action: DashSilhouetteAction, fit: LiveMixedHeroFit,
                                       hidden: Set<LiveHeroMeshPresentation.MountPart>, art: DashAfterimageSilhouette)?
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

    private var previous: BattleSnapshot {
        didSet { interpolationFrame = nil }
    }
    private var interpolationFrame: InterpolationFrame?
    private var latest: BattleSnapshot
    private var phaseCameraOffset = CGPoint.zero
    private var overdriveOccludedBlink: Double?
    private var assemblyCameraZoom: CGFloat = 1
    private var assemblyCameraLift: CGFloat = 0
    private var suspendedCinematicSubframe: Double?
    private var frameTime: TimeInterval?
    private var remainder = 0.0
    private var lastHUDTime = -1.0
    private var lastCheckpointTime = 0.0
    private var lastWreckEventID = 0
    private var victoryWreckElapsed: Double?
    private var wreckViewport = CGRect.zero
    private var suspended = false
    private var dashQueued = false
    private var overdriveQueued = false
    private var beltFitting: (kit: EquippedWeapon, requestedAt: Double)?
    private var joystickTouch: UITouch?
    private var joystickOrigin = CGPoint.zero
    private var combatHeaderInset: CGFloat = 0
    private var combatDockInset: CGFloat = 0
    private var joystickCurrent = CGPoint.zero
    private var movement = Vector2.zero
    private var triangleDockSlot: MountSlot?
    private var chassisGait = ChassisGait()
    private var previousChassisGait = ChassisGait()
    private var torsoVelocity = SIMD2<Double>.zero
    private var torsoMomentum = SIMD2<Double>.zero
    private var torsoBreathMix = 0.0
    private var torsoSampleTime: Double?
    private var torsoLeanCarry = SIMD2<Double>.zero
    private var serpentineMotion = SerpentineTail()
    private var previousSerpentineMotion = SerpentineTail()
    private var mixedHeroSelection: (chassis: ChassisBuild, form: ChassisForm, loadout: RobotLoadout,
                                     fit: LiveMixedHeroFit?, sockets: Set<String>)?
    private var heroSockets: [String: CGPoint] = [:]
    private var preparedAssemblyID: Int?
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

    private struct ShotCorrection {
        let originDelta: CGPoint
        let projectileOrigin: Vector2
        let duration: Double
        let holdsElevation: Bool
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
         startingPracticeScenario: WorkshopPracticeScenario? = nil, startingOperation: OperationID? = nil,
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
                            startingPracticeScenario: startingPracticeScenario, startingOperation: startingOperation,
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
        gridColors = Self.gridPalette(for: selectedMap, arena: supplementalSector?.definition.palette, operation: usesOperationFloor)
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
        super.init(size: CGSize(width: 390, height: 844))
        scaleMode = .resizeFill
        backgroundColor = .iskra(gridColors.ground)
        isUserInteractionEnabled = true
        if restoredBattle != nil {
            suspended = true
            feedback.setSuspended(true)
            battleEffects.seedRestoredDrivePulse(from: initial)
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
        sizeCameraAndGrid()
        let initialBuild = initial.chassisAssembly?.displayChassis ?? initial.chassis
        if let mixed = LiveMixedHeroFit.match(robot: robot, chassis: initialBuild, loadout: initial.loadout,
                                              displayForm: initial.chassisAssembly?.displayForm) {
            LiveHeroMeshPresentation.prepareMixedHero(mixed)
        }
        let scheduledBosses = startingSupplementalExpedition?.definition.bossSchedule.map(\.id) ?? selectedMap.data.bosses
        if scheduledBosses.contains(.hammer) { LiveHammerMeshPresentation.prepareTransition(sector: bossAssetSector) }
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
        expeditionBeaconGuide?.removeFromParent()
        expeditionBeaconGuide = nil
        battleEffects.clearDriveIntake()
        finishVictoryWreck()
        battleEffects.clearBossLock()
        stopInput()
        resetClock()
        rocketPresentation.clearReleasedWakes()
        frostShotSpins.removeAll(keepingCapacity: true)
        sampledMountedShotOrigins.removeAll(keepingCapacity: true)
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
        afterimageHero.recycle()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        if oldSize != size, joystickTouch != nil { releaseJoystick() }
        sizeCameraAndGrid()
        renderWorld(fraction: suspendedCinematicSubframe.map { CGFloat($0 / Self.tick) } ?? 1,
                    subframe: suspendedCinematicSubframe ?? 0)
    }

    override func update(_ currentTime: TimeInterval) {
        let controllerMovement = pollGamepad?() ?? .zero
        guard !suspended else {
            resetClock(preservingHeroPose: suspendedCinematicSubframe != nil)
            return
        }
        guard latest.phase == .playing else {
            if showsVictoryWreck { advanceVictoryWreck(to: currentTime) } else { resetClock() }
            return
        }
        defer { frameTime = currentTime }
        guard let frameTime else { return }

        // Bound catch-up after a stall. Foregrounding always starts with a fresh clock.
        remainder += min(max(currentTime - frameTime, 0), 5 * Self.tick)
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
            // Blink already moved the pilot. The reveal owns these display
            // frames, so never replay this phase split from its old takeoff.
            if let phase = latest.phaseBlinkSplit,
               latest.overdriveTransitionElapsed != nil || previous.overdriveTransitionElapsed != nil {
                overdriveOccludedBlink = phase.startedAt
            } else if latest.phaseBlinkSplit == nil {
                overdriveOccludedBlink = nil
            }
            advanceSkitterGaits()
            let visualStep = latest.visualTime - previous.visualTime
            advancePhaseCamera(seconds: visualStep)
            advanceAssemblyCamera(seconds: visualStep)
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
        }
        let phaseChanged = latest.phase != .playing
        if phaseChanged { stopInput() }
        renderWorld(fraction: phaseChanged ? 1 : CGFloat(remainder / Self.tick), subframe: phaseChanged ? 0 : remainder)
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
            if phaseChanged || morphChanged || assemblyChanged || salvageChanged || latest.visualTime - lastHUDTime >= 0.099 {
                publishSnapshot()
            }
        }
    }

    func requestDash() {
        guard !suspended, latest.phase == .playing, latest.overdriveTransitionElapsed == nil,
              latest.chassisAssembly == nil, !latest.bossSalvagePending else { return }
        dashQueued = true
    }

    func requestOverdrive() {
        guard !suspended, latest.phase == .playing, latest.overdriveTransitionElapsed == nil,
              latest.chassisAssembly == nil, !latest.bossSalvagePending else { return }
        overdriveQueued = true
    }

    func setSuspended(_ suspended: Bool) {
        guard self.suspended != suspended else { return }
        if suspended, latest.phase == .playing,
           latest.phaseBlinkSplit != nil || latest.playerDashSplit != nil
            || phaseCameraOffset != .zero || latest.chassisAssembly != nil
            || assemblyCameraZoom != 1 || assemblyCameraLift != 0 || driveMotionNeedsRedraw {
            suspendedCinematicSubframe = remainder
        }
        if suspended, latest.phase == .playing, beltFitting != nil {
            suspendedCinematicSubframe = remainder
        }
        self.suspended = suspended
        feedback.setSuspended(suspended)
        if suspended { finishVictoryWreck() }
        stopInput()
        // The interpolated camera, body and attachments must freeze together.
        resetClock(preservingHeroPose: suspendedCinematicSubframe != nil)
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

    private static let driveAuraReleaseDuration = 0.32

    private var driveMotionNeedsRedraw: Bool {
        guard latest.phase == .playing, latest.result == nil else { return false }
        // Both snapshots may contribute to the displayed reveal or cooldown.
        if latest.isOverdriven || previous.isOverdriven
            || latest.overdriveTransitionElapsed != nil || previous.overdriveTransitionElapsed != nil
            || (driveAura.parent != nil && !driveAura.isHidden) { return true }

        // Find the same in-flight floor release after Reduce Motion has hidden
        // the node, so toggling it off at the frozen pose can restore the trace.
        guard let end = driveAuraEndsAt else { return false }
        let subframe = suspendedCinematicSubframe ?? (!suspended ? remainder : nil)
        let time = gameplayTime(fraction: subframe.map { CGFloat($0 / Self.tick) } ?? 1)
        let age = time - end
        return age >= 0 && age < Self.driveAuraReleaseDuration
    }

    private func refreshMotionPreference() {
        let reducedMotion = prefersReducedMotion
        battle.setChassisAssemblyReducedMotion(reducedMotion)
        // No frame loop repaints a paused fissure. Reuse its frozen slice once
        // when the effective motion setting actually differs from the drawn one.
        let hammerMotionChanged = (suspended || latest.phase != .playing) && latest.result == nil
            && (paintedHammerFissureReducedMotion.map { $0 != reducedMotion } ?? false)
        let redraw = latest.phaseBlinkSplit != nil || latest.playerDashSplit != nil
            || latest.chassisAssembly != nil || latest.bossSalvagePending
            || assemblyCameraZoom != 1 || assemblyCameraLift != 0 || hammerMotionChanged
        if redraw || beltFitting != nil || driveMotionNeedsRedraw {
            let subframe = suspendedCinematicSubframe ?? (!suspended && latest.phase == .playing ? remainder : nil)
            renderWorld(fraction: subframe.map { CGFloat($0 / Self.tick) } ?? 1, subframe: subframe ?? 0)
        }
        if reducedMotion {
            battleEffects.clearDriveIntake()
            bossWrecks.clear()
            finishVictoryWreck()
            dashAfterimagePresentation.render([], time: latest.visualTime, viewport: .zero, reduceMotion: true, silhouette: nil)
        }
    }

    func chooseUpgrade(_ upgrade: Upgrade) {
        guard latest.phase == .choosingUpgrade else { return }
        beltFitting = nil
        battle.choose(upgrade)
        finishCommand()
    }

    func chooseArmory(_ choice: ArmoryChoice) {
        guard latest.phase == .choosingUpgrade else { return }
        let upgradingBelt: Bool
        if case .evolve(.beltgun, _) = choice.kind { upgradingBelt = true } else { upgradingBelt = false }
        let oldBelt = latest.loadout?[.beltgun]
        beltFitting = nil
        battle.choose(choice)
        if upgradingBelt {
            let committed = battle.snapshot
            if committed.phase == .playing,
               let kit = committed.loadout?[.beltgun], kit.evolution != nil, kit != oldBelt,
               kit.slot == .armL || kit.slot == .armR {
                beltFitting = (kit, committed.visualTime)
            }
        }
        finishCommand()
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

    func repositionChassisWeapon(_ weapon: WeaponID, to slot: MountSlot) {
        guard suspended, battle.repositionChassisWeapon(weapon, to: slot) else { return }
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

    func setEvolutionPlan(_ evolution: EvolutionID) -> Bool {
        guard suspended, battle.setEvolutionPlan(evolution) else { return false }
        finishCommand()
        return true
    }

    func rerollArmory() {
        guard latest.phase == .choosingUpgrade, battle.rerollArmoryChoices() else { return }
        finishCommand()
    }

    func banishArmory(_ choice: ArmoryChoice) {
        guard latest.phase == .choosingUpgrade, battle.banish(choice) else { return }
        finishCommand()
    }

    func withdraw() {
        guard latest.result == nil else { return }
        battle.withdraw()
        finishCommand()
    }

    private func finishCommand() {
        latest = battle.snapshot
        previous = latest
        stopInput()
        resetClock()
        renderWorld(fraction: 1)
        feedback.observe(snapshot: latest)
        saveCheckpoint(immediate: suspended)
        publishSnapshot()
    }

    private func resetClock(preservingHeroPose: Bool = false) {
        frameTime = nil
        remainder = 0
        guard !preservingHeroPose else { return }
        torsoVelocity = .zero
        torsoMomentum = .zero
        torsoBreathMix = 0
        torsoSampleTime = nil
        torsoLeanCarry = .zero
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
        let time = latest.visualTime + advanced
        let reduceMotion = prefersReducedMotion
        bossWrecks.render(time: time, viewport: wreckViewport, reduceMotion: reduceMotion)
        if advanced >= BattleBossWreckPresentation.endingHold || !bossWrecks.isActive {
            finishVictoryWreck()
            return
        }
        battleEffects.advanceVictoryRupture(from: latest.visualEvents, wreckEventIDs: bossWrecks.activeEventIDs,
                                           at: time, viewport: wreckViewport, reduceMotion: reduceMotion)
    }

    private func finishVictoryWreck() {
        guard showsVictoryWreck else { return }
        victoryWreckElapsed = nil
        bossWrecks.clear()
        battleEffects.clearVictoryRupture()
        resetClock()
        publishSnapshot()
    }

    private func configureLayers() {
        grid.zPosition = 0.1
        // Quiet the decorative blueprint lattice on the Orbit campaign map.
        // Interactions and warning layers have their own nodes and opacity.
        if mapID == .orbit, latest.campaignRoute?.sector == .orbit, latest.operation == nil, !latest.isPractice,
           latest.supplementalArena == nil, latest.supplementalExpeditionWorld == nil {
            grid.alpha = 0.66
        }
        dashAfterimagePresentation.zPosition = 1.75
        armoryPresentation.groundCueLayer.zPosition = 1.6
        phaseBlinkArt.zPosition = 1.8
        phaseBlinkEffects.zPosition = 1.9
        threats.zPosition = BattleThreatLayer.ground
        battleEffects.zPosition = 3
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
        grenadeFlightShadows.name = "grenade-flight-ground-shadows"
        grenadeFlightShadows.strokeColor = .clear
        grenadeFlightShadows.fillColor = UIColor.black.withAlphaComponent(0.28)
        grenadeFlightShadows.zPosition = -0.1
        armoryPresentation.groundCueLayer.addChild(grenadeFlightShadows)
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
        farFloorHaze.texture = Self.makeFarFloorTexture(ground: gridColors.ground)
        farFloorHaze.anchorPoint = CGPoint(x: 0.5, y: 1)
        farFloorHaze.zPosition = 0.15
        addChild(farFloorHaze)
        battleCamera.addChild(uiOverlay)
        battleCamera.addChild(phaseBlinkEffects.speedLines)
        uiOverlay.zPosition = 100

        // The chamber darkens the arena and enemies behind the staged robot.
        assemblyDim.zPosition = 70
        assemblyDim.isHidden = true
        battleCamera.addChild(assemblyDim)
        assemblyExposure.texture = Self.makeAssemblyExposureTexture()
        assemblyExposure.blendMode = .add
        assemblyExposure.zPosition = 75
        assemblyExposure.isHidden = true
        battleCamera.addChild(assemblyExposure)
        assemblyArt.zPosition = 77
        addChild(assemblyArt)
        assemblyArt.speedLines.zPosition = 90
        battleCamera.addChild(assemblyArt.speedLines)

        heroShadow.fillColor = UIColor.black.withAlphaComponent(0.52)
        heroShadow.lineWidth = 0
        // Keep the actors parent, but draw below the readable floor rims.
        heroShadow.zPosition = BattleThreatLayer.floorEdge - actors.zPosition - 0.05
        actors.addChild(heroShadow)
        configureDriveAura()
        configureHeroLocator()
        liveMixedHero.isHidden = true
        actors.addChild(liveMixedHero)
        seatedSawRotor.isHidden = true
        actors.addChild(seatedSawRotor)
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
        actors.addChild(trigonPresentation)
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
        floorTiles.cover(visibleSize, texture: floorTexture)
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

    private func advanceAssemblyCamera(seconds: Double) {
        let state = latest.chassisAssembly
        guard state != nil || assemblyCameraZoom != 1 || assemblyCameraLift != 0 else { return }
        let quiet = prefersReducedMotion
        let frame = AssemblyArt.framing(state, reduceMotion: quiet)
        let lift = assemblyFocus(state, elapsed: state?.elapsed, frame: frame, reduceMotion: quiet)
        assemblyCameraZoom = Self.cameraApproach(assemblyCameraZoom, target: frame.zoom, seconds: seconds, rate: 10)
        assemblyCameraLift = Self.cameraApproach(assemblyCameraLift, target: lift, seconds: seconds, rate: 8)
        if state == nil {
            if abs(assemblyCameraZoom - 1) < 0.0001 { assemblyCameraZoom = 1 }
            if abs(assemblyCameraLift) < 0.01 { assemblyCameraLift = 0 }
        }
    }

    private static func cameraApproach(_ value: CGFloat, target: CGFloat, seconds: Double, rate: Double) -> CGFloat {
        target + (value - target) * CGFloat(exp(-seconds * rate))
    }

    private func assemblyFocus(_ state: ChassisAssembly?, elapsed: Double?, frame: AssemblyArt.Frame,
                               reduceMotion: Bool) -> CGFloat {
        guard let state, let elapsed, !reduceMotion else { return 0 }
        let arrival = min(1, elapsed / (state.compact ? 0.12 : 0.26))
        let departure = min(1, max(0, (state.duration - elapsed) / (state.compact ? 0.18 : 0.35)))
        let focus = frame.montageFocus ?? CGFloat(arrival * departure * departure * (3 - 2 * departure))
        let installed = min(1, max(0, (elapsed - state.commitTime) / 0.20))
        let formScale = state.beforeForm.scale + (state.afterForm.scale - state.beforeForm.scale) * installed
        let bodyCenter = 28 * robotID.prototype.buildScale * formScale
        return (CGFloat(bodyCenter) + frame.subjectLift) * focus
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
        let assembly = latest.chassisAssembly
        let assemblyTime = assemblyElapsed(assembly, subframe: subframe, reduceMotion: reducedMotion)
        let framing = AssemblyArt.framing(assembly, elapsed: assemblyTime, reduceMotion: reducedMotion)
        let latestPosition = Self.project(latest.playerPosition)
        // Collision resolves the teleport immediately. Never interpolate a physical player across it.
        let position = beginsPhaseBlink
            ? latestPosition
            : Self.interpolate(previous.playerPosition, latest.playerPosition, fraction: fraction)
        let elapsed = renderTime(fraction: fraction)
        assemblyArt.renderSpeedLines(speed: framing.speed, time: elapsed, size: size)
        let battleTime = gameplayTime(fraction: fraction)
        let spiderLeap = assembly == nil ? heroSpiderLeap(at: battleTime) : nil
        let authoritativeBlink = latest.phaseBlinkSplit
        let blinkWasOccluded = authoritativeBlink.map { $0.startedAt == overdriveOccludedBlink } ?? false
        let blink = blinkWasOccluded ? nil : authoritativeBlink
        let isMorphing = latest.overdriveTransitionElapsed != nil || assembly != nil
        let splitElapsed = (blink?.elapsed ?? 0) + (isMorphing ? 0 : subframe)
        let activeSplit = splitElapsed < PhaseBlinkSplit.duration ? blink : nil
        // Core retires a split at the latest tick, but drawing may still
        // sample before its end. Retain only a natural expiry, never an
        // interrupted dash, and only using the already-resolved destination.
        let lastOrdinaryDash: PhaseBlinkSplit?
        if !reducedMotion, !isMorphing, !blinkWasOccluded, activeSplit == nil, latest.playerDashSplit == nil,
           latest.phase == .playing, latest.result == nil, let earlier = previous.playerDashSplit,
           earlier.elapsed >= earlier.travelTime,
           elapsed >= previous.visualTime, elapsed < latest.visualTime {
            let sampled = earlier.elapsed + (elapsed - previous.visualTime)
            let latestAge = earlier.elapsed + (latest.visualTime - previous.visualTime)
            lastOrdinaryDash = sampled < earlier.totalTime && latestAge >= earlier.totalTime - 1e-8 ? earlier : nil
        } else {
            lastOrdinaryDash = nil
        }
        let split = reducedMotion || isMorphing ? nil : activeSplit ?? latest.playerDashSplit ?? lastOrdinaryDash
        let visualSplitElapsed = activeSplit != nil ? splitElapsed
            : lastOrdinaryDash.map { max(0, $0.elapsed + (elapsed - previous.visualTime)) }
                ?? max(0, (split?.elapsed ?? 0) - (latest.visualTime - elapsed))
        let phasePose = phaseBlinkArt.render(split: split, elapsed: visualSplitElapsed,
                                             heroAt: position, robot: robotID, formScale: latest.chassis?.form.scale ?? 1)
        let cameraTarget = authoritativeBlink == nil ? position : latestPosition
        let retention = CGFloat(exp(-subframe * Self.phaseCameraFollowRate))
        let assemblyLiftTarget = assemblyFocus(assembly, elapsed: assemblyTime, frame: framing,
                                               reduceMotion: reducedMotion)
        let cinematicLift = reducedMotion ? 0 : Self.cameraApproach(assemblyCameraLift, target: assemblyLiftTarget,
                                                                    seconds: subframe, rate: 8)
        let cinematicZoom = reducedMotion ? 1 : Self.cameraApproach(assemblyCameraZoom, target: framing.zoom,
                                                                    seconds: subframe, rate: 10)
        let cameraOffset: CGPoint = reducedMotion ? .zero : phaseCameraOffset
        let groundCamera = CGPoint(x: cameraTarget.x + cameraOffset.x * retention,
                                   y: cameraTarget.y + cameraOffset.y * retention)
        let centeredCamera = CGPoint(x: groundCamera.x, y: groundCamera.y + cinematicLift)
        let lensScale = cameraScale(at: elapsed, reduceMotion: reducedMotion) / cinematicZoom
        let impact = assemblyImpact(subframe: subframe, scale: lensScale, reduceMotion: reducedMotion)
        let scale = lensScale / impact.zoom
        if battleCamera.xScale != scale { battleCamera.setScale(scale) }
        let visibleWidth = size.width * scale
        let visibleHeight = size.height * scale
        let groundedView = CGRect(x: centeredCamera.x - visibleWidth / 2, y: centeredCamera.y - visibleHeight / 2,
                                  width: visibleWidth, height: visibleHeight)
        let bossJolt = assembly == nil
            ? matriarchLandingJolt(at: elapsed, within: groundedView, scale: scale, reduceMotion: reducedMotion) : .zero
        let heroJolt = assembly == nil
            ? spiderLandingJolt(at: battleTime, scale: scale, reduceMotion: reducedMotion) : .zero
        let jolt = CGPoint(x: bossJolt.x + heroJolt.x + impact.offset.x,
                           y: bossJolt.y + heroJolt.y + impact.offset.y)
        battleCamera.position = CGPoint(x: centeredCamera.x + jolt.x, y: centeredCamera.y + jolt.y)
        floorTiles.place(around: battleCamera.position)
        grid.place(around: battleCamera.position)
        let viewport = groundedView.offsetBy(dx: jolt.x, dy: jolt.y)
        wreckViewport = viewport
        assemblyDim.isHidden = framing.dim <= 0
        if !assemblyDim.isHidden {
            assemblyDim.alpha = framing.dim
            if assemblyDim.size != size { assemblyDim.size = size }
        }
        if !reducedMotion, latest.chassis?.hasBranch(.legs, .b, minimumRank: 5) == true {
            phaseBlinkEffects.prepare(texture: { texture(named: $0) })
        }
        let showsPhaseBursts = phaseBlinkEffects.render(split: blink, time: elapsed, viewport: viewport, size: size,
                                                        motion: activeSplit != nil && !isMorphing,
                                                        reduceMotion: reducedMotion, cameraScale: scale)
        farFloorHaze.position = CGPoint(x: viewport.midX, y: viewport.maxY)
        let hazeSize = CGSize(width: viewport.width, height: viewport.height * 0.6)
        if farFloorHaze.size != hazeSize { farFloorHaze.size = hazeSize }
        let interpolation = interpolationFrame ?? InterpolationFrame(previous)
        interpolationFrame = interpolation
        let battleViewport = PrototypeOverdriveViewport(
            center: Vector2(x: Double(groundCamera.x), y: Double(groundCamera.y / Self.groundScale)),
            halfExtent: Vector2(x: Double(size.width * lensScale / 2),
                                y: Double(size.height * lensScale / (2 * Self.groundScale)))
        )
        encounterViewport = battleViewport
        battle.setPrototypeOverdriveViewport(battleViewport)
        let lift = assembly == nil
            ? CGFloat(spiderLeap?.lift ?? previous.chassisLift + (latest.chassisLift - previous.chassisLift) * Double(fraction)) : 0
        let heroRadius = CGFloat(latest.playerRadius)
        let heroBody = CGPoint(x: position.x, y: position.y + lift + heroRadius * 0.92)
        groundWarnings.removeAll()
        worldPresentation.render(latest, operation: latest.operation, viewport: viewport, warnings: &groundWarnings,
                                 reduceMotion: reducedMotion, cameraScale: scale,
                                 hudInsets: (combatHeaderInset * scale, combatDockInset * scale),
                                 occlusionGround: position, occlusionBody: heroBody) { actors.zPosition + depth(at: $0) }
        renderExpeditionBeaconGuide(hero: position, scale: scale)
        let heading = latest.playerOrientation
        let fitting = assemblyArt.motion(assembly, elapsed: assemblyTime, torso: heading.torsoHeading,
                                         legs: heading.legsHeading, reduceMotion: reducedMotion)
        let showsAssembly = fitting != nil
        heroSockets = renderHero(at: position, time: elapsed, fraction: fraction, lift: lift, spiderLeap: spiderLeap,
                                 split: phasePose == nil ? nil : split, splitElapsed: visualSplitElapsed,
                                 assembly: assembly, fitting: fitting, reduceMotion: reducedMotion)
        assemblyArt.render(assembly, elapsed: assemblyTime, heroAt: position, motion: fitting,
                           sockets: heroSockets, viewport: viewport)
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
        heroShadow.alpha = phasePose == nil && assembly == nil ? 1 : 0.26
        let showsBlinkAfterimages = renderDashAfterimages(at: elapsed, viewport: viewport, reduceMotion: reducedMotion)
        renderCoreShieldLinks(from: interpolation.enemies, fraction: fraction, viewport: viewport, reduceMotion: reducedMotion)
        captureBossWrecks(reduceMotion: reducedMotion)
        let protectHero = !showsAssembly && phasePose == nil && latest.phase == .playing
        let enemyArt = renderEnemies(from: interpolation.enemies, fraction: fraction, time: elapsed,
                                     heroAt: position, heroBody: protectHero ? heroBody : nil,
                                     viewport: viewport, reduceMotion: reducedMotion)
        bossWrecks.render(time: elapsed + (victoryWreckElapsed ?? 0), viewport: viewport, reduceMotion: reducedMotion)
        renderFieldCaches(viewport: viewport)
        chassisPresentation.renderAllies(latest.chassisAllies, previous: previous.chassisAllies, fraction: fraction,
                                       viewport: viewport, reduceMotion: reducedMotion, cameraScale: scale,
                                       hacker: latest.chassis?.parameters(for: .hacker), depth: depth(at:),
                                       texture: { texture(named: $0) })
        let orbitals = renderShots(from: interpolation.projectiles, heroAt: position, fraction: fraction,
                                    viewport: viewport, reduceMotion: reducedMotion)
        renderWebGlobs(from: interpolation.webs, fraction: fraction, viewport: viewport)
        renderRewards(from: interpolation.pickups, fraction: fraction, viewport: viewport)
        renderTelegraphs(at: elapsed, in: viewport, reduceMotion: reducedMotion)
        renderDockkeeperShutters(at: elapsed, in: viewport)
        renderReaperGhosts(at: elapsed, in: viewport, fraction: fraction)
        let suppressPhaseBeam = blink != nil || showsBlinkAfterimages
        let chassisEffects = latest.chassisEffects.filter {
            guard $0.mechanic == .phaseBlink else { return true }
            return !(($0.kind == .beam && suppressPhaseBeam) || ($0.kind == .blast && showsPhaseBursts))
        }
        armoryPresentation.renderEffects(latest.weaponEffects, chassis: chassisEffects,
                                         editions: latest.editionEvents, prototype: latest.prototypeOverdriveEffects, time: elapsed,
                                         reducedMotion: reducedMotion, zoom: scale,
                                         siegeAim: latest.siegeAim,
                                         warnings: groundWarnings,
                                         protectedFlameArea: protectHero ? CGRect(
                                            x: heroBody.x - heroRadius * 1.65, y: heroBody.y - heroRadius * 1.45,
                                            width: heroRadius * 3.3, height: heroRadius * 2.9
                                         ) : nil,
                                         chassisEmitter: heroChassisEmitter(named:))
        let hiveBaySocket: ((Double) -> CGPoint?)?
        if enemyArt.usesLiveHive {
            hiveBaySocket = { [liveHive] heading in liveHive.baySocket(matchingHeading: heading) }
        } else {
            hiveBaySocket = nil
        }
        let driveIntakeAnchor = protectHero && latest.overdriveTransitionElapsed != nil
            ? heroSockets["core"].map { core in
                BattleEffects.DriveIntakeAnchor(core: core,
                                               relativeDepth: actors.zPosition + depth(at: position) - battleEffects.zPosition,
                                               zoom: scale)
            } : nil
        battleEffects.render(snapshot: latest, heroAt: position, orbitals: orbitals, viewport: viewport,
                             reduceMotion: reducedMotion, wardenPulseOrigin: enemyArt.wardenPulseOrigin,
                             hiveBaySocket: hiveBaySocket,
                             hiveSpiderTetherEnd: hiveSpiderTetherEnd(at: position, lift: lift), phaseBlink: activeSplit,
                             assemblyAnchor: assemblyArt.installationAnchor, hammerUsesFrost: mapID == .cryo,
                             hammerTelegraphs: (elapsed < latest.visualTime ? previous : latest).telegraphs,
                             hammerStrikeOrigin: liveHammer.socket(named: "hammerStrike"),
                             visualTime: elapsed, bossWreckEventIDs: bossWrecks.activeEventIDs,
                             driveIntakeAnchor: driveIntakeAnchor,
                             bossVisualSnapshot: elapsed >= latest.visualTime ? latest : previous)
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
            guard bossWrecks.begin(id: event.id, pieces: pieces, origin: Self.project(event.position),
                                   radius: CGFloat(event.radius), time: event.time, duration: duration) else { continue }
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
        let silhouette: DashAfterimageSilhouette?
        if let newest = active.last {
            silhouette = dashSilhouette(for: newest)
        } else {
            activeDashSilhouette = nil
            silhouette = nil
        }
        dashAfterimagePresentation.render(active, time: time, viewport: viewport, reduceMotion: false, silhouette: silhouette)
        return silhouette != nil && active.contains { $0.kind == .phaseBlink }
    }

    private func dashSilhouette(for sample: PlayerDashAfterimage) -> DashAfterimageSilhouette? {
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
        guard afterimageHero.renderPreview(fit: fit, pose: pose, at: .zero, depth: 0),
              let sprite = afterimageHero.childNode(withName: LiveHeroMeshPresentation.AssetFamily.mixedHero.spriteName) as? SKSpriteNode,
              let texture = sprite.texture else { return nil }
        let art = DashAfterimageSilhouette(texture: texture, size: sprite.size, anchor: sprite.anchorPoint)
        afterimageHero.recycle()
        activeDashSilhouette = (action, fit, pose.hiddenMountParts, art)
        return art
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

    private static func dashGaitBlend(_ split: PhaseBlinkSplit, elapsed: Double) -> Double {
        guard split.travelTime > 0, split.origin != split.destination else { return 0 }
        // The gait clock already holds the last phase during a dash. Fade
        // that actual pose into separation, then meet the same gait blend at
        // the end of the existing seat interval, not a new walk cycle.
        let release = min(0.080, split.travelTime * 0.32)
        let leaving = 1 - driveCueEase(elapsed / release)
        let seating = driveCueEase((elapsed - split.travelTime) / PhaseBlinkSplit.settleDuration)
        return max(leaving, seating)
    }

    private func renderHero(at position: CGPoint, time: Double, fraction: CGFloat, lift: CGFloat,
                            spiderLeap: SpiderLeapPose?, split: PhaseBlinkSplit?, splitElapsed: Double,
                            assembly: ChassisAssembly?, fitting: AssemblyArt.Motion?, reduceMotion: Bool) -> [String: CGPoint] {
        let build = fitting?.build ?? assembly?.displayChassis ?? latest.chassis ?? standardChassis
        let loadout = latest.loadout ?? RobotLoadout()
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
        if mixedHeroSelection?.chassis != build || mixedHeroSelection?.form != displayForm || mixedHeroSelection?.loadout != loadout {
            let fit = LiveMixedHeroFit.match(robot: robotID, chassis: build, loadout: loadout, displayForm: displayForm)
            mixedHeroSelection = (build, displayForm, loadout, fit, BattleArmoryPresentation.requiredLiveSockets(for: loadout))
            mixedHeroRackLaunches.removeAll(keepingCapacity: true)
        }

        heroShadow.position = position
        driveAura.isHidden = true
        seatedSawRotor.isHidden = true
        trigonPresentation.hideMounted()
        muzzleSpark.isHidden = true
        guard let selection = mixedHeroSelection, let fit = selection.fit else { return [:] }
        let before = previous.playerOrientation
        let current = latest.playerOrientation
        let blend = Double(fraction)
        let modelScale = ChassisGait.modelScale(robot: robotID, formScale: build.form.scale)
        let formScale = displayForm.scale
        let displayScale = formScale / build.form.scale
        let transitioning = latest.overdriveTransitionElapsed != nil
        let dashing = assembly == nil && split == nil && !transitioning && (spiderLeap != nil || usesHeroDashPose)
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
        var lean = 0.0
        if dashing, spiderLeap == nil, !reduceMotion {
            let prior = previous.isDashPoseActive ? previous.dashProgress : 0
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
        let walking = !reduceMotion && assembly == nil && !transitioning && split == nil && !dashing
        let spider = walking && build.hasBranch(.legs, .c) && !build.hovers ? spiderMotion(fraction: fraction) : nil
        var splitGait: Double
        let legsModule = build[.legs]
        let normalFeet = !build.hovers && (legsModule.rank < ChassisBuild.branchRank
                                           || legsModule.branch == .d || legsModule.branch == .f)
        if !reduceMotion, assembly == nil, !transitioning, normalFeet, let split,
           latest.playerDashSplit?.startedAt == split.startedAt {
            splitGait = Self.dashGaitBlend(split, elapsed: splitElapsed)
        } else if !reduceMotion, assembly == nil, transitioning, normalFeet, !dashing, split == nil,
                  latest.phaseBlinkSplit == nil, latest.playerDashSplit == nil {
            // Carry the current step, not a new walk cycle. Match the same
            // visual clock used by overdriveMotion, including its last tick.
            let revealAge: Double?
            if let currentIntro = latest.overdriveTransitionElapsed {
                revealAge = currentIntro - (latest.visualTime - time)
            } else if latest.isOverdriven, let trailingIntro = previous.overdriveTransitionElapsed {
                revealAge = trailingIntro + (time - previous.visualTime)
            } else {
                revealAge = nil
            }
            if let revealAge {
                // Ease into a planted pose during precharge, and meet the
                // actual gait sample again at the end of the reveal.
                let distanceToEdge = min(revealAge, 0.85 - revealAge)
                splitGait = 1 - Self.driveCueEase(distanceToEdge / 0.10)
            } else {
                splitGait = 0
            }
        } else {
            splitGait = 0
        }
        if splitGait == 0, !reduceMotion, assembly == nil, !transitioning, normalFeet, let split,
           latest.playerDashSplit == nil, previous.playerDashSplit?.startedAt == split.startedAt {
            // Same held gait sample when renderWorld retains the expiring snapshot.
            splitGait = Self.dashGaitBlend(split, elapsed: splitElapsed)
        }
        let weight = walking ? (spider?.weight ?? stride.weight) : stride.weight * splitGait
        let recoil = reduceMotion ? 0 : max(0, 1 - shotAge / Self.recoilDuration)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: torso, legsHeading: legs, headHeading: head,
                                                 stridePhase: weight > 0 ? (spider?.phase ?? stride.phase) : 0,
                                                 strideWeight: weight, recoil: recoil)
        pose.dashLean = lean
        pose.spiderFold = reduceMotion ? 0 : (spiderLeap?.fold ?? 0)
        if !reduceMotion, build.hasBranch(.legs, .a) {
            pose.mixedTreadPhase = chassisGait.treadMotion(from: previousChassisGait, fraction: blend)
        }
        if !reduceMotion, fitting == nil, build.hasBranch(.legs, .g) {
            let earlier = previousSerpentineMotion.joints(heading: before.legsHeading, scale: modelScale)
            let later = serpentineMotion.joints(heading: current.legsHeading, scale: modelScale)
            pose.mixedTailJoints = zip(earlier, later).map { old, new in
                SIMD2(old.x + (new.x - old.x) * blend,
                      (old.y + (new.y - old.y) * blend) * Double(Self.groundScale))
            }
        }
        if robotID == .goliath {
            let turn = atan2(sin(head - torso), cos(head - torso))
            pose.mixedHeadLift = 0.65 * min(2 * abs(turn), 1)
        }
        applyMountMotion(to: &pose, loadout: loadout, time: time, reduceMotion: reduceMotion)
        // The chassis mesh keeps the fork; this same rotor art is used for
        // seated and airborne states. Use the complete mesh while it splits.
        let mountedSaw = split == nil && assembly == nil ? loadout[WeaponID.saw] : nil
        if let mountedSaw { pose.hiddenMountParts.insert(.saw(slot: mountedSaw.slot.rawValue)) }
        let mountedTrigon = split == nil && assembly == nil ? loadout[WeaponID.trigon] : nil
        let trigonPorts = mountedTrigon?.evolution == .triad ? 2 : 1
        if let mountedTrigon {
            for port in 0..<trigonPorts {
                pose.hiddenMountParts.insert(.triangle(slot: mountedTrigon.slot.rawValue, port: port))
            }
        }
        let overdrive = overdriveMotion(at: time, fraction: fraction, reduceMotion: reduceMotion)
        let gameTime = gameplayTime(fraction: fraction)
        let shellHeat = overdriveShellHeat(overdrive.boost, at: gameTime, reduceMotion: reduceMotion)
        pose.driveBoost = shellHeat
        pose.heroRadiance = (reduceMotion ? 0.44 : 0.55) + (reduceMotion ? 0.23 : 0.45) * shellHeat
        let liveMotion = !reduceMotion && assembly == nil && split == nil && !transitioning && !dashing
        // A powered reveal stops driving the locomotion pose, but shouldn't
        // discard its inertia. Never carry it into a split or staged fitting.
        let carryBodyMotion = !reduceMotion && assembly == nil && split == nil && !dashing
        let motion = bodyFollowThrough(at: time, heading: torso, enabled: carryBodyMotion, tracksMovement: liveMotion)
        pose.upperLean = motion
        if carryBodyMotion {
            let movement = min(1, hypot(torsoVelocity.x, torsoVelocity.y))
            pose.upperBreath = torsoBreathMix * (1 - movement) * 0.35 * sin(time * 2.3)
        }
        if liveMotion {
            // Legs keep the footfall path; the waist carries the lean, and
            // the head and weapon sockets follow the same articulated pose.
            let kick = max(recoil, pose.weaponRecoil.values.max() ?? 0)
            pose.upperLean = motion + SIMD2(0, -0.082 * kick)
            // Preserve only the displayed torso offset in world space.
            // A new live sample has already cleared the previous carry.
            if kick > 0 {
                torsoLeanCarry = SIMD2(cos(torso), sin(torso)) * (pose.upperLean.y - motion.y)
            }
            if let saw = loadout[WeaponID.saw] {
                // Saw launches emit a .shot cue, not the gun recoil signal.
                // Keep its response on the wrist; don't feed it into body lean
                // or restart it when a returning rotor clears the cradle mask.
                let channel = saw.slot.rawValue
                var followThrough = 0.0
                for effects in [previous.weaponEffects, latest.weaponEffects] {
                    for effect in effects where effect.kind == .shot && effect.weapon == .saw
                        && effect.slot == saw.slot && effect.evolution == saw.evolution && effect.usesMountedOrigin {
                        let amount = HeroAttachmentMotion.sawWristFollowThrough(age: time - effect.time, duration: effect.duration)
                        followThrough = max(followThrough, amount)
                    }
                }
                if followThrough > 0 {
                    pose.weaponRecoil[channel] = max(pose.weaponRecoil[channel] ?? 0, followThrough)
                }
            }
        }
        renderDriveAura(at: position, visualTime: time, gameTime: gameTime,
                        boost: overdrive.boost, reduceMotion: reduceMotion, visible: assembly == nil && split == nil)
        var offsets = fitting?.offsets ?? HeroAttachmentMotion.spread(overdrive.spread, torso: torso, legs: legs, scale: modelScale)
        if let spider, spider.compression > 0 {
            // Compress the suspension above the planted feet on touchdown.
            let drop = HeroAttachmentMotion.project(SIMD3(0, 0, -2.45 * spider.compression), heading: legs, scale: modelScale)
            for group in PhaseBlinkGroup.allCases where group != .legs { offsets[group, default: .zero] += drop }
        }
        pose.attachmentOffsets = HeroAttachmentMotion.attachments(offsets)
        if let fitting {
            pose.attachmentRotations = HeroAttachmentMotion.attachments(fitting.rotations)
            pose.moduleFlight = fitting.moduleFlight
            pose.attachmentMargin = ceil((fitting.moduleFlight == nil ? 26 : 40) * modelScale)
        } else if overdrive.boost > 0 || transitioning {
            if !reduceMotion {
                // Both arm mounts tilt open on the local forward axis; the
                // muzzle sockets and attached hardware use this same turn.
                let angle = min(0.16, overdrive.spread * 0.72)
                let pitchAxis = SIMD3<Double>(cos(torso), sin(torso), 0)
                let tilt = SIMD4<Double>(pitchAxis.x, pitchAxis.y, pitchAxis.z, angle)
                pose.attachmentRotations = HeroAttachmentMotion.attachments([
                    .leftArm: tilt, .rightArm: SIMD4(tilt.x, tilt.y, tilt.z, -angle)
                ])
                // Only separated hardware needs a larger hero surface.
                pose.attachmentMargin = ceil(12 * modelScale)
            }
        }
        if let receipt = beltFitting {
            let age = time - receipt.requestedAt
            if reduceMotion || assembly != nil || split != nil || transitioning || dashing
                || latest.phaseBlinkSplit != nil || latest.playerDashSplit != nil
                || latest.phase != .playing || latest.result != nil || loadout[.beltgun] != receipt.kit || age >= 0.62 {
                beltFitting = nil
            } else if age >= 0 {
                pose.beltFitting = .init(slot: receipt.kit.slot.rawValue, requestedAt: receipt.requestedAt, sampledAt: time)
            }
        }
        pose.attachmentMargin = max(pose.attachmentMargin, ceil(8 * modelScale))
        afterimagePose = !reduceMotion && (!latest.dashAfterimages.isEmpty || !previous.dashAfterimages.isEmpty) ? pose : nil

        let hoverHeight = ChassisGait.hoverHeight(build: build, time: reduceMotion || assembly != nil ? nil : time)
        let hoverDelta = hoverHeight.map { height in
            ChassisGait.projectedHeight(height - fit.restLift, robot: robotID, formScale: formScale)
        } ?? 0
        var origin = CGPoint(x: position.x, y: position.y + lift + CGFloat(hoverDelta) + (fitting?.lift ?? 0))
        if let split {
            origin = applyPhaseSplit(split, elapsed: splitElapsed, ground: position,
                                     origin: origin, modelScale: modelScale, pose: &pose)
        }
        // The assembly overlay sits above the dimmer. Its callouts and orbits
        // bracket the same live mesh that was at normal battle depth last frame.
        let z = fitting == nil ? depth(at: position) : assemblyArt.zPosition - actors.zPosition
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
        armoryPresentation.useLiveSockets(sockets, loadout: loadout, modelScale: CGFloat(modelScale * displayScale))
        if let mountedSaw, !sawCradlesAway.contains(mountedSaw.slot),
           let dock = armoryPresentation.sawDock(at: mountedSaw.slot) {
            seatedSawRotor.isHidden = false
            seatedSawRotor.position = dock.center
            seatedSawRotor.zPosition = z + (dock.center.y > origin.y + 22 * dock.scale ? -0.035 : 0.035)
            seatedSawRotor.render(finish: SawRotorArt.Finish(mountedSaw.evolution), stage: mountedSaw.stage,
                                  scale: dock.scale, openness: 0, dockAspect: dock.aspect, heading: dock.heading, spin: 0)
        }
        if let mountedTrigon {
            let away = trianglePortsAway(at: time)[mountedTrigon.slot] ?? []
            for port in 0..<trigonPorts where !away.contains(port) {
                guard let dock = armoryPresentation.triangleDock(at: mountedTrigon.slot, port: port) else { continue }
                let depth = z + (dock.center.y > origin.y + 22 * CGFloat(modelScale * displayScale) ? -0.034 : 0.034)
                trigonPresentation.renderMounted(mountedTrigon, port: port, tips: dock.tips,
                                                 depth: depth, zoom: battleCamera.xScale, reduceMotion: reduceMotion)
            }
        }
        // Visual disassembly must never push a returning triangle's simulation target across the arena.
        if split == nil, fitting == nil { updateTriangleDock(relativeTo: position) }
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

    private func bodyFollowThrough(at time: Double, heading: Double, enabled: Bool,
                                   tracksMovement: Bool) -> SIMD2<Double> {
        guard enabled else {
            torsoVelocity = .zero
            torsoMomentum = .zero
            torsoBreathMix = 0
            torsoSampleTime = nil
            torsoLeanCarry = .zero
            return .zero
        }
        let elapsed = max(0, time - (torsoSampleTime ?? time - Self.tick))
        // Preserve the live tracking cap. During the reveal the whole pose
        // is an analytic decay: consume skipped frames, never replay a tick.
        let dt = tracksMovement ? min(0.06, elapsed) : elapsed
        torsoSampleTime = tracksMovement ? time : max(time, torsoSampleTime ?? time)
        let target: SIMD2<Double>
        if tracksMovement {
            let step = max(Self.tick, latest.hud.elapsed - previous.hud.elapsed)
            let actual = SIMD2(latest.playerPosition.x - previous.playerPosition.x,
                               latest.playerPosition.y - previous.playerPosition.y) / (step * 140)
            target = actual / max(1, hypot(actual.x, actual.y))
        } else {
            target = .zero
        }
        let breathTarget = tracksMovement ? 1.0 : 0.0
        torsoBreathMix += (breathTarget - torsoBreathMix) * (1 - exp(-dt / 0.085))
        if tracksMovement {
            torsoVelocity += (target - torsoVelocity) * (1 - exp(-dt / 0.052))
            torsoMomentum += (target - torsoMomentum) * (1 - exp(-dt / 0.15))
            torsoLeanCarry = .zero
        } else {
            // No artificial braking recoil during a reveal: both springs
            // lose the same fraction of their stored pose each frame.
            let carry = exp(-dt / 0.10)
            torsoVelocity *= carry
            torsoMomentum *= carry
            // One common decay keeps a counter-lean exactly cancelled,
            // even if the body turns or animation frames are skipped.
            torsoLeanCarry *= carry
        }
        // The slow layer briefly overtakes the fast one under braking. This
        // gives a gentle counter-lean without feeding anything to Core.
        let inertial = torsoVelocity * 0.095 + (torsoVelocity - torsoMomentum) * 0.15
        let world = inertial + torsoLeanCarry
        return SIMD2(world.x * sin(heading) - world.y * cos(heading),
                     world.x * cos(heading) + world.y * sin(heading))
    }

    private func overdriveShellHeat(_ boost: Double, at time: Double, reduceMotion: Bool) -> Double {
        guard boost > 0, !reduceMotion,
              latest.overdriveTransitionElapsed == nil, previous.overdriveTransitionElapsed == nil,
              latest.isOverdriven || previous.isOverdriven else { return boost }
        // Keep the ground cue powered through expiry, but bring the emissive
        // shell back to its idle palette before the remaining boost hits zero.
        // Derive the deadline from the active tick on either side of expiry;
        // the display can sample that interval late without starting a fade.
        let powered = latest.isOverdriven ? latest : previous
        let remaining = powered.hud.elapsed + powered.hud.overdriveRemaining - time
        return boost * Self.driveCueEase(remaining / 0.18)
    }

    private func configureDriveAura() {
        // Unfilled geometry under all danger borders, not a camera-space bloom.
        driveAura.zPosition = BattleThreatLayer.floorEdge - 0.30
        driveAura.isHidden = true
        heroRing.path = Self.driveGroundMarks(radius: 24, phase: .pi / 12, arc: .pi / 3)
        heroRing.strokeColor = .iskra(0xFF84AB)
        heroRing.lineWidth = 1.25
        driveOuterRing.path = Self.driveGroundMarks(radius: 30, phase: .pi / 7, arc: .pi / 6)
        driveOuterRing.strokeColor = .iskra(0xFF4F9A)
        driveOuterRing.lineWidth = 0.85
        driveWarmTicks.path = Self.driveGroundMarks(radius: 19, phase: .pi / 5, arc: .pi / 14)
        driveWarmTicks.strokeColor = .iskra(0xFFD36B)
        driveWarmTicks.lineWidth = 0.95
        for trace in [heroRing, driveOuterRing, driveWarmTicks] {
            trace.fillColor = .clear
            trace.lineCap = .round
            driveAura.addChild(trace)
        }
        addChild(driveAura)
    }

    private func renderDriveAura(at position: CGPoint, visualTime: Double, gameTime: Double,
                                 boost: Double, reduceMotion: Bool, visible: Bool) {
        // Latch the simulation's expiry, not a render-age accumulator. A
        // missed display frame or a paused game cannot restart the release.
        if latest.isOverdriven {
            driveAuraEndsAt = latest.hud.elapsed + latest.hud.overdriveRemaining
        } else if latest.overdriveTransitionElapsed != nil {
            driveAuraEndsAt = nil
        }
        guard visible, latest.result == nil else { return }
        let releaseAge = driveAuraEndsAt.map { gameTime - $0 } ?? -1
        let releaseProgress = Self.driveCueEase(releaseAge / Self.driveAuraReleaseDuration)
        let isReleasing = !reduceMotion && releaseAge >= 0
        let strength = isReleasing ? 0.60 * (1 - releaseProgress) : boost
        guard strength > 0 else { return }

        driveAura.position = position
        driveAura.setScale(CGFloat(latest.playerRadius / 14))
        driveAura.isHidden = false
        driveOuterRing.isHidden = reduceMotion
        driveWarmTicks.isHidden = reduceMotion
        if reduceMotion {
            heroRing.setScale(1)
            heroRing.alpha = CGFloat(strength * 0.36)
            return
        }

        let breath = 0.5 + 0.5 * sin(visualTime * 2.7)
        let spark = 0.5 + 0.5 * sin(visualTime * 2.7 + 1.4)
        let tail = isReleasing ? releaseProgress : 0
        let bloom = Self.driveCueEase((strength - 0.14) / 0.86)
        heroRing.alpha = CGFloat(strength * (0.56 + 0.08 * breath))
        heroRing.setScale(CGFloat(1 + 0.015 * breath + 0.047 * tail))
        driveOuterRing.alpha = CGFloat(strength * (0.17 + 0.09 * breath))
        driveOuterRing.setScale(CGFloat(0.98 + 0.040 * spark + 0.084 * tail))
        driveWarmTicks.alpha = CGFloat(bloom * (0.20 + 0.17 * spark))
        driveWarmTicks.setScale(CGFloat(0.96 + 0.052 * breath + 0.025 * tail))
    }

    private static func driveCueEase(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    private static func driveGroundMarks(radius: CGFloat, phase: CGFloat, arc: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for sector in 0..<4 {
            let start = CGFloat(sector) * .pi / 2 + phase
            for index in 0...8 {
                let angle = start + CGFloat(index) * arc / 8
                let point = CGPoint(x: radius * cos(angle), y: radius * Self.groundScale * sin(angle))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }

    private func overdriveMotion(at time: Double, fraction: CGFloat, reduceMotion: Bool) -> (boost: Double, spread: Double) {
        guard !reduceMotion else { return (latest.isOverdriven ? 1 : 0, 0) }
        guard latest.isOverdriven || previous.isOverdriven || latest.overdriveTransitionElapsed != nil else { return (0, 0) }
        func ease(_ value: Double) -> Double {
            let t = min(1, max(0, value))
            return t * t * (3 - 2 * t)
        }

        let gameTime = gameplayTime(fraction: fraction)
        let active = 0.11 + 0.025 * sin(gameTime * 9)
        // The engine commits at 0.55 s and resumes gameplay at 0.85 s.
        // Sample both sides of the last intro tick at its visual timestamp.
        let elapsed: Double?
        if let latestIntro = latest.overdriveTransitionElapsed {
            elapsed = latestIntro - (latest.visualTime - time)
        } else if latest.isOverdriven, let previousIntro = previous.overdriveTransitionElapsed {
            elapsed = previousIntro + (time - previous.visualTime)
        } else {
            elapsed = nil
        }
        if let elapsed, elapsed < 0.85 {
            let heat = ease((elapsed - 0.10) / 0.45)
            let open = min(1, max(0, (elapsed - 0.10) / 0.75))
            let flex = 4 * open * (1 - open)
            return (heat, active * ease(open) + 0.05 * flex * flex)
        }

        // Re-fold in the final 0.28 gameplay seconds, but keep a readable
        // powered light and floor cue until the actual end of the boost.
        let remaining = latest.isOverdriven
            ? previous.hud.overdriveRemaining + (latest.hud.overdriveRemaining - previous.hud.overdriveRemaining) * Double(fraction)
            : previous.hud.overdriveRemaining - (gameTime - previous.hud.elapsed)
        guard remaining > 1e-8 else { return (0, 0) }
        let settle = ease(remaining / 0.28)
        return (0.60 + 0.40 * settle, active * settle)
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

            // Overdrive already banks the forearms. Hand off that live pose
            // on each arm's own eased path, not on the global dash clock.
            guard group == .leftArm || group == .rightArm else { continue }
            let key = group == .leftArm ? "slot_armL" : "slot_armR"
            let edge = min(sample.progress, 1 - sample.progress)
            guard edge < 0.125, let bank = pose.attachmentRotations[key], bank.w != 0 else { continue }
            if edge <= 0 {
                rotations[group] = bank
                continue
            }

            // Blend in rotation-vector space about the existing mesh pivot.
            // Zero slope at the handoff; the central 75% stays untouched.
            let u = edge / 0.125
            let weight = 1 - u * u * (3 - 2 * u)
            let rest = SIMD3(bank.x, bank.y, bank.z) * (bank.w * weight)
            let axis = SIMD3(sample.axisX, sample.axisY, sample.axisZ)
            let length = hypot(hypot(axis.x, axis.y), axis.z)
            let spin = length > 1e-6 ? axis * (sample.angle / length) : SIMD3<Double>.zero
            let turn = rest + spin
            let angle = hypot(hypot(turn.x, turn.y), turn.z)
            if angle > 1e-8 {
                let unit = turn / angle
                rotations[group] = SIMD4(unit.x, unit.y, unit.z, angle)
            } else {
                rotations[group] = nil
            }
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
        pose.phaseConductance = HeroAttachmentMotion.phaseConductance(split, elapsed: elapsed)
        let length = hypot(split.destination.x - split.origin.x, split.destination.y - split.origin.y)
        // The maximum delay is 10% of travel and cubic easing peaks at 3x.
        // Leave room for the lateral bend and for each casting's rotating envelope.
        pose.attachmentMargin = ceil(32 + 0.15 * length + 16 * modelScale)
        // Walking can continue during the teleport. Close any distance to the
        // moving pilot in the final settle so the next ordinary frame joins cleanly.
        let destination = Self.project(split.destination)
        let q = min(1, max(0, (elapsed - split.travelTime) / PhaseBlinkSplit.settleDuration))
        let settle = CGFloat(q * q * (3 - 2 * q))
        return CGPoint(x: origin.x + center.x - ground.x + (ground.x - destination.x) * settle,
                       y: origin.y + center.y - ground.y + (ground.y - destination.y) * settle)
    }

    private func applyMountMotion(to pose: inout LiveHeroMeshPresentation.Pose, loadout: RobotLoadout,
                                  time: Double, reduceMotion: Bool) {
        let sawsAway = sawCradlesAway
        if !reduceMotion, let saw = loadout[WeaponID.saw], !sawsAway.contains(saw.slot) { pose.mixedSawAngle = time * 2.8 }
        pose.hiddenMountParts = Set(sawsAway.map { .saw(slot: $0.rawValue) })
        if loadout[WeaponID.trigon] != nil {
            for (slot, ports) in trianglePortsAway(at: time) {
                for port in ports { pose.hiddenMountParts.insert(.triangle(slot: slot.rawValue, port: port)) }
            }
        }
        for signal in previous.weaponMountSignals + latest.weaponMountSignals where signal.startedAt <= time {
            guard let weapon = loadout[signal.slot], weapon.weapon == signal.weapon, weapon.evolution == signal.evolution else { continue }
            let progress = signal.progress(at: time)
            switch signal.action {
            case .recoil(let port) where !reduceMotion && progress < 1:
                let channel = if weapon.weapon == .beltgun {
                    (port ?? .belt(0)).sourceAnchor(in: signal.slot) ?? signal.slot.rawValue
                } else { signal.slot.rawValue }
                pose.weaponRecoil[channel] = 1 - progress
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

        if let fit = latest.chassis, let mount = fit.hammerDrive, showsHero {
            let key = mount == .arms ? "socket_armL" : "part_legs"
            let heading = mount == .arms ? latest.playerOrientation.torsoHeading : latest.playerOrientation.legsHeading
            let modelScale = CGFloat(ChassisGait.modelScale(robot: robotID, formScale: fit.form.scale))
            let side: CGFloat = mount == .arms ? 12 : 3
            let height: CGFloat = mount == .arms ? 24 : 8
            let backup = CGPoint(x: ground.x - CGFloat(sin(heading)) * side * modelScale,
                                 y: ground.y + lift + (height + CGFloat(cos(heading)) * side * Self.groundScale) * modelScale)
            let liveAnchor = heroSockets[key]
            let anchor = liveAnchor.map { CGPoint(x: $0.x, y: $0.y + 4 * modelScale) } ?? backup
            let age = visualTime - (hammerDriveMountedAt ?? -.infinity)
            let progress = max(0, min(1, age / 0.52))
            let source = hammerDriveTravelOrigin ?? CGPoint(x: anchor.x, y: anchor.y + 12 * modelScale)
            if reducedMotion || progress >= 1 {
                hammerDriveArt.position = anchor
            } else {
                let t = CGFloat(progress * progress * (3 - 2 * progress))
                hammerDriveArt.position = CGPoint(x: source.x + (anchor.x - source.x) * t,
                                                  y: source.y + (anchor.y - source.y) * t + 18 * sin(.pi * t))
            }
            hammerDriveArt.zPosition = depth(at: ground) + 0.003
            hammerDriveArt.isHidden = false
            hammerDriveArt.render(heading: heading, scale: modelScale * 0.88,
                                  glow: CGFloat(max(0, 1 - age / 0.8)))
            if progress == 1 {
                hammerDriveTravelOrigin = nil
                hammerDriveMountedAt = nil
            }
        } else {
            hammerDriveArt.isHidden = true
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
        if let build = latest.chassis, let mount = build.snakeDrive, showsHero {
            let dorsal = mount == .back
            let key = dorsal ? "part_back" : "part_legs"
            let heading = dorsal ? latest.playerOrientation.torsoHeading : latest.playerOrientation.legsHeading
            let scale = CGFloat(ChassisGait.modelScale(robot: robotID, formScale: build.form.scale))
            let anatomical = heroSockets[key]
            let fallback = CGPoint(x: ground.x - CGFloat(cos(heading)) * 8 * scale,
                                   y: ground.y + lift + ((dorsal ? 25 : 7) - CGFloat(sin(heading)) * 6) * scale)
            let anchor = anatomical.map {
                SnakeDriveArt.attachment(at: $0, heading: heading, scale: scale, dorsal: dorsal)
            } ?? fallback
            let age = visualTime - (snakeDriveMountedAt ?? -.infinity)
            let fit = CGFloat(max(0, min(1, age / 0.52)))
            let source = snakeDriveTravelOrigin ?? anchor
            snakeDriveArt.position = reducedMotion || fit >= 1 ? anchor
                : CGPoint(x: source.x + (anchor.x - source.x) * fit,
                          y: source.y + (anchor.y - source.y) * fit + 14 * sin(.pi * fit))
            var rear = heading + .pi
            var glow: CGFloat = 0
            if let strike = latest.snakeDriveStrike, strike.mount == mount, battleTime < strike.endsAt {
                let progress = min(1, max(0, (battleTime - strike.startedAt) / (strike.hitsAt - strike.startedAt)))
                glow = CGFloat(1 - progress * 0.55)
                if !reducedMotion, !dorsal, battleTime < strike.hitsAt {
                    rear = strike.heading + strike.halfAngle * (2 * progress - 1)
                }
            }
            snakeDriveArt.zPosition = depth(at: ground) + (sin(rear) > 0.24 ? -0.003 : 0.003)
            snakeDriveArt.isHidden = false
            snakeDriveArt.render(rearHeading: rear, scale: scale, dorsal: dorsal,
                                 phase: reducedMotion ? 0 : visualTime * 4.2, glow: glow)
            if fit >= 1 {
                snakeDriveTravelOrigin = nil
                snakeDriveMountedAt = nil
            }
        } else {
            snakeDriveArt.isHidden = true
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
        if let build = latest.chassis, let mount = build.spiderDrive, showsHero {
            let dorsal = mount == .back
            let key = dorsal ? "part_back" : "part_legs"
            let heading = dorsal ? latest.playerOrientation.torsoHeading : latest.playerOrientation.legsHeading
            let scale = CGFloat(ChassisGait.modelScale(robot: robotID, formScale: build.form.scale))
            let anatomical = heroSockets[key]
            let anchor = anatomical.map { SpiderDriveArt.attachment(at: $0, heading: heading, scale: scale, mount: mount) }
                ?? CGPoint(x: ground.x - CGFloat(cos(heading)) * 7 * scale,
                           y: ground.y + lift + ((dorsal ? 25 : 8) - CGFloat(sin(heading)) * 5) * scale)
            spiderDriveArt.position = anchor
            if let fit = spiderDriveFit {
                let progress = CGFloat(max(0, min(1, (visualTime - fit.startedAt) / 0.48)))
                if reducedMotion || progress >= 1 {
                    spiderDriveFit = nil
                } else {
                    spiderDriveArt.position = CGPoint(x: fit.origin.x + (anchor.x - fit.origin.x) * progress,
                                                       y: fit.origin.y + (anchor.y - fit.origin.y) * progress + 12 * sin(.pi * progress))
                }
            }
            spiderDriveArt.zPosition = depth(at: ground) + (sin(heading) < -0.24 ? -0.003 : 0.003)
            spiderDriveArt.isHidden = false
            let charge = web.map { CGFloat(max(0, 1 - (battleTime - $0.startedAt) * 2)) } ?? 0
            spiderDriveArt.render(heading: heading, scale: scale, mount: mount, charge: charge)
        } else {
            spiderDriveArt.isHidden = true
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
        guard let saw = latest.loadout?[WeaponID.saw] else { return [] }
        // All blades in a volley share one cradle. Offscreen blades still keep it empty.
        return latest.projectiles.contains {
            $0.sawFlight != nil && $0.side == .player && $0.slot == saw.slot && $0.evolution == saw.evolution
        } ? [saw.slot] : []
    }

    private func trianglePortsAway(at time: Double) -> [MountSlot: Set<Int>] {
        var ports: [MountSlot: Set<Int>] = [:]
        for flight in trianglePresentations(at: time).compactMap({ $0.projectile.triangleFlight }) {
            ports[flight.dockSlot, default: []].insert(flight.port)
        }
        return ports
    }

    private func triangleCue(_ kind: WeaponEffectKind, for flight: TriangleFlightPresentation) -> WeaponEffectState? {
        latest.weaponEffects.last {
            $0.kind == kind && $0.slot == flight.dockSlot && $0.mountPort == .triangle(flight.port)
        }
    }

    private func trianglePresentations(at time: Double) -> [(projectile: ProjectileState, docking: Bool)] {
        guard latest.loadout?[.trigon] != nil else { return [] }
        let current = latest.projectiles.filter { $0.triangleFlight != nil }
        guard time < latest.visualTime else { return current.map { ($0, false) } }
        let prior = previous.projectiles.filter { $0.triangleFlight != nil }
        let priorIDs = Set(prior.map(\.id))
        let currentIDs = Set(current.map(\.id))
        func pending(_ kind: WeaponEffectKind, for projectile: ProjectileState) -> Bool {
            guard let flight = projectile.triangleFlight else { return false }
            return triangleCue(kind, for: flight).map { $0.time > time } ?? false
        }
        let airborne = current.filter { priorIDs.contains($0.id) || !pending(.triangleLaunch, for: $0) }
        let docking = prior.filter { !currentIDs.contains($0.id) && pending(.triangleLatch, for: $0) }
        return airborne.map { ($0, false) } + docking.map { ($0, true) }
    }

    private func updateTriangleDock(relativeTo position: CGPoint) {
        let slot = latest.loadout?[.trigon]?.slot
        if let prior = triangleDockSlot, prior != slot { battle.setTriangleDockOffsets(nil, for: prior) }
        triangleDockSlot = slot
        guard let slot else { return }
        // Subtract the same origin used by the drawn rig. The engine can apply the
        // resulting local offset to the pilot's center on its next simulation step.
        let convert: (CGPoint) -> Vector2 = { point in
            Vector2(x: Double(point.x - position.x), y: Double((point.y - position.y) / Self.groundScale))
        }
        guard let primary = armoryPresentation.triangleDock(at: slot, port: 0) else {
            battle.setTriangleDockOffsets(nil, for: slot)
            return
        }
        let secondary = armoryPresentation.triangleDock(at: slot, port: 1).map { convert($0.center) }
        battle.setTriangleDockOffsets(TriangleDockOffsets(primary: convert(primary.center), secondary: secondary), for: slot)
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
                               heroAt: CGPoint, heroBody: CGPoint?, viewport: CGRect, reduceMotion: Bool)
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
        let chargeWarnings = reduceMotion ? [:] : LiveEnemyMeshPresentation.ChargeWarning.index(latest.telegraphs)
        let priorChargeWarnings = reduceMotion ? [:] : LiveEnemyMeshPresentation.ChargeWarning.index(previous.telegraphs)
        let showsLatest = time >= latest.visualTime
        let liveModels = nearbyEnemyModels(from: prior, fraction: fraction, heroAt: heroAt,
                                           viewport: viewport, time: battleTime, showsLatest: showsLatest,
                                           priorChargeWarnings: priorChargeWarnings)
        liveEnemies.beginFrame(preferredIDs: Set(liveModels.keys), at: battleTime)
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
        let visibleSnapshot = showsLatest ? latest : previous
        let priorSwarmCues = reduceMotion ? [:] : LiveEnemyMeshPresentation.SwarmCue.index(previous.telegraphs)
        let currentSwarmCues = reduceMotion ? [:] : LiveEnemyMeshPresentation.SwarmCue.index(latest.telegraphs)
        var wardenPulseOrigin: CGPoint?
        var usesLiveHive = false
        for enemy in latest.enemies {
            // The arrival rim uses the committed frame. Do not paint its newly issued owner
            // in a full idle pose while that frame still predates the actor.
            if !showsLatest, prior[enemy.id] == nil, enemy.boss != nil,
               let arrival = latest.hud.bossTransition, arrival.kind == .arrival, arrival.actorID == enemy.id {
                continue
            }
            let earlier = prior[enemy.id] ?? enemy
            // Feeding grows the true radius immediately. Display the matching body and shadow
            // with the committed gulp, not one rendering tick ahead of the windup.
            let holdsEaterSize = !showsLatest && !reduceMotion && enemy.kind == .eater && earlier.kind == .eater
                && prior[enemy.id] != nil && enemy.health > 0 && earlier.health > 0
                && enemy.elite == nil && earlier.elite == nil && enemy.variant == nil && earlier.variant == nil
                && !enemy.isPhased && !earlier.isPhased && !enemyIsFrozen(enemy)
                && earlier.radius.isFinite && enemy.radius.isFinite && earlier.radius > 0 && enemy.radius > earlier.radius
            let bodyRadius = holdsEaterSize ? earlier.radius : enemy.radius
            let blink = LiveEnemyMeshPresentation.BlinkerPresentation(from: earlier, to: enemy, showsLatest: showsLatest)
            let position = blink?.endpoint.map { Self.project($0) }
                ?? Self.interpolate(earlier.position, enemy.position, fraction: fraction)
            // Use the same committed frame as the other enemy guides.
            let bossArtOwner = showsLatest ? enemy.boss : prior[enemy.id]?.boss
            let transition = visibleSnapshot.hud.bossTransition.flatMap {
                $0.actorID == enemy.id && bossArtOwner != nil && bossArtOwner == enemy.boss ? $0 : nil
            }
            let pose = enemy.boss.flatMap { boss in
                bossArtOwner == boss ? visibleSnapshot.bossPose.flatMap { $0.boss == boss ? $0 : nil } : nil
            }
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
                                   reduceMotion: reduceMotion)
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
            let regionalEnemyName = enemy.kind.flatMap(regionalEnemyTextureName)
            let node: SKSpriteNode
            if let existing = characters[enemy.id] {
                node = existing
            } else {
                let tint = enemy.boss.flatMap { UIColor.iskraHex(mapID.bossDefinition($0).accentHex) }
                    ?? enemy.kind.flatMap { UIColor.iskraHex($0.data.accentHex) } ?? .iskraEnemy
                let name = enemy.boss.map { "boss-\($0.rawValue)" } ?? regionalEnemyName ?? "enemy-\(enemyName)"
                let namedBoss = enemy.boss.flatMap { texture(named: "boss-\(bossAssetSector)-\($0.rawValue)") }
                let source = namedBoss ?? texture(named: name) ?? cached("fallback-\(name)") {
                    Self.makeEnemyFallback(kind: enemy.kind, boss: enemy.boss, accent: tint)
                }
                node = SKSpriteNode(texture: source)
                node.anchorPoint = CGPoint(x: 0.5, y: 0.27)
                let factor: Double = enemy.boss == .reaper && namedBoss != nil ? 6.25 : enemy.boss == nil ? 4 : 5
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
            node.alpha = (blink?.isPhased ?? enemy.isPhased) ? 0.28 : 1
            if enemy.boss != nil, let heroBody, transition == nil, !enemy.isPhased, position.y < heroAt.y {
                let overlap = Self.bossOcclusion(at: node.position, radius: CGFloat(enemy.radius), heroBody: heroBody)
                node.alpha = 1 - 0.72 * overlap
                heroOcclusion = max(heroOcclusion, overlap)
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
                let nextPose = prior[enemy.id]?.boss == .serpent
                    ? latest.bossPose.flatMap { $0.boss == .serpent ? $0 : nil } : nil
                node.isHidden = renderLiveSerpent(enemy, from: earlier, shown: pose, next: nextPose,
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
                if let transition {
                    node.alpha = building == nil ? 0.78 : shownTransition == .arrival ? CGFloat(min(1, transition.progress * 5)) : 1
                }
                node.colorBlendFactor = enemy.isVulnerable && oriented == nil && posing == nil && opening == nil ? 0.38 : 0
            } else if let kind = enemy.kind {
                let baseName = regionalEnemyName ?? "enemy-\(enemyName)"
                if kind == .eater, node.size.width != bodyRadius * 4 {
                    node.size = CGSize(width: bodyRadius * 4, height: bodyRadius * 4)
                }
                // A Phantom cut commits heading with the position and alpha in the same snapshot.
                let poseFraction: CGFloat = blink?.endpoint != nil
                    ? (blink?.holdsDeparture == true ? 0 : 1) : fraction
                let raidStage = Self.shownAirRaidPose(for: enemy, prior: prior[enemy.id], showsLatest: showsLatest)
                let shownMotionActor = showsLatest ? enemy : prior[enemy.id]
                let holdsCryoShieldGait = mapID == .cryo && enemyAssetSector == MapID.cryo.rawValue
                    && kind == .shielder && enemy.health > 0 && enemy.boss == nil && enemy.elite == nil && enemy.variant == nil
                    && !enemy.isPhased && shownMotionActor?.id == enemy.id && shownMotionActor?.kind == kind
                    && shownMotionActor?.boss == nil && shownMotionActor?.elite == nil && shownMotionActor?.variant == nil
                    && shownMotionActor?.isPhased == false && shownMotionActor?.isHardStunnedForPose == true
                var motion = enemyMotion(enemy, kind: kind, from: earlier, at: position,
                                         fraction: poseFraction, time: battleTime, reduceMotion: reduceMotion,
                                         holdsAirRaidPose: raidStage != nil, holdsKnockbackGait: holdsCryoShieldGait)
                if kind == .swarm {
                    let old = priorSwarmCues[enemy.id]?.progress(for: earlier)
                    let current = currentSwarmCues[enemy.id]?.progress(for: enemy)
                    // Never anticipate a warning that has not reached the
                    // visible snapshot, or track a dead/disappearing owner.
                    if let shown = showsLatest ? current : old {
                        let progress = if !showsLatest, let current {
                            shown + (max(shown, current) - shown) * Double(fraction)
                        } else { shown }
                        motion.primingSwarm = .primed(progress)
                    }
                }
                // Observe health on the snapshot currently shown, not before its hit frame.
                let impactActor = showsLatest ? enemy : earlier
                let hitFlash = liveEnemies.sampleImpact(id: enemy.id, health: impactActor.health, maxHealth: impactActor.maxHealth,
                                                       at: battleTime, enabled: !reduceMotion && !enemy.isPhased
                                                           && enemy.elite == nil && enemy.variant == nil
                                                           && blink?.isPhased != true,
                                                       permitsBrace: kind == .brute && !enemyIsFrozen(enemy))
                if kind == .brute, let ground = motion.ground {
                    // Same floor pivot in the live projection and fallback.
                    let brace = liveEnemies.bruteBraceHeight(id: enemy.id, at: battleTime)
                    motion.ground = .init(pitch: ground.pitch, height: ground.height * brace)
                }
                if kind == .eater, let ground = motion.ground {
                    let shown = showsLatest ? enemy : earlier
                    let gulp = liveEnemies.sampleEaterGulp(
                        shown, at: battleTime, enabled: !suspended && latest.phase == .playing
                            && !reduceMotion && !enemyIsFrozen(enemy) && enemy.health > 0)
                    motion.ground = .init(pitch: ground.pitch, height: ground.height * gulp)
                }
                node.xScale = cos(motion.heading) < 0 ? -1 : 1
                if let ground = motion.ground {
                    node.yScale = ground.height
                    node.zRotation = -CGFloat(ground.pitch * cos(motion.heading))
                } else if kind == .charger, enemy.chargerPose == nil {
                    node.yScale = 1
                    node.zRotation = 0
                }
                if kind == .swarm {
                    node.xScale *= motion.primingSwarm?.width ?? 1
                    node.yScale = motion.primingSwarm?.height ?? 1
                }
                if kind == .charger {
                    let forward = CGFloat(cos(motion.heading))
                    let committedWind = committedRustChargerWind(for: enemy, prior: prior[enemy.id],
                                                                 warning: priorChargeWarnings[enemy.id], showsLatest: showsLatest)
                    switch committedWind == nil ? enemy.chargerPose : .windup {
                    case .windup:
                        let currentProgress = chargeWarnings[enemy.id]?.progress(for: enemy)
                        let progress = committedWind ?? currentProgress.map { current in
                            let old = priorChargeWarnings[enemy.id]?.progress(for: earlier)
                                ?? (earlier.chargerPose == .windup ? current : 0)
                            return old + (current - old) * Double(fraction)
                        }
                        let brace = liveEnemies.sampleCharge(id: enemy.id, progress: progress, reduceMotion: reduceMotion)
                        node.yScale = brace.atlasHeight
                        node.zRotation = -brace.atlasTilt * forward
                        motion = motion.holding(brace)
                    case .dash:
                        node.xScale *= 1.12
                        node.yScale = 0.94
                        node.zRotation = -0.08 * forward
                    case .recovery:
                        node.yScale = 1.06
                        node.zRotation = 0.13 * forward
                    case nil:
                        break
                    }
                }
                let canvasAngle = -motion.heading
                let folded = cos(canvasAngle) < 0 ? .pi - canvasAngle : canvasAngle
                let yaw = atan2(sin(folded), cos(folded))
                let heading = min(4, max(0, Int(((yaw + .pi / 2) / (.pi / 4)).rounded())))
                let frame: Int
                if kind == .skitter, mapID == .rust {
                    let gait = skitterGaits[enemy.id] ?? SkitterGait(enemy)
                    let pose = gait.pose(heading: heading, at: battleTime, fraction: fraction,
                                         reduceMotion: reduceMotion || enemyIsFrozen(enemy))
                    frame = pose.frame
                    node.xScale *= pose.spread
                    node.yScale = 0.92
                    node.position.y += pose.lift
                } else {
                    frame = motion.atlasFrame
                }
                let source = heading == 3 ? baseName : "\(baseName)-heading-\(heading)"
                let raidPose = raidStage.flatMap { pose in
                    texture(named: "\(baseName)-\(pose.rawValue)-\(heading)")
                }
                let standIn = regionalEnemyName == nil && enemy.variant == nil && enemy.elite == nil
                    ? LiveEnemyMeshPresentation.cryoGunnerStandIn(kind: kind, sector: enemyAssetSector, heading: heading,
                                                                 frame: frame, texture: texture(named:))
                    : nil
                let visual = raidPose ?? standIn ?? texture(named: "\(source)-walk-\(frame)")
                    ?? texture(named: "\(baseName)-walk-\(frame)") ?? texture(named: baseName)
                if let visual, node.texture !== visual { node.texture = visual }
                let shownRaidPose = raidPose == nil ? nil : raidStage
                let bodyHeight = visual == nil ? 0.5 : Self.skyguardBodyHeight(for: kind, raidPose: shownRaidPose)
                let hasWings = kind == .wingdrone || kind == .drone
                if hasWings {
                    // Expand the hull around its authored flight height, keeping the shadow on the floor.
                    let scale: CGFloat = 1.20
                    node.xScale *= scale
                    node.yScale = scale
                    node.position.y -= node.size.height * (bodyHeight - 0.27) * (scale - 1)
                    if let wing = motion.wing {
                        node.position.y += wing.liftPerRadius * CGFloat(enemy.radius) * scale
                    }
                }
                if let model = liveModels[enemy.id] {
                    node.isHidden = renderLiveEnemy(enemy, kind: kind, model: model, motion: motion, matching: node,
                                                    bodyRadius: bodyRadius, hitFlash: hitFlash)
                }
                if hasWings {
                    // Rotate the fallback around its body, not the floor. The
                    // live path has already taken the same lift at its origin.
                    let stance = !node.isHidden && visual != nil ? motion.wing : nil
                    let anchor: CGFloat = stance == nil ? 0.27 : bodyHeight
                    if node.anchorPoint.y != anchor { node.anchorPoint = CGPoint(x: 0.5, y: anchor) }
                    node.position.y += node.size.height * node.yScale * (anchor - 0.27)
                    node.zRotation = stance?.atlasTilt ?? 0
                }
                let showsWake = kind == .saucer && raidStage == .strike && !reduceMotion && !enemy.isPhased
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
                    // The intact ring and its break pulse belong to the same committed tick.
                    // Keep other variant glyphs and an absent or dead actor on their existing path.
                    let priorShield = !showsLatest && variant.kind == .shield && prior[enemy.id] != nil
                        && earlier.kind == kind && earlier.health > 0 && enemy.health > 0
                        && !earlier.isPhased && !enemy.isPhased && earlier.variant?.kind == .shield
                        ? earlier.variant : nil
                    let shownMark = priorShield ?? variant
                    if shownMark.kind != .shield || shownMark.shieldFraction > 0 {
                        variantIDs.insert(enemy.id)
                        renderVariantMark(shownMark, id: enemy.id, at: position, radius: enemy.radius, reduceMotion: reduceMotion)
                    }
                } else if node.colorBlendFactor != hitFlash {
                    if hitFlash > 0 { node.color = .white }
                    node.colorBlendFactor = hitFlash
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
                if mapID == .neon, enemyAssetSector == MapID.neon.rawValue, enemy.kind == .blinker,
                   enemy.boss == nil, enemy.elite == nil, enemy.variant == nil {
                    // Phase the ground pigment with the committed hull, but leave any guard outline readable.
                    let fillAlpha = 0.54 * node.alpha
                    if abs(shadow.fillColor.cgColor.alpha - fillAlpha) > 0.0001 {
                        shadow.fillColor = UIColor.black.withAlphaComponent(fillAlpha)
                    }
                }
                if enemy.kind == .saucer, let cast = shadow.children.first {
                    let descent: CGFloat = reduceMotion ? 0 : (enemy.airRaidPose == .strike ? 1 : 0)
                    let earlierDescent: CGFloat = reduceMotion ? 0 : (earlier.airRaidPose == .strike ? 1 : 0)
                    let shade = earlierDescent + (descent - earlierDescent) * fraction
                    let throwDistance = CGFloat(enemy.radius) * (0.62 - shade * 0.16)
                    cast.position = CGPoint(x: -throwDistance, y: -throwDistance * 0.44)
                    cast.alpha = enemy.isPhased ? 0.34 : 0.78 + shade * 0.18
                }
                if enemy.kind == .eater { shadow.setScale(CGFloat(bodyRadius / EnemyKind.eater.data.radius)) }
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
        let tracksCenterWind = shown?.stage == .wind && (body?.pressure ?? 0) > 0
        let renderedPress: Double = if reduceMotion {
            if closed { 1 } else if body?.side != nil || tracksCenterWind { 0.15 } else { 0 }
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

        let heading: Double = if motion == .charge, shown.visualTime < latest.visualTime {
            // A chained rush writes the next heading immediately. Hold the facing of the rush
            // that is still visible, so its 3D body does not turn before the matching warning.
            prior.heading
        } else {
            liveBossHeading(enemy, from: prior, start: prior.heading, target: enemy.heading, fraction: fraction)
        }
        let frozen = enemy.activeStatuses.contains(.frozen) || latest.hud.fieldFreezeRemaining > 0
        let moving = hypot(enemy.position.x - prior.position.x, enemy.position.y - prior.position.y) > 0.001
            && !frozen
        let cycle = time * (motion == .charge ? 9 : 4.2) / (2 * .pi)
        #if canImport(os)
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Hammer")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Hammer", interval) }
        #endif
        return liveHammer.render(sector: bossAssetSector, motion: motion, progress: progress, cycle: cycle, time: time,
                                 heading: heading, radius: enemy.radius, at: position, depth: depth, alpha: alpha,
                                 moving: moving, holdsWalkPose: suspended || frozen,
                                 reduceMotion: reduceMotion, seed: enemy.id, in: actors)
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

    private func renderLiveSerpent(_ enemy: EnemyState, from prior: EnemyState, shown: BossPoseState?,
                                   next: BossPoseState?, transition: (kind: BossTransitionKind, progress: Double)?,
                                   at position: CGPoint, depth: CGFloat, fraction: CGFloat,
                                   time: Double, alpha: CGFloat, reduceMotion: Bool) -> Bool {
        let heading = liveBossHeading(enemy, from: prior, start: prior.heading, target: enemy.heading, fraction: fraction)
        let earlier = previous.bossPose.flatMap { $0.boss == .serpent ? $0 : nil }
        // Keep the visible stage, but do not use it as both blend endpoints.
        // The next tick contributes only within the same uninterrupted action.
        let progress: Double
        if let shown, let earlier, let next,
           shown.stage == earlier.stage, shown.stage == next.stage,
           shown.variant == earlier.variant, shown.variant == next.variant,
           shown.serpentUsesLunge == earlier.serpentUsesLunge, shown.serpentUsesLunge == next.serpentUsesLunge,
           next.progress >= earlier.progress {
            progress = earlier.progress + (next.progress - earlier.progress) * Double(fraction)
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
                                   viewport: CGRect, time: Double, showsLatest: Bool,
                                   priorChargeWarnings: [Int: LiveEnemyMeshPresentation.ChargeWarning]) -> [Int: String] {
        // Keep nearby silhouettes stable when the sixth and seventh actors cross.
        let nearby = latest.enemies.compactMap { enemy -> (id: Int, model: String, distance: CGFloat)? in
            guard enemy.boss == nil, enemy.workshopBoss == nil, enemy.serpentBody == nil,
                  enemy.elite == nil, enemy.variant == nil, enemy.chargerPose != .recovery,
                  let kind = enemy.kind, let name = Self.liveEnemyName(for: kind) else { return nil }
            let earlier = prior[enemy.id] ?? enemy
            let blink = LiveEnemyMeshPresentation.BlinkerPresentation(from: earlier, to: enemy, showsLatest: showsLatest)
            let position = blink?.endpoint.map { Self.project($0) }
                ?? Self.interpolate(earlier.position, enemy.position, fraction: fraction)
            // Keep a hull visible when its feet are just beyond the camera edge.
            // Reuse the normal enemy ground position; do not shift shadow or hitbox.
            let margin = min(32, max(8, CGFloat(enemy.radius)))
            guard viewport.insetBy(dx: -margin, dy: -margin).contains(position) else { return nil }
            let x = position.x - heroAt.x, y = position.y - heroAt.y
            let distance = (x * x + y * y) * liveEnemies.selectionWeight(id: enemy.id, at: time)
            let pose: String
            if let raid = Self.shownAirRaidPose(for: enemy, prior: prior[enemy.id], showsLatest: showsLatest) {
                pose = "-" + raid.rawValue
            } else if enemy.chargerPose == .dash,
                      committedRustChargerWind(for: enemy, prior: prior[enemy.id], warning: priorChargeWarnings[enemy.id],
                                               showsLatest: showsLatest) != nil {
                pose = "-wind"
            } else {
                pose = switch enemy.chargerPose {
                case .windup: "-wind"
                case .dash: "-dash"
                default: ""
                }
            }
            return (enemy.id, "\(enemyAssetSector)-\(name)\(pose)", distance)
        }
        let nearest = nearby.sorted {
            $0.distance == $1.distance ? $0.id < $1.id : $0.distance < $1.distance
        }
        var result: [Int: String] = [:]
        var availability: [String: Bool] = [:]
        let limit = LiveEnemyMeshPresentation.maxLiveEnemies
        result.reserveCapacity(min(limit, nearest.count))
        for candidate in nearest {
            guard result.count < limit else { break }
            let canDraw: Bool
            if let checked = availability[candidate.model] {
                canDraw = checked
            } else {
                // A missing/pending pose must not occupy one of the six live slots.
                // MeshCatalog caches successful loads and known missing assets.
                canDraw = LiveEnemyMeshPresentation.canRender(model: candidate.model)
                availability[candidate.model] = canDraw
            }
            if canDraw { result[candidate.id] = candidate.model }
        }
        return result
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

    private static func shownAirRaidPose(for enemy: EnemyState, prior: EnemyState?,
                                         showsLatest: Bool) -> EnemyAirRaidPose? {
        // Like the raid lanes in renderTelegraphs, discrete attack art belongs to the committed tick.
        // Only the same living airborne actor can contribute a prior attack pose.
        guard let kind = enemy.kind, kind.isAirborne, enemy.health > 0,
              let shown = showsLatest ? enemy : prior, shown.id == enemy.id, shown.kind == kind,
              shown.health > 0 else { return nil }
        return shown.airRaidPose
    }

    private func committedRustChargerWind(for enemy: EnemyState, prior: EnemyState?,
                                          warning: LiveEnemyMeshPresentation.ChargeWarning?,
                                          showsLatest: Bool) -> Double? {
        // While a proven prior lane is still drawn, do not show the dash hull ahead of its launch.
        // The warning index is empty in Reduce Motion; only the two authored Rust poses are affected.
        guard !showsLatest, !suspended, latest.phase == .playing, mapID == .rust,
              enemyAssetSector == MapID.rust.rawValue, let warning,
              enemy.kind == .charger, enemy.chargerPose == .dash, enemy.boss == nil,
              enemy.elite == nil, enemy.variant == nil, enemy.health > 0, !enemy.isPhased,
              let prior, prior.id == enemy.id, prior.kind == .charger, prior.boss == nil,
              prior.elite == nil, prior.variant == nil, prior.health > 0, !prior.isPhased,
              !enemyIsFrozen(enemy), !enemyIsFrozen(prior), previous.hud.fieldFreezeRemaining <= 0 else { return nil }
        return warning.progress(for: prior)
    }

    private func enemyIsFrozen(_ enemy: EnemyState) -> Bool {
        enemy.activeStatuses.contains(.frozen) || latest.hud.fieldFreezeRemaining > 0
    }

    private func enemyMotion(_ enemy: EnemyState, kind: EnemyKind, from prior: EnemyState, at position: CGPoint,
                             fraction: CGFloat, time: Double, reduceMotion: Bool,
                             holdsAirRaidPose: Bool, holdsKnockbackGait: Bool) -> LiveEnemyMeshPresentation.MotionSample {
        let heading = Self.interpolatedHeading(prior.heading, enemy.heading, fraction: fraction)
        let easesShieldTurn = kind == .shielder && enemy.boss == nil && enemy.variant == nil
            && enemy.elite == nil && !enemy.isPhased
        let steadiesGunner = kind == .gunner && enemy.kind == .gunner && enemy.boss == nil
            && enemy.variant == nil && enemy.elite == nil && !enemy.isPhased
        let frozen = enemyIsFrozen(enemy) || (suspended && easesShieldTurn)
        if kind == .skitter, mapID == .rust {
            // Keep the established Rust hop, pose spread and authored footfall.
            let travel = abs(enemy.position.x - prior.position.x) + abs(enemy.position.y - prior.position.y)
            guard !reduceMotion, !frozen, travel > 8 * Self.tick,
                  let gait = skitterGaits[enemy.id] else { return .still(heading: heading) }
            return .init(heading: heading, phase: gait.stridePhase(fraction: fraction),
                         weight: 1, lean: .zero, atlasFrame: 0)
        }
        return liveEnemies.sampleMotion(id: enemy.id, kind: kind, heading: heading, time: time, at: position,
                                        frozen: frozen || (suspended && steadiesGunner),
                                        holdsSpecialPose: enemy.chargerPose != nil || holdsAirRaidPose,
                                        reduceMotion: reduceMotion, easesShieldTurn: easesShieldTurn,
                                        steadiesGunner: steadiesGunner, holdsKnockbackGait: holdsKnockbackGait)
    }

    private func renderLiveEnemy(_ enemy: EnemyState, kind: EnemyKind, model: String,
                                 motion: LiveEnemyMeshPresentation.MotionSample, matching sprite: SKSpriteNode,
                                 bodyRadius: Double, hitFlash: CGFloat) -> Bool {
        let scale: CGFloat = kind == .drone || kind == .wingdrone ? 1.20 : 1
        return liveEnemies.render(id: enemy.id, model: model, motion: motion, at: sprite.position, depth: sprite.zPosition,
                                  radius: bodyRadius, scale: scale, alpha: sprite.alpha, hitFlash: hitFlash, in: actors)
    }

    private func renderWorkshopBoss(_ pose: WorkshopBossPresentation, enemy: EnemyState, at position: CGPoint,
                                    reduceMotion: Bool) {
        let model = workshopBosses[enemy.id] ?? WorkshopBossModel(role: pose.role, groundScale: Self.groundScale)
        if workshopBosses[enemy.id] == nil {
            workshopBosses[enemy.id] = model
            actors.addChild(model)
        }
        model.position = position
        model.zPosition = depth(at: position)
        model.alpha = enemy.isPhased ? 0.28 : 1
        model.apply(heading: enemy.heading, pose: pose, vulnerable: enemy.isVulnerable, reduceMotion: reduceMotion,
                    cameraScale: battleCamera.xScale, depth: depth(at:))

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
        let frame: Int = if reduceMotion {
            // Match the live drive shutter at handoff; a closed recovery uses the uncharged rest tile.
            if opening { amplitude >= 0.5 ? 3 : 0 } else { pose.stage == .wind ? 2 : 3 }
        } else {
            Int((amplitude * 3).rounded())
        }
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
                path.move(to: CGPoint(x: side * 4, y: -7))
                path.addLine(to: CGPoint(x: side * 13, y: -6))
                path.addLine(to: CGPoint(x: side * 18, y: -1))
                path.addLine(to: CGPoint(x: side * 15, y: 3))
            }
            marker = SKShapeNode(path: path)
            marker.strokeColor = UIColor.iskra(0xBFF6FF)
            marker.lineWidth = 1.6
            marker.zPosition = 1.2
            actors.addChild(marker)
            frozenMarkers[id] = marker
        }
        marker.position = position
        marker.setScale(max(0.65, radius / 14))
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
        let ring = eliteRings[id] ?? SKShapeNode(ellipseOf: CGSize(width: radius * 2.6, height: radius * 1.65))
        if eliteRings[id] == nil {
            eliteRings[id] = ring
            ring.zPosition = 1.1
            actors.addChild(ring)
        }
        ring.position = position
        let accent: UIColor = switch status.affix {
        case .armored: .iskra(0xB8E7FF)
        case .overclock: .iskra(0xFF8994)
        case .brood: .iskra(0xD6A7FF)
        case .volatile: .iskra(0xFFC083)
        case nil: .iskraGold
        }
        ring.strokeColor = accent
        ring.fillColor = accent.withAlphaComponent(status.armorActive ? 0.18 : 0.06)
        ring.lineWidth = status.armorActive ? 2.6 : 1.45
    }

    private func renderFieldCaches(viewport: CGRect) {
        var visible = Set<Int>()
        for cache in latest.fieldCaches {
            let position = Self.project(cache.position)
            guard Self.isVisible(position, in: viewport, margin: 56) else { continue }
            visible.insert(cache.id)
            let node = fieldCaches[cache.id] ?? SKSpriteNode(texture: texture(named: "field-cache"))
            if fieldCaches[cache.id] == nil {
                node.anchorPoint = CGPoint(x: 0.5, y: 0.27)
                node.size = CGSize(width: 52, height: 52)
                node.color = .iskraGold
                fieldCaches[cache.id] = node
                actors.addChild(node)
            }
            node.position = position
            node.zPosition = depth(at: position)
            node.colorBlendFactor = 0.30 * CGFloat(1 - cache.health / max(1, cache.maxHealth))
        }
        removeHidden(&fieldCaches, visible: visible)
    }

    private struct FrostShotSpin {
        var sampleAge: Double
        var held: Bool
        private var heldAge: Double = 0

        init(age: Double, frozen: Bool) {
            sampleAge = age
            held = frozen
        }

        mutating func phase(at age: Double, frozen: Bool) -> Double {
            if age < sampleAge - 1e-8 { self = FrostShotSpin(age: age, frozen: frozen) }
            let next = max(sampleAge, age)
            // Keep the last drawn angle on freeze entry and the first thaw frame.
            if frozen || held { heldAge += next - sampleAge }
            sampleAge = next
            held = frozen
            return max(0, next - heldAge) * 7
        }
    }

    private func renderShots(from prior: [Int: ProjectileState], heroAt heroGround: CGPoint, fraction: CGFloat, viewport: CGRect,
                             reduceMotion: Bool) -> [BattleEffects.OrbitalPose] {
        let cameraScale = battleCamera.xScale
        let visualTime = renderTime(fraction: fraction)
        let freezeHUD = visualTime < latest.visualTime ? previous.hud : latest.hud
        let fieldFrozen = freezeHUD.fieldFreezeRemaining > 0
        var activeFrostShots = Set<Int>()
        let previousTime = previous.hud.elapsed
        let elapsed = previousTime + (latest.hud.elapsed - previousTime) * Double(fraction)
        var visible = Set<Int>()
        var correctionIDs = Set<Int>()
        var mountedShotIDs = Set<Int>()
        var triangleIDs = Set<Int>()
        var rocketIDs = Set<Int>()
        var heroProjectileIDs = Set<Int>()
        var orbitals: [BattleEffects.OrbitalPose] = []
        // Batch visible lob shadows on the floor in one shape, below warnings.
        var grenadeShadows: CGMutablePath?
        for (projectile, docking) in trianglePresentations(at: visualTime) {
            guard let flight = projectile.triangleFlight else { continue }
            let earlier = prior[projectile.id]
            let dock = armoryPresentation.triangleDock(at: flight.dockSlot, port: flight.port)
            var center = Self.interpolate(earlier?.position ?? projectile.launchOrigin ?? projectile.position,
                                          projectile.position, fraction: fraction)
            if let dock {
                var seating: CGFloat = 0
                if docking, let cue = triangleCue(.triangleLatch, for: flight) {
                    // Finish at the actual latch time, even when the visual frame spans multiple ticks.
                    let span = max(1e-6, cue.time - previous.visualTime)
                    let t = min(1, max(0, (visualTime - previous.visualTime) / span))
                    seating = CGFloat(t * t * (3 - 2 * t))
                } else if flight.phase == .outbound, let cue = triangleCue(.triangleLaunch, for: flight) {
                    // At launch the fork and the airborne model share one pose.
                    let t = min(1, max(0, (visualTime - cue.time) / 0.045))
                    seating = CGFloat(1 - t * t * (3 - 2 * t))
                }
                center.x += (dock.center.x - center.x) * seating
                center.y += (dock.center.y - center.y) * seating
            }
            let fit = CGFloat(projectile.radius) * 1.25 + 8 * cameraScale
            guard Self.isVisible(center, in: viewport, margin: max(65, fit))
                || trigonPresentation.wakeIntersects(viewport, flight: flight, center: center, padding: fit,
                                                     groundScale: Self.groundScale, cameraScale: cameraScale,
                                                     reduceMotion: reduceMotion) else { continue }
            let oldHeading = earlier?.triangleFlight?.heading ?? flight.heading
            let turn = atan2(sin(flight.heading - oldHeading), cos(flight.heading - oldHeading))
            let oldBank = earlier?.triangleFlight?.bank ?? 0
            let oldAge = earlier?.age ?? 0
            trigonPresentation.render(projectile, flight: flight, center: center,
                                      heading: oldHeading + turn * Double(fraction),
                                      bank: oldBank + (flight.bank - oldBank) * Double(fraction),
                                      age: oldAge + (projectile.age - oldAge) * Double(fraction),
                                      dock: dock, groundScale: Self.groundScale, cameraScale: cameraScale,
                                      reduceMotion: reduceMotion)
            triangleIDs.insert(projectile.id)
        }
        for projectile in latest.projectiles where projectile.triangleFlight == nil && projectile.reaperScythe == nil {
            let earlier = prior[projectile.id]
            let reflectedAtContact = projectile.weapon == .deflector && projectile.style == .reflect
            if reflectedAtContact, earlier == nil {
                // The return begins at the interception event, not the earlier blended frame.
                let birth = latest.playerShot.flatMap { $0.id == projectile.id ? $0.time : nil } ?? latest.visualTime
                guard visualTime >= birth else { continue }
            }
            let sawDock: BattleArmoryPresentation.SawDock? = projectile.sawFlight == nil ? nil : projectile.slot.flatMap { slot in
                guard latest.loadout?[slot]?.evolution == projectile.evolution else { return nil }
                return armoryPresentation.sawDock(at: slot)
            }
            var canBindOrigin = !reflectedAtContact && !projectile.isOrbital && projectile.age < 0.06
            if !reflectedAtContact, !projectile.isOrbital, projectile.slot != nil {
                mountedShotIDs.insert(projectile.id)
                // If the painted socket is unavailable on the first sample, keep this
                // shot on its simulation line. A later pose may already be across a dash.
                let firstSample = sampledMountedShotOrigins.insert(projectile.id).inserted
                canBindOrigin = canBindOrigin && firstSample
            }
            if canBindOrigin, shotCorrections[projectile.id] == nil,
               let launch = projectile.launchOrigin,
               let location = sawDock?.center ?? projectile.chassisEmitter.flatMap(heroChassisEmitter(named:))
                ?? projectile.slot.flatMap({ armoryPresentation.emitter(at: $0, port: projectile.mountPort) }) {
                let raw = Self.project(launch), endpoint = Self.project(projectile.position)
                let delta = CGPoint(x: location.x - raw.x, y: location.y - raw.y)
                let dx = endpoint.x - raw.x, dy = endpoint.y - raw.y
                let travel = dx * dx + dy * dy
                let ahead = travel > 0 ? Double((delta.x * dx + delta.y * dy) / travel) * projectile.age : 0
                let holdsElevation = switch projectile.style {
                case nil, .bolt, .tracer, .shell, .disc: true
                default: false
                }
                shotCorrections[projectile.id] = ShotCorrection(originDelta: delta, projectileOrigin: launch,
                                                               duration: max(Self.shotProjectionDuration, 2 * ahead),
                                                               holdsElevation: holdsElevation)
            }
            // A reflected return starts at its world-space contact, not the equipped socket.
            let correction = reflectedAtContact ? nil : shotCorrections[projectile.id]
            let before = earlier?.position ?? correction?.projectileOrigin ?? projectile.position
            let ground = Self.interpolate(before, projectile.position, fraction: fraction)
            let earlierAge = earlier?.age ?? (correction == nil ? projectile.age : 0)
            let age = earlierAge + (projectile.age - earlierAge) * Double(fraction)
            var position = ground
            var flightAltitude: CGFloat = 0
            if let correction, correction.holdsElevation || age < correction.duration {
                correctionIDs.insert(projectile.id)
                let remaining = max(0, 1 - CGFloat(age / correction.duration))
                position.x += correction.originDelta.x * remaining
                // Flat rounds leave the displayed barrel without dropping to the simulation plane.
                position.y += correction.originDelta.y * (correction.holdsElevation ? 1 : remaining)
            }
            if projectile.isOrbital {
                let hover = reduceMotion ? 0 : CGFloat(sin(elapsed * 6 + Double(projectile.id) * 0.7))
                let lift: CGFloat = max(7, CGFloat(projectile.altitude)) + hover
                position.y += lift
                orbitals.append(BattleEffects.OrbitalPose(ground: ground, lift: lift, isOverdriven: projectile.isOverdriveOrbital))
            } else {
                let previousAltitude = earlier?.altitude ?? 0
                flightAltitude = CGFloat(previousAltitude + (projectile.altitude - previousAltitude) * Double(fraction))
                position.y += flightAltitude
            }
            let fit = CGFloat(max(2, projectile.radius))
            let style = projectile.style
            let hostile = projectile.side == .hostile
            var frostSpin = projectile.isVariantFrost ? age * 7 : 0
            if hostile && projectile.isVariantFrost {
                // Sample before viewport culling so a held shard cannot rotate on re-entry.
                activeFrostShots.insert(projectile.id)
                frostSpin = frostShotSpins[projectile.id, default: FrostShotSpin(age: age, frozen: fieldFrozen)]
                    .phase(at: age, frozen: fieldFrozen)
            }
            var heading = projectile.heading
            if let earlier, projectile.isOrbital || style == .rocket || projectile.chassisMechanic == .pulseBank {
                let turn = atan2(sin(heading - earlier.heading), cos(heading - earlier.heading))
                heading = earlier.heading + turn * Double(fraction)
            }
            let projectedHeading = atan2(CGFloat(sin(heading)) * Self.groundScale, CGFloat(cos(heading)))
            var sawPose: BattlePlayerProjectileNode.SawPose?
            if let saw = projectile.sawFlight {
                let speed = CGFloat(saw.speed)
                let duration = BattlePlayerProjectileNode.SawPose.resizeDuration
                var span = CGFloat(min(1, max(0, age / duration)))
                if saw.isReturning, let dock = sawDock {
                    // Seat on the painted axle without changing the simulation's catch region.
                    let distance = hypot(ground.x - heroGround.x, (ground.y - heroGround.y) / Self.groundScale)
                    let remaining = max(0, distance - CGFloat(SawFlightPresentation.catchRadius))
                    let approach = min(1, remaining / max(1, speed * duration))
                    span = min(span, approach)
                    let seat = approach * approach * (3 - 2 * approach)
                    position = CGPoint(x: dock.center.x + (position.x - dock.center.x) * seat,
                                       y: dock.center.y + (position.y - dock.center.y) * seat)
                } else if let dock = sawDock, span < 1 {
                    // The first flight frame uses the same center as the mounted rotor.
                    let release = min(1, span * 2.2)
                    let travel = release * release * (3 - 2 * release)
                    position = CGPoint(x: dock.center.x + (position.x - dock.center.x) * travel,
                                       y: dock.center.y + (position.y - dock.center.y) * travel)
                }
                let eased = span * span * (3 - 2 * span)
                let scale = sawDock?.scale ?? CGFloat(ChassisGait.modelScale(robot: robotID, formScale: latest.chassis?.form.scale ?? 1))
                sawPose = BattlePlayerProjectileNode.SawPose(scale: scale, span: eased, speed: speed,
                                                           dockHeading: sawDock?.heading ?? projectedHeading,
                                                           dockAspect: sawDock?.aspect ?? 0.82, returning: saw.isReturning)
            }
            let rocketBody = style == .rocket && !hostile
                ? BattleRocketPresentation.bodySize(radius: fit, cameraScale: cameraScale) : nil
            let rocketPose = rocketBody.map { _ in
                BattleRocketPresentation.Heading(world: CGFloat(heading), projected: projectedHeading)
            }
            if let rocketBody, let rocketPose {
                rocketIDs.insert(projectile.id)
                rocketPresentation.render(id: projectile.id, evolution: projectile.evolution, center: position,
                                          heading: rocketPose, bodyWidth: rocketBody.width,
                                          age: age, time: elapsed, viewport: viewport, cameraScale: cameraScale,
                                          reduceMotion: reduceMotion)
            }
            guard Self.isVisible(position, in: viewport, margin: max(65, 12 + fit * 4)) else { continue }
            var lobPitch: CGFloat = 0
            if !hostile && style == .grenade {
                if !reduceMotion {
                    let end = Self.project(projectile.position), start = Self.project(before)
                    let distance = hypot(end.x - start.x, end.y - start.y)
                    let slope = atan2(CGFloat(projectile.altitude - (earlier?.altitude ?? 0)), max(1, distance))
                    // Sprite roll is mirrored when flying left; the trajectory itself is untouched.
                    lobPitch = max(-0.76, min(0.76, slope)) * (cos(projectedHeading) < 0 ? -1 : 1)
                }
                let size = max(3.2, fit * 0.83) * (1 - 0.26 * min(1, max(0, flightAltitude / 54)))
                let path = grenadeShadows ?? CGMutablePath()
                path.addEllipse(in: CGRect(x: position.x - size, y: ground.y - size * 0.37,
                                           width: 2 * size, height: size * 0.74))
                grenadeShadows = path
            }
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
                    node = BattlePlayerProjectileNode(style: art, projectile: projectile, color: accent)
                    heroProjectiles[projectile.id] = node
                    actors.addChild(node)
                }
                let orbTravel: CGFloat?
                if art == .orb, let launch = projectile.launchOrigin {
                    let groundOrigin = Self.project(launch)
                    let mountedLift = correction?.originDelta ?? .zero
                    let dx = position.x - groundOrigin.x - mountedLift.x
                    let dy = position.y - groundOrigin.y - mountedLift.y
                    orbTravel = max(0, dx * cos(projectedHeading) + dy * sin(projectedHeading))
                } else {
                    orbTravel = nil
                }
                node.render(center: position, worldHeading: CGFloat(heading), projectedHeading: projectedHeading,
                            age: age, time: elapsed, altitude: flightAltitude, lobPitch: lobPitch, orbTravel: orbTravel,
                            cameraScale: cameraScale, saw: sawPose, reduceMotion: reduceMotion)
                continue
            }
            visible.insert(projectile.id)
            let node: SKSpriteNode
            if let existing = shots[projectile.id] {
                node = existing
            } else {
                let skin = projectile.isOverdriveOrbital ? "wasp" : "drone"
                let authoredOrbit = projectile.isOrbital ? texture(named: projectile.isOverdriveOrbital ? "orbit-wasp" : "orbit-drone") : nil
                let color = projectile.weaponLink?.colorHex ?? projectile.evolution?.definition.colorHex
                    ?? projectile.weapon?.definition.colorHex
                let shotTexture: SKTexture
                if hostile {
                    let appearance = projectile.isSerpentVenom ? "venom" : projectile.isVariantFrost ? "frost"
                        : projectile.hostileVisual?.rawValue ?? "shell"
                    shotTexture = texture(named: "projectile-hostile-" + appearance) ?? cached("shot-hostile-fallback") {
                        Self.makeShot(orbital: false, hostile: true, overdrive: false)
                    }
                } else if let rocketPose {
                    shotTexture = rocketPresentation.hull(style: RocketWakeStyle(projectile.evolution), heading: rocketPose)
                } else if let authoredOrbit {
                    shotTexture = authoredOrbit
                } else if let style, !projectile.isOrbital {
                    shotTexture = cached("shot-\(style)-\(color ?? "")") {
                        Self.makeWeaponProjectile(style, accent: color.flatMap(UIColor.iskraHex) ?? .iskraCyan)
                    }
                } else {
                    shotTexture = cached("shot-\(skin)") {
                        Self.makeShot(orbital: projectile.isOrbital, hostile: false, overdrive: projectile.isOverdriveOrbital)
                    }
                }
                let dimensions: CGSize
                if hostile {
                    let canvas: CGFloat = switch projectile.hostileVisual {
                    case .needle: 24 * fit / 5
                    default: 24 * fit / 6
                    }
                    dimensions = CGSize(width: canvas, height: canvas)
                } else if authoredOrbit != nil {
                    dimensions = CGSize(width: fit * 2.5, height: fit * 2.5)
                } else if projectile.isOrbital {
                    dimensions = CGSize(width: fit * 4, height: fit * 3.2)
                } else {
                    dimensions = rocketBody ?? CGSize(width: fit * 3.6, height: fit * 2.6)
                }
                node = SKSpriteNode(texture: shotTexture, color: .white, size: dimensions)
                shots[projectile.id] = node
                actors.addChild(node)
            }
            node.position = position
            if hostile {
                // Match the source's minimum visible radius without changing contact geometry.
                node.setScale(max(1, 3.2 * cameraScale / fit))
            } else if let rocketBody, let rocketPose {
                if node.size != rocketBody { node.size = rocketBody }
                let texture = rocketPresentation.hull(style: RocketWakeStyle(projectile.evolution), heading: rocketPose)
                if node.texture !== texture { node.texture = texture }
            }
            let spin = reduceMotion ? 0 : CGFloat(frostSpin)
            node.zRotation = rocketPose?.screenCorrection ?? (projectedHeading + spin)
            let flightLayer: CGFloat = hostile ? Self.hostileFlightLayer : 32
            node.zPosition = projectile.isOrbital ? depth(at: ground) : flightLayer
        }
        grenadeFlightShadows.path = grenadeShadows
        renderReaperFlights(from: prior, fraction: fraction, showsLatest: visualTime >= latest.visualTime,
                            in: viewport, reduceMotion: reduceMotion, visible: &visible)
        removeHidden(&shots, visible: visible)
        for id in frostShotSpins.keys where !activeFrostShots.contains(id) { frostShotSpins.removeValue(forKey: id) }
        removeHidden(&heroProjectiles, visible: heroProjectileIDs)
        trigonPresentation.keep(visible: triangleIDs)
        rocketPresentation.keep(live: rocketIDs, at: visualTime, viewport: viewport,
                                releaseTails: !reduceMotion && latest.phase == .playing, suspended: suspended)
        for id in shotCorrections.keys where !correctionIDs.contains(id) { shotCorrections.removeValue(forKey: id) }
        sampledMountedShotOrigins.formIntersection(mountedShotIDs)
        return orbitals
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
                    Self.makeShot(orbital: false, hostile: true, overdrive: false)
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

    private func renderRewards(from prior: [Int: Vector2], fraction: CGFloat, viewport: CGRect) {
        var visible = Set<Int>()
        for pickup in latest.pickups {
            let position = Self.interpolate(prior[pickup.id] ?? pickup.position, pickup.position, fraction: fraction)
            // The authored resource textures have transparent padding around their visible silhouettes.
            let size: CGSize = switch pickup.kind {
            case .trophy: pickup.isLargeTrophy ? CGSize(width: 35, height: 35) : CGSize(width: 28, height: 28)
            case .supply: CGSize(width: 23, height: 23)
            case .experience: CGSize(width: 20, height: 17)
            case .scrap: CGSize(width: 20, height: 20)
            case .repair: CGSize(width: 18, height: 18)
            case .attractor, .emp, .freeze: CGSize(width: 20, height: 20)
            }
            guard Self.isVisible(position, in: viewport, margin: max(15, max(size.width, size.height) / 2)) else { continue }
            visible.insert(pickup.id)
            let node: SKSpriteNode
            if let existing = rewards[pickup.id] {
                node = existing
            } else {
                let name = "pickup-\(pickup.kind.rawValue)"
                let artwork = texture(named: name)
                let source = artwork ?? cached("fallback-\(name)") { Self.makePickup(pickup.kind) }
                let displaySize: CGSize = switch (artwork, pickup.kind) {
                case (nil, .experience): CGSize(width: 11, height: 11)
                case (nil, .repair), (nil, .scrap): CGSize(width: 15, height: 15)
                default: size
                }
                node = SKSpriteNode(texture: source, color: .white, size: displaySize)
                node.zPosition = 1
                rewards[pickup.id] = node
                actors.addChild(node)
            }
            node.position = position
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
        var paintsHammerFissure = false
        var trailCenters = [Vector2]()
        var trailRadius = 0.0
        var hotTrailCenters = [Vector2]()
        var hotTrailRadius = 0.0
        for telegraph in snapshot.telegraphs {
            if telegraph.kind == .tunnelEaterAcid || telegraph.kind == .hotTrack,
               case let .circle(center, radius) = telegraph.shape {
                let contact = radius + snapshot.playerRadius - 4
                if Self.isVisible(Self.project(center), in: viewport, margin: CGFloat(contact * 3)) {
                    groundWarnings.add(.circle(center: center, radius: contact))
                    if telegraph.kind == .hotTrack {
                        hotTrailCenters.append(center)
                        hotTrailRadius = contact
                    } else {
                        trailCenters.append(center)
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
            if telegraph.kind == .hammerFissure { paintsHammerFissure = true }
            let node = warningRings[telegraph.id] ?? BattleWarningNode(groundScale: Self.groundScale, coldHammer: mapID == .cryo,
                                                                     hammerCharge: BattleWarningNode.isHammerCharge(telegraph, in: snapshot))
            if warningRings[telegraph.id] == nil {
                warningRings[telegraph.id] = node
                threats.addChild(node)
            }
            let flowPulse: Double? = if telegraph.kind == .waterBasin, case .lane = telegraph.shape { sluicePulse } else { nil }
            node.apply(telegraph, cameraScale: cameraScale, reduceMotion: reduceMotion,
                       webGlobLanding: webLandings.contains(telegraph.id),
                       coreSweepOptics: telegraph.isActive && sweepRays.contains { $0.id == telegraph.id },
                       raidEntry: telegraph.id == raidEntryID, sluicePulse: flowPulse)
            // A projectile launch guide still needs protection from weapon flashes,
            // but its rim must never cover a real damage boundary.
            if node.marksDangerOrShelter || telegraph.kind == .hiveFire {
                groundWarnings.add(telegraph.shape)
                if telegraph.drawsRoundLaneCaps, case let .lane(start, end, width) = telegraph.shape {
                    // The weapon FX mask is the same union as the visible swept footprint.
                    groundWarnings.add(.circle(center: start, radius: width / 2))
                    groundWarnings.add(.circle(center: end, radius: width / 2))
                }
            }
        }
        removeHidden(&warningRings, visible: visible)
        paintedHammerFissureReducedMotion = paintsHammerFissure ? reduceMotion : nil
        tunnelEaterAcidTrail = renderGroundTrail(tunnelEaterAcidTrail, centers: trailCenters, radius: trailRadius,
                                                cameraScale: cameraScale, tint: .iskra(0x8DFF6A), fractures: false)
        hammerHotTrail = renderGroundTrail(hammerHotTrail, centers: hotTrailCenters, radius: hotTrailRadius,
                                           cameraScale: cameraScale, tint: .iskra(0xFFAE63), fractures: true)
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

    private func renderGroundTrail(_ previous: BattleGroundTrailNode?, centers: [Vector2], radius: Double,
                                   cameraScale: CGFloat, tint: UIColor, fractures: Bool) -> BattleGroundTrailNode? {
        guard !centers.isEmpty else {
            previous?.removeFromParent()
            return nil
        }
        let trail = previous ?? BattleGroundTrailNode(groundScale: Self.groundScale, tint: tint, fractures: fractures)
        if previous == nil { threats.addChild(trail) }
        trail.apply(centers: centers, radius: radius, cameraScale: cameraScale)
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

    private func renderReaperGhosts(at time: Double, in viewport: CGRect, fraction: CGFloat) {
        let currentGhosts = mapID == .hive ? latest.hiveReaperDashGhosts : latest.orbitReaperDashGhosts
        let priorGhosts = mapID == .hive ? previous.hiveReaperDashGhosts : previous.orbitReaperDashGhosts
        // Match the floor warnings' visible tick. Only positions of a continuing
        // ghost are interpolated; entry and exit do not use a future frame.
        let ghosts = time < latest.visualTime ? priorGhosts : currentGhosts
        guard !ghosts.isEmpty || !reaperGhosts.isEmpty else { return }
        let cameraScale = battleCamera.xScale
        let bounds = viewport.insetBy(dx: -3 * cameraScale, dy: -3 * cameraScale)
        var visible = Set<Int>()
        for ghost in ghosts {
            func matches(_ candidate: OrbitReaperDashGhost) -> Bool {
                candidate.id == ghost.id && candidate.heading == ghost.heading && candidate.radius == ghost.radius
            }
            let prior = priorGhosts.first(where: matches)?.position ?? ghost.position
            let current = currentGhosts.first(where: matches)?.position ?? ghost.position
            let center = Self.interpolate(prior, current, fraction: fraction)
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
        guard !suspended, latest.phase == .playing, latest.chassisAssembly == nil, !latest.bossSalvagePending, joystickTouch == nil,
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
        expeditionBeaconGuide?.isHidden = true
        layoutJoystick()
    }

    private func renderExpeditionBeaconGuide(hero: CGPoint, scale: CGFloat) {
        guard !suspended, latest.phase == .playing, latest.chassisAssembly == nil, !latest.bossSalvagePending,
              let world = latest.supplementalExpeditionWorld, !world.beaconReached,
              let arena = latest.supplementalArena, arena.id == world.sector,
              scale.isFinite, scale > 0 else {
            expeditionBeaconGuide?.isHidden = true
            return
        }
        let center = battleCamera.position
        func toScreen(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - center.x) / scale, y: (point.y - center.y) / scale)
        }
        let aim = toScreen(Self.project(arena.route.beacon))
        guard let pose = ExpeditionBeaconGuide.Pose.solve(target: aim, hero: toScreen(hero), size: size,
                                                          header: combatHeaderInset, dock: combatDockInset) else {
            expeditionBeaconGuide?.isHidden = true
            return
        }
        let guide: ExpeditionBeaconGuide
        if let prior = expeditionBeaconGuide {
            guide = prior
        } else {
            guide = ExpeditionBeaconGuide()
            expeditionBeaconGuide = guide
            // Below the touch control, above the arena. Never make this an input target.
            battleCamera.addChild(guide)
        }
        guide.apply(pose)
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

@MainActor
private final class ExpeditionBeaconGuide: SKNode {
    struct Pose {
        let center: CGPoint
        let heading: CGFloat
        let opacity: CGFloat

        static func solve(target: CGPoint, hero: CGPoint, size: CGSize, header: CGFloat, dock: CGFloat) -> Self? {
            guard size.width.isFinite, size.height.isFinite, target.x.isFinite, target.y.isFinite,
                  hero.x.isFinite, hero.y.isFinite, header.isFinite, dock.isFinite, header > 0, dock > 0 else { return nil }
            let sideMargin: CGFloat = 9
            let panelGap: CGFloat = 6
            let footprint: CGFloat = 22
            let width = size.width - 2 * sideMargin
            let height = size.height - header - dock - 2 * panelGap
            guard width > 2 * footprint + 1, height > 2 * footprint + 1 else { return nil }
            let play = CGRect(x: -size.width / 2 + sideMargin, y: -size.height / 2 + dock + panelGap,
                              width: width, height: height)
            let outside = max(play.minX - target.x, target.x - play.maxX, play.minY - target.y, target.y - play.maxY)
            guard outside > 0 else { return nil }
            let marker = play.insetBy(dx: footprint, dy: footprint)
            // Bound the starting point inside the ray box even during cinematic offsets.
            let origin = CGPoint(x: min(marker.maxX - 0.5, max(marker.minX + 0.5, hero.x)),
                                 y: min(marker.maxY - 0.5, max(marker.minY + 0.5, hero.y)))
            let dx = target.x - origin.x, dy = target.y - origin.y
            let horizontal = abs(dx) <= 1e-8 ? CGFloat.infinity : ((dx > 0 ? marker.maxX : marker.minX) - origin.x) / dx
            let vertical = abs(dy) <= 1e-8 ? CGFloat.infinity : ((dy > 0 ? marker.maxY : marker.minY) - origin.y) / dy
            let hit = min(horizontal, vertical)
            guard hit.isFinite, hit >= 0, hit < 1 else { return nil }
            let k = min(1, outside / 14)
            return Self(center: CGPoint(x: origin.x + dx * hit, y: origin.y + dy * hit),
                        heading: atan2(dy, dx), opacity: k * k * (3 - 2 * k))
        }
    }

    private let arrow = SKShapeNode()

    override init() {
        super.init()
        name = "expedition-beacon-bearing"
        zPosition = 95
        let bezel = SKShapeNode(path: Self.shape([(-8, -11), (8, -11), (12, -6), (12, 6),
                                                   (8, 11), (-8, 11), (-12, 6), (-12, -6)]))
        bezel.fillColor = .iskra(0x061627)
        bezel.strokeColor = .iskra(0x6CB0BF)
        bezel.lineWidth = 1.15
        bezel.lineJoin = .round
        addChild(bezel)
        let optic = CGMutablePath()
        optic.addPath(Self.shape([(-4.5, 0), (0, 5.2), (4.5, 0), (0, -5.2)]))
        optic.move(to: CGPoint(x: -8.0, y: -4.1))
        optic.addLine(to: CGPoint(x: -8.0, y: 4.1))
        optic.move(to: CGPoint(x: 8.0, y: -4.1))
        optic.addLine(to: CGPoint(x: 8.0, y: 4.1))
        let lens = SKShapeNode(path: optic)
        lens.strokeColor = .iskra(0xA7F9F5)
        lens.lineWidth = 1.35
        lens.lineCap = .round
        lens.lineJoin = .round
        lens.zPosition = 0.1
        addChild(lens)
        arrow.path = Self.shape([(12.4, -4.4), (20, 0), (12.4, 4.4), (14.2, 0)])
        arrow.fillColor = .iskra(0xB6FAF6)
        arrow.strokeColor = .iskra(0x071728)
        arrow.lineWidth = 1
        arrow.lineJoin = .round
        arrow.zPosition = 0.2
        addChild(arrow)
    }

    required init?(coder: NSCoder) { nil }

    func apply(_ pose: Pose) {
        position = pose.center
        arrow.zRotation = pose.heading
        alpha = pose.opacity
        isHidden = false
    }

    private static func shape(_ points: [(CGFloat, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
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

/// Reusable cutter: exactly the same beveled rotor and hub in its cradle and in flight.
@MainActor
private final class SawRotorArt: SKNode {
    enum Finish: Hashable {
        case steel, relay, mill
        init(_ evolution: EvolutionID?) {
            switch evolution {
            case .relaySaw: self = .relay
            case .sawmill: self = .mill
            default: self = .steel
            }
        }
        var color: UIColor {
            switch self {
            case .steel: .iskra(0xF5A840)
            case .relay: .iskra(0x78F5C9)
            case .mill: .iskra(0xFF7542)
            }
        }
    }

    private static var textures: [Finish: SKTexture] = [:]
    private let rotor = SKSpriteNode()
    private let lip = SKSpriteNode()
    private var finish: Finish?

    override init() {
        super.init()
        name = "hero-saw-physical-rotor"
        lip.color = .iskra(0x243945)
        lip.colorBlendFactor = 1
        lip.zPosition = -0.02
        addChild(lip)
        addChild(rotor)
    }
    required init?(coder: NSCoder) { nil }

    static func radius(stage: Int, finish: Finish) -> CGFloat {
        switch finish {
        case .relay: 9.0
        case .mill: 10.6
        case .steel: [6.7, 8.0, 9.2, 10.2][min(4, max(1, stage)) - 1]
        }
    }

    func render(finish: Finish, stage: Int, scale: CGFloat, openness: CGFloat,
                dockAspect: CGFloat, heading: CGFloat, spin: CGFloat, faceAspect: CGFloat = 0.44) {
        if self.finish != finish {
            self.finish = finish
            let texture = Self.texture(finish)
            rotor.texture = texture
            lip.texture = texture
        }
        let diameter = Self.radius(stage: stage, finish: finish) * scale * 2 * (1 + 0.16 * openness)
        // Texture is an unprojected circle with 8% margin around its teeth.
        rotor.size = CGSize(width: diameter / 0.92, height: diameter / 0.92)
        lip.size = rotor.size
        lip.zRotation = spin
        rotor.zRotation = spin
        xScale = 1
        // Preserve the measured dock exactly. A released cutter flies edge-on,
        // not as a broad face aimed at the camera.
        yScale = dockAspect + (faceAspect - dockAspect) * openness
        zRotation = heading
        // Keep the bevel below the disc in screen space, including when
        // heading takes the equivalent half-turn at the start of a catch.
        let drop = diameter * 0.055
        lip.position = CGPoint(x: -sin(heading) * drop, y: -cos(heading) * drop / yScale)
    }

    private static func texture(_ finish: Finish) -> SKTexture {
        if let existing = textures[finish] { return existing }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { output in
            let ctx = output.cgContext
            ctx.translateBy(x: 64, y: 64)
            func ring(_ radius: CGFloat, fill: UIColor, edge: UIColor? = nil, width: CGFloat = 1) {
                let rect = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
                ctx.setFillColor(fill.cgColor)
                ctx.fillEllipse(in: rect)
                if let edge {
                    ctx.setStrokeColor(edge.cgColor)
                    ctx.setLineWidth(width)
                    ctx.strokeEllipse(in: rect)
                }
            }
            func toothPath(margin: CGFloat) -> CGPath {
                let path = CGMutablePath()
                for index in 0..<12 {
                    let start = CGFloat(index) * .pi / 6
                    for (step, sample) in [(0.0, 44.0), (0.27, 47.0), (0.50, 58.2), (0.81, 57.8), (0.96, 46.0)].enumerated() {
                        let angle = start + CGFloat(sample.0) * .pi / 6
                        let r = CGFloat(sample.1) - margin
                        let point = CGPoint(x: cos(angle) * r, y: sin(angle) * r)
                        if index == 0 && step == 0 { path.move(to: point) }
                        else { path.addLine(to: point) }
                    }
                }
                path.closeSubpath()
                return path
            }
            // One cached painting for both views. Repeat every facet at the
            // catch interval: even a single asymmetric shine would jump at rest.
            let ink = UIColor.iskra(0x040B19)
            ctx.setFillColor(ink.cgColor)
            ctx.addPath(toothPath(margin: 0))
            ctx.fillPath()
            ctx.setFillColor(finish.color.cgColor)
            ctx.addPath(toothPath(margin: 2.5))
            ctx.fillPath()
            ctx.setFillColor(ink.withAlphaComponent(0.65).cgColor)
            ctx.addPath(toothPath(margin: 9))
            ctx.fillPath()

            let folds = CGMutablePath()
            let lights = CGMutablePath()
            for index in 0..<12 {
                let a = CGFloat(index) * .pi / 6
                func point(_ phase: CGFloat, _ radius: CGFloat) -> CGPoint {
                    let angle = a + phase * .pi / 6
                    return CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
                }
                folds.move(to: point(0.15, 30))
                folds.addLine(to: point(0.53, 48))
                folds.addLine(to: point(0.78, 36))
                folds.addLine(to: point(0.48, 30))
                folds.closeSubpath()
                lights.move(to: point(0.27, 44.5))
                lights.addLine(to: point(0.50, 55.7))
                lights.addLine(to: point(0.81, 55.3))
                lights.addLine(to: point(0.58, 49.2))
                lights.closeSubpath()
            }
            ctx.setFillColor(UIColor.iskra(0x233E5D).cgColor)
            ctx.addPath(folds)
            ctx.fillPath()
            let glint = UIColor.white.withAlphaComponent(0.70)
            ctx.setFillColor(glint.cgColor)
            ctx.addPath(lights)
            ctx.fillPath()

            // A quiet moat separates the continuous blue rim from the hot core.
            ring(32, fill: .iskra(0x09162B), edge: ink, width: 5)
            ring(26, fill: .iskra(0x09162B), edge: .iskra(0x71B9D7), width: 4)
            ring(14, fill: finish.color.withAlphaComponent(0.24))
            ring(8, fill: finish.color.withAlphaComponent(0.85))
            ring(3.2, fill: glint)
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        textures[finish] = texture
        return texture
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

@MainActor
private final class BattlePlayerProjectileNode: SKNode {
    struct SawPose {
        static let resizeDuration = 0.13
        let scale: CGFloat
        let span: CGFloat
        let speed: CGFloat
        let dockHeading: CGFloat
        let dockAspect: CGFloat
        let returning: Bool
    }

    private struct SawSpinState {
        private struct Capture {
            let from: CGFloat
            let tooth: CGFloat
            let initialSpan: CGFloat
            var closestSpan: CGFloat
        }

        private var capture: Capture?
        private var bias: CGFloat = 0
        private var painted: CGFloat?
        private var wasReduced = false

        mutating func phase(rotation: CGFloat, rate: CGFloat, span: CGFloat,
                            returning: Bool, reduceMotion: Bool) -> CGFloat {
            guard !reduceMotion else {
                self = SawSpinState()
                wasReduced = true
                return 0
            }
            let reach = max(0, min(1, span))
            let free = returning ? rotation : rotation * reach
            if wasReduced {
                bias = -free
                wasReduced = false
            }
            let result: CGFloat
            if returning, reach < 1 {
                var lock: Capture
                if let capture {
                    lock = capture
                } else {
                    let tooth = CGFloat.pi / 6
                    let start = free + bias
                    // Freeze one index on entry. Start from the free phase
                    // even if the first frame arrives midway to the cradle.
                    let coast = rate * CGFloat(SawPose.resizeDuration) * reach * 0.5
                    lock = Capture(from: start, tooth: ((start + coast) / tooth).rounded() * tooth,
                                   initialSpan: reach, closestSpan: reach)
                }
                lock.closestSpan = min(lock.closestSpan, reach)
                let q = lock.initialSpan > 0 ? 1 - lock.closestSpan / lock.initialSpan : 1
                result = lock.from + (lock.tooth - lock.from) * q * (2 - q)
                capture = lock
            } else {
                if capture != nil, let painted {
                    // A moving pilot can pull the cradle away again.
                    // Resume free spin from the painted phase, not age zero.
                    bias = painted - free
                    capture = nil
                }
                result = free + bias
            }
            painted = result
            return result
        }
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

    private static var boltTextures = [UInt64: SKTexture]()

    private let style: Style
    private let radius: CGFloat
    private let tint: UIColor
    private let heat: UIColor
    private let heavy: Bool
    private let secondary: Bool
    private let focused: Bool
    private let sawStage: Int
    private let sawRotor: SawRotorArt?
    private var sawSpinState = SawSpinState()
    private var sawPlaneTurn: CGFloat?
    private let sawFinish: SawRotorArt.Finish
    private let relay: Bool
    private let model = SKNode()
    private let trail = SKNode()
    private let layers: [SKShapeNode]
    private let atlas: HeroProjectileAtlas?
    private var mesh: SKSpriteNode?
    private var outlineScale: CGFloat?
    private var beltReach: CGFloat?
    private let orbSeed: Double
    private var orbPhase: Double?
    private var orbWake: CGFloat?
    private var orbWakeDistance: CGFloat?

    init(style: Style, projectile: ProjectileState, color: String?) {
        self.style = style
        radius = CGFloat(projectile.radius)
        heavy = projectile.evolution == .siegeSlug || projectile.evolution == .sawmill
        secondary = projectile.mountPort == .chamber(1)
        focused = projectile.evolution == .pinpoint
        sawStage = min(4, max(1, projectile.sawFlight?.stage ?? 1))
        sawFinish = SawRotorArt.Finish(projectile.evolution)
        sawRotor = style == .saw ? SawRotorArt() : nil
        relay = projectile.evolution == .relaySaw
        orbSeed = Double(projectile.id % 17) * 0.073
        let hex: UInt32
        if style == .saw, !relay {
            hex = heavy ? 0xFFB36B : 0xFF9A3D
        } else if projectile.chassisMechanic == .miniGuns {
            hex = 0x9FF0FF
        } else {
            hex = color.flatMap { UInt32($0.drop(while: { $0 == "#" }), radix: 16) } ?? style.fallbackColor
        }
        tint = .iskra(hex)
        heat = Self.shellHeat(hex, mix: secondary ? 0.64 : 0.44)
        switch style {
        case .saw: atlas = nil
        case .shard: atlas = HeroProjectileAtlas.named(style.rawValue)
        default: atlas = nil
        }
        let layerCount: Int = switch style {
        case .bolt, .shard: 0
        case .pulse: 2
        case .belt: 3
        case .orb: 4
        case .shell: 5
        case .charge: 6
        case .saw: 2
        }
        layers = (0..<layerCount).map { _ in SKShapeNode() }
        super.init()
        name = "hero-projectile-\(style.rawValue)"
        zPosition = 32
        model.zPosition = 1
        addChild(trail)
        addChild(model)
        if let sawRotor { model.addChild(sawRotor) }
        for (index, layer) in layers.enumerated() {
            layer.strokeColor = .clear
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.zPosition = CGFloat(index) * 0.01
            let hasTail = style == .shell || style == .charge
            let onTrail = style == .saw || ((style == .orb || hasTail) && index == 0)
            (onTrail ? trail : model).addChild(layer)
        }
        if style == .bolt {
            let head = 0.6 + radius * 0.5
            let tail = (10 + radius * 3.4).rounded()
            let sprite = SKSpriteNode(texture: Self.bolt(hex, headRatio: head / (tail + head)), color: .white,
                                      size: CGSize(width: tail + head, height: 2 * head))
            sprite.anchorPoint = CGPoint(x: tail / (tail + head), y: 0.5)
            sprite.blendMode = .add
            model.addChild(sprite)
            yScale = BattleScene.groundScale
        } else if style == .pulse {
            fill(0, polygon([(-4.5, 1.7), (2.2, 1.7), (4.5, 0.85), (4.5, -0.85), (2.2, -1.7), (-4.5, -1.7)]),
                 tint.withAlphaComponent(0.93))
            bar(1, from: -2.5, to: 3, halfWidth: 0.5, color: .white)
            yScale = BattleScene.groundScale
        } else if let atlas, let first = atlas.frames.first {
            let sprite = SKSpriteNode(texture: first)
            sprite.anchorPoint = CGPoint(x: atlas.layout.anchorX, y: atlas.layout.anchorY)
            sprite.size = CGSize(width: atlas.layout.width, height: atlas.layout.height)
            mesh = sprite
            model.addChild(sprite)
        }
    }

    required init?(coder: NSCoder) { nil }

    func render(center: CGPoint, worldHeading: CGFloat, projectedHeading: CGFloat, age: Double, time _: Double,
                altitude: CGFloat, lobPitch: CGFloat, orbTravel: CGFloat?, cameraScale: CGFloat,
                saw: SawPose?, reduceMotion: Bool) {
        position = center
        let age = max(0, age)
        let px = cameraScale
        switch style {
        case .bolt:
            model.zRotation = worldHeading
            model.xScale = 0.30 + 0.70 * CGFloat(min(1, age / 0.07))
        case .pulse:
            model.zRotation = worldHeading
        case .belt:
            model.zRotation = projectedHeading
            let reach = max(8 * px, radius * 3.1) * CGFloat(max(0.4, min(1, age / 0.035))) * (reduceMotion ? 0.78 : 1)
            guard beltReach != reach || outlineScale != px else { return }
            beltReach = reach
            outlineScale = px
            let nose = min(1.9 * px, radius * 0.65)
            bar(0, from: -reach - 0.5 * px, to: nose + 0.5 * px, halfWidth: 1.5 * px, color: .iskra(0x21170E))
            bar(1, from: -reach, to: nose, halfWidth: 0.68 * px, color: tint)
            bar(2, from: -2.5 * px, to: nose, halfWidth: 0.85 * px, color: .iskra(0xFFF0C0))
        case .shell:
            model.zRotation = projectedHeading
            trail.zRotation = projectedHeading
            if heavy {
                model.xScale = 1.55; model.yScale = 0.86
                trail.xScale = 1.55; trail.yScale = 0.86
            }
            renderShell(age: age, px: px, quiet: reduceMotion)
        case .charge:
            model.zRotation = projectedHeading + lobPitch
            trail.zRotation = model.zRotation
            renderCharge(altitude: altitude, px: px, quiet: reduceMotion)
        case .orb:
            trail.zRotation = projectedHeading
            renderOrb(age: age, zoom: px, travel: orbTravel, quiet: reduceMotion)
        case .saw:
            guard let saw else { return }
            let dockRadius = SawRotorArt.radius(stage: sawStage, finish: sawFinish) * saw.scale
            let visualRadius = dockRadius * (1 + 0.16 * saw.span)
            // The plane has no arrowhead. Return along the same line rather
            // than turning the broad face through 180°. Unwrap around the
            // previous partial turn, not around the moving wrist's ±π seam.
            let delta = projectedHeading - saw.dockHeading
            let reference = sawPlaneTurn ?? 0
            let turn = delta - ((delta - reference) / .pi).rounded() * .pi
            sawPlaneTurn = saw.span > 0 && saw.span < 1 ? turn : nil
            let rate: CGFloat = heavy ? 15 : 21
            let phase = sawSpinState.phase(rotation: CGFloat(age) * rate, rate: rate, span: saw.span,
                                           returning: saw.returning, reduceMotion: reduceMotion)
            let planeHeading = saw.dockHeading + turn * saw.span
            sawRotor?.render(finish: sawFinish, stage: sawStage, scale: saw.scale, openness: saw.span,
                             dockAspect: saw.dockAspect, heading: planeHeading, spin: phase)

            // Two short traces start under the trailing rim, not outside the
            // cutting plane. Clear them before the blade joins the same axle.
            let exit = min(1, max(0, (saw.span - 0.56) / 0.44))
            let vx = cos(projectedHeading), vy = sin(projectedHeading)
            let ax = cos(planeHeading), ay = sin(planeHeading)
            let agreement = ax * vx + ay * vy
            // While the catch banks across the actual travel line, don't
            // carry the traces around the rotor like a second pair of teeth.
            let aligned = min(1, max(0, (abs(agreement) - 0.66) / 0.25))
            let visible = exit * exit * (3 - 2 * exit) * aligned * aligned * (3 - 2 * aligned)
            let reach = min(0.66 * visualRadius, saw.speed * 0.018) * visible
            if reduceMotion || reach <= 0.25 {
                layers[0].path = nil
                layers[1].path = nil
            } else {
                let back: CGFloat = agreement < 0 ? 1 : -1
                let halfWidth = 0.038 * visualRadius
                for side in 0..<2 {
                    let sign: CGFloat = side == 0 ? -1 : 1
                    let edge = sign * 0.125 * visualRadius
                    let x = back * ax * 0.55 * visualRadius - ay * edge
                    let y = back * ay * 0.55 * visualRadius + ax * edge
                    let wing = sign * halfWidth
                    fill(side, polygon([(x - ay * wing, y + ax * wing),
                                        (x + ay * wing, y - ax * wing),
                                        (x - vx * reach, y - vy * reach)]),
                         tint.withAlphaComponent(0.43 * visible))
                }
            }
        case .shard:
            let frame = Int((worldHeading * 16 / (2 * .pi)).rounded())
            renderMesh(frame: frame, scale: 1.35)
        }
    }

    // Same icosahedral design as the web orb, but this is the live solid:
    // twelve unit vectors, twenty welded facets, and no baked phase atlas.
    private static let orbVertices: [SIMD3<Double>] = {
        let t = (1 + sqrt(5.0)) / 2
        let scale = 1 / sqrt(1 + t * t)
        return [SIMD3(-1, t, 0), SIMD3(1, t, 0), SIMD3(-1, -t, 0), SIMD3(1, -t, 0),
                SIMD3(0, -1, t), SIMD3(0, 1, t), SIMD3(0, -1, -t), SIMD3(0, 1, -t),
                SIMD3(t, 0, -1), SIMD3(t, 0, 1), SIMD3(-t, 0, -1), SIMD3(-t, 0, 1)].map { $0 * scale }
    }()

    private static let orbFaces: [(a: Int, b: Int, c: Int, tone: Int)] = [
        (0,11,5,0), (0,5,1,1), (0,1,7,0), (0,7,10,2), (0,10,11,1),
        (1,5,9,2), (5,11,4,0), (11,10,2,2), (10,7,6,0), (7,1,8,1),
        (3,9,4,1), (3,4,2,2), (3,2,6,1), (3,6,8,0), (3,8,9,2),
        (4,9,5,1), (2,4,11,1), (6,2,10,0), (8,6,7,2), (9,8,1,0)
    ]

    private static let orbFacetStyles: [(fill: UIColor, edge: UIColor)] = [
        (.iskra(0x123149), .iskra(0x62DCFF).withAlphaComponent(0.92)),
        (.iskra(0x225673), .iskra(0x9DEEFF).withAlphaComponent(0.92)),
        (.iskra(0x3C829D), .iskra(0xE2FCFF).withAlphaComponent(0.92))
    ]

    private func renderOrb(age: Double, zoom: CGFloat, travel: CGFloat?, quiet: Bool) {
        let time = age.isFinite ? min(8, max(0, age)) : 0
        let r = radius.isFinite ? max(0.5, radius) : 5
        let px = zoom.isFinite ? min(1.45, max(0.65, zoom)) : 1
        // At t = 0 there is no wake behind the muzzle. Both borders and
        // phase use age, not world X, direction or time of culling.
        let launch = min(1, CGFloat(time / 0.085))
        let extensionMix = launch * launch * (3 - 2 * launch) * (quiet ? 0.62 : 1)
        // The hull is already the interpolated live position. Cap the
        // wake on that same projected axis at the corrected launch point.
        let inferred = 4.4 * r * min(1, CGFloat(time / 0.13))
        let limit = min(4.4 * r, max(0, travel.flatMap { $0.isFinite ? $0 : nil } ?? inferred))
        if orbWake != extensionMix || orbWakeDistance != limit || outlineScale != px {
            orbWake = extensionMix
            orbWakeDistance = limit
            let wake = CGMutablePath()
            if extensionMix > 0 {
                for (index, off) in [-0.55, 0, 0.55].enumerated() {
                    let y = CGFloat(off) * r
                    let near = (index == 1 ? 1.06 : 1.20) * r
                    let maxTail = (index == 1 ? 3.34 : 2.0) * r
                    let tip = min(limit, near + maxTail * extensionMix)
                    guard tip > near else { continue }
                    wake.move(to: CGPoint(x: -near, y: y))
                    wake.addLine(to: CGPoint(x: -tip, y: y))
                }
            }
            stroke(0, wake, tint.withAlphaComponent(quiet ? 0.34 : 0.45), width: 1.2 * px, additive: true)
        }

        let phase = quiet ? 0.23 : orbSeed + 2.20 * time
        if orbPhase == phase && outlineScale == px { return }
        orbPhase = phase
        outlineScale = px
        // Tilt the equator and project into the battle's orthographic view.
        // Front triangles tile the convex solid, so there is no sorting pass,
        // frame swap, screen additive cloud or independent flat center disk.
        let cs = cos(phase), sn = sin(phase)
        let pitch = 0.42 + 0.50
        let cp = cos(pitch), sp = sin(pitch)
        let points = Self.orbVertices.map { v -> CGPoint in
            let x = v.x * cs - v.y * sn
            let y = v.x * sn + v.y * cs
            return CGPoint(x: r * 1.25 * CGFloat(x), y: r * 1.25 * CGFloat(y * sp + v.z * cp))
        }
        let paths = (0..<3).map { _ in CGMutablePath() }
        var shown = false
        for (i, j, k, tone) in Self.orbFaces {
            let a = points[i], b = points[j], c = points[k]
            let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard area > 0 else { continue }
            let path = paths[tone]
            path.move(to: a); path.addLine(to: b); path.addLine(to: c); path.closeSubpath()
            shown = true
        }
        if !shown {
            // Defensive fallback clears all three previous paths and keeps a
            // restrained static outline, rather than reusing a stale pose.
            paths[1].addEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        }
        for (index, path) in paths.enumerated() {
            let style = Self.orbFacetStyles[index]
            fill(index + 1, path, style.fill)
            stroke(index + 1, path, style.edge, width: 0.90 * px)
        }
    }

    private func renderShell(age: Double, px: CGFloat, quiet: Bool) {
        let burn = CGFloat(min(1, age / 0.055))
        let tail = radius * (secondary ? 1.8 : 2.55) * burn * (quiet ? 0.62 : 1)
        fill(0, polygon([(-radius * 0.72 - tail, 0), (-radius * 0.72, 0.32 * radius),
                         (-radius * 0.72, -0.32 * radius)]), heat.withAlphaComponent(quiet ? 0.47 : 0.65))
        guard outlineScale != px else { return }
        outlineScale = px
        let hull = polygon([(-0.94, 0.29), (-0.55, 0.66), (0.26, 0.67), (0.96, 0),
                            (0.26, -0.67), (-0.55, -0.66), (-0.94, -0.29)], scale: radius)
        casing(hull, fill: .iskra(0x3E2523), dark: .iskra(0x130E11), darkWidth: 2.7 * px,
               edge: tint.withAlphaComponent(0.64), edgeWidth: 0.9 * px)
        fill(3, polygon([(-0.59, 0.30), (0.24, 0.43), (0.72, 0), (0.24, -0.43), (-0.59, -0.30)], scale: radius), heat)
        fill(4, polygon([(-0.25, 0.14), (0.25, 0.23), (0.57, 0), (0.22, -0.19), (-0.25, -0.14)], scale: radius),
             .iskra(0xFFF0C0))
    }

    private func renderCharge(altitude: CGFloat, px: CGFloat, quiet: Bool) {
        let r = max((focused ? 7 : secondary ? 4.8 : 6) * px, focused ? 7.3 : secondary ? 5.1 : 6.3)
        layers[0].isHidden = quiet || altitude <= 3
        guard outlineScale != px else { return }
        outlineScale = px
        let marks = line([(-1.0, 0), (-1.95, 0)], scale: r)
        marks.move(to: CGPoint(x: -1.05 * r, y: -0.29 * r))
        marks.addLine(to: CGPoint(x: -1.58 * r, y: -0.36 * r))
        stroke(0, marks, tint.withAlphaComponent(0.43), width: 1.1 * px)
        let capsule = polygon([(-1, 0.37), (-0.53, 0.66), (0.59, 0.66), (1, 0.34),
                               (1, -0.34), (0.59, -0.66), (-0.53, -0.66), (-1, -0.37)], scale: r)
        casing(capsule, fill: .iskra(0x463127), dark: .iskra(0x161113), darkWidth: 2.9 * px,
               edge: tint.withAlphaComponent(0.88), edgeWidth: 1.1 * px)
        bar(3, from: -0.27 * r, to: 0.27 * r, halfWidth: 0.65 * r, color: tint)
        bar(4, from: -0.27 * r, to: 0.27 * r, halfWidth: 0.12 * r, color: .iskra(0xFFF3D3))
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

    private static func bolt(_ hex: UInt32, headRatio: CGFloat) -> SKTexture {
        let key = UInt64(hex) << 16 | UInt64((headRatio * 1024).rounded())
        if let texture = boltTextures[key] { return texture }
        let width: CGFloat = 192, height: CGFloat = 32
        let headWidth = width * headRatio
        let pivot = width - headWidth, center = height / 2
        let color = sheath(hex)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { renderer in
            let context = renderer.cgContext
            // Linear gradient sampled at texture resolution. The head remains round and the tail narrows to a point.
            for column in 0..<Int(width) {
                let x = CGFloat(column) + 0.5
                let offset = (width - x) / width
                let alpha = offset < 0.3 ? 0.95 - 0.15 * offset / 0.3 : 0.8 * (1 - offset) / 0.7
                let head = x <= pivot ? x / pivot : sqrt(max(0, 1 - pow((x - pivot) / headWidth, 2)))
                let half = center * head
                context.setFillColor(color.withAlphaComponent(alpha).cgColor)
                context.fill(CGRect(x: CGFloat(column), y: center - half, width: 1, height: 2 * half))
            }
            let core = 0.45 * center
            context.setFillColor(UIColor.white.withAlphaComponent(0.95).cgColor)
            let edge = (0...12).map { index in
                let angle = -CGFloat.pi / 2 + CGFloat(index) * .pi / 12
                return CGPoint(x: pivot + 0.45 * headWidth * cos(angle), y: center + core * sin(angle))
            }
            context.addLines(between: edge + [CGPoint(x: pivot * 0.45, y: center)])
            context.closePath()
            context.fillPath()
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        boltTextures[key] = texture
        return texture
    }

    private static func channels(_ hex: UInt32) -> [CGFloat] {
        [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    }

    private static func sheath(_ hex: UInt32) -> UIColor {
        let rgb = channels(hex)
        let low = min(rgb[0], min(rgb[1], rgb[2])), high = max(rgb[0], max(rgb[1], rgb[2]))
        let range = high - low
        guard range >= 40.0 / 255 else { return .iskra(hex) }
        let lightness = (high + low) / 2
        let saturation = range / (1 - abs(2 * lightness - 1))
        let shaded = min(lightness, 0.56)
        let chroma = min(1, saturation * 1.15 + 0.1) * (1 - abs(2 * shaded - 1))
        let adjusted = rgb.map { shaded + ($0 - lightness) * chroma / range }
        return UIColor(red: adjusted[0], green: adjusted[1], blue: adjusted[2], alpha: 1)
    }

    private static func shellHeat(_ tint: UInt32, mix: CGFloat) -> UIColor {
        let channels = zip(channels(0xFF5832), channels(tint)).map { $0.0 + ($0.1 - $0.0) * mix }
        return UIColor(red: channels[0], green: channels[1], blue: channels[2], alpha: 1)
    }
}

@MainActor
private final class BattleRocketPresentation: SKNode {
    private struct ReleasedWake {
        let node: BattleRocketWakeNode
        let at: Double
    }

    private static let releasedWakeLimit = 8
    private static let releasedWakeDuration = 0.072
    private var histories = [Int: RocketTrailHistory]()
    private var visibleNodes = [Int: BattleRocketWakeNode]()
    private var releasedWakes = [Int: ReleasedWake]()
    private var hulls: [RocketWakeStyle: [Int: SKTexture]] = [:]

    @MainActor
    struct Heading {
        private static let count = 32
        let key: Int
        let angle: CGFloat
        let projected: CGFloat
        let screenCorrection: CGFloat

        init(world: CGFloat, projected: CGFloat) {
            let turn = 2 * CGFloat.pi
            let nearest = Int((world * CGFloat(Self.count) / turn).rounded())
            key = (nearest % Self.count + Self.count) % Self.count
            angle = CGFloat(key) * turn / CGFloat(Self.count)
            self.projected = projected
            let baked = atan2(sin(angle) * BattleScene.groundScale, cos(angle))
            let delta = projected - baked
            screenCorrection = atan2(sin(delta), cos(delta))
        }

        var nozzleDistance: CGFloat {
            0.225 * hypot(cos(angle), sin(angle) * BattleScene.groundScale)
        }
    }

    static func bodySize(radius: CGFloat, cameraScale: CGFloat) -> CGSize {
        let span = max(radius * 3.6, 21 * cameraScale, radius * 2.6, 14 * cameraScale)
        return CGSize(width: span, height: span)
    }

    func hull(style: RocketWakeStyle, heading: Heading) -> SKTexture {
        if let texture = hulls[style]?[heading.key] { return texture }
        let texture = Self.makeHull(style: style, yaw: heading.angle)
        hulls[style, default: [:]][heading.key] = texture
        return texture
    }

    private typealias Vertex = SIMD3<Double>
    private struct Face {
        let points: [Vertex]
        let material: Int
    }

    private static let hullFaces: [Face] = {
        func ring(_ x: Double, _ r: Double) -> [Vertex] {
            (0..<6).map { i in
                let t = (Double(i) + 0.5) * .pi / 3
                return Vertex(x, cos(t) * r, sin(t) * r)
            }
        }
        let bands = [ring(-0.225, 0.071), ring(-0.176, 0.091), ring(0.035, 0.091),
                     ring(0.079, 0.100), ring(0.108, 0.091), ring(0.258, 0.084), ring(0.436, 0.009)]
        var faces = [Face(points: bands[0], material: 2), Face(points: bands[6], material: 1)]
        for row in 0..<6 {
            for i in 0..<6 {
                let j = (i + 1) % 6
                faces.append(Face(points: [bands[row][i], bands[row][j], bands[row + 1][j], bands[row + 1][i]],
                                  material: row == 2 ? 3 : (row == 5 ? 1 : (row == 0 ? 2 : 0))))
            }
        }
        for i in 0..<4 {
            let t = (Double(i) + 0.5) * .pi / 2
            let plate = [(-0.190, 0.078), (-0.065, 0.078), (-0.172, 0.192), (-0.225, 0.192)]
            for width in [-0.014, 0.014] {
                let points = plate.map { x, r in Vertex(x, cos(t) * r - sin(t) * width, sin(t) * r + cos(t) * width) }
                faces.append(Face(points: points, material: 4))
            }
        }
        return faces
    }()

    private static func makeHull(style: RocketWakeStyle, yaw: CGFloat) -> SKTexture {
        let c = cos(Double(yaw)), s = sin(Double(yaw))
        let floor = Double(BattleScene.groundScale)
        let lift = sqrt(1 - floor * floor)
        func view(_ p: Vertex) -> Vertex { Vertex(c * p.x - s * p.y, s * p.x + c * p.y, p.z) }
        let facets = hullFaces.map { ($0.points.map(view), $0.material) }.sorted { lhs, rhs in
            func depth(_ points: [Vertex]) -> Double {
                points.reduce(0) { $0 + (-$1.y * lift + $1.z * floor) } / Double(points.count)
            }
            return depth(lhs.0) < depth(rhs.0)
        }

        let size: CGFloat = 88
        let options = UIGraphicsImageRendererFormat()
        options.scale = 1
        options.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: options).image {
            let context = $0.cgContext
            context.setLineJoin(.round)
            for (points, material) in facets {
                let edgeA = points[1] - points[0], edgeB = points[2] - points[0]
                // Match the projection passed to the path below; unpitched XY
                // omits the visible area of upright neon facets.
                let edgeAY = edgeA.y * floor + edgeA.z * lift
                let edgeBY = edgeB.y * floor + edgeB.z * lift
                let projectedArea = abs(edgeA.x * edgeBY - edgeAY * edgeB.x)
                let facing = material == 4 ? 1.0 : projectedArea
                let fill: UInt32
                let rim: UInt32
                switch material {
                case 1: fill = facing > 0.01 ? 0x254967 : 0x12304E; rim = 0xC0ECFF
                case 2: fill = 0x07121F; rim = 0x456F94
                case 3: fill = 0x102642; rim = style.flame
                case 4: fill = 0x0F2841; rim = 0x72B6EC
                default: fill = facing > 0.014 ? 0x203D5D : 0x0B2137; rim = 0x4C8DC2
                }
                let path = CGMutablePath()
                path.addLines(between: points.map {
                    CGPoint(x: size * (0.5 + CGFloat($0.x)), y: size * (0.5 - CGFloat($0.y * floor + $0.z * lift)))
                })
                path.closeSubpath()
                context.addPath(path)
                context.setFillColor(UIColor.iskra(fill).cgColor)
                context.setStrokeColor(UIColor.iskra(rim).withAlphaComponent(material == 3 ? 0.9 : 0.68).cgColor)
                context.setLineWidth(material == 1 || material == 3 ? 1.9 : 1.35)
                context.drawPath(using: .fillStroke)
            }
        }
        return SKTexture(image: image)
    }

    func render(id: Int, evolution: EvolutionID?, center: CGPoint, heading: Heading, bodyWidth: CGFloat,
                age: Double, time: Double, viewport: CGRect, cameraScale: CGFloat, reduceMotion: Bool) {
        let style = RocketWakeStyle(evolution)
        let axis = CGPoint(x: cos(heading.projected), y: sin(heading.projected))
        let tail = bodyWidth * heading.nozzleDistance
        let nozzle = CGPoint(x: center.x - axis.x * tail, y: center.y - axis.y * tail)
        let points = histories[id, default: RocketTrailHistory()].record(nozzle, age: age,
            ignition: WeaponProjectileStyle.rocketIgnitionDelay(for: evolution), limit: style.pointLimit(reduceMotion: reduceMotion),
            reach: style.trailReach * cameraScale * (reduceMotion ? 0.65 : 1))
        guard !points.isEmpty else {
            removeVisible(id)
            return
        }

        let scale = bodyWidth * (28.0 / 40.0) / 14.4
        let flicker = reduceMotion ? 0.7 : 0.7 + 0.16 * sin(time * 38 + Double(center.x) * 0.3)
        let length = CGFloat(6 + 5 * flicker) * scale
        let tip = CGPoint(x: nozzle.x - axis.x * length, y: nozzle.y - axis.y * length)
        var left = tip.x, right = tip.x, bottom = tip.y, top = tip.y
        for sample in points {
            left = min(left, sample.x)
            right = max(right, sample.x)
            bottom = min(bottom, sample.y)
            top = max(top, sample.y)
        }
        let padding = max(3, scale * 2)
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
        wake.lastBounds = bounds
        wake.render(points: points, heading: heading.projected, flameLength: length, flameWidth: 1.45 * scale,
                    trailWidth: max(0.85 * cameraScale, scale * style.trailWidth))
    }

    func keep(live: Set<Int>, at time: Double, viewport: CGRect, releaseTails: Bool, suspended: Bool) {
        // Never keep the nozzle or advance a frozen frame. The afterglow is just
        // the already drawn trail, not a delayed projectile or new effect.
        for (id, wake) in releasedWakes {
            let age = time - wake.at
            if !releaseTails || live.contains(id) || age < -1e-8 || !wake.node.lastBounds.intersects(viewport) {
                releasedWakes.removeValue(forKey: id)?.node.removeFromParent()
            } else if !suspended {
                if age >= Self.releasedWakeDuration {
                    releasedWakes.removeValue(forKey: id)?.node.removeFromParent()
                } else {
                    let remaining = CGFloat(1 - max(0, age) / Self.releasedWakeDuration)
                    wake.node.alpha = 0.68 * remaining * remaining
                }
            }
        }

        for id in histories.keys.filter({ !live.contains($0) }).sorted() {
            histories.removeValue(forKey: id)
            guard let node = visibleNodes.removeValue(forKey: id) else { continue }
            if releaseTails, !suspended, releasedWakes.count < Self.releasedWakeLimit,
               node.lastBounds.intersects(viewport), node.beginRelease() {
                releasedWakes[id] = ReleasedWake(node: node, at: time)
            } else {
                node.removeFromParent()
            }
        }
    }

    func clearReleasedWakes() {
        for wake in releasedWakes.values { wake.node.removeFromParent() }
        releasedWakes.removeAll(keepingCapacity: true)
    }

    private func removeVisible(_ id: Int) {
        visibleNodes.removeValue(forKey: id)?.removeFromParent()
    }
}

private enum RocketWakeStyle: Hashable {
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
        case .standard: 42
        case .carpet: 34
        case .interceptor: 52
        }
    }

    var trailWidth: CGFloat { self == .interceptor ? 0.62 : 0.8 }
    var hot: UInt32 { self == .interceptor ? 0xEFFFFF : 0xFFF0C8 }
    var cool: UInt32 { self == .interceptor ? 0x72C7D4 : 0xA8B8D4 }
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
    private struct Segment {
        let shape: SKShapeNode
        var length: CGFloat?
    }

    private let style: RocketWakeStyle
    private let flame = SKShapeNode()
    private let shade = SKShapeNode()
    private let core = SKShapeNode()
    private var segments = [Segment]()
    var lastBounds: CGRect = .null

    init(style: RocketWakeStyle) {
        self.style = style
        super.init()
        zPosition = 31.7
        // A single tapered plume with distinct hot top and darker lower facet.
        // Fixed paths, scaled along the axis rather than rebuilding every frame.
        let shapes: [(SKShapeNode, [CGPoint], UInt32, CGFloat)] = [
            (shade, [CGPoint(x: 0, y: -0.80), CGPoint(x: -1, y: 0.05), CGPoint(x: -0.28, y: 0.13), .zero],
             0x9C3815, 0.86),
            (flame, [CGPoint(x: 0, y: 0.72), CGPoint(x: -0.23, y: 0.94), CGPoint(x: -0.56, y: 0.43),
                     CGPoint(x: -1, y: 0.05), CGPoint(x: -0.28, y: 0.13), .zero],
             style.flame, 0.91),
            (core, [CGPoint(x: 0, y: -0.22), CGPoint(x: -0.46, y: 0.08), CGPoint(x: -0.17, y: 0.34), CGPoint(x: 0, y: 0.28)],
             style.hot, 0.95),
        ]
        for (index, item) in shapes.enumerated() {
            let path = CGMutablePath()
            path.addLines(between: item.1)
            path.closeSubpath()
            item.0.path = path
            item.0.lineWidth = 0
            item.0.fillColor = .iskra(index == 0 && style == .interceptor ? 0x126271 : item.2)
            item.0.alpha = item.3
            item.0.zPosition = 0.20 + CGFloat(index) * 0.01
            addChild(item.0)
        }
    }

    required init?(coder: NSCoder) { return nil }

    func beginRelease() -> Bool {
        guard segments.contains(where: { !$0.shape.isHidden && ($0.length ?? 0) > 0 }) else { return false }
        shade.isHidden = true
        flame.isHidden = true
        core.isHidden = true
        alpha = 0.68
        return true
    }

    func render(points: [CGPoint], heading: CGFloat, flameLength: CGFloat, flameWidth: CGFloat, trailWidth: CGFloat) {
        for shape in [shade, flame, core] {
            shape.position = points[0]
            shape.zRotation = heading
            shape.xScale = flameLength
            shape.yScale = flameWidth
        }

        let count = points.count - 1
        while segments.count < count {
            let shape = SKShapeNode()
            shape.lineCap = .round
            shape.strokeColor = .iskra(segments.count < 3 ? style.hot : style.cool)
            shape.zPosition = -CGFloat(segments.count) * 0.01
            addChild(shape)
            segments.append(Segment(shape: shape))
        }
        for index in segments.indices {
            let shape = segments[index].shape
            shape.isHidden = index >= count
            guard index < count else { continue }
            let start = points[index], end = points[index + 1]
            let dx = end.x - start.x, dy = end.y - start.y
            let length = hypot(dx, dy)
            if length != segments[index].length {
                let path = CGMutablePath()
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: length, y: 0))
                shape.path = path
                segments[index].length = length
            }
            shape.position = start
            shape.zRotation = atan2(dy, dx)
            let fade = 1 - CGFloat(index) / CGFloat(count)
            shape.lineWidth = (0.45 + 1.25 * fade) * trailWidth
            shape.alpha = (index < 3 ? 0.85 : 0.42) * fade
        }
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
private final class WorkshopBossModel: SKNode {
    private typealias Block = WorkshopBossMesh.Block
    private typealias Finish = WorkshopBossMesh.Finish

    private struct Pose: Equatable {
        let heading: Double
        let stance: Double
        let step: Double
        let opening: Double
        let detached: Bool
        let weaponCharge: Double
        let stroke: CGFloat
    }

    private struct DetachedArmPose: Equatable {
        let heading: Double
        let stroke: CGFloat
        let powered: Bool
    }

    private let role: WorkshopBossRole
    private let groundScale: CGFloat
    private let body: WorkshopBossMesh
    private var arms: [Int: WorkshopBossMesh] = [:]
    private var armPoses: [Int: DetachedArmPose] = [:]
    private var armShadows: [Int: SKShapeNode] = [:]
    private var previousPosition: CGPoint?
    private var stepPhase = 0.0
    private var lastPose: Pose?

    init(role: WorkshopBossRole, groundScale: CGFloat) {
        self.role = role
        self.groundScale = groundScale
        body = WorkshopBossMesh(groundScale: groundScale)
        super.init()
        switch role {
        case .twinLeader: name = "workshop-boss-twin-leader"
        case .twinPartner: name = "workshop-boss-twin-partner"
        case .breaker: name = "workshop-boss-breaker"
        }
        addChild(body)
    }

    required init?(coder: NSCoder) { nil }

    func wreckPieces() -> [BossWreckPiece] {
        guard !isHidden else { return [] }
        var pieces = body.wreckPieces(origin: position, depth: zPosition, alpha: alpha, limit: 24)
        for side in arms.keys.sorted() {
            guard let arm = arms[side], !arm.isHidden else { continue }
            pieces += arm.wreckPieces(origin: position, depth: zPosition, alpha: alpha, limit: 1)
        }
        return pieces
    }

    func apply(heading: Double, pose: WorkshopBossPresentation, vulnerable: Bool, reduceMotion: Bool, cameraScale: CGFloat,
               depth: (CGPoint) -> CGFloat) {
        let progress = min(1, max(0, pose.progress))
        let stance: Double
        switch pose.stage {
        case .wind: stance = reduceMotion ? -0.75 : -0.25 - 0.65 * progress
        case .active: stance = reduceMotion ? 0.75 : 0.18 + 0.82 * sin(.pi * progress)
        case .recover, nil: stance = 0
        }

        let stride = previousPosition.map { hypot(position.x - $0.x, position.y - $0.y) } ?? 0
        previousPosition = position
        if let stage = pose.stage, stage != .active { stepPhase = 0 }
        if !reduceMotion && pose.stage == nil && stride > 0.1 { stepPhase += Double(stride) * 0.19 }
        let step: Double = !reduceMotion && pose.stage == nil && stride > 0.1 ? sin(stepPhase) : 0
        let opening: Double
        if role == .breaker {
            opening = vulnerable ? 1 : 0
        } else if pose.stage == .recover {
            opening = reduceMotion ? 1 : min(1, 0.35 + progress * 5, max(0.35, (1 - progress) * 5))
        } else {
            opening = 0
        }
        let stroke = BattleWarningNode.strokeScale(for: cameraScale) * 0.84
        let charge: Double
        switch pose.stage {
        case .wind: charge = reduceMotion ? 0.64 : progress * 0.82
        case .active: charge = 1
        case .recover, nil: charge = 0
        }
        let current = Pose(heading: heading, stance: (stance * 28).rounded() / 28, step: (step * 16).rounded() / 16,
                           opening: (opening * 18).rounded() / 18, detached: !pose.parts.isEmpty,
                           weaponCharge: role == .breaker ? 0 : (charge * 16).rounded() / 16, stroke: stroke)
        if current != lastPose {
            let blocks = role == .breaker ? Self.breaker(current) : Self.twin(current, leader: role == .twinLeader)
            body.draw(blocks, heading: heading, stroke: stroke)
            lastPose = current
        }
        for shadow in armShadows.values { shadow.isHidden = true }
        for arm in arms.values { arm.isHidden = true }
        for part in pose.parts {
            let mesh: WorkshopBossMesh
            if let cached = arms[part.side] {
                mesh = cached
            } else {
                mesh = WorkshopBossMesh(groundScale: groundScale)
                mesh.name = "workshop-breaker-arm-\(part.side)"
                arms[part.side] = mesh
                addChild(mesh)
            }
            let ground = CGPoint(x: part.position.x, y: CGFloat(part.position.y) * groundScale)
            let local = CGPoint(x: ground.x - position.x, y: ground.y - position.y)
            mesh.position = CGPoint(x: local.x, y: local.y + CGFloat(part.height * 0.9))
            // Keep the arm's relative face order at its socket and transition to
            // its own ground depth once it has visibly cleared the rest of the rig.
            let socket = CGFloat(Double(part.side) * 36)
            let seat = CGPoint(x: socket * sin(heading), y: -socket * cos(heading) * groundScale)
            let clearance = min(1, hypot(local.x - seat.x, local.y - seat.y) / 16)
            let localDepth = (-local.y / groundScale * 0.68 + CGFloat(part.height) * 0.74) * 0.000002
            mesh.zPosition = localDepth + (depth(ground) - zPosition - localDepth) * clearance
            mesh.isHidden = false
            let armPose = DetachedArmPose(heading: part.heading, stroke: stroke, powered: clearance >= 0.7)
            if armPoses[part.side] != armPose {
                mesh.draw(Self.breakerArm(side: Double(part.side), across: 0, height: 0, powered: armPose.powered),
                          heading: part.heading, stroke: stroke)
                armPoses[part.side] = armPose
            }
            drawArmShadow(side: part.side, at: local, groundDepth: depth(ground))
        }
    }

    private func drawArmShadow(side: Int, at position: CGPoint, groundDepth: CGFloat) {
        let shadow: SKShapeNode
        if let cached = armShadows[side] {
            shadow = cached
        } else {
            shadow = SKShapeNode(ellipseOf: CGSize(width: 26, height: 11))
            shadow.fillColor = UIColor.black.withAlphaComponent(0.45)
            shadow.lineWidth = 0
            armShadows[side] = shadow
            addChild(shadow)
        }
        shadow.position = position
        shadow.zPosition = groundDepth - zPosition - 0.0007
        shadow.isHidden = false
    }

    private static func plate(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>, _ z: ClosedRange<Double>,
                              _ finish: Finish, bevel: Double = 3, taper: Double = 0) -> Block {
        Block(across: x, forward: y, height: z, bevel: bevel, finish: finish, taper: taper)
    }

    private static func feet(wide: Bool, step: Double, stance: Double) -> [Block] {
        let spread = wide ? 17.0 : 11.0
        let shoe = wide ? 10.0 : 7.5
        let shin = wide ? 20.0 : 16.0
        return [-1.0, 1].flatMap { side in
            let x = side * spread
            let offset = side * (step * 7 + max(0, stance) * 9)
            return [
                plate((x - shoe)...(x + shoe), (-10 + offset)...(14 + offset), 0...6, .graphite, bevel: 3),
                plate((x - 4.6)...(x + 4.6), (-6 + offset * 0.58)...(6 + offset * 0.58), 5...shin, .joint, bevel: 2),
                plate((x - shoe + 2)...(x + shoe - 2), (1 + offset * 0.45)...(9 + offset * 0.45),
                      8...(shin - 1), .steel, bevel: 2.5, taper: 1.15),
                plate((x - 4.5)...(x + 4.5), -4...6, (shin - 2)...(shin + 5), .joint, bevel: 1.5)
            ]
        }
    }

    private static func twin(_ pose: Pose, leader: Bool) -> [Block] {
        let weapon: WorkshopTwinWeapon = leader ? .flame : .cryo
        let armor: Finish = leader ? .ochre : .slate
        let optic: Finish = leader ? .amberLens : .mintLens
        let lean = pose.stance * (leader ? 3.2 : 2.4)
        let drop = -abs(pose.stance) * 2.2
        let chest = leader ? 22.0 : 18.5
        let helmet = leader ? 13.0 : 11.0
        let crown = leader ? 66.0 : 69.0
        let chestGap = 2.4 + pose.opening * 5.2

        var pieces = feet(wide: false, step: pose.step, stance: pose.stance)
        pieces += [
            plate(-15...15, -9...10, 17...24, .graphite, bevel: 3.5, taper: 1.8),
            plate(-9...9, -6...5, 23...29, .joint, bevel: 2),
            plate(-chest...chest, (-15 + lean)...(13 + lean), (27 + drop)...(49 + drop), .graphite,
                  bevel: 5, taper: leader ? 3.2 : 3.9),
            plate(-7.3...7.3, (11 + lean)...(16.2 + lean), (34 + drop)...(43 + drop),
                  pose.opening > 0 ? .exposed : .joint, bevel: 2),
            plate((-chest + 3)...(-chestGap), (6 + lean)...(17.5 + lean), (32 + drop)...(47 + drop), armor,
                  bevel: 3.8, taper: 1.9),
            plate(chestGap...(chest - 3), (6 + lean)...(17.5 + lean), (32 + drop)...(47 + drop), armor,
                  bevel: 3.8, taper: 1.9),
            plate(-7...7, (-8 + lean)...(8 + lean), (47 + drop)...(55 + drop), .joint, bevel: 2),
            plate(-helmet...helmet, (-12 + lean)...(11 + lean), (52 + drop)...(crown + drop), .graphite,
                  bevel: 4, taper: leader ? 2.1 : 2.7),
            plate((-helmet + 1)...(helmet - 1), (6 + lean)...(13.5 + lean), (54.5 + drop)...(63.3 + drop),
                  .joint, bevel: 2.1),
            plate((-helmet + 3)...(helmet - 3), (12 + lean)...(14.1 + lean), (57 + drop)...(60.6 + drop),
                  optic, bevel: 1.1),
            plate((-helmet + 0.6)...(helmet - 0.6), (5 + lean)...(14.8 + lean), (62 + drop)...(66 + drop),
                  .steel, bevel: 2.6)
        ]
        for side in [-1.0, 1] {
            let tool = side * weapon.muzzleAcross > 0
            let x = tool ? weapon.muzzleAcross : side * (chest + 4.5)
            let shoulderLean = tool ? lean * 0.45 : lean
            pieces += [
                plate((x - 7.5)...(x + 7.5), (-8 + shoulderLean)...(7 + shoulderLean),
                      (37 + drop)...(47 + drop), .joint, bevel: 3.3),
                plate((x - 8.5)...(x + 8.5), (-10 + shoulderLean)...(8 + shoulderLean),
                      (43 + drop)...(52 + drop), armor,
                      bevel: 3.8, taper: 2),
                plate((x - 4.9)...(x + 4.9), (-5 + shoulderLean)...(6 + shoulderLean),
                      (26 + drop)...(42 + drop), .steel, bevel: 2)
            ]
            if tool {
                pieces += weaponPieces(weapon, charge: pose.weaponCharge)
            } else {
                let reach = lean - pose.stance * 5
                pieces.append(plate((x - 5.2)...(x + 5.2), (1 + min(lean, reach))...(7 + max(lean, reach)),
                                    (24 + drop)...(32 + drop), .joint, bevel: 2.2))
                pieces.append(plate((x - 6)...(x + 6), (3 + reach)...(15 + reach),
                                    (21 + drop)...(34 + drop), .steel, bevel: 3, taper: 1.8))
            }
        }
        return pieces
    }

    private static func weaponPieces(_ weapon: WorkshopTwinWeapon, charge: Double) -> [Block] {
        let x = weapon.muzzleAcross
        let y = weapon.muzzleForward
        let z = weapon.muzzleHeight
        let lit = charge >= 0.31
        // The elbow seats the receiver. Its forward end and the nozzle aperture share the firing axis.
        let cradle = plate((x - 6.7)...(x + 6.7), -4...13, (z - 7)...(z + 6), .joint, bevel: 2.8)
        if weapon == .flame {
            let jacket: Finish = lit ? .chargedEmber : .ember
            let tank = x + 3.4
            let lift = 1.65 * charge
            return [
                cradle,
                // One thick tank and a single saddle make the fuel feed visible at combat scale.
                plate((tank - 8.3)...(tank + 8.3), -16 ... -1, (z - 7.0)...(z + 13.0), .ochre, bevel: 4.1, taper: 2.4),
                plate((tank - 6.0)...(tank + 6.0), -11...5, (z + 7)...(z + 11), .steel, bevel: 2.5),
                plate((x - 7.8)...(x + 7.8), 3...(y - 10), (z - 6)...(z + 5.0), .graphite, bevel: 3.3),
                plate((x - 11.5)...(x + 11.5), (y - 19)...(y - 5), (z + 4.0 + lift)...(z + 10.2 + lift),
                      jacket, bevel: 3.4, taper: 2.0),
                plate((x - 10.8)...(x + 10.8), (y - 16)...(y - 5), (z - 9)...(z - 4.3), .steel, bevel: 2.8)
            ] + nozzle(x: x, y: y, z: z, halfWidth: 10.6, halfHeight: 7.5, ventHalfWidth: 6.6, ventHalfHeight: 3.6,
                       rim: jacket, optic: lit ? .amberLens : .joint)
        }
        let collar: Finish = lit ? .chargedSlate : .slate
        let cover = 2.6 * charge
        return [
            cradle,
            plate((x - 5.6)...(x + 5.6), 7...(y - 5), (z - 5.0)...(z + 4.7), .steel, bevel: 2.3),
            // The dark cradle stays under the exposed cold cell as the two shoes slide apart.
            plate((x - 7.5)...(x + 7.5), (y - 34)...(y - 13), (z + 2.0)...(z + 7.2), .graphite, bevel: 3.1),
            plate((x - 5.0)...(x + 5.0), (y - 29)...(y - 17), (z + 5.5)...(z + 10.0),
                  lit ? .mintLens : .slate, bevel: 2.1, taper: 1.6),
            plate((x - 7.9)...(x + 7.9), (y - 33 - cover)...(y - 27 - cover), (z - 5.8)...(z + 10.5),
                  .slate, bevel: 2.3),
            plate((x - 7.0)...(x + 7.0), (y - 19 + cover)...(y - 13 + cover), (z - 6.0)...(z + 9.5),
                  collar, bevel: 2.4),
            plate((x - 6.4)...(x + 6.4), (y - 10)...(y - 4.5), (z - 5.9)...(z + 5.8), .graphite, bevel: 2.2)
        ] + nozzle(x: x, y: y, z: z, halfWidth: 5.1, halfHeight: 4.4, ventHalfWidth: 2.6, ventHalfHeight: 2.0,
                   rim: collar, optic: lit ? .mintLens : .joint)
    }

    private static func nozzle(x: Double, y: Double, z: Double, halfWidth: Double, halfHeight: Double,
                               ventHalfWidth: Double, ventHalfHeight: Double, rim: Finish, optic: Finish) -> [Block] {
        let sleeve = (y - 6.2)...y
        let across = (x - halfWidth)...(x + halfWidth)
        let ventZ = (z - ventHalfHeight)...(z + ventHalfHeight)
        return [
            plate(across, sleeve, (z + ventHalfHeight)...(z + halfHeight), rim, bevel: 1.45),
            plate(across, sleeve, (z - halfHeight)...(z - ventHalfHeight), .steel, bevel: 1.35),
            plate((x - halfWidth)...(x - ventHalfWidth), sleeve, ventZ, .graphite, bevel: 1.15),
            plate((x + ventHalfWidth)...(x + halfWidth), sleeve, ventZ, .graphite, bevel: 1.15),
            plate((x - ventHalfWidth)...(x + ventHalfWidth), (y - 4.5)...(y - 3.0), ventZ, optic, bevel: 0.85)
        ]
    }

    private static func breaker(_ pose: Pose) -> [Block] {
        let clearance = pose.opening * 9
        var pieces = feet(wide: true, step: pose.step * 0.65, stance: 0)
        pieces += [
            plate(-24...24, -14...14, 21...31, .graphite, bevel: 5, taper: 3),
            plate(-15...15, -10...11, 30...37, .joint),
            plate(-31...31, -19...19, 34...66, .graphite, bevel: 6.5, taper: 4.8),
            plate(-14...14, 14...21, 41...58, .steel, bevel: 4.2, taper: 2.2),
            plate(-10...10, 19...22, 43...55, .joint, bevel: 3.1),
            plate(-7.5...7.5, 21...23, 46...53, pose.opening > 0 ? .exposed : .joint, bevel: 2.1),
            plate((-30 - clearance)...(-3 - clearance), 10...24, 37...64, .ember, bevel: 5.5, taper: 3.6),
            plate((3 + clearance)...(30 + clearance), 10...24, 37...64, .ember, bevel: 5.5, taper: 3.6),
            plate(-12...12, -8...10, 64...71, .joint, bevel: 3),
            plate(-17...17, -13...13, 69...86, .graphite, bevel: 5, taper: 2.8),
            plate(-15...15, 8...17, 71...81, .joint, bevel: 3),
            plate(-12.2...12.2, 15.5...17.8, 74...78.2, .amberLens, bevel: 1.4),
            plate(-17...17, 6...17.5, 80...86.5, .steel, bevel: 3.9, taper: 1.8)
        ]
        for side in [-1.0, 1] {
            let x = side * 33
            pieces += [
                plate((x - 6.6)...(x + 6.6), -10...10, 22...41, .steel, bevel: 4.5, taper: 1.5),
                plate((x - 6.5)...(x + 6.5), 6...11.5, 26...37, .joint, bevel: 2.9),
                plate((x - 3.5)...(x + 3.5), 11...13, 29...34, pose.detached ? .chargedEmber : .graphite, bevel: 1.5)
            ]
            if !pose.detached { pieces += breakerArm(side: side, across: side * 36, height: 31, powered: false) }
        }
        return pieces
    }

    // Mounted and free pieces share their frame. This origin is the attachment supplied by the battle.
    private static func breakerArm(side: Double, across x: Double, height z: Double, powered: Bool) -> [Block] {
        let center = x + side * 5
        return [
            plate((x - 5)...(x + 5), -6...6, (z - 6)...(z + 6), .joint, bevel: 2.8),
            plate((center - 10.5)...(center + 10.5), -12...8, (z - 3)...(z + 17), .ember, bevel: 5, taper: 2.9),
            plate((center - 5.5)...(center + 5.5), -13 ... -10, (z + 1)...(z + 11), .joint, bevel: 2.6),
            plate((center - 3.2)...(center + 3.2), -14 ... -12.5, (z + 4)...(z + 8),
                  powered ? .amberLens : .joint, bevel: 1),
            plate((center - 7)...(center + 7), -4...10, (z - 14)...(z + 2), .steel, bevel: 3, taper: 1.5),
            plate((center - 6)...(center + 6), 6...15, (z - 14)...(z - 6), .joint, bevel: 2.5),
            plate((center - 10.5)...(center + 10.5), 12...33, (z - 16)...(z - 1), powered ? .chargedEmber : .ember,
                  bevel: 4.7, taper: 2.7),
            plate((center - 8)...(center + 8), 29...36, (z - 14)...(z - 3), .steel, bevel: 3.2)
        ]
    }
}

@MainActor
private final class WorkshopBossMesh: SKNode {
    typealias Point = SIMD3<Double>

    enum Finish {
        case joint, graphite, steel, ochre, slate, ember, amberLens, mintLens, exposed
        case chargedOchre, chargedSlate, chargedEmber

        // The hull stays matte. The final color is reserved for the lit fold in the metal or an aperture.
        var tones: (shadow: UInt32, light: UInt32, ridge: UInt32) {
            switch self {
            case .joint: (0x141C26, 0x485867, 0x788F9E)
            case .graphite: (0x1B2531, 0x586C7F, 0xA9C6DA)
            case .steel: (0x2A3948, 0x8296A6, 0xC2DAEB)
            case .ochre: (0x50342A, 0xB88960, 0xE9BA8A)
            case .slate: (0x203549, 0x749CB5, 0xADDBF1)
            case .ember: (0x4C292A, 0xAC6756, 0xE7A47D)
            case .chargedOchre: (0x50342A, 0xC39866, 0xFFD8A1)
            case .chargedSlate: (0x203549, 0x85AABE, 0xC7F4FF)
            case .chargedEmber: (0x4C292A, 0xC1755A, 0xFFC391)
            case .amberLens: (0xB76F3F, 0xFFDEAA, 0xFFF3CF)
            case .mintLens: (0x498B8B, 0xAFFAF1, 0xE0FFFB)
            case .exposed: (0x487F91, 0xC6F2FF, 0xF2FFFF)
            }
        }

        var isSignal: Bool {
            switch self {
            case .amberLens, .mintLens, .exposed: true
            default: false
            }
        }

        var isCharged: Bool {
            switch self {
            case .chargedOchre, .chargedSlate, .chargedEmber: true
            default: false
            }
        }
    }

    struct Block {
        let lower: [Point]
        let upper: [Point]
        let shoulder: [Point]?
        let finish: Finish

        init(across: ClosedRange<Double>, forward: ClosedRange<Double>, height: ClosedRange<Double>,
             bevel: Double, finish: Finish, taper: Double = 0) {
            let x0 = across.lowerBound, x1 = across.upperBound
            let y0 = forward.lowerBound, y1 = forward.upperBound
            let inset = min(bevel, (x1 - x0) / 3, (y1 - y0) / 3)
            let footprint = [(x0 + inset, y0), (x1 - inset, y0), (x1, y0 + inset), (x1, y1 - inset),
                             (x1 - inset, y1), (x0 + inset, y1), (x0, y1 - inset), (x0, y0 + inset)]
            let chamfer = min(bevel, (x1 - x0) * 0.17, (y1 - y0) * 0.18, (height.upperBound - height.lowerBound) * 0.26)
            self.init(footprint: footprint, height: height, chamfer: chamfer, taper: taper, finish: finish)
        }

        private init(footprint: [(Double, Double)], height: ClosedRange<Double>, chamfer: Double,
                     taper: Double = 0, finish: Finish) {
            self.finish = finish
            lower = footprint.map { Point($0.0, $0.1, height.lowerBound) }
            let hasChamfer = chamfer >= 1.15 && finish != .joint && !finish.isSignal
            if hasChamfer || taper > 0 {
                let minX = footprint.map { $0.0 }.min()!, maxX = footprint.map { $0.0 }.max()!
                let minY = footprint.map { $0.1 }.min()!, maxY = footprint.map { $0.1 }.max()!
                let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
                func ring(inset: Double, at z: Double) -> [Point] {
                    let xFactor = max(0.35, 1 - 2 * inset / (maxX - minX))
                    let yFactor = max(0.35, 1 - 2 * inset / (maxY - minY))
                    return footprint.map {
                        Point(centerX + ($0.0 - centerX) * xFactor,
                              centerY + ($0.1 - centerY) * yFactor, z)
                    }
                }
                shoulder = hasChamfer ? ring(inset: taper, at: height.upperBound - chamfer) : nil
                upper = ring(inset: taper + (hasChamfer ? chamfer : 0), at: height.upperBound)
            } else {
                shoulder = nil
                upper = footprint.map { Point($0.0, $0.1, height.upperBound) }
            }
        }

    }

    private enum Side { case cap, slope, wall }

    private struct Vertex {
        let model: Point
        let point: CGPoint
        let depth: Double
    }

    private final class Surface: SKShapeNode {
        private var ridge: SKShapeNode?

        override init() {
            super.init()
            lineJoin = .round
        }

        required init?(coder: NSCoder) { nil }

        func lightRidge(from start: CGPoint, to end: CGPoint, stroke: CGFloat, color: UIColor) {
            let line: SKShapeNode
            if let ridge {
                line = ridge
            } else {
                line = SKShapeNode()
                line.name = "workshop-lit-ridge"
                line.lineCap = .round
                line.zPosition = 0.0000006
                addChild(line)
                ridge = line
            }
            let path = CGMutablePath()
            path.move(to: start)
            path.addLine(to: end)
            line.path = path
            line.lineWidth = stroke
            line.strokeColor = color
            line.isHidden = false
        }

        func dimRidge() { ridge?.isHidden = true }

        var wreckOutline: SKShapeNode? {
            guard let ridge, !ridge.isHidden else { return nil }
            return ridge
        }
    }

    private let groundScale: Double
    private var surfaces = [Surface]()
    private var partFaces = [Range<Int>]()

    init(groundScale: CGFloat) {
        self.groundScale = Double(groundScale)
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func wreckPieces(origin: CGPoint, depth: CGFloat, alpha: CGFloat, limit: Int) -> [BossWreckPiece] {
        guard !isHidden, !partFaces.isEmpty, limit > 0 else { return [] }
        let groupSize = (partFaces.count + limit - 1) / limit
        let fills: [SKShapeNode] = surfaces
        let edges = surfaces.map(\.wreckOutline)
        let center = CGPoint(x: origin.x + position.x, y: origin.y + position.y)
        return stride(from: 0, to: partFaces.count, by: groupSize).compactMap { start in
            let end = min(start + groupSize, partFaces.count) - 1
            let indices = Array(partFaces[start].lowerBound..<partFaces[end].upperBound)
            return BossWreckPiece.capturing(fills: fills, strokes: edges, indices: indices,
                                           origin: center, depth: depth + zPosition, alpha: alpha * self.alpha)
        }
    }

    func draw(_ blocks: [Block], heading: Double, stroke: CGFloat) {
        let sine = sin(heading), cosine = cos(heading)
        // The key light is in the projection basis used by robot3d.js. Turn it into assembly space once.
        let key = Point(-0.42 * sine + 0.55 * cosine, -0.42 * cosine - 0.55 * sine, 0.72)
        var count = 0
        func project(_ point: Point) -> Vertex {
            let x = point.x * sine + point.y * cosine
            let y = point.y * sine - point.x * cosine
            return Vertex(model: point, point: CGPoint(x: x, y: y * groundScale + point.z * 0.9),
                          depth: -y * 0.68 + point.z * 0.74)
        }
        func face(_ vertices: [Vertex], finish: Finish, side: Side) {
            let points = vertices.map(\.point)
            var area: CGFloat = 0
            var previous = points[points.count - 1]
            for point in points {
                area += previous.x * point.y - point.x * previous.y
                previous = point
            }
            guard area > 0.05 else { return }
            let first = vertices[1].model - vertices[0].model
            let second = vertices[2].model - vertices[0].model
            let normal = Point(first.y * second.z - first.z * second.y,
                               first.z * second.x - first.x * second.z,
                               first.x * second.y - first.y * second.x)
            let magnitude = hypot(hypot(normal.x, normal.y), normal.z)
            guard magnitude > 0 else { return }
            let facing = max(0, min(1, (normal.x * key.x + normal.y * key.y + normal.z * key.z) / magnitude))
            let tones = finish.tones
            if count == surfaces.count {
                let node = Surface()
                surfaces.append(node)
                addChild(node)
            }
            let surface = surfaces[count]
            let outline = CGMutablePath()
            outline.addLines(between: points)
            outline.closeSubpath()
            surface.path = outline
            let illumination = finish.isSignal ? 0.70 + facing * 0.30 : 0.15 + facing * 0.85
            let matte = Self.mix(tones.shadow, with: tones.light, amount: illumination)
            if side == .slope {
                let reflectedLight = max(0, (facing - 0.43) / 0.57)
                surface.fillColor = .iskra(Self.mix(matte, with: tones.ridge,
                                                   amount: reflectedLight * (finish.isCharged ? 0.43 : 0.30)))
            } else {
                surface.fillColor = .iskra(matte)
            }
            if finish.isSignal {
                surface.name = "workshop-optic"
                surface.lineWidth = stroke * 0.70
                surface.strokeColor = UIColor.iskra(tones.ridge).withAlphaComponent(0.86)
            } else if side == .slope {
                surface.name = "workshop-top-bevel"
                surface.lineWidth = 0
                surface.strokeColor = .clear
            } else {
                surface.name = nil
                surface.lineWidth = stroke * (side == .cap ? 0.56 : 0.73)
                let edgeAlpha: CGFloat = finish == .joint ? 0.29 : (side == .cap ? 0.42 : 0.48)
                surface.strokeColor = UIColor.iskra(tones.ridge).withAlphaComponent(edgeAlpha)
            }
            surface.zPosition = vertices.reduce(0) { $0 + $1.depth } / Double(vertices.count) * 0.000002
            surface.isHidden = false
            surface.dimRidge()
            if side == .slope && facing > (finish.isCharged ? 0.48 : 0.55) {
                // Follow the shoulder in front of the cap. A recessed glint stays within the sloping face.
                let left = Self.between(points[3], points[0], amount: 0.32)
                let right = Self.between(points[2], points[1], amount: 0.32)
                if hypot(right.x - left.x, right.y - left.y) > 5 * stroke {
                    let color = UIColor.iskra(tones.ridge)
                        .withAlphaComponent(min(1, 0.49 + facing * 0.43 + (finish.isCharged ? 0.17 : 0)))
                    surface.lightRidge(from: Self.between(left, right, amount: 0.08),
                                       to: Self.between(right, left, amount: 0.08),
                                       stroke: stroke * (finish.isCharged ? 1.44 : 1.14), color: color)
                }
            }
            count += 1
        }
        partFaces.removeAll(keepingCapacity: true)
        for block in blocks {
            let start = count
            let lower = block.lower.map(project)
            let upper = block.upper.map(project)
            let shoulder = block.shoulder?.map(project)
            let walls = shoulder ?? upper
            face(upper, finish: block.finish, side: .cap)
            for edge in upper.indices {
                let next = (edge + 1) % upper.count
                face([lower[edge], lower[next], walls[next], walls[edge]], finish: block.finish, side: .wall)
                if let shoulder {
                    face([shoulder[edge], shoulder[next], upper[next], upper[edge]], finish: block.finish, side: .slope)
                }
            }
            if count > start { partFaces.append(start..<count) }
        }
        for surface in surfaces.dropFirst(count) { surface.isHidden = true }
    }

    private static func mix(_ start: UInt32, with end: UInt32, amount: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let lower = Double((start >> shift) & 255), upper = Double((end >> shift) & 255)
            return UInt32((lower + (upper - lower) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    private static func between(_ start: CGPoint, _ end: CGPoint, amount: CGFloat) -> CGPoint {
        CGPoint(x: start.x + (end.x - start.x) * amount, y: start.y + (end.y - start.y) * amount)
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
    private let groundScale: CGFloat
    private let fractures: Bool
    private let floor = SKShapeNode()
    private let cracks = SKShapeNode()
    private let keyline = SKShapeNode()
    private let edge = SKShapeNode()
    private var lastCenters = [Vector2]()
    private var lastRadius = 0.0

    init(groundScale: CGFloat, tint: UIColor, fractures: Bool) {
        self.groundScale = groundScale
        self.fractures = fractures
        super.init()
        floor.lineWidth = 0
        floor.fillColor = tint.withAlphaComponent(0.12)
        cracks.strokeColor = tint.withAlphaComponent(0.49)
        cracks.lineJoin = .round
        cracks.zPosition = 1
        keyline.strokeColor = .iskra(0x141321)
        keyline.zPosition = BattleThreatLayer.boundary
        edge.strokeColor = tint
        edge.zPosition = BattleThreatLayer.boundary + BattleThreatLayer.detail
        for layer in [floor, keyline, edge] { addChild(layer) }
        if fractures { addChild(cracks) }
    }

    required init?(coder: NSCoder) { return nil }

    func apply(centers: [Vector2], radius: Double, cameraScale: CGFloat) {
        keyline.lineWidth = 3.7 * cameraScale
        edge.lineWidth = 1.5 * cameraScale
        if fractures { cracks.lineWidth = 1.15 * cameraScale }
        guard lastCenters != centers || lastRadius != radius else { return }
        lastCenters = centers
        lastRadius = radius

        let fill = CGMutablePath(), outline = CGMutablePath()
        let fracturePath = CGMutablePath()
        let reach = CGFloat(radius), depth = reach * groundScale, fullTurn = 2 * Double.pi
        for (index, center) in centers.enumerated() {
            let origin = CGPoint(x: center.x, y: CGFloat(center.y) * groundScale)
            fill.addEllipse(in: CGRect(x: origin.x - reach, y: origin.y - depth, width: 2 * reach, height: 2 * depth))
            if fractures, index > 0 {
                let last = centers[index - 1]
                let dx = center.x - last.x, dy = center.y - last.y
                let distance = hypot(dx, dy)
                if distance > 1e-6, distance < 2 * radius {
                    let bend = min(radius * 0.16, distance * 0.22) * (index.isMultiple(of: 2) ? -1 : 1)
                    fracturePath.move(to: CGPoint(x: last.x, y: CGFloat(last.y) * groundScale))
                    fracturePath.addLine(to: CGPoint(x: last.x + dx / 2 - dy / distance * bend,
                                                     y: CGFloat(last.y + dy / 2 + dx / distance * bend) * groundScale))
                    fracturePath.addLine(to: origin)
                }
            }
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
        if fractures { cracks.path = fracturePath }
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
        let casing = SKShapeNode()
        let facets = SKShapeNode()
        let core = SKShapeNode()

        var all: [SKShapeNode] { [casing, facets, core] }
    }

    private let groundScale: CGFloat
    private let coldHammer: Bool
    private let hammerCharge: Bool
    private let footprint = SKShapeNode()
    private let countdown = SKShapeNode()
    private let keyline = SKShapeNode()
    private let edge = SKShapeNode()
    private let interiorMarks = SKShapeNode()
    private var twinWeaponLayers: TwinWeaponLayers?
    private var twinFlame: FlameStreamArt?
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
        let predictiveSight: Bool = if state.kind == .hiveReaperSight, case .circle = state.shape { true } else { false }
        let hammerFracture = state.kind == .hammerFissure && state.isActive
        let twinWeapon = state.kind == .twinFlame || state.kind == .twinCryo
        let workshopThreat = twinWeapon || state.kind == .breakerStrike
        // Dash lengths need only update at perceptibly different scales during the reveal.
        let rebuildOutline = state.shape != lastState?.shape || state.isActive != lastState?.isActive || state.kind != lastState?.kind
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
                    if state.kind == .needle { addNeedleArrow(shape, start: start, end: end, scale: strokeScale) }
                } else {
                    if state.drawsRoundLaneCaps {
                        addSweptLane(shape, start: start, end: end, width: width)
                    } else {
                        addLane(shape, start: start, end: end, nearWidth: width, farWidth: width)
                    }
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
            let border: CGPath = if predictiveSight, case let .circle(center, radius) = state.shape {
                reaperSightReticle(around: center, radius: radius, locked: state.isActive)
            } else {
                shelter ?? (solid ? shape : shape.copy(dashingWithPhase: 0, lengths: [6 * strokeScale, 4 * strokeScale]))
            }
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
        let width: CGFloat = webGlobLanding ? 1.5 : safe ? 1.7 : state.isActive ? 2 : predictiveSight ? 1.6 : 1.65
        // Separate blue ice danger from the cyan blueprint without adding light.
        let coldStrike = !safe && !webGlobLanding && coldHammer
            && (state.kind == .hammerFissure || (hammerCharge && state.kind == .attack))
        keyline.lineWidth = (width + (coldStrike ? 2.4 : 1.5)) * cameraScale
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
        let twinNotches = reduceMotion && twinWeapon
            ? twinNotchPlacement(for: state, pixel: strokeScale) : nil
        if reduceMotion, !state.isActive, state.progress < 1,
           let anchor = twinNotches?.point ?? notchAnchor(for: state, pixel: strokeScale) {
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
            countdown.zRotation = twinNotches?.heading ?? 0
            countdown.xScale = strokeScale
            countdown.yScale = strokeScale * groundScale
            countdown.zPosition = BattleThreatLayer.boundary - BattleThreatLayer.detail
            countdown.isHidden = false
            countdown.fillColor = twinNotches != nil
                ? (state.kind == .twinFlame ? .iskra(0xFFF0DB) : .iskra(0xDDF8FF))
                : tint
        } else if !reduceMotion, !state.isActive, urgency > 0, state.kind == .attack,
           case let .circle(center, radius) = state.shape {
            if countdownShape != .disk(radius) {
                countdown.path = CGPath(ellipseIn: circle(.zero, radius), transform: nil)
                countdownShape = .disk(radius)
            }
            countdown.position = project(center)
            countdown.zRotation = 0
            countdown.setScale(urgency)
            countdown.zPosition = 0.5
            countdown.isHidden = false
            countdown.fillColor = tint.withAlphaComponent(0.12)
        } else {
            countdown.isHidden = true
        }
        if state.kind == .repair {
            footprint.fillColor = .clear
            keyline.alpha = 0
            edge.strokeColor = tint.withAlphaComponent(1 - urgency * 0.85)
            return
        }
        if state.kind == .variantAcid {
            let remaining = CGFloat(max(0, min(1, state.progress)))
            // The pool still damages during the fill fade. Keep the exact contact edge legible
            // until the authoritative active mark is removed rather than fading it before a pulse.
            let edgeOpacity = state.isActive ? max(0.55, 0.7 * remaining) : 0.7 * remaining
            let keyOpacity = state.isActive ? max(0.65, remaining) : remaining
            footprint.fillColor = tint.withAlphaComponent(0.20 * remaining)
            edge.strokeColor = tint.withAlphaComponent(edgeOpacity)
            keyline.alpha = keyOpacity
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
            // Both tracking and the committed first beat are aiming only.
            // Give the actual cut its usual filled danger grammar later.
            footprint.fillColor = .clear
            edge.strokeColor = state.isActive ? .iskra(0xE2EFF4) : tint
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

    private func reaperSightReticle(around center: Vector2, radius: Double, locked: Bool) -> CGPath {
        let path = CGMutablePath()
        guard radius.isFinite, radius > 0 else { return path }
        let anchor = project(center)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: anchor.x + CGFloat(radius) * x, y: anchor.y + CGFloat(radius) * y * groundScale)
        }
        for x: CGFloat in [-1, 1] {
            for y: CGFloat in [-1, 1] {
                path.addLines(between: [point(x * 0.78, y * 0.24), point(x * 0.78, y * 0.49), point(x * 0.52, y * 0.49)])
            }
        }
        if locked {
            path.addLines(between: [point(-0.15, 0), point(0, 0.19), point(0.15, 0), point(0, -0.19)])
            path.closeSubpath()
        }
        return path
    }

    private func twinNotchPlacement(for state: TelegraphState, pixel: CGFloat) -> (point: CGPoint, heading: CGFloat)? {
        guard !state.isActive, state.progress.isFinite, state.progress < 1, pixel.isFinite, pixel > 0 else { return nil }
        let start: Vector2
        let end: Vector2
        let near: Double
        let far: Double
        switch (state.kind, state.shape) {
        case let (.twinFlame, .fan(origin, finish, nearWidth, farWidth)):
            (start, end, near, far) = (origin, finish, nearWidth, farWidth)
        case let (.twinCryo, .lane(origin, finish, width)):
            (start, end, near, far) = (origin, finish, width, width)
        default: return nil
        }
        let origin = project(start), finish = project(end)
        let dx = finish.x - origin.x, dy = finish.y - origin.y
        let length = hypot(dx, dy)
        guard length.isFinite, length >= 88 * pixel, near.isFinite, far.isFinite else { return nil }
        let center: CGFloat = 0.56
        let reach = Double(12 * pixel / length)
        let narrowerEnd = far >= near ? Double(center) - reach : Double(center) + reach
        let clearance = CGFloat(near + (far - near) * narrowerEnd) * groundScale
        // After the stationary lead arrow, align the hashes to the projected
        // corridor. Keep even the outer one in the narrow ice lane.
        guard clearance >= 15 * pixel else { return nil }
        return (CGPoint(x: origin.x + dx * center, y: origin.y + dy * center), atan2(dy, dx))
    }

    private func placeBorders(for kind: BattleTelegraphKind, shelter: Bool) {
        let boundary: CGFloat
        if shelter {
            boundary = BattleThreatLayer.shelter
        } else {
            switch kind {
            case .hiveFire:
                // These short guides show a projectile leaving its socket, not a charged floor lane.
                boundary = BattleThreatLayer.secondary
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

    private func addSweptLane(_ shape: CGMutablePath, start: Vector2, end: Vector2, width: Double) {
        // Build the round-ended collision envelope in world space, then project it onto the floor.
        let origin = CGPoint(x: start.x, y: start.y)
        let destination = CGPoint(x: end.x, y: end.y)
        let segment = CGMutablePath()
        segment.move(to: origin)
        segment.addLine(to: destination)
        let sweep = segment.copy(strokingWithWidth: CGFloat(width), lineCap: .round, lineJoin: .round, miterLimit: 1)
        shape.addPath(sweep, transform: CGAffineTransform(scaleX: 1, y: groundScale))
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
                flame.zPosition = BattleThreatLayer.twinStream
                addChild(flame)
                twinFlame = flame
            }
            flame.isHidden = false
            let release = 0.72
            flame.render(from: CGPoint(x: start.x, y: start.y * Double(groundScale) + lift),
                         to: project(end), radius: beamWidth * 0.5, age: progress * release,
                         emissionDuration: release, sizeScale: 1.4, seed: state.id,
                         reduceMotion: reduceMotion, groundScale: groundScale, heading: atan2(dy, dx))
            return
        }
        let layers = twinWeaponLayers ?? TwinWeaponLayers()
        let names = ["casing", "facets", "core"]
        for (index, layer) in layers.all.enumerated() {
            if twinWeaponLayers == nil {
                layer.zPosition = BattleThreatLayer.twinStream + CGFloat(index) * BattleThreatLayer.detail
                layer.lineWidth = 0
                addChild(layer)
            }
            layer.name = "workshop-\(state.kind.rawValue)-\(names[index])"
            layer.isHidden = false
        }
        twinWeaponLayers = layers
        func point(_ travel: Double, _ sideways: Double, _ height: Double) -> CGPoint {
            CGPoint(x: start.x + dx * travel - dy / length * sideways,
                    y: (start.y + dy * travel + dx / length * sideways) * Double(groundScale) + height)
        }
        let pixel = Double(max(0.7, min(1.35, cameraScale)))
        let half = min(beamWidth * 0.28, 4.3 * pixel)
        func edge(_ travel: Double, _ sideways: Double, drop: Double = 0) -> CGPoint {
            point(travel, sideways * half, lift * (1 - travel) + 1.8 * travel - drop * pixel)
        }
        let casing = CGMutablePath()
        addWeaponFacet(casing, [edge(0, -1), edge(0.98, -0.62), edge(1, 0), edge(0.98, 0.62), edge(0, 1)])
        let facets = CGMutablePath()
        let visibleSide = dx > 0 ? -1.0 : 1.0
        addWeaponFacet(facets, [edge(0, visibleSide), edge(0.98, visibleSide * 0.62), edge(1, 0),
                                edge(0.98, visibleSide * 0.62, drop: 2), edge(0, visibleSide, drop: 2)])
        if length > 35 * pixel {
            let travel = reduceMotion ? 0.77 : 0.70 + 0.10 * progress
            for side in [-1.0, 1.0] {
                addWeaponFacet(facets, [edge(travel - 0.05, side * 0.66), edge(travel, side * 1.82),
                                        edge(travel + 0.027, side), edge(travel + 0.04, side * 0.60)])
            }
        }
        let core = CGMutablePath()
        addWeaponFacet(core, [edge(0, 0), edge(0, -0.28), edge(0.91, -0.25), edge(1, 0),
                              edge(0.91, 0.23), edge(0, 0.28)])
        layers.casing.path = casing
        layers.facets.path = facets
        layers.core.path = core
        layers.casing.fillColor = UIColor.iskra(0x8DE4FF).withAlphaComponent(0.86)
        layers.facets.fillColor = UIColor.iskra(0x4689AA).withAlphaComponent(0.85)
        layers.core.fillColor = UIColor.iskra(0xE6FAFF).withAlphaComponent(0.96)
    }

    private func addWeaponFacet(_ path: CGMutablePath, _ corners: [CGPoint]) {
        path.addLines(between: corners)
        path.closeSubpath()
    }

    private func addNeedleArrow(_ shape: CGMutablePath, start: Vector2, end: Vector2, scale: CGFloat) {
        let origin = project(start), tip = project(end)
        let dx = tip.x - origin.x, dy = tip.y - origin.y
        let length = hypot(dx, dy)
        guard length > 14 * scale else { return }
        func chevron(at fraction: CGFloat, back: CGFloat, halfWidth: CGFloat) {
            let point = CGPoint(x: tip.x - (1 - fraction) * dx, y: tip.y - (1 - fraction) * dy)
            let setback = back * scale / length
            let wing = halfWidth * scale / length
            shape.addLines(between: [
                CGPoint(x: point.x - setback * dx - wing * dy, y: point.y - setback * dy + wing * dx),
                point,
                CGPoint(x: point.x - setback * dx + wing * dy, y: point.y - setback * dy - wing * dx)
            ])
        }
        // The end may be clipped or lost over another effect. Repeat the
        // direction once inside the line, without widening the cue as a whole.
        // Shrink into the existing stroke on short lanes, independent of age.
        let t = min(1, max(0, (length / scale - 28) / 12))
        let amount = t * t * (3 - 2 * t)
        if amount > 0 { chevron(at: 0.53, back: 5.3 * amount, halfWidth: 3.45 * amount) }
        chevron(at: 1, back: 6, halfWidth: 4)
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

    func cover(_ visible: CGSize, texture: SKTexture) {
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
    typealias GridPalette = (ground: UInt32, minor: UInt32, major: UInt32, cross: UInt32)

    static func gridPalette(for map: MapID, arena: SupplementalSectorPalette?, operation: Bool) -> GridPalette {
        if let arena,
           let ground = UInt32(arena.groundHex.dropFirst(), radix: 16),
           let minor = UInt32(arena.gridHex.dropFirst(), radix: 16),
           let major = UInt32(arena.gridMajorHex.dropFirst(), radix: 16),
           let cross = UInt32(arena.crossHex.dropFirst(), radix: 16) {
            return (ground, minor, major, cross)
        }
        if operation {
            if map == .rust { return (0x060C18, 0x0D203B, 0x173A63, 0x2F6AA8) }
            if map == .orbit { return (0x05060C, 0x161A2C, 0x262E4C, 0x8A96FF) }
        }
        switch map {
        case .rust: return (0x23170F, 0x3A291D, 0x65442A, 0xA66B3C)
        case .cryo: return (0x0B2630, 0x20414A, 0x35616B, 0x64A6B0)
        case .neon: return (0x1B102D, 0x342248, 0x5C3871, 0x9E63B8)
        case .orbit: return (0x111929, 0x293249, 0x414F69, 0x7D8FBA)
        case .hive: return (0x290D14, 0x4B2330, 0x733241, 0xAC5761)
        case .spillway: return (0x071317, 0x112C31, 0x1E444A, 0x5BABB1)
        }
    }

    static func makeGridTexture(palette: GridPalette) -> SKTexture {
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
            lattice(spacing: 32, tint: palette.minor, width: 1)
            lattice(spacing: 160, tint: palette.major, width: 1.3)
            ctx.setStrokeColor(UIColor.iskra(palette.cross).cgColor)
            ctx.setLineWidth(1.4)
            for y in [CGFloat.zero, 160, dimension] {
                for x in [CGFloat.zero, 160, dimension] {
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

    static func makeFarFloorTexture(ground: UInt32) -> SKTexture {
        let steps = 128
        let options = UIGraphicsImageRendererFormat()
        options.scale = 1
        options.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: steps), format: options).image { renderer in
            let ctx = renderer.cgContext
            let color = UIColor.iskra(ground)
            for row in 0..<steps {
                let alpha = 0.62 * (1 - CGFloat(row) / CGFloat(steps - 1))
                ctx.setFillColor(color.withAlphaComponent(alpha).cgColor)
                ctx.fill(CGRect(x: 0, y: row, width: 2, height: 1))
            }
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

    static func makeShot(orbital: Bool, hostile: Bool, overdrive: Bool) -> SKTexture {
        let edge: UIColor = overdrive ? .iskraGold : orbital ? .iskra(0x7DFFB0) : hostile ? .iskraImpact : .iskraCyan
        return paintTexture(40) { ctx in
            if orbital {
                paint(ctx, points: [CGPoint(x: 3, y: 22), CGPoint(x: 11, y: 12), CGPoint(x: 27, y: 10), CGPoint(x: 37, y: 19), CGPoint(x: 32, y: 29), CGPoint(x: 12, y: 28)], fill: .iskra(overdrive ? 0x68401E : 0x194331), stroke: edge, thickness: 2)
                ctx.setFillColor(UIColor.iskra(overdrive ? 0xFFF0AE : 0xCDFFDF).cgColor)
                ctx.fill(CGRect(x: 19, y: 17, width: 10, height: 5))
            } else if hostile {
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
                break // Trigon projects its authored panels through all three flight tips.
            case .rocket:
                plate([(11, 11), (17, 11), (20, 15), (30, 14), (39, 20), (30, 26), (20, 25), (17, 29), (11, 29)],
                      dark, edge: .iskra(0x10151F), width: 3)
                plate([(12, 12), (17, 12), (20, 16), (15, 17), (12, 16)], accent)
                plate([(12, 24), (15, 23), (20, 24), (17, 28), (12, 28)], accent)
                plate([(19, 16), (30, 15), (37, 20), (19, 20)], white)
                plate([(19, 20), (37, 20), (30, 25), (19, 24)], accent)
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

    static func makePickup(_ kind: PickupKind) -> SKTexture {
        paintTexture(32) { ctx in
            switch kind {
            case .experience:
                paint(ctx, points: [CGPoint(x: 16, y: 2), CGPoint(x: 28, y: 12), CGPoint(x: 16, y: 29), CGPoint(x: 5, y: 12)], fill: .iskra(0x166C94), stroke: .iskra(0x90ECFF), thickness: 2)
                paint(ctx, points: [CGPoint(x: 16, y: 7), CGPoint(x: 19, y: 15), CGPoint(x: 16, y: 22), CGPoint(x: 12, y: 15)], fill: .iskra(0xD5FBFF))
            case .scrap:
                paint(ctx, points: [CGPoint(x: 6, y: 16), CGPoint(x: 16, y: 5), CGPoint(x: 25, y: 6), CGPoint(x: 27, y: 18), CGPoint(x: 18, y: 26), CGPoint(x: 7, y: 24)], fill: .iskra(0x473323), stroke: .iskraGold, thickness: 2.4)
                paint(ctx, points: [CGPoint(x: 9, y: 16), CGPoint(x: 21, y: 8), CGPoint(x: 19, y: 15), CGPoint(x: 12, y: 22)], fill: .iskraGold)
            case .repair:
                paint(ctx, points: [CGPoint(x: 5, y: 6), CGPoint(x: 26, y: 6), CGPoint(x: 28, y: 25), CGPoint(x: 4, y: 26)], fill: .iskra(0x0E423A), stroke: .iskra(0x86F8BA), thickness: 2.4)
                ctx.setFillColor(UIColor.iskra(0xA1FFCD).cgColor)
                ctx.fill(CGRect(x: 14, y: 10, width: 4, height: 12))
                ctx.fill(CGRect(x: 10, y: 14, width: 12, height: 4))
            case .supply:
                paint(ctx, points: [CGPoint(x: 3, y: 13), CGPoint(x: 8, y: 6), CGPoint(x: 24, y: 6), CGPoint(x: 29, y: 13), CGPoint(x: 28, y: 25), CGPoint(x: 4, y: 25)], fill: .iskra(0x132F67), stroke: .iskra(0x75C9FF), thickness: 2.4)
                paint(ctx, points: [CGPoint(x: 3, y: 13), CGPoint(x: 29, y: 13), CGPoint(x: 26, y: 18), CGPoint(x: 6, y: 18)], fill: .iskra(0x326BB8))
                paint(ctx, points: [CGPoint(x: 12, y: 10), CGPoint(x: 20, y: 10), CGPoint(x: 20, y: 19), CGPoint(x: 12, y: 19)], fill: .iskra(0xBCEBFF))
                ctx.setFillColor(UIColor.iskra(0x75C9FF).cgColor)
                ctx.fill(CGRect(x: 7, y: 21, width: 2, height: 3))
                ctx.fill(CGRect(x: 23, y: 21, width: 2, height: 3))
            case .trophy:
                paint(ctx, points: [CGPoint(x: 3, y: 12), CGPoint(x: 8, y: 6), CGPoint(x: 24, y: 6), CGPoint(x: 29, y: 12), CGPoint(x: 26, y: 25), CGPoint(x: 6, y: 25)], fill: .iskra(0x604522), stroke: .iskraGold, thickness: 2.4)
                paint(ctx, points: [CGPoint(x: 16, y: 8), CGPoint(x: 21, y: 15), CGPoint(x: 16, y: 22), CGPoint(x: 11, y: 15)], fill: .iskra(0xFFF0AE), stroke: .iskraGold)
            case .attractor, .emp, .freeze:
                let accent: UIColor = kind == .attractor ? .iskra(0xB7A7FF) : kind == .emp ? .iskra(0xFFDD83) : .iskra(0x9FEFFF)
                paint(ctx, points: [CGPoint(x: 9, y: 3), CGPoint(x: 23, y: 3), CGPoint(x: 29, y: 11),
                                    CGPoint(x: 29, y: 21), CGPoint(x: 23, y: 29), CGPoint(x: 9, y: 29),
                                    CGPoint(x: 3, y: 21), CGPoint(x: 3, y: 11)], fill: .iskra(0x191D35), stroke: accent, thickness: 2.4)
                let symbols: [[CGPoint]]
                if kind == .attractor {
                    symbols = [[CGPoint(x: 9, y: 10), CGPoint(x: 9, y: 17), CGPoint(x: 13, y: 21), CGPoint(x: 19, y: 21), CGPoint(x: 23, y: 17), CGPoint(x: 23, y: 10)]]
                } else if kind == .emp {
                    symbols = [[CGPoint(x: 19, y: 7), CGPoint(x: 10, y: 17), CGPoint(x: 20, y: 17), CGPoint(x: 13, y: 25)]]
                } else {
                    symbols = [[CGPoint(x: 16, y: 7), CGPoint(x: 16, y: 25)],
                               [CGPoint(x: 8, y: 11), CGPoint(x: 24, y: 21)], [CGPoint(x: 24, y: 11), CGPoint(x: 8, y: 21)]]
                }
                ctx.setStrokeColor(accent.cgColor)
                ctx.setLineWidth(2.2)
                for points in symbols {
                    ctx.beginPath()
                    ctx.addLines(between: points)
                    ctx.strokePath()
                }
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
            facets.append(.init(vertices: to, color: steel ? 0x8C9CA7 : 0xFFC789, lit: !steel))
        }
        addPrism(radius: 5.8, bottom: -6, top: -2, steel: true)
        addPrism(radius: 4.6, bottom: -2, top: 6, steel: false)
        addPrism(radius: 5.2, bottom: 6, top: 8, steel: true)
        addPrism(radius: 2.6, bottom: 8, top: 10, steel: false)
        return facets
    }()

    private lazy var layers: [SKShapeNode] = {
        Self.facets.map { facet in
            let node = SKShapeNode()
            node.fillColor = UIColor.iskra(facet.color)
            node.strokeColor = Self.outline.withAlphaComponent(0.66)
            node.lineWidth = 0.7
            node.lineJoin = .round
            addChild(node)
            return node
        }
    }()
    private var angle = -Double.infinity

    func render(heading: Double, scale: CGFloat, glow: CGFloat = 0) {
        if xScale != scale { setScale(scale) }
        let snapped = (heading * 36 / .pi).rounded() * .pi / 36
        if snapped != angle {
            angle = snapped
            let rotation = CGFloat(angle)
            let sine = sin(rotation), cosine = cos(rotation)
            var depth: [(index: Int, value: CGFloat)] = []
            for (index, facet) in Self.facets.enumerated() {
                let projected = facet.vertices.map { point -> (CGPoint, CGFloat) in
                    let x = point.x * cosine - point.y * sine
                    let y = point.x * sine + point.y * cosine
                    return (CGPoint(x: x, y: y * BattleScene.groundScale + point.z * 0.91), -y + point.z * 0.6)
                }
                let path = CGMutablePath()
                path.addLines(between: projected.map { $0.0 })
                path.closeSubpath()
                layers[index].path = path
                let sum = projected.reduce(CGFloat.zero) { $0 + $1.1 }
                depth.append((index, sum / CGFloat(projected.count)))
            }
            for (index, face) in depth.sorted(by: { $0.value < $1.value }).enumerated() {
                layers[face.index].zPosition = CGFloat(index) * 0.000001
            }
        }
        let color = Self.outline.withAlphaComponent(0.66 + 0.32 * min(1, max(0, glow)))
        for (index, facet) in Self.facets.enumerated() where facet.lit {
            layers[index].strokeColor = color
        }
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
