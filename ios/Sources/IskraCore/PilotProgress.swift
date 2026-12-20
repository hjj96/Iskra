import Foundation

/// Durable profile. Each finished native run contributes its rewards at most once.
public struct PilotProgress: Codable, Equatable, Sendable {
    public private(set) var scrap = 0
    public private(set) var runs = 0
    public private(set) var workshopBlueprint: RobotLoadout?
    public private(set) var workshopChassis: ChassisBuild?
    public private(set) var workshopRobot: RobotID = .iskra
    public private(set) var savedWorkshopBuilds: [WorkshopBlueprint] = []
    public private(set) var quickSortieBestTime: Double?
    public private(set) var lastCombatBuild: LastCombatBuild?
    public private(set) var discoveredEditionKeys: Set<String> = []
    public private(set) var discoveredChassisAssemblies: Set<String> = []
    public private(set) var hasHammerDrive = false
    public private(set) var hasSnakeDrive = false
    public private(set) var hasSpiderDrive = false
    public private(set) var hasRelayOperatorAchievement = false
    public private(set) var evolutionCollection = Set<EvolutionEntry>()
    public private(set) var dailyResults = [DailySortieRecord]()

    @discardableResult
    public mutating func discoverEvolutions(_ found: Set<EvolutionEntry>) -> Bool {
        guard !found.isSubset(of:evolutionCollection) else { return false }
        evolutionCollection.formUnion(found)
        return true
    }

    /// Daily records never change the normal economy or consume a suspended campaign slot.
    @discardableResult
    public mutating func recordDaily(_ result: BattleResult, invitation: SharedSortie) -> Bool {
        guard let score = DailySortieRecord(invitation:invitation,result:result) else { return false }
        if let prior = dailyResults.first(where: { $0.day == score.day }), !score.beats(prior) { return false }
        let previous = dailyResults
        dailyResults.removeAll { $0.day == score.day }
        dailyResults.append(score)
        dailyResults.sort { $0.day > $1.day }
        dailyResults = Array(dailyResults.prefix(14))
        return dailyResults != previous
    }

    private static let schemaVersion = 2
    private static let foundryWardenReward = 220
    private var selectedMapKey = MapID.rust.rawValue
    private var selectedRobotKey = RobotID.iskra.rawValue
    private var bestByMap: [String: Int] = [:]
    private var clearedMaps: Set<String> = []
    private var campaignMastery: [String: Set<String>] = [:]
    private var recordedRuns: Set<UUID> = []
    private var operationRecords: [String: OperationRecord] = [:]
    private var recordedOperations: Set<UUID> = []
    private var supplementalExpeditionRecords: [String: SupplementalExpeditionRecord] = [:]
    private var recordedSupplementalExpeditions: Set<UUID> = []
    private var permanentUpgradeRanks: [String: Int] = [:]
    private var prototypeAchievementIDs: Set<String> = []
    private var encounterNotebook: [String: EncounterNotebookRecord] = [:]
    private var combatNotebookAchievementIDs: Set<String> = []
    private var sectorPlayRecords: [String: SectorPlayRecord] = [:]

    public init() {}

    public var selectedMap: MapID {
        guard let map = MapID(rawValue: selectedMapKey), isUnlocked(map) else { return .rust }
        return map
    }

    public var selectedRobot: RobotID {
        guard let robot = RobotID(rawValue: selectedRobotKey), isUnlocked(robot) else { return .iskra }
        return robot
    }

    public var prototypeMilestones: Set<PrototypeMilestone> {
        Set(prototypeAchievementIDs.compactMap(PrototypeMilestone.init(rawValue:)))
    }

    public var permanentUpgrades: [PermanentUpgradeID: Int] {
        Dictionary(uniqueKeysWithValues: PermanentUpgradeID.allCases.compactMap { id in
            permanentUpgradeRanks[id.rawValue].map { (id, $0) }
        })
    }

    public var permanentBonuses: PermanentBonuses {
        PermanentBonuses(upgrades: permanentUpgrades)
    }

