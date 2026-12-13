public enum PrototypeMilestone: String, Codable, Hashable, CaseIterable, Sendable {
    case reachedAssault = "form3"
    case survivedTenMinutes = "survive10"
    case evolvedWeapon = "evolve1"
    case defeatedSwarmCore = "win"

    public var robot: RobotID {
        switch self {
        case .reachedAssault: .razryad
        case .survivedTenMinutes: .goliath
        case .evolvedWeapon: .pepel
        case .defeatedSwarmCore: .omega
        }
    }

    var scrapReward: Int { robot.prototype.unlock?.scrapReward ?? 0 }

    public static func observed(in snapshot: BattleSnapshot) -> Set<Self> {
        guard !snapshot.isPractice, snapshot.operation == nil, snapshot.supplementalExpedition == nil else { return [] }
        return observed(form: snapshot.chassisAssembly?.displayForm ?? snapshot.chassis?.form, elapsed: snapshot.hud.elapsed,
                        loadout: snapshot.loadout, result: snapshot.result)
    }

    static func observed(form: ChassisForm?, elapsed: Double, loadout: RobotLoadout?, result: BattleResult?) -> Set<Self> {
        if let result, result.isPractice || result.operation != nil || result.supplementalExpedition != nil { return [] }
        var earned: Set<Self> = []
        if let form, form.rawValue >= ChassisForm.assault.rawValue { earned.insert(.reachedAssault) }
        if elapsed.isFinite, elapsed >= 600 { earned.insert(.survivedTenMinutes) }
        if loadout?.weapons.contains(where: { $0.evolution != nil }) == true { earned.insert(.evolvedWeapon) }
        if let result, result.isVictory, result.map == .hive {
            let bosses = result.map.data.bosses
            if bosses.last == .core, result.bossesDefeated == bosses.count { earned.insert(.defeatedSwarmCore) }
        }
        return earned
    }
}
