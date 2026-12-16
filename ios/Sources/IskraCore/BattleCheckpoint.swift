import Foundation

/// A campaign run's launch rules and the inputs that rebuild its unfinished battle.
public struct BattleCheckpoint: Codable, Sendable {
    public struct Setup: Codable, Sendable {
        public let map: MapID
        public let robot: RobotID
        public let seed: UInt64
        public let configuration: BattleConfiguration
        public let startingLoadout: RobotLoadout?
        public let permanentUpgrades: PermanentBonuses
        public let startingChassis: ChassisBuild?
        public let chassisAchievements: Set<String>
        public let startingBuildGoal: BuildGoal?
        public let startingCampaignProtocol: CampaignProtocol?
        public let unlockedCampaignProtocols: Set<CampaignProtocol>
        public let discoveredChassisAssemblies: Set<String>

        public var isQuickSortie: Bool { configuration.quickSortieEnabled && map == .rust }

        public init(map: MapID, robot: RobotID, seed: UInt64,
                    configuration: BattleConfiguration = .init(),
                    startingLoadout: RobotLoadout? = nil, permanentUpgrades: PermanentBonuses = .init(),
                    startingChassis: ChassisBuild? = nil, chassisAchievements: Set<String> = [],
                    startingBuildGoal: BuildGoal? = nil, startingCampaignProtocol: CampaignProtocol? = nil,
                    unlockedCampaignProtocols: Set<CampaignProtocol> = [], discoveredChassisAssemblies: Set<String> = []) {
            self.map = map
            self.robot = robot
            self.seed = seed
            self.configuration = configuration
            self.startingLoadout = startingLoadout
            self.permanentUpgrades = permanentUpgrades
            self.startingChassis = startingChassis
            self.chassisAchievements = chassisAchievements
            self.startingBuildGoal = startingBuildGoal
            self.startingCampaignProtocol = startingCampaignProtocol
            self.unlockedCampaignProtocols = unlockedCampaignProtocols
            self.discoveredChassisAssemblies = discoveredChassisAssemblies
        }

        public func makeBattle(runID: UUID) -> Battle {
            let battle = makeUntrackedBattle()
            if isValid {
                battle.checkpointJournal = BattleCheckpointJournal(runID: runID, setup: self)
            }
            return battle
        }

        fileprivate func makeUntrackedBattle() -> Battle {
            Battle(map: map, robot: robot, seed: seed, configuration: configuration,
                   armoryEnabled: true, startingLoadout: startingLoadout, permanentUpgrades: permanentUpgrades,
                   startingChassis: startingChassis, chassisAchievements: chassisAchievements,
                   startingBuildGoal: startingBuildGoal, startingCampaignProtocol: startingCampaignProtocol,
                   unlockedCampaignProtocols: unlockedCampaignProtocols, discoveredChassisAssemblies: discoveredChassisAssemblies)
        }

        fileprivate var isValid: Bool {
            guard MapID.campaignCases.contains(map), map.data.isImplemented, robot.data.isImplemented,
                  configuration.friendChallengeRules == nil,
                  chassisAchievements.count <= 512, discoveredChassisAssemblies.count <= 512,
                  (0...3_600).contains(configuration.restBetweenBosses),
                  permanentUpgrades.isValidForCheckpoint else { return false }
            return [configuration.bossTimeScale, configuration.bossHealthScale, configuration.waveIntervalScale]
                .allSatisfy { (0.0001...10_000).contains($0) }
        }
    }

    public enum RestoreError: Error, Equatable {
        case unsupportedVersion
        case invalidData
        case diverged
    }

    // Bump when an older journal can no longer be replayed by the simulation.
    fileprivate static let formatVersion = 1
    fileprivate static let maxTimelineBytes = 32 * 1_024 * 1_024
    fileprivate static let maxSeconds = 7_200.0
    fileprivate static let maxSteps = 432_000
    fileprivate static let maxCommands = 32_000

    public let runID: UUID
    public let setup: Setup
    public let elapsed: Double
    public let level: Int
    fileprivate let version: Int
    fileprivate let signature: UInt64
    fileprivate let timeline: Data
    fileprivate let commands: [BattleCheckpointCommand]

