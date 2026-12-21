import Foundation

/// A compact invitation specifies a starting condition only. No imported
/// rewards, records, inventory or remote content are trusted by the receiver.
public struct SharedSortie: Equatable, Sendable, Identifiable {
    public static let rules = "v2"
    /// v1 invitations predate mobile patrols and the articulated aiming rules.
    /// Keep a link playable with exactly the rules under which it was shared.
    public private(set) var version = SharedSortie.rules
    public let day: Int?
    public let seed: UInt64
    public let robot: RobotID
    public let goal: BuildGoal?

    public static func daily(at date: Date = Date()) -> Self {
        let days = floor(date.timeIntervalSince1970 / 86_400)
        return Self(day: days.isFinite ? Int(max(0,min(200_000,days))) : 0)
    }

    private init(day: Int) {
        self.day = day
        // Each cycle covers all campaign family recipes and every prototype.
        let rota: [(RobotID, ChassisFamily)] = [
            (.iskra,.lancet), (.goliath,.fort), (.osa,.interceptor), (.pepel,.trapper), (.razryad,.carousel),
            (.omega,.lighthouse)
        ]
        let entry = rota[day % rota.count]
        robot = entry.0
        goal = .family(entry.1)
        seed = UInt64(day) &* 2_654_435_761 &+ 970_021
    }

    public init(seed: UInt64, robot: RobotID, goal: BuildGoal? = nil,
                configuration: BattleConfiguration? = nil) {
        if let configuration, configuration.patrols != true { version = "v1" }
        self.day = nil
        self.seed = seed
        self.robot = robot
        self.goal = goal.flatMap { $0.isAvailable(achievements: []) && BuildGoal(id:$0.id) == $0 ? $0 : nil }
    }

    public var id: String { url.absoluteString }
    public var url: URL {
        let prefix = "iskra://sortie/\(version)/"
        if let day { return URL(string: prefix + "d/\(day)")! }
        let suffix = goal.map { "/" + $0.id } ?? ""
        return URL(string: prefix + "s/\(robot.rawValue)/\(seed)" + suffix)!
    }

    public init?(url: URL) {
        guard url.absoluteString.utf8.count <= 160, url.scheme == "iskra", url.host == "sortie",
              url.fragment == nil, url.query == nil, url.user == nil, url.password == nil, url.port == nil else { return nil }
        let fields = url.path.split(separator:"/").map(String.init)
        guard let version = fields.first, version == Self.rules || version == "v1" else { return nil }
        if fields.count == 3, fields[1] == "d", let day = Int(fields[2]), (0...200_000).contains(day) {
            self.init(day:day)
        } else if (4...5).contains(fields.count), fields[1] == "s",
                  let robot = RobotID(rawValue:fields[2]), robot.data.isImplemented,
                  let seed = UInt64(fields[3]) {
            self.init(seed:seed,robot:robot,goal:fields.count == 5 ? BuildGoal(id:fields[4]) : nil)
        } else { return nil }
        self.version = version
        guard self.url.absoluteString == url.absoluteString else { return nil }
    }

    public static var configuration: BattleConfiguration { configuration(for: rules) }

    private static func configuration(for version: String) -> BattleConfiguration {
        .init(bossHealthScale:0.82, waveIntervalScale:0.84, restBetweenBosses:10,
              quickSortie:true, offersHammerSalvage:true, hybridTechniques:true,
              earnedFirstUpgrade:true, evolutionRules:true, patrols:version == Self.rules)
    }

    public var setup: BattleCheckpoint.Setup {
        .init(map:.rust,robot:robot,seed:seed,configuration:Self.configuration(for: version),startingBuildGoal:goal)
    }
}

public struct DailySortieRecord: Codable, Equatable, Sendable {
    public let day: Int
    public let bosses: Int
    public let kills: Int
    public let seconds: Double
    public var cleared: Bool { bosses == BattleConfiguration.quickSortieBosses.count }

    var valid: Bool {
        (0...200_000).contains(day) && (0...BattleConfiguration.quickSortieBosses.count).contains(bosses) &&
            kills >= bosses && seconds.isFinite && seconds > 0 &&
            seconds <= BattleConfiguration.quickSortieDuration + 1e-8
    }

    init?(invitation: SharedSortie, result: BattleResult) {
        guard let day = invitation.day, result.isQuickSortie, result.map == .rust,
              !result.isPractice, result.operation == nil, result.supplementalExpedition == nil,
              result.robot == invitation.robot, result.phase == .victory || result.phase == .defeated ||
              (result.phase == .withdrawn && result.elapsed + 1e-8 >= BattleConfiguration.quickSortieDuration) else { return nil }
        self.day = day
        bosses = result.bossesDefeated
        kills = result.kills
        seconds = result.elapsed
        guard valid, result.isVictory == cleared else { return nil }
    }

    func beats(_ old: Self) -> Bool {
        if bosses != old.bosses { return bosses > old.bosses }
        if cleared, seconds != old.seconds { return seconds < old.seconds }
        if kills != old.kills { return kills > old.kills }
        return !cleared && seconds > old.seconds
    }
}
