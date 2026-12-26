import Foundation

public struct SerpentBodyState: Equatable, Sendable {
    public let joint: Int
    public let assembly: Double?
    public let hitFlash: Double

    public var hasTurret: Bool { joint % 3 == 1 }

    public func gaitFrame(at time: Double, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let angle = max(0, time) * 11 + Double(joint) * 0.85
        return Int((angle / (2 * .pi) * Double(count)).rounded(.down)) % count
    }
}

enum SerpentDamageSource: Hashable {
    case generic, burn
    case weapon(WeaponID)
    case link(WeaponLink)
    case reaction(StatusReaction)
    case chassis(ChassisMechanic)
}

struct SerpentJoint {
    static let count = 16
    static let reach = 22.0
    static let radius = 17.0
    static let flashDuration = 0.07
    static let flashRecovery = 0.14
    static let redirectedHitInterval = 0.12

    // A compact coil in the open, a hook at a wall, a shallow arc in
    // corners, or a straight chain through a narrow channel.
    static let curves: [[BattlePoint]] = [1.50, 0.86, 0.39, 0].map { sweep in
        var p = BattlePoint.zero
        return (0..<count).map { i in
            let bend = Double(i) * sweep * .pi / Double(count)
            p = p + BattlePoint(angle: bend) * reach
            return p
        }
    }

    let parent: Int
    let previous: Int
    let index: Int
    var flashedAt = -Double.infinity

    func presentation(at time: Double, headAssembly: Double?) -> SerpentBodyState {
        let assembly = headAssembly.map { min(1, max(0, ($0 - 0.25 - Double(index) * 0.025) / 0.60)) }
        return SerpentBodyState(joint: index, assembly: assembly,
                                hitFlash: max(0, 1 - (time - flashedAt) / Self.flashDuration))
    }

    func canShoot(phase: Int) -> Bool {
        phase >= 3 || (phase == 2 ? index % 2 == 1 : index % 3 == 1)
    }
}

extension Battle {
    /// Lay out the real joints before the staggered materialisation. Each
    /// chord has the same length as the physical coupler. Try both windings
    /// and favour a curl behind the head, clear of the pilot and solid props.
    /// No random draw is consumed and neither spawn order nor IDs change.
    private func serpentEntrance(behind head: BattlePoint) -> [BattlePoint] {
        let outward = (head - position).normalized(or: BattlePoint(x: 0, y: 1))
        let radius = SerpentJoint.radius
        let limit = Self.halfArena - radius
        let obstacles = worldObstacles
        var best = [BattlePoint]()
        var bestScore = Double.infinity
        // Judge the entire curve. Pushing individual links out of a wall
        // independently can put two neighbours on opposite sides of it.
        for (index, offsets) in SerpentJoint.curves.enumerated() {
            let shapeCost = Double(index) * 620
            if bestScore < shapeCost { break }
            let angle = outward.direction
            for turn in 0..<24 {
                let forward = BattlePoint(angle: angle + Double(turn) * .pi / 12)
                let cost = shapeCost + 180 * (1 - forward.dot(outward))
                if cost >= bestScore { continue }
                for sign in [-1.0, 1.0] {
                    var score = cost
                    var chain: [BattlePoint] = []
                    chain.reserveCapacity(offsets.count)
                    let side = forward.perpendicular * sign
                    for offset in offsets {
                        let at = head + forward * offset.x + side * offset.y
                        if abs(at.x) > limit || abs(at.y) > limit { break }
                        let delta = at - position
                        let close = max(0, 112 - delta.length)
                        let offscreen = max(0, abs(delta.x) - 164) + max(0, abs(delta.y) - 344)
                        score += 60 * close * close + offscreen * 0.18
                        for wall in obstacles {
                            let error = (wall.pushOut(at, radius: radius) - at).length
                            if error > 0.001 { score += 8000 + 200 * error * error }
                        }
                        if score >= bestScore { break }
                        chain.append(at)
                    }
                    if chain.count == SerpentJoint.count, score < bestScore - 0.00001 {
                        bestScore = score
                        best = chain
                    }
                }
            }
        }
        return best
    }