    /// Performs no profile writes and creates no presentation objects. Call on a worker for a long run.
    public func restore() throws -> Battle {
        guard version == Self.formatVersion else { throw RestoreError.unsupportedVersion }
        guard setup.isValid, (0...Self.maxSeconds).contains(elapsed), (1...100_000).contains(level),
              timeline.count <= Self.maxTimelineBytes, commands.count <= Self.maxCommands else { throw RestoreError.invalidData }
        let battle = setup.makeUntrackedBattle()
        var stats = ReplayCount()
        try timeline.withUnsafeBytes { bytes in
            var reader = BattleCheckpointReader(data: bytes)
            while !reader.isAtEnd {
                let tag = try reader.byte()
                switch tag {
                case BattleCheckpointTag.legacyTick.rawValue, BattleCheckpointTag.priorTick.rawValue, BattleCheckpointTag.tick.rawValue:
                    if tag == BattleCheckpointTag.tick.rawValue { battle.finishPreviousArmoryReplay() }
                    else { battle.replaysPreviousArmory = true }
                    // A save made during a blocked drive offer includes time spent waiting for
                    // assembly. Replay that wait exactly, then resume with the current ordering.
                    battle.replaysLegacySalvageTiming = tag == BattleCheckpointTag.legacyTick.rawValue
                    let tick = try reader.tick()
                    guard tick.count > 0, stats.steps + tick.count <= Self.maxSteps,
                          stats.seconds + tick.seconds * Double(tick.count) <= Self.maxSeconds + 1e-6,
                          !tick.hasAction || tick.count == 1 else { throw RestoreError.invalidData }
                    for _ in 0..<tick.count {
                        if stats.steps.isMultiple(of: 120) { try Task.checkCancellation() }
                        guard battle.acceptsCheckpointInput else { throw RestoreError.diverged }
                        battle.step(seconds: tick.seconds, movement: tick.movement, dash: tick.dash, overdrive: tick.overdrive)
                        stats.steps += 1
                    }
                    stats.seconds += tick.seconds * Double(tick.count)
                case BattleCheckpointTag.armoryHandoff.rawValue:
                    guard battle.replaysPreviousArmory else { throw RestoreError.invalidData }
                    battle.finishPreviousArmoryReplay()
                case BattleCheckpointTag.viewport.rawValue:
                    let center = try reader.point()
                    let extent = try reader.point()
                    guard extent.x > 0, extent.y > 0 else { throw RestoreError.invalidData }
                    battle.setPrototypeOverdriveViewport(.init(center: center, halfExtent: extent))
                case BattleCheckpointTag.clearViewport.rawValue:
                    battle.setPrototypeOverdriveViewport(nil)
                case BattleCheckpointTag.dock.rawValue:
                    let slot = try reader.slot()
                    let primary = try reader.point()
                    let secondary = try reader.flag() ? reader.point() : nil
                    battle.setTriangleDockOffsets(.init(primary: primary, secondary: secondary), for: slot)
                case BattleCheckpointTag.clearDock.rawValue:
                    battle.setTriangleDockOffsets(nil, for: try reader.slot())
                case BattleCheckpointTag.motion.rawValue:
                    battle.setChassisAssemblyReducedMotion(try reader.flag())
                case BattleCheckpointTag.legacyCommand.rawValue, BattleCheckpointTag.priorCommand.rawValue, BattleCheckpointTag.command.rawValue:
                    if tag == BattleCheckpointTag.command.rawValue { battle.finishPreviousArmoryReplay() }
                    else { battle.replaysPreviousArmory = true }
                    // The first input after loading an old checkpoint can be a choice,
                    // before a single simulation step has run under the new rules.
                    battle.replaysLegacySalvageTiming = tag == BattleCheckpointTag.legacyCommand.rawValue
                    guard commands.indices.contains(stats.commands) else { throw RestoreError.invalidData }
                    try commands[stats.commands].apply(to: battle, legacy: tag == BattleCheckpointTag.legacyCommand.rawValue)
                    stats.commands += 1
                default:
                    throw RestoreError.invalidData
                }
            }
        }
        try Task.checkCancellation()
        guard stats.commands == commands.count else { throw RestoreError.invalidData }
        battle.replaysLegacySalvageTiming = false
        let current = battle.currentCheckpointMoment()
        guard current?.signature == signature, current?.elapsed == elapsed, current?.level == level else {
            throw RestoreError.diverged
        }
        // The retiring projectile and its old dock affect the checksum.
        // Record their removal even if iOS backgrounds the app before the
        // next frame, without touching or skipping the original checksum.
        var resumedTimeline = timeline
        if battle.replaysPreviousArmory {
            resumedTimeline.append(BattleCheckpointTag.armoryHandoff.rawValue)
            battle.finishPreviousArmoryReplay()
        }
        battle.attachCheckpointJournal(BattleCheckpointJournal(
            runID: runID, setup: setup, timeline: resumedTimeline, commands: commands, steps: stats.steps, seconds: stats.seconds
        ))
        return battle
    }

