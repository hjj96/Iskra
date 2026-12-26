import Foundation

struct BattleRandom {
    private var state: UInt64
    fileprivate var checkpointState: UInt64 { state }

    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        value ^= value >> 31
        return Double(value >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    mutating func between(_ low: Double, _ high: Double) -> Double {
        low + (high - low) * next()
    }
}

struct BattlePoint: Equatable {
    var x: Double
    var y: Double

    static let zero = Self(x: 0, y: 0)

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    init(angle: Double) { self.init(x: cos(angle), y: sin(angle)) }

    var length: Double { hypot(x, y) }
    var direction: Double { atan2(y, x) }
    var perpendicular: Self { Self(x: -y, y: x) }

    func normalized(or fallback: BattlePoint = .zero) -> BattlePoint {
        let distance = length
        return distance > 0.000_1 ? self * (1 / distance) : fallback
    }

    func clamped(radius: Double) -> BattlePoint {
        let distance = length
        return distance > radius ? self * (radius / distance) : self
    }

    func dot(_ other: BattlePoint) -> Double { x * other.x + y * other.y }

    static func + (left: Self, right: Self) -> Self {
        Self(x: left.x + right.x, y: left.y + right.y)
    }

    static func - (left: Self, right: Self) -> Self {
        Self(x: left.x - right.x, y: left.y - right.y)
    }

    static func * (left: Self, right: Double) -> Self {
        Self(x: left.x * right, y: left.y * right)
    }
}

enum AttackShape {
    case circle(center: BattlePoint, radius: Double)
    case ring(center: BattlePoint, inner: Double, outer: Double)
    case lane(start: BattlePoint, end: BattlePoint, width: Double)
    case fan(start: BattlePoint, end: BattlePoint, nearWidth: Double, farWidth: Double)
    case safe(center: BattlePoint, radius: Double)

    func contains(_ point: BattlePoint) -> Bool {
        switch self {
        case .circle(let center, let radius), .safe(let center, let radius):
            return (point - center).length <= radius
        case .ring(let center, let inner, let outer):
            let distance = (point - center).length
            return (inner ... outer).contains(distance)
        case .lane(let start, let end, let width):
            return Self.stripContains(point, from: start, to: end, nearWidth: width, farWidth: width)
        case .fan(let start, let end, let nearWidth, let farWidth):
            return Self.stripContains(point, from: start, to: end, nearWidth: nearWidth, farWidth: farWidth)
        }
    }

    private static func stripContains(_ point: BattlePoint, from start: BattlePoint, to end: BattlePoint,
                                      nearWidth: Double, farWidth: Double) -> Bool {
        let line = end - start
        let distance = line.length
        guard distance > 0 else { return false }
        let axis = line * (1 / distance)
        let offset = point - start
        let along = offset.dot(axis)
        guard (0 ... distance).contains(along) else { return false }
        let width = nearWidth + (farWidth - nearWidth) * (along / distance)
        return abs(offset.dot(axis.perpendicular)) <= width / 2
    }

    var isSafe: Bool {
        if case .safe = self { return true }
        return false
    }
}

public struct Vector2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double = 0, y: Double = 0) {
        self.x = x
        self.y = y
    }

    public static let zero = Self()
}

public enum BattlePhase: String, Equatable, Sendable {
    case playing, choosingUpgrade, defeated, victory, withdrawn
}

public enum Upgrade: String, CaseIterable, Identifiable, Equatable, Codable, Sendable {
    case arsenal, capacitor, armor, servos, magnet, repair

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .arsenal: "Оружейный модуль"
        case .capacitor: "Конденсатор"
        case .armor: "Бронепластины"
        case .servos: "Привод"
        case .magnet: "Магнитный контур"
        case .repair: "Ремонтные наниты"
        }
    }

    public var summary: String {
        switch self {
        case .arsenal: "Следующая ступень стартового орудия."
        case .capacitor: "Быстрее стреляет и копит заряд овердрайва."
        case .armor: "Больше прочности и на единицу меньше урона за удар."
        case .servos: "Скорость движения +9%."
        case .magnet: "Радиус сбора +12."
        case .repair: "Восстанавливает 30% максимальной прочности."
        }
    }

    fileprivate var maxRank: Int {
        switch self {
        case .arsenal: 11
        case .capacitor: 6
        case .armor: 6
        case .servos: 5
        case .magnet: 6
        case .repair: .max
        }
    }
}

public enum PickupKind: String, Equatable, Sendable {
    case experience, scrap, repair, supply, trophy, attractor, emp, freeze
}

public enum ProjectileSide: Equatable, Sendable {
    case player, hostile
}

public enum TelegraphShape: Equatable, Sendable {
    case lane(start: Vector2, end: Vector2, width: Double)
    case fan(start: Vector2, end: Vector2, nearWidth: Double, farWidth: Double)
    case ring(center: Vector2, inner: Double, outer: Double)
    case circle(center: Vector2, radius: Double)
    case cross(center: Vector2, reach: Double, width: Double)
    case safe(center: Vector2, radius: Double)
}

public enum BattleTelegraphKind: String, Equatable, Sendable {
    case attack, hammerFissure, hammerBay, hotTrack, cryoField, waterBasin, brood, liveRail, web, support, gravityWell, shutter, airRaid
    case acid, coreRay, needle, detonation, repair, bossArrival
    case variantIce, variantAcid, variantShield, variantBlink, variantVolatile
    case hotSeam, hiveFire, hiveHatch
    case tunnelEaterAcid
    case hiveReaperSight
    case twinFlame, twinCryo, breakerStrike
}

public struct TelegraphState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let shape: TelegraphShape
    public let progress: Double
    public let isActive: Bool
    public let kind: BattleTelegraphKind
    /// Retained through the strike so its field can finish even if the
    /// emitter dies on the next step. It never changes the collision shape.
    public var vanguard: VanguardKind? = nil
    public var isEliteBurst: Bool = false
    /// Gameplay seconds remaining for an active field with a visible lifetime.
    public var activeTimeRemaining: Double? = nil
}

public enum EnemyAirRaidPose: String, Equatable, Sendable {
    case windup, strike
}

public enum EnemyChargerPose: Equatable, Sendable {
    case windup, dash, recovery
}

public struct ArachnaGaitPose: Equatable, Sendable {
    /// The authored walking phase in radians, measured from this actor's arrival.
    public let phase: Double
    public let weight: Double
    /// The ordinary pose faces the player even while strafing or backing away.
    public let heading: Double
    public let isFrozen: Bool
}

public struct EnemyState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: EnemyKind?
    public let boss: BossID?
    public let position: Vector2
    public let heading: Double
    public let health: Double
    public let maxHealth: Double
    public let radius: Double
    public let isVulnerable: Bool
    public let isGuarded: Bool
    public let isPhased: Bool
    public let elite: CampaignEliteStatus?
    public var airRaidPose: EnemyAirRaidPose? = nil
    public var serpentBody: SerpentBodyState? = nil
    public var variant: EnemyVariantState? = nil
    public var activeStatuses: Set<EnemyCombatStatus> = []
    public var arachnaGait: ArachnaGaitPose? = nil
    public var chargerPose: EnemyChargerPose? = nil
    public var workshopBoss: WorkshopBossPresentation? = nil
    public var vanguard: VanguardPose? = nil
    public var magneticCapture: MagneticCapture? = nil
}

public enum WorkshopBossRole: String, Equatable, Sendable {
    case twinLeader, twinPartner, breaker
}

public enum WorkshopTwinWeapon: Equatable, Sendable {
    case flame, cryo

    // Both the battle plan and the articulated model use this same local fitting.
    public var muzzleAcross: Double { self == .flame ? 26 : -23 }
    public var activeDuration: Double { self == .flame ? 0.72 : 0.50 }

    public func heatedFraction(range: Double, progress: Double) -> Double {
        guard self == .flame else { return 1 }
        return max(0,min(1,progress * activeDuration / FlameCurrent.flightTime(over:range)))
    }
    public var muzzleForward: Double { self == .flame ? 34 : 46 }
    public var muzzleHeight: Double { self == .flame ? 30 : 31 }
    public var telegraphKind: BattleTelegraphKind { self == .flame ? .twinFlame : .twinCryo }
}

public struct WorkshopBossPartPresentation: Identifiable, Equatable, Sendable {
    public let side: Int
    public let position: Vector2
    public let height: Double
    public let heading: Double
    public var id: Int { side }
    public var drive = BreakerDrive()
}

public struct WorkshopBossPresentation: Equatable, Sendable {
    public let role: WorkshopBossRole
    public let stage: BossPoseStage?
    public let progress: Double
    public let parts: [WorkshopBossPartPresentation]
    public var residualHeat: Double = 0

    public static func inspection(_ role: WorkshopBossRole) -> Self {
        Self(role:role,stage:nil,progress:0,parts:[])
    }
}

public struct ProjectileState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let side: ProjectileSide
    public let position: Vector2
    public let heading: Double
    public let radius: Double
    public let age: Double
    public let isOrbital: Bool
    public let isOverdriveOrbital: Bool
    public let weapon: WeaponID?
    public let slot: MountSlot?
    public let evolution: EvolutionID?
    public let altitude: Double
    public let style: WeaponProjectileStyle?
    public let launchOrigin: Vector2?
    public let chassisMechanic: ChassisMechanic?
    public let chassisEmitter: String?
    public var mountPort: WeaponMountPort? = nil
    public var triangleFlight: TriangleFlightPresentation? = nil
    public var sawFlight: SawFlightPresentation? = nil
    public var isSerpentVenom = false
    public var isVariantFrost = false
    public var weaponLink: WeaponLink? = nil
    public var hostileVisual: HostileProjectileVisual? = nil
    public var reaperScythe: ReaperScytheFlightState? = nil
    public var projectedAim: ProjectileAim? = nil
}

public struct SawFlightPresentation: Equatable, Sendable {
    public static let catchRadius = 20.0
    public let stage: Int
    public let speed: Double
    public let isReturning: Bool
}

public enum HostileProjectileVisual: String, Equatable, Sendable {
    case needle
    case coreShell = "core-shell"
    case coreFan = "core-fan"
    case lieutenantShell = "lieutenant-shell"
    case hiveShell = "hive-shell"
    case matriarchShell = "matriarch-shell"
    case reaperScythe = "reaper-scythe"
    case reaperWhirlShell = "reaper-whirl-shell"
}

public struct WebGlobFlightState: Identifiable, Equatable, Sendable {
    /// Also identifies the landing telegraph and the web that persists after contact with the ground.
    public let id: Int
    public let position: Vector2
    public let altitude: Double
    public let progress: Double
}

public struct CoreShieldLinkState: Identifiable, Equatable, Sendable {
    /// The ID of the live node supplying this link.
    public let id: Int
    public let hostID: Int
    public let hostPosition: Vector2
    public let nodePosition: Vector2
    public let hitFlashRemaining: Double
}

public struct PlayerShotState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let time: Double
    public let position: Vector2
    public let projectileOrigin: Vector2
    public let heading: Double
    public let weapon: WeaponID?
    public let slot: MountSlot?
}

public struct PickupState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: PickupKind
    public let position: Vector2
    public let isLargeTrophy: Bool
}

public struct BattleHUD: Equatable, Sendable {
    public let elapsed: Double
    public let health: Double
    public let maxHealth: Double
    public let experienceProgress: Double
    public let dashProgress: Double
    public let overdriveProgress: Double
    public let overdriveRemaining: Double
    public let fieldFreezeRemaining: Double
    public let level: Int
    public let scrap: Int
    public let kills: Int
    public let bossesDefeated: Int
    public let boss: BossID?
    public let bossHealth: Double
    public let bossVulnerable: Bool
    public let bossCue: BossActionCue?
    public let bossPhase: Int
    public let bossTransition: BossTransitionState?
    public var playerChilled = false
    public var patrolBonusReady = false
}

public struct BattleResult: Equatable, Sendable {
    public let phase: BattlePhase
    public let map: MapID
    public let robot: RobotID
    public let elapsed: Double
    public let kills: Int
    public let bossesDefeated: Int
    public let scrap: Int
    public let level: Int
    public let operation: OperationResult?
    public let relaysCaptured: Int
    public let abilityTrial: WorkshopAbilityTrialResult?
    public let finalTrophy: BattleTrophyReward?
    public let supplementalArena: SupplementalArenaResult?
    public let supplementalExpedition: SupplementalExpeditionResult?
    public let isPractice: Bool
    /// What defeated the final boss, before its edition, drive or trophy was fitted.
    public let winningBuild: LastCombatBuild?
    /// The settled build, including any rewards. This remains the profile archive.
    public let lastCombatBuild: LastCombatBuild?
    public let workshopBenchmarkMetrics: WorkshopBenchmarkMetrics?
    public let isQuickSortie: Bool

    public init(phase: BattlePhase, map: MapID, robot: RobotID, elapsed: Double, kills: Int, bossesDefeated: Int,
                scrap: Int, level: Int, operation: OperationResult? = nil, relaysCaptured: Int = 0,
                abilityTrial: WorkshopAbilityTrialResult? = nil, finalTrophy: BattleTrophyReward? = nil,
                supplementalArena: SupplementalArenaResult? = nil, supplementalExpedition: SupplementalExpeditionResult? = nil,
                isPractice: Bool = false, winningBuild: LastCombatBuild? = nil, lastCombatBuild: LastCombatBuild? = nil,
                workshopBenchmarkMetrics: WorkshopBenchmarkMetrics? = nil, isQuickSortie: Bool = false) {
        self.phase = phase
        self.map = map
        self.robot = robot
        self.elapsed = elapsed
        self.kills = kills
        self.bossesDefeated = bossesDefeated
        self.scrap = scrap
        self.level = level
        self.operation = operation
        self.relaysCaptured = relaysCaptured
        self.abilityTrial = abilityTrial
        self.finalTrophy = finalTrophy
        self.supplementalArena = supplementalArena
        self.supplementalExpedition = supplementalExpedition
        self.isPractice = isPractice || abilityTrial != nil || supplementalArena != nil || workshopBenchmarkMetrics != nil
        self.winningBuild = winningBuild
        self.lastCombatBuild = lastCombatBuild
        self.workshopBenchmarkMetrics = workshopBenchmarkMetrics
        self.isQuickSortie = isQuickSortie
    }

    public var isVictory: Bool { phase == .victory }
    public var scheduledBossCount: Int { isQuickSortie ? BattleConfiguration.quickSortieBosses.count : map.data.bosses.count }
}

public enum BattleVisualEventKind: Equatable, Sendable {
    case playerHit, enemyBreak, bossBreak
    case hiveBayOpened, hiveBayLaunch, rustHiveBayDeparture
    case matriarchTakeoff, matriarchLand
    case dockkeeperShutterCharge, dockkeeperShutterClose
    case reaperSwing, reaperDash
    case wardenPulseCharge, wardenPulseFire
    case hiveSpiderTetherAttached, hiveSpiderTetherBroken
    case tunnelEaterLunge
    case hiveCoreNodeBreak
}

public struct BossBreakPresentation: Equatable, Sendable {
    /// The actor whose last painted mesh supplies the fragments.
    public let actorID: Int
    public let boss: BossID
    /// The boss actor for a Serpent link or the second body in a workshop duel.
    public let parentID: Int?
}

public struct BattleVisualEvent: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: BattleVisualEventKind
    public let time: Double
    public let position: Vector2
    public let heading: Double
    public let radius: Double
    /// Vertical offset from the projected ground position in art points.
    public var altitude = 0.0
    public let bossBreak: BossBreakPresentation?
}

public enum BossPoseStage: String, Equatable, Sendable {
    case wind, active, recover
}

public enum BossPoseVariant: String, Equatable, Sendable {
    case bays, fissures, strike, launch, hiveHatches, hiveSpiral, hiveVolley
    case matriarchLeap, colonySpiderLeap, dockkeeperShutters, dockkeeperSignature
    case tunnelEaterLunge
}

public enum ArachnaCombatAction: Equatable, Sendable {
    case leap, web, brood, strike
}

public struct SluiceCombatPose: Equatable, Sendable {
    public let heading: Double
    public let pressure: Double
    public let exposure: Double
    /// The fading flow pulse, zero during its warning and absent when the two lanes are down.
    public let flowPulse: Double?
}

public struct HiveCarrierPose: Equatable, Sendable {
    public let rotation: Double
    public let opening: Double
    public let fire: Double
    public let exposure: Double
    public let isLaunching: Bool
    public let baysLocked: Bool
}

public struct BossPoseState: Equatable, Sendable {
    public let boss: BossID
    public let stage: BossPoseStage
    public let progress: Double
    public let variant: BossPoseVariant?
    public var lift: Double = 0
    public var dockkeeperShutterSide: DockkeeperShutterSide? = nil
    public var arachnaAction: ArachnaCombatAction? = nil
    public var serpentUsesLunge = false
    /// The Warden turret's attack heading in radians.
    public var wardenAim: Double? = nil
    public var wardenOpening = 0.0
    public var sluice: SluiceCombatPose? = nil
    public var dockkeeperBody: DockkeeperBodyPose? = nil
}

public enum DockkeeperShutterSide: String, CaseIterable, Equatable, Sendable {
    case left, right
}

public struct DockkeeperBodyPose: Equatable, Sendable {
    /// Arena side of the signaled hoist. The Rust hook can retract while both hoists are inactive.
    public let side: DockkeeperShutterSide?
    public let pressure: Double
    public let isClosed: Bool
    public let exposure: Double
}

public enum DockkeeperShutterState: Equatable, Sendable {
    case open, warning, closed
}

public struct DockkeeperShutterLaneState: Identifiable, Equatable, Sendable {
    public var id: DockkeeperShutterSide { side }
    public let side: DockkeeperShutterSide
    public let center: Vector2
    public let halfWidth: Double
    public let halfDepth: Double
    public let state: DockkeeperShutterState
    public let progress: Double
}

public struct DockkeeperShutterPresentation: Equatable, Sendable {
    public let lanes: [DockkeeperShutterLaneState]
    public let activeSide: DockkeeperShutterSide
    /// Warning progress, or release progress during the last part of the closed stage.
    public let poseProgress: Double
}

public enum ReaperPoseKind: String, Equatable, Sendable {
    case walk, throwScythes, wind, dash, whirl, brake, signatureRecovery
}

public enum ReaperPoseSector: String, Equatable, Sendable {
    case neon, orbit, hive, foundry
}

public enum ReaperScytheSide: Int, CaseIterable, Sendable {
    case negativeX = -1
    case positiveX = 1
}

public struct ReaperScytheFlightState: Equatable, Sendable {
    public let ownerID: Int
    public let side: ReaperScytheSide
    /// Progress of the entire flight, including the second loop when present.
    public let progress: Double
    public let duration: Double
}

public struct ReaperPoseState: Equatable, Sendable {
    public let actorID: Int
    public let sector: ReaperPoseSector
    public let kind: ReaperPoseKind
    public let heading: Double
    /// Add to the native heading to obtain the model's facing angle.
    public let spin: Double
    public let progress: Double
    public let awayScythes: Set<ReaperScytheSide>
    public var scythesAway: Bool { !awayScythes.isEmpty }
}

public typealias OrbitReaperPoseKind = ReaperPoseKind
public typealias OrbitReaperPoseState = ReaperPoseState

public struct OrbitReaperDashGhost: Identifiable, Equatable, Sendable {
    public let id: Int
    public let position: Vector2
    public let radius: Double
    public let heading: Double
}

public struct OrbitWardenPulseState: Equatable, Sendable {
    public let actorID: Int
    public let chassisHeading: Double
    public let turretHeading: Double
    public let lensCharge: Double
    public let opening: Double
    public let stage: BossPoseStage
    public let progress: Double
    public let portGround: Vector2
    /// Height of the source model's emitter, scaled to the current boss radius.
    public let portHeight: Double
}

public struct OrbitWardenBeamState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let actorID: Int
    public let origin: Vector2
    public let end: Vector2
    public let portHeight: Double
    public let heading: Double
    public let width: Double
    public var progress = 0.0
}

public struct HiveSpiderTetherState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let ownerID: Int
    public let anchor: Vector2
    public let attachedAt: Double
    public let slackRadius: Double
}

public struct HiveSerpentOutletState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let ownerID: Int
    public let center: Vector2
    public let radius: Double
    public let progress: Double
    public let isActive: Bool
}

public struct HiveSerpentDrainTrail: Identifiable, Equatable, Sendable {
    public let id: Int
    public let origin: Vector2
    public let drainedExperience: Double
}

public struct HiveSerpentDrainPulse: Identifiable, Equatable, Sendable {
    public let id: Int
    public let ownerID: Int
    public let anchor: Vector2
    public let radius: Double
    public let bossPosition: Vector2
    public let bossRadius: Double
    public let trails: [HiveSerpentDrainTrail]
    public let drainedExperience: Double
    public let healed: Double
    public let startedAt: Double
    public let trailDuration = 0.18
    public let ringDuration = 0.35
}

public struct HiveBroodCullImpact: Identifiable, Equatable, Sendable {
    public let id: Int
    public let position: Vector2
    public let radius: Double
}

public struct HiveBroodCullPulse: Identifiable, Equatable, Sendable {
    public let id: Int
    public let center: Vector2
    public let radius: Double
    public let impacts: [HiveBroodCullImpact]
    public let startedAt: Double
    public let textDuration = 0.8
}

public struct HiveCorePoseState: Equatable, Sendable {
    public let actorID: Int
    public let phase: Int
    public let vent: Double
    public let modelTime: Double
    public let rotation: Double
    public let eyeHeading: Double
    public let armorGap: Double
    public let laserOn: Bool
}

public struct HiveCoreSweepRayState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let origin: Vector2
    public let end: Vector2
}

public struct HiveCoreSweepState: Equatable, Sendable {
    public let ownerID: Int
    public let rays: [HiveCoreSweepRayState]
    public let opticalWidth: Double
    public let collisionWidth: Double
}

public struct HiveCoreShieldHaloState: Equatable, Sendable {
    public let ownerID: Int
    public let center: Vector2
    public let radius: Double
    public let nodeIDs: [Int]
}

public struct BattleSnapshot: Equatable, Sendable {
    public let phase: BattlePhase
    public let isPractice: Bool
    public let isQuickSortie: Bool
    /// Ordered kills from this run, including those before a checkpoint replay.
    public let defeatedBossIDs: [BossID]
    public let visualTime: Double
    public let hud: BattleHUD
    public let playerPosition: Vector2
    public let playerHeading: Double
    public let playerOrientation: PlayerOrientation
    public let playerRadius: Double
    public let playerShot: PlayerShotState?
    public let enemies: [EnemyState]
    public let fieldCaches: [CampaignCacheState]
    public let projectiles: [ProjectileState]
    public let pickups: [PickupState]
    public let telegraphs: [TelegraphState]
    public let webGlobFlights: [WebGlobFlightState]
    public let coreShieldLinks: [CoreShieldLinkState]
    public let hazards: [BattleHazardState]
    public let obstacles: [BattleObstacleState]
    public let campaignRoute: CampaignRouteSnapshot?
    public let upgradeChoices: [Upgrade]
    public let loadout: RobotLoadout?
    public let armoryChoices: [ArmoryChoice]
    public let banishedArmoryChoiceKeys: Set<String>
    public let buildGoal: BuildGoalProgress?
    public let campaignProtocol: CampaignProtocol?
    public let campaignProtocolRepairUsed: Bool
    public let campaignProtocolPulseRemaining: Double
    public let catalystRanks: [WeaponCatalyst: Int]
    public let chassis: ChassisBuild?
    public let hammerSalvageOrigin: Vector2?
    public var hammerSalvagePending: Bool { hammerSalvageOrigin != nil }
    public let hammerCracks: [HammerCrackState]
    public let snakeSalvageOrigin: Vector2?
    public var snakeSalvagePending: Bool { snakeSalvageOrigin != nil }
    public let spiderSalvageOrigin: Vector2?
    public var spiderSalvagePending: Bool { spiderSalvageOrigin != nil }
    public var bossSalvagePending: Bool { hammerSalvagePending || snakeSalvagePending || spiderSalvagePending }
    public let spiderDriveWeb: SpiderDriveWeb?
    public let snakeDriveStrike: SnakeDriveStrike?
    public let chassisAssembly: ChassisAssembly?
    public let chassisAssemblyCommit: ChassisAssemblyCommit?
    public let discoveredChassisAssemblies: Set<String>
    public let choosingChassisPart: ChassisPart?
    public internal(set) var evolutionGuide: EvolutionGuide? = nil
    public internal(set) var evolutionReward: EvolutionReward? = nil
    public internal(set) var choosingRewardBranch = false
    public internal(set) var evolutionPose: EvolutionPose? = nil
    public let goldTrophies: Int
    public let rerollsRemaining: Int
    public let banishesRemaining: Int
    public let canRerollArmoryChoices: Bool
    public let banishableArmoryChoices: [ArmoryChoice]
    public let weaponEffects: [WeaponEffectState]
    public let naniteSwarms: [NaniteSwarm]
    public var naniteSwarm: NaniteSwarm? { naniteSwarms.first }
    public let siegeAims: [SiegeAimCue]
    public var siegeAim: SiegeAimCue? { siegeAims.first }
    public let rocketAudioPulses: [RocketAudioPulse]
    public let skyguardTargetLock: SkyguardTargetLock?
    public let weaponMountSignals: [WeaponMountSignal]
    public let rotaryAngles: [MountSlot: Double]
    public let mountSwivels: [MountSlot: Double]
    public let weaponCycles: [WeaponCycleReadout]
    public let mountEvolutionPlans: [MountSlot: EvolutionID]
    /// Family view used by the catalog, focused on the nearest unfinished mount.
    public var evolutionPlans: [WeaponID: EvolutionID] {
        var result: [WeaponID: EvolutionID] = [:]
        for (slot, plan) in mountEvolutionPlans where loadout?.nextMount(for: plan.definition.weapon)?.slot == slot {
            result[plan.definition.weapon] = plan
        }
        return result
    }
    public let weaponLinkPulses: [WeaponLinkPulse]
    public let statusReactions: [StatusReactionPulse]
    public let discoveredStatusReactions: Set<StatusReaction>
    public let prototypeOverdriveEffects: [PrototypeOverdriveVisual]
    public let chassisEffects: [ChassisEffectState]
    public let chassisGuns: [ChassisGunPose]
    public let chassisAllies: [ChassisAllyState]
    public let chassisLift: Double
    public let chassisBraceProgress: Double
    public let spiderGait: SpiderGaitPose?
    public let spiderLeap: SpiderLeapPose?
    public let phaseBlinkSplit: PhaseBlinkSplit?
    public let dashAfterimages: [PlayerDashAfterimage]
    public let dashLaunchPoint: Vector2?
    public let editionEvents: [CampaignEditionEvent]
    public let editionFinds: [CampaignEditionFind]
    public let editionReserve: CampaignEditionReserve?
    public let editionComparison: CampaignEditionComparison?
    public let editionSettlement: CampaignEditionSettlement?
    public let operation: OperationProgress?
    public let operationTrophy: BattleTrophyReceipt?
    public let expeditionTrophy: BattleTrophyReceipt?
    public let abilityTrial: WorkshopAbilityTrialResult?
    public let relay: CampaignRelayState?
    public let relaySurgeRemaining: Double
    public let result: BattleResult?
    public let isDashing: Bool
    public let dashCharges: Int
    public let dashCapacity: Int
    public let isDashPoseActive: Bool
    public let dashHeading: Double
    public let dashProgress: Double
    public let isOverdriven: Bool
    public let overdriveTransitionElapsed: Double?
    public let overdrivePoseProgress: Double
    public let bossPose: BossPoseState?
    public let orbitHiveRotation: Double?
    public let hiveBroodRotation: Double?
    public let hiveCarrierPose: HiveCarrierPose?
    public let dockkeeperShutters: DockkeeperShutterPresentation?
    public let reaperPose: ReaperPoseState?
    public var orbitReaperPose: OrbitReaperPoseState? { reaperPose?.sector == .orbit ? reaperPose : nil }
    public let orbitReaperDashGhosts: [OrbitReaperDashGhost]
    public var hiveReaperPose: OrbitReaperPoseState? { reaperPose?.sector == .hive ? reaperPose : nil }
    public let hiveReaperDashGhosts: [OrbitReaperDashGhost]
    public let orbitWardenPulse: OrbitWardenPulseState?
    public let orbitWardenBeam: OrbitWardenBeamState?
    public let hiveSpiderTether: HiveSpiderTetherState?
    public let hiveSerpentOutlet: HiveSerpentOutletState?
    public let hiveSerpentDrainPulse: HiveSerpentDrainPulse?
    public let hiveBroodCullPulse: HiveBroodCullPulse?
    public let hiveCorePose: HiveCorePoseState?
    public let hiveCoreSweep: HiveCoreSweepState?
    public let hiveCoreShieldHalo: HiveCoreShieldHaloState?
    public let visualEvents: [BattleVisualEvent]
    public let supplementalArena: SupplementalArenaSnapshot?
    public let supplementalExpedition: SupplementalExpeditionProgress?
    public let supplementalExpeditionWorld: SupplementalExpeditionWorldSnapshot?
}

public struct BattleConfiguration: Codable, Sendable {
    public static let quickSortieDuration: Double = 420
    public static let quickSortieBosses: [BossID] = [.hammer, .warden, .hive]
    public static let quickSortieArrivals: [Double] = [85, 187, 290]

    let bossTimeScale: Double
    let bossHealthScale: Double
    let waveIntervalScale: Double
    let restBetweenBosses: Double
    let quickSortieEnabled: Bool
    let offersHammerSalvage: Bool
    let offersSnakeSalvage: Bool
    let hybridTechniques: Bool?
    // Absent in older checkpoint rules and fixed-seed friend challenges.
    let earnedFirstUpgrade: Bool?
    // Checkpoints replay player inputs. An absent key must keep the original
    // movement and reward rules for the entire resumed run, including re-saves.
    public var uses074Rules: Bool?
    /// Nil for checkpoints predating the field recipes, and for fixed-rule trials.
    public private(set) var evolutionRules: Bool?
    // Absent in checkpoints written before the spider reward was introduced.
    private let spiderSalvageEnabled: Bool?
    var offersSpiderSalvage: Bool { spiderSalvageEnabled == true }
    // Absent in older journals and fixed friend trials. Do not silently change a replay.
    let patrols: Bool?
    // Version the geometry of the entrance too: a link is a real collider
    // and may absorb a shot. Old checkpoint input journals must not move it.
    private(set) var coiledSerpent: Bool?
    private(set) var friendChallengeRules: Int?

    public static var friendChallenge: Self {
        var rules = Self()
        rules.friendChallengeRules = WorkshopFriendChallenge.rulesVersion
        rules.uses074Rules = nil
        rules.coiledSerpent = nil
        return rules
    }

    public init(bossTimeScale: Double = 1, bossHealthScale: Double = 1, waveIntervalScale: Double = 1,
                restBetweenBosses: Double = 12, quickSortie: Bool = false,
                offersHammerSalvage: Bool = false, offersSnakeSalvage: Bool = false,
                offersSpiderSalvage: Bool = false, hybridTechniques: Bool? = nil,
                earnedFirstUpgrade: Bool = false, evolutionRules: Bool = false, patrols: Bool = false) {
        self.bossTimeScale = Self.finiteScale(bossTimeScale)
        self.bossHealthScale = Self.finiteScale(bossHealthScale)
        self.waveIntervalScale = Self.finiteScale(waveIntervalScale)
        self.restBetweenBosses = restBetweenBosses.isFinite ? max(0, restBetweenBosses) : 12
        self.quickSortieEnabled = quickSortie
        self.offersHammerSalvage = offersHammerSalvage
        self.offersSnakeSalvage = offersSnakeSalvage
        self.hybridTechniques = hybridTechniques
        self.earnedFirstUpgrade = earnedFirstUpgrade ? true : nil
        self.uses074Rules = true
        self.coiledSerpent = true
        self.evolutionRules = evolutionRules ? true : nil
        self.patrols = patrols ? true : nil
        self.spiderSalvageEnabled = offersSpiderSalvage ? true : nil
    }

    private static func finiteScale(_ value: Double) -> Double {
        value.isFinite && value > 0 ? value : 1
    }
}

private extension Vector2 {
    var point: BattlePoint { BattlePoint(x: x, y: y) }
}

extension BattlePoint {
    var vector: Vector2 { Vector2(x: x, y: y) }

    func contained(in extent: Double) -> Self {
        Self(x: max(-extent, min(x, extent)), y: max(-extent, min(y, extent)))
    }
}

private extension AttackShape {
    var rendered: TelegraphShape {
        switch self {
        case .circle(let center, let radius): .circle(center: center.vector, radius: radius)
        case .ring(let center, let inner, let outer): .ring(center: center.vector, inner: inner, outer: outer)
        case .lane(let start, let end, let width): .lane(start: start.vector, end: end.vector, width: width)
        case .fan(let start, let end, let nearWidth, let farWidth):
            .fan(start: start.vector, end: end.vector, nearWidth: nearWidth, farWidth: farWidth)
        case .safe(let center, let radius): .safe(center: center.vector, radius: radius)
        }
    }
}

struct Unit {
    let id: Int
    let kind: EnemyKind?
    let boss: BossID?
    let maxHealth: Double
    let speed: Double
    var radius: Double
    let damage: Double
    var position: BattlePoint
    var heading: Double = 0
    var health: Double
    var shotCooldown: Double
    var workshopPartnerOf: Int? = nil
    var needleTarget: BattlePoint?
    var kamikazeRemaining: Double?
    var supportCooldown = 0.0
    var shieldedUntil = 0.0
    var lastDroneHit = -Double.infinity
    var lastSwarmHit = -Double.infinity
    var contactCooldown = 0.0
    var stun = 0.0
    var slow = 0.0
    var slowUntil = 0.0
    var frost = 0.0
    var freezeUntil = 0.0
    var brittle = false
    var corrosion = 0.0
    var corrosionUntil = 0.0
    var chilledUntil = 0.0
    var shockUntil = 0.0
    var lastStatusHitAt = -Double.infinity
    var impulse = BattlePoint.zero
    var burn: WeaponBurn?
    var charge: ChargerAttack?
    var egg: CryoEgg?
    var hatchAt = Double.infinity
    var phaseUntil = 0.0
    var fenceHitAt = 0.0
    var raidLaunchPhase = 0
    var isRaidLeader = false
    var waveRushUntil = 0.0
    var waveRushDirection = BattlePoint.zero
    var coreShieldStarted = false
    var coreShieldActive = false
    var coreShieldDeploying = false
    var coreAngle = 0.0
    var coreNodeBreakEmitted = false
    var coreNodeHitFlashUntil = 0.0
    var hiveCoreRotation = 0.0
    var arachnaAnimationAge = 0.0
    var arachnaWalkWeight = 0.0
    var nextCoreFan = 0.0
    var expeditionExperienceMultiplier = 1.0
    var hiveHost: Int?
    var neonWardenOwner: Int?
    var campaignReaperWhirl = CampaignReaperWhirl()
    var tunnelEaterAcidCooldown = 0.0
    var eatenExperience = 0.0
    var eaterFeeding = EaterFeeding()
    var bornAt = 0.0
    var nextBroodElite = Double.infinity
    var nestCapacity = 0
    var isFieldCache = false
    var fieldElite: CampaignEliteRuntime?
    var variant: EnemyVariantRuntime?
    var vanguard: VanguardDrive?
    var serpentJoint: SerpentJoint?
    var serpentHitAfter: [SerpentDamageSource: Double] = [:]

    var healthFraction: Double { max(0, health) / maxHealth }
    var isBossActor: Bool { boss != nil || workshopPartnerOf != nil }
    var isBossPart: Bool { isBossActor || serpentJoint != nil }
    // The charger's telegraph uses the narrower contact circle of its dash.
    var contactRadius: Double { radius + Battle.playerRadius * (kind == .charger ? 0.8 : 1) }

    func bodyReach(padding: Double) -> Double {
        // A marked charge or a primed swarm keeps its original threat boundary.
        contactRadius + (kind == .charger || kind == .swarm ? 0 : padding)
    }

    func movementSpeed(at time: Double, baseSpeed: Double? = nil) -> Double {
        (baseSpeed ?? speed) * (time < slowUntil ? 1 - slow : 1) * (fieldElite?.speedMultiplier ?? 1)
    }
}

struct Shot {
    let id: Int
    let side: ProjectileSide
    var velocity: BattlePoint
    let radius: Double
    let damage: Double
    var position: BattlePoint
    var remaining: Double
    var hitsLeft: Int
    var struck = [Int]()
    var age = 0.0
    var armory: WeaponFlight?
    var chassis: ChassisFlight?
    var guardable = false
    var serpentVenom = false
    var variantFrost = false
    var hostileVisual: HostileProjectileVisual? = nil
    var supplementalScythe: SupplementalScythe?

    var rendered: ProjectileState {
        let saw = armory.flatMap { flight in
            flight.style == .disc ? SawFlightPresentation(stage: flight.mount.stage, speed: flight.speed,
                                                           isReturning: flight.returning) : nil
        }
        return ProjectileState(id: id, side: side, position: position.vector, heading: armory?.triangle?.heading ?? velocity.direction, radius: radius,
                        age: age, isOrbital: false, isOverdriveOrbital: false, weapon: armory?.mount.weapon,
                        slot: armory?.mount.slot, evolution: armory?.mount.evolution, altitude: armory?.altitude ?? 0,
                        style: armory?.style ?? chassis?.style, launchOrigin: armory?.launch?.vector ?? chassis?.launch.vector,
                        chassisMechanic: chassis?.mechanic, chassisEmitter: chassis?.emitter, mountPort: armory?.mountPort,
                        triangleFlight: armory?.triangle?.presentation(at: position), sawFlight: saw, isSerpentVenom: serpentVenom,
                        isVariantFrost: variantFrost, weaponLink: armory?.link, hostileVisual: hostileVisual,
                        reaperScythe: supplementalScythe?.presentation, projectedAim: armory?.projectedAim)
    }
}

struct Loot {
    let id: Int
    let kind: PickupKind
    var value: Double
    var position: BattlePoint
    var pulled = false
    var supply: CampaignSupplyKind?
    var sectorScaledScrap = false
    var isLargeTrophy = false
}

private struct Warning {
    let id: Int
    let shape: AttackShape
    var kind = BattleTelegraphKind.attack
}

private struct LingeringSeam {
    let warning: Warning
    let damage: Double
    var remaining: Double
    var nextHit = 0.45
    var slow = 0.0
    var pull = 0.0
}

struct ChargerAttack {
    static let windupDuration = 0.70
    static let dashEnd = 1.20
    static let recoveryEnd = 1.80
    static let dashSpeed = 430.0

    let started: Double
    var heading: Double
    var recoveryUntil: Double?

    func pose(at time: Double) -> EnemyChargerPose? {
        if let recoveryUntil { return time < recoveryUntil ? .recovery : nil }
        let elapsed = time - started
        if elapsed < Self.windupDuration { return .windup }
        if elapsed < Self.dashEnd { return .dash }
        if elapsed < Self.recoveryEnd { return .recovery }
        return nil
    }
}

private enum HammerMove {
    case charge, bays, fissures

    var next: Self {
        switch self {
        case .charge: .bays
        case .bays: .fissures
        case .fissures: .charge
        }
    }
}

private struct HammerAttack {
    static let fissureInterval = 0.24
    static let fissureImpact = 0.20

    let move: HammerMove
    var followUp = false
    var isSecondCharge = false
    var speed = 0.0
    var completedCharge = false
    var nextTrailDistance = 0.0
    var nextFissure = 0
}

private struct BossAttack {
    let boss: BossID
    let phase: Int
    var warningDuration: Double
    var activeDuration: Double
    var recoveryDuration: Double
    let source: BattlePoint
    let direction: BattlePoint
    let reach: Double
    let target: BattlePoint
    var warnings: [Warning]
    var time: Double = 0
    var motionTime = 0.0
    var fired = false
    var madeContact = false
    var safetyBonus = false
    var pullRemaining = 0.0
    var hammer: HammerAttack?
    var signature: BossSignature?
    var cryoStandardMove: CryoBaselineMove?
    var cryoBaseline: CryoBaselineAttack?
    var hiveCoreSweepClock: HiveCoreSweepClock?
    var recoveryDamage: Double?
    var recoveryTitle: String?
    var reaperBrakeSpin = 0.0
    var orbitWardenChassisHeading: Double?
    var workshopPattern: WorkshopBossPattern?
    var workshopWarningIDs: [Int] = []
    var workshopHits: Set<Int> = []

    var recovering: Bool { cryoBaseline?.isVulnerable ?? (time >= warningDuration + activeDuration) }
    var complete: Bool { cryoBaseline?.isComplete ?? (time >= warningDuration + activeDuration + recoveryDuration) }
    var hasOpening: Bool {
        if workshopPattern?.exposesBreakerDrive(at: time) == true { return true }
        if signature?.rustMove == .hiveBays { return time >= warningDuration && !recovering }
        return recovering && !complete
    }
    var activeProgress: Double { min(1, max(0, (time - warningDuration) / activeDuration)) }
    var movementProgress: Double { activeDuration > 0 ? min(1, motionTime / activeDuration) : 1 }

    mutating func advance(_ dt: Double, movementScale: Double) {
        let previous = time
        time += dt
        let motionDelta = max(0, time - max(previous, warningDuration))
        motionTime += motionDelta * movementScale
        if (hammer?.move == .charge && hammer?.completedCharge != true) || signature?.rustMove == .hiveCharge {
            activeDuration += motionDelta * (1 - movementScale)
        }
    }

    var warningProgress: Double { hiveCoreSweepClock?.warningProgress ?? min(1, time / warningDuration) }
    var hasExpiredSweepWarning: Bool { !fired && hiveCoreSweepClock?.warningProgress == 1 }

    var leapTarget: BattlePoint? {
        guard signature?.campaignFollowUp == .leap, case .circle(let target, _) = warnings.first?.shape else { return nil }
        return target
    }

    func usesArachnaLeapPresentation(on map: MapID) -> Bool {
        (map == .orbit || map == .hive) && boss == .arachna && signature?.campaignFollowUp == .leap
    }

    func isTunnelEaterLunge(on map: MapID) -> Bool {
        map == .hive && boss == .serpent && signature?.campaignFollowUp == .lunge
    }

    func isOrbitDockkeeperShutters(on map: MapID) -> Bool {
        map == .orbit && boss == .dockkeeper && signature?.campaignFollowUp == .shutters
    }

    func hiveSerpentOutlet(for actor: Unit, on map: MapID) -> HiveSerpentOutletState? {
        guard map == .hive, boss == .serpent, actor.boss == boss, !recovering,
              let signature, signature.campaignFollowUp == nil, signature.rustMove == nil, signature.beat == 1,
              let warning = warnings.first, case .circle(let center, let radius) = warning.shape else { return nil }
        return HiveSerpentOutletState(id: warning.id, ownerID: actor.id, center: center.vector, radius: radius,
                                      progress: fired ? activeProgress : warningProgress, isActive: fired)
    }

    func isCampaignReaperRoutine(on map: MapID) -> Bool {
        (map == .orbit || map == .hive) && boss == .reaper && signature?.campaignFollowUp != nil
    }

    func reaperWhirlSpin(on map: MapID, at battleTime: Double) -> Double {
        let elapsed = isCampaignReaperRoutine(on: map) ? battleTime : max(0, time - warningDuration)
        return elapsed * CampaignBossFollowUps.reaperWhirlSpinRate
    }

    var isOrbitWardenPulse: Bool { orbitWardenChassisHeading != nil }

    var wardenAim: Double? {
        guard boss == .warden, !complete else { return nil }
        if signature?.frontGuard != true {
            for warning in warnings {
                if case .lane(let origin, let end, _) = warning.shape {
                    return (end - origin).normalized(or: direction).direction
                }
            }
        }
        return direction.direction
    }

    var wardenOpening: Double {
        boss == .warden && recovering ? Self.driveExposure(at: recoveryProgress) : 0
    }

    func sluicePose(for pose: BossPoseState) -> SluiceCombatPose? {
        guard boss == .sluice, !complete else { return nil }
        let pressure: Double
        if let cryoBaseline {
            pressure = cryoBaseline.sluicePressure
        } else {
            pressure = switch pose.stage {
            case .wind: 0.6 * pose.progress
            case .active: 0.6
            case .recover: 0
            }
        }
        let exposure = pose.stage == .recover ? Self.driveExposure(at: pose.progress) : 0
        return SluiceCombatPose(heading: cryoBaseline?.heading ?? direction.direction, pressure: pressure,
                                 exposure: exposure, flowPulse: cryoBaseline?.sluiceFlowPulse)
    }

    private static func driveExposure(at progress: Double) -> Double {
        let open = min(1, progress / 0.19)
        let close = min(1, max(0, (progress - 0.78) / 0.22))
        return (1 - pow(1 - open, 3)) * (1 - easeInOutCubic(close))
    }

    private static func easeInOutCubic(_ progress: Double) -> Double {
        progress < 0.5 ? 4 * progress * progress * progress : 1 - pow(-2 * progress + 2, 3) / 2
    }

    func dockkeeperBodyPose(for pose: BossPoseState) -> DockkeeperBodyPose? {
        guard boss == .dockkeeper, !complete, let signature else { return nil }
        if pose.stage == .recover {
            let recoveryTime = max(0, time - warningDuration - activeDuration)
            let hook = signature.rustMove == .hook ? 0.7 * pow(max(0, 1 - recoveryTime / 0.38), 3) : 0
            return DockkeeperBodyPose(side: nil, pressure: hook, isClosed: false, exposure: Self.driveExposure(at: pose.progress))
        }

        let closed = pose.stage == .active
        if let pair = signature.dockkeeperShutterPair {
            let remaining = max(0, warningDuration + activeDuration - time)
            let reopening = 1 - min(1, remaining / RustBossCombat.shutterReopenDuration)
            let pressure = closed ? 1 - Self.easeInOutCubic(reopening) : 0.22 * pow(pose.progress, 3)
            return DockkeeperBodyPose(side: pair.activeSide(at: signature.beat), pressure: pressure, isClosed: closed, exposure: 0)
        }

        let side: DockkeeperShutterSide = signature.beat.isMultiple(of: 2) ? .left : .right
        return DockkeeperBodyPose(side: side, pressure: closed ? 1 : 0.52 * pose.progress, isClosed: closed, exposure: 0)
    }

    func hiveCarrierPose(rotation: Double, flare: Double) -> HiveCarrierPose {
        let move = signature?.rustMove
        let baysLocked = move == .hiveBays
        let isSignature = move == nil || move == .hiveGrid
        let marks = signature.map { $0.beats[$0.beat] } ?? []
        let usesBayPose = baysLocked || (isSignature && marks.contains { $0.reinforcement != nil })
        let launch = usesBayPose && fired && !recovering
        let exposure = isSignature && recovering ? Self.driveExposure(at: recoveryProgress) : 0
        let hinge: Double = if baysLocked && recovering {
            1 - Self.easeInOutCubic(recoveryProgress)
        } else if usesBayPose && !recovering {
            fired ? 1 : 1 - pow(1 - warningProgress, 3)
        } else { 0 }
        let warning = isSignature && !recovering ? 0.65 * warningProgress : 0
        let fire = move == .hiveSpiral && fired && !recovering ? 1 : max(warning, flare)
        return HiveCarrierPose(rotation: rotation, opening: max(hinge, exposure), fire: fire,
                               exposure: exposure, isLaunching: launch, baysLocked: baysLocked)
    }

    func orbitWardenPulseState(for actor: Unit) -> OrbitWardenPulseState? {
        guard actor.boss == .warden, let chassisHeading = orbitWardenChassisHeading, !complete,
              case .lane(let origin, let end, _) = warnings.first?.shape else { return nil }
        let stage: BossPoseStage = recovering ? .recover : fired ? .active : .wind
        let progress = recovering ? recoveryProgress : fired ? activeProgress : warningProgress
        let charge = recovering ? 0 : fired ? 1 : progress
        return OrbitWardenPulseState(actorID: actor.id, chassisHeading: chassisHeading,
                                     turretHeading: (end - origin).direction, lensCharge: charge, opening: wardenOpening,
                                     stage: stage, progress: progress, portGround: origin.vector,
                                     portHeight: RustBossCombat.orbitWardenPortHeight(for: actor.radius))
    }

    var recoveryProgress: Double {
        recoveryDuration > 0 ? min(1, max(0, (time - warningDuration - activeDuration) / recoveryDuration)) : 1
    }

    func dockkeeperPresentation(on map: MapID) -> DockkeeperShutterPresentation? {
        guard isOrbitDockkeeperShutters(on: map), !recovering, let signature,
              let pair = signature.dockkeeperShutterPair else { return nil }
        let activeSide = pair.activeSide(at: signature.beat)
        let countdown = fired ? 0 : warningProgress
        let remaining = max(0, warningDuration + activeDuration - time)
        let poseProgress = fired ? 1 - min(1, remaining / RustBossCombat.shutterReopenDuration) : countdown
        let lanes = DockkeeperShutterSide.allCases.map { side in
            DockkeeperShutterLaneState(side: side, center: pair.center(on: side).vector,
                                      halfWidth: RustBossCombat.shutterHalfWidth, halfDepth: RustBossCombat.shutterHalfDepth,
                                      state: side == activeSide ? (fired ? .closed : .warning) : .open,
                                      progress: side == activeSide ? countdown : 0)
        }
        return DockkeeperShutterPresentation(lanes: lanes, activeSide: activeSide, poseProgress: poseProgress)
    }

    func pose(on map: MapID) -> BossPoseState {
        if let frame = workshopPattern?.frame(at: time) {
            return BossPoseState(boss: boss, stage: frame.isActive ? .active : .wind, progress: frame.progress, variant: nil)
        }
        let signatureMarks = signature.map { $0.beats[$0.beat] } ?? []
        let action = arachnaAction(on: map, marks: signatureMarks)
        if let cryoBaseline {
            let frame = cryoBaseline.presentation
            return BossPoseState(boss: boss, stage: frame.stage, progress: frame.progress,
                                 variant: cryoBaseline.move == .arachnaLeap ? .strike : nil, lift: cryoBaseline.lift,
                                 arachnaAction: action, serpentUsesLunge: cryoBaseline.move == .serpentLunge)
        }
        let variant: BossPoseVariant?
        let showsArachnaLeap = usesArachnaLeapPresentation(on: map)
        let showsTunnelEaterLunge = isTunnelEaterLunge(on: map)
        let showsHiveRoutine = map == .orbit || map == .hive
        switch (map, boss, hammer?.move) {
        case (_, _, .bays): variant = .bays
        case (_, _, .fissures): variant = .fissures
        case (.cryo, .arachna, _) where !signatureMarks.contains(where: { $0.egg != nil }): variant = .strike
        case (.orbit, .arachna, _) where showsArachnaLeap: variant = .matriarchLeap
        case (.hive, .arachna, _) where showsArachnaLeap: variant = .colonySpiderLeap
        case (.hive, .serpent, _) where showsTunnelEaterLunge: variant = .tunnelEaterLunge
        case (.orbit, .dockkeeper, _) where isOrbitDockkeeperShutters(on: map): variant = .dockkeeperShutters
        case (.orbit, .dockkeeper, _) where signature != nil && signature?.campaignFollowUp == nil && signature?.rustMove == nil:
            variant = .dockkeeperSignature
        case (_, .hive, _) where showsHiveRoutine && signature?.rustMove == .hiveSpiral: variant = .hiveSpiral
        case (_, .hive, _) where showsHiveRoutine && signature?.rustMove == .hiveVolley: variant = .hiveVolley
        case (_, .hive, _) where showsHiveRoutine && signature?.rustMove == .hiveBays: variant = .hiveHatches
        case (.orbit, .hive, _) where signatureMarks.contains(where: { $0.reinforcement != nil }): variant = .launch
        case (_, .hive, _) where signature?.rustMove == .hiveBays: variant = .launch
        default: variant = nil
        }
        let shutterSide: DockkeeperShutterSide? = switch variant {
        case .dockkeeperShutters:
            signature?.dockkeeperShutterPair?.activeSide(at: signature?.beat ?? 0)
        case .dockkeeperSignature:
            (signature?.beat ?? 0).isMultiple(of: 2) ? .left : .right
        default:
            nil
        }
        let apex = showsArachnaLeap ? CampaignBossFollowUps.arachnaLeapApex : 95
        let lift = signature?.campaignFollowUp == .leap && fired && !recovering ? sin(.pi * activeProgress) * apex : 0
        let serpentUsesLunge = boss == .serpent && signature?.campaignFollowUp == .lunge
        if recovering {
            return BossPoseState(boss: boss, stage: .recover, progress: recoveryProgress, variant: variant,
                                 dockkeeperShutterSide: shutterSide, arachnaAction: action, serpentUsesLunge: serpentUsesLunge)
        }
        if time >= warningDuration || (fired && (showsArachnaLeap || showsTunnelEaterLunge || shutterSide != nil || isOrbitWardenPulse)) {
            return BossPoseState(boss: boss, stage: .active, progress: activeProgress, variant: variant, lift: lift,
                                 dockkeeperShutterSide: shutterSide, arachnaAction: action, serpentUsesLunge: serpentUsesLunge)
        }
        return BossPoseState(boss: boss, stage: .wind, progress: warningProgress, variant: variant,
                             dockkeeperShutterSide: shutterSide, arachnaAction: action, serpentUsesLunge: serpentUsesLunge)
    }

    private func arachnaAction(on map: MapID, marks: [SignatureMark]) -> ArachnaCombatAction? {
        guard boss == .arachna else { return nil }
        switch cryoBaseline?.move {
        case .arachnaLeap: return .leap
        case .arachnaSpit: return .web
        case .arachnaEggs: return .brood
        default: break
        }
        guard let signature else { return nil }
        switch signature.campaignFollowUp {
        case .leap: return .leap
        case .webGlobs: return .web
        case .eggClutch: return .brood
        default: break
        }
        if marks.contains(where: { $0.egg != nil }) { return .brood }
        // The first Hive beat casts a tether. Neon can leave web behind its direct strike.
        if (map == .hive && signature.beat == 0) || marks.contains(where: { !$0.hits && $0.field?.kind == .web }) {
            return .web
        }
        return .strike
    }
}

public final class Battle {
    public static let halfArena = 960.0
    static let playerRadius = 14.0
    private static let dashDuration = 0.22
    private static let dashSettleDuration = 0.04
    private static let dashCooldown = 2.6
    private static let overdriveCommitAt = DrivePulse.warmup
    private static let overdriveIntroDuration = 0.85
    private static let visualEventLife = 0.30
    private static let editionEventLife = 3.2
    private static let maxVisualEvents = 72
    private static let bossFightSeconds = [32.0, 37, 39, 43, 46]
    private static let blasterStages: [(damage: Double, interval: Double, rounds: Int, pierce: Int)] = [
        (10, 0.95, 1, 1), (10, 0.95, 2, 1), (15, 0.95, 2, 1), (15, 0.95, 3, 2),
        (20, 0.85, 3, 2), (20, 0.85, 4, 2), (26, 0.85, 4, 3), (34, 0.70, 4, 3),
        (39, 0.70, 4, 3), (39, 0.62, 5, 3), (47, 0.62, 5, 4), (54, 0.56, 5, 4),
    ]

    let map: MapID
    let robot: RobotID
    private let tuning: BattleConfiguration
    var uses074Rules: Bool { tuning.uses074Rules == true }
    var enablesHybridTechniques: Bool { tuning.hybridTechniques == true && tuning.friendChallengeRules == nil }
    let isQuickSortie: Bool
    let permanentUpgrades: PermanentBonuses
    let isSandbox: Bool
    var checkpointJournal: BattleCheckpointJournal?
    var armoryLoadout: RobotLoadout?
    var armory = ArmoryRuntime()
    var reactionCombat = StatusReactionRuntime()
    private var prototypeOverdriveCombat = PrototypeOverdriveCombat()
    var combatViewport: PrototypeOverdriveViewport? { prototypeOverdriveCombat.viewport }
    var chassisCombat = ChassisRuntime()
    var evolutionCombat = EvolutionCombat()
    private let evolutionRouteSeed: UInt64?
    private var hasTurnDash: Bool { evolutionCombat.hasExtraDash(at: time) }
    private var hammerDriveCombat = HammerDriveCombat()
    private var hammerSalvageOrigin: Vector2?
    private var snakeDriveCombat = SnakeDriveCombat()
    private var snakeSalvageOrigin: Vector2?
    private var spiderDriveCombat = SpiderDriveCombat()
    private var spiderSalvageOrigin: Vector2?
    // A module or form impact can defeat a boss during assembly. Retain the drop immediately,
    // but only let an actionable reward pause the simulation or appear in the snapshot.
    var replaysLegacySalvageTiming = false
    // Tags through 8 must consume the exact old random stream and hit ledger.
    // Once verified, hand over the same sockets, ranks and editions to live play.
    var replaysPreviousArmory = false

    func finishPreviousArmoryReplay() {
        guard replaysPreviousArmory else { return }
        replaysPreviousArmory = false
        armory.triangleDockOffsets.removeAll()
        shots.removeAll { $0.armory?.triangle != nil }
        armory.effects.removeAll { $0.weapon == .volt }
        for slot in MountSlot.allCases where armoryLoadout?[slot]?.weapon == .volt {
            armory.weapons[slot]?.triangle = TriangleReceiver()
        }
    }

    private var canOfferSalvage: Bool { chassisAssemblies.isEmpty || replaysLegacySalvageTiming }
    private var bossSalvagePending: Bool {
        canOfferSalvage && (hammerSalvageOrigin != nil || snakeSalvageOrigin != nil || spiderSalvageOrigin != nil)
    }
    private(set) var chassisBuild: ChassisBuild?
    private(set) var chassisAttributes = ChassisStats([:])
    let chassisAchievements: Set<String>
    var prototypeInnateAttributes: ChassisStats { armoryLoadout == nil ? ChassisStats([:]) : robot.prototype.innateStats }
    var catalystRanks: [WeaponCatalyst: Int] { chassisBuild?.ranks ?? [:] }
    private var armoryChoices = [ArmoryChoice]()
    private var buildGoalDirector = BuildGoalDirector()
    private var pendingEvolutionBonus: Int?
    private var bonusBranchBoss: Int?
    private var lastEvolutionReward: EvolutionReward?
    var enablesEvolution: Bool { tuning.evolutionRules == true && tuning.friendChallengeRules == nil && usesCampaignRewardRules }
    var mountEvolutionPlans: [MountSlot: EvolutionID] = [:]
    let campaignProtocol: CampaignProtocol?
    private var protocolCombat = CampaignProtocolCombat()
    private var chassisBranchOffer: (part: ChassisPart, previous: [ArmoryChoice])?
    private var goldTrophies = 0
    private var operationTrophy: BattleTrophyReceipt?
    private var expeditionTrophy: BattleTrophyReceipt?
    private var winningBuild: LastCombatBuild?
    private var campaignFinalTrophy: BattleTrophyReward?
    private var finishAfterAssembly: (phase: BattlePhase, operationOutcome: OperationOutcome?)?
    private var expeditionFillerModifiers: [ChassisStat: Double] = [:]
    private var rerollsRemaining = 0
    private var banishesRemaining = 0
    private var revivesRemaining = 0
    private var banishedChoices = Set<String>()
    var random: BattleRandom
    var time = 0.0
    var enemyCombatCues = [EnemyCombatCue]()
    var enemyVariantFields = [EnemyVariantField]()
    var visualTime = 0.0
    private var nextID = 100
    private var nextVisualEventID = 0
    private var visualEvents = [BattleVisualEvent]()
    private var dashAfterimageTrail = PlayerDashAfterimageTrail()
    private var dashLaunchPoint: Vector2?
    private var campaignEditions = CampaignEditionBattle()
    private var campaignRoute: CampaignRoute?
    private let routeBeacon: BattlePoint?
    private var editionEvents = [CampaignEditionEvent]()
    private var fieldRewards = CampaignFieldRewards()
    private var eliteBursts = [CampaignFieldBurst]()
    var position = BattlePoint.zero
    var facing = BattlePoint(x: 0, y: -1)
    private var orientationMotion = PlayerOrientationMotion()
    private var trackedThreat: Int?
    var playerOrientationForMounts: Double { orientationMotion.pose.torsoHeading }
    var lowerChassisHeading: Double { orientationMotion.pose.legsHeading }
    var health: Double
    var maxHealth: Double
    private var phase = BattlePhase.playing
    private var result: BattleResult?
    var units = [Unit]()
    var walkerFlow = WalkerFlow()
    var vanguardPattern: VanguardPattern?
    // One banked rank per boss interval. The player chooses which mount
    // receives it. Reroll, banish and chassis choices never spend it.
    private var patrolBonusReady = false
    private var lastPatrolReward = -1
    private let usesWalkerFlow: Bool
    let usesMountTracking: Bool
    private var shots = [Shot]()
    /// Rewire ongoing effects as one permutation, keeping each projectile's
    /// sampled position, damage and age. Returning discs find their new wrist,
    /// queued salvos find the correct launcher, and field limits stay per tool.
    func transferActiveMounts(from origin: MountSlot, to destination: MountSlot, after loadout: RobotLoadout) {
        func moved(_ slot: MountSlot, weapon: WeaponID) -> MountSlot? {
            guard slot == origin || slot == destination else { return nil }
            let target = slot == origin ? destination : origin
            return loadout[target]?.weapon == weapon ? target : nil
        }
        func remap(_ mount: EquippedWeapon?) -> EquippedWeapon? {
            guard let mount, let target = moved(mount.slot, weapon: mount.weapon) else { return nil }
            return mount.remounted(in: target)
        }
        for i in shots.indices {
            if let next = remap(shots[i].armory?.mount) { shots[i].armory?.mount = next }
        }
        for i in units.indices {
            if let next = remap(units[i].burn?.mount) { units[i].burn?.mount = next }
        }
        for i in armory.fields.indices {
            if let next = remap(armory.fields[i].mount) { armory.fields[i].mount = next }
        }
        for i in armory.pendingRockets.indices {
            if let next = remap(armory.pendingRockets[i].mount) { armory.pendingRockets[i].mount = next }
        }
        for i in armory.effects.indices {
            let effect = armory.effects[i]
            if let next = moved(effect.slot, weapon: effect.weapon) { armory.effects[i].slot = next }
        }
    }

    var magnetizedRaidUnits: Set<Int> {
        var excluded = airliftedMagnetUnits
        for state in armory.weapons.values where !state.held.isEmpty { excluded.formUnion(state.held) }
        return excluded
    }

    var airliftedMagnetUnits: Set<Int> { Set(shots.compactMap { $0.armory?.throwID }) }
    private var playerShot: PlayerShotState?
    var loot = [Loot]()
    var campaignRelay = CampaignRelay()
    private var seams = [LingeringSeam]()
    private var bossResidues = CryoBaselineResidues()
    private var attack: BossAttack?
    private var bossPacing: AdaptiveFightPacing?
    private var bossEnraged: Bool { bossPacing.map { $0.elapsed > $0.targetDuration * (2.1 / 0.9) } ?? false }
    private var bossLifecycle: BossLifecycle?
    var orbitRaid: OrbitRaid?
    private var acidGlobs = [AcidGlob]()
    private var nextHiveNest = 95.0
    private var routeNestPlaced = false
    private var hiveCoreCycle: HiveCoreCycle?
    private var campaignHiveRoutine = CampaignHiveRoutine()
    private var rustHiveRotation = 0.0
    private var hiveCarrierFlare = 0.0
    private var orbitHiveSupport = Set<Int>()
    private var orbitWardenReleasedBeam: (state: OrbitWardenBeamState, firedAt: Double)?
    private var latestHiveSerpentDrain: HiveSerpentDrainPulse?
    private var latestHiveBroodCull: HiveBroodCullPulse?
    var workshopTrial: WorkshopTrialDirector?
    private var supplementalArenaDirector: SupplementalArenaDirector?
    var supplementalExpeditionDirector: SupplementalExpeditionDirector?
    var usesCampaignRewardRules: Bool { operationDirector == nil && supplementalExpeditionDirector == nil }
    private var expeditionBossTurn = 0
    private var operationDirector: OperationDirector?
    var bossIsRecovering: Bool { attack?.hasOpening == true }
    private var nextHammerMove = HammerMove.charge
    private var rustBossCycle: RustBossCycle?
    private var cryoBossCycle: CryoBaselineCycle?
    private var campaignBossCycle: CampaignBossCycle?
    private var coldUntil = 0.0
    private var supplyFreezeUntil = 0.0
    private var nextWave: Double
    private var campaignWaves = CampaignWaveDirector()
    private var campaignAlert = CampaignWaveAlert()
    var campaignEncounters: CampaignEncounterDirector
    private var nextSupply = 28.0
    private var nextBossAt = 0.0
    var nextBossAttack = 0.0
    private var duelVolley = 0
    private var defeatedBossIDs = [BossID]()
    private var bossesDefeated: Int { defeatedBossIDs.count }
    private var kills = 0
    private var scrap = 0
    private var experience = 0.0
    private var experienceGoal = 10.0
    private var level = 1
    private var pendingLevels = 0
    private var choices = [Upgrade]()
    private var upgrades = [Upgrade: Int]()
    var immunity = 0.0
    private var dashFacing = BattlePoint.zero
    var dashRemaining = 0.0
    private var dashPoseDuration = Battle.dashDuration
    private var dashPoseRemaining = 0.0
    private var phaseBlinkSplit: PhaseBlinkSplit?
    private var chassisAssemblies: [ChassisAssembly] = []
    private var chassisAssemblyCommit: ChassisAssemblyCommit?
    private var discoveredChassisAssemblies: Set<String>
    private var reducesChassisAssemblyMotion = false
    private var chassisAssemblyID = 0
    private var dashRecovery = 0.0
    private var dashCharges = 1
    private var overdriveIntro: Double?
    private var overdriveCharge = 0.0
    var overdriveRemaining = 0.0
    private var blasterCooldown = 0.24
    private var burstDelay = 0.0
    private var burstRemaining = 0

    public init(map: MapID = .rust, robot: RobotID = .iskra, seed: UInt64, configuration: BattleConfiguration = .init(),
                armoryEnabled: Bool = false, startingLoadout: RobotLoadout? = nil, sandbox: Bool = false,
                permanentUpgrades: PermanentBonuses = .init(), startingChassis: ChassisBuild? = nil,
                chassisAchievements: Set<String> = [], startingPracticeScenario: WorkshopPracticeScenario? = nil,
                startingDuelArmor: WorkshopDuelArmor = .standard,
                startingOperation: OperationID? = nil, startingBuildGoal: BuildGoal? = nil,
                startingCampaignProtocol: CampaignProtocol? = nil, unlockedCampaignProtocols: Set<CampaignProtocol> = [],
                startingAbilityTrial: WorkshopAbilityTrial? = nil, startingSupplementalArena: SupplementalSectorID? = nil,
                startingSupplementalExpedition: SupplementalSectorID? = nil,
                discoveredChassisAssemblies: Set<String> = [], startingModulePractice: WorkshopModulePractice? = nil) {
        let expedition = startingSupplementalExpedition
        let arena = expedition == nil ? startingSupplementalArena : nil
        let operationID = arena == nil && expedition == nil ? startingOperation : nil
        let operation = operationID?.data
        let abilityTrial = arena == nil && expedition == nil && operation == nil ? startingAbilityTrial : nil
        let canPractice = arena == nil && expedition == nil && operation == nil && abilityTrial == nil
        let modulePractice = canPractice ? startingModulePractice : nil
        let practice = canPractice ? (modulePractice?.scenario ?? startingPracticeScenario) : nil
        let friendRules = practice == WorkshopFriendChallenge.scenario && modulePractice == nil
            ? configuration.friendChallengeRules : nil
        let trialBuild = abilityTrial?.blueprint
        let isCampaign = !sandbox && arena == nil && expedition == nil && operation == nil && practice == nil && abilityTrial == nil
        let acceptedGoal = startingBuildGoal.flatMap { goal in
            isCampaign && goal.isAvailable(achievements: chassisAchievements) ? goal : nil
        }
        let acceptedProtocol = startingCampaignProtocol.flatMap { option in
            isCampaign && unlockedCampaignProtocols.contains(option) ? option : nil
        }
        let campaignMap = MapID.campaignCases.contains(map) && map.data.isImplemented ? map : .rust
        let bonuses = arena == nil && operation == nil && abilityTrial == nil && modulePractice == nil && friendRules == nil
            ? permanentUpgrades : PermanentBonuses()
        let selectedMap = arena != nil || expedition != nil ? MapID.rust : operation?.map ?? abilityTrial?.map ?? practice?.map ?? campaignMap
        self.map = selectedMap
        let route = isCampaign ? CampaignRoute(sector: selectedMap) : nil
        self.campaignRoute = route
        if let supplemental = arena ?? expedition {
            routeBeacon = supplemental.definition.route.beacon.point
        } else {
            routeBeacon = operationID == .beacon ? OperationDirector.beacon : route?.beacon.point
        }
        self.campaignEncounters = CampaignEncounterDirector(map: selectedMap, operation: operationID,
                                                            supplementalExpedition: expedition != nil)
        self.robot = trialBuild?.robot ?? modulePractice?.robot ?? (operation == nil && robot.data.isImplemented ? robot : .iskra)
        self.tuning = configuration
        let patrols = isCampaign && configuration.patrols == true && configuration.friendChallengeRules == nil
        self.vanguardPattern = patrols ? VanguardPattern(seed: seed) : nil
        self.usesWalkerFlow = patrols || practice == .encirclement || practice == .patrol
        // Recorded player challenges and in-flight campaigns keep their
        // original hit times. The new practice encounters use live aiming.
        self.usesMountTracking = (configuration.patrols == true && configuration.friendChallengeRules == nil
            && friendRules == nil) || practice == .encirclement || practice == .patrol
        self.isQuickSortie = configuration.quickSortieEnabled && isCampaign && selectedMap == .rust
        self.evolutionRouteSeed = self.isQuickSortie && configuration.evolutionRules == true ? seed : nil
        let practiceSeed = friendRules == nil ? modulePractice?.scenario.seed ?? seed : WorkshopFriendChallenge.scenario.seed
        self.random = BattleRandom(seed: operation?.seed ?? abilityTrial?.seed ?? practiceSeed)
        self.isSandbox = expedition == nil && operation == nil && (sandbox || arena != nil || practice != nil || abilityTrial != nil)
        self.campaignProtocol = acceptedProtocol
        self.permanentUpgrades = bonuses
        self.chassisAchievements = chassisAchievements
        self.discoveredChassisAssemblies = discoveredChassisAssemblies
        self.maxHealth = self.robot.data.maxHealth + bonuses.maxHealth
        self.health = self.maxHealth
        self.nextWave = (isSandbox ? 0.30 : 0.85) * configuration.waveIntervalScale
        self.overdriveCharge = isSandbox ? 100 : bonuses.overdriveStart
        self.rerollsRemaining = bonuses.rerolls + (operation == nil && expedition == nil ? 0 : 2)
        self.banishesRemaining = bonuses.banishes + (operation == nil && expedition == nil ? 0 : 1)
        self.revivesRemaining = bonuses.revives
        self.operationDirector = operationID.map(OperationDirector.init(id:))
        self.supplementalArenaDirector = arena.map(SupplementalArenaDirector.init(sector:))
        self.supplementalExpeditionDirector = expedition.map(SupplementalExpeditionDirector.init(id:))
        if operation == nil, expedition == nil, let providedLoadout = trialBuild?.loadout ?? modulePractice?.loadout ?? startingLoadout {
            armoryLoadout = providedLoadout
        } else if operation != nil || expedition != nil || armoryEnabled || acceptedGoal != nil || acceptedProtocol != nil || isSandbox
                    || self.robot != .iskra && self.robot != .osa {
            let prototype = self.robot.prototype
            let starterRoll = prototype.starter == .randomDamaging ? random.next() : 0
            armoryLoadout = prototype.startingLoadout(roll: starterRoll)
        }
        if armoryLoadout != nil || startingChassis != nil {
            let chassis = operation == nil && expedition == nil ? trialBuild?.chassis ?? modulePractice?.chassis ?? startingChassis : nil
            var initial = chassis ?? ChassisBuild(robot: self.robot)
            initial.revealsRecipeEarly = enablesEvolution
            applyChassis(initial)
            dashCharges = dashCapacity
            overdriveCharge = min(100, overdriveCharge + chassisAttributes[.odStart])
        }
        buildGoalDirector.select(acceptedGoal)
        if let sector = arena ?? expedition {
            let pathStart = sector.definition.route.safePath.first ?? .zero
            position = pathStart.point
            facing = (sector.definition.route.beacon.point - position).normalized(or: BattlePoint(x: 0, y: 1))
            orientationMotion = PlayerOrientationMotion(heading: facing.direction)
            if arena != nil { deploySupplementalArenaWaves() }
        } else if let abilityTrial {
            configureWorkshopAbility(abilityTrial)
        } else if let practice {
            if let radar = modulePractice?.chassis, radar.hasBranch(.head, .b) {
                // Authored targets for this module preview use real pickups without progression.
                for point in [BattlePoint(x: -138, y: 58), BattlePoint(x: -115, y: -95),
                              BattlePoint(x: 96, y: 120), BattlePoint(x: 142, y: -53)] {
                    drop(.experience, at: point, value: 0)
                }
                if radar.parameters(for: .radarPulse) != nil { awaitChassis(.radarPulse, after: 2) }
            }
            workshopTrial = WorkshopTrialDirector(scenario: practice, seed: practiceSeed,
                                                  friendChallengeRules: friendRules, duelArmor: startingDuelArmor)
            deployWorkshopWaves()
        }
    }

    public var snapshot: BattleSnapshot {
        let siegeAims = siegeAimCues
        let boss = units.first { $0.boss != nil && $0.health > 0 }
        let hiveCore = usesHiveCoreCycle && boss?.boss == .core ? boss : nil
        let shieldLinks = coreShieldLinks
        let coreSweep = hiveCore.flatMap { hiveCoreSweep(for: $0) }
        let vulnerable = attack?.hasOpening == true
        let reaperPose = reaperPose(for: boss)
        let reaperGhosts = campaignReaperDashGhosts(for: boss)
        let hiveRotation = usesCampaignHiveRoutine && boss?.boss == .hive ? campaignHiveRoutine.rotation : nil
        let carrierPose: HiveCarrierPose?
        if boss?.boss == .hive {
            let rotation = hiveRotation ?? rustHiveRotation
            if let attack, attack.boss == .hive, !attack.complete {
                carrierPose = attack.hiveCarrierPose(rotation: rotation, flare: hiveCarrierFlare)
            } else {
                carrierPose = HiveCarrierPose(rotation: rotation, opening: 0, fire: hiveCarrierFlare, exposure: 0,
                                              isLaunching: false, baysLocked: false)
            }
        } else { carrierPose = nil }
        let hiveSpiderTether = attack.flatMap { attack -> HiveSpiderTetherState? in
            guard !attack.recovering, let tether = attack.signature?.tether, tether.ownerID == boss?.id else { return nil }
            return tether
        }
        let lifecycle = boss.flatMap { boss in bossLifecycle?.actorID == boss.id ? bossLifecycle : nil }
        let workshopPhase = boss.flatMap { enemy -> Int? in
            guard let id = enemy.boss, id.isWorkshopDuel else { return nil }
            return attack?.phase ?? attackPhase(id, fraction: enemy.healthFraction)
        }
        let hud = BattleHUD(
            elapsed: time, health: health, maxHealth: maxHealth, experienceProgress: min(1, experience / experienceGoal),
            dashProgress: dashCharges > 0 || hasTurnDash ? 1 : 1 - min(1, dashRecovery / dashCooldown),
            overdriveProgress: overdriveRemaining > 0 ? overdriveRemaining / overdriveDuration : overdriveCharge / 100,
            overdriveRemaining: overdriveRemaining, fieldFreezeRemaining: max(0, supplyFreezeUntil - time),
            level: level, scrap: scrap, kills: kills,
            bossesDefeated: bossesDefeated, boss: boss?.boss, bossHealth: boss?.healthFraction ?? 0,
            bossVulnerable: vulnerable, bossCue: boss == nil ? nil : currentBossCue(coreShieldCount: shieldLinks.count),
            bossPhase: lifecycle?.phase ?? workshopPhase ?? 1, bossTransition: lifecycle?.transition(at: time),
            playerChilled: boss?.boss == .twins && time < coldUntil, patrolBonusReady: patrolBonusReady
        )
        let caches = units.compactMap { unit -> CampaignCacheState? in
            guard unit.isFieldCache, unit.health > 0 else { return nil }
            return CampaignCacheState(id: unit.id, position: unit.position.vector, radius: unit.radius,
                                      health: unit.health, maxHealth: unit.maxHealth)
        }
        let raidPose: EnemyAirRaidPose? = switch orbitRaid?.phase {
        case .windup: .windup
        case .strike: .strike
        default: nil
        }
        let raidLaneActors = raidPose == nil ? [] : Set(orbitRaid?.lanes.flatMap(\.actors) ?? [])
        let carrying = magneticCaptures(shots: shots)
        let living = units.filter { !$0.isFieldCache }.map { enemy in
            let linkedHealth = enemy.workshopPartnerOf == boss?.id ? boss?.health : nil
            return EnemyState(id: enemy.id, kind: enemy.kind, boss: enemy.boss, position: enemy.position.vector,
                       heading: enemy.heading, health: max(0, linkedHealth ?? enemy.health), maxHealth: enemy.maxHealth, radius: enemy.radius,
                       isVulnerable: (enemy.boss != nil || enemy.workshopPartnerOf != nil) && vulnerable,
                       isGuarded: enemy.coreShieldActive
                           || (enemy.boss == .warden && attack?.signature?.frontGuard == true && !vulnerable)
                           || enemy.shieldedUntil > time, isPhased: enemy.phaseUntil > time,
                       elite: enemy.fieldElite?.status, airRaidPose: raidLaneActors.contains(enemy.id) ? raidPose : nil,
                       serpentBody: enemy.serpentJoint.map {
                           $0.presentation(at: time, headAssembly: bossAssemblyProgress(actorID: $0.parent))
                       }, variant: enemy.variant?.snapshot(at: time), activeStatuses: enemy.combatStatuses(at: time),
                       arachnaGait: arachnaGait(for: enemy), chargerPose: enemy.charge?.pose(at: time),
                       workshopBoss: workshopBossPresentation(for: enemy), vanguard: enemy.vanguard?.pose,
                       magneticCapture: carrying[enemy.id])
        }
        let skyguardTargetLock = armory.skyguardTargetLock.flatMap { lock in
            lock.expiresAt > time && living.contains { $0.id == lock.targetID && $0.health > 0 } ? lock : nil
        }
        var visuals = shots.map(\.rendered)
        if armoryLoadout != nil {
            visuals.append(contentsOf: armoryOrbitals())
        } else if robot.data.usesDrones {
            for index in 0 ..< droneBaseCount {
                visuals.append(orbitalVisual(id: index + 1, offset: droneOffset(index), overdrive: false))
            }
        }
        if overdriveRemaining > 0, let swarm = prototypeSwarm {
            for index in 0 ..< swarm.count {
                visuals.append(orbitalVisual(id: index + 20, offset: swarmOffset(index), overdrive: true))
            }
        }
        let found = loot.map {
            PickupState(id: $0.id, kind: $0.kind, position: $0.position.vector, isLargeTrophy: $0.isLargeTrophy)
        }
        let warnings = battleTelegraphs() + campaignEncounterTelegraphs
        let dashProgress = 1 - max(0, min(1, (dashPoseRemaining - Self.dashSettleDuration) / dashPoseDuration))
        let poseProgress = overdriveIntro.map { $0 / Self.overdriveIntroDuration } ?? (overdriveRemaining > 0 ? 1 : 0)
        let editionComparison: CampaignEditionComparison?
        if let armoryLoadout, let chassisBuild {
            editionComparison = campaignEditions.reserveComparison(weapons: armoryLoadout, chassis: chassisBuild)
        } else {
            editionComparison = nil
        }
        let bossPose = attack.map { attack in
            var pose = attack.pose(on: map)
            pose.wardenAim = attack.wardenAim
            pose.wardenOpening = attack.wardenOpening
            pose.sluice = attack.sluicePose(for: pose)
            pose.dockkeeperBody = attack.dockkeeperBodyPose(for: pose)
            return pose
        }
        return BattleSnapshot(phase: phase, isPractice: isSandbox, isQuickSortie: isQuickSortie,
                              defeatedBossIDs: defeatedBossIDs, visualTime: visualTime, hud: hud, playerPosition: position.vector,
                              playerHeading: facing.direction, playerOrientation: orientationMotion.pose,
                              playerRadius: Self.playerRadius, playerShot: playerShot,
                              enemies: living, fieldCaches: caches,
                              projectiles: visuals, pickups: found, telegraphs: warnings,
                              webGlobFlights: bossResidues.webGlobFlights(at: time), coreShieldLinks: shieldLinks,
                              hazards: worldHazards.map { $0.state(at: time) }, obstacles: worldObstacles,
                              campaignRoute: campaignRoute?.snapshot(at: position, firstBossPending: firstCampaignBossPending),
                              upgradeChoices: choices,
                              loadout: armoryLoadout, armoryChoices: armoryChoices, banishedArmoryChoiceKeys: banishedChoices,
                              buildGoal: buildGoalDirector.goal.flatMap { buildGoalProgress(for: $0) },
                              campaignProtocol: campaignProtocol, campaignProtocolRepairUsed: protocolCombat.repairUsed,
                              campaignProtocolPulseRemaining: protocolCombat.shieldRemaining(at: time), catalystRanks: catalystRanks,
                              chassis: chassisBuild, hammerSalvageOrigin: canOfferSalvage ? hammerSalvageOrigin : nil,
                              hammerCracks: hammerDriveCombat.presentation, snakeSalvageOrigin: canOfferSalvage ? snakeSalvageOrigin : nil,
                              spiderSalvageOrigin: canOfferSalvage ? spiderSalvageOrigin : nil, spiderDriveWeb: spiderDriveCombat.web,
                              snakeDriveStrike: snakeDriveCombat.strike, chassisAssembly: chassisAssemblies.first,
                              chassisAssemblyCommit: chassisAssemblyCommit,
                              discoveredChassisAssemblies: discoveredChassisAssemblies,
                              choosingChassisPart: chassisBranchOffer?.part,
                              evolutionGuide: phase == .choosingUpgrade ? currentEvolutionGuide : nil,
                              evolutionReward: lastEvolutionReward, choosingRewardBranch: bonusBranchBoss != nil,
                              evolutionPose: evolutionCombat.pose(time: time, units: units),
                              goldTrophies: goldTrophies, rerollsRemaining: rerollsRemaining, banishesRemaining: banishesRemaining,
                              canRerollArmoryChoices: nextArmoryReroll != nil, banishableArmoryChoices: banishableArmoryChoices,
                              weaponEffects: weaponEffectsForPresentation, naniteSwarms: mountedNaniteSwarms,
                              siegeAims: siegeAims,
                              rocketAudioPulses: armory.rocketAudioPulses(at: visualTime),
                              skyguardTargetLock: skyguardTargetLock,
                              weaponMountSignals: weaponMountSignals(for: siegeAims),
                              rotaryAngles: armory.weapons.compactMapValues { $0.rotary.angle > 0 ? $0.rotary.angle : nil },
                              mountSwivels: armory.weapons.compactMapValues { $0.swivel.turn != 0 ? $0.swivel.turn : nil },
                              weaponCycles: weaponCycleReadouts(goldTrophies: goldTrophies, progression: armoryProgression),
                              mountEvolutionPlans: mountEvolutionPlans,
                              weaponLinkPulses: weaponLinkEvents,
                              statusReactions: statusReactionEvents, discoveredStatusReactions: discoveredStatusReactions,
                              prototypeOverdriveEffects: prototypeOverdriveCombat.visuals(at: visualTime),
                              chassisEffects: chassisCombat.effects,
                              chassisGuns: chassisGuns, chassisAllies: chassisAllyVisuals,
                              chassisLift: chassisCombat.lift, chassisBraceProgress: chassisBraceProgress,
                              spiderGait: chassisBuild.flatMap { build in
                                  build.spiderIgnoresSlow ? chassisCombat.spiderMotion.pose(time: time, grounded: !build.hovers) : nil
                              },
                              spiderLeap: dashRemaining > 0 ? chassisCombat.spiderLeap?.sample(at: time) : nil,
                              phaseBlinkSplit: phaseBlinkSplit,
                              dashAfterimages: dashAfterimageTrail.samples, dashLaunchPoint: dashLaunchPoint,
                              editionEvents: editionEvents, editionFinds: campaignEditions.finds,
                              editionReserve: campaignEditions.reserve, editionComparison: editionComparison,
                              editionSettlement: campaignEditions.settlement,
                              operation: operationProgress, operationTrophy: operationTrophy, expeditionTrophy: expeditionTrophy,
                              abilityTrial: workshopTrial?.abilityResult,
                              relay: campaignRelay.station?.snapshot, relaySurgeRemaining: max(0, campaignRelay.surgeUntil - time),
                              result: result, isDashing: dashRemaining > 0, dashCharges: dashCharges + (hasTurnDash ? 1 : 0),
                              dashCapacity: dashCapacity + (hasTurnDash ? 1 : 0),
                              isDashPoseActive: dashPoseRemaining > 0,
                              dashHeading: dashFacing.direction, dashProgress: dashPoseRemaining > 0 ? dashProgress : 0,
                              isOverdriven: overdriveRemaining > 0, overdriveTransitionElapsed: overdriveIntro,
                              overdrivePoseProgress: poseProgress, bossPose: bossPose,
                              orbitHiveRotation: map == .orbit ? hiveRotation : nil,
                              hiveBroodRotation: map == .hive ? hiveRotation : nil,
                              hiveCarrierPose: carrierPose,
                              dockkeeperShutters: attack?.dockkeeperPresentation(on: map),
                              reaperPose: reaperPose,
                              orbitReaperDashGhosts: map == .orbit ? reaperGhosts : [],
                              hiveReaperDashGhosts: map == .hive ? reaperGhosts : [],
                              orbitWardenPulse: boss.flatMap { attack?.orbitWardenPulseState(for: $0) },
                              orbitWardenBeam: orbitWardenBeam,
                              hiveSpiderTether: hiveSpiderTether,
                              hiveSerpentOutlet: boss.flatMap { attack?.hiveSerpentOutlet(for: $0, on: map) },
                              hiveSerpentDrainPulse: latestHiveSerpentDrain.flatMap { pulse in
                                  visualTime - pulse.startedAt < pulse.ringDuration ? pulse : nil
                              },
                              hiveBroodCullPulse: latestHiveBroodCull.flatMap { pulse in
                                  visualTime - pulse.startedAt < pulse.textDuration ? pulse : nil
                              },
                              hiveCorePose: hiveCore.map { hiveCorePose(for: $0, laserOn: coreSweep != nil) },
                              hiveCoreSweep: coreSweep,
                              hiveCoreShieldHalo: hiveCore.flatMap { core in
                                  guard !shieldLinks.isEmpty else { return nil }
                                  return HiveCoreShieldHaloState(ownerID: core.id, center: core.position.vector,
                                                                 radius: core.radius * 1.25, nodeIDs: shieldLinks.map(\.id))
                              },
                              visualEvents: visualEvents,
                              supplementalArena: supplementalArenaDirector?.snapshot ?? supplementalExpeditionDirector?.routeSnapshot,
                              supplementalExpedition: supplementalExpeditionDirector?.progress(at: time),
                              supplementalExpeditionWorld: supplementalExpeditionDirector?.world.snapshot)
    }

    private func workshopBossPresentation(for enemy: Unit) -> WorkshopBossPresentation? {
        let role: WorkshopBossRole
        if enemy.workshopPartnerOf != nil { role = .twinPartner }
        else if enemy.boss == .twins { role = .twinLeader }
        else if enemy.boss == .breaker { role = .breaker }
        else { return nil }

        guard let attack, let pattern = attack.workshopPattern else {
            return WorkshopBossPresentation(role: role, stage: nil, progress: 0, parts: [])
        }
        let index = role == .twinPartner ? 1 : 0
        var body = pattern.bodyFrame(of: index, at: attack.time)
        if role == .breaker, let frame = pattern.frame(at: attack.time) {
            body = (frame.isActive ? .active : .wind, frame.progress)
        }
        let parts: [WorkshopBossPartPresentation]
        if role == .breaker, pattern.partsAreDetached(at: attack.time) {
            parts = (0..<2).map { part in
                WorkshopBossPartPresentation(side: part == 0 ? -1 : 1,
                                             position: pattern.position(of: part, at: attack.time).vector,
                                             height: pattern.height(of: part, at: attack.time),
                                             heading: pattern.heading(of: part, at: attack.time),
                                             drive: pattern.breakerDrive(of:part, at:attack.time))
            }
        } else {
            parts = []
        }
        return WorkshopBossPresentation(role:role, stage:body.stage, progress:body.progress, parts:parts,
                                        residualHeat:pattern.residualHeat(of:index, at:attack.time))
    }

    private func hiveCorePose(for core: Unit, laserOn: Bool) -> HiveCorePoseState {
        let phase = attackPhase(.core, fraction: core.healthFraction)
        let vent: Double
        if core.phaseUntil <= time, !core.coreShieldActive, let attack, attack.boss == .core, attack.hasOpening {
            vent = HiveCoreCombat.ventExposure(at: attack.recoveryProgress)
        } else {
            vent = 0
        }
        let closedGap: Double = switch phase {
        case 1: 1.5
        case 2: 7 + sin(time * 2) * 1.2
        default: 14 + sin(time * 3) * 2.5
        }
        return HiveCorePoseState(actorID: core.id, phase: phase, vent: vent, modelTime: time, rotation: core.hiveCoreRotation,
                                 eyeHeading: (position - core.position).normalized(or: BattlePoint(angle: core.heading)).direction,
                                 armorGap: closedGap + vent * 13, laserOn: laserOn)
    }

    private func arachnaGait(for actor: Unit) -> ArachnaGaitPose? {
        guard actor.boss == .arachna, actor.health > 0, actor.phaseUntil <= time,
              attack.map({ $0.boss == .arachna && !$0.complete }) != true else { return nil }
        let isFrozen = time < supplyFreezeUntil
        let heading = isFrozen ? actor.heading
            : (position - actor.position).normalized(or: BattlePoint(angle: actor.heading)).direction
        return ArachnaGaitPose(phase: actor.arachnaAnimationAge * 7, weight: isFrozen ? 0 : actor.arachnaWalkWeight,
                              heading: heading, isFrozen: isFrozen)
    }

    private func hiveCoreSweep(for core: Unit) -> HiveCoreSweepState? {
        guard core.phaseUntil <= time, let attack, attack.boss == .core, attack.hiveCoreSweepClock != nil, attack.fired,
              attack.phase == attackPhase(.core, fraction: core.healthFraction) else { return nil }
        let rays = attack.warnings.compactMap { warning -> HiveCoreSweepRayState? in
            guard warning.kind == .coreRay, case let .lane(start, end, _) = warning.shape else { return nil }
            return HiveCoreSweepRayState(id: warning.id, origin: start.vector, end: end.vector)
        }
        guard !rays.isEmpty else { return nil }
        return HiveCoreSweepState(ownerID: core.id, rays: rays, opticalWidth: HiveCoreCombat.opticalSweepWidth + sin(time * 50) * 3,
                                  collisionWidth: HiveCoreCombat.sweepWidth)
    }

    private func reaperPose(for actor: Unit?) -> ReaperPoseState? {
        guard let actor, actor.boss == .reaper else { return nil }
        let sector: ReaperPoseSector
        if let expedition = supplementalExpeditionDirector {
            guard expedition.id == .foundry else { return nil }
            sector = .foundry
        } else {
            switch map {
            case .neon: sector = .neon
            case .orbit: sector = .orbit
            case .hive: sector = .hive
            default: return nil
            }
        }
        var kind = ReaperPoseKind.walk
        var heading = (position - actor.position).normalized(or: BattlePoint(angle: actor.heading)).direction
        var progress = 0.0
        var spin = 0.0
        if let attack, attack.boss == .reaper, !attack.complete {
            let move = attack.signature?.supplementalMove
            if attack.recovering {
                progress = attack.recoveryProgress
                if move == .whirl {
                    kind = .brake
                    let park = min(1, progress / 0.38)
                    spin = attack.reaperBrakeSpin + (2 * .pi - attack.reaperBrakeSpin) * (1 - pow(1 - park, 3))
                } else {
                    kind = .signatureRecovery
                }
            } else {
                switch move {
                case .scythes:
                    kind = .throwScythes
                    // Finish the arm motion on the authored half-second, even while Neon waits for the blades.
                    progress = min(1, attack.time / 0.5)
                    heading = attack.direction.direction
                case .whirl:
                    kind = .whirl
                    progress = min(1, attack.time / (attack.warningDuration + attack.activeDuration))
                    spin = attack.reaperWhirlSpin(on: map, at: time)
                case .reaperDash:
                    kind = attack.fired ? .dash : .wind
                    progress = attack.fired ? attack.activeProgress : attack.warningProgress
                    heading = attack.direction.direction
                default:
                    kind = attack.fired ? .dash : .wind
                    progress = attack.fired ? attack.activeProgress : attack.warningProgress
                    if sector == .neon {
                        kind = attack.fired ? .whirl : .wind
                        heading = attack.direction.direction
                        spin = max(0, attack.time - attack.warningDuration) * 13
                    } else if case .lane(let start, let end, _) = attack.warnings.first?.shape {
                        heading = (end - start).direction
                    } else if sector == .hive {
                        heading = attack.direction.direction
                    }
                }
            }
        }
        let awayScythes = Set(shots.lazy.compactMap { shot -> ReaperScytheSide? in
            guard let scythe = shot.supplementalScythe, scythe.host == actor.id else { return nil }
            return scythe.side
        })
        return ReaperPoseState(actorID: actor.id, sector: sector, kind: kind, heading: heading, spin: spin,
                               progress: progress, awayScythes: awayScythes)
    }

    private func campaignReaperDashGhosts(for actor: Unit?) -> [OrbitReaperDashGhost] {
        guard supplementalExpeditionDirector == nil, let actor, actor.boss == .reaper, actor.phaseUntil <= time,
              let attack, attack.isCampaignReaperRoutine(on: map), attack.phase == 3, attack.fired, !attack.recovering,
              attack.signature?.campaignFollowUp == .dash else { return [] }
        return CampaignBossFollowUps.reaperDashGhostOffsets.map { offset in
            OrbitReaperDashGhost(id: offset < 0 ? -1 : 1,
                                 position: (actor.position + attack.direction.perpendicular * offset).vector,
                                 radius: actor.radius + Self.playerRadius, heading: attack.direction.direction)
        }
    }

    private var orbitWardenBeam: OrbitWardenBeamState? {
        guard let released = orbitWardenReleasedBeam else { return nil }
        var state = released.state
        state.progress = (visualTime - released.firedAt) / RustBossCombat.wardenPulseImpact
        return state.progress < 1 ? state : nil
    }

    private func currentBossCue(coreShieldCount: Int) -> BossActionCue? {
        guard let attack, !attack.complete, !attack.hasExpiredSweepWarning else {
            guard coreShieldCount > 0 else { return nil }
            return BossActionCue(title: "Щит реактора", hint: "Разбейте узлы щита · осталось \(coreShieldCount) из 4",
                                 stage: .active, beat: nil, beatCount: 1, usesRailSound: false)
        }
        let usesHiveBaySound = usesCampaignHiveRoutine && attack.signature?.rustMove == .hiveBays
        let usesMatriarchLeapSound = attack.usesArachnaLeapPresentation(on: map)
        let usesDockkeeperShutterSound = attack.isOrbitDockkeeperShutters(on: map)
        let usesReaperRoutineSound = attack.isCampaignReaperRoutine(on: map)
        let usesWardenPulseSound = attack.isOrbitWardenPulse
        let usesTunnelEaterLungeSound = attack.isTunnelEaterLunge(on: map)
        let coreMove = attack.signature?.supplementalMove
        let suppressesHiveCoreWindAndFireSound = usesHiveCoreCycle && attack.boss == .core && (coreMove == .coreBrood || coreMove == .coreSweep)
        let workshopCue = attack.workshopPattern?.frame(at: attack.time)
        if attack.hasOpening && workshopCue == nil {
            let extraDamage = Int(((openingDamage(for: attack) - 1) * 100).rounded())
            return BossActionCue(title: attack.recoveryTitle ?? "Открыт уязвимый узел", hint: "Атакуйте · +\(extraDamage)% урона",
                                 stage: .recover, beat: nil, beatCount: 1, usesRailSound: false,
                                 usesHiveBaySound: usesHiveBaySound, usesMatriarchLeapSound: usesMatriarchLeapSound,
                                 usesDockkeeperShutterSound: usesDockkeeperShutterSound, usesReaperRoutineSound: usesReaperRoutineSound,
                                 usesWardenPulseSound: usesWardenPulseSound, usesTunnelEaterLungeSound: usesTunnelEaterLungeSound,
                                 suppressesHiveCoreWindAndFireSound: suppressesHiveCoreWindAndFireSound)
        }
        let stage = attack.pose(on: map).stage
        if let frame = workshopCue {
            let twinWeapon: WorkshopTwinWeapon? = attack.boss == .twins
                ? (attack.workshopPattern?.attackPart(for: frame.pass) == 0 ? .flame : .cryo) : nil
            return BossActionCue(title: frame.title, hint: frame.hint, stage: stage,
                                 beat: frame.passCount > 1 ? frame.pass + 1 : nil,
                                 beatCount: frame.passCount, usesRailSound: false, twinWeapon: twinWeapon)
        }
        let usesRailSound = attack.warnings.contains { warning in
            guard warning.kind != .hiveHatch else { return false }
            if case .lane = warning.shape { return true }
            return false
        }
        if let cryo = attack.cryoBaseline {
            let frame = cryo.presentation
            return BossActionCue(title: frame.title, hint: frame.hint, stage: stage,
                                 beat: frame.beatCount > 1 ? frame.beat : nil, beatCount: frame.beatCount,
                                 usesRailSound: cryo.move == .serpentLunge || cryo.move == .sluiceFlow)
        }
        if let move = attack.cryoStandardMove, attack.hammer != nil {
            let title = attack.hammer?.isSecondCharge == true ? "Повторный таран Ледокола" : move.title
            return BossActionCue(title: title, hint: move.hint, stage: stage, beat: nil, beatCount: 1,
                                 usesRailSound: usesRailSound)
        }
        if let hammer = attack.hammer {
            let instruction: (String, String) = switch hammer.move {
            case .charge: (hammer.isSecondCharge ? "Повторный таран" : "Таран",
                           map == .rust ? "Шагните поперёк полосы. Пресс прервёт таран" : "Шагните поперёк полосы")
            case .bays: ("Десант", "Отойдите от меток по бокам Молота")
            case .fissures: ("Волна разломов", "Уйдите вбок от цепочки кругов")
            }
            return BossActionCue(title: instruction.0, hint: instruction.1, stage: stage, beat: nil, beatCount: 1,
                                 usesRailSound: usesRailSound)
        }
        let signature = attack.signature
        if let move = signature?.supplementalMove, signature?.campaignFollowUp == nil {
            return BossActionCue(title: move.title, hint: move.hint, stage: stage, beat: nil, beatCount: 1,
                                 usesRailSound: usesRailSound,
                                 suppressesHiveCoreWindAndFireSound: suppressesHiveCoreWindAndFireSound)
        }
        let beat = signature?.beat ?? 0
        let marks = signature?.beats[beat] ?? []
        let beatCount = signature?.beats.count ?? 1
        if let move = signature?.campaignFollowUp {
            let title: String = switch (map, move) {
            case (.orbit, .dash): "Рывок Перехватчика"
            case (.orbit, .eggClutch): "Кладки Матки"
            case (.orbit, .leap): "Прыжок Матки"
            case (.hive, .dash): "Рывок Клинка"
            case (.hive, .lunge): "Бросок Пожирателя"
            default: move.title
            }
            let hint = map == .neon && move == .scythes ? "Уйдите с пути кос и атакуйте после их возврата" : move.hint
            return BossActionCue(title: title, hint: hint, stage: stage, beat: beatCount > 1 ? beat + 1 : nil,
                                 beatCount: beatCount,
                                 usesRailSound: usesRailSound && !usesDockkeeperShutterSound && !usesWardenPulseSound && !usesTunnelEaterLungeSound,
                                 usesMatriarchLeapSound: usesMatriarchLeapSound, usesDockkeeperShutterSound: usesDockkeeperShutterSound,
                                 usesReaperRoutineSound: usesReaperRoutineSound, usesWardenPulseSound: usesWardenPulseSound,
                                 usesTunnelEaterLungeSound: usesTunnelEaterLungeSound)
        }
        let raidLeaderAlive = map == .orbit && attack.boss == .hive && raidHasAttackLeader
        let instruction = BossAttackReadability.instruction(on: map, boss: attack.boss, beat: beat, marks: marks,
                                                          tethered: signature?.tether != nil,
                                                          sweeping: signature?.rotatesCoreBeams == true,
                                                          rustMove: signature?.rustMove, raidLeaderAlive: raidLeaderAlive)
        return BossActionCue(title: instruction.title ?? attack.cryoStandardMove?.title ?? map.bossDefinition(attack.boss).tactic,
                             hint: instruction.hint,
                             stage: stage, beat: beatCount > 1 ? beat + 1 : nil, beatCount: beatCount,
                             usesRailSound: usesRailSound, usesHiveBaySound: usesHiveBaySound)
    }

    private func openingDamage(for attack: BossAttack) -> Double {
        attack.recoveryDamage ?? (attack.safetyBonus ? 1.45 : map.bossDefinition(attack.boss).recoveryDamageMultiplier)
    }

    private var raidHasAttackLeader: Bool {
        guard let raid = orbitRaid, raid.phase == .approach || raid.phase == .windup else { return false }
        return units.contains { $0.id == raid.leader && $0.health > 0 }
    }

    public func step(seconds: Double, movement: Vector2, dash: Bool = false, overdrive: Bool = false) {
        guard phase == .playing, seconds.isFinite, seconds > 0 else { return }
        let safeMovement = movement.x.isFinite && movement.y.isFinite ? movement : .zero
        if checkpointJournal != nil {
            captureCheckpointPresentation()
            checkpointJournal?.recordStep(seconds: min(1, seconds), movement: safeMovement, dash: dash, overdrive: overdrive)
        }
        let input = safeMovement.point.clamped(radius: 1)
        var beginsPhaseBlink = false
        if !bossSalvagePending, overdriveIntro == nil, chassisAssemblies.isEmpty {
            if dash && (dashCharges > 0 || hasTurnDash) && dashRemaining <= 0 {
                dashFacing = input.normalized(or: facing)
                let takeoff = position
                let turnDash = evolutionCombat.move != nil && evolutionCombat.beginDash(from: takeoff, direction: dashFacing, time: time)
                beginChassisDash(direction: dashFacing)
                let blink = tryChassisPhaseBlink(direction: dashFacing) {
                    resolvePlayerPosition($0)
                }
                if let mount = chassisBuild?.hammerDrive {
                    if mount == .legs, blink {
                        hammerDriveCombat.endBlink(at: position, heading: dashFacing, time: time, power: chassisPower)
                    } else {
                        hammerDriveCombat.beginDash(mount, from: takeoff, at: time)
                    }
                }
                if blink {
                    if chassisBuild?.snakeDrive == .legs {
                        launchSnakeTail()
                    }
                    if chassisBuild?.spiderDrive == .legs { placeSpiderDashWeb() }
                    dashAfterimageTrail.recordBlink(from: takeoff, to: position, heading: dashFacing.direction, visualTime: visualTime)
                    phaseBlinkSplit = PhaseBlinkSplit(startedAt: visualTime, origin: takeoff.vector,
                                                     destination: position.vector, heading: dashFacing.direction)
                    beginsPhaseBlink = true
                } else {
                    phaseBlinkSplit = nil
                    if chassisCombat.spiderLeap != nil { dashAfterimageTrail.beginSpiderLeap() }
                }
                // Visual origin only. Replaying a checkpoint halfway through
                // the dash restores the same trail without storing any frames.
                dashLaunchPoint = blink || chassisCombat.spiderLeap != nil ? nil : takeoff.vector
                let travelTime = turnDash ? dashDuration * 0.62 : dashDuration
                dashRemaining = blink ? 0 : travelTime
                dashPoseDuration = travelTime
                dashPoseRemaining = blink ? 0 : travelTime + Self.dashSettleDuration
                if blink, evolutionCombat.move != nil { evolutionCombat.land(at: position, time: time) }
                if !turnDash {
                    if dashCharges == dashCapacity { dashRecovery = dashCooldown }
                    dashCharges -= 1
                }
                let invulnerability = chassisBuild?.parameters(for: .spiderLeap)?.number("invulnerability", default: 0.34) ?? 0.34
                immunity = max(immunity, turnDash ? min(0.20, invulnerability) : invulnerability)
            }
            if overdrive && overdriveCharge >= 100 && overdriveRemaining <= 0 {
                overdriveIntro = 0
            }
        }

        // The scene usually supplies one frame. Subdivision keeps collisions stable when delayed.
        var remaining = min(seconds, 1)
        while remaining > 1e-8 && phase == .playing {
            var dt = min(remaining, 1.0 / 60)
            if !bossSalvagePending, let intro = overdriveIntro {
                let boundary = overdriveRemaining > 0 ? Self.overdriveIntroDuration : Self.overdriveCommitAt
                dt = min(dt, boundary - intro)
            } else if chassisAssemblies.isEmpty, let workshopTrial {
                dt = min(dt, max(0, workshopTrial.duration - time))
            }
            visualTime += dt
            visualEvents.removeAll { visualTime - $0.time > Self.visualEventLife }
            dashAfterimageTrail.expire(at: visualTime)
            editionEvents.removeAll { visualTime - $0.visualTime > Self.editionEventLife }
            if armoryLoadout != nil {
                armory.effects.removeAll { visualTime - $0.time > $0.duration }
            }
            if chassisBuild != nil { trimChassisEffects() }
            if bossSalvagePending {
                // Keep wreck animation alive while the reward choice holds gameplay.
            } else if let intro = overdriveIntro {
                advanceOverdriveIntro(from: intro, by: dt)
            } else if !chassisAssemblies.isEmpty {
                advanceChassisAssembly(by: dt)
            } else {
                // In the authored tick the split starts after the existing split clock advances.
                if !beginsPhaseBlink, var split = phaseBlinkSplit {
                    split.elapsed += dt
                    phaseBlinkSplit = split.elapsed < PhaseBlinkSplit.duration ? split : nil
                }
                tick(dt, movement: input)
            }
            beginsPhaseBlink = false
            remaining -= dt
        }
    }

    public func choose(_ upgrade: Upgrade) {
        guard phase == .choosingUpgrade, choices.contains(upgrade), pendingLevels > 0 else { return }
        recordCheckpointCommand(.chooseUpgrade(upgrade))
        applyUpgrade(upgrade)
        pendingLevels -= 1
        presentChoices()
    }

    /// Claim a recovered drive, or change its mount from the pause panel.
    @discardableResult
    public func installHammerDrive(_ mount: BossSalvageMount) -> Bool {
        guard phase == .playing, result == nil, chassisAssemblies.isEmpty, var build = chassisBuild,
              snakeSalvageOrigin == nil, spiderSalvageOrigin == nil, hammerSalvageOrigin != nil || build.hammerDrive != nil,
              build.hammerDrive != mount else { return false }
        recordCheckpointCommand(.hammer(mount))
        build.hammerDrive = mount
        chassisBuild = build
        hammerSalvageOrigin = nil
        hammerDriveCombat.resetArming()
        snakeDriveCombat.clearStrike()
        spiderDriveCombat.clearWeb()
        resumeAfterSalvage()
        return true
    }

    @discardableResult
    public func installSnakeDrive(_ mount: SnakeSalvageMount) -> Bool {
        guard phase == .playing, result == nil, chassisAssemblies.isEmpty, var build = chassisBuild,
              hammerSalvageOrigin == nil, spiderSalvageOrigin == nil, snakeSalvageOrigin != nil || build.snakeDrive != nil,
              build.snakeDrive != mount else { return false }
        recordCheckpointCommand(.snake(mount))
        build.snakeDrive = mount
        chassisBuild = build
        snakeSalvageOrigin = nil
        snakeDriveCombat.clearStrike()
        hammerDriveCombat.resetArming()
        spiderDriveCombat.clearWeb()
        resumeAfterSalvage()
        return true
    }

    @discardableResult
    public func storeSnakeDrive() -> Bool {
        guard phase == .playing, result == nil, canOfferSalvage, snakeSalvageOrigin != nil else { return false }
        recordCheckpointCommand(.storeSnake)
        snakeSalvageOrigin = nil
        resumeAfterSalvage()
        return true
    }

    @discardableResult
    public func installSpiderDrive(_ mount: SpiderSalvageMount) -> Bool {
        guard phase == .playing, result == nil, chassisAssemblies.isEmpty, var build = chassisBuild,
              hammerSalvageOrigin == nil, snakeSalvageOrigin == nil,
              spiderSalvageOrigin != nil || (build.spiderDrive != nil && build.spiderDrive != mount) else { return false }
        recordCheckpointCommand(.spider(mount))
        build.spiderDrive = mount
        chassisBuild = build
        spiderSalvageOrigin = nil
        spiderDriveCombat.clearWeb()
        snakeDriveCombat.clearStrike()
        hammerDriveCombat.resetArming()
        resumeAfterSalvage()
        return true
    }

    @discardableResult
    public func storeSpiderDrive() -> Bool {
        guard phase == .playing, result == nil, canOfferSalvage, spiderSalvageOrigin != nil else { return false }
        recordCheckpointCommand(.storeSpider)
        spiderSalvageOrigin = nil
        resumeAfterSalvage()
        return true
    }

    private func resumeAfterSalvage() {
        guard overdriveIntro == nil, !bossSalvagePending else { return }
        if clearedCampaignBosses {
            completeCampaignVictory()
        } else if !replaysLegacySalvageTiming, pendingLevels > 0 || goldTrophies > 0 || pendingEvolutionBonus != nil {
            presentChoices()
        }
    }

    private func placeSpiderDashWeb() {
        let side = dashFacing.perpendicular * 52
        let start = (position - side).contained(in: Self.halfArena - 14)
        let end = (position + side).contained(in: Self.halfArena - 14)
        spiderDriveCombat.place(from: position, between: start, and: end, mount: .legs, at: time)
    }

    private func advanceSpiderDrive() {
        for (index, mount, center) in spiderDriveCombat.catchTargets(in: units, at: time) {
            electrifyThread(target: index, from: center)
            guard units[index].health > 0 else { continue }
            _ = applyWeaponDamage((mount == .legs ? 18 : 24) * chassisPower, to: index, critical: false)
            guard units[index].health > 0 else { continue }
            if units[index].isBossActor {
                applySlow(0.18, until: time + 0.6, to: index)
            } else if mount == .legs {
                applySlow(0.78, until: time + 1.25, to: index)
            } else {
                let offset = center - units[index].position
                shove(index, direction: offset.normalized(), force: min(185, offset.length * 3.2))
                applySlow(0.42, until: time + 0.9, to: index)
            }
        }
        guard chassisBuild?.spiderDrive == .back, spiderDriveCombat.canLaunchBack(at: time) else { return }
        let candidates = targets(from: position, within: 174, groundOnly: true).filter {
            units[$0].serpentJoint == nil && units[$0].kind != .egg && units[$0].kind != .coreNode
        }
        guard let first = candidates.first else { return }
        let anchor = units[first].position
        guard let second = candidates.dropFirst().first(where: {
            (34...116).contains((units[$0].position - anchor).length)
        }) else { return }
        spiderDriveCombat.place(from: position, between: anchor, and: units[second].position, mount: .back, at: time)
    }

    private func launchSnakeTail() {
        snakeDriveCombat.lash(from: position, facing: dashFacing, at: time,
                            ignited: enablesHybridTechniques && armoryLoadout?[.flamer] != nil)
    }

    private func advanceSnakeDrive() {
        if let strike = snakeDriveCombat.takeImpact(at: time) {
            let flamer = strike.ignited ? armoryLoadout?.strongest(.flamer) : nil
            for index in units.indices where units[index].health > 0 && units[index].phaseUntil <= time &&
                !units[index].isFieldCache && units[index].serpentJoint == nil && units[index].kind?.isAirborne != true {
                guard strike.contains(units[index].position, padding: units[index].radius) else { continue }
                let tail = strike.mount == .legs
                _ = applyWeaponDamage((tail ? 27 : 21) * chassisPower, to: index, critical: false)
                if flamer != nil { showTechnique(.fireTail, at: units[index].position) }
                guard units[index].health > 0 else { continue }
                applyCorrosion(tail ? 0.18 : 0.25, to: index)
                if let flamer { applyBurn(8 * weaponPower, mount: flamer, to: index) }
                if tail {
                    let center = BattlePoint(x: strike.origin.x, y: strike.origin.y)
                    shove(index, direction: (units[index].position - center).normalized(or: BattlePoint(angle: strike.heading)), force: 120)
                }
            }
        }
        if chassisBuild?.snakeDrive == .back, snakeDriveCombat.canLaunchBack(at: time),
           let index = targets(from: position, within: 210, groundOnly: true).first(where: { units[$0].serpentJoint == nil }) {
            snakeDriveCombat.fire(from: position, toward: units[index].position, at: time)
        }
    }

    func captureHammerDriveHit(at index: Int) {
        guard chassisBuild?.hammerDrive == .arms, units[index].kind?.isAirborne != true,
              !units[index].isFieldCache else { return }
        let target = units[index].position
        let heading = (target - position).normalized(or: dashFacing)
        hammerDriveCombat.armHit(from: target - heading * 12, to: target + heading * 80, time: time, power: chassisPower)
    }

    public func setChassisAssemblyReducedMotion(_ reduced: Bool) {
        reducesChassisAssemblyMotion = reduced
    }

    private func queueChassisAssemblies(_ changes: [ChassisAssembly.RankChange], montage: Bool = false, free: Bool = false) {
        guard !changes.isEmpty else { return }
        let first = chassisAssemblies.count
        func reveals(_ change: ChassisAssembly.RankChange) -> Bool {
            change.before.form != change.after.form ||
                (enablesEvolution && change.before.resolvedFormAppearance.family != change.after.resolvedFormAppearance.family)
        }
        let count = montage ? changes.reduce(0) { $0 + (reveals($1) ? 2 : 1) } : 1
        func queue(_ kind: ChassisAssembly.Kind, change: ChassisAssembly.RankChange, key: String) {
            chassisAssemblyID += 1
            let index = count > 1 ? chassisAssemblies.count - first + 1 : 1
            let compact = !isSandbox && discoveredChassisAssemblies.contains(key)
            let changesForm = kind == .form
            var packed = change.after
            if enablesEvolution, change.before.resolvedFormAppearance.family != change.after.resolvedFormAppearance.family {
                packed.setFormAppearance(.init(family: change.before.resolvedFormAppearance.family))
            }
            chassisAssemblies.append(ChassisAssembly(id: chassisAssemblyID, kind: kind,
                                                      before: changesForm ? packed : change.before, after: changesForm ? change.after : packed,
                                                      beforeForm: change.before.form,
                                                      afterForm: changesForm ? change.after.form : change.before.form,
                                                      compact: compact,
                                                      montageIndex: index, montageCount: count, startedAt: visualTime,
                                                      discoveryKey: key, extendedRepeat: uses074Rules, isFreeReward: free,
                                                      followedByForm: !changesForm && reveals(change)))
        }
        for change in changes {
            queue(.module(change.part), change: change, key: ChassisAssembly.moduleKey(change.after[change.part]))
            if reveals(change) {
                queue(.form, change: change, key: ChassisAssembly.formKey(change.after, robot: robot))
            }
        }
        if first == 0 { startChassisAssembly() }
    }

    private func startChassisAssembly() {
        guard let stage = chassisAssemblies.first else { return }
        chassisAssemblies[0].startedAt = visualTime
        guard case .module(let part) = stage.kind, var build = chassisBuild else { return }
        // A rank installs as its stage begins. Keep other fittings and any live edition on this part.
        let target = stage.after[part]
        let installed = ChassisModule(part: part, rank: target.rank, branch: target.branch,
                                      variant: build[part].variant, finish: target.finish)
        build.fit(installed ?? target)
        applyChassis(build, form: stage.beforeForm)
    }

    private func advanceChassisAssembly(by dt: Double) {
        let previous = chassisAssemblies[0]
        var stage = previous
        let delta = min(stage.duration - stage.elapsed, dt * stage.playbackRate(reducesMotion: reducesChassisAssemblyMotion))
        stage.elapsed += delta
        chassisAssemblies[0] = stage
        if stage.hasCommitted && !previous.hasCommitted { commitChassisAssembly(stage, showCue: true) }
        guard stage.elapsed >= stage.duration else { return }
        if !isSandbox, operationDirector == nil { discoveredChassisAssemblies.insert(stage.discoveryKey) }
        chassisAssemblies.removeFirst()
        if !chassisAssemblies.isEmpty {
            startChassisAssembly()
        } else if let finishAfterAssembly {
            finish(finishAfterAssembly.phase, operationOutcome: finishAfterAssembly.operationOutcome)
        } else if clearedCampaignBosses {
            completeCampaignVictory()
        } else {
            reconsiderCampaignEditionReserve()
            if !bossSalvagePending { presentChoices() }
        }
    }

    private func settleChassisAssemblies() {
        while let stage = chassisAssemblies.first {
            if !stage.hasCommitted { commitChassisAssembly(stage, showCue: false) }
            chassisAssemblies.removeFirst()
            startChassisAssembly()
        }
    }

    private func commitChassisAssembly(_ stage: ChassisAssembly, showCue: Bool) {
        if stage.kind == .form, let build = chassisBuild { applyChassis(build, form: stage.afterForm) }
        if showCue {
            chassisAssemblyCommit = ChassisAssemblyCommit(id: stage.id, kind: stage.kind, position: position.vector,
                                                          visualTime: visualTime, compact: stage.compact,
                                                          radius: stage.kind.impactRadius)
        }
        // The extra reveal and its free boss rank carry no blast damage.
        guard !stage.isFreeReward, !stage.isRecipeReveal else { return }
        // Apply the authored cap before might and the regular enemy damage pipeline.
        let base = stage.kind.impactDamage
        let might = stage.kind == .form ? 1 : sustainedWeaponPower
        for index in units.indices where units[index].health > 0 && !units[index].isFieldCache
            && units[index].serpentJoint == nil && units[index].phaseUntil <= time {
            let enemy = units[index]
            let offset = enemy.position - position
            guard offset.length <= stage.kind.impactRadius + enemy.radius else { continue }
            let capped = enemy.boss != nil || enemy.kind == .coreNode ? min(base, enemy.maxHealth * 0.03) : base
            guard damageUnit(at: index, amount: capped * might) else { continue }
            if enemy.boss == nil {
                let baseResistance: Double = switch enemy.kind {
                case .brute: 0.6
                case .charger: 0.4
                case .saucer: 0.72
                case .nest, .egg, .coreNode: 1
                default: 0
                }
                let resistance = baseResistance + (enemy.fieldElite == nil ? 0 : 0.5)
                if resistance < 1 { shove(index, direction: offset.normalized(), force: 420 * (1 - resistance)) }
            }
        }
        reapDestroyedUnits()
    }

    @discardableResult
    public func setBuildGoal(_ goal: BuildGoal?) -> Bool {
        guard !isSandbox, usesCampaignRewardRules, armoryLoadout != nil, result == nil,
              goal?.isAvailable(achievements: chassisAchievements) ?? true else { return false }
        if let goal, case .family = goal, buildGoalProgress(for: goal)?.status == .unavailable { return false }
        recordCheckpointCommand(.goal(goal))
        buildGoalDirector.select(goal)
        return true
    }

    public func buildGoalProgress(for goal: BuildGoal) -> BuildGoalProgress? {
        guard !isSandbox, usesCampaignRewardRules, let armoryLoadout, let chassisBuild else { return nil }
        let showingChoices = phase == .choosingUpgrade && pendingLevels > 0 && !armoryChoices.contains(where: \.isEvolution)
        return buildGoalDirector.progress(for: goal, loadout: armoryLoadout, chassis: chassisBuild,
                                          achievements: chassisAchievements, banished: banishedChoices,
                                          showingChoices: showingChoices, displayedChoices: showingChoices ? armoryChoices : [])
    }

    @discardableResult
    public func setEvolutionPlan(_ evolution: EvolutionID, at slot: MountSlot? = nil) -> Bool {
        let weapon = evolution.definition.weapon
        guard phase == .playing, !isSandbox, usesCampaignRewardRules,
              let loadout = armoryLoadout, let target = slot ?? loadout.nextMount(for: weapon)?.slot,
              let mount = loadout.resolved(weapon, at: target), mount.evolution == nil,
              weapon.evolutions.count > 1, weapon.evolutions.contains(evolution) else { return false }
        recordCheckpointCommand(.planMount(evolution, target))
        mountEvolutionPlans[target] = evolution
        return true
    }

    /// Optional use of the current level. A copy always starts at level one.
    /// No rolls are consumed just by inspecting sockets or dismissing the list.
    public var additionalMountChoices: [ArmoryChoice] {
        guard phase == .choosingUpgrade, pendingLevels > 0, chassisBranchOffer == nil,
              !armoryChoices.contains(where: \.isEvolution), let loadout = armoryLoadout else { return [] }
        var seen = Set<WeaponID>()
        var result = [ArmoryChoice]()
        for mount in loadout.weapons where seen.insert(mount.weapon).inserted {
            let weapon = mount.weapon
            guard armoryProgression.permits(weapon), !banishedChoices.contains("equip/\(weapon.rawValue)") else { continue }
            for slot in weapon.preferredSlots where loadout[slot] == nil {
                result.append(ArmoryChoice(kind: .equip(weapon, slot), level: 1, addressedSlot: slot))
            }
        }
        return result
    }

    private func rankOptions(for weapon: WeaponID, in loadout: RobotLoadout) -> [ArmoryChoice] {
        let limit = armoryProgression.levelLimit
        let single = loadout.singleMount(of: weapon) != nil
        return loadout.weapons.compactMap { mount -> ArmoryChoice? in
            guard mount.weapon == weapon, mount.evolution == nil, mount.level < limit else { return nil }
            let levels = patrolBonusReady && mount.level <= limit - 2 ? 2 : 1
            return ArmoryChoice(kind: .rankUp(weapon), level: mount.level + levels,
                                 addressedSlot: single ? nil : mount.slot)
        }.sorted { $0.level > $1.level }
    }

    /// The socket picker is a pure view of an already rolled card. It cannot
    /// turn an upgrade of a different weapon into a free choice of any mount.
    public func rankOptions(for choice: ArmoryChoice) -> [ArmoryChoice] {
        guard isChoosingArmoryLevel, case .rankUp(let weapon) = choice.kind,
              choice.addressedSlot != nil, armoryChoices.contains(choice), let loadout = armoryLoadout else { return [] }
        return rankOptions(for: weapon, in: loadout)
    }

    public var alternateRankChoices: [ArmoryChoice] {
        armoryChoices.flatMap { rankOptions(for: $0).dropFirst() }
    }

    public func choose(_ choice: ArmoryChoice) {
        guard phase == .choosingUpgrade, armoryChoices.contains(choice) || additionalMountChoices.contains(choice)
                || alternateRankChoices.contains(choice),
              var loadout = armoryLoadout else { return }
        recordCheckpointCommand(.chooseArmory(choice.id))
        switch choice.kind {
        case .evolve(let weapon, let path):
            guard goldTrophies > 0, loadout.evolve(weapon, at: choice.slot, into: path, catalystRanks: catalystRanks,
                                                  progression: armoryProgression) else { return }
            goldTrophies -= 1
            if let slot = loadout.resolved(weapon, at: choice.slot)?.slot { mountEvolutionPlans[slot] = nil }
        case .equip(let weapon, let slot):
            guard pendingLevels > 0, armoryProgression.permits(weapon), loadout.equip(weapon, in: slot) else { return }
            pendingLevels -= 1
        case .rankUp(let weapon):
            guard pendingLevels > 0, let original = loadout.resolved(weapon, at: choice.slot) else { return }
            let ranks = choice.level - original.level
            guard ranks == 1 || (ranks == 2 && patrolBonusReady) else { return }
            // Work on the local copy. No partially credited duplicate mount.
            for _ in 0..<ranks {
                guard loadout.rankUp(weapon, at: original.slot, progression: armoryProgression) else { return }
            }
            if ranks == 2 { patrolBonusReady = false }
            pendingLevels -= 1
        case .module(let module):
            guard pendingLevels > 0, var build = chassisBuild else { return }
            if build[module].rank + 1 == ChassisBuild.branchRank {
                let branches = build.availableBranches(for: module, achievements: chassisAchievements)
                guard !branches.isEmpty else { return }
                chassisBranchOffer = (module, armoryChoices)
                armoryChoices = guidedBranches(branches.map {
                    ArmoryChoice(kind: .branch(module, $0.id), level: ChassisBuild.branchRank)
                }, part: module)
                return
            }
            let before = build
            guard build.rankUp(module) else { return }
            queueChassisAssemblies([.init(part: module, before: before, after: build)])
            pendingLevels -= 1
        case .branch(let part, let branch):
            guard pendingLevels > 0 || bonusBranchBoss != nil, chassisBranchOffer?.part == part, var build = chassisBuild else { return }
            let before = build
            guard build.rankUp(part, branch: branch, achievements: chassisAchievements) else { return }
            chassisBranchOffer = nil
            let boss = bonusBranchBoss
            bonusBranchBoss = nil
            if let boss {
                lastEvolutionReward = .init(boss: boss, item: .part(part, build[part].rank), at: visualTime)
            } else { pendingLevels -= 1 }
            queueChassisAssemblies([.init(part: part, before: before, after: build)], free: boss != nil)
        case .upgrade(let upgrade):
            guard pendingLevels > 0 else { return }
            applyUpgrade(upgrade)
            pendingLevels -= 1
        case .expeditionFiller(let filler):
            guard pendingLevels > 0, supplementalExpeditionDirector != nil else { return }
            applySupplementalExpeditionFiller(filler)
            pendingLevels -= 1
        }
        armoryLoadout = loadout
        if chassisAssemblies.isEmpty {
            reconsiderCampaignEditionReserve()
            presentChoices()
        } else {
            choices.removeAll(keepingCapacity: true)
            armoryChoices.removeAll(keepingCapacity: true)
            phase = .playing
        }
    }

    /// The caller invokes this from the scene's suspended pause menu.
    @discardableResult
    public func installCampaignEditionReserve() -> Bool {
        let installed = updateCampaignEditions { editions, weapons, chassis in
            editions.installReserve(at: position.vector, visualTime: visualTime, weapons: &weapons, chassis: &chassis)
        }
        if installed { recordCheckpointCommand(.editionReserve) }
        return installed
    }

    func receiveCampaignEdition(_ trigger: CampaignEditionTrigger, at location: BattlePoint) {
        guard phase == .playing, usesCampaignRewardRules else { return }
        updateCampaignEditions { editions, weapons, chassis in
            editions.signal(trigger, at: location.vector, visualTime: visualTime, weapons: &weapons, chassis: &chassis) {
                self.random.next()
            }
        }
    }

    private func reconsiderCampaignEditionReserve() {
        guard campaignEditions.reserve != nil else { return }
        updateCampaignEditions { editions, weapons, chassis in
            editions.reconsiderReserve(at: position.vector, visualTime: visualTime, weapons: &weapons, chassis: &chassis) {
                self.random.next()
            }
        }
    }

    @discardableResult
    private func updateCampaignEditions(
        _ change: (inout CampaignEditionBattle, inout RobotLoadout, inout ChassisBuild) -> CampaignEditionEvent?
    ) -> Bool {
        guard !isSandbox, usesCampaignRewardRules, result == nil, var weapons = armoryLoadout, var chassis = chassisBuild,
              let event = change(&campaignEditions, &weapons, &chassis) else { return false }
        if weapons != armoryLoadout { armoryLoadout = weapons }
        if chassis != chassisBuild { applyChassis(chassis) }
        if editionEvents.count >= 12 { editionEvents.removeFirst() }
        editionEvents.append(event)
        return true
    }

    public func cancelChassisBranchChoice() {
        guard phase == .choosingUpgrade, bonusBranchBoss == nil, let offer = chassisBranchOffer else { return }
        recordCheckpointCommand(.cancelBranch)
        armoryChoices = offer.previous
        chassisBranchOffer = nil
    }

    @discardableResult
    func setChassisEdition(_ module: ChassisModule) -> Bool {
        guard var build = chassisBuild else { return false }
        let previous = build[module.part]
        let replacement = module.withFinish(previous.finish)
        guard previous.rank == replacement.rank, previous.branch == replacement.branch, previous != replacement else { return false }
        build.fit(replacement)
        applyChassis(build)
        return true
    }

    func replaceChassisFormAppearance(_ appearance: ChassisFormAppearance) -> Bool {
        guard phase == .playing, chassisAssemblies.isEmpty, result == nil, var build = chassisBuild,
              build.formAppearance != appearance else { return false }
        build.setFormAppearance(appearance)
        chassisBuild = build
        if enablesEvolution { evolutionCombat.fit(build.evolutionMove) }
        return true
    }

    private var isChoosingArmoryLevel: Bool {
        phase == .choosingUpgrade && chassisBranchOffer == nil && pendingLevels > 0
            && !armoryChoices.isEmpty && !armoryChoices.contains(where: \.isEvolution)
    }

    private var nextArmoryReroll: ArmoryRoll? {
        guard rerollsRemaining > 0, isChoosingArmoryLevel, let armoryLoadout else { return nil }
        let next = makeArmoryRoll(for: armoryLoadout)
        let currentIDs = Set(armoryChoices.map(\.id))
        return next.choices.contains { !currentIDs.contains($0.id) } ? next : nil
    }

    @discardableResult
    public func rerollArmoryChoices() -> Bool {
        guard let next = nextArmoryReroll else { return false }
        recordCheckpointCommand(.reroll)
        applyArmoryRoll(next)
        rerollsRemaining -= 1
        return true
    }

    // Older journals paid even for repeats. Replay the recorded draw exactly to preserve their signatures.
    func replayArmoryReroll() -> Bool {
        guard rerollsRemaining > 0, isChoosingArmoryLevel else { return false }
        presentChoices()
        rerollsRemaining -= 1
        return true
    }

    private var banishableArmoryChoices: [ArmoryChoice] {
        guard banishesRemaining > 0, isChoosingArmoryLevel, armoryChoices.count > 1 else { return [] }
        return armoryChoices.filter { $0.canBeBanished }
    }

    @discardableResult
    public func banish(_ choice: ArmoryChoice) -> Bool {
        guard banishableArmoryChoices.contains(choice) else { return false }
        recordCheckpointCommand(.banish(choice.id))
        return replayArmoryBanish(choice)
    }

    // Older campaign journals also allowed removing a single remaining option.
    func replayArmoryBanish(_ choice: ArmoryChoice) -> Bool {
        guard banishesRemaining > 0, isChoosingArmoryLevel, armoryChoices.contains(choice), choice.canBeBanished else {
            return false
        }
        banishedChoices.insert(choice.banishKey)
        banishesRemaining -= 1
        presentChoices()
        return true
    }

    private func applyUpgrade(_ upgrade: Upgrade) {
        if upgrade != .repair { upgrades[upgrade, default: 0] += 1 }
        switch upgrade {
        case .repair: health = min(maxHealth, health + maxHealth * 0.30)
        case .armor:
            maxHealth += 14
            health = min(maxHealth, health + 14)
        default: break
        }
    }

    func applyChassis(_ build: ChassisBuild, form: ChassisForm? = nil) {
        let previousHealthBonus = chassisAttributes[.maxHp].rounded()
        let previousCooldown = dashCooldown
        if !build.spiderIgnoresSlow {
            chassisCombat.spiderMotion = SpiderGaitMotion()
        }
        if build.parameters(for: .spiderLeap) == nil {
            chassisCombat.spiderLeap = nil
            chassisCombat.lift = 0
        }
        chassisBuild = build
        if enablesEvolution { evolutionCombat.fit(build.evolutionMove) }
        let activeForm = form ?? chassisAssemblies.first?.displayForm ?? build.form
        var attributes = build.stats(for: activeForm).values
        attributes.merge(expeditionFillerModifiers, uniquingKeysWith: +)
        if let campaignProtocol { attributes.merge(campaignProtocol.modifiers, uniquingKeysWith: +) }
        chassisAttributes = ChassisStats(attributes)
        let healthBonus = chassisAttributes[.maxHp].rounded() - previousHealthBonus
        maxHealth = max(20, maxHealth + healthBonus)
        health = min(maxHealth, health + max(0, healthBonus))
        dashCharges = min(dashCharges, dashCapacity)
        if dashCharges < dashCapacity {
            dashRecovery = dashRecovery > 0 ? dashRecovery * dashCooldown / previousCooldown : dashCooldown
        } else {
            dashRecovery = 0
        }
    }

    private var dashCapacity: Int { max(1, 1 + Int(chassisAttributes[.dashCharges].rounded())) }

    private var dashCooldown: Double {
        Self.dashCooldown * max(0.3, 1 - chassisAttributes[.dashCd]) * (chassisBuild?.dashRecoveryMultiplier ?? 1)
            * (campaignProtocol?.dashRecoveryMultiplier ?? 1)
    }

    private var dashDuration: Double { chassisBuild?.dashDuration ?? Self.dashDuration }

    private var overdriveDuration: Double { max(1, robot.data.overdriveDuration + chassisAttributes[.odDur]) }

    public func setPrototypeOverdriveViewport(_ viewport: PrototypeOverdriveViewport?) {
        prototypeOverdriveCombat.viewport = viewport
    }

    public func makeCheckpoint() -> BattleCheckpoint? {
        guard checkpointJournal != nil, let moment = currentCheckpointMoment() else { return nil }
        captureCheckpointPresentation()
        return checkpointJournal?.checkpoint(elapsed: moment.elapsed, level: moment.level, signature: moment.signature)
    }

    var acceptsCheckpointInput: Bool { phase == .playing && result == nil }

    func attachCheckpointJournal(_ journal: BattleCheckpointJournal) {
        checkpointJournal = journal
        checkpointJournal?.rebasePresentation(viewport: prototypeOverdriveCombat.viewport, docks: armory.triangleDockOffsets,
                                              reducedMotion: reducesChassisAssemblyMotion)
    }

    func recordCheckpointCommand(_ command: BattleCheckpointCommand) {
        guard checkpointJournal != nil else { return }
        captureCheckpointPresentation()
        checkpointJournal?.recordCommand(command)
    }

    private func captureCheckpointPresentation() {
        checkpointJournal?.capturePresentation(viewport: prototypeOverdriveCombat.viewport, docks: armory.triangleDockOffsets,
                                               reducedMotion: reducesChassisAssemblyMotion)
    }

    func currentCheckpointMoment() -> (elapsed: Double, level: Int, signature: UInt64)? {
        guard result == nil, phase == .playing || phase == .choosingUpgrade else { return nil }
        var digest = BattleCheckpointSignature()
        digest.add(map.rawValue)
        digest.add(robot.rawValue)
        digest.add(isQuickSortie ? 1 : 0)
        digest.add(time)
        digest.add(visualTime)
        digest.add(phase.rawValue)
        digest.add(position.vector)
        digest.add(facing.vector)
        digest.add(health)
        digest.add(maxHealth)
        digest.add(random.checkpointState)
        digest.add(nextID)
        digest.add(nextVisualEventID)
        digest.add(level)
        digest.add(pendingLevels)
        digest.add(experience)
        digest.add(experienceGoal)
        digest.add(kills)
        digest.add(bossesDefeated)
        digest.add(scrap)
        digest.add(goldTrophies)
        digest.add(rerollsRemaining)
        digest.add(banishesRemaining)
        digest.add(revivesRemaining)
        digest.add(dashCharges)
        digest.add(dashRemaining)
        digest.add(dashRecovery)
        digest.add(overdriveCharge)
        digest.add(overdriveRemaining)
        digest.add(overdriveIntro ?? -1)
        digest.add(reducesChassisAssemblyMotion ? 1 : 0)
        digest.add(prototypeOverdriveCombat.viewport == nil ? 0 : 1)
        if let viewport = prototypeOverdriveCombat.viewport {
            digest.add(viewport.center)
            digest.add(viewport.halfExtent)
        }
        for slot in MountSlot.allCases {
            if let offsets = armory.triangleDockOffsets[slot] {
                digest.add(slot.rawValue)
                digest.add(offsets.primary)
                digest.add(offsets.secondary == nil ? 0 : 1)
                if let secondary = offsets.secondary { digest.add(secondary) }
            }
        }
        digest.add(hammerSalvageOrigin == nil ? 0 : 1)
        digest.add(hammerSalvageOrigin ?? .zero)
        digest.add(snakeSalvageOrigin == nil ? 0 : 1)
        digest.add(snakeSalvageOrigin ?? .zero)
        if tuning.offersSpiderSalvage || chassisBuild?.spiderDrive != nil {
            digest.add("spider")
            digest.add(spiderSalvageOrigin == nil ? 0 : 1)
            digest.add(spiderSalvageOrigin ?? .zero)
            digest.add(chassisBuild?.spiderDrive?.rawValue ?? "")
            spiderDriveCombat.addCheckpointState(to: &digest)
        }
        if enablesEvolution {
            digest.add("field-evolution-1")
            digest.add(pendingEvolutionBonus ?? 0)
            digest.add(bonusBranchBoss ?? 0)
            evolutionCombat.addCheckpointState(to: &digest)
        }
        if let pattern = vanguardPattern {
            digest.add("field-patrol-1")
            digest.add(pattern.index)
            digest.add(patrolBonusReady ? 1 : 0)
            digest.add(lastPatrolReward)
        }
        digest.add(buildGoalDirector.goal?.id ?? "")
        digest.add(armoryChoices.count)
        for choice in armoryChoices { digest.add(choice.id) }
        if let chassis = chassisBuild {
            for module in chassis.modules {
                digest.add(module.part.rawValue)
                digest.add(module.rank)
                digest.add(module.branch?.rawValue ?? "")
                digest.add(module.variant ?? "")
                digest.add(module.finish?.rawValue ?? "")
            }
            digest.add(chassis.formAppearance.family?.rawValue ?? "")
            digest.add(chassis.formAppearance.profile.rawValue)
            digest.add(chassis.formAppearance.usesAutomaticFamily ? 1 : 0)
            digest.add(chassis.hammerDrive?.rawValue ?? "")
            digest.add(chassis.snakeDrive?.rawValue ?? "")
        }
        let weapons = armoryLoadout?.weapons ?? []
        digest.add(weapons.count)
        for weapon in weapons {
            digest.add(weapon.weapon.rawValue)
            digest.add(weapon.slot.rawValue)
            digest.add(weapon.level)
            digest.add(weapon.evolution?.rawValue ?? "")
            digest.add(weapon.variant ?? "")
            digest.add(mountEvolutionPlans[weapon.slot]?.rawValue ?? "")
            digest.add(armory.weapons[weapon.slot]?.cooldown ?? -1)
        }
        digest.add(chassisAssemblies.count)
        for assembly in chassisAssemblies {
            digest.add(assembly.id)
            digest.add(assembly.elapsed)
        }
        digest.add(attack?.boss.rawValue ?? "")
        digest.add(attack?.phase ?? 0)
        digest.add(attack?.time ?? 0)
        digest.add(attack?.motionTime ?? 0)
        digest.add(attack?.warnings.count ?? 0)
        digest.add(units.count)
        for unit in units {
            digest.add(unit.id)
            digest.add(unit.kind?.rawValue ?? "")
            digest.add(unit.boss?.rawValue ?? "")
            digest.add(unit.position.vector)
            digest.add(unit.heading)
            digest.add(unit.health)
            digest.add(unit.phaseUntil)
            digest.add(unit.shotCooldown)
            digest.add(unit.freezeUntil)
            digest.add(unit.corrosionUntil)
        }
        digest.add(shots.count)
        for shot in shots {
            digest.add(shot.id)
            digest.add(shot.position.vector)
            digest.add(shot.velocity.vector)
            digest.add(shot.remaining)
            digest.add(shot.hitsLeft)
        }
        digest.add(loot.count)
        for item in loot {
            digest.add(item.id)
            digest.add(item.kind.rawValue)
            digest.add(item.position.vector)
            digest.add(item.value)
        }
        return (time, level, digest.value)
    }

    public func withdraw() {
        guard phase == .playing || phase == .choosingUpgrade else { return }
        settleChassisAssemblies()
        if clearedCampaignBosses {
            completeCampaignVictory(settling: true)
        } else {
            finish(finishAfterAssembly?.phase ?? .withdrawn, operationOutcome: finishAfterAssembly?.operationOutcome)
        }
    }

    private func advanceOverdriveIntro(from previous: Double, by dt: Double) {
        let elapsed = previous + dt
        if overdriveRemaining <= 0 && elapsed + 1e-8 >= Self.overdriveCommitAt {
            overdriveRemaining = overdriveDuration
            overdriveCharge = 0
            if campaignProtocol == .coreShield {
                protocolCombat.startShield(at: time)
                let center = position
                shots.removeAll { CampaignProtocolCombat.clears($0, around: center) }
                for index in units.indices {
                    let force = CampaignProtocolCombat.shieldPush(for: units[index], around: center, at: time)
                    if force > 0 {
                        shove(index, direction: (units[index].position - center).normalized(), force: force)
                    }
                }
            }
            if armoryLoadout != nil {
                beginPrototypeOverdrive(&prototypeOverdriveCombat)
                let pulse = PrototypeOverdrive.activationPulse
                let damage = pulse.damage * weaponPower / PrototypeOverdrive.damageMultiplier
                for index in targets(from: position, within: pulse.radius) {
                    applyWeaponDamage(damage, to: index, critical: false)
                    let push = (units[index].position - position).normalized(or: facing)
                    shove(index, direction: push, force: pulse.knockback)
                }
            } else {
                for index in units.indices where (units[index].position - position).length < 170 {
                    damageUnit(at: index, amount: 30 * robot.data.damageMultiplier * (1 + permanentUpgrades.damage))
                }
            }
            reapDestroyedUnits()
            guard phase == .playing else {
                overdriveIntro = nil
                return
            }
        }
        if elapsed + 1e-8 >= Self.overdriveIntroDuration {
            overdriveIntro = nil
            if clearedCampaignBosses { completeCampaignVictory() }
        } else {
            overdriveIntro = elapsed
        }
    }

    private func tick(_ dt: Double, movement: BattlePoint) {
        time += dt
        immunity = max(0, immunity - dt)
        health = min(maxHealth, health + (permanentUpgrades.regeneration + chassisAttributes[.regen]) * dt)
        if dashCharges < dashCapacity {
            dashRecovery = max(0, dashRecovery - dt)
            if dashRecovery <= 0 {
                dashCharges += 1
                if dashCharges < dashCapacity { dashRecovery = dashCooldown }
            }
        }
        if overdriveRemaining > 0 {
            overdriveRemaining = max(0, overdriveRemaining - dt)
            if overdriveRemaining <= 0 { immunity = max(immunity, 0.8) }
        } else {
            overdriveCharge = min(100, overdriveCharge + dt * 0.12 * chargeMultiplier)
        }
        let dashStep = min(dt, dashRemaining)
        let undilatedSpeed = undilatedWalkingSpeed
        let walkingSpeed = undilatedSpeed * terrainWalkingScale
        let previousPosition = position
        let dashSpeed = 640 * (chassisBuild?.dashSpeedMultiplier ?? 1)
        let nextPosition = position + dashFacing * (dashSpeed * dashStep) + movement * (walkingSpeed * (dt - dashStep))
        position = resolvePlayerPosition(nextPosition)
        if dashStep > 0, chassisCombat.spiderLeap != nil {
            dashAfterimageTrail.recordSpiderStep(from: previousPosition, to: position, heading: dashFacing.direction,
                                                gameplayTime: time, visualTime: visualTime)
        }
        dashRemaining = max(0, dashRemaining - dt)
        dashPoseRemaining = max(0, dashPoseRemaining - dt)
        if dashPoseRemaining <= 0 { dashLaunchPoint = nil }
        if movement.length > 0.12 { facing = movement.normalized() }
        let displacement = position - previousPosition
        let playerVelocity = displacement * (1 / dt)
        if supplementalExpeditionDirector != nil { runSupplementalExpedition(dt, velocity: playerVelocity) }
        else if supplementalArenaDirector != nil { deploySupplementalArenaWaves() }
        else if workshopTrial != nil { deployWorkshopWaves() }
        else if isSandbox { runSandboxDirector() }
        else if operationDirector != nil { runOperationWaves(dt, velocity: playerVelocity) }
        else { runDirector(dt, velocity: playerVelocity, priorPlayerPosition: previousPosition) }
        guard phase == .playing else { return }
        if operationDirector != nil { deployOperationRaid() }
        advanceBossLifecycle()
        advanceBossPacing(dt)
        if armoryLoadout != nil { advancePrototypeOverdrive(dt, state: &prototypeOverdriveCombat) }
        let supplementalHazard = advanceSupplementalArenaHazards()
        guard phase == .playing else { return }
        advancePlayerOrientation(dt, movement: movement)
        moveUnits(dt, playerVelocity: playerVelocity, supplementalHazard: supplementalHazard)
        guard phase == .playing else { return }
        let travel = position - previousPosition
        if evolutionCombat.move != nil {
            if dashStep > 0, dashRemaining <= 0 { evolutionCombat.land(at: position, time: time) }
            advanceEvolution(dt: dt, movement: movement, travel: travel, dashing: dashStep > 0)
        }
        if dashStep > 0, dashRemaining <= 0, chassisBuild?.hammerDrive == .legs {
            hammerDriveCombat.endDash(at: position, time: time, power: chassisPower)
        }
        if dashStep > 0, dashRemaining <= 0, chassisBuild?.snakeDrive == .legs {
            launchSnakeTail()
        }
        if dashStep > 0, dashRemaining <= 0, chassisBuild?.spiderDrive == .legs { placeSpiderDashWeb() }
        if let build = chassisBuild, build.spiderIgnoresSlow {
            let groundedWalking = !build.hovers && dashStep == 0
                && (dashPoseRemaining <= 0 || build.parameters(for: .spiderLeap) != nil)
            chassisCombat.spiderMotion.advance(seconds: dt, displacement: travel, input: movement.length,
                                               walkingSpeed: walkingSpeed, bobSpeed: undilatedSpeed,
                                               legsHeading: orientationMotion.pose.legsHeading,
                                               modelScale: ChassisGait.modelScale(robot: robot, formScale: build.form.scale),
                                               walkingAllowed: groundedWalking)
        }
        let walked = min(movement.length * walkingSpeed * (dt - dashStep), travel.length)
        if chassisBuild != nil {
            advanceChassis(dt, walked: walked, motion: movement, dashDirection: dashFacing,
                           dashing: dashStep > 0, endedDash: dashStep > 0 && dashRemaining <= 0)
        }
        if armoryLoadout != nil {
            runArmory(dt, walked: walked,
                      walkingDirection: (position - previousPosition).normalized(or: facing))
            if prototypeSwarm != nil && overdriveRemaining > 0 { hitWithDrones(includeBase: false) }
        } else {
            firePlayer(dt)
        }
        moveShots(dt)
        // Pulls and thrown units can change position again after movement.
        if armoryLoadout?[.magnet] != nil || armory.fields.contains(where: { $0.pull > 0 }) {
            resolveGroundContacts(playerStep: .zero, carried: magnetizedRaidUnits, padding: chassisPadding)
        }
        observeWorkshopAbilityEffects()
        guard phase == .playing else { return }
        advanceStatusReactionPools()
        if !isSandbox && supplementalExpeditionDirector == nil { advanceCampaignRelay(dt) }
        for hit in hammerDriveCombat.advance(to: time, units: units) {
            _ = damageUnit(at: hit.index, amount: hit.damage)
        }
        if chassisBuild?.snakeDrive != nil { advanceSnakeDrive() }
        if chassisBuild?.spiderDrive != nil { advanceSpiderDrive() }
        reapDestroyedUnits()
        guard phase == .playing, chassisAssemblies.isEmpty, !bossSalvagePending else { return }
        observeWorkshopBenchmark(dt)
        if supplementalArenaDirector != nil {
            supplementalArenaDirector?.visit(position)
            if supplementalArenaDirector?.result.isComplete == true { finish(.victory) }
            return
        }
        if let workshopTrial {
            let finishingWeapon: WeaponProjectileStyle? = switch workshopTrial.abilityTrial {
            case .twinVolt, .prism: .bolt
            case .grenade: .grenade
            default: nil
            }
            let finishingShot = finishingWeapon.map { style in shots.contains { $0.armory?.style == style } } ?? false
            if workshopTrial.deployedAllWaves && units.isEmpty && !finishingShot { finish(.victory) }
            else if time + 1e-8 >= workshopTrial.duration { finish(.withdrawn) }
            return
        }
        gatherLoot(dt)
        // Early kills train the first module even when their drops are behind the opening crowd.
        // Ordinary experience remains the only source of subsequent levels.
        if tuning.earnedFirstUpgrade == true, campaignRoute != nil, armoryLoadout != nil,
           level == 1, kills >= 3, time + 1e-8 >= 22 {
            experience = experienceGoal
            advanceExperienceLevels()
        }
        if let victoryAt = supplementalExpeditionDirector?.victoryAt, time + 1e-8 >= victoryAt {
            finish(.victory)
            return
        }
        if operationDirector != nil {
            let flowing = operationCurrentFlowing
            operationDirector?.advance(dt: dt, position: position, flowing: flowing)
            if let outcome = operationDirector?.outcome(at: time) {
                finish(outcome == .complete ? .victory : .defeated, operationOutcome: outcome)
                return
            }
        }
        if isQuickSortie && time + 1e-8 >= BattleConfiguration.quickSortieDuration {
            finish(.withdrawn)
            return
        }
        if chassisAssemblies.isEmpty, pendingLevels > 0 || goldTrophies > 0 || pendingEvolutionBonus != nil { presentChoices() }
    }

    private func advancePlayerOrientation(_ dt: Double, movement: BattlePoint) {
        var target: Double?
        var nextThreat: Int?
        let guided = usesMountTracking && !replaysPreviousArmory
        var nearest = Double.infinity
        for unit in units where unit.health > 0 && !unit.isFieldCache {
            let inBossIntermission = unit.boss != nil && unit.phaseUntil > time
            guard unit.phaseUntil <= time || inBossIntermission else { continue }
            let offset = unit.position - position
            let distance = offset.dot(offset)
            guard distance <= 560 * 560 else { continue }
            let priority: Double
            if inBossIntermission { priority = 3 }
            else if operationDirector != nil, unit.id == orbitRaid?.leader { priority = 0.05 }
            else if unit.isBossActor || unit.fieldElite?.isLieutenant == true || unit.kind == .coreNode { priority = 0.3 }
            else { priority = unit.kind == .nest ? 0.55 : 1 }
            // Nearly equidistant walkers often alternate by less than a
            // pixel. A small hysteresis keeps the bearings stable without
            // making a distant/defeated unit win over a real new threat.
            let score = distance * priority * (guided && unit.id == trackedThreat ? 0.79 : 1)
            if score < nearest {
                nearest = score
                nextThreat = unit.id
                target = offset.direction
            }
        }
        trackedThreat = nextThreat
        let lock = playerOrientationWeaponLock
        orientationMotion.advance(seconds: dt, time: time, movement: movement,
                                  target: guided ? lock ?? target : target, weaponLock: lock, articulated:guided)
    }

    private var playerOrientationWeaponLock: Double? {
        guard let loadout = armoryLoadout else { return nil }
        // Keep the torso behind a live pair of nozzles, even when the
        // nearest enemy changes sides or the pilot backpedals.
        if usesMountTracking, !replaysPreviousArmory {
            var pending: (until: Double, aim: Double)?
            for mount in loadout.weapons where mount.weapon == .blaster || mount.weapon == .beltgun || mount.weapon == .volt || mount.weapon == .saw {
                guard let state=armory.weapons[mount.slot],state.evolution==mount.evolution,
                      let expiry=state.primedUntil,expiry<(pending?.until ?? .infinity) else { continue }
                pending=(expiry,state.aim.direction)
            }
            // An active jet has first refusal, but it cannot indefinitely
            // starve an opposite barrel when its own target has escaped.
            if let pending,pending.until<=time {return pending.aim}
            for mount in loadout.weapons where mount.weapon == .flamer && mount.evolution == nil {
                if let state = armory.weapons[mount.slot], state.evolution == nil,
                   state.active > 0 || state.primedUntil != nil { return state.aim.direction }
            }
            for mount in loadout.weapons where mount.weapon == .cryo {
                if let state = armory.weapons[mount.slot], state.evolution == mount.evolution,
                   state.active > 0 || state.primedUntil != nil { return state.aim.direction }
            }
            if let pending {return pending.aim}
        }
        for mount in loadout.weapons {
            guard let state = armory.weapons[mount.slot], state.evolution == mount.evolution else { continue }
            switch mount.weapon {
            case .beltgun, .cannon:
                if state.shots > 0 { return state.aim.direction }
            case .rail where usesMountTracking && !replaysPreviousArmory && state.shots > 0:
                return state.aim.direction
            case .saw where usesMountTracking && !replaysPreviousArmory && state.shots > 0:
                return state.aim.direction
            case .shock where mount.evolution == .faultline && state.shots > 0:
                return state.aim.direction
            case .magnet where !state.held.isEmpty && (mount.evolution == .magRail ||
                (mount.evolution == nil && usesMountTracking && !replaysPreviousArmory)):
                if units.contains(where: { $0.health > 0 && state.held.contains($0.id) }) {
                    return state.aim.direction
                }
            default:
                break
            }
        }
        if usesMountTracking && !replaysPreviousArmory {
            // Keep the gunner braced through the last round. This uses the
            // same clock as the piston, including time dilation and pauses.
            for signal in armory.mountSignals.reversed() where signal.weapon == .cannon || signal.weapon == .beltgun || signal.weapon == .blaster || signal.weapon == .volt || signal.weapon == .rail {
                guard case .recoil = signal.action, signal.progress(at: visualTime) < 0.88,
                      let mount = loadout[signal.slot], mount.weapon == signal.weapon,
                      mount.evolution == signal.evolution else { continue }
                return signal.heading
            }
        }
        return nil
    }

    private func rank(_ upgrade: Upgrade) -> Int { upgrades[upgrade, default: 0] }

    public var undilatedWalkingSpeed: Double {
        let baseSpeed = robot.data.moveSpeed * (1 + Double(rank(.servos)) * 0.09)
            + 150 * (permanentUpgrades.moveSpeed + chassisAttributes[.speed])
        return baseSpeed * (chassisBuild?.moveSpeedMultiplier ?? 1) * (armoryLoadout == nil ? 1 : prototypeWalkingMultiplier)
    }

    private var chargeMultiplier: Double {
        let reactor = enablesEvolution ? chassisBuild?.reactor.chargeBonus ?? 0 : 0
        return 1 + Double(rank(.capacitor)) * 0.12 + permanentUpgrades.overdriveCharge + chassisAttributes[.odRate] + reactor
    }

    func issueID() -> Int {
        nextID += 1
        return nextID
    }

    private func emitVisualEvent(_ kind: BattleVisualEventKind, at point: BattlePoint, heading: Double, radius: Double,
                                 altitude: Double = 0, bossBreak: BossBreakPresentation? = nil) {
        nextVisualEventID += 1
        if visualEvents.count >= Self.maxVisualEvents { visualEvents.removeFirst() }
        visualEvents.append(BattleVisualEvent(id: nextVisualEventID, kind: kind, time: visualTime,
                                              position: point.vector, heading: heading, radius: radius, altitude: altitude,
                                              bossBreak: bossBreak))
    }

    private var scheduledBosses: [BossID] {
        isQuickSortie ? BattleConfiguration.quickSortieBosses : map.data.bosses
    }

    private var clearedCampaignBosses: Bool {
        workshopTrial == nil && supplementalArenaDirector == nil && supplementalExpeditionDirector == nil
            && operationDirector == nil && bossesDefeated == scheduledBosses.count
    }

    private func completeCampaignVictory(settling: Bool = false) {
        guard result == nil else { return }
        guard spiderSalvageOrigin == nil || settling else { return }
        if campaignFinalTrophy == nil { campaignFinalTrophy = awardTrophy(.campaignFinal) }
        if settling { settleChassisAssemblies() }
        guard chassisAssemblies.isEmpty else {
            phase = .playing
            choices.removeAll(keepingCapacity: true)
            armoryChoices.removeAll(keepingCapacity: true)
            return
        }
        if campaignFinalTrophy != nil { reconsiderCampaignEditionReserve() }
        finish(.victory)
    }

    private func finish(_ requestedState: BattlePhase, operationOutcome: OperationOutcome? = nil) {
        guard result == nil else { return }
        guard chassisAssemblies.isEmpty else {
            finishAfterAssembly = (requestedState, operationOutcome)
            return
        }
        finishAfterAssembly = nil
        let won = clearedCampaignBosses || supplementalExpeditionDirector?.result.isComplete == true
        let state: BattlePhase = won ? .victory : requestedState
        observeWorkshopAbilityEffects()
        phase = state
        spiderSalvageOrigin = nil
        choices.removeAll()
        armoryChoices.removeAll()
        chassisBranchOffer = nil
        if usesCampaignRewardRules, !isSandbox, armoryLoadout != nil, let settlement = campaignEditions.settle() {
            scrap += settlement.scrap
        }
        if supplementalExpeditionDirector != nil { scrap += supplementalExpeditionSettlementBonus() }
        let operationResult = operationProgress.map { progress in
            OperationResult(operation: progress.id, outcome: operationOutcome ?? (state == .withdrawn ? .withdrawn : .defeat),
                            elapsed: progress.elapsed, progress: progress.progress, level: level, kills: kills,
                            hp: health, goals: progress.goals)
        }
        let expedition = supplementalExpeditionDirector?.result
        let location = expedition.map { LastCombatBuild.Location.expedition($0.id) }
            ?? (isQuickSortie ? .quickSortie : .campaign(map))
        let lastCombatBuild = operationResult == nil && !isSandbox
            ? LastCombatBuild(location: location, robot: robot, loadout: armoryLoadout, chassis: chassisBuild) : nil
        let benchmarkMetrics = workshopTrial?.benchmark?.receipt(for: state, elapsed: time)
        workshopTrial?.benchmark = nil
        let elapsed = operationResult?.elapsed ?? (isQuickSortie ? min(time, BattleConfiguration.quickSortieDuration) : time)
        result = BattleResult(phase: state, map: map, robot: robot, elapsed: elapsed,
                              kills: kills, bossesDefeated: bossesDefeated, scrap: operationResult == nil && !isSandbox ? scrap : 0,
                              level: level, operation: operationResult, relaysCaptured: campaignRelay.capturedCount,
                              abilityTrial: workshopTrial?.abilityResult, finalTrophy: campaignFinalTrophy,
                              supplementalArena: supplementalArenaDirector?.result,
                              supplementalExpedition: expedition, isPractice: isSandbox,
                              winningBuild: winningBuild, lastCombatBuild: lastCombatBuild,
                              workshopBenchmarkMetrics: benchmarkMetrics, isQuickSortie: isQuickSortie)
    }

    var relayWaveMode: CampaignWaveMode { operationDirector == nil ? .campaign : .standard }

    func applyRelayPlayerReward(_ reward: CampaignRelayReward) {
        switch reward {
        case .repair: health = min(maxHealth, health + maxHealth * 0.4)
        case .overdrive:
            if overdriveRemaining <= 0 { overdriveCharge = min(100, overdriveCharge + 60) }
        case .cache:
            scrap += CampaignRewards.scaledScrap(22 + time / 60 * 3, on: map,
                                                 bonus: permanentUpgrades.scrap + chassisAttributes[.greed])
        case .strike, .surge: break
        }
    }

    private func hurt(_ amount: Double, attacker: Int? = nil) -> Bool {
        guard phase == .playing, immunity <= 0, dashRemaining <= 0, overdriveRemaining <= 0,
              !isSandbox || workshopTrial != nil || supplementalArenaDirector != nil else { return false }
        if interceptChassisDamage() { return false }
        let armor = robot.data.armor + Double(rank(.armor)) + permanentUpgrades.armor + chassisAttributes[.armor]
        let sectorDamage = operationDirector == nil ? 1 : CampaignWaves.sectorContactDamage(on: map, mode: .standard)
        let previousHealth = health
        health = max(0, health - max(1, (amount * sectorDamage - armor) * chassisDamageReceivedScale))
        workshopTrial?.benchmark?.recordLoss(previousHealth - health)
        immunity = 0.65
        reactChassisDamage(attacker: attacker)
        let repair = protocolCombat.repair(afterHit: health, maximum: maxHealth, protocol: campaignProtocol)
        if repair > 0 { health = min(maxHealth, health + repair) }
        if health <= 0 {
            if reviveThroughChassis() { return true }
            if revivesRemaining > 0 {
                revivesRemaining -= 1
                health = maxHealth * 0.45
                immunity = 2
            } else {
                finish(.defeated)
            }
        }
        return true
    }

    private func observeWorkshopBenchmark(_ dt: Double) {
        guard workshopTrial?.benchmark != nil else { return }
        for boss in units where boss.boss != nil {
            let open = boss.health > 0 && boss.phaseUntil <= time && boss.boss == attack?.boss && attack?.hasOpening == true
            workshopTrial?.benchmark?.observeOpening(for: boss.id, open: open)
        }
        if workshopHasControlledTarget(fieldFrozen: time < supplyFreezeUntil) {
            workshopTrial?.benchmark?.recordControl(dt, elapsed: time)
        }
    }

    private var armoryProgression: ArmoryProgression {
        if supplementalExpeditionDirector != nil { return .expedition }
        return operationDirector == nil ? .campaign : .operation
    }

    public var currentEvolutionGuide: EvolutionGuide? {
        guard enablesEvolution, let chassisBuild, let armoryLoadout else { return nil }
        return EvolutionGuide(robot: robot, chassis: chassisBuild, loadout: armoryLoadout, goal: buildGoalDirector.goal,
                              achievements: chassisAchievements, banished: banishedChoices, routeSeed: evolutionRouteSeed)
    }

    /// Keep the salvage choice first. If the reward crosses MK-III, stop at
    /// the ordinary branch picker without consuming a pending level.
    private func presentEvolutionBonus(_ boss: Int) -> Bool {
        pendingEvolutionBonus = nil
        guard var build = chassisBuild, var loadout = armoryLoadout,
              let guide = currentEvolutionGuide,
              let bonus = guide.reward(after: boss, chassis: build, loadout: loadout,
                                       achievements: chassisAchievements, banished: banishedChoices) else { return false }
        switch bonus {
        case .weapon(let slot):
            guard let mount = loadout[slot], loadout.rankUp(mount.weapon, at: slot, progression: armoryProgression),
                  let installed = loadout[slot] else { return false }
            armoryLoadout = loadout
            lastEvolutionReward = .init(boss: boss, item: .weapon(installed), at: visualTime)
            reconsiderCampaignEditionReserve()
            return false
        case .chassis(let part):
            if build[part].rank + 1 == ChassisBuild.branchRank {
                let options = build.availableBranches(for: part, achievements: chassisAchievements)
                guard !options.isEmpty else { return false }
                chassisBranchOffer = (part, [])
                bonusBranchBoss = boss
                armoryChoices = guidedBranches(options.map {
                    ArmoryChoice(kind: .branch(part, $0.id), level: ChassisBuild.branchRank)
                }, part: part)
                phase = .choosingUpgrade
                return true
            }
            let before = build
            guard build.rankUp(part, achievements: chassisAchievements) else { return false }
            lastEvolutionReward = .init(boss: boss, item: .part(part, build[part].rank), at: visualTime)
            queueChassisAssemblies([.init(part: part, before: before, after: build)], free: true)
            armoryChoices.removeAll(keepingCapacity: true)
            phase = .playing
            return true
        }
    }

    private func presentChoices() {
        if let boss = pendingEvolutionBonus, !bossSalvagePending, chassisAssemblies.isEmpty,
           presentEvolutionBonus(boss) { return }
        if let loadout = armoryLoadout {
            armoryChoices.removeAll(keepingCapacity: true)
            if goldTrophies > 0 {
                armoryChoices = loadout.weapons.flatMap { mount in
                    var paths = loadout.eligibleEvolutions(of: mount.weapon, at: mount.slot, catalystRanks: catalystRanks,
                                                          progression: armoryProgression)
                    if let plan = mountEvolutionPlans[mount.slot], let index = paths.firstIndex(of: plan), index > 0 {
                        let preferred = paths.remove(at: index)
                        paths.insert(preferred, at: 0)
                    }
                    return paths.map {
                        ArmoryChoice(kind: .evolve(mount.weapon, $0), level: mount.level,
                                     addressedSlot: loadout.singleMount(of: mount.weapon) == nil ? mount.slot : nil)
                    }
                }
                if case let .weapon(goalWeapon)? = buildGoalDirector.goal {
                    armoryChoices = armoryChoices.filter { $0.weapon == goalWeapon }
                        + armoryChoices.filter { $0.weapon != goalWeapon }
                }
                if !armoryChoices.isEmpty {
                    phase = .choosingUpgrade
                    return
                }
            }
            if pendingLevels > 0 {
                applyArmoryRoll(makeArmoryRoll(for: loadout))
                phase = .choosingUpgrade
                return
            }
        }
        guard pendingLevels > 0 else {
            phase = .playing
            choices.removeAll()
            return
        }
        var available = Upgrade.allCases.filter { $0 == .repair || rank($0) < $0.maxRank }
        if health >= maxHealth * 0.98 && available.count > 3 { available.removeAll { $0 == .repair } }
        choices.removeAll(keepingCapacity: true)
        for _ in 0 ..< min(3, available.count) {
            let index = Int(random.next() * Double(available.count))
            choices.append(available.remove(at: index))
        }
        phase = .choosingUpgrade
    }

    // A preview must not advance the simulation RNG or the selected build's offer history.
    private struct ArmoryRoll {
        let choices: [ArmoryChoice]
        let random: BattleRandom
        let director: BuildGoalDirector
    }

    private func applyArmoryRoll(_ roll: ArmoryRoll) {
        armoryChoices = roll.choices
        random = roll.random
        buildGoalDirector = roll.director
    }

    // A first run has no explicit build target. Let the player see the
    // branch in the blueprint before the alternates, without hiding any.
    private var openingGuide: EvolutionGuide? {
        guard isQuickSortie, vanguardPattern != nil, buildGoalDirector.goal == nil else { return nil }
        return currentEvolutionGuide
    }

    private func guidedBranches(_ branches: [ArmoryChoice], part: ChassisPart) -> [ArmoryChoice] {
        guard let id = openingGuide?.branch(for: part),
              let i = branches.firstIndex(where: { $0.chassisBranch == id }), i > 0 else { return branches }
        var result = branches
        result.insert(result.remove(at: i), at: 0)
        return result
    }

    private func makeArmoryRoll(for loadout: RobotLoadout) -> ArmoryRoll {
        var random = self.random
        var buildGoalDirector = self.buildGoalDirector
        let progression = armoryProgression
        let campaign = progression == .campaign
        let equipped = Set(loadout.weapons.map(\.weapon))
        let newWeapons = WeaponID.allCases.compactMap { weapon -> ArmoryChoice? in
            guard progression.permits(weapon), !equipped.contains(weapon) else { return nil }
            let priorArmsOnly = replaysPreviousArmory && weapon.wristProfile == .inline && weapon != .grenadeLauncher
            guard let slot = weapon.preferredSlots.first(where: { slot in
                (!priorArmsOnly || slot == .armL || slot == .armR) && loadout[slot] == nil
            }) else { return nil }
            return ArmoryChoice(kind: .equip(weapon, slot), level: 1)
        }
        // A family occupies one card even with four mounts. Present the
        // closest eligible upgrade first, then let the player pick the socket.
        var ranked = Set<WeaponID>()
        let ranks = loadout.weapons.compactMap { mount -> ArmoryChoice? in
            guard ranked.insert(mount.weapon).inserted else { return nil }
            return rankOptions(for: mount.weapon, in: loadout).first
        }
        let modules = chassisUpgradeOffers()
        let perks = Upgrade.allCases.compactMap { upgrade -> ArmoryChoice? in
            guard upgrade != .arsenal, upgrade != .repair, rank(upgrade) < upgrade.maxRank else { return nil }
            return ArmoryChoice(kind: .upgrade(upgrade), level: rank(upgrade) + 1)
        }
        let repairs = health < maxHealth * 0.96 ? [ArmoryChoice(kind: .upgrade(.repair), level: 0)] : []
        let available = (ranks + newWeapons + modules).filter { !banishedChoices.contains($0.banishKey) }
        let goal = buildGoalDirector.goal.flatMap { buildGoalProgress(for: $0) }
        if isQuickSortie && level - pendingLevels + 1 == 2 {
            // New short runs open on three actual parts of the robot.
            // One helps with the selected recipe. A reroll should open
            // another path if an unseen part is still available.
            if vanguardPattern != nil, let chassisBuild {
                let fresh = available.filter { $0.chassisPart != nil }
                if fresh.count >= 3 {
                    let guide = currentEvolutionGuide
                    let recommended = fresh.filter { choice in
                        if let goal { return goal.matches(choice) }
                        return guide?.recommends(choice, in: chassisBuild) == true
                    }
                    let choices = SortieOpening.draw(parts:fresh, recommended:recommended,
                                                     previous:armoryChoices, random:&random)
                    return ArmoryRoll(choices:choices, random:random, director:buildGoalDirector)
                }
            }
            let firstModules = available.filter { offer in
                if case .module(let part) = offer.kind { return [.legs, .arms, .head].contains(part) }
                return false
            }
            if firstModules.count >= 2 {
                return ArmoryRoll(choices: Array(firstModules.prefix(3)), random: random, director: buildGoalDirector)
            }
        }
        // A family can have two valid next modules. Prefer the one closest
        // to its branch and count either one as a useful offer.
        let matching = available.filter { goal?.matches($0) == true }
        let nextPart = goal?.familyRoute?.priority?.id
        let target = nextPart.flatMap { part in matching.first { $0.kind == .module(part) } } ?? matching.first
        let isNewLevel = buildGoalDirector.beginOffer(level: level - pendingLevels + 1, hasTarget: target != nil)
        let boostTarget: Bool
        if let goal, case .weapon = goal.goal { boostTarget = goal.rank > 0 }
        else { boostTarget = false }
        let guide = openingGuide
        let lead = guide == nil ? nil : ranks.max { $0.level < $1.level }
        let pool = available.map { choice in
            let weight: Int
            switch choice.kind {
            case .equip(let weapon, _): weight = WeaponLink.hasEquippedPartner(for: weapon, in: loadout) ? 9 : 6
            case .rankUp(let weapon): weight = WeaponLink.hasEquippedPartner(for: weapon, in: loadout) ? 11 : 10
            default: weight = 9
            }
            let priority = (boostTarget || nextPart != nil) && choice == target
            let factor: Int
            if priority { factor = 2 }
            else if choice == lead, choice.level >= 4 {
                // Bias one rank slot in favour of a tool the pilot has
                // already invested in. A reroll can still offer another.
                factor = patrolBonusReady ? 6 : (choice.level >= 8 ? 4 : 2)
            } else if let guide, let chassisBuild, choice.chassisPart != nil,
                      guide.recommends(choice, in: chassisBuild) { factor = 2 }
            else { factor = 1 }
            return LevelChoices.Candidate(choice: choice, weight: weight * factor)
        }
        let fallback = progression == .expedition
            ? SupplementalExpeditionFiller.allCases.map { ArmoryChoice(kind: .expeditionFiller($0), level: 0) }
            : (perks + repairs).filter { !banishedChoices.contains($0.banishKey) }
        let luck = trophyLuck
        let offers = LevelChoices.roll(pool: pool, fallback: fallback, campaign: campaign, equippedCount: loadout.weapons.count,
                                      luck: luck, target: target, forceTarget: buildGoalDirector.isGuaranteed,
                                      random: { random.next() })
        buildGoalDirector.finishOffer(hasTarget: target != nil, includedTarget: offers.contains { matching.contains($0) },
                                      isNewLevel: isNewLevel)
        var choices = offers.isEmpty ? [ArmoryChoice(kind: .upgrade(.repair), level: 0)] : offers
        if patrolBonusReady, !buildGoalDirector.isGuaranteed {
            // Surface a real, already-rolled bonus. Keep all other cards,
            // the copy picker and the RNG stream exactly as rolled.
            if let i = choices.firstIndex(where: { choice in
                guard case .rankUp(let weapon) = choice.kind,
                      let current = loadout.resolved(weapon, at: choice.slot) else { return false }
                return current.level + 2 == choice.level
            }), i > 0 {
                let bonus = choices.remove(at: i)
                choices.insert(bonus, at: 0)
            }
        } else if let guide, let chassisBuild, (level - pendingLevels).isMultiple(of: 2),
                  let i = choices.firstIndex(where: {
                      $0.chassisPart != nil && guide.recommends($0, in: chassisBuild)
                  }), i > 0 {
            choices.insert(choices.remove(at: i), at: 0)
        }
        return ArmoryRoll(choices: choices, random: random, director: buildGoalDirector)
    }

    private func chassisUpgradeOffers() -> [ArmoryChoice] {
        guard let chassisBuild else { return [] }
        return ChassisPart.allCases.compactMap { part in
            let nextRank = chassisBuild[part].rank + 1
            guard nextRank <= ChassisBuild.maxRank else { return nil }
            if nextRank == ChassisBuild.branchRank && chassisBuild.availableBranches(for: part, achievements: chassisAchievements).isEmpty {
                return nil
            }
            return ArmoryChoice(kind: .module(part), level: nextRank)
        }
    }

    private func gainExperience(_ amount: Double) {
        guard !isSandbox else { return }
        let operationMultiplier = operationDirector == nil ? 1 : OperationID.experienceMultiplier
        let sortieMultiplier = isQuickSortie ? (level < 7 ? 2.0 : 1.35) : 1
        experience += amount * operationMultiplier * sortieMultiplier
            * (robot.data.experienceMultiplier + permanentUpgrades.experience + chassisAttributes[.growth])
        advanceExperienceLevels()
    }

    private func advanceExperienceLevels() {
        while experience >= experienceGoal {
            experience -= experienceGoal
            level += 1
            pendingLevels += 1
            let index = Double(level)
            let base = 5 + index * 5 + index * index * 0.42
            let pace = usesCampaignRewardRules
                ? 1 + max(0, min((index - 4) * 0.035, 0.62)) + 0.0038 * pow(max(0, index - 31), 2)
                : 1
            experienceGoal = (base * pace).rounded()
        }
    }
}

extension Battle {
    private func runSandboxDirector() {
        if time >= nextWave {
            let aim = random.between(0, .pi * 2)
            let kinds: [EnemyKind] = [.skitter, .brute, .gunner, .drone]
            for (index, kind) in kinds.enumerated() where units.count < 24 {
                let offset = BattlePoint(angle: aim + Double(index) * 0.35) * (112 + Double(index) * 21)
                deployEnemy(kind, at: position + offset)
            }
            nextWave = time + 2.8
        }
    }

    private var usesAuthoredLateWaves: Bool {
        armoryLoadout != nil && !isSandbox && usesCampaignRewardRules && time >= 180
    }

    private func runSupplementalExpedition(_ dt: Double, velocity: BattlePoint) {
        guard let sector = supplementalExpeditionDirector?.id else { return }
        let routeEvent = supplementalExpeditionDirector?.world.visitRoute(at: position.vector)
        if (routeEvent?.cacheScrap ?? 0) > 0 { awardSupplementalExpeditionCargo() }
        supplementalExpeditionDirector?.alert.advance(elapsed: time, seconds: dt)
        let alert = supplementalExpeditionDirector?.alert.multiplier ?? 1
        if let encounter = supplementalExpeditionDirector?.beginBoss(at: time, timeScale: tuning.bossTimeScale) {
            let entry = bossesDefeated == 0 ? supplementalExpeditionDirector?.world.firstBossEntry(from: position.vector) : nil
            deployBoss(encounter.id, expeditionEntry: entry?.point)
        }
        let bossActive = supplementalExpeditionDirector?.activeBoss != nil
        let wave = sector.standardWave(atMinute: CampaignWaves.minute(time))
        let ceiling = SupplementalExpeditionDirector.actorCeiling
        advanceCampaignEncounters(on: .rust, seconds: dt, velocity: velocity,
                                  alert: alert, dps: supplementalExpeditionDirector?.alert.damagePerSecond ?? 0,
                                  bossActive: bossActive, allowEliteAffixes: (supplementalExpeditionDirector?.eliteIndex ?? 0) > 0,
                                  actorCeiling: ceiling, authoredWave: wave, hurtPlayer: { self.hurt($0) })
        let live = units.lazy.filter { !$0.isFieldCache && !$0.isBossPart && $0.health > 0 }.count + chassisAllyVisuals.count
        let packs = supplementalExpeditionDirector?.waves.advance(on: .rust, elapsed: time, seconds: dt,
            liveCount: live, bossActive: bossActive, frozen: time < supplyFreezeUntil, alert: alert,
            waveIntervalScale: tuning.waveIntervalScale, maxLiveActors: ceiling, mode: .standard, authoredWave: wave,
            additionalSectorRate: sector.definition.multipliers.spawnRate, random: { self.random.next() }) ?? []
        spawnWorldPacks(packs)
        if let elite = supplementalExpeditionDirector?.dueElite(at: time, random: { self.random.next() }) {
            deployEnemy(elite.kind, at: spawnPoint(angle: random.between(0, 2 * .pi)), elite: elite)
        }
        if time >= (supplementalExpeditionDirector?.nextSupply ?? .infinity) {
            supplementalExpeditionDirector?.nextSupply = time + random.between(16, 26)
            if units.lazy.filter({ $0.isFieldCache && $0.health > 0 }).count < 4 {
                let radius = CampaignFieldRewards.cacheRadius
                let candidate = position + BattlePoint(angle: random.between(0, 2 * .pi)) * random.between(300, 560)
                let entry = resolveWorldPosition(candidate, radius: radius, arenaRadius: radius)
                let health = CampaignFieldRewards.cacheHealth
                units.append(Unit(id: issueID(), kind: nil, boss: nil, maxHealth: health, speed: 0, radius: radius,
                                  damage: 0, position: entry, health: health, shotCooldown: 0, isFieldCache: true))
            }
        }
    }

    private func deploySupplementalArenaWaves() {
        guard let arrivals = supplementalArenaDirector?.waves.advance(northing: position.y) else { return }
        for arrival in arrivals { deployEnemy(arrival.kind, at: arrival.position.point, allowsVariant: false) }
    }

    private func advanceSupplementalArenaHazards() -> SupplementalArenaHazardFrame? {
        if let frames = supplementalExpeditionDirector?.world.advance(to: time, playerPosition: position.vector,
                                                                      playerRadius: Self.playerRadius) {
            var shutter: SupplementalArenaHazardFrame?
            for item in frames where phase == .playing {
                applySupplementalHazard(item.frame)
                if case .dockShutters = item.frame.snapshot { shutter = item.frame }
            }
            return shutter
        }
        guard let frame = supplementalArenaDirector?.hazards.advance(to: time) else { return nil }
        applySupplementalHazard(frame)
        return frame
    }

    private func applySupplementalHazard(_ frame: SupplementalArenaHazardFrame) {
        let player = frame.resolvePlayer(at: position.vector, radius: Self.playerRadius)
        if player.position != position.vector {
            position = resolvePlayerGround(player.position.point)
        }
        if player.damage > 0 { _ = hurt(player.damage) }
        guard phase == .playing, frame.startsImpact else { return }
        for index in units.indices where units[index].health > 0 && units[index].phaseUntil <= time {
            let unit = units[index]
            guard unit.kind?.isAirborne != true, !unit.isFieldCache, unit.serpentJoint == nil else { continue }
            let rank: SupplementalArenaHazardEnemyRank = unit.boss != nil ? .boss
                : unit.fieldElite?.isLieutenant == true ? .lieutenant : unit.fieldElite != nil ? .elite : .regular
            let damage = frame.enemyDamage(at: unit.position.vector, maximumHealth: unit.maxHealth, rank: rank)
            guard damage > 0 else { continue }
            if supplementalExpeditionDirector != nil {
                _ = damageUnit(at: index, amount: damage, relayAmplified: false, recordsAlert: false, countsBenchmarkDamage: false)
            } else {
                units[index].health -= damage
            }
        }
    }

    private func resolveSupplementalShutter(at index: Int, frame: SupplementalArenaHazardFrame?) {
        guard let frame, case .dockShutters = frame.snapshot else { return }
        let unit = units[index]
        guard unit.kind?.isAirborne != true, !unit.isBossPart else { return }
        let cleared = frame.resolveGroundEnemy(at: unit.position.vector, radius: unit.radius)
        if cleared != unit.position.vector {
            units[index].position = resolveWorldPosition(cleared.point, radius: unit.radius * 0.85, arenaRadius: unit.radius)
        }
    }

    private var firstCampaignBossPending: Bool {
        bossesDefeated == 0 && !units.contains { $0.boss != nil }
    }

    func runDirector(_ dt: Double = 1.0 / 60, velocity: BattlePoint = .zero, priorPlayerPosition: BattlePoint? = nil) {
        if armoryLoadout != nil {
            runCampaignFieldRewardDirector()
            campaignAlert.advance(elapsed: time, seconds: dt)
        }
        let activeBoss = units.contains { $0.boss != nil }
        var bossOnField = activeBoss
        if operationDirector == nil, bossesDefeated < scheduledBosses.count, !activeBoss {
            let id = scheduledBosses[bossesDefeated]
            let arrival = isQuickSortie ? BattleConfiguration.quickSortieArrivals[bossesDefeated] : map.bossDefinition(id).appearsAt
            let scheduled = arrival * tuning.bossTimeScale
            if time + 1e-8 >= max(scheduled, nextBossAt) {
                // The web director chooses an arrival before the player moves on this tick.
                let routeEntry = campaignRoute?.bossEntry(at: priorPlayerPosition ?? position,
                                                          firstBossPending: bossesDefeated == 0)
                deployBoss(id, campaignEntry: routeEntry?.point)
                bossOnField = true
            }
        }
        if armoryLoadout != nil {
            advanceCampaignEncounters(on: map, seconds: dt, velocity: velocity,
                                      alert: campaignAlert.multiplier, dps: campaignAlert.damagePerSecond,
                                      bossActive: bossOnField, allowEliteAffixes: fieldRewards.hasAnnouncedFirstAffixedElite,
                                      actorCeiling: CampaignEncounterDirector.campaignCeiling, hurtPlayer: { self.hurt($0) })
        }
        if vanguardPattern != nil, time >= supplyFreezeUntil, time >= (vanguardPattern?.arrival ?? .infinity) {
            var nextBoss = Double.infinity
            if bossesDefeated < scheduledBosses.count {
                let due = isQuickSortie ? BattleConfiguration.quickSortieArrivals[bossesDefeated]
                    : map.bossDefinition(scheduledBosses[bossesDefeated]).appearsAt
                nextBoss = max(nextBossAt, due * tuning.bossTimeScale)
            }
            advanceVanguardDirector(bossPresent: bossOnField, bossDueIn: nextBoss - time)
        }
        if usesAuthoredLateWaves {
            let alive = units.lazy.filter { !$0.isFieldCache && $0.health > 0 }.count + chassisAllyVisuals.count
            let lateElapsed = time - 180
            // Blend into the authored rate while expanding the budget for ordinary packs.
            let transition = min(1, lateElapsed / 420)
            let rate = 0.65 + 0.35 * transition
            let mobileCapacity = min(CampaignEncounterDirector.campaignCeiling - 12, 44 + Int(lateElapsed / 9))
            let packs = campaignWaves.advance(on: map, elapsed: time, seconds: dt, liveCount: alive,
                                              bossActive: bossOnField, frozen: time < supplyFreezeUntil,
                                              alert: campaignAlert.multiplier, waveIntervalScale: tuning.waveIntervalScale / rate,
                                              maxLiveActors: mobileCapacity, random: { self.random.next() })
            spawnWorldPacks(packs)
        } else if time >= nextWave {
            let aim = random.between(0, .pi * 2)
            let center = spawnPoint(angle: aim)
            let groupSize = time < 32 ? 2 : time < 160 ? 3 : 4
            let capacity = min(72, 22 + Int(time / 14))
            let available = max(0, capacity - units.lazy.filter { !$0.isFieldCache }.count)
            for index in 0 ..< min(groupSize, available) {
                let pitch = vanguardPattern != nil ? (time < 32 ? 50.0 : 35.0) : 22
                let offset = BattlePoint(angle: aim + .pi / 2) * ((Double(index) - Double(groupSize - 1) / 2) * pitch)
                let kind = nextEnemy()
                deployEnemy(kind, at: center + offset)
            }
            if let opening = vanguardPattern, time < 32, !bossOnField, units.count < 7,
               available > groupSize, Int(time / 4).isMultiple(of: 2), time >= supplyFreezeUntil {
                let side = opening.flank * (1.24 + 0.2 * sin(opening.angle))
                deployEnemy(.skitter, at: spawnPoint(angle: aim + side))
            }
            let pace = max(0.82, 2.45 - time * 0.0025)
            let bossReduction = activeBoss ? 1.65 : 1
            let sectorRate = switch map {
            case .cryo: 1.20
            case .neon: 1.15
            case .orbit: 1.35
            case .hive: 1.30
            case .spillway: 1.27
            default: 1.0
            }
            nextWave = time + pace * bossReduction * tuning.waveIntervalScale / sectorRate
        }
        if map == .hive { updateHiveNests(activeBoss: bossOnField) }
        if armoryLoadout == nil && time >= nextSupply {
            nextSupply = time + random.between(21, 28)
            if loot.lazy.filter({ $0.kind != .experience }).count < 35 {
                let site = (position + BattlePoint(angle: random.between(0, 2 * .pi)) * 118).contained(in: Self.halfArena - 20)
                let roll = random.next()
                if roll < 0.38 { drop(.repair, at: site, value: 18) }
                else if roll < 0.72 { drop(.scrap, at: site, value: 4) }
                else { drop(.experience, at: site, value: roll < 0.97 ? 8 : 18) }
            }
        }
    }

    private func spawnWorldPacks(_ packs: [CampaignWavePack]) {
        for pack in packs {
            let center = spawnPoint(angle: random.between(0, 2 * .pi))
            for _ in 0..<pack.count {
                let offset = BattlePoint(x: random.between(-20, 20), y: random.between(-20, 20))
                deployEnemy(pack.kind, at: center + offset)
            }
        }
    }

    private func runCampaignFieldRewardDirector() {
        units.removeAll { unit in
            let gap = unit.position - position
            return unit.isFieldCache && unit.health > 0 && max(abs(gap.x), abs(gap.y)) > 920
        }
        let caches = units.lazy.filter { $0.isFieldCache && $0.health > 0 }.count
        if let offset = fieldRewards.cacheOffset(at: time, liveCount: caches, random: { self.random.next() }) {
            let radius = CampaignFieldRewards.cacheRadius
            let candidate = resolveWorldPosition(position + offset, radius: radius, arenaRadius: radius)
            let entry = (candidate - position).length >= 300 ? candidate
                : resolveWorldPosition(position - offset, radius: radius, arenaRadius: radius)
            let health = CampaignFieldRewards.cacheHealth
            units.append(Unit(id: issueID(), kind: nil, boss: nil, maxHealth: health, speed: 0, radius: radius,
                              damage: 0, position: entry, health: health, shotCooldown: 0, isFieldCache: true))
        }
        if let elite = fieldRewards.eliteSpawn(at: time, on: map, random: { self.random.next() }) {
            let site = spawnPoint(angle: random.between(0, 2 * .pi))
            deployEnemy(elite.kind, at: site, elite: elite)
        }
    }

    func nextEnemy() -> EnemyKind {
        let roll = random.next()
        if let opening = CampaignWaves.openingEnemy(on: map, elapsed: time, roll: roll) { return opening }
        if map == .cryo {
            if time >= 180 && roll < 0.14 { return .shielder }
            if roll < (time >= 180 ? 0.46 : 0.21) { return .charger }
            if time >= 60 && roll < 0.62 { return .brute }
            return .skitter
        }
        if map == .neon {
            if time >= 90 && roll < 0.20 { return .blinker }
            if roll < (time >= 90 ? 0.55 : 0.24) { return .gunner }
            if time >= 60 && roll < 0.65 { return .brute }
            return .skitter
        }
        if map == .orbit {
            if time >= 80 && roll < 0.24 { return .drone }
            if roll < (time >= 80 ? 0.48 : 0.15) { return .shielder }
            if time >= 60 && roll < 0.64 { return .brute }
            return .skitter
        }
        if map == .hive {
            if time >= 300 && roll < 0.14 { return .eater }
            if roll < 0.32 { return .spitter }
            if roll < 0.58 { return .splitter }
            return .skitter
        }
        if time > 145 && roll < 0.13 { return .gunner }
        if time > 91 && roll < 0.28 { return .swarm }
        if time > 29 && roll < 0.47 { return .brute }
        return .skitter
    }

    func spawnPoint(angle: Double) -> BattlePoint {
        let distance = random.between(220, 310)
        let first = clampToArena(position + BattlePoint(angle: angle) * distance, clearance: 24)
        if (first - position).length >= 182 { return first }
        return clampToArena(position + BattlePoint(angle: angle + .pi) * distance, clearance: 24)
    }

    func deployEnemy(_ kind: EnemyKind, at point: BattlePoint, elite: CampaignEliteSpawn? = nil, healthOverride: Double? = nil,
                     allowsVariant: Bool = true) {
        let model = kind.data
        let minutes = time / 60
        let multipliers = switch map {
        case .cryo: (health: 1.30, speed: 1.04, damage: 1.12)
        case .neon: (health: 1.22, speed: 1.06, damage: 1.08)
        case .orbit: (health: 1.37, speed: 1.14, damage: 1.16)
        case .hive: (health: 1.36, speed: 1.12, damage: 1.14)
        case .spillway: (health: 2.8, speed: 1.05, damage: 1.42)
        default: (health: 1.0, speed: 1.0, damage: 1.0)
        }
        let speedRoll = random.next()
        let scaling = if let expedition = supplementalExpeditionDirector {
            expedition.enemyScaling(at: time, speedRoll: speedRoll)
        } else if let arena = supplementalArenaDirector {
            SupplementalArenaWaves.scaling(for: arena.definition.id, elapsed: time, speedRoll: speedRoll)
        } else if let operationDirector {
            CampaignWaves.enemyScaling(on: map, elapsed: time, alert: operationDirector.alert.multiplier,
                                       speedRoll: speedRoll, mode: .standard)
        } else if usesAuthoredLateWaves {
            CampaignWaves.enemyScaling(on: map, elapsed: time, alert: campaignAlert.multiplier, speedRoll: speedRoll)
        } else {
            CampaignWaveEnemyScaling(
                health: (1 + minutes * 0.061 + minutes * minutes * 0.011) * multipliers.health,
                speed: (0.92 + speedRoll * 0.16) * (1 + min(0.15, minutes * 0.009)) * multipliers.speed,
                contactDamage: (1 + minutes * 0.025) * multipliers.damage, experience: 1
            )
        }
        let ordinaryHealth = model.maxHealth * scaling.health
        let health = healthOverride ?? (elite?.health(for: ordinaryHealth) ?? ordinaryHealth)
        let speed = model.moveSpeed * scaling.speed * (elite?.speedMultiplier ?? 1)
        let radius = model.radius * (elite?.radiusMultiplier ?? 1)
        let contactMultiplier = usesAuthoredLateWaves ? CampaignWaves.sectorContactDamage(on: map) : 1
        let damage = model.contactDamage * scaling.contactDamage * contactMultiplier * (elite?.damageMultiplier ?? 1)
        let entry = kind.isAirborne ? clampToArena(point, clearance: radius)
            : resolveWorldPosition(point, radius: radius * 0.85, arenaRadius: radius)
        let cooldown = switch kind {
        case .gunner, .wingdrone, .saucer: random.between(1, 2.5)
        case .medic: 1.0
        case .blinker: random.between(2, 4)
        default: random.between(0.85, 1.85)
        }
        let alert = supplementalExpeditionDirector?.alert.multiplier ?? operationDirector?.alert.multiplier ?? campaignAlert.multiplier
        let kindOfVariant = EnemyVariant.roll(for: kind, map: map, elapsed: time, alert: alert,
                                             eligible: allowsVariant && !isSandbox && elite == nil,
                                             random: { self.random.next() })
        let variant = kindOfVariant.map { EnemyVariantRuntime($0, maxHealth: health, cooldown: random.between(1.2, 2.6)) }
        units.append(Unit(id: issueID(), kind: kind, boss: nil, maxHealth: health, speed: speed, radius: radius,
                          damage: damage, position: entry, health: health, shotCooldown: cooldown,
                          expeditionExperienceMultiplier: supplementalExpeditionDirector == nil ? 1 : sqrt(max(1, alert)),
                          fieldElite: elite.map { CampaignEliteRuntime(affix: $0.affix, isLieutenant: $0.isLieutenant) },
                          variant: variant))
    }

    func deployBoss(_ id: BossID, expeditionEntry: BattlePoint? = nil, campaignEntry: BattlePoint? = nil) {
        let model = map.bossDefinition(id)
        let expedition = supplementalExpeditionDirector
        // Estimate sustainable damage at arrival so a strong build still sees the attack cycle.
        let output = max(model.maxHealth * 0.115, estimatedDamagePerSecond * Self.bossFightSeconds[bossesDefeated])
        let health = max(1, output * tuning.bossHealthScale)
        let ordinaryEntry = expeditionEntry ?? spawnPoint(angle: random.between(0, 2 * .pi))
        let coiled = id == .serpent && tuning.coiledSerpent == true && armoryLoadout != nil && !isSandbox
        let arrival = clampToArena(campaignEntry ?? ordinaryEntry, clearance: model.radius)
        let entry = coiled ? resolveWorldPosition(arrival, radius: model.radius, arenaRadius: model.radius) : arrival
        let actorID = issueID()
        let speed = expedition.map { SupplementalBossCombat.speed(of: id) * $0.id.definition.multipliers.enemySpeed } ?? model.moveSpeed
        let damage = expedition.map { model.contactDamage * (1 + time / 60 * 0.02) * (1 + max(0, $0.alert.multiplier - 1) * 0.15) }
            ?? model.contactDamage
        var boss = Unit(id: actorID, kind: nil, boss: id, maxHealth: health, speed: speed, radius: model.radius,
                        damage: damage, position: entry, health: health, shotCooldown: 0, bornAt: time)
        let usesRustCycle = expedition == nil && map == .rust && RustBossCombat.hasCycle(id)
        rustBossCycle = nil
        cryoBossCycle = expedition == nil && map == .cryo
            ? CryoBaselineCycle(boss: id, phase: 1, firstSignatureDelay: id == .hammer ? 5.2 : 1) : nil
        campaignBossCycle = usesCampaignBossCycle(for: id) ? CampaignBossCycle(actorID: actorID, boss: id, phase: 1, map: map) : nil
        hiveCoreCycle = usesHiveCoreCycle && id == .core ? HiveCoreCycle(actorID: actorID, phase: 1) : nil
        if id == .hive {
            campaignHiveRoutine = CampaignHiveRoutine()
            rustHiveRotation = 0
            hiveCarrierFlare = 0
            if usesCampaignHiveRoutine && map == .orbit { orbitHiveSupport.removeAll() }
        }
        expeditionBossTurn = 0
        nextBossAttack = time + (id == .hammer && map == .rust ? 4.8 : 3.2)
        let usesScheduledCycle = usesRustCycle || cryoBossCycle != nil || campaignBossCycle != nil || hiveCoreCycle != nil
        if usesScheduledCycle { nextBossAttack = time }
        if armoryLoadout != nil, !isSandbox {
            let duration = expedition == nil ? AdaptiveFightPacing.bossDuration(id, encounterIndex: bossesDefeated)
                : SupplementalBossCombat.duration(of: id) * (id == .core ? 1 : 0.9)
            let target = duration * tuning.bossHealthScale
            bossPacing = AdaptiveFightPacing(targetDuration: max(3, target))
            let lifecycle = BossLifecycle(actorID: actorID, time: time)
            bossLifecycle = lifecycle
            boss.phaseUntil = lifecycle.transitionEnd
            nextBossAttack = lifecycle.transitionEnd + (usesScheduledCycle ? 0 : 2.5)
        }
        units.append(boss)
        if id == .serpent { appendSerpentBody(to: boss, staged: coiled) }
    }

    func bossAssemblyProgress(actorID: Int) -> Double? {
        guard bossLifecycle?.actorID == actorID, let state = bossLifecycle?.transition(at: time),
              state.kind == .arrival else { return nil }
        return state.progress
    }

    var serpentSuppressesSegments: Bool { map == .rust && attack?.boss == .serpent }

    private func usesCampaignBossCycle(for boss: BossID) -> Bool {
        guard supplementalExpeditionDirector == nil, !boss.isWorkshopDuel else { return false }
        switch (map, boss) {
        case (.neon, _), (.orbit, _), (.hive, .arachna), (.hive, .serpent), (.hive, .hive), (.hive, .reaper):
            return true
        default:
            return false
        }
    }

    private func advanceBossLifecycle() {
        guard var lifecycle = bossLifecycle,
              let index = units.firstIndex(where: { $0.id == lifecycle.actorID && $0.health > 0 }),
              let boss = units[index].boss else { return }
        let phase = attackPhase(boss, fraction: units[index].healthFraction)
        guard lifecycle.beginPhase(phase, at: time) else { return }
        bossLifecycle = lifecycle
        units[index].phaseUntil = lifecycle.transitionEnd
        attack = nil
        seams.removeAll { $0.warning.kind != .acid }
        nextBossAttack = lifecycle.transitionEnd + (supplementalExpeditionDirector == nil ? 0 : 1.4)
    }

    private func advanceBossPacing(_ dt: Double) {
        guard bossPacing != nil, let boss = units.first(where: { $0.boss != nil && $0.health > 0 && $0.phaseUntil <= time }) else { return }
        bossPacing?.advance(dt, health: boss.health, maxHealth: boss.maxHealth,
                            baselineDPS: supplementalExpeditionDirector?.alert.damagePerSecond ?? campaignAlert.damagePerSecond)
    }

    func moveUnits(_ dt: Double, playerVelocity: BattlePoint = .zero,
                   supplementalHazard: SupplementalArenaHazardFrame? = nil) {
        var hatches = [(CryoEgg, BattlePoint)]()
        var eliteOffspring = [(EnemyKind, BattlePoint)]()
        var detonated = Set<Int>()
        defer { if !detonated.isEmpty { units.removeAll { detonated.contains($0.id) } } }
        enemyCombatCues.removeAll { time >= $0.started + $0.duration }
        let fieldFrozen = time < supplyFreezeUntil
        advanceSerpentBody(dt, frozen: fieldFrozen, suppressed: serpentSuppressesSegments,
                           viewport: prototypeOverdriveCombat.viewport) { damage, index in
            _ = hurt(damage, attacker: index)
        }
        guard phase == .playing else { return }
        let movementStep = dt * prototypeEnemyMovementMultiplier
        if usesHiveCoreCycle || (supplementalExpeditionDirector != nil && !fieldFrozen) { updateCoreShield() }
        var nestSpawns = [HiveNestSpawn]()
        let raidPilots: Set<Int> = orbitRaid.map { Set($0.pilots.map(\.id)).union([$0.leader]) } ?? []
        let magnetized = magnetizedRaidUnits
        let padding = chassisPadding
        for index in units.indices where units[index].health > 0 {
            if units[index].isFieldCache || units[index].serpentJoint != nil { continue }
            let previousArachnaWeight = units[index].arachnaWalkWeight
            if units[index].boss == .arachna {
                // The source advances enemy age even when the actor cannot walk.
                units[index].arachnaAnimationAge += dt
                units[index].arachnaWalkWeight = 0
            }
            resolveSupplementalShutter(at: index, frame: supplementalHazard)
            if units[index].kind == .coreNode && usesHiveCoreCycle { units[index].impulse = .zero }
            if armoryLoadout != nil || units[index].impulse.length > 1 || units[index].burn != nil || units[index].stun > 0 {
                advanceWeaponStatuses(at: index, dt: dt)
                if units[index].health <= 0 { continue }
            }
            if fieldFrozen || raidPilots.contains(units[index].id) || magnetized.contains(units[index].id) {
                if fieldFrozen, usesHiveCoreCycle, units[index].boss == .core, units[index].phaseUntil <= time {
                    advanceHiveCoreRotation(at: index, dt: dt, active: attack)
                    _ = nextHiveCoreAction(for: units[index], dt: dt, frozen: true)
                }
                units[index].needleTarget = nil
                continue
            }
            if advanceWorkshopTarget(at: index, dt: dt) { continue }
            let origin = units[index].position
            let difference = position - origin
            let distance = difference.length
            let direction = difference.normalized(or: BattlePoint(x: 1, y: 0))
            units[index].contactCooldown = max(0, units[index].contactCooldown - dt)
            if units[index].kind == .egg {
                if let egg = units[index].egg, time + 1e-8 >= units[index].hatchAt {
                    if attack?.signature?.eggs.contains(units[index].id) == true { attack?.signature?.hatched = true }
                    hatches.append((egg, origin))
                    units[index].health = 0
                    units[index].egg = nil
                }
                continue
            }
            if units[index].kind == .coreNode {
                moveCoreNode(at: index, dt: dt, movementStep: movementStep)
                continue
            }
            if units[index].kind == .nest {
                nestSpawns.append(contentsOf: advanceNest(at: index, dt: dt))
                continue
            }
            if let leaderID = units[index].workshopPartnerOf {
                guard attack?.boss != .twins, let leader = units.first(where: { $0.id == leaderID && $0.health > 0 }) else { continue }
                moveWorkshopBoss(at: index, direction: direction, distance: distance, peer: leader.position, step: movementStep)
            } else if let boss = units[index].boss {
                let advancesHiveArt = boss == .hive && units[index].freezeUntil <= time && units[index].stun <= 0
                if advancesHiveArt { hiveCarrierFlare = max(0, hiveCarrierFlare - 3 * dt) }
                guard units[index].phaseUntil <= time else { continue }
                let spec = map.bossDefinition(boss)
                let active = attack.flatMap { $0.boss == boss && !$0.complete ? $0 : nil }
                let usesRustCycle = supplementalExpeditionDirector == nil && map == .rust && RustBossCombat.hasCycle(boss)
                let planned: BossAttack?
                if usesRustCycle {
                    planned = nextRustBossAttack(boss, from: origin, fraction: units[index].healthFraction,
                                                 active: active?.signature?.rustMove, dt: dt)
                } else if supplementalExpeditionDirector == nil, map == .cryo {
                    planned = nextCryoBossAttack(boss, actor: units[index], active: active, dt: dt, velocity: playerVelocity)
                } else if usesHiveCoreCycle, boss == .core {
                    planned = nextHiveCoreAttack(actor: units[index], dt: dt)
                    advanceHiveCoreRotation(at: index, dt: dt, active: planned ?? active)
                } else if usesCampaignBossCycle(for: boss) {
                    planned = nextCampaignBossAttack(boss, actor: units[index], active: active, dt: dt, velocity: playerVelocity)
                } else if active == nil, time >= nextBossAttack {
                    planned = makeAttack(boss, from: origin, toward: position, fraction: units[index].healthFraction)
                } else {
                    planned = nil
                }
                if advancesHiveArt && usesRustCycle {
                    advanceRustHiveRotation(dt, attack: planned ?? active)
                }
                if let planned {
                    attack = planned
                    if planned.isOrbitWardenPulse {
                        emitOrbitWardenPulse(.wardenPulseCharge, for: planned, actor: units[index])
                    }
                    if planned.isOrbitDockkeeperShutters(on: map), let signature = planned.signature {
                        emitDockkeeperShutterEvent(.dockkeeperShutterCharge, in: signature)
                    }
                    if planned.isCampaignReaperRoutine(on: map), planned.signature?.campaignFollowUp == .whirl {
                        emitVisualEvent(.reaperSwing, at: origin, heading: direction.direction, radius: units[index].radius)
                    }
                    if planned.usesArachnaLeapPresentation(on: map), let target = planned.leapTarget {
                        units[index].heading = (target - origin).normalized(or: direction).direction
                    } else {
                        units[index].heading = direction.direction
                    }
                    continue
                }
                if active != nil { continue }
                if boss.isWorkshopDuel {
                    let peer = units.first { $0.workshopPartnerOf == units[index].id && $0.health > 0 }?.position
                    moveWorkshopBoss(at: index, direction: direction, distance: distance, peer: peer, step: movementStep)
                    continue
                }
                if boss == .core { fireCoreProjectiles(at: index, dt: dt) }
                units[index].heading = direction.direction
                let preferred = supplementalExpeditionDirector != nil ? SupplementalBossCombat.preferredRange(of: boss)
                    : map == .neon && boss == .arachna && units[index].healthFraction <= 0.33 ? 110 : spec.preferredRange
                let advance = preferred == 0 ? 1 : max(-0.65, min(1, (distance - preferred) / 55))
                let usesChassisFootwork = supplementalExpeditionDirector != nil || (usesHiveCoreCycle && boss == .core)
                let stride = usesChassisFootwork ? SupplementalBossCombat.footwork(for: boss, toward: direction, distance: distance)
                    : direction * advance + direction.perpendicular * spec.orbitBias
                // Ordinary pursuit stops at contact. Only a scripted rush can
                // displace a standing player. Keep the sideways part of a stride.
                var strideStep = stride.clamped(radius: 1) * (units[index].speed * movementStep)
                let available = max(0, distance - units[index].bodyReach(padding: padding))
                strideStep = strideStep - direction * max(0, strideStep.dot(direction) - available)
                let destination = clampToArena(origin + strideStep, clearance: units[index].radius)
                units[index].position = destination
                if boss == .arachna {
                    // Keep the full authored gait when a commanded step is unobstructed.
                    let nominal = strideStep.length
                    let weight = nominal > 1e-6 ? min(1, (destination - origin).length / nominal) : 0
                    units[index].arachnaWalkWeight = previousArachnaWeight + (weight - previousArachnaWeight) * (1 - exp(-19 * dt))
                }
            } else {
                if units[index].stun > 0 || time < units[index].freezeUntil {
                    if units[index].vanguard != nil { units[index].vanguard?.interrupt() }
                    units[index].needleTarget = nil
                    continue
                }
                if var elite = units[index].fieldElite, elite.affix == .brood {
                    elite.broodRemaining -= dt
                    if elite.broodRemaining <= 0, abs(difference.x) <= 620, abs(difference.y) <= 420 {
                        elite.broodRemaining = 5
                        let child: EnemyKind = time > 8 * 60 ? .mini : .skitter
                        for _ in 0..<3 {
                            let direction = BattlePoint(angle: random.between(0, 2 * .pi))
                            eliteOffspring.append((child, origin + direction * (units[index].radius * 1.6)))
                        }
                    }
                    units[index].fieldElite = elite
                }
                if units[index].kind == .blinker, advanceBlinker(at: index, distance: distance, dt: dt) { continue }
                if units[index].charge == nil, units[index].vanguard?.anchored != true, advanceChassisBait(at: index, dt: dt) {
                    units[index].needleTarget = nil
                    continue
                }
                if units[index].vanguard != nil {
                    let visible = prototypeOverdriveCombat.viewport.map {
                        abs(origin.x - $0.center.x) <= $0.halfExtent.x - 8 &&
                        abs(origin.y - $0.center.y) <= $0.halfExtent.y - 8
                    } ?? true
                    advanceVanguard(at: index, dt: dt, movementStep: movementStep, toward: direction,
                                    distance: distance, visible: visible) { _ = self.hurt($0, attacker: index) }
                    if phase != .playing { return }
                } else {
                    var movementSpeed = units[index].movementSpeed(at: time)
                    var stride: BattlePoint
                    if units[index].kind == .charger {
                        stride = steerCharger(at: index, toward: direction, distance: distance, dt: dt)
                        if units[index].charge != nil {
                            movementSpeed = units[index].movementSpeed(at: time, baseSpeed: ChargerAttack.dashSpeed)
                        }
                    } else {
                        units[index].heading = direction.direction
                        stride = direction
                    }
                    if units[index].waveRushUntil > time {
                        stride = units[index].waveRushDirection * 1.6
                        units[index].heading = units[index].waveRushDirection.direction
                        units[index].needleTarget = nil
                    } else {
                        switch units[index].kind {
                        case .gunner, .wingdrone, .saucer:
                            stride = steerNeedleEnemy(at: index, toward: direction, distance: distance, dt: dt)
                        case .drone where usesMountTracking && map != .orbit:
                            stride = steerInterceptor(at: index, toward: direction, distance: distance, dt: dt)
                        case .drone where map == .orbit:
                            stride = steerNeedleEnemy(at: index, toward: direction, distance: distance, dt: dt)
                        case .medic:
                            stride = steerMedic(at: index, toward: direction, distance: distance, dt: dt)
                        case .shielder:
                            stride = stride * 0.9
                            pulseShielder(at: index, dt: dt)
                        case .eater:
                            stride = steerHiveEater(at: index, toward: direction)
                        case .spitter:
                            stride = steerHiveSpitter(at: index, direction: direction, distance: distance, dt: dt)
                        case .swarm:
                            if let remaining = units[index].kamikazeRemaining {
                                let fuse = remaining - dt
                                if fuse <= 1e-8 {
                                    detonated.insert(units[index].id)
                                    units[index].health = 0
                                    recordKamikazeBlast(at: origin)
                                    if distance < Self.kamikazeBlastRadius { _ = hurt(units[index].damage) }
                                    if phase != .playing { return }
                                    continue
                                }
                                units[index].kamikazeRemaining = fuse
                                stride = .zero
                            } else if distance < 36 {
                                units[index].kamikazeRemaining = Self.kamikazeFuse
                            }
                        default: break
                        }
                    }
                    let canRetreat = units[index].kind == .gunner || units[index].kind == .medic
                        || units[index].kind?.isAirborne == true
                    advanceEnemyVariant(at: index, dt: dt, viewport: prototypeOverdriveCombat.viewport)
                    if stride != .zero && (distance > units[index].radius * 0.6 || canRetreat || units[index].charge != nil) {
                        let next = units[index].position + stride * (movementSpeed * movementStep)
                        let radius = units[index].radius
                        units[index].position = units[index].kind?.isAirborne == true ? clampToArena(next, clearance: radius)
                            : resolveWorldPosition(next, radius: radius * 0.85, arenaRadius: radius)
                    }
                }
            }
            resolveSupplementalShutter(at: index, frame: supplementalHazard)
            let contact = (units[index].position - position).length <= units[index].bodyReach(padding: padding) + 1e-8
            if contact && units[index].kind?.isAirborne != true && units[index].kind != .swarm
                && units[index].contactCooldown <= 0 && hurt(units[index].damage, attacker: index) {
                units[index].contactCooldown = 0.85
                if phase != .playing { return }
            }
        }
        for (egg, center) in hatches {
            for index in 0..<egg.count {
                let offset = BattlePoint(x: (Double(index) - Double(egg.count - 1) / 2) * 21, y: 0)
                deployEnemy(egg.hatchling, at: center + offset, allowsVariant: false)
            }
        }
        for spawn in nestSpawns where units.count < 68 {
            deployEnemy(spawn.kind, at: spawn.origin, elite: spawn.elite)
            if let last = units.indices.last { units[last].hiveHost = spawn.parent }
        }
        for (kind, point) in eliteOffspring { deployEnemy(kind, at: point) }
        if !fieldFrozen { advanceOrbitRaid(dt) }
        guard phase == .playing else { return }
        let coreVenting = usesHiveCoreCycle && attack.map { pending in
            pending.boss == .core && pending.hasOpening && (pending.signature == nil || pending.signature?.supplementalMove != nil)
        } == true
        if !fieldFrozen || coreVenting {
            advanceAttack(dt, playerVelocity: playerVelocity)
        } else if var pending = attack, var sweep = pending.hiveCoreSweepClock {
            sweep.advance(dt, frozen: true)
            pending.hiveCoreSweepClock = sweep
            attack = pending
        } else if let attack, attack.fired, !attack.recovering, attack.signature?.rustMove == .shutters,
                  let panel = attack.warnings.first {
            resolveRustShutter(panel.shape, damage: 0)
        }
        guard phase == .playing else { return }
        if !fieldFrozen { advanceAcidGlobs() }
        advanceSeams(dt, fieldFrozen: fieldFrozen)
        if phase == .playing {
            let contacts = bossResidues.advance(to: time, player: position, playerRadius: Self.playerRadius,
                                                avoidsGroundTrails: chassisBuild?.hovers == true)
            for contact in contacts {
                if hurt(contact.damage), contact.chill > 0 { coldUntil = max(coldUntil, time + contact.chill) }
                if phase != .playing { break }
            }
        }
        if phase == .playing { advanceWorld(from: time - dt) }
        if phase == .playing { advanceFieldBursts() }
        if phase == .playing && !enemyVariantFields.isEmpty {
            advanceEnemyVariantFields { self.hurt($0) }
        }
        // Preserve the swept attack and touch tests above. Correct positions only
        // after movement, knockback, conveyor belts and scripted boss paths.
        if phase == .playing {
            if usesWalkerFlow, !fieldFrozen, units.count > 1 { separateWalkers(dt: dt, carried: magnetized) }
            resolveGroundContacts(playerStep: playerVelocity * dt, carried: magnetized, padding: padding)
        }
    }

    // Scale ground support with the model. Projectiles and floor hazards still
    // use the original player radius. Even the widest tracks can reach a ram.
    var chassisPadding: Double {
        let scale = robot.prototype.buildScale * (chassisBuild?.form.scale ?? 1)
        let halfWidth = chassisBuild?.hasBranch(.legs, .a) == true ? 20 : Self.playerRadius
        return max(0, min(27, halfWidth * scale) - Self.playerRadius)
    }

    private enum ContactPass { case walking, fixedBodies, mobileBodies }

    private func resolveGroundContacts(playerStep: BattlePoint, carried: Set<Int>, padding: Double) {
        guard !(dashRemaining > 0 && chassisCombat.spiderLeap != nil) else { return }
        let start = position - playerStep
        // Clip the commanded step, then settle the pilot against fixed bodies.
        // Only enemies move in the final pass, even when surrounded by a crowd.
        for pass in [ContactPass.walking, .fixedBodies, .mobileBodies] {
            if pass == .walking && (playerStep == .zero || dashRemaining > 0) { continue }
            for index in units.indices {
                let gap = position - units[index].position
                let bound = units[index].radius + Self.playerRadius + padding
                guard abs(gap.x) < bound, abs(gap.y) < bound else { continue }
                let unit = units[index]
                guard unit.health > 0, unit.phaseUntil <= time, !unit.isFieldCache,
                      unit.kind?.isAirborne != true,
                      unit.id != workshopTrial?.movingTarget, !carried.contains(unit.id) else { continue }
                let solid = unit.isBossActor || unit.kind == .nest || unit.kind == .coreNode ||
                    unit.kind == .egg || unit.kamikazeRemaining != nil || unit.charge != nil || unit.vanguard?.anchored == true
                guard solid == (pass == .fixedBodies) else { continue }
                // Passive target props in the module range allow drive-by trials.
                if isSandbox && !solid && unit.speed == 0 && unit.damage == 0 { continue }
                var reach = unit.bodyReach(padding: padding)
                var rush: BattlePoint?
                if let joint = unit.serpentJoint {
                    // Finish the soft joint correction after head and pilot move.
                    guard !serpentSuppressesSegments, bossAssemblyProgress(actorID: joint.parent) == nil else { continue }
                    reach = unit.contactRadius - 3
                } else if let axis = unit.vanguard?.rush {
                    rush = axis
                } else if let charge = unit.charge, charge.pose(at: time) == .dash {
                    rush = BattlePoint(angle: charge.heading)
                } else if unit.isBossActor, let attack, attack.boss == unit.boss,
                   attack.time >= attack.warningDuration, !attack.recovering {
                    if attack.leapTarget != nil { continue }
                    if attack.hammer?.move == .charge || attack.signature?.rustMove == .hiveCharge ||
                        attack.signature?.campaignFollowUp == .lunge {
                        // Keep the advertised charge radius and the swept hit in sync.
                        reach = unit.contactRadius - 3
                        rush = BattlePoint(angle: unit.heading)
                    } else if attack.signature?.supplementalMove == .reaperDash ||
                              attack.signature.map({ $0.beats[$0.beat].contains(where: \.sweeps) }) == true {
                        reach = unit.contactRadius
                        rush = BattlePoint(angle: unit.heading)
                    }
                }
                let distance = gap.length
                guard distance < reach - 1e-8 else { continue }
                var normal = gap.normalized(or: (start - unit.position).normalized(or: facing * -1))
                switch pass {
                case .walking:
                    // Cancel only the inward component. Keep the tangent for sliding.
                    let inward = min((start - position).dot(normal), -playerStep.dot(normal))
                    if inward > 0 {
                        position = resolvePlayerPosition(position + normal * min(inward, reach - distance))
                    }
                case .fixedBodies:
                    if let rush, normal.dot(rush) > 0 {
                        // Clear the nearer flank instead of riding the entire charge.
                        let side = rush.perpendicular
                        let sign = normal.dot(side) < 0 ? -1.0 : 1.0
                        normal = (normal + side * (sign * min(0.25, (reach - distance) / reach))).normalized()
                    }
                    position = outsideBody(center: unit.position, normal: normal, reach: reach, resolve: resolvePlayerPosition)
                case .mobileBodies:
                    units[index].position = outsideBody(center: position, normal: normal * -1, reach: reach) {
                        resolveWorldPosition($0, radius: unit.radius * 0.85, arenaRadius: unit.radius)
                    }
                }
            }
        }
    }

    private func outsideBody(center: BattlePoint, normal: BattlePoint, reach: Double,
                             resolve: (BattlePoint) -> BattlePoint) -> BattlePoint {
        let direct = resolve(center + normal * reach)
        let delta = direct - center
        guard delta.dot(delta) < reach * reach - 1e-8 else { return direct }
        // A wall cut the push short. Try the two tangent exits, nearer first.
        // The extra directions cover corners and the ends of solid structures.
        let wall = (center + normal * reach - direct).normalized(or: normal)
        let across = wall.perpendicular
        let depth = delta.dot(wall)
        let side = sqrt(max(0, reach * reach - depth * depth))
        let offset = across * (normal.dot(across) < 0 ? -side : side)
        for exit in [wall * depth + offset, wall * depth - offset, across * reach, across * -reach, wall * -reach] {
            let point = resolve(center + exit)
            let gap = point - center
            if gap.dot(gap) >= reach * reach - 1e-8 { return point }
        }
        return direct
    }

    private func moveWorkshopBoss(at index: Int, direction: BattlePoint, distance: Double, peer: BattlePoint?, step: Double) {
        let unit = units[index]
        let spec = (unit.boss ?? .twins).data
        let travel = duelVolley == 0 ? 0.65 : spec.attackCooldown
        let progress = min(1, max(0, 1 - (nextBossAttack-time)/travel))
        let speed = max(0,sin(.pi*progress))
        let side = duelVolley.isMultiple(of:2) ? 1.0 : -1.0
        let closing = max(-0.75,min(1.0,(distance-spec.preferredRange)/42))
        // Opening and recovery steps are crosswise even at the preferred
        // distance. Both bodies take the same orbit and leave each other
        // room to lift a long barrel. A breaker takes a wider boxing step.
        let circle = side * (peer == nil ? 1 : 0.88) * (1 - 0.52*abs(closing))
        var motion = direction * closing + direction.perpendicular * circle
        if let peer {
            let separation = unit.position - peer
            let outward = separation.normalized(or:direction.perpendicular)
            motion = motion + outward * max(0, 1 - separation.length / 138)
            if separation.length < 99 {
                motion = motion - outward * min(0, motion.dot(outward))
            }
        }
        let point = unit.position + motion.clamped(radius: 1) * (unit.movementSpeed(at:time) * step * speed)
        let clearance = unit.radius
        let x = WorkshopPracticeScenario.halfWidth - clearance
        let y = WorkshopPracticeScenario.halfHeight - clearance
        units[index].position = BattlePoint(x: min(x, max(-x, point.x)), y: min(y, max(-y, point.y)))
        let offset: Double
        if peer != nil {
            let weapon: WorkshopTwinWeapon = unit.workshopPartnerOf == nil ? .flame : .cryo
            offset = distance > abs(weapon.muzzleAcross) ? asin(weapon.muzzleAcross/distance) : 0
        } else { offset = 0 }
        let bearing = direction.direction + offset
        let delta = atan2(sin(bearing-unit.heading), cos(bearing-unit.heading))
        let turn = min(1,step*9/max(0.01,abs(delta)))
        units[index].heading = unit.heading + delta*turn
    }

    private func advanceFieldBursts() {
        for index in eliteBursts.indices where !eliteBursts[index].fired && time >= eliteBursts[index].impact {
            eliteBursts[index].fired = true
            let burst = eliteBursts[index]
            if (burst.center - position).length < CampaignFieldBurst.radius + Self.playerRadius * 0.5 {
                _ = hurt(burst.damage)
            }
        }
        eliteBursts.removeAll { time >= $0.expires }
    }

    @discardableResult
    func damageUnit(at index: Int, amount rawAmount: Double, relayAmplified: Bool = true, recordsAlert: Bool = true,
                    countsBenchmarkDamage: Bool = true) -> Bool {
        guard units[index].health > 0, units[index].phaseUntil <= time else { return false }
        if let owner = units[index].workshopPartnerOf {
            guard let leader = units.firstIndex(where: { $0.id == owner }) else { return false }
            return damageUnit(at: leader, amount: rawAmount, relayAmplified: relayAmplified, recordsAlert: recordsAlert,
                              countsBenchmarkDamage: countsBenchmarkDamage)
        }
        if units[index].serpentJoint != nil {
            if let head = redirectSerpentDamage(at: index, source: .generic) {
                return damageUnit(at: head, amount: rawAmount * 0.6, relayAmplified: relayAmplified, recordsAlert: recordsAlert,
                                  countsBenchmarkDamage: countsBenchmarkDamage)
            }
            return false
        }
        let amount = rawAmount * (relayAmplified && campaignRelay.surgeUntil > time ? 1.25 : 1)
        if units[index].isFieldCache {
            units[index].health -= amount
            return amount > 0
        }
        let corrosion = time < units[index].corrosionUntil ? units[index].corrosion : 0
        var scale = 1 - max(0, (units[index].kind?.data.armor ?? 0) - corrosion)
        if units[index].brittle && time < units[index].freezeUntil { scale *= 1.5 }
        if units[index].coreShieldActive { scale *= 0.12 }
        var openingDamage = 1.0
        var opensDrive = false
        if let attack, units[index].boss == attack.boss {
            if attack.hasOpening {
                openingDamage = self.openingDamage(for: attack)
                opensDrive = true
            } else if attack.signature?.frontGuard == true {
                let bearing = (position - units[index].position).normalized()
                if bearing.dot(attack.direction) >= cos(1.02) { scale *= 0.54 }
            }
        } else if units[index].shieldedUntil > time {
            scale *= 0.5
        }
        if let specialist = units[index].vanguard {
            scale *= specialist.multiplier(from: (position - units[index].position).normalized())
        }
        if units[index].fieldElite?.armorActive == true { scale *= 0.55 }
        if units[index].fieldElite?.isLieutenant == true {
            let lieutenantPace = lieutenantDamageMultiplier(for: units[index], rawDamage: amount * scale)
            scale *= lieutenantPace
        }
        var pacedDamage = amount * scale
        if units[index].boss != nil, let pace = bossPacing {
            bossPacing?.recordDamage(pacedDamage)
            pacedDamage *= pace.multiplier
        }
        let applied = absorbEnemyVariantShield(at: index, amount: pacedDamage * openingDamage)
        let realized = min(units[index].health, applied)
        if workshopTrial?.benchmark != nil, units[index].countsAsWorkshopTarget {
            let target = units[index]
            if countsBenchmarkDamage {
                workshopTrial?.benchmark?.recordHit(realized, boss: target.boss == nil ? nil : target.id, opening: opensDrive)
            }
            if applied >= target.health { workshopTrial?.benchmark?.recordKill(target.id) }
        }
        if recordsAlert {
            if supplementalExpeditionDirector != nil { supplementalExpeditionDirector?.alert.recordDamage(realized) }
            else if operationDirector != nil { operationDirector?.alert.recordDamage(realized) }
            else if armoryLoadout != nil && !isSandbox { campaignAlert.recordDamage(realized) }
        }
        units[index].health -= applied
        if units[index].health > 0, units[index].healthFraction < 0.55, units[index].fieldElite?.armorActive == true {
            units[index].fieldElite?.armorActive = false
            units[index].fieldElite?.breachedAt = time
        }
        if applied > 0 {
            units[index].lastStatusHitAt = time
            if usesHiveCoreCycle, units[index].kind == .coreNode {
                let node = units[index]
                if node.health <= 0 {
                    emitHiveCoreNodeBreak(at: index)
                } else if time > max(node.bornAt, node.coreNodeHitFlashUntil) + HiveCoreCombat.nodeHitFlashCooldown {
                    units[index].coreNodeHitFlashUntil = time + HiveCoreCombat.nodeHitFlashDuration
                }
            }
        }
        return applied > 0
    }

    func executeWeaponTarget(at index: Int) {
        guard units[index].workshopPartnerOf == nil else { return }
        units[index].health = 0
        emitHiveCoreNodeBreak(at: index)
    }

    private func emitHiveCoreNodeBreak(at index: Int) {
        let node = units[index]
        guard usesHiveCoreCycle, node.kind == .coreNode, node.hiveHost != nil, !node.coreNodeBreakEmitted else { return }
        units[index].coreNodeBreakEmitted = true
        emitVisualEvent(.hiveCoreNodeBreak, at: node.position, heading: node.heading, radius: node.radius)
    }

    func reapDestroyedUnits() {
        guard units.contains(where: { $0.health <= 0 }) else { return }
        let defeated = units.filter { $0.health <= 0 }
        units.removeAll { $0.health <= 0 }
        for enemy in defeated {
            if enemy.serpentJoint != nil || enemy.workshopPartnerOf != nil { continue }
            if enemy.boss == .serpent {
                for joint in takeSerpentBody(from: enemy.id) {
                    emitVisualEvent(.enemyBreak, at: joint.position, heading: joint.heading, radius: joint.radius,
                                    bossBreak: BossBreakPresentation(actorID: joint.id, boss: .serpent, parentID: enemy.id))
                }
            }
            if enemy.isFieldCache {
                releaseFieldCache(enemy)
                continue
            }
            if enemy.isRaidLeader {
                drop(.scrap, at: enemy.position, value: 5, sectorScaledScrap: true)
            }
            if operationDirector?.raidLeader == enemy.id {
                operationDirector?.reportRaid(leader: enemy.id, escaped: false)
            }
            if enemy.kind == .egg {
                if enemy.egg != nil {
                    emitVisualEvent(.enemyBreak, at: enemy.position, heading: enemy.heading, radius: enemy.radius)
                }
                continue
            }
            if enemy.kind == .coreNode {
                if usesHiveCoreCycle {
                    if enemy.hiveHost != nil, !enemy.coreNodeBreakEmitted {
                        emitVisualEvent(.hiveCoreNodeBreak, at: enemy.position, heading: enemy.heading, radius: enemy.radius)
                    }
                    updateCoreShield()
                } else {
                    emitVisualEvent(.enemyBreak, at: enemy.position, heading: enemy.heading, radius: enemy.radius)
                }
                continue
            }
            workshopTrial?.benchmark?.recordKill(enemy.id)
            kills += 1
            if armoryLoadout != nil { reactToWeaponDeath(enemy) }
            if chassisBuild != nil { reactToChassisDeath(enemy) }
            let bossBreak = enemy.boss.map { BossBreakPresentation(actorID: enemy.id, boss: $0, parentID: nil) }
            emitVisualEvent(enemy.boss == nil ? .enemyBreak : .bossBreak, at: enemy.position,
                            heading: enemy.heading, radius: enemy.radius, bossBreak: bossBreak)
            if workshopTrial != nil || supplementalArenaDirector != nil {
                if let boss = enemy.boss {
                    if boss == .twins {
                        for partner in units where partner.workshopPartnerOf == enemy.id {
                            emitVisualEvent(.bossBreak, at: partner.position, heading: partner.heading, radius: partner.radius,
                                            bossBreak: BossBreakPresentation(actorID: partner.id, boss: .twins, parentID: enemy.id))
                        }
                        units.removeAll { $0.workshopPartnerOf == enemy.id }
                    }
                    defeatedBossIDs.append(boss)
                    attack = nil
                    seams.removeAll()
                }
                continue
            }
            if let boss = enemy.boss {
                bossPacing = nil
                bossLifecycle = nil
                bossResidues.clearProjectileTrails()
                if boss == .arachna { units.removeAll { $0.kind == .egg } }
                if boss == .core {
                    units.removeAll { $0.kind == .coreNode }
                    acidGlobs.removeAll()
                }
                defeatedBossIDs.append(boss)
                if supplementalExpeditionDirector != nil {
                    supplementalExpeditionDirector?.defeat(boss, at: time)
                    applySupplementalBossRewards(at: enemy.position)
                    attack = nil
                    seams.removeAll()
                    shots.removeAll { $0.side == .hostile }
                    continue
                }
                // The last boss can offer a drive before the trophy montage starts.
                if clearedCampaignBosses, !isSandbox {
                    winningBuild = LastCombatBuild(location: isQuickSortie ? .quickSortie : .campaign(map),
                                                   robot: robot, loadout: armoryLoadout, chassis: chassisBuild)
                }
                receiveCampaignEdition(.boss(bossesDefeated), at: enemy.position)
                if tuning.offersHammerSalvage && boss == .hammer && map == .rust && !isSandbox &&
                    usesCampaignRewardRules && chassisBuild != nil && chassisBuild?.hammerDrive == nil {
                    hammerSalvageOrigin = enemy.position.vector
                }
                if tuning.offersSnakeSalvage && boss == .serpent && MapID.campaignCases.contains(map) && !isSandbox &&
                    usesCampaignRewardRules && chassisBuild != nil && chassisBuild?.snakeDrive == nil {
                    snakeSalvageOrigin = enemy.position.vector
                }
                if tuning.offersSpiderSalvage && boss == .arachna && MapID.campaignCases.contains(map) && !isSandbox &&
                    usesCampaignRewardRules && chassisBuild != nil && chassisBuild?.spiderDrive == nil {
                    spiderSalvageOrigin = enemy.position.vector
                }
                // Core payout is immediate so the final boss reward can never be missed on result.
                scrap += scrapPayout(18 + bossesDefeated * 4)
                attack = nil
                seams.removeAll()
                shots.removeAll { $0.side == .hostile }
                if bossesDefeated == scheduledBosses.count { continue }
                if isQuickSortie && enablesEvolution && armoryLoadout != nil {
                    pendingEvolutionBonus = bossesDefeated
                }
                if armoryLoadout != nil { drop(.trophy, at: enemy.position, value: 1) }
                nextBossAt = time + tuning.restBetweenBosses
                if overdriveRemaining <= 0 { overdriveCharge = min(100, overdriveCharge + 19) }
                for index in 0 ..< 7 {
                    let offset = BattlePoint(angle: Double(index) * 2 * .pi / 7) * 22
                    drop(.experience, at: enemy.position + offset, value: 9 + Double(bossesDefeated))
                }
                if boss == .hammer || health < maxHealth * 0.65 { drop(.repair, at: enemy.position, value: 23) }
            } else if let kind = enemy.kind {
                resolveEnemyVariantDeath(enemy)
                if kind == .splitter {
                    for child in 0..<3 where units.count < 68 {
                        let offset = BattlePoint(angle: Double(child) * 2 * .pi / 3) * 13
                        deployEnemy(.mini, at: enemy.position + offset)
                    }
                }
                if kind == .nest {
                    drop(.scrap, at: enemy.position, value: 10, sectorScaledScrap: true)
                    drop(.experience, at: enemy.position, value: 18)
                    if random.next() < 0.6 {
                        drop(.supply, at: enemy.position, value: 0, supply: CampaignRewards.rollSupply(roll: random.next()))
                    }
                    continue
                }
                if supplementalExpeditionDirector != nil {
                    applySupplementalEnemyRewards(enemy, kind: kind)
                    continue
                }
                let elite = enemy.fieldElite
                let charge = elite == nil ? 0.66 : CampaignFieldRewards.eliteOverdriveCharge
                if overdriveRemaining <= 0 { overdriveCharge = min(100, overdriveCharge + charge * chargeMultiplier) }
                let experienceMultiplier = (elite?.experienceMultiplier ?? 1) * (enemy.variant == nil ? 1 : 1.6)
                let sectorExperience: Double
                if let operationDirector {
                    sectorExperience = CampaignWaves.enemyScaling(on: map, elapsed: time, alert: operationDirector.alert.multiplier,
                                                                 speedRoll: 0.5, mode: .standard).experience
                } else if usesAuthoredLateWaves {
                    sectorExperience = CampaignWaves.enemyScaling(on: map, elapsed: time, alert: campaignAlert.multiplier,
                                                                 speedRoll: 0.5).experience
                } else {
                    sectorExperience = 1 + time * 0.0004
                }
                drop(.experience, at: enemy.position,
                     value: Double(kind.data.experience) * sectorExperience * experienceMultiplier + enemy.eatenExperience * 1.5)
                if enemy.vanguard != nil {
                    drop(.scrap, at: enemy.position, value: 2, sectorScaledScrap: true)
                    if enablesEvolution, vanguardPattern != nil, armoryLoadout != nil,
                       bossesDefeated < 3, lastPatrolReward != bossesDefeated, !patrolBonusReady {
                        patrolBonusReady = true
                        lastPatrolReward = bossesDefeated
                    }
                }
                let fortune = 1 + permanentUpgrades.luck
                if let elite {
                    if random.next() < 0.018 * fortune {
                        drop(.scrap, at: enemy.position, value: Double(1 + Int(random.next() * 3)), sectorScaledScrap: true)
                    }
                    if random.next() < 0.0025 * fortune {
                        drop(.repair, at: enemy.position, value: 0)
                    }
                    if operationDirector != nil {
                        drop(.trophy, at: enemy.position, value: 1)
                    } else {
                        let supply = CampaignRewards.rollSupply(roll: random.next())
                        drop(.supply, at: enemy.position, value: 0, supply: supply)
                        receiveCampaignEdition(.elite(enemy.id), at: enemy.position)
                    }
                    if elite.affix == .volatile {
                        eliteBursts.append(CampaignFieldBurst(id: issueID(), center: enemy.position, starts: time,
                                                              damage: enemy.damage * 1.4))
                    }
                } else {
                    let roll = random.next()
                    if roll < 0.16 * fortune {
                        drop(.scrap, at: enemy.position + BattlePoint(x: 7, y: -3), value: kind == .brute ? 2 : 1)
                    } else if roll < 0.205 * fortune {
                        drop(.repair, at: enemy.position + BattlePoint(x: -7, y: -3), value: 10)
                    }
                }
            }
        }
        // The activation pulse can defeat the last boss while the reveal blocks combat.
        if overdriveIntro == nil, chassisAssemblies.isEmpty, clearedCampaignBosses { completeCampaignVictory() }
    }

    private func releaseFieldCache(_ cache: Unit) {
        emitVisualEvent(.enemyBreak, at: cache.position, heading: 0, radius: cache.radius)
        switch CampaignFieldRewards.cacheLoot(random: { self.random.next() }) {
        case .repair: drop(.repair, at: cache.position, value: 0)
        case .scrap(let amount): drop(.scrap, at: cache.position, value: Double(amount), sectorScaledScrap: true)
        case .attractor: drop(.attractor, at: cache.position, value: 0)
        case .emp: drop(.emp, at: cache.position, value: 0)
        case .freeze: drop(.freeze, at: cache.position, value: 5)
        }
        receiveCampaignEdition(.cache(cache.id), at: cache.position)
    }

    func drop(_ kind: PickupKind, at point: BattlePoint, value: Double, supply: CampaignSupplyKind? = nil,
              sectorScaledScrap: Bool = false, isLargeTrophy: Bool = false) {
        guard workshopTrial == nil, supplementalArenaDirector == nil, kind != .supply || supply != nil else { return }
        var amount = value
        if kind == .experience, loot.count >= 220 {
            var farthest: Int?
            var farthestDistance = -1.0
            for index in loot.indices where loot[index].kind == .experience && !loot[index].pulled {
                let gap = loot[index].position - position
                let distance = gap.dot(gap)
                if distance > farthestDistance {
                    farthest = index
                    farthestDistance = distance
                }
            }
            if let pooled = farthest ?? loot.firstIndex(where: { $0.kind == .experience }) {
                amount += loot.remove(at: pooled).value
            }
        }
        if loot.count >= 250, kind == .trophy || kind == .supply || kind == .experience {
            if let expendable = loot.firstIndex(where: { $0.kind != .trophy && $0.kind != .supply && $0.kind != .experience }) {
                loot.remove(at: expendable)
            } else if kind != .experience, let first = loot.firstIndex(where: { $0.kind == .experience }),
                      let other = loot.indices.dropFirst(first + 1).first(where: { loot[$0].kind == .experience }) {
                loot[other].value += loot[first].value
                loot.remove(at: first)
            }
        }
        if loot.count < 250 {
            loot.append(Loot(id: issueID(), kind: kind, value: amount,
                            position: clampToArena(point, clearance: 5), supply: supply,
                            sectorScaledScrap: sectorScaledScrap, isLargeTrophy: isLargeTrophy))
        }
    }

    func gatherLoot(_ dt: Double) {
        guard chassisAssemblies.isEmpty else { return }
        let radius = robot.data.pickupRadius + Double(rank(.magnet) * 12)
            + 55 * (permanentUpgrades.pickupRadius + chassisAttributes[.magnet])
        var consumed = [Int]()
        for index in loot.indices {
            let gap = position - loot[index].position
            let distance = gap.length
            if distance <= Self.playerRadius + 6 {
                let item = loot[index]
                switch item.kind {
                case .experience: gainExperience(item.value)
                case .scrap:
                    scrap += item.sectorScaledScrap ? scaledLootScrap(Int(item.value)) : scrapPayout(Int(item.value))
                case .repair:
                    let repair = item.value > 0 ? item.value : 30 + maxHealth * 0.12
                    health = min(maxHealth, health + repair)
                case .supply:
                    if let supply = item.supply { collectCampaignSupply(supply) }
                case .trophy:
                    if supplementalExpeditionDirector != nil {
                        let kind: TrophyRewards.Kind = item.isLargeTrophy ? .expeditionBoss : .expeditionElite
                        if let reward = awardTrophy(kind) {
                            expeditionTrophy = BattleTrophyReceipt(id: item.id, visualTime: visualTime, reward: reward)
                        }
                    } else if operationDirector != nil {
                        if let reward = awardTrophy(.operationElite) {
                            operationTrophy = BattleTrophyReceipt(id: item.id, visualTime: visualTime, reward: reward)
                        }
                    } else {
                        goldTrophies += Int(item.value)
                    }
                case .attractor:
                    for gem in loot.indices where loot[gem].kind == .experience { loot[gem].pulled = true }
                case .emp: dischargeCacheEMP()
                case .freeze: supplyFreezeUntil = max(supplyFreezeUntil, time + item.value)
                }
                consumed.append(index)
                if !chassisAssemblies.isEmpty { break }
            } else if loot[index].pulled || distance < radius {
                loot[index].pulled = true
                loot[index].position = loot[index].position + gap.normalized() * min(distance, 350 * dt)
            }
        }
        for index in consumed.reversed() { loot.remove(at: index) }
    }

    private func dischargeCacheEMP() {
        for index in units.indices where !units[index].isFieldCache && units[index].serpentJoint == nil {
            let enemy = units[index]
            let delta = enemy.position - position
            guard abs(delta.x) <= 540, abs(delta.y) <= 340 else { continue }
            damageUnit(at: index, amount: enemy.boss == nil ? max(200, 0.6 * enemy.maxHealth) : 0.04 * enemy.maxHealth,
                       relayAmplified: false)
        }
    }

    private func collectCampaignSupply(_ supply: CampaignSupplyKind) {
        let reward = supply.reward(health: health, maxHealth: maxHealth, elapsed: time,
                                   freezeRemaining: max(0, supplyFreezeUntil - time), scrapRoll: random.next())
        switch reward {
        case .repair(let amount): health = min(maxHealth, health + amount)
        case .scrap(let amount): scrap += scaledLootScrap(amount)
        case .experience(let amount): gainExperience(amount)
        case .freeze(let duration): supplyFreezeUntil = max(supplyFreezeUntil, time + duration)
        }
    }

    private var expeditionGreed: Double {
        1 + permanentUpgrades.scrap + chassisAttributes[.greed] + prototypeInnateAttributes[.greed]
    }

    private func scaledLootScrap(_ amount: Int) -> Int {
        if let expedition = supplementalExpeditionDirector {
            return SupplementalExpeditionRewards.fieldScrap(amount, on: expedition.id, greed: expeditionGreed)
        }
        return CampaignRewards.supplyScrap(amount, on: map, bonus: permanentUpgrades.scrap + chassisAttributes[.greed])
    }

    private var trophyLuck: Double {
        1 + permanentUpgrades.luck + chassisAttributes[.luck] + prototypeInnateAttributes[.luck]
    }

    private func awardTrophy(_ kind: TrophyRewards.Kind) -> BattleTrophyReward? {
        guard !isSandbox, var weapons = armoryLoadout, var chassis = chassisBuild else { return nil }
        let award = TrophyRewards.apply(to: &weapons, chassis: &chassis, kind: kind, mountPlans: mountEvolutionPlans,
                                        goal: buildGoalDirector.goal, luck: trophyLuck, random: { self.random.next() })
        let metal = scaledLootScrap(award.rawScrap)
        scrap += metal
        armoryLoadout = weapons
        queueChassisAssemblies(award.chassisChanges, montage: true)
        for mount in weapons.weapons where mount.evolution != nil { mountEvolutionPlans[mount.slot] = nil }
        return BattleTrophyReward(scrap: metal, items: award.items)
    }

    func awardSupplementalExpeditionCargo() {
        guard let expedition = supplementalExpeditionDirector else { return }
        scrap += scaledLootScrap(expedition.id.definition.route.cacheScrap)
    }

    private func applySupplementalExpeditionFiller(_ filler: SupplementalExpeditionFiller) {
        if let (stat, amount) = filler.modifier, let build = chassisBuild {
            expeditionFillerModifiers[stat, default: 0] += amount
            applyChassis(build)
        } else if filler == .repair {
            health = min(maxHealth, health + maxHealth * 0.35)
        } else if filler == .scrap {
            scrap += Int((30 * expeditionGreed).rounded())
        }
    }

    func supplementalExpeditionSettlementBonus() -> Int {
        guard let expedition = supplementalExpeditionDirector else { return 0 }
        return SupplementalExpeditionRewards.settlementBonus(on: expedition.id, elapsed: time, bosses: bossesDefeated,
                                                              level: level, greed: expeditionGreed)
    }

    private func applySupplementalBossRewards(at point: BattlePoint) {
        let gemValue = SupplementalExpeditionRewards.bossGemValue(elapsed: time)
        for _ in 0..<SupplementalExpeditionRewards.bossGemCount {
            let offset = BattlePoint(angle: random.between(0, 2 * .pi)) * random.between(10, 70)
            dropSupplementalGem(at: point + offset, value: gemValue)
        }
        let metal = SupplementalExpeditionRewards.bossFieldScrap(roll: random.next())
        drop(.trophy, at: point, value: 1, isLargeTrophy: true)
        drop(.scrap, at: point + BattlePoint(x: 20, y: 0), value: Double(metal), sectorScaledScrap: true)
        if overdriveRemaining <= 0 {
            overdriveCharge = min(100, overdriveCharge + SupplementalExpeditionRewards.bossOverdrive)
        }
    }

    private func applySupplementalEnemyRewards(_ enemy: Unit, kind: EnemyKind) {
        let elite = enemy.fieldElite
        let charge = elite == nil ? SupplementalExpeditionRewards.standardOverdrive : CampaignFieldRewards.eliteOverdriveCharge
        if overdriveRemaining <= 0 { overdriveCharge = min(100, overdriveCharge + charge * chargeMultiplier) }
        let experience = Double(kind.data.experience) * (1 + time / 60 * 0.02) * enemy.expeditionExperienceMultiplier
            * (elite?.experienceMultiplier ?? 1) * (enemy.variant == nil ? 1 : 1.6)
        dropSupplementalGem(at: enemy.position, value: experience)
        if enemy.eatenExperience > 0 {
            dropSupplementalGem(at: enemy.position + BattlePoint(x: 6, y: 0), value: enemy.eatenExperience * 1.5)
        }
        let extra = SupplementalExpeditionRewards.ordinaryLoot(luck: trophyLuck, random: { self.random.next() })
        if let metal = extra.scrap { drop(.scrap, at: enemy.position, value: Double(metal), sectorScaledScrap: true) }
        if extra.repair { drop(.repair, at: enemy.position, value: 0) }
        if let elite {
            drop(.trophy, at: enemy.position, value: 1)
            if elite.affix == .volatile {
                eliteBursts.append(CampaignFieldBurst(id: issueID(), center: enemy.position, starts: time, damage: enemy.damage * 1.4))
            }
        }
    }

    private func dropSupplementalGem(at point: BattlePoint, value: Double) {
        let offset = BattlePoint(x: random.between(-4, 4), y: random.between(-4, 4))
        drop(.experience, at: point + offset, value: value)
    }

    func scrapPayout(_ amount: Int) -> Int {
        guard permanentUpgrades.scrap > 0 else { return amount }
        let total = Double(amount) * (1 + permanentUpgrades.scrap)
        let whole = floor(total)
        return Int(whole) + (random.next() < total - whole ? 1 : 0)
    }
}

extension Battle {
    private var droneBaseCount: Int { min(8, 2 + (rank(.arsenal) + 2) / 3) }
    var droneRadius: Double { 64 + Double(rank(.arsenal) / 3) * 7 }
    var droneDamage: Double { 9 + Double(rank(.arsenal) / 2) * 4 }

    func droneOffset(_ index: Int) -> BattlePoint {
        let angle = time * 2.6 + Double(index) * 2 * .pi / Double(droneBaseCount)
        return BattlePoint(angle: angle) * droneRadius
    }

    func swarmOffset(_ index: Int) -> BattlePoint {
        guard let swarm = prototypeSwarm else { return .zero }
        let elapsed = overdriveDuration - overdriveRemaining
        let angle = elapsed * swarm.angularSpeed + Double(index) * 2 * .pi / Double(swarm.count)
        let area: Double = armoryLoadout == nil ? 1 : armoryArea
        let radius: Double = swarm.orbitRadius * area
        return BattlePoint(angle: angle) * radius
    }

    func orbitalVisual(id: Int, offset: BattlePoint, overdrive: Bool) -> ProjectileState {
        ProjectileState(id: id, side: .player, position: (position + offset).vector, heading: offset.direction + .pi / 2,
                        radius: overdrive ? 7 : 8, age: 0, isOrbital: true, isOverdriveOrbital: overdrive,
                        weapon: nil, slot: nil, evolution: nil, altitude: 0, style: nil, launchOrigin: nil,
                        chassisMechanic: nil, chassisEmitter: nil)
    }

    var blasterStats: (damage: Double, interval: Double, rounds: Int, pierce: Int) {
        Self.blasterStages[rank(.arsenal)]
    }

    var outputCooldown: Double {
        let reduction = permanentUpgrades.cooldownReduction + chassisAttributes[.cdr] + prototypeInnateAttributes[.cdr]
        let floor = armoryLoadout == nil ? 0.30 : 0.35
        return pow(0.88, Double(rank(.capacitor))) * max(floor, 1 - reduction)
    }

    var estimatedDamagePerSecond: Double {
        if let armoryLoadout {
            return estimatedArmoryDamage(armoryLoadout) * sustainedWeaponPower
        }
        let output: Double
        if robot.data.usesDrones {
            output = droneDamage * Double(droneBaseCount) * 2.6 / (2 * .pi)
        } else {
            let stats = blasterStats
            let burstSpacing = Double(stats.rounds) * (5.0 / 60)
            let cycle = max(stats.interval * outputCooldown, burstSpacing, 0.20)
            output = stats.damage * Double(stats.rounds) / cycle
        }
        return output * robot.data.damageMultiplier
    }

    func firePlayer(_ dt: Double) {
        if robot.data.usesDrones {
            hitWithDrones()
            return
        }
        blasterCooldown = max(0, blasterCooldown - dt)
        burstDelay = max(0, burstDelay - dt)
        let stats = blasterStats
        let boosting = overdriveRemaining > 0
        if burstRemaining == 0 && blasterCooldown <= 0 {
            burstRemaining = stats.rounds
            blasterCooldown = max(0.20, stats.interval * outputCooldown * (boosting ? 0.5 : 1))
        }
        guard burstRemaining > 0, burstDelay <= 0 else { return }
        let nearest = units.lazy.filter { $0.health > 0 && $0.phaseUntil <= self.time && ($0.position - self.position).length <= 560 }
            .min { ($0.position - self.position).length < ($1.position - self.position).length }
        guard let nearest else {
            // Avoid spending a full cycle on an empty arena.
            burstRemaining = 0
            blasterCooldown = 0.06
            return
        }
        let direction = (nearest.position - position).normalized(or: facing)
        facing = direction
        let origin = position + direction * 13 + direction.perpendicular * -5
        addShot(side: .player, from: origin, direction: direction, speed: 470,
                damage: stats.damage * robot.data.damageMultiplier * (boosting ? 1.5 : 1),
                life: 1.3, radius: 5, pierce: stats.pierce)
        burstRemaining -= 1
        burstDelay = boosting ? 0.046 : 0.08
    }

    func hitWithDrones(includeBase: Bool = true) {
        let orbit = includeBase ? (0 ..< droneBaseCount).map { position + droneOffset($0) } : []
        let active = overdriveRemaining > 0
        let swarm = active ? prototypeSwarm : nil
        let storm = swarm.map { info in (0 ..< info.count).map { position + swarmOffset($0) } } ?? []
        let interval = robot.data.attackInterval * outputCooldown * (active ? 0.5 : 1)
        let power = robot.data.damageMultiplier * (active ? 1.5 : 1)
        for index in units.indices where units[index].health > 0 && units[index].phaseUntil <= time {
            let enemy = units[index]
            let reach = 8 + enemy.radius
            if time - enemy.lastDroneHit >= interval && orbit.contains(where: { ($0 - enemy.position).length <= reach }) {
                units[index].lastDroneHit = time
                damageUnit(at: index, amount: droneDamage * power)
            }
            if let swarm, units[index].health > 0 && time - enemy.lastSwarmHit >= swarm.targetCooldown &&
                storm.contains(where: { ($0 - enemy.position).length <= swarm.hitRadius + enemy.radius }) {
                units[index].lastSwarmHit = time
                if armoryLoadout == nil {
                    damageUnit(at: index, amount: swarm.damage * power)
                } else {
                    applyWeaponDamage(swarm.damage * weaponPower, to: index)
                    let push = (units[index].position - position).normalized(or: facing)
                    shove(index, direction: push, force: swarm.knockback)
                }
            }
        }
    }

    @discardableResult
    func addShot(side: ProjectileSide, from start: BattlePoint, direction: BattlePoint, speed: Double,
                 damage: Double, life: Double, radius: Double, pierce: Int = 1,
                 armory flight: WeaponFlight? = nil, guardable: Bool = false, chassis: ChassisFlight? = nil,
                 serpentVenom: Bool = false, variantFrost: Bool = false,
                 hostileVisual: HostileProjectileVisual? = nil) -> Bool {
        guard shots.count < (armoryLoadout == nil ? 140 : 240) else { return false }
        let id = issueID()
        shots.append(Shot(id: id, side: side, velocity: direction * speed, radius: radius, damage: damage,
                          position: start, remaining: life, hitsLeft: pierce, armory: flight, chassis: chassis, guardable: guardable,
                          serpentVenom: serpentVenom, variantFrost: variantFrost, hostileVisual: hostileVisual))
        if side == .player && chassis == nil {
            playerShot = PlayerShotState(id: id, time: visualTime, position: position.vector,
                                         projectileOrigin: start.vector, heading: direction.direction,
                                         weapon: flight?.mount.weapon, slot: flight?.mount.slot)
        }
        return true
    }

    func moveShots(_ dt: Double) {
        var expired = [Int]()
        for index in shots.indices {
            var shot = shots[index]
            let start = shot.position
            if var scythe = shot.supplementalScythe {
                guard let host = units.first(where: { $0.id == scythe.host && $0.health > 0 }),
                      let destination = scythe.advance(dt, hostPosition: host.position, target: position) else {
                    expired.append(index)
                    continue
                }
                shot.position = destination
                shot.velocity = (destination - start) * (1 / dt)
                shot.age += dt
                shot.supplementalScythe = scythe
                if impactFraction(from: start, to: destination, target: position, radius: shot.radius + Self.playerRadius - 4) != nil {
                    _ = hurt(shot.damage)
                }
                shots[index] = shot
                if phase != .playing { break }
                continue
            }
            updateWeaponFlight(&shot, dt: dt)
            advanceChassisFlight(&shot, dt: dt)
            let frozen = shot.side == .hostile && time < supplyFreezeUntil
            let end = frozen ? start : shot.position + shot.velocity * dt
            shot.position = end
            shot.remaining -= frozen ? dt * 2 : dt
            shot.age += dt
            if shot.side == .hostile {
                let contactRadius = shot.radius + Self.playerRadius - (shot.serpentVenom || shot.variantFrost ? 4 : 0)
                if !frozen && shot.guardable,
                   let hit = evolutionCombat.intercept(from: start, to: end, radius: shot.radius, at: time) {
                    emitChassis(.bastion, .impact, from: hit, radius: 11, duration: 0.19)
                    shot.hitsLeft = 0
                } else if !frozen && shot.guardable && interceptWithDeflector(shot, from: start, to: end) {
                    workshopTrial?.benchmark?.recordInterception()
                    shot.hitsLeft = 0
                } else if impactFraction(from: start, to: end, target: position, radius: contactRadius) != nil {
                    if shot.variantFrost, immunity <= 0, dashRemaining <= 0, overdriveRemaining <= 0 {
                        coldUntil = max(coldUntil, time + 1.6)
                        emitVariantFrostImpact()
                    }
                    _ = hurt(shot.damage)
                    shot.hitsLeft = 0
                }
            } else if shot.armory?.style != .grenade && shot.hitsLeft > 0 {
                let alreadyStruck = shot.struck
                let radius = shot.radius
                // Collide along the entire swept segment, foremost targets first in a piercing burst.
                let impacts = units.indices.compactMap { unitIndex -> (Int, Double)? in
                    let enemy = units[unitIndex]
                    guard enemy.health > 0, enemy.phaseUntil <= time, !alreadyStruck.contains(enemy.id),
                          let fraction = impactFraction(from: start, to: end, target: enemy.position, radius: radius + enemy.radius)
                    else { return nil }
                    return (unitIndex, fraction)
                }.sorted { $0.1 < $1.1 }
                for (unitIndex, fraction) in impacts where shot.hitsLeft > 0 {
                    let impact = start + (end - start) * fraction
                    shot.struck.append(units[unitIndex].id)
                    shot.hitsLeft -= 1
                    if shot.armory != nil {
                        if resolveWeaponImpact(&shot, at: impact, enemy: unitIndex) { break }
                    } else if !resolveChassisImpact(shot, at: impact, target: unitIndex) {
                        emitVisualEvent(.playerHit, at: impact, heading: shot.velocity.direction, radius: radius)
                        damageUnit(at: unitIndex, amount: shot.damage)
                    }
                }
            }
            if shot.hitsLeft <= 0 || shot.remaining <= 0 {
                finishWeaponFlight(shot)
                expired.append(index)
            }
            shots[index] = shot
            if phase != .playing { break }
        }
        for index in expired.reversed() { shots.remove(at: index) }
    }

    func impactFraction(from start: BattlePoint, to end: BattlePoint, target: BattlePoint, radius: Double) -> Double? {
        let offset = start - target
        let travel = end - start
        let constant = offset.dot(offset) - radius * radius
        if constant <= 0 { return 0 }
        let quadratic = travel.dot(travel)
        guard quadratic > 0 else { return nil }
        let linear = offset.dot(travel)
        let discriminant = linear * linear - quadratic * constant
        guard discriminant >= 0 else { return nil }
        let first = (-linear - sqrt(discriminant)) / quadratic
        return (0 ... 1).contains(first) ? first : nil
    }

    private func clampToArena(_ point: BattlePoint, clearance: Double) -> BattlePoint {
        if let extent = supplementalExpeditionDirector?.world.snapshot.halfExtent { return point.contained(in: extent - clearance) }
        return supplementalArenaDirector?.clamp(point, clearance: clearance) ?? point.contained(in: Self.halfArena - clearance)
    }

    func resolveWorldPosition(_ next: BattlePoint, radius: Double, arenaRadius: Double) -> BattlePoint {
        if let arena = supplementalArenaDirector {
            return arena.resolvePosition(next, radius: radius, clearance: arenaRadius)
        }
        let clamped = clampToArena(next, clearance: arenaRadius)
        if let expedition = supplementalExpeditionDirector {
            return expedition.world.resolveStructures(at: clamped.vector, radius: radius).point
        }
        return worldObstacles.reduce(clamped) { $1.pushOut($0, radius: radius) }
    }

    // Route and relay masts occupy part of their interaction rings. Treat a
    // pull, push, dash or blink like a walk for the solid base, and only then
    // apply the usual walls and arena bounds to the tangential displacement.
    func resolvePlayerGround(_ next: BattlePoint) -> BattlePoint {
        var target = next
        if uses074Rules {
            if let beacon = routeBeacon {
                target = slideAroundMast(to: target, center: beacon, interaction: CampaignRouteSnapshot.beaconRadius)
            }
            if let station = campaignRelay.station {
                target = slideAroundMast(to: target, center: station.position, interaction: CampaignRelay.radius)
            }
        }
        return resolveWorldPosition(target, radius: Self.playerRadius * 0.7, arenaRadius: Self.playerRadius)
    }

    private func slideAroundMast(to target: BattlePoint, center: BattlePoint, interaction: Double) -> BattlePoint {
        let start = position - center
        let travel = target - position
        // Skip distant masts before asking for the chassis footprint.
        guard abs(start.x) <= abs(travel.x) + interaction, abs(start.y) <= abs(travel.y) + interaction else {
            return target
        }
        // Keep contact inside the activation ring, even on the widest tracks.
        let reach = min(interaction - 1, 17 + Self.playerRadius + chassisPadding)
        guard let hit = impactFraction(from: position, to: target, target: center, radius: reach) else {
            return target
        }
        let contact = start + travel * hit
        let normal = contact.normalized(or: BattlePoint(x: 0, y: -1))
        let remaining = travel * (1 - hit)
        let slide = remaining - normal * min(0, remaining.dot(normal))
        return center + normal * reach + slide
    }

    private func resolvePlayerPosition(_ next: BattlePoint) -> BattlePoint {
        guard workshopTrial != nil else { return resolvePlayerGround(next) }
        return BattlePoint(x: min(WorkshopPracticeScenario.halfWidth, max(-WorkshopPracticeScenario.halfWidth, next.x)),
                           y: min(WorkshopPracticeScenario.halfHeight, max(-WorkshopPracticeScenario.halfHeight, next.y)))
    }
}

extension Battle {
    var worldHazards: [BattleHazard] {
        guard !isSandbox, supplementalExpeditionDirector == nil else { return [] }
        switch map {
        case .rust: return BattleWorld.rustHazards
        case .cryo: return BattleWorld.cryoHazards
        case .neon: return BattleWorld.neonHazards
        case .orbit: return BattleWorld.orbitHazards
        case .hive: return BattleWorld.hiveHazards
        case .spillway: return BattleWorld.spillwayHazards
        }
    }

    var worldObstacles: [BattleObstacleState] {
        guard !isSandbox, supplementalExpeditionDirector == nil else { return [] }
        switch map {
        case .cryo: return BattleWorld.cryoObstacles
        case .neon: return BattleWorld.neonObstacles
        case .orbit: return BattleWorld.orbitObstacles
        case .hive: return BattleWorld.hiveObstacles
        case .spillway: return BattleWorld.spillwayObstacles
        default: return []
        }
    }
}

private extension Battle {
    func warning(_ shape: AttackShape, kind: BattleTelegraphKind = .attack) -> Warning {
        Warning(id: issueID(), shape: shape, kind: kind)
    }

    var operationCurrentFlowing: Bool {
        guard operationDirector?.id == .distributor, let channel = BattleWorld.spillwayHazards.first else { return false }
        return channel.state(at: time).phase == .active
    }

    var operationProgress: OperationProgress? {
        guard let operationDirector else { return nil }
        let leader = units.first { $0.id == operationDirector.raidLeader && $0.health > 0 }
        return operationDirector.snapshot(at: time, health: health, position: position, flowing: operationCurrentFlowing,
                                          leader: leader.map { (position: $0.position, radius: $0.radius) })
    }

    func deployOperationRaid() {
        guard orbitRaid == nil, let scheduled = operationDirector?.dueRaid(at: time) else { return }
        let angle = (random.next() < 0.5 ? 0 : Double.pi) + random.between(-0.34, 0.34)
        let direction = BattlePoint(angle: angle)
        let entry = position - direction * 360
        if let leader = startOrbitRaid(from: entry, direction: direction, passes: 2, operation: scheduled) {
            operationDirector?.beginRaid(leader: leader)
        }
    }

    func runOperationWaves(_ dt: Double, velocity: BattlePoint = .zero) {
        guard let operation = operationDirector?.id else { return }
        runCampaignFieldRewardDirector()
        operationDirector?.alert.advance(elapsed: time, seconds: dt)
        let alert = operationDirector?.alert.multiplier ?? 1
        advanceCampaignEncounters(on: map, seconds: dt, velocity: velocity,
                                  alert: alert, dps: operationDirector?.alert.damagePerSecond ?? 0,
                                  bossActive: false, allowEliteAffixes: fieldRewards.hasAnnouncedFirstAffixedElite,
                                  actorCeiling: CampaignEncounterDirector.operationCeiling, hurtPlayer: { self.hurt($0) })
        let available = units.lazy.filter { !$0.isFieldCache && $0.health > 0 }.count
        let packs = operationDirector?.waves.advance(on: operation.data.map, elapsed: time, seconds: dt,
                                                     liveCount: available, bossActive: false, frozen: time < supplyFreezeUntil,
                                                     alert: alert, waveIntervalScale: tuning.waveIntervalScale,
                                                     maxLiveActors: 72, mode: .standard, random: { self.random.next() }) ?? []
        spawnWorldPacks(packs)
    }

    func updateHiveNests(activeBoss: Bool) {
        guard !activeBoss else { return }
        let route = BattlePoint(x: 57, y: 257)
        if !routeNestPlaced && (position - route).length <= 112 {
            routeNestPlaced = true
            deployNest(at: route, capacity: 4, healthScale: 0.27)
        }
        if time >= nextHiveNest, units.lazy.filter({ $0.kind == .nest && $0.health > 0 }).count < 2 {
            let angle = random.between(0, .pi * 2)
            let distance = random.between(520, 680)
            let site = position + BattlePoint(angle: angle) * distance
            deployNest(at: site, capacity: 14 + Int(time / 180) * 2, healthScale: 1)
            nextHiveNest = time + random.between(70, 95)
        }
    }

    func deployNest(at point: BattlePoint, capacity: Int, healthScale: Double) {
        let radius = EnemyKind.nest.data.radius
        let center = resolveWorldPosition(point, radius: radius, arenaRadius: radius)
        let health = max(18, estimatedDamagePerSecond * 11 * healthScale)
        units.append(Unit(id: issueID(), kind: .nest, boss: nil, maxHealth: health, speed: 0, radius: radius,
                          damage: 0, position: center, health: health, shotCooldown: 2.2, bornAt: time,
                          nextBroodElite: time + 45, nestCapacity: capacity))
    }

    func advanceNest(at index: Int, dt: Double) -> [HiveNestSpawn] {
        let nest = units[index]
        units[index].shotCooldown -= dt
        let mature = time - nest.bornAt >= 45
        let raisesElite = mature && time >= nest.nextBroodElite
        guard raisesElite || units[index].shotCooldown <= 0 else { return [] }
        let children = units.lazy.filter { $0.hiveHost == nest.id && $0.health > 0 }.count
        let capacity = min(nest.nestCapacity, max(0, 68 - units.count)) - children
        guard capacity > 0 else {
            units[index].shotCooldown = 0.8
            return []
        }
        let count = raisesElite ? 1 : min(capacity, 2 + min(3, Int(time / 240)))
        if raisesElite { units[index].nextBroodElite = time + 16 }
        else { units[index].shotCooldown = mature ? 1.7 : 2.6 }
        return (0..<count).map { _ in
            let angle = random.between(0, .pi * 2)
            let origin = nest.position + BattlePoint(angle: angle) * (nest.radius + 12)
            let families: [EnemyKind] = [.brute, .charger, .gunner]
            let kind = raisesElite ? families[Int(random.next() * Double(families.count))] : nextEnemy()
            let elite = raisesElite ? CampaignEliteSpawn(kind: kind, affix: nil) : nil
            return HiveNestSpawn(kind: kind, origin: origin, parent: nest.id, elite: elite)
        }
    }

    func steerHiveEater(at index: Int, toward direction: BattlePoint) -> BattlePoint {
        let eater = units[index]
        guard let crystal = units[index].eaterFeeding.crystalIndex(at: time, near: eater.position, in: loot) else {
            return direction * 0.9
        }
        let gap = loot[crystal].position - eater.position
        if gap.length < eater.radius + 4 {
            units[index].eatenExperience += loot.remove(at: crystal).value
            units[index].eaterFeeding.clearTarget()
            let limit = EnemyKind.eater.data.radius * 1.8
            units[index].radius = max(eater.radius, min(limit, eater.radius + 0.35))
            units[index].health = min(eater.maxHealth * 2, eater.health + eater.maxHealth * 0.05)
        }
        let aim = gap.normalized(or: direction)
        units[index].heading = aim.direction
        return aim * 1.1
    }

    func steerHiveSpitter(at index: Int, direction: BattlePoint, distance: Double, dt: Double) -> BattlePoint {
        units[index].shotCooldown -= dt
        if distance < 340 && units[index].shotCooldown <= 0 {
            acidGlobs.append(AcidGlob(id: issueID(), center: position, damage: units[index].damage,
                                      started: time, warningDuration: 1.26))
            units[index].shotCooldown = random.between(2.8, 3.6)
        }
        if distance > 230 { return direction }
        if distance < 150 { return direction * -0.8 }
        return .zero
    }

    func advanceAcidGlobs() {
        for glob in acidGlobs where time - glob.started + 1e-8 >= glob.warningDuration {
            let circle = Warning(id: glob.id, shape: .circle(center: glob.center, radius: 34), kind: .acid)
            seams.append(LingeringSeam(warning: circle, damage: glob.damage, remaining: 3.2, nextHit: 0))
        }
        acidGlobs.removeAll { time - $0.started + 1e-8 >= $0.warningDuration }
    }

    private var usesHiveCoreCycle: Bool { map == .hive && supplementalExpeditionDirector == nil }
    private var usesCampaignHiveRoutine: Bool { (map == .orbit || map == .hive) && supplementalExpeditionDirector == nil }

    private var coreShieldLinks: [CoreShieldLinkState] {
        guard usesHiveCoreCycle, let host = units.first(where: { $0.boss == .core && $0.health > 0 && $0.coreShieldActive })
        else { return [] }
        return units.compactMap { node in
            guard node.kind == .coreNode, node.hiveHost == host.id, node.health > 0 else { return nil }
            return CoreShieldLinkState(id: node.id, hostID: host.id, hostPosition: host.position.vector,
                                       nodePosition: node.position.vector, hitFlashRemaining: max(0, node.coreNodeHitFlashUntil - time))
        }
    }

    func updateCoreShield() {
        guard let index = units.firstIndex(where: { $0.boss == .core && $0.health > 0 }) else { return }
        let core = units[index]
        if core.healthFraction <= 0.25, !core.coreShieldStarted {
            units[index].coreShieldStarted = true
            units[index].coreShieldActive = true
            units[index].coreShieldDeploying = usesHiveCoreCycle
            let health = max(1, core.maxHealth * 0.025)
            for slot in 0..<4 {
                // Preserve web's clockwise slot order in the native Y-up coordinate system.
                let angle = Double(slot) * .pi / 2 * (usesHiveCoreCycle ? -1 : 1)
                let spot = usesHiveCoreCycle ? core.position : clampToArena(
                    core.position + BattlePoint(angle: angle) * HiveCoreCombat.nodeOrbitRadius, clearance: 16)
                units.append(Unit(id: issueID(), kind: .coreNode, boss: nil, maxHealth: health, speed: 0, radius: 16,
                                  damage: 0, position: spot, health: health, shotCooldown: 0,
                                  coreAngle: angle, hiveHost: core.id, bornAt: time))
            }
            attack = nil
            if !usesHiveCoreCycle { nextBossAttack = time + 1.4 }
        } else if core.coreShieldActive {
            let liveNodes = units.lazy.filter { $0.kind == .coreNode && $0.hiveHost == core.id && $0.health > 0 }
            if core.coreShieldDeploying, liveNodes.allSatisfy({ ($0.position - core.position).length >= $0.radius * 2 }) {
                units[index].coreShieldDeploying = false
            }
            if (!usesHiveCoreCycle || core.phaseUntil <= time), liveNodes.isEmpty {
                units[index].coreShieldActive = false
                attack = BossAttack(boss: .core, phase: 3, warningDuration: 0, activeDuration: 0,
                                    recoveryDuration: HiveCoreCombat.shieldVentDuration,
                                    source: core.position, direction: .zero, reach: 0, target: core.position,
                                    warnings: [], recoveryDamage: HiveCoreCombat.ventDamage,
                                    recoveryTitle: usesHiveCoreCycle ? "Реактор открыт" : nil)
            }
        }
    }

    func moveCoreNode(at index: Int, dt: Double, movementStep: Double) {
        let node = units[index]
        guard let host = units.first(where: { $0.id == node.hiveHost && $0.health > 0 }) else {
            if usesHiveCoreCycle { units[index].hiveHost = nil }
            units[index].health = 0
            return
        }
        if let signature = attack?.signature, signature.beats.dropFirst(signature.beat).joined().contains(where: {
            $0.sourceUnit == node.id
        }) { return }
        // The web's reverse traversal leaves newly appended nodes at their birth positions for one tick.
        if usesHiveCoreCycle, node.bornAt == time || node.stun > 0 || node.freezeUntil > time { return }
        // Field movement modifiers affect pursuit speed, not the source's orbit clock.
        let orbitStep = usesHiveCoreCycle ? -dt : movementStep
        units[index].coreAngle += orbitStep * HiveCoreCombat.nodeOrbitSpeed
        let target = host.position + BattlePoint(angle: units[index].coreAngle) * HiveCoreCombat.nodeOrbitRadius
        let next = node.position + (target - node.position) * min(1, movementStep * HiveCoreCombat.nodeOrbitTracking)
        units[index].position = clampToArena(next, clearance: node.radius)
    }

    func fireCoreProjectiles(at index: Int, dt: Double) {
        let isExpedition = supplementalExpeditionDirector != nil
        let core = units[index]
        let phase = attackPhase(.core, fraction: core.healthFraction)
        if isExpedition && phase == 3 && time >= core.nextCoreFan {
            units[index].nextCoreFan = time + 2.2
            fireCoreFan(from: core)
        }
        units[index].shotCooldown -= dt
        guard units[index].shotCooldown <= 0 else { return }
        units[index].shotCooldown = phase == 1 ? 0.16 : phase == 2 ? 0.6 : 1.1
        // The source's clockwise phase-I spiral uses a Y-down coordinate system.
        let winding = usesHiveCoreCycle && phase == 1 ? -1.0 : 1.0
        units[index].coreAngle = phase == 3 && usesHiveCoreCycle ? random.between(0, 2 * .pi) : core.coreAngle + winding * 0.32
        let ringHeading = usesHiveCoreCycle ? units[index].coreAngle : core.coreAngle
        let count = phase == 1 ? 3 : phase == 2 ? 1 : 24
        for shot in 0..<count {
            let angle = phase == 2 ? (position - core.position).direction : ringHeading + winding * Double(shot) * (2 * .pi / Double(count))
            addShot(side: .hostile, from: core.position, direction: BattlePoint(angle: angle),
                    speed: phase == 2 ? 210 : phase == 1 && (isExpedition || usesHiveCoreCycle) ? 135 : 140,
                    damage: core.damage * (phase == 2 ? 0.7 : 0.6), life: isExpedition || usesHiveCoreCycle ? 4 : 3.2,
                    radius: phase == 2 && (isExpedition || usesHiveCoreCycle) ? 7 : 6, hostileVisual: .coreShell)
        }
    }

    private func advanceHiveCoreRotation(at index: Int, dt: Double, active: BossAttack?) {
        if let active, active.boss == .core, !active.complete,
           let signature = active.signature, signature.supplementalMove == nil { return }
        units[index].hiveCoreRotation += dt
    }

    private func fireCoreFan(from core: Unit) {
        let heading = (position - core.position).direction
        for bolt in -2...2 {
            let direction = BattlePoint(angle: heading + Double(bolt) * 0.14)
            addShot(side: .hostile, from: core.position, direction: direction, speed: 230, damage: core.damage * 0.7,
                life: 4, radius: 6, hostileVisual: usesHiveCoreCycle ? .coreFan : .coreShell)
        }
    }

    private func nextHiveCoreAction(for core: Unit, dt: Double, frozen: Bool = false) -> HiveCoreAction? {
        let phase = attackPhase(.core, fraction: core.healthFraction)
        var cycle = hiveCoreCycle.flatMap { $0.actorID == core.id ? $0 : nil }
            ?? HiveCoreCycle(actorID: core.id, phase: phase, signatureDelay: 0)
        let active = attack.flatMap { pending -> HiveCoreActivity? in
            guard pending.boss == .core, !pending.complete else { return nil }
            return pending.signature == nil || pending.signature?.supplementalMove != nil ? .routine : .signature
        }
        let selection = cycle.advance(dt, phase: phase, active: active, distance: (position - core.position).length,
                                      startAllowed: time >= nextBossAttack, signatureAllowed: !core.coreShieldDeploying, frozen: frozen)
        hiveCoreCycle = cycle
        return selection
    }

    private func nextHiveCoreAttack(actor: Unit, dt: Double) -> BossAttack? {
        let phase = attackPhase(.core, fraction: actor.healthFraction)
        let forward = (position - actor.position).normalized(or: BattlePoint(x: 1, y: 0))
        let marks: [SignatureMark]
        let program: BossSignature
        let windup: Double
        switch nextHiveCoreAction(for: actor, dt: dt) {
        case .signature:
            return makeAttack(.core, from: actor.position, toward: position, fraction: actor.healthFraction)
        case .brood:
            marks = [SignatureMark(shape: .circle(center: actor.position, radius: HiveCoreCombat.broodRadius),
                                   hits: false, cue: .support)]
            program = BossSignature(beats: [marks], impactDuration: 0, damageScale: 0, supplementalMove: .coreBrood)
            windup = 1.0 / 60
        case .sweep:
            let heading = forward.direction + HiveCoreCombat.sweepTurn
            marks = coreSweep(from: actor.position, heading: heading, width: HiveCoreCombat.sweepWidth)
            program = BossSignature(beats: [marks], impactDuration: HiveCoreCombat.sweepDuration, damageScale: 0,
                                    rotatesCoreBeams: true, supplementalMove: .coreSweep,
                                    rotationDirection: random.next() < 0.5 ? -1 : 1)
            windup = HiveCoreCombat.sweepWarning
        case .fan:
            fireCoreFan(from: actor)
            return nil
        case nil:
            return nil
        }
        return BossAttack(boss: .core, phase: phase, warningDuration: windup, activeDuration: program.impactDuration,
                          recoveryDuration: HiveCoreCombat.ventDuration, source: actor.position, direction: forward,
                          reach: 0, target: position, warnings: signatureWarnings(marks, boss: .core), signature: program,
                          hiveCoreSweepClock: program.supplementalMove == .coreSweep ? HiveCoreSweepClock() : nil,
                          recoveryDamage: HiveCoreCombat.ventDamage, recoveryTitle: "Реактор открыт")
    }

    var terrainWalkingScale: Double {
        if chassisBuild?.spiderIgnoresSlow == true { return 1 }
        let cold = time < coldUntil ? 0.6 : 1
        let web = chassisBuild?.hovers != true && (bossResidues.slows(position, at: time)
            || seams.contains { $0.warning.kind == .web && $0.warning.shape.contains(position) })
        return cold * (web ? 0.5 : 1)
    }

    func advanceBlinker(at index: Int, distance: Double, dt: Double) -> Bool {
        if units[index].phaseUntil > 0 {
            if time < units[index].phaseUntil { return true }
            let angle = random.between(0, .pi * 2)
            let destination = position + BattlePoint(angle: angle) * random.between(85, 135)
            let radius = units[index].radius
            units[index].position = resolveWorldPosition(destination, radius: radius * 0.85, arenaRadius: radius)
            units[index].phaseUntil = 0
            units[index].shotCooldown = random.between(3, 4.5)
            return true
        }
        units[index].shotCooldown -= dt
        guard units[index].shotCooldown <= 0, distance > 120 else { return false }
        units[index].phaseUntil = time + 0.30
        return true
    }

    func steerCharger(at index: Int, toward direction: BattlePoint, distance: Double, dt: Double) -> BattlePoint {
        if var charge = units[index].charge {
            switch charge.pose(at: time) {
            case .windup:
                let delta = direction.direction - charge.heading
                charge.heading += max(-2 * dt, min(2 * dt, atan2(sin(delta), cos(delta))))
                units[index].heading = charge.heading
                units[index].charge = charge
                return .zero
            case .dash:
                units[index].heading = charge.heading
                return BattlePoint(angle: charge.heading)
            case .recovery:
                return .zero
            case nil:
                units[index].shotCooldown = random.between(2.2, 3.4)
                units[index].charge = nil
            }
        }
        units[index].heading = direction.direction
        units[index].shotCooldown -= dt
        if units[index].shotCooldown <= 0, distance < 290 {
            units[index].charge = ChargerAttack(started: time, heading: direction.direction)
            return .zero
        }
        return direction
    }

    func battleTelegraphs() -> [TelegraphState] {
        var marks = seams.map {
            let kind = $0.warning.kind
            let remaining = kind == .gravityWell || kind == .shutter || kind == .hotTrack ? $0.remaining : nil
            return TelegraphState(id: $0.warning.id, shape: $0.warning.shape.rendered,
                                  progress: 1, isActive: true, kind: kind, activeTimeRemaining: remaining)
        }
        marks.append(contentsOf: acidGlobs.map { glob in
            TelegraphState(id: glob.id, shape: .circle(center: glob.center.vector, radius: 34),
                           progress: min(1, (time - glob.started) / glob.warningDuration), isActive: false, kind: .acid)
        })
        marks.append(contentsOf: bossResidues.telegraphs(at: time))
        marks.append(contentsOf: eliteBursts.map { $0.telegraph(at: time) })
        marks.append(contentsOf: regularEnemyTelegraphs)
        marks.append(contentsOf: enemyVariantTelegraphs)
        if let arrival = bossLifecycle?.transition(at: time), arrival.kind == .arrival,
           let boss = units.first(where: { $0.id == arrival.actorID }), arrival.progress < 0.95 {
            marks.append(TelegraphState(id: boss.id, shape: .circle(center: boss.position.vector, radius: boss.radius * 1.6),
                                        progress: arrival.progress / 0.95, isActive: false, kind: .bossArrival))
        }
        if let raid = orbitRaid, raid.phase == .windup || raid.phase == .strike,
           units.contains(where: { $0.id == raid.leader && $0.health > 0 }) {
            let magnetized = magnetizedRaidUnits
            for lane in raid.lanes where lane.actors.contains(where: { flightPilot($0, magnetized: magnetized) != nil }) {
                let active = raid.phase == .strike
                marks.append(TelegraphState(id: lane.id, shape: lane.shape.rendered,
                                            progress: active ? 1 : min(1, raid.clock / raid.limit),
                                            isActive: active, kind: .airRaid))
            }
        }
        if time >= supplyFreezeUntil {
            let magnetized = magnetizedRaidUnits
            for unit in units where unit.health > 0 {
                guard let charge = unit.charge, charge.pose(at: time) == .windup,
                      unit.freezeUntil <= time, unit.stun <= 0, unit.waveRushUntil <= time,
                      !magnetized.contains(unit.id) else { continue }
                let direction = BattlePoint(angle: charge.heading)
                let duration = ChargerAttack.dashEnd - ChargerAttack.windupDuration
                let speed = unit.movementSpeed(at: time, baseSpeed: ChargerAttack.dashSpeed)
                let range = speed * duration * prototypeEnemyMovementMultiplier
                let reach = chargeReach(from: unit.position, along: direction, radius: unit.radius * 0.85,
                                        range: range, arenaRadius: unit.radius)
                let end = unit.position + direction * reach
                let shape = TelegraphShape.lane(start: unit.position.vector, end: end.vector, width: 2 * unit.contactRadius)
                marks.append(TelegraphState(id: unit.id, shape: shape,
                                            progress: (time - charge.started) / ChargerAttack.windupDuration,
                                            isActive: false, kind: .attack))
            }
        }
        guard let attack, !attack.recovering, !attack.hasExpiredSweepWarning,
              !attack.isOrbitDockkeeperShutters(on: map), !(attack.isOrbitWardenPulse && attack.fired) else { return marks }
        if let pattern = attack.workshopPattern {
            if let frame = pattern.frame(at: attack.time) {
                for mark in frame.marks {
                    marks.append(TelegraphState(id: attack.workshopWarningIDs[mark.pass], shape: mark.shape.rendered,
                                                progress: mark.progress, isActive: mark.isActive, kind: mark.kind))
                }
            }
            return marks
        }
        let cryo = attack.cryoBaseline?.presentation
        let active = cryo?.isDamageActive ?? attack.fired
        let showsArachnaLeap = attack.usesArachnaLeapPresentation(on: map)
        if active, let followUp = attack.signature?.campaignFollowUp {
            let ordinaryReaperDash = followUp == .dash && attack.isCampaignReaperRoutine(on: map)
            let neonScytheFlight = map == .neon && followUp == .scythes && attack.time > attack.warningDuration + 1e-8
            if followUp == .lunge || followUp == .webGlobs || ordinaryReaperDash || neonScytheFlight { return marks }
        }
        let lingering = Set(seams.map { $0.warning.id })
        for (index, warning) in attack.warnings.enumerated() where !lingering.contains(warning.id) {
            if let program = attack.signature,
               let source = program.beats[program.beat][index].sourceUnit,
               !units.contains(where: { $0.id == source && $0.health > 0 }) { continue }
            if active && attack.signature?.rustMove == .hiveSpiral { continue }
            var shape = warning.shape.rendered
            var progress = cryo?.progress ?? attack.warningProgress
            var isActive = active
            if showsArachnaLeap, case .circle(let center, let impactRadius) = shape {
                shape = .circle(center: center, radius: impactRadius - Self.playerRadius * 0.5)
                progress = min(1, attack.time / (attack.warningDuration + attack.activeDuration))
                isActive = false
            }
            if attack.hammer?.move == .fissures {
                let impact = attack.warningDuration + HammerAttack.fissureInterval * Double(index)
                if attack.time >= impact + HammerAttack.fissureImpact { continue }
                isActive = attack.time + 1e-8 >= impact
                progress = min(1, attack.time / impact)
            }
            marks.append(TelegraphState(id: warning.id, shape: shape,
                                        progress: progress, isActive: isActive, kind: warning.kind))
        }
        return marks
    }

    func advanceWorld(from previousTime: Double) {
        if map == .spillway {
            advanceSpillwayCurrents(time - previousTime)
            return
        }
        for hazard in worldHazards {
            if hazard.kind == .geyser {
                if hazard.state(at: time).phase == .active { advanceGeyser(hazard) }
                if phase != .playing { return }
                continue
            }
            if let opening = hazard.innerRadius {
                let state = hazard.state(at: time)
                if state.phase == .active { advanceAirlock(hazard, opening: opening, progress: state.progress, dt: time - previousTime) }
                if phase != .playing { return }
                continue
            }
            if let lane = hazard.lane {
                if hazard.state(at: time).phase == .active { advanceFence(lane) }
                if phase != .playing { return }
                continue
            }
            guard hazard.struck(from: previousTime, to: time) else { continue }
            let center = hazard.position.point
            for index in units.indices where units[index].health > 0 && units[index].kind != .egg && units[index].serpentJoint == nil
                && (units[index].boss == nil || units[index].phaseUntil <= time) {
                guard (units[index].position - center).length <= hazard.radius + units[index].radius else { continue }
                if hazard.kind == .cryovent {
                    if units[index].boss != nil {
                        units[index].health -= units[index].maxHealth * 0.0125
                    } else {
                        let damage = units[index].maxHealth * 0.2625
                        if !damageShieldVariantFromHazard(at: index, amount: damage) { units[index].health -= damage }
                        units[index].freezeUntil = max(units[index].freezeUntil, time + 2.4)
                    }
                    continue
                }
                if units[index].kind?.isAirborne == true { continue }
                if units[index].boss != nil {
                    units[index].health -= units[index].maxHealth * 0.05
                    if units[index].boss == .hammer, var charge = attack, charge.hammer?.move == .charge,
                       charge.fired, !charge.recovering, units[index].health > 0,
                       charge.phase == healthPhase(units[index].healthFraction) {
                        charge.hammer?.followUp = false
                        charge.hammer?.completedCharge = true
                        charge.time = charge.warningDuration + charge.activeDuration
                        charge.recoveryDuration = 2.05
                        charge.recoveryTitle = "Пресс сорвал таран"
                        attack = charge
                    }
                } else if !damageShieldVariantFromHazard(at: index, amount: units[index].maxHealth * 1.05) {
                    units[index].health = 0
                }
            }
            if (position - center).length < hazard.radius + Self.playerRadius * 0.3 {
                if hazard.kind == .cryovent {
                    _ = hurt(8 + time / 60 * 0.5)
                    coldUntil = max(coldUntil, time + 2)
                } else {
                    _ = hurt(14 + time / 60 * 0.8)
                }
                if phase != .playing { return }
            }
        }
        if let amount = campaignRoute?.visit(at: position, visualTime: visualTime), amount > 0 {
            scrap += scaledLootScrap(amount)
        }
    }

    func advanceSpillwayCurrents(_ dt: Double) {
        var movedPlayer = dashRemaining > 0 || chassisBuild?.hovers == true || chassisCombat.lift > 0
        var moved = Set<Int>()
        for hazard in worldHazards {
            let state = hazard.state(at: time)
            guard state.phase == .active, let current = state.current else { continue }
            let drift = current.displacement(at: state.progress, activeDuration: hazard.period - hazard.impactAt, dt: dt)
            let center = hazard.position.point
            guard drift.length > 0 else { continue }
            if !movedPlayer, current.contains(position - center) {
                let speed = max(0, min(1, chassisCurrentScale))
                position = resolvePlayerPosition(position + drift * speed)
                movedPlayer = true
            }
            for index in units.indices where units[index].health > 0 && units[index].boss == nil
                && !units[index].isFieldCache && units[index].kind?.isAirborne != true {
                switch units[index].kind {
                case .nest, .coreNode, .egg, .blinker, .medic: continue
                default: break
                }
                guard current.contains(units[index].position - center), moved.insert(units[index].id).inserted else { continue }
                let radius = units[index].radius
                units[index].position = resolveWorldPosition(units[index].position + drift,
                                                            radius: radius * 0.85, arenaRadius: radius)
            }
        }
    }

    func advanceFence(_ lane: BattleHazardLane) {
        for index in units.indices where units[index].health > 0 && units[index].phaseUntil <= time
            && units[index].kind != .egg && units[index].fenceHitAt <= time && units[index].serpentJoint == nil {
            guard lane.contains(units[index].position, padding: units[index].radius * 0.8) else { continue }
            if units[index].boss != nil {
                units[index].health -= units[index].maxHealth * 0.05
                units[index].fenceHitAt = time + 0.30
            } else if damageShieldVariantFromHazard(at: index, amount: units[index].maxHealth * 1.05) {
                units[index].fenceHitAt = time + 0.30
            } else {
                units[index].health = 0
            }
        }
        if lane.contains(position, padding: Self.playerRadius * 0.5) { _ = hurt(10 + time / 60 * 0.6) }
    }

    func advanceGeyser(_ hazard: BattleHazard) {
        let center = hazard.position.point
        for index in units.indices where units[index].health > 0 && units[index].fenceHitAt <= time
            && !units[index].isFieldCache && units[index].kind != .egg && units[index].kind != .coreNode && units[index].serpentJoint == nil {
            guard (center - units[index].position).length <= hazard.radius + units[index].radius else { continue }
            let factor = units[index].boss != nil ? 0.05 : units[index].fieldElite != nil ? 0.2 : 1.05
            let damage = units[index].maxHealth * 0.6 * factor
            if !damageShieldVariantFromHazard(at: index, amount: damage) { units[index].health -= damage }
            units[index].fenceHitAt = time + 0.3
        }
        if (center - position).length < hazard.radius + Self.playerRadius * 0.3 { _ = hurt(9 + time / 60 * 0.6) }
    }

    func advanceAirlock(_ hazard: BattleHazard, opening: Double, progress: Double, dt: Double) {
        let center = hazard.position.point
        let duration = hazard.period - hazard.impactAt
        let elapsed = progress * duration
        let aperture = min(1, elapsed / 0.25) * min(1, (duration - elapsed) / 0.20)
        for index in units.indices where units[index].health > 0 && units[index].boss == nil
            && units[index].kind != .egg && units[index].phaseUntil <= time {
            let gap = center - units[index].position
            let distance = gap.length
            if distance < opening {
                if units[index].variant?.kind == .shield {
                    if units[index].fenceHitAt <= time {
                        _ = damageShieldVariantFromHazard(at: index, amount: units[index].maxHealth * 1.05)
                        units[index].fenceHitAt = time + 0.30
                    }
                } else {
                    units[index].health = 0
                }
            } else if distance < hazard.radius {
                let force = (40 + 300 * (1 - distance / hazard.radius)) * aperture * dt
                units[index].position = units[index].position + gap.normalized() * min(distance, force)
            }
        }
        let gap = center - position
        let distance = gap.length
        if distance < hazard.radius, dashRemaining <= 0 {
            let force = (25 + 150 * (1 - distance / hazard.radius)) * aperture * dt
            position = resolvePlayerGround(position + gap.normalized() * min(distance, force))
        }
        if distance < opening { _ = hurt(12 + time / 60 * 0.7) }
    }

    private func flightPilot(_ id: Int, magnetized: Set<Int>) -> Int? {
        guard !magnetized.contains(id) else { return nil }
        return units.firstIndex { $0.id == id && $0.health > 0 && $0.freezeUntil <= time && $0.stun <= 0 }
    }

    func advanceOrbitRaid(_ dt: Double) {
        guard var raid = orbitRaid else { return }
        let magnetized = magnetizedRaidUnits
        let leader = units.firstIndex { $0.id == raid.leader && $0.health > 0 }
        if leader == nil, raid.phase != .scatter {
            guard raid.pilots.contains(where: { pilot in units.contains { $0.id == pilot.id && $0.health > 0 } }) else {
                orbitRaid = nil
                return
            }
            raid.lanes.removeAll()
            raid.begin(.scatter, duration: 0.80)
        }
        if raid.phase == .windup && flightPilot(raid.leader, magnetized: magnetized) == nil {
            orbitRaid = raid
            return
        }
        raid.clock += dt
        moveOrbitRaid(raid, dt: dt, magnetized: magnetized)
        if raid.phase == .strike && !raid.struck {
            for lane in raid.lanes where lane.shape.contains(position) {
                if let pilot = lane.actors.lazy.compactMap({ self.flightPilot($0, magnetized: magnetized) }).first {
                    raid.struck = true
                    _ = hurt(units[pilot].damage, attacker: pilot)
                    break
                }
            }
        }
        if raid.clock + 1e-8 >= raid.limit {
            switch raid.phase {
            case .approach:
                if let leader = flightPilot(raid.leader, magnetized: magnetized) {
                    let origin = units[leader].position
                    let range = (position - origin).length
                    if range > 18 { raid.heading = (position - origin).normalized(or: raid.heading) }
                    let reach = min(680, max(430, range + 290))
                    let pilots = [OrbitRaid.Pilot(id: raid.leader, side: 0, tail: 0)] + raid.pilots
                    raid.lanes = [0.0, -1.0, 1.0].compactMap { side in
                        let actors = pilots.filter { $0.side == side && flightPilot($0.id, magnetized: magnetized) != nil }.map(\.id)
                        guard !actors.isEmpty else { return nil }
                        let start = origin + raid.heading.perpendicular * (side * 82)
                        let end = start + raid.heading * reach
                        let shape = AttackShape.lane(start: start, end: end, width: side == 0 ? 44 : 26)
                        return OrbitRaid.Lane(id: issueID(), actors: actors, shape: shape)
                    }
                    raid.struck = false
                    raid.begin(.windup, duration: 1.65)
                }
            case .windup:
                raid.lanes.removeAll { lane in !lane.actors.contains(where: { flightPilot($0, magnetized: magnetized) != nil }) }
                raid.passes += 1
                raid.begin(.strike, duration: 0.36)
            case .strike:
                raid.lanes.removeAll()
                if raid.passes < raid.maxPasses {
                    raid.heading = raid.heading * -1
                    raid.begin(.approach, duration: raid.regroupDuration)
                } else {
                    raid.begin(.retreat, duration: 4)
                }
            case .scatter:
                orbitRaid = nil
                return
            case .retreat:
                let survivors = Set(raid.pilots.map(\.id)).union([raid.leader])
                operationDirector?.reportRaid(leader: raid.leader, escaped: true)
                units.removeAll { survivors.contains($0.id) && $0.health > 0 }
                orbitRaid = nil
                return
            }
        }
        orbitRaid = raid
    }

    private func moveOrbitRaid(_ raid: OrbitRaid, dt: Double, magnetized: Set<Int>) {
        let pilots = [OrbitRaid.Pilot(id: raid.leader, side: 0, tail: 0)] + raid.pilots
        for pilot in pilots {
            guard let index = flightPilot(pilot.id, magnetized: magnetized) else { continue }
            let old = units[index].position
            let axis = raid.heading
            let across = axis.perpendicular
            let offset = across * (pilot.side * 82)
            var velocity: BattlePoint
            switch raid.phase {
            case .approach, .windup:
                let goal: BattlePoint
                if raid.phase == .windup, let lane = raid.lanes.first,
                   case .lane(let origin, _, _) = lane.shape {
                    goal = origin + offset - axis * pilot.tail
                } else {
                    goal = position + offset - axis * (120 + pilot.tail)
                }
                let delta = goal - old
                velocity = delta * min(6, (pilot.side == 0 ? 224 : 260) / max(1, delta.length))
            case .strike:
                velocity = axis * 550
            case .retreat:
                velocity = axis * 370
            case .scatter:
                velocity = across * (pilot.side * 135) - axis * pilot.tail
                units[index].shotCooldown = 0.55 + pilot.tail * 0.02
            }
            units[index].position = (old + velocity * (dt * prototypeEnemyMovementMultiplier)).contained(in: Self.halfArena - units[index].radius)
            units[index].heading = axis.direction
        }
    }

    func healthPhase(_ fraction: Double) -> Int { fraction > 0.66 ? 1 : fraction > 0.33 ? 2 : 3 }

    func attackPhase(_ boss: BossID, fraction: Double) -> Int {
        if boss == .core { return fraction > 0.60 ? 1 : fraction > 0.25 ? 2 : 3 }
        if boss.isWorkshopDuel { return fraction > 0.55 ? 1 : 2 }
        return healthPhase(fraction)
    }

    func nextRustBossAttack(_ boss: BossID, from origin: BattlePoint, fraction: Double,
                            active: RustBossMove?, dt: Double) -> BossAttack? {
        let phase = attackPhase(boss, fraction: fraction)
        var cycle = rustBossCycle ?? RustBossCycle(boss: boss, phase: phase)
        if cycle.boss != boss { cycle = RustBossCycle(boss: boss, phase: phase) }
        let next = cycle.advance(dt, phase: phase, active: active, distance: (position - origin).length,
                                 enraged: bossEnraged, startAllowed: time >= nextBossAttack)
        rustBossCycle = cycle
        guard let (move, baseIndex) = next else { return nil }
        return makeRustBossAttack(boss, move: move, from: origin, phase: phase, turn: baseIndex)
    }

    private func makeRustBossAttack(_ boss: BossID, move: RustBossMove, from origin: BattlePoint,
                                    phase: Int, turn: Int) -> BossAttack {
        let direction = (position - origin).normalized(or: BattlePoint(x: 1, y: 0))
        let travel = move == .hiveCharge
            ? chargeReach(from: origin, along: direction, radius: boss.data.radius,
                          range: RustBossCombat.hiveChargeSpeed * RustBossCombat.hiveChargeDuration,
                          ignoringStructures: map == .orbit || map == .hive) : 0
        let heading = move == .hiveVolley ? random.between(0, 2 * .pi) : 0
        let authored = usesCampaignHiveRoutine
            ? campaignHiveRoutine.plan(move, from: origin, phase: phase, radius: map.bossDefinition(boss).radius,
                                      volleyHeading: heading)
            : nil
        let plan = authored ?? RustBossCombat.plan(move, from: origin, toward: position, phase: phase, baseIndex: turn,
                                                   chargeTravel: travel, volleyHeading: heading, bayRadius: hiveBayRadius)
        return BossAttack(boss: boss, phase: phase, warningDuration: plan.warning, activeDuration: plan.program.impactDuration,
                          recoveryDuration: plan.recovery, source: origin, direction: direction, reach: travel, target: position,
                          warnings: signatureWarnings(plan.program.beats[0], boss: boss), signature: plan.program,
                          recoveryDamage: plan.openingDamage,
                          recoveryTitle: usesCampaignHiveRoutine && move == .hiveBays ? "Люки открыты" : nil)
    }

    private func advanceRustHiveRotation(_ dt: Double, attack: BossAttack?) {
        let move = attack?.signature?.rustMove
        if let plan = attack?.signature, move == .hiveBays {
            // The six bays are symmetric. Lock to the equivalent heading nearest the current rotor.
            let sector = Double.pi / 3
            rustHiveRotation = plan.rustHeading + ((rustHiveRotation - plan.rustHeading) / sector).rounded() * sector
        } else if move != .hiveGrid {
            let firing = attack.map { $0.fired && !$0.recovering } ?? false
            rustHiveRotation += CampaignHiveRoutine.rotationSpeed(move: move, isFiring: firing) * dt
        }
    }

    private func nextCampaignBossAttack(_ id: BossID, actor: Unit, active: BossAttack?, dt: Double,
                                        velocity: BattlePoint) -> BossAttack? {
        guard actor.freezeUntil <= time else { return nil }
        let phase = attackPhase(id, fraction: actor.healthFraction)
        var cycle = campaignBossCycle.flatMap { $0.actorID == actor.id ? $0 : nil }
            ?? CampaignBossCycle(actorID: actor.id, boss: id, phase: phase, map: map, initialSignatureDelay: 0)
        let activity: CampaignBossActivity? = active.map { attack in
            if let move = attack.signature?.rustMove, id == .hive { return .hive(move) }
            return attack.signature?.campaignFollowUp == nil ? .signature : .followUp
        }
        let selection = cycle.advance(dt, phase: phase, active: activity, distance: (position - actor.position).length,
                                      enraged: bossEnraged, startAllowed: time >= nextBossAttack)
        campaignBossCycle = cycle
        let isCampaignHive = usesCampaignHiveRoutine && id == .hive
        if isCampaignHive, let active, let move = active.signature?.rustMove {
            campaignHiveRoutine.turn(dt, move: move, isFiring: active.fired && !active.recovering)
        }
        switch selection {
        case .signature:
            return makeAttack(id, from: actor.position, toward: position, fraction: actor.healthFraction)
        case .hive(let move, let turn):
            if isCampaignHive {
                campaignHiveRoutine.turn(dt)
                campaignHiveRoutine.begin(move, toward: position - actor.position)
            }
            return makeRustBossAttack(id, move: move, from: actor.position, phase: phase, turn: turn)
        case .followUp(let move, let turn):
            let isOrbitWardenPulse = map == .orbit && id == .warden && move == .pulseVolley
            let waitsForScytheReturn = map == .neon && move == .scythes
            var plan = CampaignBossFollowUps.plan(move, from: actor.position, toward: position, velocity: velocity,
                                             phase: phase, turn: turn, elapsed: time, random: { self.random.next() },
                                             enraged: bossEnraged, orbitWardenRadius: isOrbitWardenPulse ? actor.radius : nil,
                                             waitsForScytheReturn: waitsForScytheReturn)
            let forward = (position - actor.position).normalized(or: BattlePoint(x: 1, y: 0))
            if map == .hive, id == .reaper, move == .dash {
                // Keep the source speed and stage timing without letting the dash slide off its lanes at the wall.
                let reach = chargeReach(from: actor.position, along: forward, radius: actor.radius,
                                        range: plan.program.slide, ignoringStructures: true)
                plan.program.slide = reach
                if reach > 1e-8 {
                    plan.program.beats[0] = SupplementalBossCombat.reaperLanes(from: actor.position, direction: forward,
                                                                             distance: reach, phase: phase)
                } else {
                    let offsets = phase == 3 ? [0] + CampaignBossFollowUps.reaperDashGhostOffsets : [0]
                    plan.program.beats[0] = offsets.map { offset in
                        let center = actor.position + forward.perpendicular * offset
                        return SignatureMark(shape: .circle(center: center, radius: actor.radius + Self.playerRadius), hits: false)
                    }
                }
            }
            return BossAttack(boss: id, phase: phase, warningDuration: plan.warning, activeDuration: plan.program.impactDuration,
                              recoveryDuration: plan.recovery, source: actor.position, direction: forward,
                              reach: plan.program.slide, target: position, warnings: signatureWarnings(plan.program.beats[0], boss: id),
                              signature: plan.program, recoveryDamage: plan.openingDamage,
                              recoveryTitle: waitsForScytheReturn ? "Косы вернулись" : move.openingTitle,
                              orbitWardenChassisHeading: isOrbitWardenPulse ? actor.heading : nil)
        case nil:
            if isCampaignHive, active == nil { campaignHiveRoutine.turn(dt) }
            return nil
        }
    }

    private func nextCryoBossAttack(_ id: BossID, actor: Unit, active: BossAttack?, dt: Double,
                                    velocity: BattlePoint) -> BossAttack? {
        guard actor.freezeUntil <= time else { return nil }
        let phase = attackPhase(id, fraction: actor.healthFraction)
        var cycle = cryoBossCycle.flatMap { $0.boss == id ? $0 : nil }
            ?? CryoBaselineCycle(boss: id, phase: phase, firstSignatureDelay: 0)
        let activity: CryoBaselineActivity? = active.map { attack in
            if attack.cryoStandardMove == nil && attack.cryoBaseline == nil { return .signature }
            if attack.recovering { return .baselineRecovery }
            if attack.hammer?.move == .charge, attack.fired { return .baselinePaused }
            return .baseline
        }
        let selection = cycle.advance(dt, phase: phase, active: activity, distance: (position - actor.position).length,
                                      enraged: bossEnraged, startAllowed: time >= nextBossAttack)
        cryoBossCycle = cycle
        switch selection {
        case .signature:
            return makeAttack(id, from: actor.position, toward: position, fraction: actor.healthFraction)
        case .move(let move, let turn):
            return makeCryoBaseline(id, move: move, turn: turn, actor: actor, phase: phase, velocity: velocity)
        case nil:
            return nil
        }
    }

    private func makeCryoBaseline(_ id: BossID, move: CryoBaselineMove, turn: Int, actor: Unit, phase: Int,
                                  velocity: BattlePoint) -> BossAttack {
        let origin = actor.position
        let direction = (position - origin).normalized(or: BattlePoint(x: 1, y: 0))
        let hammer: HammerMove? = switch move {
        case .hammerCharge: .charge
        case .hammerBays: .bays
        case .hammerFissures: .fissures
        default: nil
        }
        if let hammer {
            var result = makeHammerAttack(hammer, phase: phase, from: origin, toward: position, secondCharge: false)
            result.cryoStandardMove = move
            return result
        }
        if move == .wardenVolley {
            let plan = CryoBaselineCombat.wardenPlan(from: origin, toward: position, phase: phase, turn: turn,
                                                    bossRadius: actor.radius)
            return BossAttack(boss: .warden, phase: phase, warningDuration: plan.warning, activeDuration: plan.program.impactDuration,
                              recoveryDuration: plan.recovery, source: origin, direction: direction, reach: 0, target: position,
                              warnings: signatureWarnings(plan.program.beats[0], boss: .warden), signature: plan.program,
                              cryoStandardMove: move, recoveryDamage: plan.openingDamage)
        }
        let state = CryoBaselineAttack(move: move, phase: phase, turn: turn, source: origin, target: position,
                                       targetVelocity: velocity, enraged: bossEnraged, bossRadius: actor.radius,
                                       random: { self.random.next() })
        return BossAttack(boss: id, phase: phase, warningDuration: 0, activeDuration: 0, recoveryDuration: 0,
                          source: origin, direction: direction, reach: 0, target: position,
                          warnings: signatureWarnings(state.presentation.marks, boss: id), cryoBaseline: state,
                          recoveryDamage: state.recoveryDamage)
    }

    func makeAttack(_ boss: BossID, from start: BattlePoint, toward target: BattlePoint, fraction: Double) -> BossAttack? {
        let spec = map.bossDefinition(boss)
        let phase = attackPhase(boss, fraction: fraction)
        let forward = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        let distance = (target - start).length
        if boss.isWorkshopDuel {
            let leaderID = units.first { $0.boss == boss && $0.health > 0 }?.id
            let partner = boss == .twins && leaderID != nil ? units.first { $0.workshopPartnerOf == leaderID }?.position : nil
            guard min(distance, partner.map { ($0 - target).length } ?? distance) <= spec.preferredRange + 50 else { return nil }
            let pattern = WorkshopBossPattern(boss: boss, center: start, partner: partner, target: target,
                                              aim: forward.direction, phase: phase)
            guard let cue = pattern.frame(at: 0) else { return nil }
            return BossAttack(boss: boss, phase: phase, warningDuration: pattern.warningDuration,
                              activeDuration: pattern.activeDuration, recoveryDuration: pattern.recoveryDuration,
                              source: start, direction: forward, reach: 0, target: target,
                              warnings: [], recoveryTitle: boss == .twins ? "Приводы открыты" : "Реактор открыт",
                              workshopPattern: pattern, workshopWarningIDs: (0..<cue.passCount).map { _ in issueID() })
        }
        if supplementalExpeditionDirector != nil, boss != .hammer {
            guard let plan = SupplementalBossCombat.plan(boss, from: start, toward: target, phase: phase,
                                                         turn: expeditionBossTurn + 1, enraged: bossEnraged,
                                                         clockwise: boss == .core && phase == 2 && random.next() < 0.5) else { return nil }
            expeditionBossTurn += 1
            return BossAttack(boss: boss, phase: phase, warningDuration: plan.warning, activeDuration: plan.program.impactDuration,
                              recoveryDuration: plan.recovery, source: start, direction: forward, reach: plan.program.slide,
                              target: target, warnings: signatureWarnings(plan.program.beats[0], boss: boss),
                              signature: plan.program, recoveryDamage: plan.openingDamage)
        }
        let signature = switch map {
        case .cryo:
            CryoCombat.plan(boss, from: start, toward: target, phase: phase, chargeReach: { range in
                chargeReach(from: start, along: forward, radius: spec.radius, range: range)
            }, blocked: { point, radius in
                (resolveWorldPosition(point, radius: radius, arenaRadius: radius) - point).length > 1e-8
            })
        case .neon:
            NeonCombat.plan(boss, from: start, toward: target, phase: phase, wardenSupportBudget: neonWardenSupportBudget(for: boss),
                            beamReach: { direction, radius, range in
                chargeReach(from: start, along: direction, radius: radius, range: range)
            }, freePosition: { point, radius in
                resolveWorldPosition(point, radius: radius, arenaRadius: radius)
            })
        case .orbit:
            OrbitCombat.plan(boss, from: start, toward: target, phase: phase, hiveSupportBudget: orbitHiveSupportBudget,
                             pathReach: { origin, direction, radius, range in
                chargeReach(from: origin, along: direction, radius: radius, range: range)
            }, freePosition: { point, radius in
                resolveWorldPosition(point, radius: radius, arenaRadius: radius)
            })
        case .hive:
            HiveCombat.plan(boss, from: start, toward: target, phase: phase, crystal: richestCrystal(around: target),
                            coreNodes: boss == .core ? coreShieldLinks.map { ($0.id, $0.nodePosition.point) } : [])
        default:
            nil as BossSignature?
        }
        if let signature {
            return BossAttack(boss: boss, phase: phase, warningDuration: spec.telegraphDuration,
                              activeDuration: signature.impactDuration, recoveryDuration: spec.recoveryDuration,
                              source: start, direction: forward, reach: signature.slide, target: target,
                              warnings: signatureWarnings(signature.beats[0], boss: boss), signature: signature,
                              recoveryTitle: map == .orbit && usesCampaignHiveRoutine && boss == .hive ? "Ангары открыты" : nil)
        }
        switch boss {
        case .hammer:
            let move = nextHammerMove
            nextHammerMove = move.next
            return makeHammerAttack(move, phase: phase, from: start, toward: target, secondCharge: false)
        case .serpent:
            let extent = Self.halfArena - spec.radius
            let preferred = min(phase == 3 ? 146 : 128, max(65, distance * 0.5))
            // The ring must begin on the current boss position and fit without cutting across a wall.
            guard let reach = [preferred, preferred * 0.83, preferred * 0.68].first(where: { radius in
                let center = start + forward * radius
                return max(abs(center.x), abs(center.y)) + radius <= extent + 1e-8
            }) else { return nil }
            let center = start + forward * reach
            let thickness = phase == 3 ? 32.0 : 27.0
            let mark = warning(.ring(center: center, inner: max(0, reach - thickness), outer: reach + thickness))
            return BossAttack(boss: boss, phase: phase, warningDuration: spec.telegraphDuration, activeDuration: 1.58,
                              recoveryDuration: spec.recoveryDuration, source: start, direction: forward * -1,
                              reach: reach, target: center, warnings: [mark])
        case .dockkeeper, .warden, .hive, .sluice, .arachna, .reaper, .core, .twins, .breaker: return nil
        }
    }

    func signatureWarnings(_ marks: [SignatureMark], boss: BossID) -> [Warning] {
        marks.map { mark in
            let kind: BattleTelegraphKind
            if let cue = mark.cue { kind = cue }
            else if mark.egg != nil { kind = .brood }
            else if mark.reinforcement != nil { kind = .support }
            else if let field = mark.field { kind = field.kind }
            else if boss == .core, case .lane = mark.shape { kind = .coreRay }
            else { kind = .attack }
            return warning(mark.shape, kind: kind)
        }
    }

    private func liveNeonWardenSupport(for owner: Int) -> Int {
        units.lazy.filter { $0.neonWardenOwner == owner && $0.health > 0 }.count
    }

    private func neonWardenSupportBudget(for boss: BossID) -> Int {
        guard boss == .warden, let owner = units.first(where: { $0.boss == boss && $0.health > 0 })?.id else {
            return NeonCombat.wardenSupportLimit
        }
        return NeonCombat.wardenSupportLimit - liveNeonWardenSupport(for: owner)
    }

    func richestCrystal(around spot: BattlePoint) -> BattlePoint? {
        loot.lazy.filter { $0.kind == .experience && !$0.pulled && ($0.position - spot).length <= 85 }
            .max(by: { $0.value < $1.value })?.position
    }

    func coreSweep(from center: BattlePoint, heading: Double, width: Double = 30) -> [SignatureMark] {
        [0.0, .pi].map { turn in
            let end = center + BattlePoint(angle: heading + turn) * HiveCoreCombat.sweepRange
            return SignatureMark(shape: .lane(start: center, end: end, width: width), hits: false)
        }
    }

    func chargeReach(from start: BattlePoint, along direction: BattlePoint, radius: Double, range: Double,
                     ignoringStructures: Bool = false, arenaRadius: Double? = nil) -> Double {
        let expedition = supplementalExpeditionDirector?.world
        let arena = arenaRadius == nil ? nil : supplementalArenaDirector
        let clearance = arenaRadius ?? radius
        let extent = (expedition?.snapshot.halfExtent ?? Self.halfArena) - clearance
        let halfWidth = arena == nil ? extent : SupplementalArenaDirector.halfWidth - clearance
        let halfHeight = arena == nil ? extent : SupplementalArenaDirector.halfHeight - clearance
        var reach = range
        for (origin, component, limit) in [(start.x, direction.x, halfWidth), (start.y, direction.y, halfHeight)]
        where abs(component) > 1e-8 {
            let edge = component > 0 ? limit : -limit
            reach = min(reach, (edge - origin) / component)
        }
        reach = max(0, reach)
        if ignoringStructures { return reach }
        var blockers = [BattleObstacleState]()
        for obstacle in worldObstacles {
            let correction = obstacle.pushOut(start, radius: radius) - start
            if correction.length <= 1e-8 { blockers.append(obstacle) }
            else if direction.dot(correction) < 0 { return 0 }
        }
        if blockers.isEmpty && expedition == nil && arena == nil { return reach }
        func blocked(at distance: Double) -> Bool {
            let point = start + direction * distance
            if let expedition { return expedition.resolveStructures(at: point.vector, radius: radius) != point.vector }
            if let arena { return (arena.resolvePosition(point, radius: radius, clearance: clearance) - point).length > 1e-8 }
            return blockers.contains { ($0.pushOut(point, radius: radius) - point).length > 1e-8 }
        }
        var checked = 0.0
        while checked < reach {
            let next = min(reach, checked + 4)
            if blocked(at: next) {
                var low = checked
                var high = next
                for _ in 0..<10 {
                    let middle = (low + high) / 2
                    if blocked(at: middle) { high = middle } else { low = middle }
                }
                return low
            }
            checked = next
        }
        return reach
    }

    func makeHammerAttack(_ move: HammerMove, phase: Int, from start: BattlePoint, toward target: BattlePoint,
                          secondCharge: Bool) -> BossAttack {
        let boss = BossID.hammer
        let spec = boss.data
        let forward = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        switch move {
        case .charge:
            let speed = phase == 3 ? 540 * 1.15 : 540.0
            let fullReach = speed * 0.62
            let reach = chargeReach(from: start, along: forward, radius: spec.radius, range: fullReach)
            let end = start + forward * reach
            let width = 2 * (spec.radius + Self.playerRadius - 3)
            let mark = warning(.lane(start: start, end: end, width: width))
            let braked = reach + 1e-8 < fullReach
            let hammer = HammerAttack(move: .charge, followUp: !braked && !secondCharge && phase >= 2,
                                      isSecondCharge: secondCharge, speed: speed)
            return BossAttack(boss: boss, phase: phase, warningDuration: secondCharge ? 0.78 : spec.telegraphDuration,
                              activeDuration: max(1.0 / 60, reach / speed), recoveryDuration: braked ? 2.05 : spec.recoveryDuration,
                              source: start, direction: forward, reach: reach, target: end, warnings: [mark], hammer: hammer)
        case .bays:
            let marks = [-1.0, 1.0].map { side in
                let center = (start + BattlePoint(angle: forward.direction + side * 1.82) * 70)
                    .contained(in: Self.halfArena - 29)
                return warning(.circle(center: center, radius: 19), kind: .hammerBay)
            }
            return BossAttack(boss: boss, phase: phase, warningDuration: 0.72, activeDuration: 0.30,
                              recoveryDuration: 0, source: start, direction: forward, reach: 0,
                              target: target, warnings: marks, hammer: HammerAttack(move: .bays))
        case .fissures:
            let origin = map == .cryo
                ? CryoBaselineCombat.hammerFissureOrigin(from: start, along: forward, bossRadius: map.bossDefinition(boss).radius)
                : start + forward * 14.06 - forward.perpendicular * 21 - BattlePoint(x: 0, y: 42)
            let marks = (0..<phase).map { index in
                warning(.circle(center: origin + forward * (91 * Double(index)), radius: index == 0 ? 64 : 52),
                        kind: .hammerFissure)
            }
            return BossAttack(boss: boss, phase: phase, warningDuration: 1.04,
                              activeDuration: HammerAttack.fissureImpact + HammerAttack.fissureInterval * Double(phase - 1),
                              recoveryDuration: 1.23, source: start, direction: forward, reach: 0,
                              target: target, warnings: marks, hammer: HammerAttack(move: .fissures))
        }
    }

    private func advanceAttack(_ dt: Double, playerVelocity: BattlePoint) {
        guard var current = attack,
              let index = units.firstIndex(where: { $0.boss == current.boss && $0.health > 0 }) else { return }
        if var pattern = current.workshopPattern {
            let leaderID = units[index].id
            let partner = current.boss == .twins ? units.firstIndex { $0.workshopPartnerOf == leaderID } : nil
            guard units[index].freezeUntil <= time, partner.map({ units[$0].freezeUntil <= time }) ?? true else { return }
            let age = current.time
            current.advance(dt, movementScale: 1)
            if current.complete {
                duelVolley += 1
                nextBossAttack = time + current.boss.data.attackCooldown
                attack = nil
                return
            }
            pattern.retargetSecondShot(from: age, to: current.time, toward: position)
            current.workshopPattern = pattern
            if current.boss == .breaker {
                units[index].position = current.source
                units[index].heading = current.direction.direction
            } else if let partner {
                for (part, actor) in [index, partner].enumerated() {
                    units[actor].position = pattern.position(of: part, at: current.time)
                    units[actor].heading = pattern.heading(of: part, at: current.time)
                }
            }
            for pass in pattern.strike(at: position, from: age, to: current.time) where current.workshopHits.insert(pass).inserted {
                let scale = current.phase == 2 ? 1.15 : 1
                let part = pattern.attackPart(for: pass)
                let source = part == 1 ? partner ?? index : index
                let chilled = current.boss == .twins && part == 1
                if hurt(units[source].damage * scale * (chilled ? 0.7 : 1), attacker: source), chilled,
                   chassisBuild?.spiderIgnoresSlow != true {
                    coldUntil = max(coldUntil, time + 1.12)
                }
            }
            attack = current
            return
        }
        if let sweep = current.hiveCoreSweepClock {
            if units[index].freezeUntil <= time { advanceHiveCoreSweep(current, clock: sweep, at: index, dt: dt) }
            return
        }
        if var state = current.cryoBaseline {
            if attackPhase(current.boss, fraction: units[index].healthFraction) != current.phase {
                attack = nil
            } else if units[index].freezeUntil <= time {
                advanceCryoBaseline(&state, at: index, dt: dt, playerVelocity: playerVelocity,
                                    movementScale: prototypeEnemyMovementMultiplier, hurt: { self.hurt($0, attacker: index) },
                                    addResidue: { residue, damage in self.addBossResidue(residue, damage: damage) })
                let marks = state.presentation.marks
                if current.warnings.count == marks.count {
                    current.warnings = zip(current.warnings, marks).map { old, mark in
                        Warning(id: old.id, shape: mark.shape, kind: mark.cue ?? .attack)
                    }
                } else {
                    current.warnings = signatureWarnings(marks, boss: current.boss)
                }
                current.cryoBaseline = state
                attack = state.isComplete ? nil : current
            }
            return
        }
        if current.signature != nil {
            if units[index].freezeUntil <= time {
                advanceSignature(current, at: index, dt: dt, playerVelocity: playerVelocity)
            } else if current.isOrbitDockkeeperShutters(on: map), current.fired, !current.recovering,
                      let panel = current.warnings.first {
                resolveRustShutter(panel.shape, damage: 0)
            }
            return
        }
        current.advance(dt, movementScale: prototypeEnemyMovementMultiplier)
        if current.hammer != nil {
            advanceHammer(current, at: index, dt: dt)
            return
        }
        if current.complete {
            if !(usesHiveCoreCycle && current.boss == .core) { nextBossAttack = time + current.boss.data.attackCooldown }
            attack = nil
            return
        }
        guard current.time >= current.warningDuration, current.boss == .serpent else {
            attack = current
            return
        }
        let damage = units[index].damage * (1 + Double(current.phase - 1) * 0.15)
        current.fired = true
        let angle = current.direction.direction + (current.phase == 2 ? -1 : 1) * (2 * .pi * current.movementProgress)
        let old = units[index].position
        let now = current.target + BattlePoint(angle: angle) * current.reach
        units[index].position = now
        let tangent = angle + (current.phase == 2 ? -.pi / 2 : .pi / 2)
        let turn = tangent - units[index].heading
        units[index].heading += atan2(sin(turn), cos(turn)) * min(1, dt * 14)
        let thickness = units[index].bodyReach(padding: chassisPadding)
        if !current.madeContact, current.warnings.contains(where: { $0.shape.contains(position) }),
           impactFraction(from: old, to: now, target: position, radius: thickness) != nil {
            current.madeContact = true
            _ = hurt(damage * 0.92)
        }
        attack = current
    }

    private func addBossResidue(_ residue: CryoBaselineResidue, damage: Double) {
        let id = issueID()
        bossResidues.add(residue, at: time, damage: damage, id: id)
    }

    func advanceSignature(_ original: BossAttack, at index: Int, dt: Double, playerVelocity: BattlePoint) {
        guard var signature = original.signature else { return }
        let boss = units[index]
        let spec = map.bossDefinition(original.boss)
        if attackPhase(original.boss, fraction: boss.healthFraction) != original.phase {
            seams.removeAll {
                switch $0.warning.kind {
                case .cryoField, .waterBasin, .liveRail, .gravityWell, .shutter, .hotSeam: true
                default: false
                }
            }
            nextBossAttack = time + 1.4
            attack = nil
            return
        }
        var current = original
        current.advance(dt, movementScale: prototypeEnemyMovementMultiplier)
        let usesCampaignCycle = usesCampaignBossCycle(for: current.boss)
        let usesCoreCycle = usesHiveCoreCycle && current.boss == .core
        let usesSectorCycle = usesCampaignCycle || usesCoreCycle || (supplementalExpeditionDirector == nil && map == .cryo)
        let isCampaignSignature = usesCampaignCycle && signature.campaignFollowUp == nil && signature.rustMove == nil
        let isOrbitSignature = map == .orbit && isCampaignSignature
        let isHiveSignature = map == .hive && isCampaignSignature
        if current.complete && (signature.rustMove == nil && signature.supplementalMove == nil || original.recovering) {
            attack = nil
            if !usesSectorCycle {
                if let cooldown = signature.completionCooldown { nextBossAttack = time + cooldown }
                else if signature.rustMove == nil { nextBossAttack = time + spec.attackCooldown }
            }
            return
        }
        if map == .neon, current.boss == .reaper, signature.campaignFollowUp == nil,
           signature.beat == 0, !signature.struck, !signature.parried,
           abs(current.time - current.warningDuration) <= 0.075, let shape = current.warnings.first?.shape {
            signature.parried = NeonCombat.canParryReaper(shape, at: position, dashDirection: dashRemaining > 0 ? dashFacing : nil,
                                                        phaseBlink: chassisCombat.phaseBlinkTrace, time: time)
        }
        if (map == .hive || signature.rotatesCoreBeams) && !original.recovering {
            advanceHiveMotion(&current, signature: &signature, boss: boss, dt: dt, playerVelocity: playerVelocity)
        }
        if signature.campaignFollowUp == .lunge, !original.fired {
            aimRoutineLunge(&current, signature: &signature, at: index,
                          dt: min(dt, max(0, original.warningDuration - original.time)))
        }
        guard !original.recovering, current.time + 1e-8 >= current.warningDuration else {
            current.signature = signature
            attack = current
            return
        }
        if !current.fired {
            let marks = signature.beats[signature.beat]
            signature.grounded = signature.grounded || marks.contains(where: \.grounded)
            for (mark, cue) in zip(marks, current.warnings) {
                if let source = mark.sourceUnit, !units.contains(where: { $0.id == source && $0.health > 0 }) { continue }
                if let field = mark.field {
                    if signature.campaignFollowUp == .webGlobs {
                        let delay = CampaignBossFollowUps.webFlight - current.warningDuration
                        addBossResidue(.init(shape: mark.shape, kind: .web, delay: delay, duration: field.duration,
                                             flightOrigin: boss.position), damage: 0)
                    } else {
                        seams.append(LingeringSeam(warning: cue, damage: boss.damage * field.damageScale,
                                                  remaining: field.duration, slow: field.slow, pull: field.pull))
                    }
                }
                if let egg = mark.egg, case .circle(let center, _) = mark.shape {
                    let isRoutineClutch = signature.campaignFollowUp == .eggClutch
                    let shellHealth = isRoutineClutch ? EnemyKind.egg.data.maxHealth
                        : min(70 + 13 * Double(current.phase), 56 + 8 * time / 60)
                    if isRoutineClutch && units.count >= CampaignEncounterDirector.campaignCeiling { continue }
                    let id = issueID()
                    units.append(Unit(id: id, kind: .egg, boss: nil, maxHealth: shellHealth, speed: 0,
                                      radius: isRoutineClutch ? 9 : 9 * 1.55, damage: 0, position: center, health: shellHealth,
                                      shotCooldown: 0, egg: egg, hatchAt: time + egg.delay))
                    signature.eggs.append(id)
                }
                if let reinforcement = mark.reinforcement, case .circle(let center, _) = mark.shape {
                    let owner = map == .neon && current.boss == .warden ? boss.id : nil
                    let isOrbitHiveSupport = isOrbitSignature && current.boss == .hive
                    let canSpawn = owner.map { liveNeonWardenSupport(for: $0) < NeonCombat.wardenSupportLimit }
                        ?? (units.count < 68 && (!isOrbitHiveSupport || orbitHiveSupportBudget > 0))
                    if canSpawn {
                        deployEnemy(reinforcement, at: center, allowsVariant: false)
                        units[units.count - 1].neonWardenOwner = owner
                        if isOrbitHiveSupport { orbitHiveSupport.insert(units[units.count - 1].id) }
                    }
                }
            }
            current.fired = true
            if current.isOrbitWardenPulse { emitOrbitWardenPulse(.wardenPulseFire, for: current, actor: boss) }
            let inSafeZone = marks.contains { $0.shape.isSafe && $0.shape.contains(position) }
            if signature.rustMove == .hiveGrid && signature.beat == 1 { current.safetyBonus = inSafeZone }
            if !inSafeZone, marks.contains(where: { mark in
                mark.hits && mark.shape.contains(position)
                    && (mark.sourceUnit == nil || units.contains(where: { $0.id == mark.sourceUnit && $0.health > 0 }))
            }) {
                if hurt(boss.damage * signature.damageScale) {
                    signature.struck = true
                    if signature.rustMove == .hook {
                        let gap = (current.source - position).length - boss.radius - Self.playerRadius - 14
                        current.pullRemaining = max(0, min(gap, 42 + Double(current.phase) * 10))
                    }
                    if isHiveSignature, current.boss == .arachna, signature.beat == 0,
                       !chassisDamageMobilityProtection, let warning = current.warnings.first,
                       case .circle(let center, _) = warning.shape {
                        signature.tether = HiveSpiderTetherState(id: warning.id, ownerID: boss.id, anchor: center.vector,
                                                               attachedAt: visualTime, slackRadius: HiveCombat.spiderTetherSlackRadius)
                        emitVisualEvent(.hiveSpiderTetherAttached, at: center, heading: (position - center).direction, radius: 17)
                    }
                    if isOrbitSignature && current.boss == .warden {
                        switch signature.beat {
                        case 0:
                            overdriveCharge = max(0, overdriveCharge - 18)
                        case 1:
                            coldUntil = max(coldUntil, time + 0.64)
                        default:
                            dashCharges = max(0, dashCharges - 1)
                            dashRecovery = max(dashRecovery, current.phase == 3 ? 1.42 : 1.05)
                        }
                    }
                }
            }
            if isOrbitSignature, current.boss == .hive, signature.beat == 0,
               units[index].raidLaunchPhase != current.phase, orbitRaid == nil {
                let entry = boss.position - current.direction * 62
                startOrbitRaid(from: entry, direction: current.direction, passes: current.phase == 3 ? 2 : 1)
                if orbitRaid != nil { units[index].raidLaunchPhase = current.phase }
            }
            if isHiveSignature {
                if phase == .playing, units[index].health > 0, let outlet = current.hiveSerpentOutlet(for: boss, on: map) {
                    drainCrystals(at: outlet, forBossAt: index)
                }
                if current.boss == .hive { cullHiveEnemies(in: marks, warning: current.warnings.first, damage: boss.damage) }
            }
        }
        if signature.slide > 0 && signature.supplementalMove != .reaperDash {
            let t = min(1, current.motionTime / 0.49)
            units[index].position = current.source + current.direction * (signature.slide * t * (2 - t))
        }
        if signature.rustMove != nil {
            advanceRustSignature(&current, signature: &signature, at: index, dt: dt, firstFrame: !original.fired)
        }
        if signature.supplementalMove != nil {
            advanceSupplementalBossMove(&current, signature: &signature, at: index, dt: dt, firstFrame: !original.fired)
        }
        if signature.campaignFollowUp == .lunge {
            advanceRoutineLunge(&current, signature: &signature, at: index,
                             previous: max(0, original.time - original.warningDuration),
                             movement: current.motionTime - original.motionTime, firstFrame: !original.fired)
        } else if signature.campaignFollowUp == .leap {
            advanceRoutineLeap(current, signature: &signature, at: index, firstFrame: !original.fired)
        }
        if signature.rustMove == nil, let pass = signature.beats[signature.beat].first(where: \.sweeps),
           case .lane(let origin, let destination, _) = pass.shape {
            let edge = destination - origin
            let old = units[index].position
            let now = origin + edge * current.movementProgress
            units[index].position = now
            units[index].heading = edge.direction
            // Contact now stops the pilot before the actor's centre crosses them.
            // The body must arrive AND the pilot must be inside the marked lane.
            if signature.struckPass != signature.beat, pass.shape.contains(position),
               impactFraction(from: old, to: now, target: position, radius: boss.contactRadius) != nil {
                signature.struckPass = signature.beat
                _ = hurt(boss.damage * 0.92, attacker: index)
            }
        }
        let nextBeatAt = current.warningDuration + current.activeDuration
        if current.time + 1e-8 >= nextBeatAt {
            if map == .neon, signature.campaignFollowUp == .scythes,
               shots.contains(where: { $0.supplementalScythe?.host == boss.id }) {
                // Projectiles advance after the boss. Keep the drive closed until the last blade actually lands.
                current.activeDuration = max(current.activeDuration, current.time - current.warningDuration + dt)
                current.signature = signature
                attack = current
                return
            }
            if signature.beat + 1 < signature.beats.count {
                signature.beat += 1
                current.time = max(0, current.time - nextBeatAt)
                current.motionTime = 0
                current.warningDuration = signature.interval
                if signature.campaignFollowUp == .lunge {
                    signature.rustHeading = (position - units[index].position).normalized(or: current.direction).direction
                    if current.isTunnelEaterLunge(on: map) { units[index].heading = signature.rustHeading }
                    signature.rustEmissions = 0
                    current.madeContact = false
                    signature.beats[signature.beat] = [routineLungeMark(from: units[index].position, heading: signature.rustHeading,
                                                                   phase: current.phase, bossRadius: boss.radius)]
                } else if signature.campaignFollowUp == .leap {
                    signature.lastAim = nil
                    signature.beats[signature.beat] = [CampaignBossFollowUps.leapMark(toward: position, velocity: playerVelocity)]
                }
                let gridCell = signature.rustMove == .hiveGrid ? current.warnings.last : nil
                current.warnings = signatureWarnings(signature.beats[signature.beat], boss: current.boss)
                if current.usesArachnaLeapPresentation(on: map), let target = current.leapTarget {
                    let facing = BattlePoint(angle: units[index].heading)
                    units[index].heading = (target - units[index].position).normalized(or: facing).direction
                }
                if let gridCell { current.warnings[current.warnings.count - 1] = gridCell }
                current.fired = false
                if current.isOrbitDockkeeperShutters(on: map) {
                    emitDockkeeperShutterEvent(.dockkeeperShutterCharge, in: signature)
                }
                if current.isOrbitWardenPulse { emitOrbitWardenPulse(.wardenPulseCharge, for: current, actor: boss) }
            } else {
                current.time = max(current.time, nextBeatAt)
                signature.tether = nil
                if current.boss == .reaper, signature.supplementalMove == .whirl {
                    current.reaperBrakeSpin = current.reaperWhirlSpin(on: map, at: time).truncatingRemainder(dividingBy: 2 * .pi)
                }
                if current.recoveryDuration == 0, let cooldown = signature.completionCooldown {
                    if !usesSectorCycle { nextBossAttack = time + cooldown }
                    attack = nil
                    return
                }
                if current.boss == .core, boss.coreShieldActive {
                    if !usesCoreCycle { nextBossAttack = time + spec.attackCooldown }
                    attack = nil
                    return
                }
                let sectorSignature = signature.campaignFollowUp == nil && current.cryoStandardMove == nil
                switch (map, current.boss, sectorSignature) {
                case (.cryo, .hammer, true) where signature.struck:
                    current.recoveryDuration = 1.65
                    current.recoveryDamage = 1.27
                case (.cryo, .arachna, true) where !signature.eggs.isEmpty && !signature.hatched
                    && !units.contains(where: { $0.health > 0 && signature.eggs.contains($0.id) }):
                    current.recoveryDuration = 2.57
                    current.recoveryDamage = 1.49
                case (.neon, .serpent, true) where signature.grounded:
                    current.recoveryDuration = 1.65
                    current.recoveryDamage = 1.46
                case (.neon, .warden, true):
                    if liveNeonWardenSupport(for: boss.id) == 0 {
                        current.recoveryDuration = 1.80
                        current.recoveryDamage = 1.47
                        current.recoveryTitle = "Сеть отключена"
                    } else {
                        current.recoveryTitle = "Вентиляция открыта"
                    }
                case (.neon, .reaper, true):
                    if signature.parried {
                        current.recoveryDuration = 1.75
                        current.recoveryDamage = 1.54
                        current.recoveryTitle = "Коса парирована"
                    } else {
                        current.recoveryTitle = "Шарнир открыт"
                    }
                case (.hive, .reaper, true) where current.phase == 3:
                    current.recoveryDuration = 1.55
                default: break
                }
            }
        }
        current.signature = signature
        attack = current
    }

    private func routineLungeMark(from origin: BattlePoint, heading: Double, phase: Int, bossRadius: Double) -> SignatureMark {
        let authored = CampaignBossFollowUps.lungeMark(from: origin, heading: heading, phase: phase, enraged: bossEnraged)
        guard case .lane(_, let end, let width) = authored.shape else { return authored }
        let axis = BattlePoint(angle: heading)
        let reach = chargeReach(from: origin, along: axis, radius: bossRadius, range: (end - origin).length, ignoringStructures: true)
        return SignatureMark(shape: .lane(start: origin, end: origin + axis * reach, width: width), hits: false)
    }

    private func aimRoutineLunge(_ attack: inout BossAttack, signature: inout BossSignature, at index: Int, dt: Double) {
        let boss = units[index]
        let windRemaining = max(0, attack.warningDuration - attack.time)
        signature.rustHeading = CampaignBossFollowUps.lungeWindHeading(from: boss.position, heading: signature.rustHeading,
            toward: position, age: time - boss.bornAt, remaining: windRemaining + dt, dt: min(dt, max(0, windRemaining + dt - 0.26)))
        let axis = BattlePoint(angle: signature.rustHeading)
        let reach = chargeReach(from: boss.position, along: axis, radius: boss.radius,
                                range: 30 * dt * prototypeEnemyMovementMultiplier, ignoringStructures: true)
        let origin = boss.position + axis * reach
        units[index].position = origin
        units[index].heading = axis.direction
        let mark = routineLungeMark(from: origin, heading: axis.direction, phase: attack.phase, bossRadius: boss.radius)
        signature.beats[signature.beat][0] = mark
        attack.warnings[0] = Warning(id: attack.warnings[0].id, shape: mark.shape)
    }

    private func advanceRoutineLunge(_ attack: inout BossAttack, signature: inout BossSignature, at index: Int,
                                  previous: Double, movement: Double, firstFrame: Bool) {
        let boss = units[index]
        let elapsed = min(attack.activeDuration, attack.time - attack.warningDuration)
        let axis = BattlePoint(angle: signature.rustHeading)
        let stride = 300 * CampaignBossFollowUps.lungeBoost(phase: attack.phase, enraged: bossEnraged)
            * min(movement, max(0, attack.activeDuration - previous) * prototypeEnemyMovementMultiplier)
        let reach = chargeReach(from: boss.position, along: axis, radius: boss.radius, range: stride, ignoringStructures: true)
        let end = boss.position + axis * reach
        units[index].position = end
        if !attack.madeContact, reach > 0,
           impactFraction(from: boss.position, to: end, target: position, radius: boss.radius + Self.playerRadius - 3) != nil {
            attack.madeContact = hurt(boss.damage, attacker: index)
        }
        let interval = CampaignBossFollowUps.acidInterval
        if attack.isTunnelEaterLunge(on: map) {
            if firstFrame {
                emitVisualEvent(.tunnelEaterLunge, at: boss.position, heading: axis.direction, radius: boss.radius)
            } else if attack.phase >= 2 {
                // The source timer runs only after takeoff and keeps its remaining time between lunges.
                units[index].tunnelEaterAcidCooldown -= max(0, elapsed - previous)
                if units[index].tunnelEaterAcidCooldown <= 0 {
                    units[index].tunnelEaterAcidCooldown = interval
                    addBossResidue(.init(shape: .circle(center: boss.position, radius: 14), kind: .tunnelEaterAcid, delay: 0, duration: TrailHeat.acidLifetime),
                                   damage: boss.damage * 0.35)
                }
            }
            return
        }
        while attack.phase >= 2, Double(signature.rustEmissions) * interval <= min(elapsed, attack.activeDuration - 1e-8) {
            let offset = Double(signature.rustEmissions) * interval - previous
            let fraction = elapsed > previous ? min(1, max(0, offset / (elapsed - previous))) : 0
            let center = boss.position + axis * (reach * fraction)
            addBossResidue(.init(shape: .circle(center: center, radius: 14), kind: .acid, delay: 0, duration: 3),
                           damage: boss.damage * 0.35)
            signature.rustEmissions += 1
        }
    }

    private func advanceRoutineLeap(_ attack: BossAttack, signature: inout BossSignature, at index: Int, firstFrame: Bool) {
        guard case .circle(let target, _) = attack.warnings[0].shape else { return }
        let boss = units[index]
        let origin = signature.lastAim ?? boss.position
        signature.lastAim = origin
        let showsArachnaLeap = attack.usesArachnaLeapPresentation(on: map)
        if showsArachnaLeap && firstFrame {
            emitVisualEvent(.matriarchTakeoff, at: origin, heading: boss.heading, radius: boss.radius)
        }
        let elapsed = attack.time - attack.warningDuration
        units[index].position = CampaignBossFollowUps.leapPosition(from: origin, to: target, elapsed: elapsed)
        if elapsed + 1e-8 >= attack.activeDuration {
            if showsArachnaLeap {
                units[index].position = target
                emitVisualEvent(.matriarchLand, at: target, heading: boss.heading, radius: boss.radius)
            }
            if attack.warnings[0].shape.contains(position) { _ = hurt(boss.damage * 1.4, attacker: index) }
            if attack.phase >= 2 {
                let heading = random.between(0, 2 * .pi)
                for spoke in 0..<10 {
                    addShot(side: .hostile, from: target, direction: BattlePoint(angle: heading + Double(spoke) * 2 * .pi / 10),
                            speed: 120, damage: boss.damage * 0.4, life: 4, radius: 6,
                            hostileVisual: showsArachnaLeap ? .matriarchShell : nil)
                }
            }
        }
    }

    func advanceSupplementalBossMove(_ attack: inout BossAttack, signature: inout BossSignature, at index: Int,
                                     dt: Double, firstFrame: Bool) {
        let boss = units[index]
        let elapsed = attack.time - attack.warningDuration
        switch signature.supplementalMove {
        case .scythes where firstFrame:
            let shotsBeforeThrow = shots.count
            for side in ReaperScytheSide.allCases {
                let heading = attack.direction.direction - Double(side.rawValue) * 0.25
                if addShot(side: .hostile, from: boss.position, direction: BattlePoint(angle: heading), speed: 0,
                           damage: boss.damage * 0.8, life: 8, radius: 13, hostileVisual: .reaperScythe) {
                    shots[shots.count - 1].supplementalScythe = SupplementalScythe(host: boss.id, side: side,
                        loops: SupplementalScythe.loopCount(phase: attack.phase), origin: boss.position, heading: heading)
                }
            }
            if attack.isCampaignReaperRoutine(on: map), shots.count > shotsBeforeThrow {
                emitVisualEvent(.reaperSwing, at: boss.position, heading: attack.direction.direction, radius: boss.radius)
            }
        case .whirl:
            let campaignWhirl = attack.isCampaignReaperRoutine(on: map) && signature.campaignFollowUp == .whirl
            let axis = (position - boss.position).normalized(or: attack.direction)
            let movementFactor = campaignWhirl && map == .orbit ? CampaignReaperWhirl.orbitMovementFactor : 0.45
            let stride = axis * (boss.speed * movementFactor * dt * prototypeEnemyMovementMultiplier)
            units[index].position = clampToArena(boss.position + stride, clearance: boss.radius)
            if campaignWhirl {
                if firstFrame { units[index].campaignReaperWhirl.begin() }
                if let heading = units[index].campaignReaperWhirl.advance(dt, phase: attack.phase) {
                    for arm in 0..<3 {
                        let direction = BattlePoint(angle: heading - Double(arm) * 2 * .pi / 3)
                        addShot(side: .hostile, from: boss.position, direction: direction, speed: 170,
                                damage: boss.damage * 0.5, life: 4, radius: 6, hostileVisual: .reaperWhirlShell)
                    }
                }
                return
            }
            let interval = [0.20, 0.15, 0.12][attack.phase - 1]
            while Double(signature.rustEmissions) * interval <= min(elapsed, 2.2 - 1e-8) {
                signature.rustEmissions += 1
                let offset = -Double(signature.rustEmissions) * 0.7
                for arm in 0..<3 {
                    let direction = BattlePoint(angle: offset + Double(arm) * 2 * .pi / 3)
                    addShot(side: .hostile, from: units[index].position, direction: direction, speed: 170,
                            damage: boss.damage * 0.5, life: 4, radius: 6)
                }
            }
        case .reaperDash:
            if firstFrame, attack.isCampaignReaperRoutine(on: map) {
                emitVisualEvent(.reaperDash, at: boss.position, heading: attack.direction.direction, radius: boss.radius)
            }
            let travel = map == .hive && attack.isCampaignReaperRoutine(on: map)
                ? min(attack.reach, attack.motionTime * CampaignBossFollowUps.reaperDashSpeed) : attack.reach * attack.movementProgress
            let next = clampToArena(attack.source + attack.direction * travel, clearance: boss.radius)
            units[index].position = next
            let offsets = attack.phase == 3 ? [0] + CampaignBossFollowUps.reaperDashGhostOffsets : [0]
            if !attack.madeContact, offsets.contains(where: { offset in
                let shift = attack.direction.perpendicular * offset
                return impactFraction(from: boss.position + shift, to: next + shift, target: position,
                                      radius: boss.radius + Self.playerRadius) != nil
            }) {
                attack.madeContact = true
                _ = hurt(boss.damage)
            }
        case .coreBrood where firstFrame:
            let ceiling = usesHiveCoreCycle ? CampaignEncounterDirector.campaignCeiling : SupplementalExpeditionDirector.actorCeiling
            for _ in 0..<HiveCoreCombat.broodCount where units.count < ceiling {
                let direction = BattlePoint(angle: random.between(0, 2 * .pi))
                deployEnemy(.swarm, at: boss.position + direction * HiveCoreCombat.broodRadius, allowsVariant: false)
            }
        case .coreSweep where elapsed + 1e-8 >= attack.activeDuration && signature.rustEmissions == 0:
            signature.rustEmissions = 1
            fireCoreSweepExit(from: boss)
        default:
            break
        }
    }

    private func fireCoreSweepExit(from core: Unit) {
        let offset = random.between(0, 2 * .pi)
        for shell in 0..<22 {
            let direction = BattlePoint(angle: offset + Double(shell) * 2 * .pi / 22)
            addShot(side: .hostile, from: core.position, direction: direction, speed: 150,
                    damage: core.damage * 0.6, life: 4, radius: 6, hostileVisual: .coreShell)
        }
    }

    private func advanceHiveCoreSweep(_ original: BossAttack, clock: HiveCoreSweepClock, at index: Int, dt: Double) {
        let core = units[index]
        guard attackPhase(.core, fraction: core.healthFraction) == original.phase,
              let program = original.signature else {
            attack = nil
            return
        }

        var clock = clock
        clock.advance(dt, frozen: false)
        var current = original
        current.hiveCoreSweepClock = clock
        current.time = clock.elapsed
        current.fired = clock.readyToFire

        let heading = current.direction.direction + HiveCoreCombat.sweepTurn
            + program.rotationDirection * clock.rotationTime * HiveCoreCombat.sweepSpeed
        // Share the source's pre-move hit sample with the live warning and optical rays.
        let liveRays = current.fired ? coreSweep(from: core.position, heading: heading, width: HiveCoreCombat.sweepWidth) : nil
        if liveRays?.contains(where: { $0.shape.contains(position) }) == true {
            _ = hurt(core.damage * 1.20)
        }
        units[index].shotCooldown -= dt
        if clock.hasElapsed {
            fireCoreSweepExit(from: core)
            current.time = current.warningDuration + current.activeDuration
            current.hiveCoreSweepClock = nil
            current.signature = nil
            current.warnings.removeAll()
        } else {
            let difference = position - core.position
            let stride = SupplementalBossCombat.footwork(for: .core, toward: difference.normalized(), distance: difference.length)
            let origin = clampToArena(core.position + stride * (core.speed * dt * prototypeEnemyMovementMultiplier), clearance: core.radius)
            units[index].position = origin
            let rays = liveRays ?? coreSweep(from: origin, heading: heading, width: HiveCoreCombat.sweepWidth)
            current.warnings = zip(current.warnings, rays).map { Warning(id: $0.id, shape: $1.shape, kind: .coreRay) }
        }
        attack = current
    }

    func advanceRustSignature(_ attack: inout BossAttack, signature: inout BossSignature, at index: Int,
                              dt: Double, firstFrame: Bool) {
        let boss = units[index]
        let elapsed = attack.time - attack.warningDuration
        switch signature.rustMove {
        case .hook:
            guard attack.pullRemaining > 0 else { return }
            let inward = attack.source - position
            let allowed = inward.length - boss.radius - Self.playerRadius - 14
            guard allowed > 0, dashRemaining <= 0, overdriveRemaining <= 0 else {
                attack.pullRemaining = 0
                return
            }
            let amount = min(allowed, attack.pullRemaining, (42 + Double(attack.phase) * 10) * dt / 0.22)
            let previous = position
            position = resolvePlayerGround(position + inward.normalized() * amount)
            attack.pullRemaining = (position - previous).length + 0.01 < amount ? 0 : attack.pullRemaining - amount
        case .shutters:
            if let mark = signature.beats[signature.beat].first {
                if attack.isOrbitDockkeeperShutters(on: map) {
                    if firstFrame { emitDockkeeperShutterEvent(.dockkeeperShutterClose, in: signature) }
                    if !firstFrame && elapsed + 1e-8 >= attack.activeDuration { return }
                }
                resolveRustShutter(mark.shape, damage: firstFrame ? boss.damage * 1.10 : 0)
            }
        case .hiveSpiral:
            if usesCampaignHiveRoutine {
                if firstFrame {
                    attack.warnings.removeAll()
                    return
                }
                if let heading = campaignHiveRoutine.advanceSpiral(toward: position - boss.position, speed: boss.speed,
                                                                   dt: dt, phase: attack.phase) {
                    let arms = attack.phase == 1 ? 2 : 3
                    fireRustHiveShells(from: boss.position, offset: heading, count: arms, speed: 140, damage: boss.damage * 0.7)
                }
                let stride = campaignHiveRoutine.spiralMovement(seconds: dt * prototypeEnemyMovementMultiplier)
                units[index].position = clampToArena(boss.position + stride, clearance: boss.radius)
                return
            }
            let interval = attack.phase == 3 ? 0.075 : 0.09
            let arms = attack.phase == 1 ? 2 : 3
            while Double(signature.rustEmissions) * interval <= min(elapsed, 2.6 - 1e-8) {
                signature.rustEmissions += 1
                let heading = signature.rustHeading - 0.45 * Double(signature.rustEmissions)
                fireRustHiveShells(from: boss.position, offset: heading, count: arms, speed: 140, damage: boss.damage * 0.7)
            }
        case .hiveBays:
            let usesHiveRoutine = usesCampaignHiveRoutine
            if usesHiveRoutine && firstFrame {
                attack.warnings.removeAll()
                emitVisualEvent(.hiveBayOpened, at: boss.position, heading: signature.rustHeading, radius: boss.radius)
            }
            let bayRadius = usesHiveRoutine ? CampaignHiveRoutine.bayRadius(for: boss.radius) : hiveBayRadius
            while signature.rustEmissions < 3 + attack.phase,
                  elapsed >= CampaignHiveRoutine.firstHatchLaunch + CampaignHiveRoutine.hatchLaunchInterval * Double(signature.rustEmissions) {
                let shell = signature.rustEmissions
                signature.rustEmissions += 1
                guard units.count < 68 else { continue }
                let direction = RustBossCombat.hiveBayDirection(at: shell, heading: signature.rustHeading)
                let bayPosition = boss.position + direction * bayRadius
                deployEnemy(.wingdrone, at: bayPosition, allowsVariant: false)
                let drone = units.count - 1
                units[drone].heading = direction.direction
                units[drone].shotCooldown = 0.9 + Double(shell) * 0.14
                units[drone].impulse = direction * 180
                if usesHiveRoutine {
                    let mouth = CampaignHiveRoutine.bayMouthOffset(for: boss.radius, outward: direction, time: time)
                    emitVisualEvent(.hiveBayLaunch, at: bayPosition, heading: direction.direction,
                                    radius: boss.radius, altitude: mouth)
                } else if map == .rust {
                    emitVisualEvent(.rustHiveBayDeparture, at: units[drone].position, heading: direction.direction,
                                    radius: boss.radius)
                }
            }
        case .hiveRing:
            if firstFrame {
                for slot in 0..<14 where units.count < 68 {
                    let direction = BattlePoint(angle: Double(slot) * 2 * .pi / 14)
                    deployEnemy(.skitter, at: attack.target + direction * 230)
                }
            }
        case .hiveVolley:
            if firstFrame {
                hiveCarrierFlare = 1
                let offset = usesCampaignHiveRoutine || signature.beat == 0 ? signature.rustHeading : random.between(0, 2 * .pi)
                fireRustHiveShells(from: boss.position, offset: offset, count: 12 + attack.phase * 6,
                                   speed: 150, damage: boss.damage * 0.7)
                if usesCampaignHiveRoutine, signature.beat == 0 {
                    signature.rustHeading = random.between(0, 2 * .pi)
                    signature.beats[1] = CampaignHiveRoutine.volleyMarks(from: boss.position, radius: boss.radius,
                                                                        phase: attack.phase, heading: signature.rustHeading)
                }
            }
        case .hiveCharge:
            let travel = min(attack.reach, attack.motionTime * RustBossCombat.hiveChargeSpeed)
            let next = attack.source + attack.direction * travel
            units[index].position = next
            let radius = boss.radius + Self.playerRadius - 3
            if !attack.madeContact, impactFraction(from: boss.position, to: next, target: position, radius: radius) != nil {
                attack.madeContact = true
                _ = hurt(boss.damage, attacker: index)
            }
            if elapsed + 1e-8 >= attack.activeDuration {
                hiveCarrierFlare = 1
                fireRustHiveShells(from: next, offset: random.between(0, 2 * .pi), count: 16,
                                   speed: 150, damage: boss.damage * 0.6)
            }
        default:
            break
        }
    }

    private var hiveBayRadius: Double { RustBossCombat.hiveBayRadius * (map == .orbit || map == .hive ? 1.45 : 1) }

    private var orbitHiveSupportBudget: Int {
        let support = orbitHiveSupport
        orbitHiveSupport = Set(units.lazy.filter { $0.health > 0 && support.contains($0.id) }.map(\.id))
        return OrbitCombat.hiveSupportLimit - orbitHiveSupport.count
    }

    func resolveRustShutter(_ shape: AttackShape, damage: Double) {
        guard let center = RustBossCombat.shutterCenter(shape) else { return }
        let gate = BattleObstacleShape.rectangle(halfWidth: RustBossCombat.shutterHalfWidth, halfDepth: RustBossCombat.shutterHalfDepth)
        let offset = position - center
        let cleared = gate.pushOut(offset, radius: Self.playerRadius * 0.7)
        guard cleared != offset else { return }
        if damage > 0 { _ = hurt(damage) }
        position = resolvePlayerGround(center + cleared)
    }

    private func emitDockkeeperShutterEvent(_ event: BattleVisualEventKind, in signature: BossSignature) {
        guard let pair = signature.dockkeeperShutterPair else { return }
        let side = pair.activeSide(at: signature.beat)
        emitVisualEvent(event, at: pair.center(on: side), heading: side == .left ? .pi : 0,
                        radius: RustBossCombat.shutterHalfWidth)
    }

    private func emitOrbitWardenPulse(_ event: BattleVisualEventKind, for attack: BossAttack, actor: Unit) {
        guard let warning = attack.warnings.first, case .lane(let origin, let end, let width) = warning.shape else { return }
        let heading = (end - origin).direction
        emitVisualEvent(event, at: origin, heading: heading, radius: width * 0.5)
        if event == .wardenPulseFire {
            let beam = OrbitWardenBeamState(id: warning.id, actorID: actor.id, origin: origin.vector, end: end.vector,
                                            portHeight: RustBossCombat.orbitWardenPortHeight(for: actor.radius),
                                            heading: heading, width: width * 0.37)
            orbitWardenReleasedBeam = (beam, visualTime)
        }
    }

    func fireRustHiveShells(from source: BattlePoint, offset: Double, count: Int, speed: Double, damage: Double) {
        for shell in 0..<count {
            let direction = BattlePoint(angle: offset + Double(shell) * 2 * .pi / Double(count))
            addShot(side: .hostile, from: source, direction: direction, speed: speed, damage: damage, life: 4, radius: 6,
                    hostileVisual: .hiveShell)
        }
    }

    func advanceHiveMotion(_ attack: inout BossAttack, signature: inout BossSignature, boss: Unit, dt: Double,
                           playerVelocity: BattlePoint) {
        if let tether = signature.tether {
            let gap = tether.anchor.point - position
            let blinkStartedThisTick = chassisCombat.phaseBlinkTrace.map { time - $0.started <= dt + 1e-8 } ?? false
            if dashRemaining > 0 || overdriveRemaining > 0 || blinkStartedThisTick {
                signature.tether = nil
                emitVisualEvent(.hiveSpiderTetherBroken, at: position, heading: (gap * -1).direction, radius: Self.playerRadius)
            } else {
                let pull = min(max(0, gap.length - tether.slackRadius), HiveCombat.spiderTetherPullSpeed * dt)
                if pull > 0 {
                    position = resolvePlayerGround(position + gap.normalized() * pull)
                }
            }
        }
        if map == .hive, attack.boss == .reaper, signature.campaignFollowUp == nil,
           signature.beats.count > 1, signature.beat == 0, !attack.fired {
            let speed = playerVelocity.length
            let lead = min(0.82, 88 / max(1, speed))
            let aim = position + playerVelocity * lead
            let shape = AttackShape.circle(center: aim, radius: 25)
            let heading = speed > 15 ? playerVelocity.direction : attack.direction.direction
            signature.beats[0][0] = SignatureMark(shape: shape, hits: false, cue: .hiveReaperSight)
            signature.beats[1] = HiveCombat.aimedCuts(center: aim, heading: heading, phase: attack.phase)
            attack.warnings = [Warning(id: attack.warnings[0].id, shape: shape, kind: .hiveReaperSight)]
        }
        if signature.rotatesCoreBeams && attack.time > attack.warningDuration {
            let elapsed = min(attack.activeDuration, attack.time - attack.warningDuration)
            let heading = attack.direction.direction + 1.1 + signature.rotationDirection * elapsed * 0.85
            let rays = coreSweep(from: attack.source, heading: heading)
            signature.beats[0] = rays
            attack.warnings = zip(attack.warnings, rays).map { warning, ray in
                Warning(id: warning.id, shape: ray.shape, kind: .coreRay)
            }
            if rays.contains(where: { $0.shape.contains(position) }) { _ = hurt(boss.damage * 1.20) }
        }
    }

    private func drainCrystals(at outlet: HiveSerpentOutletState, forBossAt index: Int) {
        let center = outlet.center.point
        let radiusSquared = outlet.radius * outlet.radius
        let cap = HiveCombat.serpentSiphonCap
        var drained = 0.0
        var trails: [HiveSerpentDrainTrail] = []
        for item in loot.indices.reversed() where drained < cap {
            let gem = loot[item]
            let offset = gem.position - center
            guard gem.kind == .experience, !gem.pulled, gem.value > 0, offset.dot(offset) < radiusSquared else { continue }
            let amount = min(cap - drained, gem.value)
            drained += amount
            if trails.count < HiveCombat.serpentSiphonTrailLimit {
                trails.append(HiveSerpentDrainTrail(id: gem.id, origin: gem.position.vector, drainedExperience: amount))
            }
            loot[item].value -= amount
            if loot[item].value <= 0 { loot.remove(at: item) }
        }
        guard drained > 0 else { return }
        let boss = units[index]
        let health = min(boss.maxHealth, boss.health + boss.maxHealth * 0.0075 * drained / cap)
        units[index].health = health
        latestHiveSerpentDrain = HiveSerpentDrainPulse(id: outlet.id, ownerID: boss.id, anchor: outlet.center, radius: outlet.radius,
                                                      bossPosition: boss.position.vector, bossRadius: boss.radius, trails: trails,
                                                      drainedExperience: drained, healed: health - boss.health, startedAt: visualTime)
    }

    private func cullHiveEnemies(in marks: [SignatureMark], warning: Warning?, damage: Double) {
        var impacts: [HiveBroodCullImpact] = []
        for index in units.indices {
            let unit = units[index]
            guard unit.health > 0, !unit.isBossPart, unit.fieldElite == nil, !unit.isFieldCache,
                  unit.kind != .nest, unit.kind != .coreNode, unit.phaseUntil <= time,
                  marks.contains(where: { $0.shape.contains(unit.position) }) else { continue }
            units[index].health -= max(unit.maxHealth * 0.82, damage * 1.5)
            impacts.append(HiveBroodCullImpact(id: unit.id, position: unit.position.vector, radius: unit.radius))
            if impacts.count == 10 { break }
        }
        guard !impacts.isEmpty, let warning, case .circle(let center, let radius) = warning.shape else { return }
        latestHiveBroodCull = HiveBroodCullPulse(id: warning.id, center: center.vector, radius: radius,
                                                impacts: impacts, startedAt: visualTime)
    }

    func advanceHammer(_ current: BossAttack, at index: Int, dt: Double) {
        guard var hammer = current.hammer else { return }
        var current = current
        if healthPhase(units[index].healthFraction) != current.phase {
            nextBossAttack = time + 1.4
            attack = nil
            return
        }
        if current.complete {
            let cooldown = BossID.hammer.data.attackCooldown * [1.0, 0.86, 0.72][current.phase - 1]
            let spent = switch hammer.move {
            case .charge: current.warningDuration + (hammer.isSecondCharge ? 0.96 : 0)
            case .bays: current.warningDuration
            case .fissures: current.warningDuration + current.activeDuration
            }
            if current.cryoStandardMove == nil { nextBossAttack = time + max(0, cooldown - spent) }
            attack = nil
            return
        }
        let recoveryAt = current.warningDuration + current.activeDuration
        let alreadyRecovering = hammer.move == .charge ? hammer.completedCharge : current.time - dt + 1e-8 >= recoveryAt
        guard current.time + 1e-8 >= current.warningDuration, !alreadyRecovering else {
            attack = current
            return
        }
        let damage = units[index].damage
        switch hammer.move {
        case .charge:
            let old = units[index].position
            let traveled = min(current.reach, hammer.speed * current.motionTime)
            let now = current.source + current.direction * traveled
            units[index].position = now
            let radius = units[index].radius + Self.playerRadius - 3
            if old != now, impactFraction(from: old, to: now, target: position, radius: radius) != nil {
                _ = hurt(damage)
            }
            if current.phase == 3, old != now, traveled + 1e-8 >= hammer.nextTrailDistance {
                hammer.nextTrailDistance = traveled + 34
                let shape = AttackShape.circle(center: now, radius: 12)
                if current.cryoStandardMove != nil {
                    addBossResidue(.init(shape: shape, kind: .cryoField, delay: 0, duration: 1.7, chill: 0.7), damage: damage * 0.35)
                } else {
                    seams.append(LingeringSeam(warning: warning(shape, kind: .hotTrack), damage: damage * 0.35,
                                              remaining: TrailHeat.hotLifetime, nextHit: 0))
                }
            }
            if current.time + 1e-8 >= recoveryAt {
                hammer.completedCharge = true
                current.time = max(current.time, recoveryAt)
                if hammer.followUp, phase == .playing {
                    var followUp = makeHammerAttack(.charge, phase: current.phase, from: now, toward: position, secondCharge: true)
                    followUp.cryoStandardMove = current.cryoStandardMove
                    attack = followUp
                    units[index].heading = followUp.direction.direction
                    return
                }
            }
        case .bays:
            if !current.fired {
                for mark in current.warnings where units.count < 64 {
                    guard case .circle(let center, _) = mark.shape else { continue }
                    for side in [-9.0, 9.0] {
                        deployEnemy(.skitter, at: center + BattlePoint(x: side, y: 0), allowsVariant: false)
                    }
                    let support: EnemyKind? = current.cryoStandardMove == nil
                        ? (current.phase >= 2 ? .swarm : nil) : CryoBaselineCombat.hammerBaySupport(phase: current.phase)
                    if let support { deployEnemy(support, at: center + BattlePoint(x: 0, y: -8)) }
                }
            }
        case .fissures:
            while hammer.nextFissure < current.warnings.count,
                  current.time + 1e-8 >= current.warningDuration + HammerAttack.fissureInterval * Double(hammer.nextFissure) {
                if current.warnings[hammer.nextFissure].shape.contains(position) {
                    _ = hurt(damage * (hammer.nextFissure == 0 ? 1.42 : 0.84))
                }
                hammer.nextFissure += 1
            }
        }
        current.fired = true
        current.hammer = hammer
        attack = current
    }

    func advanceSeams(_ dt: Double, fieldFrozen: Bool) {
        for index in seams.indices {
            let kind = seams[index].warning.kind
            let rustHeat = kind == .hotSeam
            if fieldFrozen && (rustHeat || kind == .gravityWell) { continue }
            // A frozen shutter holds its position and stays solid until the field clock resumes.
            if !fieldFrozen || kind != .shutter { seams[index].remaining -= dt }
            if kind == .hotTrack {
                if seams[index].remaining > 0,
                   case .circle(let center, let radius) = seams[index].warning.shape,
                   (position - center).length < radius + Self.playerRadius - 4 {
                    _ = hurt(seams[index].damage)
                    seams[index].remaining = 0
                    if phase != .playing { break }
                }
                continue
            }
            if seams[index].remaining > 0, kind == .shutter,
               case .lane(let start, let end, let width) = seams[index].warning.shape {
                let edge = end - start
                let axis = edge.normalized()
                let center = start + edge * 0.5
                let offset = position - center
                let relative = BattlePoint(x: offset.dot(axis), y: offset.dot(axis.perpendicular))
                let panel = BattleObstacleShape.rectangle(halfWidth: edge.length * 0.5, halfDepth: width * 0.5)
                let safe = panel.pushOut(relative, radius: Self.playerRadius * 0.7)
                if safe != relative {
                    position = resolvePlayerGround(center + axis * safe.x + axis.perpendicular * safe.y)
                }
                continue
            }
            seams[index].nextHit -= dt
            guard seams[index].remaining > 0, seams[index].warning.shape.contains(position) else { continue }
            if rustHeat && (dashRemaining > 0 || overdriveRemaining > 0) { continue }
            if seams[index].slow > 0 || seams[index].pull > 0 {
                if dashRemaining > 0 || overdriveRemaining > 0 { continue }
                coldUntil = max(coldUntil, time + seams[index].slow)
                if seams[index].pull > 0, case .circle(let center, _) = seams[index].warning.shape {
                    let gap = center - position
                    let step = min(gap.length, seams[index].pull * dt)
                    position = resolvePlayerGround(position + gap.normalized() * step)
                }
            }
            if seams[index].damage > 0 && seams[index].nextHit <= 0 {
                seams[index].nextHit = 0.65
                _ = hurt(seams[index].damage)
                if phase != .playing { break }
            }
        }
        seams.removeAll { $0.remaining <= 0 }
    }

}
