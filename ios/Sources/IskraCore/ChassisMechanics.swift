import Foundation

public enum ChassisMechanic: String, Hashable, CaseIterable, Sendable {
    case bastion, phoenix, openFrame, stabilizer, stabilizerPatch
    case tracks, ram, spiderSting, spiderLeap, turbineReversal, interrupt
    case heavyArms, miniGuns, shove, tacticalAI, radarPulse, visor, hacker, hackerCommand
    case repulsorDash, repulsorWave, slowField, decoy, cryoField
    case radiator, mineLayer, grenade, cascade, pulseBank, passiveHalo, phaseBlink
}

public extension ChassisBuild {
    var spiderIgnoresSlow: Bool { hasBranch(.legs, .c) }
    var hovers: Bool { hasBranch(.back, .c) }

    var moveSpeedMultiplier: Double {
        guard hasBranch(.legs, .e) else { return 1 }
        switch self[.legs].variant {
        case "thrust": return 1.13
        case "reverse": return 0.92
        default: return 1
        }
    }

    var dashRecoveryMultiplier: Double {
        var multiplier = 1.0
        if hasBranch(.legs, .e) {
            switch self[.legs].variant {
            case "thrust": multiplier = 1.25
            case "step": multiplier = 0.75
            default: break
            }
        }
        if hasBranch(.core, .e), self[.core].variant == "brace-release" { multiplier *= 1.15 }
        return multiplier
    }

    var dashDuration: Double {
        if hasBranch(.legs, .c, minimumRank: 5) { return 0.36 }
        if hasBranch(.legs, .e), self[.legs].variant == "step" { return 0.15 }
        return 0.22
    }

    var dashSpeedMultiplier: Double { hasBranch(.legs, .c, minimumRank: 5) ? 0.62 : 1 }