    func appendSerpentBody(to head: Unit, staged: Bool = false) {
        let arc = staged ? serpentEntrance(behind: head.position) : []
        var previous = head.id
        var prior = head.position
        for index in 0..<SerpentJoint.count {
            let origin = arc.isEmpty ? head.position : arc[index]
            let id = issueID()
            let joint = SerpentJoint(parent: head.id, previous: previous, index: index)
            units.append(Unit(id: id, kind: nil, boss: nil, maxHealth: 1, speed: 0, radius: SerpentJoint.radius,
                              damage: head.damage * 0.7, position: origin, health: 1,
                              shotCooldown: 2 + Double(index) * 0.25, serpentJoint: joint))
            if staged { units[units.count-1].heading = (prior - origin).direction }
            prior = origin
            previous = id
        }
    }

    func advanceSerpentBody(_ dt: Double, frozen: Bool, suppressed: Bool,
                            viewport: PrototypeOverdriveViewport?, contact: (Double, Int) -> Void) {
        guard let head = units.first(where: { $0.boss == .serpent && $0.health > 0 }) else { return }
        let assembling = bossAssemblyProgress(actorID: head.id) != nil
        let healthPhase = head.healthFraction > 0.66 ? 1 : head.healthFraction > 0.33 ? 2 : 3
        let indices = units.indices.filter { units[$0].serpentJoint?.parent == head.id && units[$0].health > 0 }
        let preceding = Dictionary(uniqueKeysWithValues: indices.map { (units[$0].id, units[$0].position) })
        let view = viewport ?? PrototypeOverdriveViewport(center: position.vector, halfExtent: Vector2(x: 440, y: 380))

        // The source updates tail to head, so a link follows its predecessor's position from the previous step.
        for index in indices.reversed() {
            guard let joint = units[index].serpentJoint,
                  let before = joint.previous == head.id ? head.position : preceding[joint.previous] else { continue }
            let toward = before - units[index].position
            if toward.length > SerpentJoint.reach {
                units[index].position = before - toward.normalized() * SerpentJoint.reach
            }
            var heading = toward.direction
            let player = position - units[index].position
            if !assembling {
                let delta = player.direction - heading
                heading += atan2(sin(delta), cos(delta)) * min(1, dt * 9)
            }
            units[index].heading = heading
            if !suppressed {
                units[index].shotCooldown -= dt
                if units[index].shotCooldown <= 1e-8, !frozen, !assembling {
                    units[index].shotCooldown = random.between(3.5, 5.5) * (healthPhase >= 3 ? 0.8 : 1)
                    let point = units[index].position
                    if joint.canShoot(phase: healthPhase),
                       abs(point.x - view.center.x) < view.halfExtent.x, abs(point.y - view.center.y) < view.halfExtent.y {
                        addShot(side: .hostile, from: point, direction: BattlePoint(angle: player.direction),
                                speed: 150, damage: head.damage * 0.6, life: 4, radius: 6, serpentVenom: true)
                    }
                }
            }
            guard !assembling else { continue }
            let overlap = SerpentJoint.radius + Self.playerRadius - 3 - player.length
            guard overlap > 0 else { continue }
            if !frozen, !suppressed {
                contact(units[index].damage, index)
            }
            units[index].position = units[index].position - player.normalized() * (overlap * 0.6)
        }
    }

    func redirectSerpentDamage(at index: Int, source: SerpentDamageSource) -> Int? {
        guard var joint = units[index].serpentJoint else { return index }
        if time >= joint.flashedAt + SerpentJoint.flashDuration + SerpentJoint.flashRecovery {
            joint.flashedAt = time
            units[index].serpentJoint = joint
        }
        guard let head = units.firstIndex(where: { $0.id == joint.parent && $0.health > 0 }),
              time + 1e-8 >= (units[head].serpentHitAfter[source] ?? 0) else { return nil }
        units[head].serpentHitAfter[source] = time + SerpentJoint.redirectedHitInterval
        return units[head].phaseUntil <= time ? head : nil
    }

    func takeSerpentBody(from parent: Int) -> [Unit] {
        let joints = units.filter { $0.serpentJoint?.parent == parent }
        units.removeAll { $0.serpentJoint?.parent == parent }
        return joints
    }
}
