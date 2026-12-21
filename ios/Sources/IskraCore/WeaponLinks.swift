import Foundation

public enum WeaponLink: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case meteor, focus, icebreak, support, detonator, rustsaw

    public var id: String { rawValue }
    public var weapons: [WeaponID] { [pair.0, pair.1] }

    private var pair: (WeaponID, WeaponID) {
        switch self {
        case .meteor: (.magnet, .flamer)
        case .focus: (.gravity, .missiles)
        case .icebreak: (.rail, .cryo)
        case .support: (.blaster, .drones)
        case .detonator: (.shock, .mines)
        case .rustsaw: (.saw, .nanites)
        }
    }

    public var displayName: String {
        switch self {
        case .meteor: "Метеоры"
        case .focus: "Фокус"
        case .icebreak: "Ледокол"
        case .support: "Огневая поддержка"
        case .detonator: "Детонатор"
        case .rustsaw: "Ржавые пилы"
        }
    }

    public var colorHex: String {
        switch self {
        case .meteor: "#ff7a2e"
        case .focus: "#b78bff"
        case .icebreak: "#bff6ff"
        case .support: "#7dffb0"
        case .detonator: "#ffe066"
        case .rustsaw: "#b8ff6a"
        }
    }

    public var summary: String {
        switch self {
        case .meteor:
            "Брошенные электромагнитом машины пылают на лету и взрываются огненным шаром."
        case .focus:
            "Ракеты сворачивают в сингулярность. В её поле урон взрыва ×1,65–2 по мере развития пары, радиус ×1,4. У Перехватчика налёта связка действует на наземный залп."
        case .icebreak:
            "Рельса бьёт холодом и ищет охлаждённых. Урон растёт до ×2,5 по охлаждённой цели и до ×4 по замороженной. При попадании в замороженную цель разлетаются осколки льда."
        case .support:
            "Дроны повторяют каждый выстрел бластера по той же цели."
        case .detonator:
            "Ударная волна подрывает мины, которых коснулась, — взрыв в полтора раза мощнее."
        case .rustsaw:
            "Удар пилы выпускает облачко нанитов; разъеденные машины пила режет на 60% сильнее."
        }
    }

    public func strength(in loadout: RobotLoadout) -> Double {
        let (first, second) = pair
        guard let a = loadout.strongest(first), let b = loadout.strongest(second) else { return 0 }
        func rank(_ mount: EquippedWeapon) -> Int { mount.evolution == nil ? min(8, mount.level) : 8 }
        let weakest = min(rank(a), rank(b))
        return 0.6 + 0.05 * Double(weakest)
    }

    public static func hasEquippedPartner(for weapon: WeaponID, in loadout: RobotLoadout) -> Bool {
        allCases.contains { link in
            let (first, second) = link.pair
            return (first == weapon && loadout[second] != nil) || (second == weapon && loadout[first] != nil)
        }
    }
}

public extension RobotLoadout {
    var activeWeaponLinks: [WeaponLink] { WeaponLink.allCases.filter { $0.strength(in: self) > 0 } }
}

public enum WeaponTechnique: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case returnCut, grenadeInterrupt, frozenCapture, radarGuidance, fireTail

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .returnCut: "Сверхпроводник"
        case .grenadeInterrupt: "Сбитый строй"
        case .frozenCapture: "Холодный перехват"
        case .radarGuidance: "Целеуказание"
        case .fireTail: "Огненный хвост"
        }
    }

    public var colorHex: String {
        switch self {
        case .returnCut: "#a6ffd8"
        case .grenadeInterrupt: "#ffe09a"
        case .frozenCapture: "#95e8ff"
        case .radarGuidance: "#8cebd9"
        case .fireTail: "#ffd095"
        }
    }

    public func isAvailable(in loadout: RobotLoadout, chassis: ChassisBuild) -> Bool {
        switch self {
        case .returnCut: loadout[.volt] != nil && chassis[.back].branch == .g
        case .grenadeInterrupt: loadout[.grenadeLauncher] != nil && chassis[.legs].branch == .f
        case .frozenCapture: chassis[.head].branch == .e && (loadout[.cryo] != nil || chassis[.back].branch == .j)
        case .radarGuidance: loadout[.missiles] != nil && chassis.parameters(for: .radarPulse) != nil
        case .fireTail: loadout[.flamer] != nil && chassis.snakeDrive == .legs
        }
    }
}

public struct WeaponLinkPulse: Identifiable, Equatable, Sendable {
    public let id: Int
    public let link: WeaponLink?
    public let technique: WeaponTechnique?
    public let position: Vector2
    public let time: Double
    public let duration: Double
}

extension Battle {
    public var weaponLinkEvents: [WeaponLinkPulse] {
        armory.linkPulses.filter { visualTime < $0.time + $0.duration }
    }

    func linkStrength(_ link: WeaponLink) -> Double { armoryLoadout.map { link.strength(in: $0) } ?? 0 }

