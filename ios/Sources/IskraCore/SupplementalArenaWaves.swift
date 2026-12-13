struct SupplementalArenaEnemy: Equatable, Sendable {
    let kind: EnemyKind
    let position: Vector2
}

/// A short route drill sampling the first three v34 expedition rosters.
struct SupplementalArenaWaves {
    private struct Wave {
        let northing: Double
        let enemies: [SupplementalArenaEnemy]
    }

    private let waves: [Wave]
    private var next = 0

    init(sector: SupplementalSectorID) {
        let opening = sector.standardWave(atMinute: 0).pool.map(\.role)
        let approach = sector.standardWave(atMinute: 1).pool.map(\.role)
        let exit = sector.standardWave(atMinute: 2).pool.map(\.role)
        let definition = sector.definition
        let hazardY = definition.hazard.center.y
        let beaconY = definition.route.beacon.y

        let first = opening.first.map {
            Self.row($0, from: Vector2(x: -148, y: 58), step: Vector2(y: 22))
        } ?? []
        let escorts = approach.first.map {
            Self.row($0, from: Vector2(x: 156, y: hazardY - 24), step: Vector2(y: 22))
        } ?? []
        let spearhead = approach.dropFirst().last.map {
            Self.row($0, from: Vector2(x: 162, y: hazardY + 47))
        } ?? []
        let defenders = zip(exit.dropFirst().suffix(2), [
            Vector2(x: -28, y: beaconY - 30),
            Vector2(x: 27, y: beaconY - 43)
        ]).flatMap { role, point in Self.row(role, from: point) }
        let reserve = exit.dropFirst().first.map {
            Self.row($0, from: definition.route.bossEntry)
        } ?? []

        waves = [
            Wave(northing: 0, enemies: first),
            Wave(northing: hazardY - 80, enemies: escorts + spearhead),
            Wave(northing: beaconY - 138, enemies: defenders + reserve)
        ]
    }

    mutating func advance(northing: Double) -> [SupplementalArenaEnemy] {
        var due: [SupplementalArenaEnemy] = []
        while next < waves.count, northing + 1e-8 >= waves[next].northing {
            due += waves[next].enemies
            next += 1
        }
        return due
    }

    static func scaling(
        for sector: SupplementalSectorID, elapsed: Double, speedRoll: Double
    ) -> CampaignWaveEnemyScaling {
        let baseline = CampaignWaves.enemyScaling(on: .rust, elapsed: elapsed, speedRoll: speedRoll, mode: .standard)
        let multipliers = sector.definition.multipliers
        return CampaignWaveEnemyScaling(health: baseline.health * multipliers.enemyHealth,
                                        speed: baseline.speed * multipliers.enemySpeed,
                                        contactDamage: baseline.contactDamage * multipliers.contactDamage,
                                        experience: baseline.experience)
    }

    private static func row(
        _ role: CampaignWaveRole, from origin: Vector2, step: Vector2 = .zero
    ) -> [SupplementalArenaEnemy] {
        (0..<role.packSize.lowerBound).map { offset in
            let position = Vector2(x: origin.x + step.x * Double(offset), y: origin.y + step.y * Double(offset))
            return SupplementalArenaEnemy(kind: role.kind, position: position)
        }
    }
}
