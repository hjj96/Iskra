/// Read-only state for a Workshop route drill.
public struct SupplementalArenaSnapshot: Equatable, Sendable {
    public let id: SupplementalSectorID
    public let route: SupplementalSectorRoute
    public let palette: SupplementalSectorPalette
    public let hazards: SupplementalArenaHazardSnapshot
    public let cacheCollected: Bool
    public let beaconReached: Bool
    public let arenaHalfWidth: Double
    public let arenaHalfHeight: Double
}

public struct SupplementalArenaResult: Equatable, Sendable {
    public let id: SupplementalSectorID
    public let cacheCollected: Bool
    public let beaconReached: Bool

    public var isComplete: Bool { cacheCollected && beaconReached }

    public init(id: SupplementalSectorID, cacheCollected: Bool, beaconReached: Bool) {
        self.id = id
        self.cacheCollected = cacheCollected
        self.beaconReached = beaconReached
    }
}

struct SupplementalArenaDirector {
    static let halfWidth = 420.0
    static let halfHeight = 680.0

    let definition: SupplementalSectorDefinition
    var hazards: SupplementalArenaHazards
    var waves: SupplementalArenaWaves
    private(set) var cacheCollected = false
    private(set) var beaconReached = false

    init(sector: SupplementalSectorID) {
        definition = sector.definition
        hazards = SupplementalArenaHazards(sector: sector)
        waves = SupplementalArenaWaves(sector: sector)
    }

    var snapshot: SupplementalArenaSnapshot {
        SupplementalArenaSnapshot(id: definition.id, route: definition.route, palette: definition.palette,
                                  hazards: hazards.snapshot, cacheCollected: cacheCollected, beaconReached: beaconReached,
                                  arenaHalfWidth: Self.halfWidth, arenaHalfHeight: Self.halfHeight)
    }

    var result: SupplementalArenaResult {
        SupplementalArenaResult(id: definition.id, cacheCollected: cacheCollected, beaconReached: beaconReached)
    }

    mutating func visit(_ position: BattlePoint) {
        let route = definition.route
        if !cacheCollected, (position - BattlePoint(x: route.cache.x, y: route.cache.y)).length <= route.cacheReach {
            cacheCollected = true
        }
        if cacheCollected, (position - BattlePoint(x: route.beacon.x, y: route.beacon.y)).length <= route.beaconReach {
            beaconReached = true
        }
    }

    func clamp(_ point: BattlePoint, clearance: Double) -> BattlePoint {
        let halfWidth = max(0, Self.halfWidth - clearance)
        let halfHeight = max(0, Self.halfHeight - clearance)
        return BattlePoint(x: max(-halfWidth, min(halfWidth, point.x)), y: max(-halfHeight, min(halfHeight, point.y)))
    }

    func resolvePosition(_ candidate: BattlePoint, radius: Double, clearance: Double) -> BattlePoint {
        definition.route.obstacles.reduce(clamp(candidate, clearance: clearance)) { point, obstacle in
            let center = BattlePoint(x: obstacle.position.x, y: obstacle.position.y)
            return center + obstacle.shape.pushOut(point - center, radius: radius)
        }
    }
}
