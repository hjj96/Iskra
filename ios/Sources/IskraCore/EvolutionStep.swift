/// A read-only recipe for a single offer. The selected attachment is the
/// unit of progression, even when both hands hold weapons of the same type.
public struct EvolutionStep: Equatable, Sendable {
    public let slot: MountSlot
    public let weapon: WeaponID
    public let level: Int
    public let requiredLevel: Int
    public let catalyst: ChassisPart
    public let rank: Int
    public let requiredRank: Int
    public let plan: EvolutionID?
    public let hasTrophy: Bool
    public let suppliesPart: Bool

    public var needsWeapon: Bool { level < requiredLevel }
    public var needsPart: Bool { rank < requiredRank }
    public var assembled: Bool { !needsWeapon && !needsPart }
    public var opensEvolution: Bool { assembled && hasTrophy }
}

public extension ArmoryChoicePreview {
    func evolutionStep(in snapshot: BattleSnapshot) -> EvolutionStep? {
        guard let loadout = snapshot.loadout, let chassis = snapshot.chassis else { return nil }
        return evolutionStep(chassis:chassis,loadout:loadout,guide:snapshot.evolutionGuide,
                             progression:DevelopmentProgress(snapshot:snapshot).armoryProgression,
                             plans:snapshot.mountEvolutionPlans,trophies:snapshot.goldTrophies,
                             banished:snapshot.banishedArmoryChoiceKeys)
    }

    /// Keep a declared plan on its physical mount. Otherwise prefer the
    /// nearest unfinished recipe that the current offer can advance.
    func evolutionStep(chassis: ChassisBuild, loadout: RobotLoadout, guide: EvolutionGuide?,
                       progression: ArmoryProgression, plans: [MountSlot:EvolutionID] = [:],
                       trophies: Int = 0, banished: Set<String> = []) -> EvolutionStep? {
        if choice.isEvolution { return nil }
        let candidates: [EquippedWeapon]
        if let weapon, weapon.evolution == nil {
            if let previousWeapon {
                guard loadout[weapon.slot] == previousWeapon,previousWeapon.evolution == nil,
                      weapon.level > previousWeapon.level else { return nil }
            } else if loadout[weapon.slot] != nil { return nil }
            candidates = [weapon]
        } else if let part = choice.chassisPart, let previousModule, chassis[part] == previousModule,
                  choice.level > previousModule.rank, previousModule.rank < Armory.catalystRank {
            candidates = loadout.weapons.filter { $0.evolution == nil }
        } else { return nil }

        var best: EvolutionStep?
        var priority = -1
        for mount in candidates {
            let id = mount.weapon
            guard let recipe = ProgressionMap.weapon(id).recipe(progression:progression),
                  !recipe.evolutions.isEmpty, mount.level <= recipe.weaponLevel else { continue }
            if mount.level < recipe.weaponLevel && banished.contains(ArmoryChoice(kind:.rankUp(id),level:0).banishKey) {
                continue
            }
            // Meeting any one catalyst is sufficient. Do not prescribe an
            // additional branch once an alternative is already present.
            let supplied = choice.chassisPart
            if let part = supplied {
                guard recipe.catalysts.contains(part),
                      !recipe.catalysts.contains(where:{ chassis[$0].rank >= recipe.catalystRank }) else { continue }
            }
            let alternatives = recipe.catalysts.filter { item in
                chassis[item].rank >= recipe.catalystRank ||
                    !banished.contains(ArmoryChoice(kind:.module(item),level:0).banishKey)
            }
            guard let part = supplied ?? alternatives.max(by:{ chassis[$0].rank < chassis[$1].rank }),
                  alternatives.contains(part) else { continue }
            let nextRank = supplied == nil ? chassis[part].rank : choice.level
            let planned = plans[mount.slot].flatMap { recipe.evolutions.contains($0) ? $0 : nil }
            let step = EvolutionStep(slot:mount.slot,weapon:id,level:mount.level,requiredLevel:recipe.weaponLevel,
                                     catalyst:part,rank:min(nextRank,recipe.catalystRank),
                                     requiredRank:recipe.catalystRank,plan:planned,hasTrophy:trophies>0,
                                     suppliesPart:supplied != nil)
            let score = (step.opensEvolution ? 128:0) + (step.assembled ? 64:0)
                + (planned != nil ? 32:0) + (guide?.weapon == id ? 14:0) + mount.level
            if score > priority {
                priority = score
                best = step
            }
        }
        return best
    }
}
