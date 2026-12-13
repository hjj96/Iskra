import Foundation

enum CampaignWaveMode: Equatable, Sendable {
    case campaign, standard, spillway
}

enum CampaignWaveRole: String, Equatable, Sendable {
    case bug, tank, kami, charger, gunner, shielder, medic, splitter, blinker, wingdrone, eater, spitter, mini

    var kind: EnemyKind {
        switch self {
        case .bug: .skitter
        case .tank: .brute
        case .kami: .swarm
        case .charger: .charger
        case .gunner: .gunner
        case .shielder: .shielder
        case .medic: .medic
        case .splitter: .splitter
        case .blinker: .blinker
        case .wingdrone: .wingdrone
        case .eater: .eater
        case .spitter: .spitter
        case .mini: .mini
        }
    }

    var packSize: ClosedRange<Int> {
        switch self {
        case .bug: 3 ... 5
        case .kami: 2 ... 3
        case .mini: 3 ... 4
        default: 1 ... 2
        }
    }
}

struct CampaignWaveWeight: Equatable, Sendable {
    let role: CampaignWaveRole
    let weight: Int

    var kind: EnemyKind { role.kind }

    init(_ role: CampaignWaveRole, _ weight: Int) {
        self.role = role
        self.weight = weight
    }
}

struct CampaignWaveDefinition: Equatable, Sendable {
    let rate: Double
    let capacity: Int
    let pool: [CampaignWaveWeight]

    var eliteRoles: [CampaignWaveRole] {
        let eligible = pool.map(\.role).filter { $0 != .bug && $0 != .kami && $0 != .mini }
        return eligible.isEmpty ? [.tank] : eligible
    }

    func role(roll: Double, includeUpperBoundary: Bool = true) -> CampaignWaveRole? {
        guard (0 ..< 1).contains(roll) else { return nil }
        let total = pool.reduce(0) { $0 + $1.weight }
        var index = roll * Double(total)
        for item in pool {
            index -= Double(item.weight)
            if index < 0 || includeUpperBoundary && index == 0 { return item.role }
        }
        return pool.first?.role
    }
}

struct CampaignWavePack: Equatable, Sendable {
    let role: CampaignWaveRole
    let count: Int

    var kind: EnemyKind { role.kind }
}

struct CampaignWavePressure: Equatable, Sendable {
    let rate: Double
    let liveCap: Double
    let underfilled: Bool

    var capacity: Int { Int(liveCap.rounded(.up)) }
    var spawnRate: Double { rate * (underfilled ? 1.6 : 1) }
}

struct CampaignWaveEnemyScaling: Equatable, Sendable {
    let health: Double
    let speed: Double
    let contactDamage: Double
    let experience: Double
}

struct CampaignFormationMember: Equatable, Sendable {
    let role: CampaignWaveRole
    let east: Double
    let north: Double
    let firstAttackDelay: Double?

    init(_ role: CampaignWaveRole, _ east: Double, _ north: Double, firstAttackDelay: Double? = nil) {
        self.role = role
        self.east = east
        self.north = north
        self.firstAttackDelay = firstAttackDelay
    }
}

enum CampaignWaveEvent: Equatable, Sendable {
    case formation(at: Double, members: [CampaignFormationMember])
    case ring(at: Double, role: CampaignWaveRole, count: Int)
    case rush(at: Double, role: CampaignWaveRole, count: Int)
    case airRaid(at: Double, pairSize: Int?, passes: Int?)

    var time: Double {
        switch self {
        case .formation(let at, _), .ring(let at, _, _), .rush(let at, _, _), .airRaid(let at, _, _): at
        }
    }
}

enum CampaignWaves {
    // The existing native introduction keeps its selection boundary and director pacing.
    static func openingEnemy(on map: MapID, elapsed: Double, roll: Double) -> EnemyKind? {
        guard elapsed < 180 else { return nil }
        if elapsed < 60 { return .skitter }
        return wave(on: map, minute: minute(elapsed)).role(roll: roll, includeUpperBoundary: false)?.kind
    }

    static func wave(on map: MapID, minute: Int, mode: CampaignWaveMode = .campaign) -> CampaignWaveDefinition {
        let index = max(0, minute)
        let mode = map == .spillway ? .spillway : mode
        let base = baseWave(at: index)
        if mode == .campaign, let profile = profiles[map] {
            guard index > 0 else { return base }
            let phase = min(3, index / 3 - 1)
            let pool = index < 3 ? profile.intro[index - 1] : profile.later[phase]
            return definition(base.rate, base.capacity, pool)
        }
        guard index < baseWaves.count else { return base }
        return definition(base.rate, base.capacity, standardPool(on: map, minute: index, base: base.pool, mode: mode))
    }

