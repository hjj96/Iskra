public enum BossTransitionKind: String, Equatable, Sendable {
    case arrival, reconfigure
}

public struct BossTransitionState: Equatable, Sendable {
    public let actorID: Int
    public let kind: BossTransitionKind
    public let progress: Double
}

struct BossLifecycle {
    static let arrivalDuration = 2.2
    static let phaseDuration = 1.4

    let actorID: Int
    private(set) var phase = 1
    private var kind = BossTransitionKind.arrival
    private var started: Double
    private var duration = BossLifecycle.arrivalDuration

    init(actorID: Int, time: Double) {
        self.actorID = actorID
        self.started = time
    }

    var transitionEnd: Double { started + duration }

    func transition(at time: Double) -> BossTransitionState? {
        guard time + 1e-8 < transitionEnd else { return nil }
        return BossTransitionState(actorID: actorID, kind: kind, progress: max(0, min(1, (time - started) / duration)))
    }

    mutating func beginPhase(_ next: Int, at time: Double) -> Bool {
        guard next > phase, transition(at: time) == nil else { return false }
        phase = next
        kind = .reconfigure
        started = time
        duration = Self.phaseDuration
        return true
    }
}
