public extension PilotProgress {
    /// The original expedition gate shown in the field guide. A Workshop arena does not use this gate.
    func isUnlocked(_ sector: SupplementalSectorID) -> Bool {
        let unlock = sector.definition.unlock
        if unlock == .swarmCore, prototypeMilestones.contains(.defeatedSwarmCore) { return true }
        return bossStatus(unlock.boss, on: unlock.map) == .defeated
    }

    func supplementalSectorUnlockNote(for sector: SupplementalSectorID) -> String? {
        isUnlocked(sector) ? nil : sector.definition.unlock.requirementText
    }
}
