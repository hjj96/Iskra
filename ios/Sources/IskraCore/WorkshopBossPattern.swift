import Foundation

/// A duel attack freezes the plan at the start of the windup. Ground positions,
/// telegraphs and damage all use the same path for each attacker.
struct WorkshopBossPattern {
    struct Frame {
        let marks: [Mark]
        let progress: Double
        let isActive: Bool
        let title: String
        let hint: String
        let pass: Int
        let passCount: Int
    }

    struct Mark {
        let shape: AttackShape
        let kind: BattleTelegraphKind
        let progress: Double
        let isActive: Bool
        let pass: Int
    }

    private struct Pass {
        let part: Int
        let start: Double
        let warning: Double
        let duration: Double
        let origin: BattlePoint
        let destination: BattlePoint
        let width: Double
        let weapon: WorkshopTwinWeapon?

        var heading: Double { (destination - origin).direction }
        var activeStart: Double { start + warning }
        var end: Double { activeStart + duration }

        func isActive(at age: Double) -> Bool { age >= activeStart && age < end }

        func progress(at age: Double) -> Double {
            min(1, max(0, isActive(at: age) ? (age - activeStart) / duration : (age - start) / warning))
        }

        func position(at age: Double) -> BattlePoint {
            let time = min(1, max(0, (age - activeStart) / duration))
            return origin + (destination - origin) * time
        }

        var warningShape: AttackShape {
            if weapon == .flame {
                return .fan(start: origin, end: destination, nearWidth: 18, farWidth: width)
            }
            return .lane(start: origin, end: destination, width: width)
        }

        func sweptShape(from startAge: Double, to endAge: Double) -> AttackShape {
            if weapon != nil { return warningShape }
            // A detached arm can touch a short segment on either side of its ground pivot.
            let path = destination - origin
            let length = path.length
            let axis = path.normalized()
            let front = min(length, (position(at: endAge) - origin).length + 13)
            let back = max(0, (position(at: startAge) - origin).length - 13)
            return .lane(start: origin + axis * back, end: origin + axis * front, width: width)
        }
    }

    private static let splitDuration = 0.34
    private static let assemblyDuration = 0.62
    private static let shoulderHeight = 31.0

    private let boss: BossID
    private let aim: Double
    private var passes: [Pass]
    private let anchors: [BattlePoint]
    let recoveryDuration: Double

    var warningDuration: Double { passes.first?.activeStart ?? 0 }
    var activeDuration: Double { finishAge - warningDuration }
    private var finishAge: Double { passes.last?.end ?? 0 }

    init(boss: BossID, center: BattlePoint, partner: BattlePoint?, target: BattlePoint, aim: Double, phase: Int) {
        self.boss = boss
        self.aim = aim
        let front = BattlePoint(angle: aim)
        let evolved = phase >= 2
        let definition = boss.data
        recoveryDuration = definition.recoveryDuration

        switch boss {
        case .twins:
            guard let partner else {
                anchors = [center, center]
                passes = []
                return
            }
            anchors = [center, partner]
            let lead = evolved ? 1 : 0
            let first = Self.twinPass(part: lead, start: 0, warning: definition.telegraphDuration,
                                      body: anchors[lead], target: target, fallback: front)
            let second = Self.twinPass(part: 1 - lead, start: first.end - (evolved ? 0.16 : 0),
                                       warning: evolved ? 0.90 : 0.88, body: anchors[1 - lead],
                                       target: target, fallback: front)
            passes = [first, second]
        case .breaker:
            anchors = [-1.0, 1.0].map { side in center - front.perpendicular * side * 36 }
            let flanks = [-1.0, 1.0].map { side in
                Self.inset(center - front.perpendicular * side * 88 + front * 22, margin: 24)
            }
            let lead = evolved ? 1 : 0
            let first = Self.pass(part: lead, start: Self.splitDuration, warning: definition.telegraphDuration,
                                  duration: 0.44, origin: flanks[lead], target: target,
                                  front: front, width: 35, overshoot: 27, inset: 24)
            // Phase II reveals the second trajectory while the first arm is in flight.
            let second = Self.pass(part: 1 - lead, start: first.end - (evolved ? 0.22 : 0),
                                   warning: evolved ? 0.88 : 0.84, duration: 0.44,
                                   origin: flanks[1 - lead], target: target,
                                   front: front, width: 35, overshoot: 27, inset: 24)
            passes = [first, second]
        default:
            anchors = [center, center]
            passes = []
        }
    }

    func frame(at age: Double) -> Frame? {
        guard age >= 0, let index = passes.firstIndex(where: { age < $0.end }) else { return nil }
        let pass = passes[index]
        let active = pass.isActive(at: age)
        let marks = passes.enumerated().compactMap { offset, step -> Mark? in
            guard age >= step.start, age < step.end else { return nil }
            let active = step.isActive(at: age)
            let shape = active ? step.sweptShape(from: max(step.activeStart, age - 1.0 / 60), to: age)
                : step.warningShape
            return Mark(shape: shape, kind: step.weapon?.telegraphKind ?? .breakerStrike,
                        progress: step.progress(at: age), isActive: active, pass: offset)
        }
        let title: String
        let hint: String
        if let weapon = pass.weapon {
            switch weapon {
            case .flame:
                title = "Огнемёт Жара"
                hint = "Выйдите вбок из веера огня"
            case .cryo:
                title = "Криолуч Инея"
                hint = "Шагните поперёк луча. Попадание замедляет"
            }
        } else if age < Self.splitDuration {
            title = "Размыкание плеч"
            hint = "Следите за обеими секциями"
        } else {
            title = pass.part == 0 ? "Удар левой секции" : "Удар правой секции"
            hint = "Выйдите из полосы удара"
        }
        return Frame(marks: marks, progress: pass.progress(at: age), isActive: active,
                     title: title, hint: hint, pass: index, passCount: passes.count)
    }

