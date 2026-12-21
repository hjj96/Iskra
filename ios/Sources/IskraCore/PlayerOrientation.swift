import Foundation

/// Facing angles in battle coordinates. This pose is independent of weapon aim and movement.
public struct PlayerOrientation: Equatable, Sendable {
    public let torsoHeading: Double
    public let legsHeading: Double
    public let headHeading: Double
    public let isBackpedaling: Bool
}

struct PlayerOrientationMotion {
    private static let cameraHeading = -Double.pi / 2
    private var torso: Double
    private var legs: Double
    private var headTurn = 0.0
    private var backpedaling = false
    private var stillTime = 0.0

    init(heading: Double = -Double.pi / 2) {
        torso = heading
        legs = heading
    }

    var pose: PlayerOrientation {
        PlayerOrientation(torsoHeading: Self.wrap(torso), legsHeading: Self.wrap(legs),
                          headHeading: Self.wrap(torso + headTurn),
                          isBackpedaling: backpedaling)
    }

    mutating func advance(seconds dt: Double, time: Double, movement: BattlePoint,
                          target: Double?, weaponLock: Double?, articulated: Bool = false) {
        let magnitude = movement.length
        let moving = magnitude > 0.1
        let movementHeading = movement.direction
        var idleAim = torso
        if moving { idleAim = movementHeading }
        else if stillTime > 1.6 { idleAim = Self.cameraHeading }

        let desired = weaponLock ?? target ?? idleAim
        let turnRate = moving || weaponLock != nil || target != nil ? 14.0 : 3.0
        if articulated {
            // Cap the first step of a reversal. Otherwise a 180° change snaps
            // through 42° in one tick, before the muzzle can catch up.
            let turn=Self.wrap(desired-torso)*min(1,dt*turnRate)
            torso+=max(-dt*21,min(dt*21,turn))
        } else { torso = Self.turn(torso,toward:desired,fraction:min(1,dt*turnRate)) }

        if moving {
            let gap = abs(Self.wrap(movementHeading - torso))
            if gap > 1.95 { backpedaling = true }
            else if gap < 1.35 { backpedaling = false }
            let heading = movementHeading - (backpedaling ? .pi : 0)
            legs = Self.turn(legs, toward: heading, fraction: min(1, dt * 12))
        } else if abs(Self.wrap(torso - legs)) > 1.1 {
            legs = Self.turn(legs, toward: torso, fraction: min(1, dt * 5))
        }

        // Battle coordinates point up on screen, reversing the web version's idle scan.
        let headGoal: Double
        if let target {
            let relative = Self.wrap(target - torso)
            headGoal = max(-0.9, min(0.9, relative * 1.6)) - sin(time * 1.7) * 0.12
        } else if moving {
            headGoal = 0
        } else {
            headGoal = -sin(time * 0.55) * 0.55 - sin(time * 1.9) * 0.12
        }
        headTurn += (headGoal - headTurn) * min(1, dt * 9)
        stillTime = magnitude < 0.1 ? stillTime + dt : 0
    }

    private static func turn(_ angle: Double, toward goal: Double, fraction: Double) -> Double {
        angle + wrap(goal - angle) * fraction
    }

    private static func wrap(_ angle: Double) -> Double {
        let wrapped = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if wrapped > .pi { return wrapped - 2 * .pi }
        if wrapped < -.pi { return wrapped + 2 * .pi }
        return wrapped
    }
}
