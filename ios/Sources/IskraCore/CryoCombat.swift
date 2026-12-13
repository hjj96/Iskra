import Foundation

struct CryoEgg {
    let delay: Double
    let hatchling: EnemyKind
    let count: Int
}

enum CryoCombat {
    static func plan(_ boss: BossID, from start: BattlePoint, toward target: BattlePoint, phase: Int,
                     chargeReach: (Double) -> Double, blocked: (BattlePoint, Double) -> Bool) -> BossSignature? {
        let axis = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        let across = axis.perpendicular * -1
        let distance = (target - start).length
        let phase = Double(phase)

        func lane(_ origin: BattlePoint, along: Double, side: Double, turn: Double = 0,
                  length: Double, width: Double) -> AttackShape {
            let anchor = origin + axis * along + across * side
            let direction = BattlePoint(angle: axis.direction - turn)
            return .lane(start: anchor, end: anchor + direction * length, width: width)
        }

        func center(along: Double, side: Double = 0) -> BattlePoint {
            target + axis * along + across * side
        }

        func circle(along: Double, side: Double = 0, radius: Double) -> SignatureMark {
            SignatureMark(shape: .circle(center: center(along: along, side: side), radius: radius))
        }

        switch boss {
        case .serpent:
            let rails = [-76.0, 76.0].map { side in
                SignatureMark(shape: lane(target, along: -108, side: side, length: 228, width: 34 + phase * 2),
                              hits: false, field: SignatureField(duration: 1.75 + phase * 0.34, slow: 0.27))
            }
            let middle = SignatureMark(shape: lane(target, along: -110, side: 0, length: 231, width: 42 + phase * 2))
            var beats = [rails, [middle]]
            if phase == 3 { beats.append([circle(along: 68, radius: 48)]) }
            return BossSignature(beats: beats, interval: 0.79)
        case .hammer:
            let travel = chargeReach(min(290, distance + 16 + phase * 17))
            guard travel >= 31 else {
                let wallImpact = SignatureMark(shape: .circle(center: start, radius: 61))
                return BossSignature(beats: [[wallImpact]], impactDuration: 0.50)
            }
            let track = SignatureMark(shape: lane(start, along: 0, side: 0, length: travel, width: 77 + phase * 5),
                                      field: SignatureField(duration: 1 + phase * 0.28, slow: 0.34))
            return BossSignature(beats: [[track]], impactDuration: 0.50, slide: travel)
        case .warden:
            let length = max(175, distance + 89)
            let left = SignatureMark(shape: lane(start, along: 16, side: -24, turn: -0.10, length: length, width: 52))
            let right = SignatureMark(shape: lane(start, along: 16, side: phase >= 2 ? 10 : 24, turn: 0.13,
                                                 length: length + 8, width: 52 + phase * 2))
            var beats = [[left], [right]]
            if phase == 3 {
                beats.append([SignatureMark(shape: lane(start, along: 14, side: 0, length: length + 16, width: 61))])
            }
            return BossSignature(beats: beats, interval: 0.82, frontGuard: true)
        case .sluice:
            let basins = [-72.0, 72.0].map { side in
                SignatureMark(shape: .circle(center: center(along: 38, side: side), radius: 51 + phase * 4),
                              hits: false, field: SignatureField(duration: 2.35 + phase * 0.12, pull: 26 + phase * 5,
                                                                 damageScale: 0.23, kind: .waterBasin))
            }
            let islands = [(center(along: -40), 36.0), (center(along: -58, side: -20), 32), (center(along: -58, side: 20), 32)]
            let island = islands.first { !blocked($0.0, $0.1) } ?? (target, 18)
            let safe = SignatureMark(shape: .safe(center: island.0, radius: island.1), hits: false)
            return BossSignature(beats: [basins, [circle(along: 32, radius: 111 + phase * 5), safe]],
                                 interval: 0.94, damageScale: 0.84)
        case .arachna:
            let clutch = [-1.0, 1.0].compactMap { side -> SignatureMark? in
                let candidates = [center(along: 32, side: side * 78), center(along: 10, side: side * 54),
                                  center(along: -32, side: side * 73)]
                guard let location = candidates.first(where: { !blocked($0, 19) }) else { return nil }
                let charger = phase >= 2 && side == 1
                let egg = CryoEgg(delay: 3.2 - phase * 0.19, hatchling: charger ? .charger : .mini, count: charger ? 1 : 2)
                return SignatureMark(shape: .circle(center: location, radius: 19), hits: false, egg: egg)
            }
            let pulse = [circle(along: 0, radius: 49 + phase * 4)]
            return BossSignature(beats: clutch.isEmpty ? [pulse] : [clutch, pulse], interval: 1.11)
        default:
            return nil
        }
    }
}
