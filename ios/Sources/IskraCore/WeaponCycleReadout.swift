public enum WeaponCyclePhase: Equatable, Sendable {
    case passive, ready, charging, active, cooldown
}

public struct WeaponCycleReadout: Equatable, Identifiable, Sendable {
    public let mount: EquippedWeapon
    public let phase: WeaponCyclePhase
    public let chargeTenths: Int
    public let canEvolve: Bool

    public var id: MountSlot { mount.slot }

    init(mount: EquippedWeapon, state: MountedWeaponRuntime?, canEvolve: Bool) {
        self.mount = mount
        self.canEvolve = canEvolve
        var measuredCharge = 10
        switch mount.weapon {
        case .mines, .drones, .deflector:
            phase = .passive
        default:
            if let state, Self.isCharging(mount.weapon, state: state) {
                phase = .charging
            } else if let state, state.active > 0 || state.shots > 0 || state.triangle.activeToken != nil
                || state.triangle.repeatAt != nil {
                phase = .active
            } else if let state, state.cooldown > 0, state.cycleDuration > Self.targetRetryDuration(mount.weapon) {
                phase = .cooldown
                measuredCharge = min(9, max(0, Int(((1 - state.cooldown / state.cycleDuration) * 10).rounded(.down))))
            } else {
                phase = .ready
            }
        }
        chargeTenths = measuredCharge
    }

    private static func isCharging(_ weapon: WeaponID, state: MountedWeaponRuntime) -> Bool {
        (weapon == .rail || weapon == .cannon) && state.shots > 0 && state.fired == 0 && state.pulse > 0
    }

    private static func targetRetryDuration(_ weapon: WeaponID) -> Double {
        switch weapon {
        case .volt: 0.2
        case .magnet: 0.25
        default: 0
        }
    }
}

/// Keep the entire firing cycle per socket. Only the icon is shared by
/// weapons that have the same level, evolution and edition.
public struct WeaponCycleGroup: Identifiable, Equatable, Sendable {
    public let mount: EquippedWeapon
    public private(set) var members: [WeaponCycleReadout]
    public var id: MountSlot { mount.slot }
    public var canEvolve: Bool { members.contains(where: \.canEvolve) }

    public static func grouped(_ readouts: [WeaponCycleReadout]) -> [Self] {
        var groups: [Self] = []
        groups.reserveCapacity(readouts.count)
        for cycle in readouts {
            let item = cycle.mount
            if let index = groups.firstIndex(where: { group in
                group.mount.weapon == item.weapon && group.mount.level == item.level
                    && group.mount.evolution == item.evolution && group.mount.variant == item.variant
            }) {
                groups[index].members.append(cycle)
            } else {
                groups.append(Self(mount: item, members: [cycle]))
            }
        }
        return groups
    }
}

extension Battle {
    func weaponCycleReadouts(goldTrophies: Int, progression: ArmoryProgression) -> [WeaponCycleReadout] {
        guard let loadout = armoryLoadout else { return [] }
        let evolves = goldTrophies > 0
        let ranks = catalystRanks
        return MountSlot.allCases.compactMap { slot in
            guard let mount = loadout[slot] else { return nil }
            let canEvolve = evolves && !loadout.eligibleEvolutions(of: mount.weapon, at: mount.slot, catalystRanks: ranks, progression: progression).isEmpty
            return WeaponCycleReadout(mount: mount, state: armory.weapons[mount.slot], canEvolve: canEvolve)
        }
    }
}