    func refreshWeaponLinks() {
        armory.linkPulses.removeAll { visualTime >= $0.time + $0.duration }
        let active = Set(armoryLoadout?.activeWeaponLinks ?? [])
        for link in WeaponLink.allCases where active.contains(link) && !armory.announcedLinks.contains(link) {
            armory.linkPulses.append(WeaponLinkPulse(id: issueID(), link: link, technique: nil,
                                                     position: position.vector, time: visualTime, duration: 2.4))
        }
        armory.announcedLinks = active
        if armory.rustSawReadyAt.count > 180 { armory.rustSawReadyAt = armory.rustSawReadyAt.filter { $0.value > time } }
    }

    func showTechnique(_ technique: WeaponTechnique, at point: BattlePoint) {
        guard armory.seenTechniques.insert(technique).inserted else { return }
        armory.linkPulses.append(WeaponLinkPulse(id: issueID(), link: nil, technique: technique,
                                                 position: point.vector, time: visualTime, duration: 0.9))
    }

    func techniqueMultiplier(_ technique: WeaponTechnique, for unit: Unit) -> Double {
        guard !unit.isBossPart, !unit.isFieldCache, unit.kind?.isAirborne != true, unit.fieldElite == nil,
              unit.kind != .egg else { return 1 }
        switch technique {
        case .returnCut:
            let inField = chassisCombat.fields.contains { field in
                field.mechanic == .slowField && field.behavior == .slow && field.age < field.duration
                    && (unit.position - field.center).length <= field.radius
            }
            return inField ? 1.35 : 1
        case .grenadeInterrupt:
            return chassisCombat.exposure[unit.id, default: 0] > time ? 1.25 : 1
        case .frozenCapture:
            return unit.freezeUntil > time ? 1.30 : 1
        case .radarGuidance, .fireTail:
            return 1
        }
    }

    func noteWeaponChill(at index: Int, duration: Double = 1.2) {
        units[index].chilledUntil = max(units[index].chilledUntil, time + duration)
    }

    func preferredIcebreakerTarget(in candidates: [Int]) -> Int? {
        guard linkStrength(.icebreak) > 0 else { return nil }
        return candidates.first { units[$0].freezeUntil > time }
            ?? candidates.first { units[$0].chilledUntil > time }
    }

    func hitWithIcebreaker(_ mount: EquippedWeapon, damage: Double, at index: Int, strength: Double,
                           direction: BattlePoint = .zero, knockback: Double = 0, stun: Double = 0) {
        let unit = units[index]
        let frozen = unit.freezeUntil > time
        let chilled = frozen || unit.chilledUntil > time
        guard let hit = applyWeaponDamage(damage, to: index, source: .weapon(mount.weapon)) else { return }
        shove(hit, direction: direction, force: knockback)
        if strength > 0 { applyStatusChill(0.3, frost: 30, freezeDuration: 1.2, to: hit) }
        applyStatusShock(stun, to: hit)
        guard strength > 0, chilled else { return }
        applyWeaponDamage(damage * (frozen ? 3 : 1.5) * strength, to: index, critical: false, source: .link(.icebreak))
        let radius = frozen ? 64 * armoryArea : unit.radius * 0.8
        emitWeapon(frozen ? .blast : .impact, mount, from: unit.position, radius: radius, duration: 0.28, link: .icebreak)
        if frozen {
            for target in targets(from: unit.position, within: radius, excluding: [unit.id]) {
                if let neighbor = applyWeaponDamage(damage * 0.4 * strength, to: target, critical: false, source: .link(.icebreak)) {
                    applyStatusChill(0.3, frost: 30, to: neighbor)
                }
            }
        }
    }

    private func linkGravityWell(near origin: BattlePoint, within range: Double) -> WeaponField? {
        armory.fields.filter { field in
            field.mount.weapon == .gravity && (field.behavior == .gravity || field.behavior == .horizon)
                && field.age < field.duration && (field.center - origin).length < range
        }.min { ($0.center - origin).length < ($1.center - origin).length }
    }

    func focusedRocketTarget(from origin: BattlePoint, within range: Double, groundOnly: Bool) -> Int? {
        guard linkStrength(.focus) > 0, let well = linkGravityWell(near: origin, within: range) else { return nil }
        return targets(from: well.center, within: well.radius + (groundOnly ? 14 : 30), groundOnly: groundOnly).first
    }

    func focusedRocketStrength(at point: BattlePoint, flight: WeaponFlight) -> Double {
        let strength = linkStrength(.focus)
        guard strength > 0, flight.style == .rocket, !flight.interceptorAirLock,
              let well = linkGravityWell(near: point, within: 260), (well.center - point).length < well.radius + 14 else { return 0 }
        return strength
    }