    static func enemy(on map: MapID, elapsed: Double, roll: Double, mode: CampaignWaveMode = .campaign) -> EnemyKind? {
        wave(on: map, minute: minute(elapsed), mode: mode).role(roll: roll)?.kind
    }

    static func pack(
        on map: MapID, elapsed: Double, roleRoll: Double, sizeRoll: Double, mode: CampaignWaveMode = .campaign
    ) -> CampaignWavePack? {
        guard let role = wave(on: map, minute: minute(elapsed), mode: mode).role(roll: roleRoll) else { return nil }
        return CampaignWavePack(role: role, count: integer(in: role.packSize, roll: sizeRoll))
    }

    static func pressure(
        on map: MapID, elapsed: Double, threat: Double = 0, alert: Double = 1,
        bossActive: Bool, liveCount: Int, mode: CampaignWaveMode = .campaign
    ) -> CampaignWavePressure {
        let time = validTime(elapsed)
        let index = minute(time)
        let current = baseWave(at: index)
        // The v34 interpolation only looks ahead within the original 20 rows.
        let next = index < baseWaves.count - 1 ? baseWaves[index + 1].rate : current.rate
        let fraction = time.truncatingRemainder(dividingBy: 60) / 60
        let pressure = max(0, alert - 1)
        let rate = (current.rate + (next - current.rate) * fraction) * sector(on: map, mode: mode).rate
            * (1 + threat * 0.08) * (bossActive ? 0.55 : 1) * (1 + pressure * 0.35)
        let limit = min(600, Double(current.capacity) * (1 + threat * 0.05) * min(1.3, 1 + pressure * 0.12))
        return CampaignWavePressure(rate: rate, liveCap: limit, underfilled: time > 4 && Double(liveCount) < limit * 0.25)
    }

    static func enemyScaling(
        on map: MapID, elapsed: Double, threat: Double = 0, alert: Double = 1,
        speedRoll: Double = 0.5, mode: CampaignWaveMode = .campaign
    ) -> CampaignWaveEnemyScaling {
        let minutes = validTime(elapsed) / 60
        let sector = sector(on: map, mode: mode)
        let pressure = max(0, alert - 1)
        let lateHealth = minutes > 20 ? pow(1.1, minutes - 20) : 1
        let health = sector.hp * (1 + threat * 0.15) * (1 + 0.08 * minutes + 0.032 * minutes * minutes) * lateHealth * alert
        let speed = sector.speed * (1 + min(0.25, minutes * 0.007)) * (1 + threat * 0.03)
            * (1 + pressure * 0.06) * (0.92 + unit(speedRoll) * 0.16)
        let damage = (1 + minutes * 0.035) * (1 + pressure * 0.1)
        let xp = (1 + minutes * 0.02) * sqrt(max(1, alert))
        return CampaignWaveEnemyScaling(health: health, speed: speed, contactDamage: damage, experience: xp)
    }

    static func sectorContactDamage(on map: MapID, mode: CampaignWaveMode = .campaign) -> Double {
        sector(on: map, mode: mode).contactDamage
    }

    static func events(on map: MapID, mode: CampaignWaveMode = .campaign, operation: Bool = false) -> [CampaignWaveEvent] {
        var events: [CampaignWaveEvent] = [215, 515, 815, 1_110].map {
            .ring(at: $0, role: $0 > 480 ? .tank : .bug, count: 26)
        }
        events += [395, 690, 990, 1_160].map { .rush(at: $0, role: $0 > 600 ? .mini : .bug, count: 36) }
        if !operation && mode != .spillway {
            if mode == .campaign, let formation = openingFormations[map] { events.append(formation) }
            if map == .orbit {
                events += [.airRaid(at: mode == .campaign ? 104 : 140, pairSize: 1, passes: 1),
                           .airRaid(at: 415, pairSize: nil, passes: nil),
                           .airRaid(at: 780, pairSize: nil, passes: nil)]
            } else if map == .rust && mode != .campaign {
                events.append(.airRaid(at: 160, pairSize: nil, passes: nil))
            }
        }
        return events.sorted { $0.time < $1.time }
    }

