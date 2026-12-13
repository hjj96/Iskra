import Foundation

public enum TriangleFlightPhase: String, Equatable, Sendable {
    case outbound, turning, returning
}

public struct TriangleFlightWakeSample: Equatable, Sendable {
    public let position: Vector2
    public let heading: Double
    public let bank: Double
    public let phase: TriangleFlightPhase
    public let age: Double
}

public struct TriangleFlightPresentation: Equatable, Sendable {
    public let phase: TriangleFlightPhase
    public let port: Int
    public let dockSlot: MountSlot
    public let position: Vector2
    public let dockPosition: Vector2
    public let heading: Double
    public let bank: Double
    public let turnSide: Double
    public let stage: Int
    public let editionRarity: WeaponRarity?
    public let outboundTravel: Double
    /// Flight poses before each moved simulation step, newest first.
    public let wake: [TriangleFlightWakeSample]
}

/// Offsets in the battle plane, relative to the robot's ground position.
public struct TriangleDockOffsets: Equatable, Sendable {
    public let primary: Vector2
    public let secondary: Vector2?

    public init(primary: Vector2, secondary: Vector2? = nil) {
        self.primary = primary
        self.secondary = secondary
    }
}

struct TriangleReceiver {
    static let repeatDelay = 0.18

    var activeToken: Int?
    var repeatAt: Double?
    var launchDirection = BattlePoint(x: 0, y: -1)
}

struct TriangleFlight {
    struct Shape {
        private static let standard: [Self] = [
            .init(radius: 11, bend: 14), .init(radius: 14, bend: 21),
            .init(radius: 17, bend: 30), .init(radius: 18, bend: 32)
        ]

        let radius: Double
        let bend: Double
        var returnSweep = 0.0

        static func fitted(to mount: EquippedWeapon, port: Int) -> Self {
            if mount.evolution == .longcurve { return Self(radius: 21, bend: 56, returnSweep: 0.58) }
            if port == 1 { return Self(radius: 18, bend: 18) }
            return standard[max(0, min(standard.count - 1, mount.stage - 1))]
        }
    }

    let token: Int
    let port: Int
    let stage: Int
    let editionRarity: WeaponRarity?
    let origin: BattlePoint
    let launchDirection: BattlePoint
    let speed: Double
    let straightReach: Double
    let bend: Double
    let returnSweep: Double
    let side: Double
    let outboundScale: Double
    let returnScale: Double
    private(set) var phase = TriangleFlightPhase.outbound
    private(set) var stepPhase = TriangleFlightPhase.outbound
    private(set) var dockSlot: MountSlot
    private(set) var dockPosition: BattlePoint
    private(set) var heading: Double
    private(set) var caught = false
    var nextCutCueAt = 0.0
    private var travel = 0.0
    private var turn = 0.0
    private var wake: [TriangleFlightWakeSample] = []
    private var outboundHits = Set<Int>()
    private var returnHits = Set<Int>()

    init(token: Int, mount: EquippedWeapon, port: Int, origin: BattlePoint, direction: BattlePoint,
         speed: Double, range: Double, shape: Shape, outboundScale: Double, returnScale: Double) {
        self.token = token
        self.port = port
        self.stage = mount.stage
        self.editionRarity = mount.variantDefinition?.rarity
        self.origin = origin
        self.launchDirection = direction
        self.speed = speed
        self.straightReach = max(0, range - shape.bend)
        self.bend = shape.bend
        self.returnSweep = shape.returnSweep
        // The web formulas use a downward y axis. Mirror their transverse direction into the battle plane.
        self.side = (mount.slot == .armL ? 1 : -1) * (port == 0 ? 1 : -1)
        self.outboundScale = outboundScale
        self.returnScale = returnScale
        self.dockSlot = mount.slot
        self.dockPosition = origin
        self.heading = direction.direction
    }

    var stepHits: Set<Int> { stepPhase == .returning ? returnHits : outboundHits }
    var damageScale: Double { stepPhase == .returning ? returnScale : outboundScale }
    private var bank: Double { phase == .turning ? sin(.pi * turn) : 0 }

    @discardableResult
    mutating func recordHit(_ id: Int) -> Bool {
        if stepPhase == .returning { return returnHits.insert(id).inserted }
        return outboundHits.insert(id).inserted
    }

    mutating func move(from current: BattlePoint, to dock: BattlePoint, slot: MountSlot,
                       playerSpeed: Double, age: Double, dt: Double) -> BattlePoint {
        dockSlot = slot
        dockPosition = dock
        stepPhase = phase
        let priorBank = bank
        let next: BattlePoint
        switch phase {
        case .outbound:
            travel = min(straightReach, travel + dt * speed)
            next = origin + launchDirection * travel
            if travel >= straightReach { phase = .turning }
        case .turning:
            turn = min(1, turn + dt * speed / (.pi * bend))
            let angle = turn * .pi
            let along = straightReach + sin(angle) * bend
            let across = (1 - cos(angle)) * bend * 0.6 * side
            next = origin + launchDirection * along + launchDirection.perpendicular * across
            if turn >= 1 { phase = .returning }
        case .returning:
            let gap = dock - current
            let distance = gap.length
            let pursuit = max(0, age - 3) * playerSpeed * 0.5
            let step = (max(speed * 1.25, playerSpeed * 1.65 + 90) + pursuit) * dt
            if distance <= step {
                next = dock
                caught = true
            } else if returnSweep > 0 {
                let approach = min(1, max(0, (distance - 26) / (220 - 26)))
                let bearing = gap.direction - side * returnSweep * approach
                next = current + BattlePoint(angle: bearing) * step
            } else {
                next = current + gap * (step / distance)
            }
        }
        let displacement = next - current
        if displacement.length >= 0.001 {
            if !caught {
                wake.insert(TriangleFlightWakeSample(position: current.vector, heading: heading, bank: priorBank,
                                                     phase: stepPhase, age: max(0, age - dt)), at: 0)
                if wake.count > 14 { wake.removeLast() }
            }
            let change = displacement.direction - heading
            heading += atan2(sin(change), cos(change)) * min(1, dt * 19)
        }
        return next
    }