    func droneLinkVolley(target: Int, damage: Double) {
        let strength = linkStrength(.support)
        guard strength > 0, let drones = armoryLoadout?.strongest(.drones), units[target].health > 0 else { return }
        let stats = combatStats(for: drones)
        let positions = dronePositions(drones, stats)
        let count = drones.evolution == .halo ? (positions.count + 1) / 2 : positions.count
        let escort = drones.evolution == .wingpair
        for (port,pose) in positions.prefix(min(4, count)).enumerated() {
            let origin=pose.0
            let direction = (units[target].position - origin).normalized(or: facing)
            fireProjectile(drones, style: .bolt, from: origin + direction * (escort ? 7 : 0), direction: direction, speed: 520,
                           damage: damage * 0.7 * strength,
                           life: escort ? stats.number("range") / 520 + 0.16 : 1.1, radius: escort ? 3.4 : 3,
                           mountedOrigin: false, mountPort:.escort(port)) { flight in
                let launch = origin + direction * (escort ? 7 : 0)
                flight.launch = launch
                flight.projectedAim = ProjectileAim(from:launch,at:units[target],speed:520,radius:escort ? 3.4:3)
                flight.link = .support
                flight.altitude = escort ? 13.2 : 8
                flight.knockback = escort ? 24 : 20
            }
        }
    }

    private var linkBurnMultiplier: Double { 1 + chassisAttributes[.burn] + prototypeInnateAttributes[.burn] }

    func landMeteor(at point: BattlePoint, excluding captive: Int, flight: WeaponFlight, damage: Double) {
        let strength = linkStrength(.meteor)
        guard strength > 0 else { return }
        let radius = 60 * armoryArea
        emitWeapon(.blast, flight.mount, from: point, radius: radius, duration: 0.36, link: .meteor)
        for index in targets(from: point, within: radius, excluding: [captive]) {
            if let hit = applyWeaponDamage(damage * 1.2 * strength, to: index, source: .link(.meteor)) {
                applyBurn(5 * linkBurnMultiplier, mount: flight.mount, to: hit)
            }
            shove(index, direction: (units[index].position - point).normalized(), force: 140)
        }
        if armory.fields.filter({ $0.link == .meteor }).count < 8 {
            addField(WeaponField(id: issueID(), mount: flight.mount, behavior: .cloud, center: point,
                                 duration: 1.4, radius: 32 * armoryArea, damage: 4 * weaponPower,
                                 interval: 0.3, link: .meteor))
        }
    }

    func applyMeteorPool(at index: Int, mount: EquippedWeapon) {
        applyBurn(4 * linkBurnMultiplier, mount: mount, to: index)
    }

    func rustSawHit(at index: Int, mount: EquippedWeapon, damage: Double) {
        let strength = linkStrength(.rustsaw)
        guard strength > 0 else { return }
        let enemy = units[index]
        if enemy.health > 0, enemy.corrosionUntil > time {
            applyWeaponDamage(damage * 0.6 * strength, to: index, critical: false, source: .link(.rustsaw))
        }
        guard armory.rustSawReadyAt[enemy.id, default: 0] <= time else { return }
        armory.rustSawReadyAt[enemy.id] = time + 0.4
        guard armory.fields.filter({ $0.link == .rustsaw }).count < 10 else { return }
        addField(WeaponField(id: issueID(), mount: mount, behavior: .cloud, center: enemy.position,
                             duration: 2, radius: 30 * armoryArea, damage: 3 * weaponPower,
                             interval: 0.4, link: .rustsaw))
    }

    func shockRadius(_ field: WeaponField, age: Double) -> Double {
        let span = max(0.01, field.duration - field.delay)
        let progress = min(1, max(0, (age - field.delay) / span))
        return field.radius * (usesMountTracking && !replaysPreviousArmory
            ? PressureWave.radial(progress) : 1 - pow(1 - progress, 3))
    }

    func shockLinkedMines(in fields: [WeaponField], dt: Double) -> Set<Int> {
        guard linkStrength(.detonator) > 0 else { return [] }
        let waves = fields.filter { $0.behavior == .shock || $0.behavior == .faultlineLink }
        guard !waves.isEmpty else { return [] }
        return Set(fields.lazy.filter { mine in
            guard mine.behavior == .mine, mine.age < mine.duration,
                  mine.mount.evolution != .trailmine || mine.age + dt >= mine.delay else { return false }
            return waves.contains { wave in
                let offset = mine.center - wave.center
                guard wave.age + dt >= wave.delay, wave.age < wave.duration else { return false }
                if wave.behavior == .shock {
                    return offset.length <= self.shockRadius(wave, age: wave.age + dt)
                }
                if wave.damage > 0 {
                    return PressureWave.Sweep(wave, age: wave.age + dt, step: dt)
                        .crosses(offset, axis: wave.offset, radius: 0)
                }
                let from = min(1, wave.age / wave.duration)
                let to = min(1, (wave.age + dt) / wave.duration)
                let distance = offset.dot(wave.offset)
                return distance >= wave.trigger * (1 - pow(1 - from, 2))
                    && distance <= wave.trigger * (1 - pow(1 - to, 2))
                    && abs(offset.dot(wave.offset.perpendicular)) <= wave.radius
            }
        }.map(\.id))
    }
}