    func attackPart(for pass: Int) -> Int { passes[pass].part }

    /// The follow-up commits before its first visible warning, then stays fixed through the burst.
    mutating func retargetSecondShot(from startAge: Double, to endAge: Double, toward target: BattlePoint) {
        guard boss == .twins, passes.count == 2 else { return }
        let second = passes[1]
        guard startAge < second.start, endAge >= second.start else { return }
        passes[1] = Self.twinPass(part: second.part, start: second.start, warning: second.warning,
                                  body: anchors[second.part], target: target, fallback: BattlePoint(angle: aim))
    }

    func strike(at point: BattlePoint, from startAge: Double, to endAge: Double) -> [Int] {
        guard endAge >= startAge else { return [] }
        return passes.enumerated().compactMap { index, pass in
            guard endAge >= pass.activeStart, startAge < pass.end,
                  pass.sweptShape(from: startAge, to: endAge).contains(point) else { return nil }
            return index
        }
    }

    func position(of part: Int, at age: Double) -> BattlePoint {
        guard let pass = passes.first(where: { $0.part == part }) else { return anchors[part] }
        let anchor = anchors[part]
        guard boss == .breaker else { return anchor }
        if age < Self.splitDuration {
            return anchor + (pass.origin - anchor) * Self.ease(age / Self.splitDuration)
        }
        if age >= finishAge {
            return pass.destination + (anchor - pass.destination) * Self.ease((age - finishAge) / Self.assemblyDuration)
        }
        return pass.position(at: age)
    }

    func heading(of part: Int, at age: Double) -> Double {
        guard let pass = passes.first(where: { $0.part == part }) else { return aim }
        guard boss == .breaker else { return pass.heading }
        let turn = atan2(sin(pass.heading - aim), cos(pass.heading - aim))
        return aim + turn * separation(at: age)
    }

    func height(of part: Int, at age: Double) -> Double {
        let active = passes.first { $0.part == part && $0.isActive(at: age) }
        let dip = active.map { 11 * sin(.pi * $0.progress(at: age)) } ?? 0
        return Self.shoulderHeight + 14 * separation(at: age) - dip
    }

    func partsAreDetached(at age: Double) -> Bool {
        boss == .breaker && age > 0 && age < finishAge + Self.assemblyDuration
    }

    func exposesBreakerDrive(at age: Double) -> Bool {
        guard boss == .breaker, passes.count == 2, let first = passes.first else { return false }
        return age >= first.end && age < finishAge + recoveryDuration
    }

    func bodyFrame(of part: Int, at age: Double) -> (stage: BossPoseStage?, progress: Double) {
        guard age >= 0, !passes.isEmpty else { return (nil, 0) }
        if age >= finishAge {
            if age < finishAge + recoveryDuration { return (.recover, (age - finishAge) / recoveryDuration) }
            return (nil, 0)
        }
        guard let pass = passes.first(where: { $0.part == part }), age >= pass.start, age < pass.end else { return (nil, 0) }
        return (pass.isActive(at: age) ? .active : .wind, pass.progress(at: age))
    }

    private func separation(at age: Double) -> Double {
        if age < Self.splitDuration { return Self.ease(age / Self.splitDuration) }
        if age >= finishAge { return 1 - Self.ease((age - finishAge) / Self.assemblyDuration) }
        return 1
    }

    private static func ease(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func twinPass(part: Int, start: Double, warning: Double, body: BattlePoint,
                                 target: BattlePoint, fallback: BattlePoint) -> Pass {
        let weapon: WorkshopTwinWeapon = part == 0 ? .flame : .cryo
        let offset = target - body
        let distance = offset.length
        let bearing = offset.normalized(or: fallback).direction
        // Rotate the rig just enough for the line from its side-mounted muzzle to cross the target.
        let aimCorrection = distance > abs(weapon.muzzleAcross) ? asin(weapon.muzzleAcross / distance) : 0
        let axis = BattlePoint(angle: bearing + aimCorrection)
        let muzzle = body + axis * weapon.muzzleForward - axis.perpendicular * weapon.muzzleAcross
        let reach = weapon == .flame ? 163.0 : 218.0
        return Pass(part: part, start: start, warning: warning, duration: weapon == .flame ? 0.72 : 0.50,
                    origin: muzzle, destination: muzzle + axis * reach, width: weapon == .flame ? 86 : 28,
                    weapon: weapon)
    }

    private static func pass(part: Int, start: Double, warning: Double, duration: Double, origin: BattlePoint,
                             target: BattlePoint, front: BattlePoint, width: Double,
                             overshoot: Double, inset: Double) -> Pass {
        let aimed = (target - origin).normalized(or: front)
        let travel = min(225, max(65, (target - origin).length + overshoot))
        var destination = Self.inset(origin + aimed * travel, margin: inset)
        if (destination - origin).length < 20 {
            // At a wall, rake along it instead of drawing a collapsed strike.
            let tangent = aimed.perpendicular * 65
            let left = Self.inset(origin + tangent, margin: inset)
            let right = Self.inset(origin - tangent, margin: inset)
            destination = (left - origin).length >= (right - origin).length ? left : right
        }
        return Pass(part: part, start: start, warning: warning, duration: duration, origin: origin,
                    destination: destination, width: width, weapon: nil)
    }

    private static func inset(_ point: BattlePoint, margin: Double) -> BattlePoint {
        let horizontal = WorkshopPracticeScenario.halfWidth - margin
        let vertical = WorkshopPracticeScenario.halfHeight - margin
        return BattlePoint(x: min(horizontal, max(-horizontal, point.x)),
                           y: min(vertical, max(-vertical, point.y)))
    }
}