    func presentation(at point: BattlePoint) -> TriangleFlightPresentation {
        TriangleFlightPresentation(phase: phase, port: port, dockSlot: dockSlot, position: point.vector,
                                   dockPosition: dockPosition.vector, heading: heading,
                                   bank: bank, turnSide: side, stage: stage,
                                   editionRarity: editionRarity, outboundTravel: travel, wake: wake)
    }
}

extension Battle {
    public func setTriangleDockOffsets(_ offsets: TriangleDockOffsets?, for slot: MountSlot) {
        armory.triangleDockOffsets[slot] = offsets
    }

    func triangleDock(for mount: EquippedWeapon, port: Int) -> BattlePoint {
        if let offsets = armory.triangleDockOffsets[mount.slot] {
            let offset = port == 0 ? offsets.primary : offsets.secondary
            if let offset, offset.x.isFinite, offset.y.isFinite {
                return position + BattlePoint(x: offset.x, y: offset.y)
            }
        }
        return muzzle(for: mount, direction: facing, port: port == 0 ? 0 : -8)
    }

    func launchTriangle(_ mount: EquippedWeapon, _ stats: WeaponStats, _ state: inout MountedWeaponRuntime) {
        guard state.triangle.activeToken == nil else { return }
        let repeatAt = state.triangle.repeatAt
        let port = repeatAt == nil ? 0 : 1
        guard repeatAt.map({ time + 1e-8 >= $0 }) ?? (state.cooldown <= 0) else { return }
        let origin = triangleDock(for: mount, port: port)
        let range = stats.number("range")
        let target = targets(from: origin, within: range).first { (units[$0].position - origin).length <= range }
        if target == nil && port == 0 {
            state.cooldown = 0.2
            return
        }
        let direction = target.map { (units[$0].position - origin).normalized(or: state.triangle.launchDirection) }
            ?? state.triangle.launchDirection
        let shape = TriangleFlight.Shape.fitted(to: mount, port: port)
        let token = issueID()
        let speed = stats.number("speed")
        let flight = TriangleFlight(token: token, mount: mount, port: port, origin: origin, direction: direction,
                                    speed: speed, range: range, shape: shape,
                                    outboundScale: stats.number("outboundScale", default: 1),
                                    returnScale: stats.number("returnMultiplier", default: 1) * stats.number("returnScale", default: 1))
        let area = stats.number("area", default: 1) * armoryArea
        let damage = stats.number("dmg") * weaponPower * (port == 0 ? 1 : 0.5)
        guard fireProjectile(mount, style: .triangle, from: origin, direction: direction, speed: speed, damage: damage,
                             life: 7.5, radius: shape.radius * sqrt(area), pierce: .max, muzzleFlash: false,
                             mountPort: .triangle(port), setup: {
                                 $0.triangle = flight
                                 $0.launch = origin
                             }) else { return }
        let cueLength = port == 0 ? 18.0 : 13.0
        emitWeapon(.triangleLaunch, mount, from: origin, to: origin + direction * cueLength,
                   radius: cueLength, duration: 0.11, mountPort: .triangle(port))
        state.triangle.activeToken = token
        state.triangle.repeatAt = nil
        state.triangle.launchDirection = direction
        if port == 0 { state.cooldown = stats.number("cd") }
    }

    func updateTriangleFlight(_ shot: inout Shot, flight: inout WeaponFlight, dt: Double) {
        guard var triangle = flight.triangle,
              let current = armoryLoadout?[.trigon],
              armory.weapons[.trigon]?.triangle.activeToken == triangle.token else {
            shot.hitsLeft = 0
            return
        }
        let destination = triangleDock(for: current, port: triangle.port)
        let next = triangle.move(from: shot.position, to: destination, slot: current.slot,
                                 playerSpeed: undilatedWalkingSpeed, age: shot.age + dt, dt: dt)
        shot.velocity = (next - shot.position) * (1 / dt)
        shot.struck = Array(triangle.stepHits)
        if triangle.caught { shot.remaining = min(shot.remaining, dt) }
        flight.triangle = triangle
        shot.armory = flight
    }

    func finishTriangleFlight(_ shot: Shot, flight: TriangleFlight) {
        guard var state = armory.weapons[.trigon], state.triangle.activeToken == flight.token else { return }
        state.triangle.activeToken = nil
        guard flight.caught, let current = armoryLoadout?[.trigon] else {
            armory.weapons[.trigon] = state
            return
        }
        if current.evolution == .triad && flight.port == 0 {
            state.triangle.repeatAt = time + TriangleReceiver.repeatDelay
        }
        armory.weapons[.trigon] = state
        if flight.port == 0 { recordWorkshopAbility(.boomerang) }
        emitWeapon(.triangleLatch, current, from: shot.position, radius: 0, duration: 0.13,
                   mountPort: .triangle(flight.port))
    }
}
