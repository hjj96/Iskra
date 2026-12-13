struct EaterFeeding {
    private struct Target {
        let id: Int
        var index: Int
    }

    private var nextScan = 0.0
    private var target: Target?

    mutating func clearTarget() { target = nil }

    mutating func crystalIndex(at time: Double, near position: BattlePoint, in loot: [Loot]) -> Int? {
        if time + 1e-8 >= nextScan {
            nextScan = time + 0.5
            target = nil
            var nearestSquared = 330.0 * 330.0
            for (index, crystal) in loot.enumerated() where crystal.kind == .experience && !crystal.pulled {
                let offset = crystal.position - position
                let distanceSquared = offset.dot(offset)
                if distanceSquared < nearestSquared {
                    nearestSquared = distanceSquared
                    target = Target(id: crystal.id, index: index)
                }
            }
        }
        guard var target else { return nil }
        if !loot.indices.contains(target.index) || loot[target.index].id != target.id {
            guard let index = loot.firstIndex(where: { $0.id == target.id }) else {
                clearTarget()
                return nil
            }
            target.index = index
            self.target = target
        }
        guard !loot[target.index].pulled else {
            clearTarget()
            return nil
        }
        return target.index
    }
}
