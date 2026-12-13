/// The independent personal records of an expedition sector.
public struct SupplementalExpeditionRecord: Codable, Equatable, Sendable {
    public private(set) var attempts: Int = 0
    public private(set) var clears: Int = 0
    public private(set) var bestTime: Double = 0
    public private(set) var bestLevel: Int = 0
    public private(set) var bestKills: Int = 0
    public private(set) var bestBosses: Int = 0

    private var defeatedBossIDs = Set<String>()

    public var defeatedBosses: Set<BossID> { Set(defeatedBossIDs.compactMap(BossID.init(rawValue:))) }

    public init() {}

    mutating func record(_ result: BattleResult, expedition: SupplementalExpeditionResult) {
        if attempts < Int.max { attempts += 1 }
        if expedition.isComplete, clears < Int.max { clears += 1 }
        bestTime = max(bestTime, result.elapsed)
        bestLevel = max(bestLevel, result.level)
        bestKills = max(bestKills, result.kills)
        bestBosses = max(bestBosses, expedition.defeatedBosses.count)
        defeatedBossIDs.formUnion(expedition.defeatedBosses.map(\.rawValue))
    }

    private enum CodingKeys: String, CodingKey {
        case attempts, clears, bestTime, bestLevel, bestKills, bestBosses, defeatedBosses
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        clears = max(0, (try? fields.decode(Int.self, forKey: .clears)) ?? 0)
        attempts = max(clears, (try? fields.decode(Int.self, forKey: .attempts)) ?? 0)
        let time = (try? fields.decode(Double.self, forKey: .bestTime)) ?? 0
        bestTime = (0..<Double(Int.max)).contains(time) ? time : 0
        bestLevel = max(0, (try? fields.decode(Int.self, forKey: .bestLevel)) ?? 0)
        bestKills = max(0, (try? fields.decode(Int.self, forKey: .bestKills)) ?? 0)
        bestBosses = max(0, (try? fields.decode(Int.self, forKey: .bestBosses)) ?? 0)
        let savedBosses = (try? fields.decode([SavedBossID].self, forKey: .defeatedBosses)) ?? []
        defeatedBossIDs = Set(savedBosses.compactMap(\.value))
    }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(attempts, forKey: .attempts)
        try fields.encode(clears, forKey: .clears)
        try fields.encode(bestTime, forKey: .bestTime)
        try fields.encode(bestLevel, forKey: .bestLevel)
        try fields.encode(bestKills, forKey: .bestKills)
        try fields.encode(bestBosses, forKey: .bestBosses)
        try fields.encode(defeatedBossIDs.sorted(), forKey: .defeatedBosses)
    }

    private struct SavedBossID: Decodable {
        let value: String?

        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }
}

public struct SupplementalExpeditionSettlement: Equatable, Sendable {
    public let reward: Int
    public let record: SupplementalExpeditionRecord
}
