import Foundation

public enum WeaponMountPort: Equatable, Hashable, Sendable {
    case belt(Int), rocket(Int), triangle(Int), chamber(Int)

    public func sourceAnchor(in slot: MountSlot) -> String? {
        switch self {
        case .belt(let index): "\(slot.rawValue)Belt\(index)"
        case .rocket(let index): index == 0 ? nil : "\(slot.rawValue)Rocket\(index + 1)"
        case .triangle(let index): "\(slot.rawValue)Triangle\(index)"
        case .chamber: nil
        }
    }
}

public enum WeaponMountAction: Equatable, Sendable {
    case recoil(WeaponMountPort?)
    case charge(Int)
    case ignite
    case spin(Double)
    case reloadTube(Int)

    fileprivate func replaces(_ previous: Self) -> Bool {
        switch (self, previous) {
        case (.reloadTube(let tube), .reloadTube(let prior)): tube == prior
        case (.reloadTube, _), (_, .reloadTube): false
        default: true
        }
    }
}

public struct WeaponMountSignal: Equatable, Sendable {
    public let slot: MountSlot
    public let weapon: WeaponID
    public let evolution: EvolutionID?
    public let action: WeaponMountAction
    public let heading: Double
    public let startedAt: Double
    public let duration: Double

    public init(slot: MountSlot, weapon: WeaponID, evolution: EvolutionID?, action: WeaponMountAction,
                heading: Double, startedAt: Double, duration: Double) {
        self.slot = slot
        self.weapon = weapon
        self.evolution = evolution
        self.action = action
        self.heading = heading
        self.startedAt = startedAt
        self.duration = duration
    }

    public func progress(at time: Double) -> Double {
        min(1, max(0, (time - startedAt) / duration))
    }
}

extension Battle {
    var weaponMountSignals: [WeaponMountSignal] {
        var signals = armory.mountSignals.filter { signal in
            if signal.evolution == .siegeSlug, case .charge = signal.action { return false }
            guard visualTime - signal.startedAt < signal.duration,
                  let mount = armoryLoadout?[signal.slot] else { return false }
            return mount.weapon == signal.weapon && mount.evolution == signal.evolution
        }
        if let siegeAim = siegeAimCue, let mount = armoryLoadout?[siegeAim.slot] {
            let duration = mount.stats.number("windup")
            signals.append(.init(slot: mount.slot, weapon: mount.weapon, evolution: mount.evolution, action: .charge(0),
                                 heading: siegeAim.heading, startedAt: visualTime - siegeAim.progress * duration, duration: duration))
        }
        return signals
    }

    func animateMount(_ mount: EquippedWeapon, action: WeaponMountAction, heading: Double, duration: Double) {
        guard duration > 0 else { return }
        armory.mountSignals.removeAll { $0.slot == mount.slot && action.replaces($0.action) }
        armory.mountSignals.append(WeaponMountSignal(slot: mount.slot, weapon: mount.weapon, evolution: mount.evolution,
                                                     action: action, heading: heading, startedAt: visualTime, duration: duration))
    }

    func rocketTubeCount(for mount: EquippedWeapon) -> Int {
        mount.evolution == .skyguard ? 2 : [1, 2, 2, 3][mount.stage - 1]
    }
}
