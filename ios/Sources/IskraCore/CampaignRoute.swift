public struct CampaignRoutePocket: Equatable, Sendable {
    public let position: Vector2
    public let radius: Double
}

public struct CampaignRouteSnapshot: Equatable, Sendable {
    public static let beaconRadius = 34.0
    public static let cacheRadius = 20.0

    public let sector: MapID
    public let safePath: [Vector2]
    public let shortcuts: [[Vector2]]
    public let pockets: [CampaignRoutePocket]
    public let safeLabel: String
    public let shortcutLabel: String
    public let safeLabelPosition: Vector2
    public let shortcutLabelPosition: Vector2
    public let hazardPosition: Vector2
    public let beacon: Vector2
    public let beaconName: String
    public let beaconReached: Bool
    public let beaconActivatedAt: Double?
    public let cache: Vector2
    public let cacheTaken: Bool
    public let cacheCollectedAt: Double?
    public let bossEntry: Vector2?
    public let showsGuidance: Bool
    public let showsBeaconObjective: Bool
    public let showsCacheObjective: Bool
}

struct CampaignRoute {
    private struct Layout {
        let safe: [(Double, Double)]
        let labels: [(Double, Double)]?
        let pockets: [(Double, Double, Double)]
        let beacon: (Double, Double)
        let entry: (Double, Double)
        let hazard: (Double, Double)
        let cache: (Double, Double)
        let beaconName: String
        let safeName: String
        let shortcutName: String

        init(safe: [(Double, Double)], labels: [(Double, Double)]? = nil, pockets: [(Double, Double, Double)] = [],
             beacon: (Double, Double), entry: (Double, Double), hazard: (Double, Double), cache: (Double, Double),
             beaconName: String, safeName: String, shortcutName: String) {
            self.safe = safe
            self.labels = labels
            self.pockets = pockets
            self.beacon = beacon
            self.entry = entry
            self.hazard = hazard
            self.cache = cache
            self.beaconName = beaconName
            self.safeName = safeName
            self.shortcutName = shortcutName
        }

        static func on(_ map: MapID) -> Self? {
            // These are the authored web coordinates. Convert the floor's Y axis once on load.
            switch map {
            case .rust:
                Self(safe: [(0, 0), (-65, -62), (-115, -127), (-115, -269), (-64, -357), (0, -422)],
                     labels: [(-106, -88), (22, -53)], beacon: (0, -422), entry: (16, -562),
                     hazard: (0, -188), cache: (0, -201),
                     beaconName: "Маяк свалки", safeName: "Обход пресса", shortcutName: "Под прессом")
            case .cryo:
                Self(safe: [(0, 0), (79, -45), (133, -99), (133, -250), (67, -339), (0, -392)],
                     beacon: (0, -392), entry: (-12, -536), hazard: (0, -178), cache: (0, -166),
                     beaconName: "Маяк Криобазы", safeName: "Сервисный ход", shortcutName: "Криовыброс")
            case .neon:
                Self(safe: [(0, 0), (91, -46), (195, -110), (195, -296), (99, -375), (0, -434)],
                     labels: [(110, -74), (-28, -52)], pockets: [(0, -157, 22), (0, -251, 22)],
                     beacon: (0, -434), entry: (-16, -574), hazard: (0, -204), cache: (0, -233),
                     beaconName: "Неоновый маяк", safeName: "Обход заграждения", shortcutName: "Проход у лазеров")
            case .orbit:
                Self(safe: [(0, 0), (-85, -42), (-205, -105), (-205, -288), (-131, -392), (0, -425)],
                     beacon: (0, -425), entry: (12, -566), hazard: (0, -195), cache: (0, -183),
                     beaconName: "Палуба связи", safeName: "Палуба", shortcutName: "Шлюз")
            case .hive:
                Self(safe: [(0, 0), (-92, -41), (-192, -103), (-192, -284), (-104, -365), (0, -431)],
                     labels: [(-108, -66), (25, -54)], beacon: (0, -431), entry: (12, -571),
                     hazard: (-28, -194), cache: (0, -208),
                     beaconName: "Маяк внешней колонии", safeName: "Открытый гребень", shortcutName: "Гнездовой ход")
            case .spillway:
                nil
            }
        }
    }

