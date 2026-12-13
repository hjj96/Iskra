public enum OperationID: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
    case beacon, intercept, distributor

    public var id: Self { self }

    public static let firstClearReward = 30
    public static let experienceMultiplier = 1.7

    public var data: OperationDefinition {
        switch self {
        case .beacon:
            OperationDefinition(id: self, name: "Маяк", map: .rust, duration: 360, seed: 0x156802,
                                summary: "Заберите тайник под прессом, отметьтесь у маяка и дождитесь эвакуации.",
                                goals: ["Забрать тайник", "Достичь маяка", "Дожить до эвакуации"], progressTarget: 2,
                                unlockNote: "Завершите первую обычную вылазку")
        case .intercept:
            OperationDefinition(id: self, name: "Перехват", map: .orbit, duration: 420, seed: 0x27de41,
                                summary: "Сбейте ведущих двух налётов, пока они не ушли, и дождитесь эвакуации.",
                                goals: ["Сбить ведущих тарелок", "Дожить до эвакуации"], progressTarget: 2,
                                unlockNote: "Уничтожьте «Молота» в Ржавых пустошах")
        case .distributor:
            OperationDefinition(id: self, name: "Распределитель", map: .spillway, duration: 480, seed: 0x383c62,
                                summary: "Соберите оружие, затем удерживайте кольцо у канала во время сбросов. Нужно 60 секунд в сумме.",
                                goals: ["Удерживать зону во время сбросов", "Дожить до эвакуации"], progressTarget: 60,
                                unlockNote: "Победите Стража орбитального реле на Орбитальной станции")
        }
    }
}

public struct OperationDefinition: Identifiable, Equatable, Sendable {
    public let id: OperationID
    public let name: String
    public let map: MapID
    public let duration: Double
    public let seed: UInt64
    public let summary: String
    public let goals: [String]
    public let progressTarget: Double
    public let unlockNote: String
}

public enum OperationOutcome: String, Codable, Equatable, Sendable {
    case complete, requirements, defeat, withdrawn, escaped

    public var title: String {
        switch self {
        case .complete: "Операция выполнена"
        case .requirements: "Операция не выполнена"
        case .defeat: "Прототип выведен из строя"
        case .withdrawn: "Операция прервана"
        case .escaped: "Ведущая тарелка ушла"
        }
    }
}

public struct OperationResult: Equatable, Sendable {
    public let operation: OperationID
    public let outcome: OperationOutcome
    public let elapsed: Double
    public let progress: Double
    public let level: Int
    public let kills: Int
    public let hp: Double
    public let goals: [OperationGoalState]

    public var id: OperationID { operation }
    public var health: Double { hp }
    public var target: Double { operation.data.progressTarget }
    public var isComplete: Bool { outcome == .complete }

    public init(operation: OperationID, outcome: OperationOutcome, elapsed: Double, progress: Double,
                level: Int, kills: Int, hp: Double, goals: [OperationGoalState] = []) {
        self.operation = operation
        self.outcome = outcome
        self.elapsed = elapsed
        self.progress = progress
        self.level = level
        self.kills = kills
        self.hp = hp
        self.goals = goals
    }

    var canRecord: Bool {
        let duration = operation.data.duration
        let tolerance = 1e-8
        guard elapsed.isFinite, (0 ... duration + tolerance).contains(elapsed),
              progress.isFinite, (0 ... target + tolerance).contains(progress),
              hp.isFinite, hp >= 0, level >= 1, kills >= 0 else { return false }
        if operation != .distributor, progress.rounded() != progress { return false }
        let atDeadline = elapsed + tolerance >= duration
        let metGoals = progress + tolerance >= target
        switch outcome {
        case .complete: return atDeadline && metGoals && hp > 0
        case .requirements: return atDeadline && !metGoals && hp > 0
        case .defeat: return hp == 0
        case .withdrawn: return hp > 0
        case .escaped: return operation == .intercept && !metGoals && hp > 0
        }
    }
}

public struct OperationRecord: Codable, Equatable, Sendable {
    public private(set) var attempts: Int
    public private(set) var clears: Int
    public private(set) var bestTime: Double
    public private(set) var bestProgress: Double
    public private(set) var bestHp: Double

    public init(attempts: Int = 0, clears: Int = 0, bestTime: Double = 0, bestProgress: Double = 0, bestHp: Double = 0) {
        self.clears = max(0, clears)
        self.attempts = max(self.clears, attempts)
        self.bestTime = Self.nonnegativeFinite(bestTime)
        self.bestProgress = Self.nonnegativeFinite(bestProgress)
        self.bestHp = Self.nonnegativeFinite(bestHp)
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        self.init(attempts: (try? fields.decode(Int.self, forKey: .attempts)) ?? 0,
                  clears: (try? fields.decode(Int.self, forKey: .clears)) ?? 0,
                  bestTime: (try? fields.decode(Double.self, forKey: .bestTime)) ?? 0,
                  bestProgress: (try? fields.decode(Double.self, forKey: .bestProgress)) ?? 0,
                  bestHp: (try? fields.decode(Double.self, forKey: .bestHp)) ?? 0)
    }

    mutating func record(_ result: OperationResult) {
        if attempts < Int.max { attempts += 1 }
        bestTime = max(bestTime, min(result.elapsed, result.operation.data.duration))
        bestProgress = max(bestProgress, min(result.progress, result.target))
        if result.isComplete {
            if clears < Int.max { clears += 1 }
            bestHp = max(bestHp, result.hp)
        }
    }

    private static func nonnegativeFinite(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }
}

public struct OperationSettlement: Equatable, Sendable {
    public let reward: Int
    public let record: OperationRecord
}
