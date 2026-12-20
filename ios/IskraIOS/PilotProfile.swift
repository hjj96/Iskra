import Combine
import Foundation
import IskraCore

@MainActor
final class PilotProfile: ObservableObject {
    @Published private(set) var progress: PilotProgress
    @Published private(set) var isSavingAvailable: Bool

    private let defaults: UserDefaults
    // Keep the storage key across schema versions so updates retain the existing profile.
    private static let key = "iskra.ios.profile.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let state = Self.load(from: defaults)
        progress = state.progress ?? PilotProgress()
        isSavingAvailable = state.canWrite
    }

    func discoverEvolutions(_ items: Set<EvolutionEntry>) {
        update { $0.discoverEvolutions(items) }
    }

    func recordDaily(_ result: BattleResult, invitation: SharedSortie) {
        update { $0.recordDaily(result, invitation: invitation) }
    }

    func selectMap(_ id: MapID) {
        update { $0.selectMap(id) }
    }

    func selectRobot(_ id: RobotID) {
        update { $0.selectRobot(id) }
    }

    func record(_ result: BattleResult, runID: UUID) {
        update { $0.record(result, runID: runID) }
    }

    @discardableResult
    func recordOperation(_ result: OperationResult, runID: UUID) -> OperationSettlement? {
        var settlement: OperationSettlement?
        let didCommit = update(requiresSaving: true) {
            settlement = $0.recordOperation(result, runID: runID)
            return settlement != nil
        }
        return didCommit ? settlement : nil
    }

    @discardableResult
    func recordSupplementalExpedition(_ result: BattleResult, runID: UUID) -> SupplementalExpeditionSettlement? {
        var settlement: SupplementalExpeditionSettlement?
        let didCommit = update(requiresSaving: true) {
            settlement = $0.recordSupplementalExpedition(result, runID: runID)
            return settlement != nil
        }
        return didCommit ? settlement : nil
    }

    @discardableResult
    func discoverEditions(_ finds: [CampaignEditionFind]) -> Bool {
        if finds.contains(where: { !progress.discoveredEditionKeys.contains($0.collectionKey) }) {
            update(requiresSaving: true) { $0.discoverEditions(finds) }
        }
        return isSavingAvailable && finds.allSatisfy { progress.discoveredEditionKeys.contains($0.collectionKey) }
    }

    func recordEncounters(_ discovery: EncounterObservation) {
        update(requiresSaving: true) { $0.recordEncounters(discovery) }
    }

    func discoverHammerDrive() {
        update { progress in
            guard !progress.hasHammerDrive else { return false }
            _ = progress.discoverHammerDrive()
            return true
        }
    }

    func discoverSnakeDrive() {
        update { $0.discoverSnakeDrive() }
    }

    func discoverSpiderDrive() {
        update { $0.discoverSpiderDrive() }
    }

    @discardableResult
    func recordPrototypeMilestones(_ milestones: Set<PrototypeMilestone>) -> Bool {
        guard !milestones.isSubset(of: progress.prototypeMilestones) else { return false }
        return update(requiresSaving: true) { $0.recordPrototypeMilestones(milestones) }
    }

    @discardableResult
    func discoverChassisAssemblies(_ keys: Set<String>) -> Bool {
        guard !keys.isSubset(of: progress.discoveredChassisAssemblies) else { return false }
        return update(requiresSaving: true) { $0.discoverChassisAssemblies(keys) }
    }

    var workshopBlueprint: RobotLoadout? { progress.workshopBlueprint }
    var workshopChassis: ChassisBuild? { progress.workshopChassis }
    var workshopRobot: RobotID { progress.workshopRobot }
    var savedWorkshopBuilds: [WorkshopBlueprint] { progress.savedWorkshopBuilds }
    var lastCombatBuild: LastCombatBuild? { progress.lastCombatBuild }

    @discardableResult
    func saveBlueprint(_ blueprint: RobotLoadout) -> Bool {
        update(requiresSaving: true) { $0.saveBlueprint(blueprint) }
        return isSavingAvailable && progress.workshopBlueprint == blueprint
    }

    @discardableResult
    func saveBlueprint(_ blueprint: RobotLoadout, chassis: ChassisBuild, robot: RobotID? = nil) -> Bool {
        update(requiresSaving: true) { $0.saveBlueprint(blueprint, chassis: chassis, robot: robot) }
        return isSavingAvailable && progress.workshopBlueprint == blueprint && progress.workshopChassis == chassis
            && (robot == nil || progress.workshopRobot == robot)
    }

    @discardableResult
    func saveWorkshopBuild(_ blueprint: WorkshopBlueprint, replacingExisting: Bool = true) -> Bool {
        update(requiresSaving: true) { $0.saveWorkshopBuild(blueprint, replacingExisting: replacingExisting) }
        return isSavingAvailable && progress.savedWorkshopBuilds.contains(blueprint)
    }

    @discardableResult
    func saveRunBuildToWorkshop(_ blueprint: WorkshopBlueprint) -> Bool {
        saveWorkshopBuild(blueprint, replacingExisting: false)
    }

    @discardableResult
    func removeWorkshopBuild(id: UUID) -> Bool {
        update(requiresSaving: true) { $0.removeWorkshopBuild(id: id) }
    }

    @discardableResult
    func buy(_ id: PermanentUpgradeID) -> Bool {
        update(requiresSaving: true) { $0.buy(id) }
    }

    @discardableResult
    func refundPermanentUpgrades() -> Bool {
        update(requiresSaving: true) { $0.refundPermanentUpgrades() }
    }

    @discardableResult
    private func update(requiresSaving: Bool = false, _ change: (inout PilotProgress) -> Bool) -> Bool {
        // MainActor serializes the read, mutation, and write across scenes.
        // Always start from the latest profile so one scene cannot overwrite another scene's progress.
        let state = Self.load(from: defaults)
        let current = state.progress ?? progress
        var updated = current
        var canWrite = state.canWrite
        var didChange = (canWrite || !requiresSaving) && change(&updated)
        if didChange, canWrite {
            if let data = try? JSONEncoder().encode(updated) {
                defaults.set(data, forKey: Self.key)
            } else {
                canWrite = false
                if requiresSaving {
                    updated = current
                    didChange = false
                }
            }
        }
        if progress != updated { progress = updated }
        if isSavingAvailable != canWrite { isSavingAvailable = canWrite }
        return didChange
    }

    private static func load(from defaults: UserDefaults) -> (progress: PilotProgress?, canWrite: Bool) {
        guard let stored = defaults.object(forKey: key) else { return (PilotProgress(), true) }
        guard let data = stored as? Data, let saved = try? JSONDecoder().decode(PilotProgress.self, from: data) else {
            // Preserve a damaged or newer save byte-for-byte. This session may still be played in memory.
            return (nil, false)
        }
        return (saved, true)
    }
}
