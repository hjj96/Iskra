import Foundation

struct EnemyCombatCue {
    let id: Int
    let kind: BattleTelegraphKind
    let shape: TelegraphShape
    let started: Double
    let duration: Double
    var vanguard: VanguardKind? = nil

    func snapshot(at time: Double) -> TelegraphState {
        TelegraphState(id: id, shape: shape, progress: min(1, (time - started) / duration), isActive: true, kind: kind, vanguard: vanguard)
    }
}

extension Battle {
    static let needleWarning = 0.40
    static let kamikazeFuse = 0.45
    static let kamikazeBlastRadius = 54.0

    var regularEnemyTelegraphs: [TelegraphState] {
        var telegraphs = enemyCombatCues.map { $0.snapshot(at: time) }
        for unit in units where unit.health > 0 {
            unit.vanguard?.appendCues(id: unit.id, reach: unit.bodyReach(padding: chassisPadding), into: &telegraphs)
            if let fuse = unit.kamikazeRemaining {
                telegraphs.append(TelegraphState(id: unit.id, shape: .circle(center: unit.position.vector,
                                                                           radius: Self.kamikazeBlastRadius),
                                                 progress: 1 - fuse / Self.kamikazeFuse, isActive: false, kind: .detonation))
            }
            let aerial = usesMountTracking && unit.kind?.isAirborne == true
            if unit.kind == .gunner || aerial, let target = unit.needleTarget {
                let muzzle = needleMuzzle(unit)
                let gap = target - muzzle
                let length = min(aerial ? 56 : 75, gap.length)
                guard length > 14 else { continue }
                let shape = TelegraphShape.lane(start: muzzle.vector, end: (muzzle + gap.normalized() * length).vector,
                                                width: 1.8)
                telegraphs.append(TelegraphState(id: unit.id, shape: shape,
                                                 progress: 1 - max(0, unit.shotCooldown) / Self.needleWarning,
                                                 isActive: false, kind: .needle))
            }
        }
        return telegraphs
    }

    func steerNeedleEnemy(at index: Int, toward direction: BattlePoint, distance: Double, dt: Double) -> BattlePoint {
        units[index].shotCooldown -= dt
        if distance >= 430 {
            units[index].needleTarget = nil
        } else if units[index].shotCooldown <= Self.needleWarning + 1e-8 {
            if let target = units[index].needleTarget {
                if units[index].shotCooldown <= 1e-8 {
                    let muzzle = needleMuzzle(units[index])
                    let aim = (target - muzzle).normalized(or: direction)
                    addShot(side: .hostile, from: muzzle, direction: aim, speed: 165, damage: units[index].damage,
                            life: 4, radius: 5, guardable: true, hostileVisual: .needle)
                    units[index].needleTarget = nil
                    units[index].shotCooldown = random.between(2.2, 2.9)
                }
            } else {
                units[index].needleTarget = position
                units[index].shotCooldown = Self.needleWarning
            }
        }

        let focus = units[index].needleTarget ?? position
        units[index].heading = (focus - units[index].position).normalized(or: direction).direction
        if distance > 250 { return direction }
        if distance < 170 { return direction * -0.8 }
        return direction.perpendicular * -0.5
    }

