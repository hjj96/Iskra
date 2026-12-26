import Foundation
import IskraCore
#if canImport(UIKit) && !SWIFT_PACKAGE
import UIKit
#endif
#if canImport(os) && !SWIFT_PACKAGE
import os

@MainActor
enum BattleRenderTiming {
    static let signposter = OSSignposter(subsystem: "com.verbario.iskra", category: "Battle Rendering")
}
#endif

/// Only enabled with -IskraFrameReport. Presentation notifications may reach
/// the main actor out of order or after a pause. A ticket identifies the
/// scene and conditions of the actual submitted frame, never a later snapshot.
struct DisplayPacing {
    struct Ticket: Sendable {
        fileprivate let epoch, index: UInt64
        fileprivate let phase: SceneFramePacing.Phase
        fileprivate let enemies, shots: Int
    }

    private var epoch: UInt64 = 0
    private var issued: UInt64 = 0
    private var next: UInt64 = 1
    private var pending: [UInt64: (Ticket, TimeInterval)] = [:]
    private var meter = SceneFramePacing()

    mutating func submit(phase: SceneFramePacing.Phase, enemies: Int, shots: Int) -> Ticket {
        issued &+= 1
        return Ticket(epoch: epoch, index: issued, phase: phase, enemies: enemies, shots: shots)
    }

    mutating func presented(_ sample: Ticket, at time: TimeInterval) -> [SceneFramePacing.Report] {
        guard sample.epoch == epoch, sample.index >= next else { return [] }
        pending[sample.index] = (sample, time)
        // Normally there are at most three frames in flight. Do not retain
        // samples forever if a drawable is discarded without a callback.
        if sample.index - next >= 6 { next = pending.keys.min() ?? sample.index }
        var result: [SceneFramePacing.Report] = []
        while let (ticket, shown) = pending.removeValue(forKey: next) {
            next &+= 1
            // A discarded drawable has presentedTime == 0. The next delivered
            // frame must still include the full interval the player waited.
            guard shown.isFinite, shown > 0 else { continue }
            if let report = meter.record(at: shown, phase: ticket.phase,
                                         enemies: ticket.enemies, projectiles: ticket.shots) {
                result.append(report)
            }
        }
        return result
    }

    mutating func finish() -> SceneFramePacing.Report? {
        epoch &+= 1
        issued = 0
        next = 1
        pending.removeAll(keepingCapacity: true)
        return meter.finish()
    }
}

/// Fixed-step gameplay and a continuously interpolated stage. MTKView owns
/// presentation. The battle and its checkpoints never depend on GPU timing.
@MainActor
final class BattleScene {
    let frame = SpatialFrame()
    private(set) var size = CGSize(width: 390, height: 844)
    private let assemblyArt: AssemblyArt
    private let arena = SpatialArena()
    private let effects = SpatialOrdnance()
    private let bossWrecks = SpatialWrecks()
    private var dashMotionPreferenceObserver: NSObjectProtocol?
    private var tracking = false
    private(set) var joystick: (base: CGPoint, thumb: CGPoint)?
    var prefersReducedMotion: Bool {
        #if canImport(UIKit) && !SWIFT_PACKAGE
        gameSettings.motion.reducesMotion(system: UIAccessibility.isReduceMotionEnabled)
        #else
        gameSettings.motion.reducesMotion(system: false)
        #endif
    }

    private static let tick = 1.0 / 60.0
    static let groundScale: CGFloat = 0.74
    private static let joystickRadius: CGFloat = 49
    private static let joystickThumbRadius: CGFloat = 16
    private static let aimHoldDuration = 0.13
    private static let muzzleFlashDuration = 0.09
    private static let recoilDuration = 0.075
    private static let shotProjectionDuration = 0.10
    private static let phaseCameraFollowRate = 8.0
    private static let checkpointInterval: Double = 6

    private let battle: Battle
    private let mapID: MapID
    private let robotID: RobotID
    private let bossAssetSector: String
    private let enemyAssetSector: String
    private let gridColors: SectorLighting
    private let showsPracticePerimeter: Bool
    private var gameSettings = GameSettings()
    private var snakeDriveMountedAt: Double?
    private var snakeDriveTravelOrigin: CGPoint?
    private var spiderDriveFit: (origin: CGPoint, startedAt: Double)?
    private var hammerDriveMountedAt: Double?
    private var hammerDriveTravelOrigin: CGPoint?
    private let liveMixedHero = LiveHeroMeshPresentation(family: .mixedHero)
    private let liveEnemies = LiveEnemyMeshPresentation()
    private var combatLighting = CombatLighting()
    private let liveHammer = LiveHammerMeshPresentation()
    private let liveSerpent = LiveSerpentMeshPresentation()
    private let liveWarden = LiveWardenMeshPresentation()
    private let liveSluice = LiveSluiceMeshPresentation()
    private let liveDockkeeper = LiveDockkeeperMeshPresentation()
    private let liveHive = LiveHiveMeshPresentation()
    private let liveReaper = LiveReaperMeshPresentation()
    private lazy var standardChassis = ChassisBuild(robot: robotID)
    private var didPrepareHammer = false
    private var skitterGaits = [Int: SkitterGait]()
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
    private var displayLog: DisplayPacing? = ProcessInfo.processInfo.arguments.contains("-IskraFrameReport")
        ? DisplayPacing() : nil
    private var dashQueued = false
    private var overdriveQueued = false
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


        func hop(at time: Double, quiet: Bool) -> CGFloat {
            guard moving, !quiet else { return 0 }
            let t = (time - (turnAt ?? -.infinity)) / Self.hopDuration
            return t >= 0 && t < 1 ? 2.8 * CGFloat(sin(.pi * t)) : 0
        }