    func parameters(for mechanic: ChassisMechanic) -> WeaponStats? {
        switch mechanic {
        case .bastion:
            guard hasBranch(.core, .a) else { return nil }
            let core = self[.core]
            let thorns = core.edition?.tuning.number("thorns", default: 1) ?? 1
            var parameters: [String: Double] = ["thorns": (core.rank >= 4 ? 30 : 15) * thorns, "knockback": 160]
            if core.rank >= 4 { parameters["absorbChance"] = 0.12 }
            if core.rank == 5 {
                parameters.merge(["radius": 130, "damage": 40, "pulseKnockback": 260, "cooldown": 0.8]) { _, new in new }
            }
            return WeaponStats(parameters)
        case .phoenix:
            guard hasBranch(.core, .b) else { return nil }
            let rank = self[.core].rank
            var parameters: [String: Double] = ["cooldown": rank >= 4 ? 8 : 12, "shieldInvulnerability": 0.6]
            if rank >= 4 { parameters.merge(["radius": 120, "damage": 50, "knockback": 200]) { _, new in new } }
            if rank == 5 { parameters.merge(["reviveHealth": 0.6, "reviveInvulnerability": 2.5]) { _, new in new } }
            return WeaponStats(parameters)
        case .openFrame:
            guard hasBranch(.core, .c, minimumRank: 5) else { return nil }
            return WeaponStats(["moves": 1])
        case .stabilizer:
            let edition = self[.core].variant
            let stages = edition == "fast-brace" ? ChassisCatalog.stabilizerFast
                : edition == "deep-brace" ? ChassisCatalog.stabilizerDeep : ChassisCatalog.stabilizer
            guard let stage = parameters(.core, .e, stages) else { return nil }
            if self[.core].rank == 5 {
                return adjusted(stage, adding: ["radius": 68, "knockback": 210, "releaseCooldown": 4])
            }
            return stage
        case .stabilizerPatch:
            guard hasBranch(.core, .e), self[.core].variant == "brace-release" else { return nil }
            return ChassisCatalog.stabilizerPatch[0]
        case .tracks:
            guard hasBranch(.legs, .a) else { return nil }
            return WeaponStats(["damage": self[.legs].rank >= 4 ? 26 : 13, "cooldown": 0.3,
                                "extraReach": 10, "forwardOffset": 10, "knockback": 140])
        case .ram:
            guard hasBranch(.legs, .a, minimumRank: 5) else { return nil }
            return WeaponStats(["damage": 80, "extraReach": 14, "knockback": 360, "stun": 0.8])
        case .spiderSting:
            guard hasBranch(.legs, .c, minimumRank: 4) else { return nil }
            return WeaponStats(["count": 3, "damage": 12, "corrosion": 0.2, "cooldown": 0.5,
                                "reachPerScale": 26, "extraReach": 22])
        case .spiderLeap:
            guard hasBranch(.legs, .c, minimumRank: 5) else { return nil }
            return WeaponStats(["radius": 95, "damage": 40, "knockback": 220, "stun": 0.4,
                                "impactLife": 0.3, "webRadius": 85, "webLife": 3.2, "webTick": 0.25,
                                "invulnerability": 0.45])
        case .turbineReversal:
            guard hasBranch(.legs, .e), self[.legs].variant == "reverse" else { return nil }
            return WeaponStats(["count": 5, "radius": 62, "knockback": 180, "cooldown": 3])
        case .interrupt:
            guard let base = parameters(.legs, .f, ChassisCatalog.interrupt) else { return nil }
            switch self[.legs].variant {
            case "long-pad": return adjusted(base, scaling: ["radius": 1.18, "dashRadius": 1.18, "half": 0.8, "dashHalf": 0.8])
            case "motor-pause": return adjusted(base, scaling: ["stun": 1.45], adding: ["cooldown": 0.7])
            case "relay-pad": return adjusted(base, adding: ["cooldown": 0.55], flags: ["relay": true])
            default: return base
            }
        case .heavyArms:
            guard hasBranch(.arms, .a, minimumRank: 5) else { return nil }
            return WeaponStats(["settle": 0.7, "damageScale": 1.35])
        case .miniGuns:
            guard hasBranch(.arms, .c) else { return nil }
            let arms = self[.arms]
            let tuning = arms.edition?.tuning
            return WeaponStats([
                "count": Double((arms.rank - 2) * 2),
                "cooldown": [0.6, 0.52, 0.42][arms.rank - 3] * (tuning?.number("gun.cd", default: 1) ?? 1),
                "range": 380 * (tuning?.number("gun.range", default: 1) ?? 1),
                "speed": 560 * (tuning?.number("gun.speed", default: 1) ?? 1),
                "damage": 5.5 * (arms.rank == 5 ? 1.3 : 1) * (tuning?.number("gun.damage", default: 1) ?? 1),
                "pierce": (arms.rank == 5 ? 2 : 1) + (tuning?.number("gun.pierce") ?? 0),
                "projectileRadius": 2.4, "life": 0.8, "knockback": 10,
            ])
        case .shove:
            return parameters(.arms, .e, ChassisCatalog.shove)
        case .tacticalAI:
            guard hasBranch(.head, .a, minimumRank: 4) else { return nil }
            let rank = self[.head].rank
            var parameters: [String: Double] = ["mark": 3, "markDamageScale": 1.15]
            if rank == 5 { parameters.merge(["criticalScale": 1.15, "chainChance": 0.25]) { _, new in new } }
            return WeaponStats(parameters)
        case .radarPulse:
            guard hasBranch(.head, .b, minimumRank: 4) else { return nil }
            return WeaponStats(["cooldown": 40, "extraRewards": self[.head].rank == 5 ? 1 : 0])
        case .visor:
            guard hasBranch(.head, .c) else { return nil }
            let rank = self[.head].rank
            return WeaponStats(["damage": [14, 20, 26][rank - 3], "reach": rank == 3 ? 175 : 220,
                                "cooldown": rank == 5 ? 1 : 1.4, "beamWidth": 1.35, "beamDuration": 0.16])
        case .hacker:
            guard let base = parameters(.head, .e, ChassisCatalog.hacker) else { return nil }
            switch self[.head].variant {
            case "reach": return adjusted(base, scaling: ["range": 1.2, "life": 0.8])
            case "armored": return adjusted(base, scaling: ["hp": 1.35, "strike": 0.8, "blastDamage": 0.8])
            case "false-command": return adjusted(base, adding: ["cooldown": ChassisCatalog.hackerCommand[0].number("delay")])
            default: return base
            }
        case .hackerCommand:
            guard hasBranch(.head, .e), self[.head].variant == "false-command" else { return nil }
            return ChassisCatalog.hackerCommand[0]
        case .repulsorDash:
            guard hasBranch(.back, .c, minimumRank: 4) else { return nil }
            return WeaponStats(["damage": 60, "extraReach": 22, "knockback": 300])
        case .repulsorWave:
            guard hasBranch(.back, .c, minimumRank: 5) else { return nil }
            return WeaponStats(["damage": 16, "radius": 120, "life": 0.32, "knockback": 340,
                                "movingCooldown": 2.5, "stationaryCooldown": 5])
        case .slowField:
            guard let base = parameters(.back, .g, ChassisCatalog.slowField) else { return nil }
            switch self[.back].variant {
            case "wide-rim": return adjusted(base, scaling: ["radius": 1.2, "life": 0.85])
            case "delay-line": return adjusted(base, scaling: ["life": 1.35], adding: ["cooldown": 0.7])
            case "afterimage":
                let armTime = ChassisCatalog.slowField[2].number("armTime")
                return adjusted(base, adding: ["cooldown": 0.9, "afterimageCrit": 0.10, "afterimageDuration": 0.8,
                                               "armTime": base["armTime"] == nil ? armTime : 0])
            default: return base
            }
        case .decoy:
            return parameters(.back, .h, ChassisCatalog.decoy)
        case .cryoField:
            guard let base = parameters(.back, .j, ChassisCatalog.cryoField) else { return nil }
            switch self[.back].variant {
            case "wide": return adjusted(base, scaling: ["radius": 1.17, "life": 0.86])
            case "reserve": return adjusted(base, scaling: ["radius": 0.8, "life": 1.35])
            case "echo": return adjusted(base, adding: ["cooldown": 1.25], flags: ["echo": true])
            default: return base
            }
        case .radiator:
            return parameters(.back, .f, ChassisCatalog.radiator)
        case .mineLayer:
            return parameters(.back, .i, ChassisCatalog.mineLayer)
        case .grenade:
            return parameters(.arms, .f, ChassisCatalog.grenade)
        case .cascade:
            return parameters(.head, .f, ChassisCatalog.cascade)
        case .pulseBank:
            guard hasBranch(.back, .a) else { return nil }
            let rank = self[.back].rank
            return WeaponStats(["count": Double((rank - 2) * 2), "cooldown": 2.4, "damage": rank == 5 ? 20 : 12,
                                "initialSpeed": 260, "speed": 420, "homing": 7, "delay": 0.18,
                                "projectileRadius": 5, "life": 2.2, "pierce": 1])
        case .passiveHalo:
            guard hasBranch(.back, .b) else { return nil }
            let rank = self[.back].rank
            return WeaponStats(["radius": rank == 5 ? 72 : 48, "damage": rank >= 4 ? 8 : 5, "cooldown": 0.4, "burn": 2])
        case .phaseBlink:
            guard hasBranch(.legs, .b, minimumRank: 5) else { return nil }
            return WeaponStats(["distance": 160, "radius": 65, "damage": 55, "knockback": 200,
                                "invulnerability": 0.35, "animationDuration": 0.14])
        }
    }

    private func parameters(_ part: ChassisPart, _ branch: ChassisBranchID, _ stages: [WeaponStats]) -> WeaponStats? {
        guard hasBranch(part, branch) else { return nil }
        return stages[self[part].rank - 3]
    }

    private func adjusted(
        _ base: WeaponStats, scaling: [String: Double] = [:], adding: [String: Double] = [:], flags: [String: Bool] = [:]
    ) -> WeaponStats {
        var result = base.numbers
        for (key, scale) in scaling {
            if let value = result[key] { result[key] = value * scale }
        }
        result.merge(adding, uniquingKeysWith: +)
        return WeaponStats(result, flags: base.flags.merging(flags) { _, value in value })
    }
}