    private let sector: MapID
    private let safePath: [Vector2]
    private let shortcuts: [[Vector2]]
    private let pockets: [CampaignRoutePocket]
    private let safeLabel: String
    private let shortcutLabel: String
    private let safeLabelPosition: Vector2
    private let shortcutLabelPosition: Vector2
    private let hazard: Vector2
    private let beacon: Vector2
    private let beaconName: String
    private let cache: Vector2
    private let entry: Vector2
    private var beaconActivatedAt: Double?
    private var cacheCollectedAt: Double?

    init?(sector: MapID) {
        guard let layout = Layout.on(sector) else { return nil }
        func projected(_ point: (Double, Double)) -> Vector2 { Vector2(x: point.0, y: -point.1) }

        self.sector = sector
        safePath = layout.safe.map(projected)
        beacon = projected(layout.beacon)
        shortcuts = [[.zero, projected(layout.beacon)]]
        pockets = layout.pockets.map { CampaignRoutePocket(position: projected(($0.0, $0.1)), radius: $0.2) }
        let labels = layout.labels ?? [(layout.safe[1].0, -55), (19, -62)]
        safeLabelPosition = projected(labels[0])
        shortcutLabelPosition = projected(labels[1])
        safeLabel = layout.safeName
        shortcutLabel = layout.shortcutName
        hazard = projected(layout.hazard)
        beaconName = layout.beaconName
        cache = projected(layout.cache)
        entry = projected(layout.entry)
    }

    mutating func visit(at position: BattlePoint, visualTime: Double) -> Int {
        let collecting = cacheCollectedAt == nil && squaredDistance(from: position, to: cache) <= Self.square(CampaignRouteSnapshot.cacheRadius)
        if collecting { cacheCollectedAt = visualTime }
        if beaconActivatedAt == nil, squaredDistance(from: position, to: beacon) <= Self.square(CampaignRouteSnapshot.beaconRadius) {
            beaconActivatedAt = visualTime
        }
        return collecting ? 12 : 0
    }

    func bossEntry(at position: BattlePoint, firstBossPending: Bool) -> Vector2? {
        guard firstBossPending, beaconActivatedAt != nil, squaredDistance(from: position, to: beacon) <= Self.square(175),
              (Self.square(105)...Self.square(255)).contains(squaredDistance(from: position, to: entry)) else { return nil }
        return entry
    }

    func snapshot(at position: BattlePoint, firstBossPending: Bool) -> CampaignRouteSnapshot {
        let showsGuidance = sector != .rust
        return CampaignRouteSnapshot(
            sector: sector, safePath: safePath, shortcuts: shortcuts, pockets: pockets,
            safeLabel: safeLabel, shortcutLabel: shortcutLabel,
            safeLabelPosition: safeLabelPosition, shortcutLabelPosition: shortcutLabelPosition,
            hazardPosition: hazard, beacon: beacon, beaconName: beaconName,
            beaconReached: beaconActivatedAt != nil, beaconActivatedAt: beaconActivatedAt,
            cache: cache, cacheTaken: cacheCollectedAt != nil, cacheCollectedAt: cacheCollectedAt,
            bossEntry: bossEntry(at: position, firstBossPending: firstBossPending), showsGuidance: showsGuidance,
            showsBeaconObjective: showsGuidance && firstBossPending && beaconActivatedAt == nil
                && squaredDistance(from: position, to: beacon) < Self.square(700),
            showsCacheObjective: showsGuidance && cacheCollectedAt == nil
                && squaredDistance(from: position, to: cache) < Self.square(420)
        )
    }

    private func squaredDistance(from position: BattlePoint, to point: Vector2) -> Double {
        let dx = position.x - point.x
        let dy = position.y - point.y
        return dx * dx + dy * dy
    }

    private static func square(_ value: Double) -> Double { value * value }
}