    private struct ReplayCount {
        var steps = 0
        var seconds = 0.0
        var commands = 0
    }
}

enum BattleCheckpointCommand: Codable, Sendable {
    case chooseUpgrade(Upgrade)
    case chooseArmory(String)
    case cancelBranch
    case editionReserve
    case hammer(BossSalvageMount)
    case snake(SnakeSalvageMount)
    case storeSnake
    case spider(SpiderSalvageMount)
    case storeSpider
    case moveWeapon(WeaponID, MountSlot)
    case moveMount(MountSlot, MountSlot)
    case family(ChassisFamily)
    case formProfile(ChassisFormPath)
    case goal(BuildGoal?)
    case evolution(EvolutionID)
    case planMount(EvolutionID, MountSlot)
    case reroll
    case banish(String)

    fileprivate func apply(to battle: Battle, legacy: Bool) throws {
        var accepted = true
        switch self {
        case .chooseUpgrade(let upgrade):
            guard battle.snapshot.upgradeChoices.contains(upgrade) else { throw BattleCheckpoint.RestoreError.diverged }
            battle.choose(upgrade)
        case .chooseArmory(let id):
            guard let choice = battle.snapshot.armoryChoices.first(where: { $0.id == id })
                    ?? battle.alternateRankChoices.first(where: { $0.id == id })
                    ?? battle.additionalMountChoices.first(where: { $0.id == id }) else {
                throw BattleCheckpoint.RestoreError.diverged
            }
            battle.choose(choice)
        case .cancelBranch: battle.cancelChassisBranchChoice()
        case .editionReserve: accepted = battle.installCampaignEditionReserve()
        case .hammer(let mount): accepted = battle.installHammerDrive(mount)
        case .snake(let mount): accepted = battle.installSnakeDrive(mount)
        case .storeSnake: accepted = battle.storeSnakeDrive()
        case .spider(let mount): accepted = battle.installSpiderDrive(mount)
        case .storeSpider: accepted = battle.storeSpiderDrive()
        case .moveMount(let origin, let slot): accepted = battle.repositionChassisWeapon(from: origin, to: slot)
        case .moveWeapon(let weapon, let slot): accepted = battle.repositionChassisWeapon(weapon, to: slot)
        case .family(let family): accepted = battle.selectChassisFamily(family)
        case .formProfile(let profile): accepted = battle.selectChassisFormProfile(profile)
        case .goal(let goal): accepted = battle.setBuildGoal(goal)
        case .evolution(let evolution): accepted = battle.setEvolutionPlan(evolution)
        case .planMount(let evolution, let slot): accepted = battle.setEvolutionPlan(evolution, at: slot)
        case .reroll: accepted = legacy ? battle.replayArmoryReroll() : battle.rerollArmoryChoices()
        case .banish(let id):
            guard let choice = battle.snapshot.armoryChoices.first(where: { $0.id == id }) else {
                throw BattleCheckpoint.RestoreError.diverged
            }
            accepted = legacy ? battle.replayArmoryBanish(choice) : battle.banish(choice)
        }
        guard accepted else { throw BattleCheckpoint.RestoreError.diverged }
    }
}

private enum BattleCheckpointTag: UInt8 {
    // Stable values in existing campaign and quick-sortie saves.
    case legacyTick = 0, viewport = 1, clearViewport = 2, dock = 3, clearDock = 4, motion = 5, legacyCommand = 6
    case priorTick = 7, priorCommand = 8, tick = 9, command = 10, armoryHandoff = 11
}

private struct BattleCheckpointTick: Equatable {
    static let fixedDuration = 1.0 / 60
    let seconds: Double
    let movement: Vector2
    let dash: Bool
    let overdrive: Bool
    var count: Int

    var hasAction: Bool { dash || overdrive }