    public var spentOnPermanentUpgrades: Int {
        permanentUpgrades.reduce(0) { total, upgrade in
            let definition = upgrade.key.data
            let paid = (0..<upgrade.value).reduce(0) { $0 + (definition.cost(at: $1) ?? 0) }
            return total + paid
        }
    }

    public func upgradeRank(_ id: PermanentUpgradeID) -> Int {
        permanentUpgradeRanks[id.rawValue, default: 0]
    }

    public func canBuy(_ id: PermanentUpgradeID) -> Bool {
        guard let cost = id.data.cost(at: upgradeRank(id)) else { return false }
        return scrap >= cost
    }

    @discardableResult
    public mutating func buy(_ id: PermanentUpgradeID) -> Bool {
        let rank = upgradeRank(id)
        guard let cost = id.data.cost(at: rank), scrap >= cost else { return false }
        scrap -= cost
        permanentUpgradeRanks[id.rawValue] = rank + 1
        return true
    }

    @discardableResult
    public mutating func refundPermanentUpgrades() -> Bool {
        let spent = spentOnPermanentUpgrades
        guard spent > 0, spent <= Int.max - scrap else { return false }
        scrap += spent
        for id in PermanentUpgradeID.allCases { permanentUpgradeRanks[id.rawValue] = nil }
        return true
    }

    @discardableResult
    public mutating func saveBlueprint(_ blueprint: RobotLoadout) -> Bool {
        guard workshopBlueprint != blueprint else { return false }
        workshopBlueprint = blueprint
        return true
    }

    @discardableResult
    public mutating func saveBlueprint(_ blueprint: RobotLoadout, chassis: ChassisBuild, robot: RobotID? = nil) -> Bool {
        let base = robot ?? workshopRobot
        guard workshopBlueprint != blueprint || workshopChassis != chassis || workshopRobot != base else { return false }
        workshopBlueprint = blueprint
        workshopChassis = chassis
        workshopRobot = base
        return true
    }

    @discardableResult
    public mutating func saveWorkshopBuild(_ blueprint: WorkshopBlueprint, replacingExisting: Bool = true) -> Bool {
        if let index = savedWorkshopBuilds.firstIndex(where: { $0.id == blueprint.id }) {
            guard replacingExisting, savedWorkshopBuilds[index] != blueprint else { return false }
            savedWorkshopBuilds[index] = blueprint
        } else {
            savedWorkshopBuilds.insert(blueprint, at: 0)
        }
        return true
    }

    @discardableResult
    public mutating func removeWorkshopBuild(id: UUID) -> Bool {
        guard let index = savedWorkshopBuilds.firstIndex(where: { $0.id == id }) else { return false }
        savedWorkshopBuilds.remove(at: index)
        return true
    }

    @discardableResult
    public mutating func discoverEditions(_ finds: [CampaignEditionFind]) -> Bool {
        let previousCount = discoveredEditionKeys.count
        discoveredEditionKeys.formUnion(finds.map(\.collectionKey))
        return discoveredEditionKeys.count != previousCount
    }

    @discardableResult
    public mutating func discoverChassisAssemblies(_ keys: Set<String>) -> Bool {
        let previousCount = discoveredChassisAssemblies.count
        discoveredChassisAssemblies.formUnion(keys)
        return discoveredChassisAssemblies.count != previousCount
    }

    @discardableResult
    public mutating func discoverHammerDrive() -> Bool {
        guard !hasHammerDrive else { return false }
        hasHammerDrive = true
        return true
    }

    @discardableResult
    public mutating func discoverSnakeDrive() -> Bool {
        guard !hasSnakeDrive else { return false }
        hasSnakeDrive = true
        return true
    }

    @discardableResult
    public mutating func discoverSpiderDrive() -> Bool {
        guard !hasSpiderDrive else { return false }
        hasSpiderDrive = true
        return true
    }

    @discardableResult
    public mutating func recordPrototypeMilestones(_ milestones: Set<PrototypeMilestone>) -> Bool {
        let previousCount = prototypeAchievementIDs.count
        for milestone in milestones where prototypeAchievementIDs.insert(milestone.rawValue).inserted {
            scrap += min(milestone.scrapReward, Int.max - scrap)
        }
        return prototypeAchievementIDs.count != previousCount
    }

