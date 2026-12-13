import Foundation

enum HiveCombat {
    static let spiderTetherSlackRadius = 53.0
    static let spiderTetherPullSpeed = 93.0
    static let serpentSiphonCap = 12.0
    static let serpentSiphonTrailLimit = 3

    static func plan(_ boss: BossID, from start: BattlePoint, toward target: BattlePoint, phase: Int,
                     crystal: BattlePoint?, coreNodes: [(id: Int, point: BattlePoint)]) -> BossSignature? {
        let axis = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        let across = axis.perpendicular * -1
        let distance = (target - start).length
        func lane(_ origin: BattlePoint, along: Double = 0, side: Double = 0, turn: Double = 0,
                  length: Double, width: Double) -> AttackShape {
            let origin = origin + axis * along + across * side
            return .lane(start: origin, end: origin + BattlePoint(angle: axis.direction - turn) * length, width: width)
        }
        func circle(_ center: BattlePoint, radius: Double) -> SignatureMark {
            SignatureMark(shape: .circle(center: center, radius: radius))
        }

        switch boss {
        case .arachna:
            let tether = circle(target, radius: phase >= 2 ? 52 : 45)
            let followUp = phase == 1 ? [circle(target + axis * 42, radius: 36)] : [-81.0, 81.0].map { side in
                circle(target + axis * (phase == 3 ? 32 : 63) + across * side, radius: 32)
            }
            return BossSignature(beats: [[tether], followUp], interval: 0.76, damageScale: 0.80)
        case .serpent:
            let outlet = crystal ?? target
            let direction = (outlet - start).normalized(or: axis)
            let turn = axis.direction - direction.direction
            let reach = (outlet - start).length
            var passes = [SignatureMark(shape: lane(start, turn: turn, length: reach + 24, width: 43))]
            if phase == 3 {
                passes.append(SignatureMark(shape: lane(start, turn: turn + 0.43, length: reach * 0.83 + 20, width: 33)))
            }
            return BossSignature(beats: [passes, [circle(outlet, radius: 49)]], interval: 1.04, damageScale: 0.86)
        case .hive:
            var beats = [[circle(target, radius: phase == 1 ? 66 : 71)]]
            if phase >= 2 { beats.append([circle(target - axis * 84, radius: phase == 3 ? 66 : 58)]) }
            return BossSignature(beats: beats, interval: 1.02, damageScale: 0.86)
        case .reaper:
            let sight = SignatureMark(shape: .circle(center: target, radius: 25), hits: false, cue: .hiveReaperSight)
            return BossSignature(beats: [[sight], aimedCuts(center: target, heading: axis.direction, phase: phase)],
                                 interval: 1.04)
        case .core:
            let reach = distance + 155
            if !coreNodes.isEmpty {
                let rays = coreNodes.map { node in
                    let direction = (node.point - start).normalized(or: axis)
                    let end = node.point + direction * min(265, reach)
                    return SignatureMark(shape: .lane(start: node.point, end: end, width: 43), sourceUnit: node.id)
                }
                var beats = [Array(rays.prefix(2))]
                if rays.count > 2 { beats.append(Array(rays.dropFirst(2))) }
                return BossSignature(beats: beats, interval: 0.82)
            }
            let rails = [-63.0, 63.0].map { side in
                SignatureMark(shape: lane(start, along: 9, side: side, length: reach, width: 42))
            }
            if phase == 1 { return BossSignature(beats: [rails], interval: 0.82) }
            let collar = max(MapID.hive.bossDefinition(.core).radius + 34, distance)
            let ring = SignatureMark(shape: .ring(center: start, inner: collar - 16, outer: collar + 16))
            if phase == 2 { return BossSignature(beats: [rails, [ring]], interval: 0.82) }
            let angular = [-0.42, 0.42].map { angle in
                SignatureMark(shape: lane(start, turn: angle, length: reach, width: 46))
            }
            return BossSignature(beats: [[ring], angular], interval: 0.82)
        default:
            return nil
        }
    }

    static func aimedCuts(center: BattlePoint, heading: Double, phase: Int) -> [SignatureMark] {
        let details = phase == 3 ? [(216.0, 49.0, -0.25), (191.0, 39.0, 0.75)]
            : [(216.0, phase >= 2 ? 49 : 44, -0.25)]
        return details.map { length, width, offset in
            let half = BattlePoint(angle: heading + offset) * (length / 2)
            return SignatureMark(shape: .lane(start: center - half, end: center + half, width: width))
        }
    }
}

struct AcidGlob {
    let id: Int
    let center: BattlePoint
    let damage: Double
    let started: Double
    let warningDuration: Double
}

struct HiveNestSpawn {
    let kind: EnemyKind
    let origin: BattlePoint
    let parent: Int
    let elite: CampaignEliteSpawn?
}