    // Keep offsets and first attacks in sync with CAMPAIGN_OPENING_FORMATIONS in the web director.
    private static let openingFormations: [MapID: CampaignWaveEvent] = [
        .rust: .formation(at: 66, members: [.init(.tank, 0, 124), .init(.tank, -51, 138), .init(.tank, 51, 138)]),
        .cryo: .formation(at: 74, members: [.init(.shielder, -94, 97),
                                           .init(.charger, -135, 105, firstAttackDelay: 0.8),
                                           .init(.charger, -55, 102, firstAttackDelay: 2.45)]),
        .neon: .formation(at: 82, members: [.init(.gunner, -94, 212, firstAttackDelay: 1.15),
                                           .init(.gunner, 94, 212, firstAttackDelay: 1.55),
                                           .init(.blinker, 223, -73, firstAttackDelay: 1.8)]),
        .hive: .formation(at: 91, members: [.init(.spitter, 112, 201, firstAttackDelay: 1.35),
                                           .init(.eater, -177, 42), .init(.splitter, -45, 193), .init(.splitter, 8, 217)]),
    ]

    static func minute(_ elapsed: Double) -> Int {
        Int(min(validTime(elapsed) / 60, Double(Int.max / 2)))
    }

    static func integer(in range: ClosedRange<Int>, roll: Double) -> Int {
        range.lowerBound + min(range.count - 1, Int(unit(roll) * Double(range.count)))
    }

    static func unit(_ roll: Double) -> Double { roll.isFinite ? min(1.0.nextDown, max(0, roll)) : 0 }

    private static func validTime(_ elapsed: Double) -> Double { elapsed.isFinite ? max(0, elapsed) : 0 }

    private static func baseWave(at index: Int) -> CampaignWaveDefinition {
        index < baseWaves.count ? baseWaves[index] : definition(38 + Double(index - 20) * 1.5, 540, endlessPool)
    }

    private static func definition(_ rate: Double, _ capacity: Int, _ weights: [(CampaignWaveRole, Int)]) -> CampaignWaveDefinition {
        definition(rate, capacity, weights.map(CampaignWaveWeight.init))
    }

    private static func definition(_ rate: Double, _ capacity: Int, _ weights: [CampaignWaveWeight]) -> CampaignWaveDefinition {
        CampaignWaveDefinition(rate: rate, capacity: capacity, pool: weights)
    }

    private struct Sector {
        let rate: Double
        let hp: Double
        let speed: Double
        let contactDamage: Double
    }

    private static let spillwaySector = Sector(rate: 1.27, hp: 2.8, speed: 1.05, contactDamage: 1.42)

    private static func sector(on map: MapID, mode: CampaignWaveMode) -> Sector {
        if mode == .spillway { return spillwaySector }
        switch map {
        case .rust: return Sector(rate: 1, hp: 1, speed: 1, contactDamage: 1)
        case .cryo: return Sector(rate: 1.2, hp: 2.2, speed: 1.04, contactDamage: 1.3)
        case .neon: return Sector(rate: 1.15, hp: 1.8, speed: 1.06, contactDamage: 1.2)
        case .orbit: return Sector(rate: 1.35, hp: 3, speed: 1.14, contactDamage: 1.5)
        case .hive: return Sector(rate: 1.3, hp: 2.7, speed: 1.12, contactDamage: 1.45)
        case .spillway: return spillwaySector
        }
    }