    public func bestBosses(on map: MapID) -> Int {
        let bossCount = map.data.bosses.count
        guard bossCount > 0 else { return 0 }
        if clearedMaps.contains(map.rawValue) { return bossCount }
        return min(bestByMap[map.rawValue, default: 0], bossCount - 1)
    }

    public func completedRobots(on map: MapID) -> Set<RobotID> {
        guard MapID.campaignCases.contains(map), clearedMaps.contains(map.rawValue) else { return [] }
        return Set(campaignMastery[map.rawValue, default: []].compactMap(RobotID.init(rawValue:)))
    }

    public func sectorRecord(on map: MapID) -> SectorPlayRecord {
        sectorPlayRecords[map.rawValue] ?? SectorPlayRecord()
    }

    public func seenEnemies(in source: EncounterSource? = nil) -> Set<EnemyKind> {
        if let source {
            return Set((encounterNotebook[source.storageKey]?.enemies ?? []).compactMap(EnemyKind.init(rawValue:)))
        }
        return Set(encounterNotebook.values.flatMap(\.enemies).compactMap(EnemyKind.init(rawValue:)))
    }

    public func seenEnemyVariants(in source: EncounterSource? = nil) -> Set<EnemyVariant> {
        if let source {
            return Set((encounterNotebook[source.storageKey]?.variants ?? []).compactMap(EnemyVariant.init(rawValue:)))
        }
        return Set(encounterNotebook.values.flatMap(\.variants).compactMap(EnemyVariant.init(rawValue:)))
    }

    private var combatRecords: [EncounterNotebookRecord] {
        let sources = MapID.campaignCases.map(EncounterSource.campaign) + [.quickSortie]
        return sources.compactMap { encounterNotebook[$0.storageKey] }
    }

    public var discoveredStatusReactions: Set<StatusReaction> {
        Set(combatRecords.flatMap(\.reactions).compactMap(StatusReaction.init(rawValue:)))
    }

    public var discoveredWeaponLinks: Set<WeaponLink> {
        Set(combatRecords.flatMap(\.links).compactMap(WeaponLink.init(rawValue:)))
    }

    public var discoveredEvolutions: Set<EvolutionID> {
        Set(combatRecords.flatMap(\.evolutions).compactMap(EvolutionID.init(rawValue:)))
    }

    public var combatNotebookAchievements: Set<CombatNotebookAchievement> {
        Set(combatNotebookAchievementIDs.compactMap(CombatNotebookAchievement.init(rawValue:)))
    }

    public func bossStatus(_ boss: BossID, on map: MapID) -> EncounterBossStatus {
        bossStatus(boss, in: .campaign(map))
    }

    public func bossStatus(_ boss: BossID, in source: EncounterSource) -> EncounterBossStatus {
        guard let index = source.bosses.firstIndex(of: boss) else { return .unknown }
        // Old notebooks combined both routes. Keep their collection intact. A saved
        // quick victory is proof of its full lineup, never of campaign progress.
        if case .campaign(let map) = source, bestBosses(on: map) > index { return .defeated }
        if source == .quickSortie, quickSortieBestTime != nil { return .defeated }
        let encounters = encounterNotebook[source.storageKey]
        if encounters?.defeatedBosses.contains(boss.rawValue) == true { return .defeated }
        return encounters?.bosses.contains(boss.rawValue) == true ? .sighted : .unknown
    }

    @discardableResult
    public mutating func recordEncounters(_ discovery: EncounterObservation) -> Bool {
        switch discovery.source {
        case .campaign(let map): guard isUnlocked(map) else { return false }
        case .quickSortie: break
        case .operation(let operation): guard isOperationUnlocked(operation) else { return false }
        }
        let key = discovery.source.storageKey
        let previous = encounterNotebook[key] ?? EncounterNotebookRecord()
        let earnsWardenReward = discovery.source == .campaign(.orbit) && discovery.defeatedBosses.contains(.warden)
            && !hasFoundryWardenProof
        var next = previous
        next.record(discovery)
        if next != previous { encounterNotebook[key] = next }

        let previousAchievements = combatNotebookAchievementIDs.count
        if discovery.source.tracksCombat {
            for achievement in discovery.achievements where combatNotebookAchievementIDs.insert(achievement.rawValue).inserted {
                scrap += min(achievement.scrapReward, Int.max - scrap)
            }
        }
        if earnsWardenReward { scrap += min(Self.foundryWardenReward, Int.max - scrap) }
        return next != previous || combatNotebookAchievementIDs.count != previousAchievements
    }

