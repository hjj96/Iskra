enum LevelChoices {
    enum Category: Equatable {
        case rank, module, equip, fallback

        init(_ choice: ArmoryChoice) {
            self = switch choice.kind {
            case .rankUp: .rank
            case .module: .module
            case .equip: .equip
            case .branch, .upgrade, .expeditionFiller, .evolve: .fallback
            }
        }
    }

    struct Candidate {
        let choice: ArmoryChoice
        let weight: Int
        var category: Category { Category(choice) }
    }

    static func fourthCardChance(luck: Double) -> Double {
        max(0, min(0.7, 0.08 + (luck - 1) * 0.6))
    }

    static func roll(pool: [Candidate], fallback: [ArmoryChoice], campaign: Bool, equippedCount: Int, luck: Double,
                     target: ArmoryChoice?, forceTarget: Bool, random: () -> Double) -> [ArmoryChoice] {
        let count = random() < fourthCardChance(luck: luck) ? 4 : 3
        var remaining = pool
        var chosen: [Candidate] = []
        if campaign {
            let categories: [Category] = equippedCount < 3 ? [.rank, .module, .equip] : [.rank, .module]
            for category in categories {
                let matching = remaining.indices.filter { remaining[$0].category == category }
                if let index = weightedIndex(in: remaining, among: matching, random: random) {
                    chosen.append(remaining.remove(at: index))
                }
            }
        }
        while chosen.count < count, !remaining.isEmpty {
            guard let index = weightedIndex(in: remaining, among: Array(remaining.indices), random: random) else { break }
            chosen.append(remaining.remove(at: index))
        }

        if !chosen.isEmpty {
            let hasModule = chosen.contains { $0.category == .module }
            let hasWeapon = chosen.contains { $0.category != .module }
            if !hasModule || !hasWeapon,
               let alternate = remaining.firstIndex(where: { ($0.category == .module) == !hasModule }) {
                chosen[chosen.count - 1] = remaining.remove(at: alternate)
            }
        }

        if forceTarget, let target, !chosen.contains(where: { $0.choice == target }),
           let candidate = pool.first(where: { $0.choice == target }) {
            let category = candidate.category
            if let replacement = chosen.firstIndex(where: { $0.category == category })
                ?? chosen.firstIndex(where: { ($0.category == .module) == (category == .module) }) {
                chosen[replacement] = candidate
            }
        }

        var choices = chosen.map(\.choice)
        if choices.count < 3 {
            let fillers = shuffled(fallback, random: random)
            choices += fillers.prefix(3 - choices.count)
        }
        return campaign ? shuffled(choices, random: random) : choices
    }

    private static func weightedIndex(in pool: [Candidate], among indices: [Int], random: () -> Double) -> Int? {
        guard let first = indices.first else { return nil }
        let total = indices.reduce(0) { $0 + pool[$1].weight }
        var draw = CampaignWaves.unit(random()) * Double(total)
        for index in indices {
            draw -= Double(pool[index].weight)
            if draw <= 0 { return index }
        }
        return first
    }

    private static func shuffled<T>(_ items: [T], random: () -> Double) -> [T] {
        var items = items
        guard items.count > 1 else { return items }
        for index in stride(from: items.count - 1, through: 1, by: -1) {
            let other = CampaignWaves.integer(in: 0...index, roll: random())
            items.swapAt(index, other)
        }
        return items
    }
}
