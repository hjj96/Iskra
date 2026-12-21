/// Eligibility, unlocks and bans have already been applied by the offer
/// director. A constant number of draws keeps a shared sortie reproducible.
/// The first transformation can now be any of the five physical systems.
enum SortieOpening {
    static func draw(parts: [ArmoryChoice], recommended: [ArmoryChoice],
                     previous: [ArmoryChoice], random: inout BattleRandom) -> [ArmoryChoice] {
        let seen = Set(previous.map(\.id))
        var result = [ArmoryChoice]()
        var remaining = parts
        func take(_ candidates: [ArmoryChoice]) {
            let unseen = candidates.filter { !seen.contains($0.id) }
            let eligible = unseen.isEmpty ? candidates : unseen
            let pick = eligible[Int(random.next() * Double(eligible.count))]
            result.append(pick)
            remaining.removeAll { $0.id == pick.id }
        }
        let targets = remaining.filter { recommended.contains($0) }
        if !targets.isEmpty { take(targets) }
        while !remaining.isEmpty && result.count < 3 { take(remaining) }
        return result
    }
}
