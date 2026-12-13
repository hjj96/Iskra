public struct SupplementalExpeditionProgress: Equatable, Sendable {
    public let id: SupplementalSectorID
    public let cacheCollected: Bool
    public let beaconReached: Bool
    public let bossesDefeated: Int
    public let activeBoss: SupplementalSectorBossEncounter?
    public let nextBoss: SupplementalSectorBossEncounter?
    public let elapsed: Double
}

public struct SupplementalExpeditionResult: Equatable, Sendable {
    public let id: SupplementalSectorID
    public let cacheCollected: Bool
    public let beaconReached: Bool
    public let defeatedBosses: [BossID]

    public init(id: SupplementalSectorID, cacheCollected: Bool, beaconReached: Bool, defeatedBosses: [BossID]) {
        self.id = id
        self.cacheCollected = cacheCollected
        self.beaconReached = beaconReached
        self.defeatedBosses = defeatedBosses
    }

    public var isComplete: Bool { defeatedBosses == id.definition.bossSchedule.map(\.id) }
}

struct SupplementalExpeditionDirector {
    static let actorCeiling = 112
    let id: SupplementalSectorID
    var world: SupplementalExpeditionWorld
    var waves = CampaignWaveDirector()
    var alert = CampaignWaveAlert()
    var eliteIndex = 0
    var nextSupply = 4.0
    private(set) var defeatedBosses = [BossID]()
    private(set) var activeBoss: SupplementalSectorBossEncounter?
    private(set) var victoryAt: Double?

    init(id: SupplementalSectorID) {
        self.id = id
        world = SupplementalExpeditionWorld(sector: id)
    }

    func enemyScaling(at elapsed: Double, speedRoll: Double) -> CampaignWaveEnemyScaling {
        let source = CampaignWaves.enemyScaling(on: .rust, elapsed: elapsed, alert: alert.multiplier,
                                                speedRoll: speedRoll, mode: .standard)
        let scale = id.definition.multipliers
        return CampaignWaveEnemyScaling(health: source.health * scale.enemyHealth, speed: source.speed * scale.enemySpeed,
                                        contactDamage: source.contactDamage * scale.contactDamage, experience: source.experience)
    }

    var nextBoss: SupplementalSectorBossEncounter? {
        let schedule = id.definition.bossSchedule
        let next = defeatedBosses.count + (activeBoss == nil ? 0 : 1)
        return schedule.indices.contains(next) ? schedule[next] : nil
    }

    mutating func beginBoss(at elapsed: Double, timeScale: Double) -> SupplementalSectorBossEncounter? {
        guard activeBoss == nil, let next = nextBoss, elapsed + 1e-8 >= next.appearsAt * timeScale else { return nil }
        activeBoss = next
        return next
    }

    mutating func defeat(_ boss: BossID, at elapsed: Double) {
        guard let encounter = activeBoss, encounter.id == boss else { return }
        defeatedBosses.append(boss)
        activeBoss = nil
        if encounter.isFinal { victoryAt = elapsed + 1.6 }
    }

    mutating func dueElite(at elapsed: Double, random: () -> Double) -> CampaignEliteSpawn? {
        guard CampaignFieldRewards.eliteTimes.indices.contains(eliteIndex),
              elapsed + 1e-8 >= CampaignFieldRewards.eliteTimes[eliteIndex] else { return nil }
        let wave = id.standardWave(atMinute: CampaignWaves.minute(elapsed))
        let eligible = wave.eliteRoles
        let role = eligible[CampaignWaves.integer(in: 0...(eligible.count - 1), roll: random())]
        let affixes = CampaignEliteAffix.allCases
        let affix = eliteIndex == 0 ? nil : affixes[CampaignWaves.integer(in: 0...(affixes.count - 1), roll: random())]
        eliteIndex += 1
        return CampaignEliteSpawn(kind: role.kind, affix: affix)
    }

    var result: SupplementalExpeditionResult {
        SupplementalExpeditionResult(id: id, cacheCollected: world.snapshot.cacheTaken, beaconReached: world.snapshot.beaconReached,
                                    defeatedBosses: defeatedBosses)
    }

    func progress(at elapsed: Double) -> SupplementalExpeditionProgress {
        SupplementalExpeditionProgress(id: id, cacheCollected: world.snapshot.cacheTaken, beaconReached: world.snapshot.beaconReached,
                                        bossesDefeated: defeatedBosses.count, activeBoss: activeBoss, nextBoss: nextBoss, elapsed: elapsed)
    }

    var routeSnapshot: SupplementalArenaSnapshot {
        let snapshot = world.snapshot
        let definition = id.definition
        return SupplementalArenaSnapshot(id: id, route: definition.route, palette: definition.palette,
                                  hazards: snapshot.hazards.first(where: { $0.id == 0 })?.snapshot
                                    ?? SupplementalArenaHazards(sector: id).snapshot,
                                  cacheCollected: snapshot.cacheTaken, beaconReached: snapshot.beaconReached,
                                  arenaHalfWidth: snapshot.halfExtent, arenaHalfHeight: snapshot.halfExtent)
    }
}
