import Foundation

/// A v34 placement cell, using the original north-negative Y axis for reproducible hashing.
public struct SupplementalExpeditionCell: Hashable, Sendable {
    public let x: Int
    public let y: Int

    // Keep procedural fixtures separate from authored IDs 0 through 6.
    fileprivate var fixtureID: Int {
        let key = x * 65_536 + y
        return 10 + (key < 0 ? -2 * key - 1 : 2 * key)
    }

    fileprivate func hash(_ seed: Int) -> Double { BattleWorld.hash(x, y, seed: seed) }
}

public struct SupplementalExpeditionHazardState: Identifiable, Equatable, Sendable {
    public let id: Int
    public let snapshot: SupplementalArenaHazardSnapshot
}

public struct SupplementalExpeditionHazardFrame: Identifiable, Equatable, Sendable {
    public let id: Int
    public let frame: SupplementalArenaHazardFrame
}

public struct SupplementalExpeditionWorldSnapshot: Equatable, Sendable {
    public let sector: SupplementalSectorID
    public let halfExtent: Double
    public let obstacles: [SupplementalSectorObstacle]
    public let hazards: [SupplementalExpeditionHazardState]
    public let cacheTaken: Bool
    public let beaconReached: Bool
}

public struct SupplementalExpeditionRouteEvent: Equatable, Sendable {
    /// The authored scrap amount before pilot greed and the sector multiplier.
    public let cacheScrap: Int
    public let reachedBeacon: Bool
}

/// Deterministic fixtures and hazard clocks for the bounded native expedition viewport.
public struct SupplementalExpeditionWorld: Sendable {
    public static let standardHalfExtent = 1_920.0

    public let sector: SupplementalSectorID
    public let halfExtent: Double

    private let definition: SupplementalSectorDefinition
    private let routeReserve: RouteReserve
    private var authoredHazard: SupplementalArenaHazards
    private var generatedHazards: [SupplementalExpeditionCell: SupplementalArenaHazards] = [:]
    private var visibleHazards: [SupplementalExpeditionHazardState] = []
    private var visibleObstacles: [SupplementalSectorObstacle] = []
    private var elapsed = 0.0
    private(set) var cacheTaken = false
    private(set) var beaconReached = false

    public init(sector: SupplementalSectorID, halfExtent: Double = SupplementalExpeditionWorld.standardHalfExtent) {
        let definition = sector.definition
        self.sector = sector
        self.halfExtent = halfExtent.isFinite && halfExtent > 0 ? halfExtent : Self.standardHalfExtent
        self.definition = definition
        self.routeReserve = RouteReserve(route: definition.route)
        self.authoredHazard = SupplementalArenaHazards(sector: sector)
        _ = advance(to: 0, playerPosition: .zero, playerRadius: Battle.playerRadius)
    }

    public var snapshot: SupplementalExpeditionWorldSnapshot {
        SupplementalExpeditionWorldSnapshot(sector: sector, halfExtent: halfExtent, obstacles: visibleObstacles,
                                           hazards: visibleHazards, cacheTaken: cacheTaken, beaconReached: beaconReached)
    }