    private static let baseWaves = [
        definition(1.5, 40, [(.bug, 10)]),
        definition(2.6, 70, [(.bug, 8), (.tank, 2)]),
        definition(3.8, 100, [(.bug, 7), (.tank, 2), (.kami, 3)]),
        definition(5, 130, [(.bug, 6), (.tank, 3), (.kami, 2), (.splitter, 2)]),
        definition(5.6, 150, [(.bug, 5), (.tank, 3), (.kami, 2), (.splitter, 2), (.gunner, 2)]),
        definition(5, 140, [(.bug, 6), (.tank, 3), (.gunner, 2), (.kami, 2)]),
        definition(7.5, 190, [(.bug, 4), (.tank, 3), (.charger, 3), (.gunner, 2), (.splitter, 2)]),
        definition(10, 240, [(.bug, 4), (.tank, 3), (.charger, 2), (.gunner, 2), (.shielder, 2), (.kami, 2)]),
        definition(11.5, 270, [(.bug, 4), (.tank, 3), (.charger, 2), (.gunner, 2), (.shielder, 2), (.medic, 2), (.splitter, 2)]),
        definition(13.5, 300, [(.bug, 5), (.tank, 4), (.charger, 2), (.gunner, 3), (.shielder, 2), (.medic, 2), (.kami, 3)]),
        definition(11, 270, [(.bug, 4), (.tank, 4), (.gunner, 2), (.kami, 3)]),
        definition(16, 340, [(.bug, 3), (.tank, 4), (.charger, 2), (.blinker, 3), (.gunner, 2), (.shielder, 2), (.medic, 1)]),
        definition(18, 370, [(.bug, 3), (.tank, 4), (.eater, 2), (.blinker, 3), (.gunner, 2), (.splitter, 3), (.medic, 1)]),
        definition(20, 400, [(.tank, 4), (.eater, 2), (.blinker, 2), (.spitter, 3), (.charger, 3), (.shielder, 2), (.kami, 3)]),
        definition(22, 430, [(.bug, 3), (.tank, 4), (.spitter, 3), (.blinker, 3), (.gunner, 3), (.medic, 2), (.splitter, 2)]),
        definition(18, 400, [(.bug, 4), (.tank, 4), (.kami, 4), (.gunner, 2)]),
        definition(26, 460, [(.tank, 5), (.charger, 3), (.spitter, 3), (.blinker, 3), (.shielder, 3), (.medic, 2), (.eater, 1)]),
        definition(29, 480, [(.tank, 5), (.charger, 3), (.gunner, 3), (.spitter, 3), (.splitter, 3), (.kami, 3), (.shielder, 2)]),
        definition(32, 500, [(.tank, 5), (.charger, 3), (.blinker, 3), (.spitter, 3), (.eater, 2), (.medic, 2), (.shielder, 3)]),
        definition(36, 520, [(.tank, 6), (.charger, 3), (.gunner, 3), (.blinker, 3), (.spitter, 3), (.kami, 4), (.splitter, 2)]),
    ]

    private static let endlessPool: [(CampaignWaveRole, Int)] = [
        (.tank, 6), (.charger, 3), (.gunner, 3), (.blinker, 3), (.spitter, 3), (.kami, 4),
        (.splitter, 3), (.shielder, 3), (.medic, 2), (.eater, 2), (.bug, 2),
    ]

    private struct SectorProfile {
        let intro: [[(CampaignWaveRole, Int)]]
        let later: [[(CampaignWaveRole, Int)]]
    }

    // Source order is significant for deterministic weighted draws.
    private static let profiles: [MapID: SectorProfile] = [
        .rust: SectorProfile(intro: [[(.bug, 8), (.tank, 2)], [(.bug, 8), (.tank, 2), (.kami, 2)]], later: [
            [(.bug, 6), (.tank, 4), (.kami, 3)],
            [(.bug, 5), (.tank, 5), (.kami, 4), (.shielder, 1)],
            [(.bug, 4), (.tank, 5), (.kami, 4), (.charger, 2)],
            [(.bug, 4), (.tank, 5), (.kami, 5), (.charger, 2), (.shielder, 2)],
        ]),
        .cryo: SectorProfile(intro: [[(.bug, 10), (.charger, 1)], [(.bug, 8), (.tank, 1), (.charger, 2)]], later: [
            [(.bug, 7), (.tank, 2), (.charger, 4)],
            [(.bug, 6), (.tank, 2), (.charger, 5), (.shielder, 2)],
            [(.bug, 4), (.tank, 3), (.charger, 6), (.shielder, 3)],
            [(.bug, 4), (.tank, 3), (.charger, 6), (.shielder, 4), (.medic, 1)],
        ]),
        .neon: SectorProfile(intro: [[(.bug, 10), (.gunner, 1)], [(.bug, 8), (.tank, 1), (.gunner, 2)]], later: [
            [(.bug, 7), (.tank, 1), (.gunner, 4), (.blinker, 1)],
            [(.bug, 5), (.gunner, 5), (.blinker, 4), (.medic, 1)],
            [(.bug, 4), (.gunner, 6), (.blinker, 4), (.medic, 2)],
            [(.bug, 3), (.gunner, 6), (.blinker, 5), (.medic, 2), (.shielder, 2)],
        ]),
        .orbit: SectorProfile(intro: [[(.bug, 9), (.tank, 2)], [(.bug, 9), (.tank, 2), (.shielder, 1)]], later: [
            [(.bug, 7), (.tank, 2), (.shielder, 2), (.wingdrone, 2)],
            [(.bug, 5), (.tank, 3), (.shielder, 2), (.wingdrone, 4), (.gunner, 1)],
            [(.bug, 4), (.tank, 3), (.shielder, 3), (.wingdrone, 5), (.gunner, 1)],
            [(.bug, 4), (.tank, 3), (.shielder, 3), (.wingdrone, 6), (.gunner, 2)],
        ]),
        .hive: SectorProfile(intro: [[(.bug, 10), (.splitter, 1)], [(.bug, 9), (.splitter, 2), (.spitter, 1)]], later: [
            [(.bug, 8), (.splitter, 3), (.spitter, 2)],
            [(.bug, 6), (.splitter, 4), (.spitter, 3), (.eater, 2)],
            [(.bug, 5), (.splitter, 5), (.spitter, 3), (.eater, 3)],
            [(.bug, 4), (.splitter, 5), (.spitter, 4), (.eater, 4), (.mini, 1)],
        ]),
    ]