    public func isUnlocked(_ map: MapID) -> Bool {
        guard map.data.isImplemented, let index = MapID.campaignCases.firstIndex(of: map) else { return false }
        return MapID.campaignCases.prefix(index).allSatisfy { clearedMaps.contains($0.rawValue) }
    }

    public func isUnlocked(_ robot: RobotID) -> Bool {
        robot.data.isImplemented && meetsPrototypeUnlock(robot)
    }

    public func meetsPrototypeUnlock(_ robot: RobotID) -> Bool {
        switch robot {
        case .iskra: true
        case .osa: bestBosses(on: .rust) >= robot.data.unlockBossCount || hasSupplementalHammerProof
        case .razryad, .goliath, .pepel, .omega:
            robot.prototype.isUnlocked(achievements: prototypeAchievementIDs)
        }
    }

    public func operationUnlockNote(for operation: OperationID) -> String? {
        guard hasRunHistory else {
            return OperationID.beacon.data.unlockNote
        }
        switch operation {
        case .beacon: return nil
        case .intercept: return defeated(.hammer, on: .rust) || hasSupplementalHammerProof ? nil : operation.data.unlockNote
        case .distributor: return hasFoundryWardenProof ? nil : operation.data.unlockNote
        }
    }

    public func isOperationUnlocked(_ operation: OperationID) -> Bool {
        operationUnlockNote(for: operation) == nil
    }

    public func operationRecord(for operation: OperationID) -> OperationRecord {
        operationRecords[operation.rawValue] ?? OperationRecord()
    }

    @discardableResult
    public mutating func recordOperation(_ result: OperationResult, runID: UUID) -> OperationSettlement? {
        guard isOperationUnlocked(result.operation), result.canRecord, !recordedRuns.contains(runID),
              !recordedSupplementalExpeditions.contains(runID),
              recordedOperations.insert(runID).inserted else { return nil }
        var record = operationRecord(for: result.operation)
        let payout = result.isComplete && record.clears == 0 ? OperationID.firstClearReward : 0
        let reward = min(payout, Int.max - scrap)
        record.record(result)
        operationRecords[result.operation.rawValue] = record
        scrap += reward
        return OperationSettlement(reward: reward, record: record)
    }

    public func supplementalExpeditionRecord(for sector: SupplementalSectorID) -> SupplementalExpeditionRecord {
        supplementalExpeditionRecords[sector.rawValue] ?? SupplementalExpeditionRecord()
    }

    public func hasSupplementalBossDefeat(_ boss: BossID, on sector: SupplementalSectorID) -> Bool {
        sector.definition.bossSchedule.contains { $0.id == boss }
            && supplementalExpeditionRecord(for: sector).defeatedBosses.contains(boss)
    }

    var hasSupplementalHammerProof: Bool {
        SupplementalSectorID.allCases.contains { hasSupplementalBossDefeat(.hammer, on: $0) }
    }

    private var hasFoundryWardenProof: Bool {
        bossStatus(.warden, on: .orbit) == .defeated || hasSupplementalBossDefeat(.warden, on: .foundry)
    }

    private var hasRunHistory: Bool {
        runs > 0 || !recordedSupplementalExpeditions.isEmpty
            || MapID.campaignCases.contains { bestBosses(on: $0) > 0 }
    }