    /// Refresh the source's nearby windows after player movement and before enemy movement.
    public mutating func advance(to elapsed: Double, playerPosition: Vector2,
                                 playerRadius: Double) -> [SupplementalExpeditionHazardFrame] {
        guard elapsed.isFinite, elapsed >= self.elapsed,
              playerPosition.x.isFinite, playerPosition.y.isFinite else { return [] }
        self.elapsed = elapsed
        visibleObstacles = definition.route.obstacles.filter {
            abs($0.position.x - playerPosition.x) < 800 && abs($0.position.y - playerPosition.y) < 850
        }
        if sector == .dock { visibleObstacles += dockStructures(near: playerPosition) }

        var frames: [SupplementalExpeditionHazardFrame] = []
        let authoredCenter = definition.hazard.center
        if abs(authoredCenter.x - playerPosition.x) <= 1_000 && abs(authoredCenter.y - playerPosition.y) <= 800 {
            frames.append(.init(id: 0, frame: authoredHazard.advance(to: elapsed)))
        }
        if let placement = definition.hazard.proceduralPlacement {
            let cells = Self.nearbyCells(playerPosition, size: placement.cellSize, reachX: 1_000, reachY: 800)
            for cell in cells {
                guard let hazard = inductionPlate(in: cell, placement: placement, playerRadius: playerRadius) else { continue }
                // world.js initializes the cell's strike cycle when first seen, so an ongoing pulse never hits retroactively.
                var runtime = generatedHazards[cell] ?? SupplementalArenaHazards(hazard: hazard, firstObservedAt: elapsed,
                                                                                 suppressCurrentImpact: true)
                frames.append(.init(id: cell.fixtureID, frame: runtime.advance(to: elapsed)))
                generatedHazards[cell] = runtime
            }
        }
        visibleHazards = frames.map { SupplementalExpeditionHazardState(id: $0.id, snapshot: $0.frame.snapshot) }
        return frames
    }

    /// Collide with the nearby structures from the last world sample using the caller's collision radius.
    public func resolveStructures(at position: Vector2, radius: Double) -> Vector2 {
        var point = BattlePoint(x: position.x, y: position.y)
        for obstacle in visibleObstacles {
            let center = BattlePoint(x: obstacle.position.x, y: obstacle.position.y)
            let offset = point - center
            let pushed = obstacle.shape.pushOut(offset, radius: radius)
            if pushed != offset { point = center + pushed }
        }
        return point.vector
    }

    /// Visiting the beacon and taking the cache are independent expedition events.
    public mutating func visitRoute(at position: Vector2) -> SupplementalExpeditionRouteEvent {
        let route = definition.route
        let takesCache = !cacheTaken && squaredDistance(position, route.cache) <= route.cacheReach * route.cacheReach
        let reachesBeacon = !beaconReached && squaredDistance(position, route.beacon) <= route.beaconReach * route.beaconReach
        if takesCache { cacheTaken = true }
        if reachesBeacon { beaconReached = true }
        return SupplementalExpeditionRouteEvent(cacheScrap: takesCache ? route.cacheScrap : 0, reachedBeacon: reachesBeacon)
    }

    /// The director uses this location only for the first scheduled boss.
    public func firstBossEntry(from playerPosition: Vector2) -> Vector2? {
        let route = definition.route
        guard beaconReached, squaredDistance(playerPosition, route.beacon) <= 175 * 175 else { return nil }
        let entryDistance = sqrt(squaredDistance(playerPosition, route.bossEntry))
        return (105 ... 255).contains(entryDistance) ? route.bossEntry : nil
    }

    private func inductionPlate(in cell: SupplementalExpeditionCell, placement: SupplementalSectorHazard.ProceduralPlacement,
                                playerRadius: Double) -> SupplementalSectorHazard? {
        let authored = definition.hazard
        let seed = placement.seed
        guard cell.hash(seed) <= placement.chance,
              case .inductionPlate(let radius, let period, let warningAt, let impactAt, _, let enemyDamage) = authored.geometry else { return nil }
        let center = Self.fixturePosition(cell, size: placement.cellSize, inset: 0.18, spread: 0.64, seed: seed)
        guard fitsBounds(center, halfWidth: radius, halfDepth: radius), squaredDistance(center, .zero) >= 340 * 340,
              !routeReserve.contains(center, clearance: radius + playerRadius) else { return nil }
        let heading = -cell.hash(seed + 4) * .pi
        return SupplementalSectorHazard(name: authored.name, summary: authored.summary, accentHex: authored.accentHex,
                                       center: center, phaseOffset: cell.hash(seed + 3) * period,
                                       geometry: .inductionPlate(radius: radius, period: period, warningAt: warningAt,
                                                                 impactAt: impactAt, heading: heading, enemyDamageFraction: enemyDamage),
                                       reach: authored.reach, basePlayerDamage: authored.basePlayerDamage,
                                       playerDamagePerMinute: authored.playerDamagePerMinute, proceduralPlacement: nil)
    }