    // Microdrones used to fly to the player's exact position and stay
    // there until destroyed. Approach on a curve, plant the aim briefly,
    // fire at the stored point, then bank into the opposite arc. Flight
    // never pushes the pilot or turns a contact into a damage event.
    func steerInterceptor(at index: Int, toward direction: BattlePoint,
                          distance: Double, dt: Double) -> BattlePoint {
        let id = units[index].id
        let inbound = distance > 0.001 ? direction : BattlePoint(angle: Double(id % 19) * 2.4)
        let side: Double = id.isMultiple(of: 2) ? 1 : -1
        let orbit = 108 + Double(id % 4) * 13
        if distance < 55 {
            // Dashing inside an aiming pass forces it to break off.
            units[index].needleTarget = nil
            units[index].shotCooldown = max(0.82, units[index].shotCooldown)
            units[index].heading = inbound.direction
            return inbound * -0.91 + inbound.perpendicular * (side * 0.38)
        }
        let locked = units[index].needleTarget != nil
        _ = steerNeedleEnemy(at: index, toward: inbound, distance: distance, dt: dt)
        if let focus = units[index].needleTarget {
            // Braking during the warning keeps the line fixed on the floor.
            if (focus - units[index].position).length < 24 {
                units[index].needleTarget = nil
                units[index].shotCooldown = 0.82
            }
            return .zero
        }
        let retreat = locked || units[index].shotCooldown > 1.90
        let bank = retreat ? -0.84 : 0.63
        let drift = (distance - orbit - (retreat ? 30 : 0)) / 65
        let radial = min(1, max(-0.74, drift))
        let tangent = bank * side * (1 - 0.76 * abs(radial))
        let axis = inbound * radial + inbound.perpendicular * tangent
        return axis.length > 1 ? axis.normalized() : axis
    }

    func steerMedic(at index: Int, toward direction: BattlePoint, distance: Double, dt: Double) -> BattlePoint {
        units[index].shotCooldown -= dt
        if units[index].shotCooldown <= 1e-8 {
            units[index].shotCooldown = 1.2
            pulseMedic(at: index)
        }
        let stride: BattlePoint
        if distance < 190 { stride = direction * -0.9 }
        else if distance > 260 { stride = direction }
        else { stride = direction.perpendicular * 0.6 }
        units[index].heading = stride.direction
        return stride
    }

    func pulseShielder(at index: Int, dt: Double) {
        units[index].supportCooldown -= dt
        guard units[index].supportCooldown <= 1e-8 else { return }
        units[index].supportCooldown = 0.25
        let origin = units[index].position
        for target in units.indices where target != index && units[target].health > 0 && units[target].boss == nil
            && !units[target].isFieldCache && (units[target].position - origin).length <= 95 + units[target].radius {
            units[target].shieldedUntil = time + 0.35
        }
    }

    func recordKamikazeBlast(at origin: BattlePoint) {
        enemyCombatCues.append(EnemyCombatCue(id: issueID(), kind: .detonation,
                                             shape: .circle(center: origin.vector, radius: Self.kamikazeBlastRadius),
                                             started: time, duration: 0.3))
    }

    private func pulseMedic(at index: Int) {
        let origin = units[index].position
        var healed = 0
        for target in units.indices where target != index && units[target].boss == nil && !units[target].isFieldCache
            && units[target].health > 0 && units[target].health < units[target].maxHealth
            && (units[target].position - origin).length <= 120 + units[target].radius {
            let patient = units[target]
            units[target].health = min(patient.maxHealth, patient.health + patient.maxHealth * 0.1)
            let beam = TelegraphShape.lane(start: origin.vector, end: patient.position.vector, width: 1)
            enemyCombatCues.append(EnemyCombatCue(id: issueID(), kind: .repair, shape: beam, started: time, duration: 0.25))
            healed += 1
            if healed >= 7 { break }
        }
        if healed > 0 {
            let halo = TelegraphShape.circle(center: origin.vector, radius: 30)
            enemyCombatCues.append(EnemyCombatCue(id: issueID(), kind: .repair, shape: halo, started: time, duration: 0.3))
        }
    }

    func needleMuzzle(_ unit: Unit) -> BattlePoint {
        guard unit.kind == .gunner else { return unit.position }
        let pitch = 0.42
        let headingStep = Double.pi / 4
        let snapped = (unit.heading / headingStep).rounded() * headingStep
        let barrel = BattlePoint(x: 1.76 * cos(snapped),
                                 y: (1.76 * sin(snapped) * sin(pitch) + 1.22 * cos(pitch)) / 0.74)
        return unit.position + barrel * unit.radius
    }
}
