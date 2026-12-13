import Foundation

extension Battle {
    func advanceCampaignRelay(_ dt: Double) {
        let bossActive = units.contains { $0.boss != nil && $0.health > 0 }
        let events = campaignRelay.advance(dt: dt, elapsed: time, position: position, hasBoss: bossActive,
                                           healthFraction: health / maxHealth, overdriveActive: overdriveRemaining > 0,
                                           random: { self.random.next() }, issueID: { self.issueID() },
                                           canPlace: { self.relaySiteIsClear($0) })
        for event in events {
            switch event {
            case .defenders(let center, let count): deployRelayDefenders(at: center, count: count)
            case .captured(let center, let reward):
                for index in loot.indices where loot[index].kind == .experience && (loot[index].position - center).length < 650 {
                    loot[index].pulled = true
                }
                applyRelayPlayerReward(reward)
            case .strike(let center): resolveRelayStrike(at: center)
            }
        }
    }

    func relaySiteIsClear(_ site: BattlePoint) -> Bool {
        let clearance = CampaignRelay.radius + 22
        let boundary = Self.halfArena - CampaignRelay.radius
        guard abs(site.x) <= boundary, abs(site.y) <= boundary else { return false }
        let route: (left: Double, right: Double, far: Double) = switch map {
        case .rust: (-205, 106, 619)
        case .cryo: (-90, 239, 593)
        case .neon: (-90, 301, 631)
        case .orbit: (-295, 106, 623)
        case .hive: (-282, 106, 628)
        case .spillway: (-269, 106, 635)
        }
        if site.x >= route.left - clearance, site.x <= route.right + clearance,
           site.y >= -34 - clearance, site.y <= route.far + clearance { return false }

        for hazard in worldHazards {
            if let lane = hazard.lane {
                let start = BattlePoint(x: lane.start.x, y: lane.start.y)
                let end = BattlePoint(x: lane.end.x, y: lane.end.y)
                let edge = end - start
                let offset = site - start
                let fraction = max(0, min(1, offset.dot(edge) / edge.dot(edge)))
                if (offset - edge * fraction).length < 190 { return false }
            } else if (site - BattlePoint(x: hazard.position.x, y: hazard.position.y)).length < max(190, clearance + hazard.radius) {
                return false
            }
        }
        for obstacle in worldObstacles {
            let extents: (width: Double, depth: Double) = switch obstacle.shape {
            case .circle(let radius): (radius, radius)
            case .rectangle(let halfWidth, let halfDepth): (halfWidth, halfDepth)
            case .posts(let radius, let halfSpan): (radius + halfSpan, radius)
            }
            let offset = site - BattlePoint(x: obstacle.position.x, y: obstacle.position.y)
            let margin = CampaignRelay.radius + 30
            if abs(offset.x) < extents.width + margin && abs(offset.y) < extents.depth + margin { return false }
        }
        return !units.contains {
            $0.health > 0 && $0.kind == .nest && ($0.position - site).length < $0.radius + clearance
        }
    }

    private func deployRelayDefenders(at center: BattlePoint, count: Int) {
        let mode = relayWaveMode
        let limit = mode == .campaign ? CampaignEncounterDirector.campaignCeiling : CampaignEncounterDirector.operationCeiling
        let existing = units.lazy.filter { $0.health > 0 && !$0.isFieldCache }.count
        let wave = CampaignWaves.wave(on: map, minute: CampaignWaves.minute(time), mode: mode)
        for _ in 0..<min(count, max(0, limit - existing)) {
            let offset = BattlePoint(angle: random.between(0, 2 * .pi)) * random.between(250, 320)
            if let role = wave.role(roll: random.next()) { deployEnemy(role.kind, at: center + offset) }
        }
    }

    private func resolveRelayStrike(at center: BattlePoint) {
        for index in units.indices where units[index].health > 0 && !units[index].isFieldCache
            && units[index].kind != .coreNode && units[index].serpentJoint == nil {
            let enemy = units[index]
            guard (enemy.position - center).length <= CampaignRelay.strikeRadius + enemy.radius else { continue }
            let fraction: Double
            if enemy.boss != nil { fraction = 1.2 * 0.05 }
            else if enemy.fieldElite?.isLieutenant == true { fraction = 1.3 * 0.10 }
            else if enemy.fieldElite != nil { fraction = 1.3 * 0.20 }
            else { fraction = 1.05 }
            damageUnit(at: index, amount: enemy.maxHealth * fraction, relayAmplified: false, countsBenchmarkDamage: false)
        }
    }
}