        func stridePhase(fraction: CGFloat) -> Double {
            let walked = previousDistance + (distance - previousDistance) * Double(fraction)
            return (walked / Self.strideLength).truncatingRemainder(dividingBy: 1)
        }
    }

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
        showsPracticePerimeter = supplementalSector == nil && startingOperation == nil
            && (startingPracticeScenario != nil || startingAbilityTrial != nil)
        assemblyArt = AssemblyArt(robot: robot)
        let initial = battle.snapshot
        latest = initial
        previous = initial
        let initialSpread = FieldLootSpread.offsets(for: initial.pickups, player: initial.playerPosition)
        currentSpread = initialSpread
        previousSpread = initialSpread
        if restoredBattle != nil {
            suspended = true
            #if canImport(UIKit) && !SWIFT_PACKAGE
            feedback.setSuspended(true)
            #endif
            // Old break events belong to the previous scene that supplied their geometry.
            lastWreckEventID = initial.visualEvents.last?.id ?? 0
            if initial.chassis?.hasBranch(.legs, .g) == true {
                serpentineMotion.reset(at: initial.playerPosition, heading: initial.playerOrientation.legsHeading)
                previousSerpentineMotion = serpentineMotion
            }
        }
        lastCheckpointTime = initial.visualTime
        battle.setChassisAssemblyReducedMotion(prefersReducedMotion)
        let initialBuild = initial.chassisAssembly?.displayChassis ?? initial.chassis
        if let mixed = LiveMixedHeroFit.match(robot: robot, chassis: initialBuild, loadout: initial.loadout,
                                              displayForm: initial.chassisAssembly?.displayForm), !mixed.isStock {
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
    }


    #if canImport(UIKit) && !SWIFT_PACKAGE
    private let feedback = BattleFeedback()
    #endif

    func prepareForDisplay() async {
        anticipateDrive()
        if let fit=LiveMixedHeroFit.match(robot:robotID,chassis:latest.chassisAssembly?.displayChassis ?? latest.chassis,
                                          loadout:latest.loadout,displayForm:latest.chassisAssembly?.displayForm) {
            await LiveHeroMeshPresentation.awaitMixedHero(fit)
        }
    }

    func attach(size initialSize: CGSize? = nil) {
        if let s=initialSize, s.width>0, s.height>0 { size=s }
        let openingHulls = ["bug", "tank", "gunner", "kami", "wingdrone", "spitter", "charger",
                            "charger-wind", "charger-dash", "blinker", "medic", "mini", "shielder"]
        LiveHeroMeshPresentation.warmEnemyModels(openingHulls.map { enemyAssetSector + "-" + $0 }
            + VanguardKind.allCases.map { "vanguard-" + $0.rawValue }
            + ["escort-pair","escort-orbiter","escort-halo","escort-wasp"])
        battle.setChassisAssemblyReducedMotion(prefersReducedMotion)
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.prepare()
        feedback.observe(snapshot: latest)
        if dashMotionPreferenceObserver == nil {
            dashMotionPreferenceObserver = NotificationCenter.default.addObserver(
                forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshMotionPreference() }
            }
        }
        #endif
        resetClock()
        renderWorld(fraction: 1)
    }

    func detach() {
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
        liveMixedHero.recycle()
        arena.reset()
        effects.reset()
    }

    func resize(_ newSize: CGSize) {
        guard newSize.width > 0, newSize.height > 0, size != newSize else { return }
        size = newSize
        releaseJoystick()
        renderWorld(fraction: suspendedCinematicSubframe.map { CGFloat($0 / Self.tick) } ?? 1,
                    subframe: suspendedCinematicSubframe ?? 0)
    }

    func update(_ currentTime: TimeInterval) {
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
            #if canImport(UIKit) && !SWIFT_PACKAGE
            let previousProgress = stage.progress
            #endif
            let dt = min(5 * Self.tick, max(0, currentTime - (frameTime ?? currentTime)))
            bossWrecks.advanceHeldClock(by: dt)
            stage.advance(seconds: dt, cinematic: true)
            #if canImport(UIKit) && !SWIFT_PACKAGE
            feedback.observeInstallation(stage, from: previousProgress)
            #endif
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
            let stepMovement = !tracking ? controllerMovement : movement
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
                effects.footfall(at:foot, time:latest.visualTime)
            }
            #if canImport(UIKit) && !SWIFT_PACKAGE
            feedback.observe(snapshot: latest)
            #endif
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
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.setSuspended(suspended)
        #endif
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
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.setVolume(settings.effectsVolume)
        #endif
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
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.hammerDriveInstalled()
        #endif
    }

    func installSnakeDrive(_ mount: SnakeSalvageMount) {
        guard suspended || latest.snakeSalvagePending else { return }
        let pickup = latest.snakeSalvageOrigin.map { Self.project($0) }
        guard battle.installSnakeDrive(mount) else { return }
        snakeDriveMountedAt = latest.visualTime
        snakeDriveTravelOrigin = pickup
        finishCommand()
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.hammerDriveInstalled()
        #endif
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
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.hammerDriveInstalled()
        #endif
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
        #if canImport(UIKit) && !SWIFT_PACKAGE
        feedback.observe(snapshot: latest)
        #endif
        saveCheckpoint(immediate: suspended)
        publishSnapshot()
    }

    private var cadencePhase: SceneFramePacing.Phase? {
        if suspended { return nil }
        if weaponFitting != nil { return .fitting }
        if showsVictoryWreck || showsTrophyWreck { return .wreck }
        guard latest.phase == .playing, !latest.bossSalvagePending else { return nil }
        if latest.chassisAssembly != nil { return .chassis }
        if let boss = latest.hud.boss { return .boss(boss) }
        return .wave(afterBosses: latest.hud.bossesDefeated)
    }

    func displayTicket() -> DisplayPacing.Ticket? {
        guard displayLog != nil, let stage = cadencePhase else { return nil }
        return displayLog?.submit(phase: stage, enemies: latest.enemies.count, shots: latest.projectiles.count)
    }

    func didPresent(_ ticket: DisplayPacing.Ticket, at time: TimeInterval) {
        for report in displayLog?.presented(ticket, at: time) ?? [] { logCadence(report, shown: true) }
    }

    private func sampleCadence(at time: TimeInterval) {
        guard let stage = cadencePhase else { return }
        if let report = cadenceLog?.record(at: time, phase: stage, enemies: latest.enemies.count,
                                           projectiles: latest.projectiles.count) {
            logCadence(report)
        }
    }

    private func logCadence(_ report: SceneFramePacing.Report, shown: Bool = false) {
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
        let source = shown ? "IskraPresent" : "IskraFrame"
        let line = "\(source) \(section) n=\(report.count) \(stats) ms overBudget=\(report.overBudget)"
            + " over25=\(report.over25MS) over33=\(report.over33MS) over50=\(report.over50MS)"
            + " peakEnemies=\(report.peakEnemies) peakShots=\(report.peakProjectiles)"
            + " worstEnemies=\(report.enemiesAtWorst) worstShots=\(report.projectilesAtWorst) thermal=\(heat)"
        NSLog("%@", line)
    }

    private func resetClock() {
        if let report = cadenceLog?.finish() { logCadence(report) }
        if let report = displayLog?.finish() { logCadence(report, shown: true) }
        frameTime = nil
        remainder = 0
    }

    private struct UpcomingDrive: Equatable {
        let boss: BossID
        let chassis: ChassisBuild
        let gear: RobotLoadout
    }
    private var preparedDrive: UpcomingDrive?

    private func anticipateDrive() {
        guard !latest.isPractice, latest.result == nil, let chassis = latest.chassis, let gear = latest.loadout else { return }
        // Decode the two choices on the final approach or when restoring
        // straight into a pick. The pilot may choose either side instantly.
        let expected: BossID?
        if latest.hammerSalvagePending { expected = .hammer }
        else if latest.snakeSalvagePending { expected = .serpent }
        else if latest.spiderSalvagePending { expected = .arachna }
        else { expected = latest.hud.bossHealth < 0.28 ? latest.hud.boss : nil }
        guard let boss = expected else { preparedDrive = nil; return }
        let options: [LiveMixedHeroFit.Retrofit]
        switch boss {
        case .hammer where mapID == .rust && chassis.hammerDrive == nil: options = [.hammerArms, .hammerLegs]
        case .serpent where chassis.snakeDrive == nil: options = [.snakeLegs, .snakeBack]
        case .arachna where chassis.spiderDrive == nil: options = [.spiderLegs, .spiderBack]
        default: return
        }
        let key = UpcomingDrive(boss: boss, chassis: chassis, gear: gear)
        guard preparedDrive != key else { return }
        preparedDrive = key
        for drive in options {
            if let fit = LiveMixedHeroFit.match(robot: robotID, chassis: drive.applied(to: chassis), loadout: gear) {
                LiveHeroMeshPresentation.prepareMixedHero(fit)
            }
        }
    }

    private func publishSnapshot() {
        anticipateDrive()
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
        if advanced >= SpatialWrecks.endingHold || !bossWrecks.isActive { finishVictoryWreck() }
    }

    private func finishVictoryWreck() {
        guard showsVictoryWreck else { return }
        victoryWreckElapsed = nil
        bossWrecks.clear()
        resetClock()
        publishSnapshot()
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
        #if canImport(os) && !SWIFT_PACKAGE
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
        let viewport = groundedView.offsetBy(dx: jolt.x + offset.x, dy: jolt.y + offset.y)
        let dim = weaponFitting.map { CGFloat($0.focus * 0.82) } ?? framing.dim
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

        frame.begin(focus: CGPoint(x:viewport.midX, y:viewport.midY), span:viewport.size)
        frame.background = ink(gridColors.ground)
        frame.grid = ink(gridColors.major)
        frame.glow = reducedMotion ? 0.26 : 0.64
        frame.exposure = 1 + Float(impact.exposure) * 0.44
        frame.groundPlane()
        let worldTime = elapsed + (trophyShot?.elapsed ?? 0)
        collectWrecks(at: elapsed, quiet: reducedMotion)
        arena.render(latest, previous:previous, fraction:fraction, viewport:viewport, to:frame.mesh,
                     time:worldTime, clock:battleTime, reduced:reducedMotion,
                     priorLoot:interpolation.pickups, previousSpread:previousSpread, currentSpread:currentSpread,
                     practice:showsPracticePerimeter)
        renderEnemies(from:interpolation.enemies, fraction:fraction, time:elapsed,
                      viewport:viewport, reduceMotion:reducedMotion)
        bossWrecks.render(to:frame.mesh, time:elapsed, viewport:viewport)
        if dim>0.001 {
            let focus = weaponFitting.map { Float($0.focus) } ?? Float(framing.focus)
            frame.mesh.dimSurroundings(Float(dim), focus: focus)
            frame.grid = frame.grid.lit(max(0.055, 1-Float(dim)))
        }
        liveMixedHero.hide()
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

        if !liveMixedHero.isHidden {
            let spill: Float = reducedMotion ? 0.058 : showsAssembly ? 0.096 : latest.isDashing ? 0.118 : 0.075
            frame.illuminate(liveMixedHero.origin, radius: 61 * liveMixedHero.scale,
                             power: spill, hot: latest.isOverdriven)
        }
        if !showsAssembly && !showsTrophyWreck {
            effects.render(latest, previous:previous, at:elapsed, clock:battleTime, fraction:fraction,
                           prior:interpolation.projectiles, webs:interpolation.webs, effects:armoryArt,
                           chassis:liveChassisEffects, hero:liveMixedHero, enemies:liveEnemies,
                           viewport:viewport, quiet:reducedMotion, to:frame.mesh)
        }
        effects.feature(hero:liveMixedHero, at:position, snapshot:latest, time:worldTime, clock:battleTime,
                        split:heroSplit, progress:heroSplitElapsed, quiet:reducedMotion, fitting:weaponFitting,
                        installation:assembly, installationTime:assemblyTime, demonstration:maneuver, to:frame.mesh)
        salvage(at:position, time:worldTime, clock:battleTime, quiet:reducedMotion)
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

    private func renderTime(fraction: CGFloat) -> Double {
        previous.visualTime + (latest.visualTime - previous.visualTime) * Double(fraction)
    }

    private func gameplayTime(fraction: CGFloat) -> Double {
        previous.hud.elapsed + (latest.hud.elapsed - previous.hud.elapsed) * Double(fraction)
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
            mixedHeroSelection = (build, displayForm, loadout, wrist, fit, HeroAttachmentMotion.requiredLiveSockets(for: loadout))
            mixedHeroRackLaunches.removeAll(keepingCapacity: true)
            chassisDynamics = ChassisDynamics()
        }

        guard let selection = mixedHeroSelection, let fit = selection.fit else {
            missingModels.insert("pilot-" + robotID.rawValue)
            return [:]
        }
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
            if let assembly, !reduceMotion {
                let t = min(1, max(0, assembly.elapsed / assembly.duration))
                let spin = t*t*(3-2*t)
                let lock = (assembly.elapsed - assembly.commitTime) / 0.24
                let pulse = max(0, 1-abs(lock - 0.29)*1.6)
                if !assembly.compact { pose.reactor.wheel += 2 * .pi * spin }
                pose.reactor.output += (1-pose.reactor.output) * max(0.5 * sin(t * .pi), pulse)
                pose.reactor.visor = max(pose.reactor.visor, pulse)
            }
        }
        let hoverHeight = ChassisGait.hoverHeight(build: build, time: reduceMotion || assembly != nil ? nil : time)
        if let height = hoverHeight { pose.jetTravel = height-fit.restLift }
        let hoverDelta = hoverHeight.map { height in
            ChassisGait.projectedHeight(height - fit.restLift, robot: robotID, formScale: formScale)
        } ?? 0
        var origin = CGPoint(x: position.x, y: position.y + lift + CGFloat(hoverDelta) + (fitting?.lift ?? 0))
        if let split {
            origin = applyPhaseSplit(split, elapsed: splitElapsed, ground: position,
                                     origin: origin, modelScale: modelScale, pose: &pose)
        }
        // A projected jump contributes real height. Keep the floor coordinates
        // fixed for collision shadows and let the depth buffer hide the feet.
        let rise = lift + CGFloat(hoverDelta) + (fitting?.lift ?? 0)
        liveMixedHero.lift = Float(rise) / SpatialAxes.c
        liveMixedHero.setHitFlash(fitting?.flash ?? 0)
        if !liveMixedHero.render(fit:fit, pose:pose, at:origin, depth:0, scale:CGFloat(displayScale),
                                 requiredSockets:selection.sockets) {
            // Keep the 3D model on screen if a custom mount lacks an optional emitter.
            guard liveMixedHero.render(fit:fit, pose:pose, at:origin, depth:0, scale:CGFloat(displayScale)) else {
                missingModels.insert(fit.baseModel)
                return [:]
            }
        }
        liveMixedHero.emit(to:frame.mesh)
        if let exchange = pose.exchange {
            ChassisCoupling.emit(exchange, drive: assembly?.after[.legs].branch,
                                 heading: pose.torsoHeading, scale: Float(modelScale * displayScale),
                                 on: liveMixedHero, into: frame.mesh)
        }
        return liveMixedHero.sockets()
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

    private var sawCradlesAway: Set<MountSlot> {
        guard let loadout = latest.loadout, loadout[.saw] != nil else { return [] }
        return Set(latest.projectiles.compactMap { blade in
            guard blade.sawFlight != nil, blade.side == .player, let slot = blade.slot,
                  loadout[slot]?.weapon == .saw, loadout[slot]?.evolution == blade.evolution else { return nil }
            return slot
        })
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

    private static func project(_ vector: Vector2) -> CGPoint {
        CGPoint(x: CGFloat(vector.x), y: CGFloat(vector.y) * groundScale)
    }

    private static func interpolate(_ from: Vector2, _ to: Vector2, fraction: CGFloat) -> CGPoint {
        let a = project(from), b = project(to)
        return CGPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
    }


    func touchBegan(_ local: CGPoint) -> Bool {
        guard !suspended, !showsTrophyWreck, weaponFitting == nil, latest.phase == .playing,
              latest.chassisAssembly == nil, !latest.bossSalvagePending, !tracking,
              local.x <= size.width * 0.16 else { return false }
        tracking = true
        joystickOrigin = local
        joystickCurrent = local
        movement = .zero
        layoutJoystick()
        return true
    }

    func touchMoved(_ point: CGPoint) {
        guard tracking else { return }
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
        guard tracking, !suspended, latest.phase == .playing, latest.chassisAssembly == nil,
              combatDockInset > 0, combatHeaderInset > 0, bottom <= top, left <= right else {
            joystick = nil
            return
        }

        // Keep the indicator between the HUD panels and leave the actual drag origin under the thumb.
        let center = CGPoint(x: min(max(joystickOrigin.x, left), right), y: min(max(joystickOrigin.y, bottom), top))
        let thumbScale = (radius - Self.joystickThumbRadius - 2) / radius
        joystick = (center, CGPoint(x: center.x + (joystickCurrent.x - joystickOrigin.x) * thumbScale,
                                    y: center.y + (joystickCurrent.y - joystickOrigin.y) * thumbScale))
    }

    func releaseJoystick() {
        tracking = false
        movement = .zero
        layoutJoystick()
    }

    private func stopInput() {
        dashQueued = false
        overdriveQueued = false
        releaseJoystick()
    }

    private lazy var hiveCoreArt = HiveCoreArt.make()
    private lazy var arachnaWalkArt = ArachnaWalkArt.make(sector:bossAssetSector)
    private var workshopBosses = [Int:WorkshopBossModel]()
    private let friends = LiveEnemyMeshPresentation()
    private let decoy = LiveHeroMeshPresentation(family:.mixedHero)
    private(set) var missingModels = Set<String>()
    private(set) var visibleModels = 0

    private func renderEnemies(from prior:[Int:EnemyState], fraction:CGFloat, time:Double,
                               viewport:CGRect, reduceMotion:Bool) {
        let showsLatest = time >= latest.visualTime
        let shown = showsLatest ? latest : previous
        let clock = gameplayTime(fraction:fraction)
        let batch = frame.mesh
        let pilot = Self.project(latest.playerPosition)
        let body = CGPoint(x:pilot.x, y:pilot.y+27)
        visibleModels = 0
        liveEnemies.beginFrame()
        liveSerpent.beginFrame()
        defer { liveEnemies.endFrame(); liveSerpent.endFrame() }
        var workshop = Set<Int>()
        for enemy in latest.enemies {
            let old = prior[enemy.id] ?? enemy
            let pos = Self.interpolate(old.position,enemy.position,fraction:fraction)
            let r = Float(enemy.radius), ground = SpatialAxes.at(pos)
            let pad = CGFloat(max(45, r*3.4))
            guard enemy.boss != nil || enemy.workshopBoss != nil ||
                    viewport.insetBy(dx:-pad,dy:-pad-44).contains(pos) else { continue }
            let transition = latest.hud.bossTransition.flatMap { $0.actorID == enemy.id ? $0 : nil }
            let lifecycle = reduceMotion ? nil : bossTransitionFrame(for:enemy.id,current:transition,
                                                                    fraction:fraction,showsLatest:showsLatest)
            let pose = enemy.boss.flatMap { boss in latest.bossPose.flatMap { $0.boss == boss ? $0 : nil } }
            var lift = enemyLift(enemy,pose:pose,fraction:fraction,reduceMotion:reduceMotion)
            lift += CGFloat(enemy.magneticCapture?.lift ?? 0) * (reduceMotion ? 0.48 : 1)
            if let gait = skitterGaits[enemy.id] { lift += gait.hop(at:clock,quiet:reduceMotion) }
            let elevated = CGPoint(x:pos.x,y:pos.y+lift)
            let height = Float(lift)/SpatialAxes.c
            let phase: CGFloat = enemy.isPhased && lifecycle == nil ? 0.48 : 1
            let cover = pos.y < pilot.y && lifecycle == nil ? Self.bossOcclusion(at:pos,radius:CGFloat(r),heroBody:body) : 0
            let alpha = phase * (1 - 0.55*cover)
            // A small vertical footprint under an airborne opponent marks
            // its collision point. Body and limb shadows come from the rig.
            if height > 2 {
                let fade = min(1, (height - 2) / 5)
                let presence = lifecycle?.kind == .arrival ? Float(lifecycle?.progress ?? 0) : 1
                batch.shadow(ground + XYZ(0, 0, height), radius: r * 0.7, opacity: 0.53 * presence * fade)
            }
            let heading = Self.interpolatedHeading(old.heading,enemy.heading,fraction:fraction)
            if let joint = enemy.serpentBody {
                let priorJoint = old.serpentBody ?? joint
                let t = reduceMotion ? 1 : serpentLinkAssembly(joint,from:priorJoint,fraction:fraction)
                let flash = priorJoint.hitFlash+(joint.hitFlash-priorJoint.hitFlash)*Double(fraction)
                let rise = 29*(1-t)*(1-t)
                let success = liveSerpent.renderLink(id:enemy.id,sector:bossAssetSector,index:joint.joint,
                              heading:heading,time:clock,hitFlash:flash,at:CGPoint(x:pos.x,y:pos.y+rise),
                              depth:0,radius:enemy.radius,alpha:t*alpha,reduceMotion:reduceMotion,
                              frozen:latest.hud.fieldFreezeRemaining>0 || enemy.activeStatuses.contains(.frozen),
                              height:Float(rise)/SpatialAxes.c,in:batch)
                if success, let link=liveSerpent.link(enemy.id) {
                    register(link,for:enemy.id)
                    visibleModels += 1
                }
                continue
            }
            if let role = enemy.workshopBoss {
                workshop.insert(enemy.id)
                let model = workshopBosses[enemy.id] ?? WorkshopBossModel(role:role.role,groundScale:Self.groundScale)
                workshopBosses[enemy.id] = model
                model.apply(heading:heading,pose:role,vulnerable:enemy.isVulnerable,reduceMotion:reduceMotion,
                            pilot:pilot,stroke:0.91,time:clock,health:enemy.health,maximum:enemy.maxHealth,
                            light:combatLighting.sample(at:enemy.position),
                            bearing:Vector2(x: latest.playerPosition.x-enemy.position.x,y:latest.playerPosition.y-enemy.position.y),
                            position:pos)
                batch.merge(model.shape,at:ground,opacity:Float(alpha))
                if let p = model.port { liveEnemies.track(["muzzle":p],id:enemy.id) }
                bossWrecks.retain(enemy.id,shape:model.shape,origin:ground)
                visibleModels += 1
            } else if let boss = enemy.boss {
                var rig:LiveHeroMeshPresentation?
                let ok:Bool
                switch boss {
                case .hammer:
                    rig=liveHammer.projection
                    ok=renderLiveHammer(enemy,from:old,pose:pose,shown:shown,transition:lifecycle,
                        at:pos,depth:0,fraction:fraction,time:clock,alpha:alpha,reduceMotion:reduceMotion)
                case .serpent:
                    rig=liveSerpent.head
                    ok=renderLiveSerpent(enemy,from:old,pose:pose,shown:shown.bossPose,transition:lifecycle,
                        at:pos,depth:0,fraction:fraction,time:clock,alpha:alpha,reduceMotion:reduceMotion)
                case .hive:
                    rig=liveHive.projection
                    ok=renderLiveHive(enemy,shown:shown.hiveCarrierPose,transition:lifecycle,at:pos,
                        depth:0,fraction:fraction,time:clock,alpha:alpha,reduceMotion:reduceMotion)
                case .dockkeeper:
                    rig=liveDockkeeper.projection
                    ok=renderLiveDockkeeper(enemy,shown:shown.bossPose,transition:lifecycle,
                        at:pos,depth:0,fraction:fraction,alpha:alpha,reduceMotion:reduceMotion)
                case .warden:
                    rig=liveWarden.projection
                    ok=renderLiveWarden(enemy,from:old,firing:activeWardenBeam(for:enemy.id),transition:lifecycle,
                        at:pos,depth:0,fraction:fraction,alpha:alpha,reduceMotion:reduceMotion)
                case .sluice:
                    rig=liveSluice.projection
                    ok=renderLiveSluice(enemy,from:old,shown:shown.bossPose,transition:lifecycle,
                        at:pos,depth:0,fraction:fraction,alpha:alpha,reduceMotion:reduceMotion)
                case .reaper:
                    rig=liveReaper.projection
                    ok=renderLiveReaper(enemy,from:old,shown:shown.reaperPose,transition:lifecycle,
                        at:pos,depth:0,fraction:fraction,time:clock,alpha:alpha,reduceMotion:reduceMotion)
                case .core:
                    if let core = latest.hiveCorePose {
                        ok=renderHiveCore(core,enemy:enemy,at:pos,fraction:fraction,transition:lifecycle,reduceMotion:reduceMotion)
                    } else { ok=false }
                    if ok, let core=hiveCoreArt {
                        batch.merge(core.shape,at:ground,opacity:Float(alpha))
                        if let eye=core.port { liveEnemies.track(["eye":ground+eye],id:enemy.id) }
                        bossWrecks.retain(enemy.id,shape:core.shape,origin:ground)
                    }
                case .arachna:
                    ok=renderArachna(enemy,from:old,pose:pose,transition:lifecycle,at:pos,lift:lift,
                        fraction:fraction,time:clock,showsLatest:showsLatest,reduceMotion:reduceMotion)
                    if ok, let spider=arachnaWalkArt {
                        batch.merge(spider.shape,at:ground,opacity:Float(alpha))
                        bossWrecks.retain(enemy.id,shape:spider.shape,origin:ground)
                    }
                case .twins,.breaker:
                    ok=false
                }
                if ok {
                    if let rig { register(rig,for:enemy.id) }
                    visibleModels += 1
                } else if lifecycle == nil {
                    missingModels.insert(bossAssetSector+"-"+boss.rawValue)
                }
            } else if let kind = enemy.kind {
                if kind == .coreNode {
                    let center = ground+XYZ(0,0,r*1.45)
                    let axis=XYZ(0,0,1)
                    let hot=latest.coreShieldLinks.first { $0.id == enemy.id }?.hitFlashRemaining ?? 0
                    let tint=ink(hot>0 ? 0xFBFAEA : 0xAA8CFF)
                    batch.tube(ground,center,r*0.85,ink(0x272038),end:r*0.53,sides:6,edge:tint)
                    batch.gem(center+axis*r, XYZ(r*0.74,r*0.74,r*1.14),ink(0xB971FF),
                              angle:reduceMotion ? 0 : Float(clock)*1.3,edge:ink(0xF5EAFF))
                    batch.beacon(center+axis*r,radius:r*0.65,color:tint)
                    liveEnemies.track(["hull":center+axis*r],id:enemy.id)
                    visibleModels += 1
                } else if let name = Self.liveEnemyName(for:kind) {
                    let suffix = enemy.airRaidPose.map { "-"+$0.rawValue } ??
                        (enemy.chargerPose == .windup ? "-wind" : enemy.chargerPose == .dash ? "-dash" : "")
                    let extra = enemy.elite.map { "+"+($0.affix?.rawValue ?? "captain") } ?? ""
                    let key=enemy.vanguard.map { "vanguard-"+$0.kind.rawValue } ?? (enemyAssetSector+"-"+name+suffix+extra)
                    if renderLiveEnemy(enemy,kind:kind,from:old,model:key,position:elevated,alpha:alpha,height:height,
                                       fraction:fraction,time:clock,reduceMotion:reduceMotion) {
                        visibleModels += 1
                    } else { missingModels.insert(key) }
                }
            }
            highlight(enemy,at:ground,r:r,time:reduceMotion ? 0 : Float(time),to:batch)
        }
        for id in workshopBosses.keys.filter({ !workshop.contains($0) }) { workshopBosses[id]=nil }
        for link in latest.coreShieldLinks {
            let source = liveEnemies.socket3(named:"hull",id:link.id) ?? SpatialAxes.floor(link.nodePosition,height:24)
            let host = SpatialAxes.floor(link.hostPosition,height:42)
            batch.tube(source,host,0.96,ink(0x9E7BFF,0.64),end:0.69,pass:.light)
        }
        renderAllies(at:clock, fraction:fraction, quiet:reduceMotion, to:batch)
    }

    private func register(_ rig:LiveHeroMeshPresentation, for id:Int) {
        guard !rig.isHidden else {return}
        liveEnemies.track(rig,id:id)
        bossWrecks.retain(id,shape:rig.shape,origin:rig.origin,scale:rig.scale)
    }

    private func highlight(_ enemy:EnemyState, at p:XYZ, r:Float, time:Float, to mesh:SpatialMesh) {
        let mount = p + XYZ(0,0,0.32)
        if enemy.isVulnerable || enemy.elite != nil || enemy.isGuarded {
            let paint = ink(enemy.isVulnerable ? 0xFFF0AE : enemy.isGuarded ? 0xB193ED : 0xFFB05D,0.86)
            for i in 0..<4 {
                mesh.ring(mount,r*1.26,paint,width:1.04,squash:SpatialAxes.stretch,
                          start:time*0.64+Float(i)*1.5708,span:1.15,sides:10)
            }
        }
        if let variant=enemy.variant {
            let tint:LightInk
            switch variant.kind {
            case .ice: tint=ink(0x74D1FF)
            case .acid: tint=ink(0xBDF768)
            case .blink: tint=ink(0xD882FF)
            case .shield: tint=ink(variant.isShieldFlashing ? 0xF9F5FF:0x84A6FF)
            case .volatile: tint=ink(0xFF6C3B)
            }
            let crown = p+XYZ(0,0,r*2.7+6)
            mesh.gem(crown,XYZ(2.6,2.6,3.8),tint,angle:time,edge:tint.lit(1.35))
            if variant.shieldFraction>0 {
                mesh.ring(p+XYZ(0,0,r),r*1.27,tint.alpha(0.61),width:1.24,squash:1.18,
                          span:Float(variant.shieldFraction)*2*Float.pi,sides:12)
            }
        }
        let status = enemy.activeStatuses
        if status.isEmpty && latest.hud.fieldFreezeRemaining<=0 { return }
        if status.contains(.frozen) || latest.hud.fieldFreezeRemaining>0 {
            for i in 0..<4 {
                let foot=mount+SpatialAxes.north(Float(i)*1.5708+0.5)*r
                mesh.gem(foot+XYZ(0,0,4),XYZ(2.9,3.5,6.1),ink(0x69CDFF,0.49),edge:ink(0xBEEFFF,0.79))
            }
        } else {
            let tint:UInt32 = status.contains(.burn) ? 0xFF893D :
                status.contains(.corrode) ? 0x9AEB46 : status.contains(.shock) ? 0xE38DFF : 0x80D8FF
            let delta = SpatialAxes.north(time*2.6)*r
            for sign:Float in [-1,1] {
                mesh.beacon(mount+delta*sign+XYZ(0,0,r*1.1),radius:1.95,color:ink(tint,0.75))
            }
        }
    }

    private func renderAllies(at time:Double,fraction:CGFloat,quiet:Bool,to batch:SpatialMesh) {
        friends.beginFrame()
        defer { friends.endFrame() }
        for ally in latest.chassisAllies {
            let old=previous.chassisAllies.first { $0.id == ally.id } ?? ally
            let foot=Self.interpolate(old.position,ally.position,fraction:fraction)
            let h = ally.stage == .landing && !quiet ? 25 * Float(pow(1-ally.phaseProgress,2)) : 0
            let anchor=CGPoint(x:foot.x,y:foot.y+CGFloat(h*SpatialAxes.c))
            let heading=Self.interpolatedHeading(old.heading,ally.heading,fraction:fraction)
            let center=SpatialAxes.at(foot)
            let tint=ink(ally.stage == .warning ? 0xFFA85F:0x54E2FF)
            let r=Float(ally.radius)
            batch.shadow(center,radius:r)
            batch.ring(center+XYZ(0,0,0.3),r*1.2,tint,width:1,squash:SpatialAxes.stretch)
            switch ally.kind {
            case .hacked(let kind):
                guard let name=Self.liveEnemyName(for:kind) else {continue}
                let key=enemyAssetSector+"-"+name
                let phase = time/(LiveEnemyMeshPresentation.cyclePeriod(for:key) ?? 1)
                friends.render(id:ally.id,model:key,heading:heading,stridePhase:phase,strideWeight:quiet ? 0 : 1,
                               at:anchor,depth:0,radius:ally.radius,quiet:quiet,height:h,allied:true,in:batch)
            case .decoy:
                guard let fit = LiveMixedHeroFit.match(robot:robotID,chassis:latest.chassis,loadout:latest.loadout) else {continue}
                var pose=LiveHeroMeshPresentation.Pose(torsoHeading:heading,legsHeading:heading,headHeading:heading,
                            stridePhase:0,strideWeight:0,recoil:0)
                pose.reactor = .active(time:time,charge:1,impact:0,boost:0,firing:false,reduceMotion:quiet)
                guard decoy.render(fit:fit,pose:pose,at:.zero,depth:0),
                      let layout=DecoyLayout(bounds:decoy.geometryBounds,radius:CGFloat(r)) else {
                    missingModels.insert("decoy-" + fit.baseModel)
                    continue
                }
                // Clamp the replica to its collision footprint, even with a
                // six-gun loadout. Its gauge moves with the highest plate.
                let origin=center+XYZ(0,0,h+Float(layout.offset)/SpatialAxes.c)
                batch.merge(decoy.shape,at:origin,scale:Float(layout.scale),tint:tint.alpha(0.42))
                batch.integrity(at:origin+XYZ(0,0,Float(layout.bar)/SpatialAxes.c),
                                fraction:Float(ally.health/max(1,ally.maxHealth)),width:21,tint:tint)
                continue
            }
            batch.integrity(at:center+XYZ(0,0,3*r+h+6),fraction:Float(ally.health/max(1,ally.maxHealth)),width:21,tint:tint)
        }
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Reaper")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Reaper", interval) }
        #endif
        return liveReaper.render(id: enemy.id, sector: current.sector.rawValue, heading: heading,
                                 spin: reduceMotion ? 0 : spin, motion: visible.kind, progress: progress,
                                 exposure: exposure, time: time, leftScytheAway: visible.awayScythes.contains(.negativeX),
                                 rightScytheAway: visible.awayScythes.contains(.positiveX), at: position, depth: depth,
                                 radius: enemy.radius, alpha: alpha, reduceMotion: reduceMotion, transition: lifecycle, in: frame.mesh)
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Hive")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Hive", interval) }
        #endif
        return liveHive.render(id: enemy.id, sector: bossAssetSector, rotor: reduceMotion ? (visible.baysLocked ? visible.rotation : 0) : rotor,
                               hatch: reduceMotion ? (visible.opening >= 0.5 ? 1 : 0) : opening,
                               fire: reduceMotion ? (visible.fire > 0.5 ? 0.5 : 0) : fire,
                               exposure: reduceMotion ? (visible.exposure >= 0.5 ? 1 : 0) : exposure,
                               launching: visible.isLaunching, time: time, at: position, depth: depth, radius: enemy.radius,
                               alpha: alpha, reduceMotion: reduceMotion, transition: lifecycle, in: frame.mesh)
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Dockkeeper")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Dockkeeper", interval) }
        #endif
        return liveDockkeeper.render(id: enemy.id, sector: bossAssetSector, heading: -.pi / 2,
                                     press: renderedPress, exposure: reduceMotion ? (exposure >= 0.5 ? 1 : 0) : exposure,
                                     hoistSide: hoist, closed: closed, at: position, depth: depth, radius: enemy.radius,
                                     alpha: alpha, transition: lifecycle, in: frame.mesh)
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Sluice")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Sluice", interval) }
        #endif
        return liveSluice.render(id: enemy.id, sector: bossAssetSector, heading: flowHeading ?? heading,
                                 press: reduceMotion ? (pressure >= 0.5 ? 1 : 0) : pressure,
                                 exposure: reduceMotion ? (exposure >= 0.5 ? 1 : 0) : exposure,
                                 at: position, depth: depth, radius: enemy.radius, alpha: alpha, transition: lifecycle, in: frame.mesh)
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Warden")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Warden", interval) }
        #endif
        return liveWarden.render(id: enemy.id, sector: bossAssetSector, chassisHeading: chassis, turretHeading: turret,
                                 charge: charge, opening: opening, at: position, depth: depth, radius: enemy.radius,
                                 alpha: alpha, transition: lifecycle, in: frame.mesh)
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Hammer")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Hammer", interval) }
        #endif
        return liveHammer.render(sector: bossAssetSector, motion: motion, progress: progress, cycle: cycle,
                                 heading: heading, radius: enemy.radius, at: position, depth: depth, alpha: alpha,
                                 moving: moving, reduceMotion: reduceMotion, seed: enemy.id, in: frame.mesh)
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
        #if canImport(os) && !SWIFT_PACKAGE
        let interval = BattleRenderTiming.signposter.beginInterval("Submit live Serpent head")
        defer { BattleRenderTiming.signposter.endInterval("Submit live Serpent head", interval) }
        #endif
        return liveSerpent.renderHead(id: enemy.id, sector: bossAssetSector, heading: heading, jaw: mouth.jaw,
                                     exposure: mouth.exposure, time: time, at: position, depth: depth,
                                     radius: enemy.radius, alpha: alpha, reduceMotion: reduceMotion, frozen: frozen,
                                     transition: lifecycle, in: frame.mesh)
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

    static func liveEnemyName(for kind: EnemyKind) -> String? {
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
                                 position:CGPoint, alpha:CGFloat, height:Float, fraction: CGFloat, time: Double,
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
                                      strideWeight: weight, at: position, depth: 0,
                                      radius: enemy.radius, alpha: alpha, opening: opening,
                                      integrity: CGFloat(enemy.health / max(1, enemy.maxHealth)), drive: drive,
                                      progress: t, quiet: reduceMotion, frozen: isFrozen,
                                      light: light, contact: contact, height:height, in: frame.mesh)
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
                                  strideWeight: striding ? 1 : 0, at: position, depth: 0,
                                  radius: enemy.radius, scale: scale, alpha: alpha, opening: opening,
                                  quiet: reduceMotion, frozen: isFrozen, light: light, contact: contact, height:height, in: frame.mesh)
    }

    private func enemyLift(_ enemy: EnemyState, pose: BossPoseState?, fraction: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        guard let boss = enemy.boss else { return 0 }
        let earlier = previous.bossPose.flatMap { $0.boss == boss ? $0.lift : nil } ?? 0
        return CGFloat(earlier + ((pose?.lift ?? 0) - earlier) * Double(fraction))
    }

    private static func bossDriveExposure(at progress: Double) -> Double {
        let opening = min(1, max(0, progress / 0.19))
        let closing = min(1, max(0, (progress - 0.78) / 0.22))
        let release = closing < 0.5 ? 4 * pow(closing, 3) : 1 - pow(-2 * closing + 2, 3) / 2
        return (1 - pow(1 - opening, 3)) * (1 - release)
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

    private func collectWrecks(at time:Double, quiet:Bool) {
        defer { bossWrecks.endCapture() }
        guard let newest = latest.visualEvents.last?.id, newest > lastWreckEventID else { return }
        let seen = lastWreckEventID
        lastWreckEventID = newest
        guard !quiet else { return }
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
            let burst = ReactorBreak(source:source,radius:CGFloat(event.radius),cryo:mapID == .cryo)
            bossWrecks.begin(id:source.actorID, at:SpatialAxes.floor(event.position), time:event.time,
                             reactor:burst, duration:duration, link:source.boss == .serpent && source.parentID != nil)
            if latest.result?.isVictory == true, event.kind == .bossBreak, source.parentID == nil, !suspended {
                victoryWreckElapsed = 0
            }
        }
    }

}

