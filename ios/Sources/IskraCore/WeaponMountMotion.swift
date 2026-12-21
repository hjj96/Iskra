import Foundation

public enum WeaponMountPort: Equatable, Hashable, Sendable {
    case belt(Int), rocket(Int), triangle(Int), chamber(Int), voltWing(left: Bool), flame(rear: Bool)
    case cryoAux(fork: Bool), nova(Int), escort(Int)

    public func sourceAnchor(in slot: MountSlot) -> String? {
        switch self {
        case .belt(let index): "\(slot.rawValue)Belt\(index)"
        case .rocket(let index): index == 0 ? nil : "\(slot.rawValue)Rocket\(index + 1)"
        case .triangle(let index): "\(slot.rawValue)Triangle\(index)"
        case .voltWing(let left): slot.rawValue + (left ? "VoltL" : "VoltR")
        case .chamber, .escort: nil
        case .nova(let index): slot.rawValue + (index % 3 == 0 ? "" : "Jet\(index % 3)")
        case .cryoAux(let fork): slot.rawValue + (fork ? "CryoFork1" : "CryoAux")
        case .flame(let rear): slot.rawValue + (rear ? "Rear" : "")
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
    func weaponMountSignals(for siegeAims: [SiegeAimCue]) -> [WeaponMountSignal] {
        var signals = armory.mountSignals.filter { signal in
            if signal.evolution == .siegeSlug, case .charge = signal.action { return false }
            guard visualTime - signal.startedAt < signal.duration,
                  let mount = armoryLoadout?[signal.slot] else { return false }
            return mount.weapon == signal.weapon && mount.evolution == signal.evolution
        }
        if let loadout = armoryLoadout {
            for mount in loadout.weapons where mount.weapon == .rail {
                guard let state = armory.weapons[mount.slot], let coil = state.railPrimer,
                      state.pulse > 0, mount.evolution == state.evolution else { continue }
                signals.append(.init(slot:mount.slot,weapon:.rail,evolution:mount.evolution,action:.charge(0),
                                     heading:state.aim.direction,startedAt:visualTime-coil.elapsed(state.pulse),
                                     duration:coil.duration))
            }
        }
        for siegeAim in siegeAims {
            guard let mount = armoryLoadout?[siegeAim.slot] else { continue }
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

/// Bounded local joint travel. The torso may turn through ±π while two
/// independent couplings finish a burst. Integrate the short arc only.
struct MountSwivel {
    private var bearing: Double = 0
    private var hold: Double = 0
    private(set) var turn: Double = 0

    mutating func track(_ aim: BattlePoint, for seconds: Double = 0.21) {
        guard aim.x.isFinite && aim.y.isFinite, aim.dot(aim) > 0 else { return }
        bearing = aim.direction
        hold = seconds
    }

    mutating func advance(slot: MountSlot, torso: Double, dt: Double) {
        guard dt > 0, hold > 0 || turn != 0 else { return }
        let arm = slot == .armL || slot == .armR
        let sign = slot == .armL || slot == .shL ? 1.0 : -1.0
        let delta = bearing - torso
        let local = atan2(sin(delta), cos(delta))
        // Inward travel is shorter so a forearm never crosses the core.
        let reach = arm ? 0.40 : 0.31
        let fold = arm ? 0.24 : 0.19
        let axis = arm ? 0.05 : 0
        let desired = hold > 0 && abs(local) < 1.58
            ? sign * min(reach, max(-fold, sign * local - axis)) : 0
        let attack = min(hold, dt)
        turn += (desired - turn) * (1 - exp(-attack * 25))
        turn *= exp(-(dt - attack) * 12)
        hold = max(0, hold - dt)
        if hold == 0 && abs(turn) < 0.002 { turn = 0 }
    }
}

extension Battle {
    /// Prefer a nearby target in each socket's field of view. Leave lone
    /// enemies and the primary boss lock untouched. No extra random rolls.
    func spreadPairedFire(_ mount: EquippedWeapon, among targets: inout [Int]) {
        guard targets.count >= 2, let first = targets.first, !units[first].isBossActor,
              let loadout = armoryLoadout, loadout.singleMount(of: mount.weapon) == nil else { return }
        let forward = units[first].position - position
        let nearest = forward.length
        guard nearest > 1 else { return }
        let axis = forward * (1 / nearest)
        let side = mount.slot == .armL || mount.slot == .shL ? 1.0 : -1.0
        let shoulder = mount.slot == .shL || mount.slot == .shR
        let opening: Double = shoulder ? 0.14 : 0.32
        var best = opening, candidate = 0
        // Candidates are already sorted by distance. No further sort on dense waves.
        for i in 1..<min(12, targets.count) {
            let unit = units[targets[i]]
            let vector = unit.position - position
            let distance = vector.length
            if distance > nearest * 1.34 + 14 { break }
            guard distance > 1, vector.dot(axis) > distance * 0.87 else { continue }
            let angle = side * vector.dot(axis.perpendicular) / distance
            let cost = abs(angle - opening) + 0.13 * max(0, distance - nearest) / nearest
            if cost < best {
                best = cost
                candidate = i
            }
        }
        if candidate > 0 { targets.swapAt(0, candidate) }
    }
}

/// A wing follows the chassis; each nose can track a different bearing
/// toward the very same target. Advancing the formation in gameplay space
/// keeps muzzle, collision and presentation together on a fast turn.
struct EscortFlight {
    var course: Double
    var port: Double
    var starboard: Double

    init(course: Double) {
        self.course = course
        port = course
        starboard = course
    }

    private func turn(_ angle: Double, toward goal: Double, by limit: Double) -> Double {
        let arc = atan2(sin(goal-angle), cos(goal-angle))
        return angle+min(limit,max(-limit,arc))
    }

    func offset(right: Bool, outer: Bool) -> BattlePoint {
        let forward = BattlePoint(angle:course)
        let spread = outer ? 59.0 : 39.0
        return forward.perpendicular * (right ? spread : -spread) - forward*(outer ? 17 : 9)
    }

    mutating func advance(toward heading: Double, target: BattlePoint?, outer: Bool, dt: Double) -> Bool {
        guard dt > 0 else { return false }
        course = turn(course,toward:heading,by:5.7*dt)
        let left = target.map { ($0-offset(right:false,outer:outer)).direction } ?? course
        let right = target.map { ($0-offset(right:true,outer:outer)).direction } ?? course
        port = turn(port,toward:left,by:18.2*dt)
        starboard = turn(starboard,toward:right,by:18.2*dt)
        return target != nil && cos(left-port) > 0.978 && cos(right-starboard) > 0.978
    }
}
