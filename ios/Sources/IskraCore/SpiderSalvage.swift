import Foundation

public enum SpiderSalvageMount: String, Codable, CaseIterable, Sendable {
    case legs, back

    public var title: String { self == .legs ? "Ходовая" : "Спина" }

    public var detail: String {
        switch self {
        case .legs: "После рывка поперечная нить задерживает первых трёх врагов на земле."
        case .back: "Нить между двумя врагами стягивает наземные цели к середине."
        }
    }
}

public struct SpiderDriveWeb: Identifiable, Equatable, Sendable {
    public let id: Int
    public let mount: SpiderSalvageMount
    public let origin: Vector2
    public let start: Vector2
    public let end: Vector2
    public let radius: Double
    public let startedAt: Double
    public let armedAt: Double
    public let endsAt: Double
    public let catches: Int
    public let lastCatchAt: Double?

    var center: BattlePoint { BattlePoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2) }

    func contains(_ point: BattlePoint, padding: Double) -> Bool {
        let a = BattlePoint(x: start.x, y: start.y)
        let delta = BattlePoint(x: end.x - start.x, y: end.y - start.y)
        let offset = point - a
        let progress = min(1, max(0, offset.dot(delta) / delta.dot(delta)))
        let reach = radius + padding
        let difference = offset - delta * progress
        return difference.dot(difference) <= reach * reach
    }

    func recordingCatches(_ count: Int, at time: Double) -> Self {
        let total = catches + count
        let expiry = total == 3 && mount == .legs
            ? min(endsAt, time + 0.24) : endsAt
        return Self(id: id, mount: mount, origin: origin, start: start, end: end, radius: radius,
                    startedAt: startedAt, armedAt: armedAt, endsAt: expiry, catches: total,
                    lastCatchAt: count > 0 ? time : lastCatchAt)
    }
}

struct SpiderDriveCombat {
    private(set) var web: SpiderDriveWeb?
    private var caught: Set<Int> = []
    private var pulled = false
    private var nextBackAt = 0.0
    private var nextID = 0

    mutating func clearWeb() {
        web = nil
        caught.removeAll()
    }

    mutating func place(from origin: BattlePoint, between start: BattlePoint, and end: BattlePoint,
                        mount: SpiderSalvageMount, at time: Double) {
        guard (end - start).length >= 16 else { return }
        nextID += 1
        pulled = false
        caught.removeAll()
        let delay = mount == .legs ? 0.16 : 0.28
        web = SpiderDriveWeb(id: nextID, mount: mount, origin: origin.vector, start: start.vector, end: end.vector,
                             radius: 11, startedAt: time, armedAt: time + delay,
                             endsAt: time + (mount == .legs ? 2.45 : delay + 0.38),
                             catches: 0, lastCatchAt: nil)
        if mount == .back { nextBackAt = time + 4.2 }
    }

    func canLaunchBack(at time: Double) -> Bool { time >= nextBackAt }

    mutating func catchTargets(in units: [Unit], at time: Double) -> [(Int, SpiderSalvageMount, BattlePoint)] {
        guard let web else { return [] }
        guard time < web.endsAt else {
            clearWeb()
            return []
        }
        guard time >= web.armedAt else { return [] }
        let limit: Int
        switch web.mount {
        case .legs: limit = 3 - caught.count
        case .back:
            guard !pulled else { return [] }
            limit = 4
            pulled = true
        }
        guard limit > 0 else { return [] }
        var matches: [(Int, SpiderSalvageMount, BattlePoint)] = []
        for index in units.indices where matches.count < limit {
            let unit = units[index]
            guard unit.health > 0, unit.phaseUntil <= time, !unit.isFieldCache, unit.serpentJoint == nil,
                  unit.kind?.isAirborne != true, unit.kind != .egg, unit.kind != .coreNode,
                  !caught.contains(unit.id), web.contains(unit.position, padding: unit.radius) else { continue }
            caught.insert(unit.id)
            matches.append((index, web.mount, web.center))
        }
        self.web = web.recordingCatches(matches.count, at: time)
        return matches
    }

    func addCheckpointState(to digest: inout BattleCheckpointSignature) {
        digest.add(nextBackAt)
        digest.add(nextID)
        digest.add(pulled ? 1 : 0)
        for id in caught.sorted() { digest.add(id) }
        if let web {
            digest.add(web.id)
            digest.add(web.mount.rawValue)
            digest.add(web.start)
            digest.add(web.end)
            digest.add(web.armedAt)
            digest.add(web.endsAt)
            digest.add(web.lastCatchAt ?? -1)
        }
    }
}