    @discardableResult
    public mutating func recordSupplementalExpedition(_ result: BattleResult, runID: UUID) -> SupplementalExpeditionSettlement? {
        guard let expedition = result.supplementalExpedition, !result.isPractice, result.operation == nil,
              [.defeated, .victory, .withdrawn].contains(result.phase), isUnlocked(expedition.id), isUnlocked(result.robot),
              (0..<Double(Int.max)).contains(result.elapsed), result.scrap >= 0, result.level > 0, result.relaysCaptured >= 0,
              result.bossesDefeated == expedition.defeatedBosses.count, result.kills >= result.bossesDefeated,
              result.isVictory == expedition.isComplete else { return nil }
        let defeated = expedition.defeatedBosses
        let lineup = expedition.id.definition.bossSchedule.prefix(defeated.count).map(\.id)
        let isFirstRun = !hasRunHistory
        guard defeated == lineup, !recordedRuns.contains(runID), !recordedOperations.contains(runID),
              recordedSupplementalExpeditions.insert(runID).inserted else { return nil }

        let earnsWardenReward = expedition.id == .foundry && defeated.contains(.warden) && !hasFoundryWardenProof
        let earnsHammerReward = defeated.contains(.hammer) && !hasSupplementalHammerProof
            && !MapID.campaignCases.contains { bossStatus(.hammer, on: $0) == .defeated }
        let hadCoreWin = prototypeMilestones.contains(.defeatedSwarmCore) || bossStatus(.core, on: .hive) == .defeated
            || supplementalExpeditionRecords.values.contains { $0.clears > 0 }
        let previousScrap = scrap
        var record = supplementalExpeditionRecord(for: expedition.id)
        record.record(result, expedition: expedition)
        supplementalExpeditionRecords[expedition.id.rawValue] = record
        scrap += min(result.scrap, Int.max - scrap)
        if isFirstRun { scrap += min(65, Int.max - scrap) }
        if earnsWardenReward { scrap += min(Self.foundryWardenReward, Int.max - scrap) }
        if earnsHammerReward { scrap += min(120, Int.max - scrap) }
        if expedition.isComplete {
            if hadCoreWin {
                prototypeAchievementIDs.insert(PrototypeMilestone.defeatedSwarmCore.rawValue)
            } else {
                recordPrototypeMilestones([.defeatedSwarmCore])
            }
        }
        archiveCombatBuild(from: result, at: .expedition(expedition.id))
        return SupplementalExpeditionSettlement(reward: scrap - previousScrap, record: record)
    }

    private func defeated(_ boss: BossID, on map: MapID) -> Bool {
        guard let index = map.data.bosses.firstIndex(of: boss) else { return false }
        return bestBosses(on: map) > index
    }

    @discardableResult
    public mutating func selectMap(_ id: MapID) -> Bool {
        guard isUnlocked(id), selectedMapKey != id.rawValue else { return false }
        selectedMapKey = id.rawValue
        return true
    }

    @discardableResult
    public mutating func selectRobot(_ id: RobotID) -> Bool {
        guard isUnlocked(id), selectedRobotKey != id.rawValue else { return false }
        selectedRobotKey = id.rawValue
        return true
    }

    @discardableResult
    public mutating func record(_ result: BattleResult, runID: UUID) -> Bool {
        let bossCount = result.scheduledBossCount
        let bossesDefeated = result.bossesDefeated
        guard result.operation == nil, result.supplementalExpedition == nil, !result.isPractice,
              !result.isQuickSortie || result.map == .rust && result.elapsed <= BattleConfiguration.quickSortieDuration + 1e-8,
              [.defeated, .victory, .withdrawn].contains(result.phase),
              isUnlocked(result.map), isUnlocked(result.robot),
              (0...bossCount).contains(bossesDefeated), result.isVictory == (bossesDefeated == bossCount),
              result.elapsed.isFinite, result.elapsed >= 0, result.kills >= bossesDefeated,
              result.scrap >= 0, result.level > 0, result.relaysCaptured >= 0, !recordedOperations.contains(runID),
              !recordedSupplementalExpeditions.contains(runID),
              recordedRuns.insert(runID).inserted else { return false }
        if result.isQuickSortie {
            scrap += min(result.scrap, Int.max - scrap)
            if runs < Int.max { runs += 1 }
            if result.isVictory {
                quickSortieBestTime = min(quickSortieBestTime ?? result.elapsed, BattleConfiguration.quickSortieDuration, result.elapsed)
            }
            archiveCombatBuild(from: result, at: .quickSortie)
            return true
        }
        let earnsWardenReward = result.map == .orbit && result.isVictory && !hasFoundryWardenProof
        let mapKey = result.map.rawValue
        bestByMap[mapKey] = max(bestBosses(on: result.map), bossesDefeated)
        if result.isVictory {
            clearedMaps.insert(mapKey)
            campaignMastery[mapKey, default: []].insert(result.robot.rawValue)
        }
        sectorPlayRecords[mapKey, default: SectorPlayRecord()].record(result)
        scrap += min(result.scrap, Int.max - scrap)
        if earnsWardenReward { scrap += min(Self.foundryWardenReward, Int.max - scrap) }
        if result.relaysCaptured >= 3, !hasRelayOperatorAchievement {
            hasRelayOperatorAchievement = true
            scrap += min(150, Int.max - scrap)
        }
        if runs < Int.max { runs += 1 }
        archiveCombatBuild(from: result, at: .campaign(result.map))
        return true
    }