extension BattleScene {
    /// Carry the recovered motor along a true arc into the live latch.
    private func salvage(at foot:CGPoint, time:Double, clock:Double, quiet:Bool) {
        let out=frame.mesh
        let up=XYZ(0,0,1)
        func motor(_ source:Vector2?, _ transfer:CGPoint?, _ when:Double?, _ kind:Int, _ tint:LightInk) {
            let age=time-(when ?? -.infinity)
            guard let start=source.map(Self.project) ?? (age<0.49 && !quiet ? transfer:nil) else {return}
            let t=source==nil ? Float(max(0,min(1,age/0.49))) : 0
            let k=t*t*(3-2*t)
            let base=SpatialAxes.at(start)
            let rise:Float = quiet ? 16 : 16+2*sin(Float(time)*3.1)
            let anchor=liveMixedHero.socket3("armDrive") ?? liveMixedHero.socket3("hipDrive") ??
                liveMixedHero.socket3("part_back") ?? SpatialAxes.at(foot)+up*27
            let p=(base+up*rise)*(1-k)+anchor*k+up*(25*sin(.pi*t))
            let r=9-4.8*k
            let turn:Float = quiet ? 0 : Float(time)*1.62
            let axis=XYZ(0,-0.87,0.48).unit
            out.shadow(base,radius:r*1.1)
            out.tube(p-axis*5,p+axis*4,r,ink(0x263645),sides:kind==0 ? 8:6,edge:tint,spin:turn)
            out.ring(p+axis*4.5,r*0.68,tint.lit(1.48),width:1.6,sides:10,normal:axis)
            out.beacon(p+axis*4.6,radius:r*0.34,color:tint)
            for i in 0..<(kind+2) {
                let a=turn+Float(i)*6.283/Float(kind+2)
                let n=XYZ(cos(a),0.48*sin(a),0.87*sin(a))
                out.tube(p+n*r,p+n*(r*1.57),2,ink(0x526576),end:kind==0 ? 2.8:0.6,sides:4,edge:tint)
            }
            if t>0.63 { out.burst(anchor,radius:14,phase:(t-0.63)/0.37,color:tint) }
        }
        motor(latest.hammerSalvageOrigin,hammerDriveTravelOrigin,hammerDriveMountedAt,0,ink(0xFFB067))
        motor(latest.snakeSalvageOrigin,snakeDriveTravelOrigin,snakeDriveMountedAt,1,ink(0x8EE79B))
        motor(latest.spiderSalvageOrigin,spiderDriveFit?.origin,spiderDriveFit?.startedAt,2,ink(0x93ABFF))
        for crack in latest.hammerCracks {
            let a=SpatialAxes.floor(crack.start,height:0.45),b=SpatialAxes.floor(crack.end,height:0.45)
            let count=7, heading=(b-a).unit
            let side=XYZ(-heading.y,heading.x,0)
            var cursor=a
            let powered=clock>=crack.triggerTime
            for i in 1...count {
                let t=Float(i)/Float(count)
                var end=a+(b-a)*t
                if i<count {end += side * (Float(crack.width)*0.34*sin(Float(i*43+crack.id)))}
                out.tube(cursor,end,powered ? 1.4 : 0.53,ink(0xFFAD69,powered ? 0.92 : 0.5),sides:4,pass:.light)
                cursor=end
            }
        }
        if let web=latest.spiderDriveWeb {
            let a=SpatialAxes.floor(web.start,height:1),b=SpatialAxes.floor(web.end,height:1)
            let color=ink(0x8ACDFF,clock<web.armedAt ? 0.4:0.81)
            let side=XYZ(a.y-b.y,b.x-a.x,0).unit
            for row in -2...2 {
                let offset=side*(Float(row)*Float(web.radius)*0.43)
                out.tube(a+offset,b+offset,0.5,color,sides:3,pass:.light)
            }
            for i in 0...6 {
                let p=a+(b-a)*(Float(i)/6)
                out.tube(p-side*Float(web.radius),p+side*Float(web.radius),0.5,color,sides:3,pass:.light)
            }
            if clock<web.armedAt,let seat=liveMixedHero.socket3("part_back") {
                out.tube(seat,a+(b-a)*0.5,0.85,color,pass:.light)
            }
        }
        if let strike=latest.snakeDriveStrike {
            let p=SpatialAxes.floor(strike.mount == .legs ? strike.origin:strike.target,height:1.2)
            let t=Float(max(0,min(1,(clock-strike.startedAt)/max(0.001,strike.hitsAt-strike.startedAt))))
            let width=Float(strike.halfAngle), angle=Float(strike.heading)-width
            let color=ink(strike.ignited ? 0xFFE380 : 0x71F699,0.87)
            let extent=Float(strike.radius)
            out.ring(p,extent,color,width:1.5,squash:SpatialAxes.stretch,start:angle,span:width*2)
            let tip=p+SpatialAxes.course(angle+width*2*t)*extent
            out.tube(p,tip,1.66,color,end:0.57,pass:.light)
        }
    }
}