    func encode(to timeline: inout Data) {
        let arbitraryDuration = seconds != Self.fixedDuration
        let hasMovement = movement.x.bitPattern != 0 || movement.y.bitPattern != 0
        let flags: UInt8 = (dash ? 1 : 0) | (overdrive ? 2 : 0) | (arbitraryDuration ? 4 : 0) | (hasMovement ? 8 : 0)
        timeline.append(BattleCheckpointTag.tick.rawValue)
        timeline.append(flags)
        timeline.appendLittleEndian(UInt16(count))
        if arbitraryDuration { timeline.appendDouble(seconds) }
        if hasMovement { timeline.appendPoint(movement) }
    }
}

struct BattleCheckpointJournal {
    private let runID: UUID
    private let setup: BattleCheckpoint.Setup
    private var timeline: Data
    private var commands: [BattleCheckpointCommand]
    private var steps: Int
    private var seconds: Double
    private var pendingTick: BattleCheckpointTick?
    private var viewport: PrototypeOverdriveViewport?
    private var docks: [MountSlot: TriangleDockOffsets] = [:]
    private var reducedMotion = false
    private var exhausted = false

    init(runID: UUID, setup: BattleCheckpoint.Setup, timeline: Data = Data(), commands: [BattleCheckpointCommand] = [],
         steps: Int = 0, seconds: Double = 0) {
        self.runID = runID
        self.setup = setup
        self.timeline = timeline
        self.commands = commands
        self.steps = steps
        self.seconds = seconds
    }

    mutating func recordStep(seconds: Double, movement: Vector2, dash: Bool, overdrive: Bool) {
        guard !exhausted else { return }
        steps += 1
        self.seconds += seconds
        guard checkLimits() else { return }
        let tick = BattleCheckpointTick(seconds: seconds, movement: movement, dash: dash, overdrive: overdrive, count: 1)
        if !tick.hasAction, let pending = pendingTick, pending.count < Int(UInt16.max),
           pending.movement.x.bitPattern == tick.movement.x.bitPattern,
           pending.movement.y.bitPattern == tick.movement.y.bitPattern,
           pending.seconds == tick.seconds, !pending.hasAction {
            pendingTick?.count += 1
        } else {
            flushTick()
            pendingTick = tick
        }
    }

    mutating func recordCommand(_ command: BattleCheckpointCommand) {
        guard !exhausted else { return }
        flushTick()
        timeline.append(BattleCheckpointTag.command.rawValue)
        commands.append(command)
        _ = checkLimits()
    }

    // Rendering may update these many times between simulation steps. Only the values consumed by the
    // simulation, and those present when a checkpoint is taken, need to be recorded.
    mutating func capturePresentation(viewport liveViewport: PrototypeOverdriveViewport?,
                                      docks liveDocks: [MountSlot: TriangleDockOffsets], reducedMotion liveReducedMotion: Bool) {
        guard !exhausted else { return }
        if viewport != liveViewport {
            flushTick()
            viewport = liveViewport
            timeline.append((liveViewport == nil ? BattleCheckpointTag.clearViewport : .viewport).rawValue)
            if let liveViewport {
                timeline.appendPoint(liveViewport.center)
                timeline.appendPoint(liveViewport.halfExtent)
            }
        }
        if docks != liveDocks {
            flushTick()
            for (index, slot) in MountSlot.allCases.enumerated() where docks[slot] != liveDocks[slot] {
                let liveDock = liveDocks[slot]
                timeline.append((liveDock == nil ? BattleCheckpointTag.clearDock : .dock).rawValue)
                timeline.append(UInt8(index))
                if let liveDock {
                    timeline.appendPoint(liveDock.primary)
                    timeline.append(liveDock.secondary == nil ? 0 : 1)
                    if let second = liveDock.secondary { timeline.appendPoint(second) }
                }
            }
            docks = liveDocks
        }
        if reducedMotion != liveReducedMotion {
            flushTick()
            reducedMotion = liveReducedMotion
            timeline.append(BattleCheckpointTag.motion.rawValue)
            timeline.append(reducedMotion ? 1 : 0)
        }
        _ = checkLimits()
    }

    mutating func checkpoint(elapsed: Double, level: Int, signature: UInt64) -> BattleCheckpoint? {
        flushTick()
        guard checkLimits() else { return nil }
        return BattleCheckpoint(runID: runID, setup: setup, elapsed: elapsed, level: level,
                                version: BattleCheckpoint.formatVersion, signature: signature,
                                timeline: timeline, commands: commands)
    }