    private static func standardPool(
        on map: MapID, minute: Int, base: [CampaignWaveWeight], mode: CampaignWaveMode
    ) -> [CampaignWaveWeight] {
        let override: [(CampaignWaveRole, Int)]
        if mode == .spillway {
            switch minute {
            case 0, 1: return base
            case 2: override = [(.bug, 9), (.tank, 2), (.gunner, 2)]
            case 3: override = [(.bug, 7), (.tank, 3), (.splitter, 2), (.gunner, 2)]
            default: return addingWeight(1, to: .splitter, in: base)
            }
        } else {
            switch (map, minute) {
            case (.neon, 1): override = [(.bug, 8), (.tank, 2), (.gunner, 1)]
            case (.neon, 2): override = [(.bug, 9), (.tank, 2), (.gunner, 1)]
            case (.neon, 3): override = [(.bug, 7), (.tank, 3), (.splitter, 2), (.gunner, 1)]
            case (.hive, 2): override = [(.bug, 9), (.tank, 2), (.splitter, 1)]
            case (.hive, 3): override = [(.bug, 7), (.tank, 3), (.splitter, 3)]
            case (.orbit, 1): override = [(.bug, 8), (.tank, 2), (.gunner, 1)]
            case (.orbit, 2): override = [(.bug, 8), (.tank, 2), (.gunner, 2)]
            case (.orbit, 3...): return addingWeight(2, to: .gunner, in: base)
            case (.cryo, 1): override = [(.bug, 9), (.tank, 2), (.kami, 1)]
            case (.cryo, 2): override = [(.bug, 7), (.tank, 2), (.kami, 2), (.charger, 1)]
            case (.cryo, 3...): return addingWeight(2, to: .charger, in: base)
            default: return base
            }
        }
        return override.map(CampaignWaveWeight.init)
    }

    private static func addingWeight(_ added: Int, to role: CampaignWaveRole, in pool: [CampaignWaveWeight]) -> [CampaignWaveWeight] {
        guard let index = pool.firstIndex(where: { $0.role == role }) else { return pool + [CampaignWaveWeight(role, added)] }
        var adjusted = pool
        adjusted[index] = CampaignWaveWeight(role, pool[index].weight + added)
        return adjusted
    }
}

struct CampaignWaveDirector: Sendable {
    private(set) var spawnCredit = 0.0