    private func dockStructures(near position: Vector2) -> [SupplementalSectorObstacle] {
        // structures.js enables procedural buildings only for Dock with BLD.on false.
        let size = 600.0
        let seed = 911 + 7 * 53
        let kinds: [SupplementalSectorObstacle.Kind] = [.container, .pipes, .console, .wall]
        return Self.nearbyCells(position, size: size, reachX: 1_150, reachY: 1_000).compactMap { cell in
            guard cell.hash(seed) <= 0.36 else { return nil }
            let center = Self.fixturePosition(cell, size: size, inset: 0.22, spread: 0.56, seed: seed)
            guard squaredDistance(center, .zero) >= 460 * 460 else { return nil }
            let kind = kinds[Int(cell.hash(seed + 3) * Double(kinds.count))]
            let rotated = kind != .console && cell.hash(seed + 4) < 0.5
            let fixture = SupplementalSectorObstacle.fixture(id: cell.fixtureID, kind: kind, position: center,
                                                             rotated: rotated, sourceCell: cell) { cell.hash(seed + 10 + $0) }
            guard case .rectangle(let halfWidth, let halfDepth) = fixture.shape,
                  fitsBounds(center, halfWidth: halfWidth, halfDepth: halfDepth),
                  !routeReserve.contains(center, clearance: max(halfWidth, halfDepth) + 55) else { return nil }
            return fixture
        }
    }

    private static func fixturePosition(_ cell: SupplementalExpeditionCell, size: Double, inset: Double,
                                        spread: Double, seed: Int) -> Vector2 {
        Vector2(x: (Double(cell.x) + inset + cell.hash(seed + 1) * spread) * size,
                y: -(Double(cell.y) + inset + cell.hash(seed + 2) * spread) * size)
    }

    private static func nearbyCells(_ point: Vector2, size: Double, reachX: Double, reachY: Double) -> [SupplementalExpeditionCell] {
        let left = floor((point.x - reachX) / size)
        let right = floor((point.x + reachX) / size)
        let top = floor((-point.y - reachY) / size)
        let bottom = floor((-point.y + reachY) / size)
        // hash2 consumes signed 32-bit cells in the original JavaScript.
        guard left >= Double(Int32.min), right <= Double(Int32.max),
              top >= Double(Int32.min), bottom <= Double(Int32.max) else { return [] }
        return (Int(top) ... Int(bottom)).flatMap { row in
            (Int(left) ... Int(right)).map { column in SupplementalExpeditionCell(x: column, y: row) }
        }
    }

    private func fitsBounds(_ point: Vector2, halfWidth: Double, halfDepth: Double) -> Bool {
        abs(point.x) + halfWidth <= halfExtent && abs(point.y) + halfDepth <= halfExtent
    }

    private func squaredDistance(_ first: Vector2, _ second: Vector2) -> Double {
        let x = first.x - second.x
        let y = first.y - second.y
        return x * x + y * y
    }

    private struct RouteReserve: Sendable {
        let left: Double
        let right: Double
        let north: Double

        init(route: SupplementalSectorRoute) {
            let x = (route.safePath + route.shortcutPaths.flatMap { $0 }).map(\.x)
            left = (x.min() ?? 0) - 90
            right = (x.max() ?? 0) + 106
            north = route.bossEntry.y + 57
        }

        func contains(_ point: Vector2, clearance: Double) -> Bool {
            point.x >= left - clearance && point.x <= right + clearance &&
                point.y >= -34 - clearance && point.y <= north + clearance
        }
    }
}