    /// The resumed writer starts with the presentation inputs already present at the end of replay.
    mutating func rebasePresentation(viewport: PrototypeOverdriveViewport?,
                                     docks: [MountSlot: TriangleDockOffsets], reducedMotion: Bool) {
        self.viewport = viewport
        self.docks = docks
        self.reducedMotion = reducedMotion
    }

    private mutating func flushTick() {
        pendingTick?.encode(to: &timeline)
        pendingTick = nil
    }

    private mutating func checkLimits() -> Bool {
        guard !exhausted, steps <= BattleCheckpoint.maxSteps, seconds <= BattleCheckpoint.maxSeconds + 1e-6,
              commands.count <= BattleCheckpoint.maxCommands, timeline.count <= BattleCheckpoint.maxTimelineBytes else {
            exhausted = true
            timeline.removeAll()
            commands.removeAll()
            pendingTick = nil
            return false
        }
        return true
    }
}

private extension Data {
    mutating func appendLittleEndian<Value: FixedWidthInteger>(_ value: Value) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func appendDouble(_ value: Double) { appendLittleEndian(value.bitPattern) }

    mutating func appendPoint(_ point: Vector2) {
        appendDouble(point.x)
        appendDouble(point.y)
    }
}

private struct BattleCheckpointReader {
    let data: UnsafeRawBufferPointer
    private var index = 0
    var isAtEnd: Bool { index == data.count }

    init(data: UnsafeRawBufferPointer) { self.data = data }

    mutating func number<Value: FixedWidthInteger>(_ type: Value.Type) throws -> Value {
        let size = MemoryLayout<Value>.size
        guard data.count - index >= size else { throw BattleCheckpoint.RestoreError.invalidData }
        let value = data.loadUnaligned(fromByteOffset: index, as: type)
        index += size
        return Value(littleEndian: value)
    }

    mutating func byte() throws -> UInt8 { try number(UInt8.self) }

    mutating func double() throws -> Double {
        let value = Double(bitPattern: try number(UInt64.self))
        guard value.isFinite else { throw BattleCheckpoint.RestoreError.invalidData }
        return value
    }

    mutating func point() throws -> Vector2 { try .init(x: double(), y: double()) }

    mutating func flag() throws -> Bool {
        let value = try byte()
        guard value < 2 else { throw BattleCheckpoint.RestoreError.invalidData }
        return value == 1
    }

    mutating func slot() throws -> MountSlot {
        let position = Int(try byte())
        guard MountSlot.allCases.indices.contains(position) else { throw BattleCheckpoint.RestoreError.invalidData }
        return MountSlot.allCases[position]
    }

    mutating func tick() throws -> BattleCheckpointTick {
        let flags = try byte()
        guard flags < 16 else { throw BattleCheckpoint.RestoreError.invalidData }
        let count = Int(try number(UInt16.self))
        let seconds = flags & 4 == 0 ? BattleCheckpointTick.fixedDuration : try double()
        let movement = flags & 8 == 0 ? .zero : try point()
        guard seconds > 0, seconds <= 1 else { throw BattleCheckpoint.RestoreError.invalidData }
        return BattleCheckpointTick(seconds: seconds, movement: movement, dash: flags & 1 != 0,
                                    overdrive: flags & 2 != 0, count: count)
    }
}

private extension PermanentBonuses {
    var isValidForCheckpoint: Bool {
        let values = [maxHealth, damage, armor, regeneration, moveSpeed, cooldownReduction, area, duration,
                      pickupRadius, experience, luck, scrap, criticalChance, overdriveStart, overdriveCharge]
        return values.allSatisfy { (0...1_000).contains($0) } &&
            [rerolls, banishes, revives].allSatisfy { (0...100).contains($0) } && cooldownReduction < 1
    }
}

/// Stable across processes. Swift's Hasher is deliberately randomized and unsuitable for replay verification.
struct BattleCheckpointSignature {
    private(set) var value: UInt64 = 14_695_981_039_346_656_037

    mutating func add(_ bits: UInt64) { value = (value ^ bits) &* 1_099_511_628_211 }
    mutating func add(_ value: Int) { add(UInt64(bitPattern: Int64(value))) }
    mutating func add(_ value: Double) { add(value == 0 ? UInt64(0) : value.bitPattern) }
    mutating func add(_ value: String) {
        add(value.utf8.count)
        for byte in value.utf8 { add(UInt64(byte)) }
    }

    mutating func add(_ value: Vector2) {
        add(value.x)
        add(value.y)
    }
}