    public func hasSettledCampaignRun(_ runID: UUID) -> Bool {
        recordedRuns.contains(runID)
    }

    private mutating func archiveCombatBuild(from result: BattleResult, at location: LastCombatBuild.Location) {
        if let build = result.lastCombatBuild, build.location == location, build.robot == result.robot {
            lastCombatBuild = build
            discoverEvolutions(EvolutionEntry.discoveries(chassis:build.chassis,loadout:build.loadout))
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, selectedMap, selectedRobot, scrap, runs, bestByMap, clearedMaps, campaignMastery, recordedRuns
        case permanentUpgrades, workshopBlueprint, workshopChassis, workshopRobot, savedWorkshopBuilds, discoveredEditionKeys, prototypeMilestones
        case lastCombatBuild, discoveredChassisAssemblies, hasHammerDrive, hasSnakeDrive, hasSpiderDrive, quickSortieBestTime
        case operations, recordedOperations, relayOperatorAchievement
        case supplementalExpeditionRecords, recordedSupplementalExpeditions
        case encounterNotebook, combatNotebookAchievements, sectorPlayRecords, evolutionCollection, dailyResults
    }

    private struct SavedValue<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(Value.self)
        }
    }

    public init(from decoder: Decoder) throws {
        let stored = try decoder.container(keyedBy: CodingKeys.self)
        let keys = (try? stored.decode([String].self, forKey: .evolutionCollection)) ?? []
        evolutionCollection = Set(keys.compactMap(EvolutionEntry.init(rawValue:)))
        let records = (try? stored.decode([SavedValue<DailySortieRecord>].self, forKey: .dailyResults)) ?? []
        var dates = Set<Int>()
        dailyResults = Array(records.compactMap(\.value).filter { $0.valid && dates.insert($0.day).inserted }
                                .sorted { $0.day > $1.day }.prefix(14))
        // The original native save had no version field.
        if stored.contains(.schemaVersion) {
            let version = try stored.decode(Int.self, forKey: .schemaVersion)
            guard version == 1 || version == Self.schemaVersion else {
                throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: stored,
                                                       debugDescription: "Unsupported pilot profile version")
            }
        }
        scrap = max(0, (try? stored.decode(Int.self, forKey: .scrap)) ?? 0)
        let best = (try? stored.decode([String: SavedValue<Int>].self, forKey: .bestByMap)) ?? [:]
        bestByMap = best.compactMapValues { $0.value.map { max(0, $0) } }
        let clears = (try? stored.decode([SavedValue<String>].self, forKey: .clearedMaps)) ?? []
        clearedMaps = Set(clears.compactMap(\.value))
        let mastery = (try? stored.decode([String: SavedValue<[SavedValue<String>]>].self, forKey: .campaignMastery)) ?? [:]
        for map in MapID.campaignCases where clearedMaps.contains(map.rawValue) {
            let robots = (mastery[map.rawValue]?.value ?? []).compactMap(\.value).filter { RobotID(rawValue: $0) != nil }
            if !robots.isEmpty { campaignMastery[map.rawValue] = Set(robots) }
        }
        let receipts = (try? stored.decode([SavedValue<UUID>].self, forKey: .recordedRuns)) ?? []
        recordedRuns = Set(receipts.compactMap(\.value))
        runs = max(recordedRuns.count, (try? stored.decode(Int.self, forKey: .runs)) ?? 0)
        let operations = (try? stored.decode([String: SavedValue<OperationRecord>].self, forKey: .operations)) ?? [:]
        operationRecords = operations.compactMapValues(\.value)
        let operationReceipts = (try? stored.decode([SavedValue<UUID>].self, forKey: .recordedOperations)) ?? []
        recordedOperations = Set(operationReceipts.compactMap(\.value))
        let expeditions = (try? stored.decode([String: SavedValue<SupplementalExpeditionRecord>].self,
                                              forKey: .supplementalExpeditionRecords)) ?? [:]
        supplementalExpeditionRecords = expeditions.compactMapValues(\.value)
        let expeditionReceipts = (try? stored.decode([SavedValue<UUID>].self, forKey: .recordedSupplementalExpeditions)) ?? []
        recordedSupplementalExpeditions = Set(expeditionReceipts.compactMap(\.value))
        let ranks = (try? stored.decode([String: SavedValue<Int>].self, forKey: .permanentUpgrades)) ?? [:]
        for (key, savedRank) in ranks {
            guard let rawRank = savedRank.value, rawRank > 0 else { continue }
            permanentUpgradeRanks[key] = PermanentUpgradeID(rawValue: key)?.normalizedRank(rawRank) ?? rawRank
        }
        workshopBlueprint = try? stored.decode(RobotLoadout.self, forKey: .workshopBlueprint)
        workshopChassis = try? stored.decode(ChassisBuild.self, forKey: .workshopChassis)
        workshopRobot = (try? stored.decode(RobotID.self, forKey: .workshopRobot)) ?? .iskra
        let builds = (try? stored.decode([SavedValue<WorkshopBlueprint>].self, forKey: .savedWorkshopBuilds)) ?? []
        if let best = try? stored.decode(Double.self, forKey: .quickSortieBestTime),
           best.isFinite, (0...BattleConfiguration.quickSortieDuration).contains(best) {
            quickSortieBestTime = best
        }
        var savedIDs = Set<UUID>()
        savedWorkshopBuilds = builds.compactMap(\.value).filter { savedIDs.insert($0.id).inserted }
        lastCombatBuild = try? stored.decode(LastCombatBuild.self, forKey: .lastCombatBuild)
        let discoveries = (try? stored.decode([SavedValue<String>].self, forKey: .discoveredEditionKeys)) ?? []
        discoveredEditionKeys = Set(discoveries.compactMap(\.value))
        let assemblies = (try? stored.decode([SavedValue<String>].self, forKey: .discoveredChassisAssemblies)) ?? []
        discoveredChassisAssemblies = Set(assemblies.compactMap(\.value))
        hasHammerDrive = (try? stored.decode(Bool.self, forKey: .hasHammerDrive)) ?? false
        hasSnakeDrive = (try? stored.decode(Bool.self, forKey: .hasSnakeDrive)) ?? false
        hasSpiderDrive = (try? stored.decode(Bool.self, forKey: .hasSpiderDrive)) ?? false
        let notebook = (try? stored.decode([String: SavedValue<EncounterNotebookRecord>].self, forKey: .encounterNotebook)) ?? [:]
        encounterNotebook = notebook.compactMapValues(\.value)
        let combatAchievements = (try? stored.decode([SavedValue<String>].self, forKey: .combatNotebookAchievements)) ?? []
        combatNotebookAchievementIDs = Set(combatAchievements.compactMap(\.value))
        let playRecords = (try? stored.decode([String: SavedValue<SectorPlayRecord>].self, forKey: .sectorPlayRecords)) ?? [:]
        sectorPlayRecords = playRecords.compactMapValues(\.value)
        let milestones = (try? stored.decode([SavedValue<String>].self, forKey: .prototypeMilestones)) ?? []
        prototypeAchievementIDs = Set(milestones.compactMap(\.value))
        hasRelayOperatorAchievement = (try? stored.decode(Bool.self, forKey: .relayOperatorAchievement)) ?? false
        selectedMapKey = (try? stored.decode(String.self, forKey: .selectedMap)) ?? MapID.rust.rawValue
        selectedRobotKey = (try? stored.decode(String.self, forKey: .selectedRobot)) ?? RobotID.iskra.rawValue
        if let map = MapID(rawValue: selectedMapKey), map.data.isImplemented, !isUnlocked(map) {
            selectedMapKey = MapID.rust.rawValue
        }
        if let robot = RobotID(rawValue: selectedRobotKey), robot.data.isImplemented, !isUnlocked(robot) {
            selectedRobotKey = RobotID.iskra.rawValue
        }
    }

    public func encode(to encoder: Encoder) throws {
        var stored = encoder.container(keyedBy: CodingKeys.self)
        try stored.encode(Self.schemaVersion, forKey: .schemaVersion)
        if !evolutionCollection.isEmpty {
            try stored.encode(evolutionCollection.map(\.rawValue).sorted(), forKey: .evolutionCollection)
        }
        if !dailyResults.isEmpty { try stored.encode(dailyResults, forKey: .dailyResults) }
        try stored.encode(selectedMapKey, forKey: .selectedMap)
        try stored.encode(selectedRobotKey, forKey: .selectedRobot)
        try stored.encode(scrap, forKey: .scrap)
        try stored.encode(runs, forKey: .runs)
        try stored.encode(bestByMap, forKey: .bestByMap)
        try stored.encode(clearedMaps.sorted(), forKey: .clearedMaps)
        if !campaignMastery.isEmpty { try stored.encode(campaignMastery.mapValues { $0.sorted() }, forKey: .campaignMastery) }
        try stored.encode(recordedRuns.sorted { $0.uuidString < $1.uuidString }, forKey: .recordedRuns)
        try stored.encode(operationRecords, forKey: .operations)
        try stored.encode(recordedOperations.sorted { $0.uuidString < $1.uuidString }, forKey: .recordedOperations)
        if !supplementalExpeditionRecords.isEmpty {
            try stored.encode(supplementalExpeditionRecords, forKey: .supplementalExpeditionRecords)
        }
        if !recordedSupplementalExpeditions.isEmpty {
            try stored.encode(recordedSupplementalExpeditions.sorted { $0.uuidString < $1.uuidString },
                              forKey: .recordedSupplementalExpeditions)
        }
        try stored.encode(permanentUpgradeRanks, forKey: .permanentUpgrades)
        try stored.encodeIfPresent(workshopBlueprint, forKey: .workshopBlueprint)
        try stored.encodeIfPresent(workshopChassis, forKey: .workshopChassis)
        try stored.encode(workshopRobot, forKey: .workshopRobot)
        try stored.encode(savedWorkshopBuilds, forKey: .savedWorkshopBuilds)
        try stored.encodeIfPresent(quickSortieBestTime, forKey: .quickSortieBestTime)
        try stored.encodeIfPresent(lastCombatBuild, forKey: .lastCombatBuild)
        try stored.encode(discoveredEditionKeys.sorted(), forKey: .discoveredEditionKeys)
        if !discoveredChassisAssemblies.isEmpty {
            try stored.encode(discoveredChassisAssemblies.sorted(), forKey: .discoveredChassisAssemblies)
        }
        if hasHammerDrive { try stored.encode(true, forKey: .hasHammerDrive) }
        if hasSnakeDrive { try stored.encode(true, forKey: .hasSnakeDrive) }
        if hasSpiderDrive { try stored.encode(true, forKey: .hasSpiderDrive) }
        try stored.encode(encounterNotebook, forKey: .encounterNotebook)
        try stored.encode(combatNotebookAchievementIDs.sorted(), forKey: .combatNotebookAchievements)
        try stored.encode(sectorPlayRecords, forKey: .sectorPlayRecords)
        try stored.encode(prototypeAchievementIDs.sorted(), forKey: .prototypeMilestones)
        try stored.encode(hasRelayOperatorAchievement, forKey: .relayOperatorAchievement)
    }
}
