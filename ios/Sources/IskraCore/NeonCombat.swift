import Foundation

enum NeonCombat {
    static let wardenSupportLimit = 5

    static func plan(_ boss: BossID, from start: BattlePoint, toward target: BattlePoint, phase: Int,
                     wardenSupportBudget: Int = wardenSupportLimit,
                     beamReach: (BattlePoint, Double, Double) -> Double,
                     freePosition: (BattlePoint, Double) -> BattlePoint) -> BossSignature? {
        let axis = (target - start).normalized(or: BattlePoint(x: 1, y: 0))
        let across = axis.perpendicular * -1
        let distance = (target - start).length
        let radius = MapID.neon.bossDefinition(boss).radius

        func lane(_ origin: BattlePoint, along: Double, side: Double, turn: Double = 0,
                  length: Double, width: Double) -> AttackShape {
            let point = origin + axis * along + across * side
            let direction = BattlePoint(angle: axis.direction - turn)
            return .lane(start: point, end: point + direction * length, width: width)
        }

        func ring(_ radius: Double, width: Double) -> SignatureMark {
            SignatureMark(shape: .ring(center: start, inner: max(0, radius - width), outer: radius + width))
        }

        switch boss {
        case .dockkeeper:
            let rails = [-78.0, 78.0].map { side in
                let rail = lane(target, along: -135, side: side, length: 270, width: 34 + Double(phase) * 2)
                let current = SignatureField(duration: 2.45 + Double(phase) * 0.32, damageScale: 0.38, kind: .liveRail)
                return SignatureMark(shape: rail, hits: false, field: current)
            }
            let transverse = SignatureMark(shape: lane(target, along: 0, side: -114, turn: .pi / 2, length: 228, width: 50))
            var beats = [rails, [transverse]]
            if phase == 3 {
                beats.append([SignatureMark(shape: lane(target, along: -122, side: 0, length: 244, width: 44))])
            }
            return BossSignature(beats: beats, interval: 0.92, damageScale: 0.78)
        case .serpent:
            let range = max(130, distance + 112)
            func wire(_ turn: Double) -> SignatureMark {
                let width = turn == 0 ? 48.0 : 36.0
                let direction = BattlePoint(angle: axis.direction - turn)
                let reach = beamReach(direction, width / 2, range)
                let mark = lane(start, along: 0, side: 0, turn: turn, length: max(0.01, reach), width: width)
                return SignatureMark(shape: mark, grounded: reach < range - 1)
            }
            var beats = [[wire(0)]]
            if phase == 2 { beats.append([wire(axis.y <= 0 ? 0.55 : -0.55)]) }
            if phase == 3 { beats.append([-0.53, 0.53].map(wire)) }
            return BossSignature(beats: beats, interval: 0.82, damageScale: 0.85)
        case .arachna:
            let duration = phase >= 2 ? 4.65 : 3.55
            let webs = [-1.0, 1.0].map { side in
                SignatureMark(shape: .circle(center: target + axis * (side * 55) + across * (side * 82),
                                             radius: phase >= 2 ? 52 : 45),
                              hits: false, field: SignatureField(duration: duration, kind: .web))
            }
            let impact = SignatureMark(shape: .circle(center: target, radius: phase == 3 ? 59 : 54),
                                       field: phase == 3 ? SignatureField(duration: 2.8, kind: .web) : nil)
            return BossSignature(beats: [webs, [impact]], interval: 0.94, damageScale: 0.84)
        case .warden:
            let sides = phase == 1 ? [1.0] : [-1.0, 1.0]
            let beacons = sides.prefix(max(0, wardenSupportBudget)).map { side in
                let point = freePosition(target + axis * 16 + across * (side * 71), 29)
                return SignatureMark(shape: .circle(center: point, radius: 19), hits: false, reinforcement: .gunner)
            }
            let beam = SignatureMark(shape: lane(start, along: 8, side: 0, length: distance + 106, width: 49))
            var beats = beacons.isEmpty ? [[beam]] : [beacons, [beam]]
            if phase == 3 { beats.append([ring(max(radius + 53, distance), width: 18)]) }
            return BossSignature(beats: beats, interval: 1.10, damageScale: 0.73)
        case .reaper:
            let firstRadius = max(radius + 42, distance)
            var beats = [[ring(firstRadius, width: 19 + Double(phase))]]
            if phase == 2 { beats.append([SignatureMark(shape: .circle(center: target + axis * 74, radius: 44))]) }
            if phase == 3 { beats.append([ring(max(radius + 25, firstRadius - 64), width: 17)]) }
            return BossSignature(beats: beats, interval: 0.82, damageScale: 0.96)
        default:
            return nil
        }
    }

    static func canParryReaper(_ shape: AttackShape, at position: BattlePoint, dashDirection: BattlePoint?,
                              phaseBlink: ChassisPhaseBlinkTrace?, time: Double) -> Bool {
        guard case .ring(let center, let inner, let outer) = shape else { return false }
        if let dashDirection {
            let radial = (position - center).normalized()
            return shape.contains(position) && abs(radial.dot(dashDirection)) >= 0.30
        }
        guard let phaseBlink, (0 ... 0.035).contains(time - phaseBlink.started) else { return false }
        let edge = phaseBlink.destination - phaseBlink.origin
        let lengthSquared = edge.dot(edge)
        guard lengthSquared > 1e-8 else { return false }
        let offset = phaseBlink.origin - center
        let nearestFraction = min(1, max(0, -offset.dot(edge) / lengthSquared))
        let nearest = offset + edge * nearestFraction
        let end = phaseBlink.destination - center
        return nearest.dot(nearest) < outer * outer && max(offset.dot(offset), end.dot(end)) >= inner * inner
    }
}