    mutating func advance(
        on map: MapID, elapsed: Double, seconds: Double, liveCount: Int, bossActive: Bool, frozen: Bool = false,
        threat: Double = 0, alert: Double = 1, waveIntervalScale: Double = 1,
        maxLiveActors: Int? = nil, mode: CampaignWaveMode = .campaign, authoredWave: CampaignWaveDefinition? = nil,
        additionalSectorRate: Double = 1, random: () -> Double
    ) -> [CampaignWavePack] {
        guard seconds.isFinite, seconds > 0, waveIntervalScale.isFinite, waveIntervalScale > 0 else { return [] }
        let mode = map == .spillway ? .spillway : mode
        let pressure = CampaignWaves.pressure(on: map, elapsed: elapsed, threat: threat, alert: alert,
                                             bossActive: bossActive, liveCount: liveCount, mode: mode)
        spawnCredit += pressure.spawnRate * additionalSectorRate * seconds / waveIntervalScale
        if frozen { spawnCredit = min(spawnCredit, 1) }
        var alive = max(0, liveCount)
        guard spawnCredit >= 1, alive < pressure.capacity, maxLiveActors.map({ alive < $0 }) ?? true else {
            spawnCredit = min(spawnCredit, 8)
            return []
        }
        let wave = authoredWave ?? CampaignWaves.wave(on: map, minute: CampaignWaves.minute(elapsed), mode: mode)
        var packs: [CampaignWavePack] = []
        while spawnCredit >= 1, alive < pressure.capacity, packs.count < 20 {
            let available = maxLiveActors.map { max(0, $0 - alive) } ?? Int.max
            guard available > 0, var role = wave.role(roll: CampaignWaves.unit(random())) else { break }
            if mode != .campaign, alert >= 2.6, elapsed > 240,
               random() < min(0.3, (alert - 2.6) * 0.15 + 0.1) {
                role = random() < 0.6 ? .gunner : .spitter
            }
            let count = min(available, CampaignWaves.integer(in: role.packSize, roll: random()))
            packs.append(CampaignWavePack(role: role, count: count))
            spawnCredit -= Double(count)
            alive += count
        }
        spawnCredit = min(spawnCredit, 8)
        return packs
    }
}

struct CampaignWaveAlert: Sendable {
    private(set) var multiplier = 1.0
    private(set) var level = 1
    private(set) var damagePerSecond = 0.0
    private var damage = 0.0
    private var window = 0.0

    mutating func recordDamage(_ realizedDamage: Double) {
        guard realizedDamage.isFinite, realizedDamage > 0 else { return }
        damage += realizedDamage
    }

    mutating func advance(elapsed: Double, seconds: Double) {
        guard elapsed.isFinite, seconds.isFinite, seconds > 0 else { return }
        window += seconds
        if window >= 0.5 {
            let intervalDPS = damage / window
            damagePerSecond += (intervalDPS - damagePerSecond) * (1 - exp(-window / 14))
            damage = 0
            window = 0
        }
        let minutes = elapsed / 60
        let expected = 40 + 9 * minutes * minutes
        let ratio = damagePerSecond / (expected * sqrt(max(1, multiplier)))
        let desired = elapsed < 60 ? 1 : ratio >= 1 ? min(5, pow(ratio, 0.6)) : max(0.7, pow(ratio, 0.3))
        multiplier += (desired - multiplier) * min(1, seconds / 16)
        let nextLevel = Self.level(at: multiplier)
        if nextLevel > level || nextLevel < level - 1 || nextLevel < level && multiplier < 1.1 {
            level = nextLevel
        }
    }

    static func level(at multiplier: Double) -> Int {
        switch multiplier {
        case ..<1.25: 1
        case ..<1.7: 2
        case ..<2.3: 3
        case ..<3: 4
        default: 5
        }
    }
}

enum CampaignWaveReinforcement: Equatable, Sendable {
    case elite
    case strike(count: Int)
    case dropPod(count: Int, radius: Double)
}

struct CampaignWaveReinforcementDirector: Sendable {
    private var eliteRemaining = 40.0
    private var strikeRemaining = 10.0
    private var podRemaining = 14.0

    mutating func advance(
        elapsed: Double, seconds: Double, alert: Double, bossActive: Bool, random: () -> Double
    ) -> [CampaignWaveReinforcement] {
        guard seconds.isFinite, seconds > 0 else { return [] }
        var reinforcements: [CampaignWaveReinforcement] = []
        if alert >= 2, !bossActive {
            eliteRemaining -= seconds
            if eliteRemaining <= 0 {
                eliteRemaining = alert >= 3 ? 28 : 42
                reinforcements.append(.elite)
            }
        }
        if alert >= 1.7, elapsed > 90 {
            strikeRemaining -= seconds
            if strikeRemaining <= 0 {
                strikeRemaining = (10 + CampaignWaves.unit(random()) * 6) / min(2, alert / 1.7)
                reinforcements.append(.strike(count: Int(min(8, 2 + floor(alert * 1.2)))))
            }
        }
        if alert >= 2.3, elapsed > 120, !bossActive {
            podRemaining -= seconds
            if podRemaining <= 0 {
                podRemaining = (16 + CampaignWaves.unit(random()) * 8) / min(1.6, alert / 2.3)
                let count = CampaignWaves.integer(in: 7 ... 10, roll: random())
                reinforcements.append(.dropPod(count: count, radius: 120 + CampaignWaves.unit(random()) * 50))
            }
        }
        return reinforcements
    }
}
