import Foundation

/// The gait is driven by ground distance, measured before the board is foreshortened.
/// A moving boss can sidestep without running forward, and a foot already in the air
/// settles as the barrel locks onto the indicated line.
public struct DuelStride: Sendable {
    public struct Pose: Equatable, Sendable {
        public let heading: Double
        public let travel: SIMD2<Double>
        public let step: Double
        public let lift: Double
        public let opening: Double
        public let idle: Double

        public func foot(_ side: Double) -> SIMD3<Double> {
            let swing = max(0,side*lift)
            return SIMD3(side*travel.x,side*travel.y,swing)
        }
    }

    private var lastTime: Double?
    private var lastPoint = Vector2.zero
    private var direction = SIMD2<Double>.zero
    private var walk = 0.0
    private var opening = 0.0
    private var facing = 0.0

    public init() {}

    public mutating func sample(at t: Double, position: Vector2, heading: Double,
                                stage: BossPoseStage?, progress: Double, exposed: Bool,
                                wide: Bool, quiet: Bool) -> Pose {
        let age = t - (lastTime ?? t)
        let reset = lastTime == nil || age < -0.0001 || age > 0.20 || !age.isFinite
        let dt = reset ? 0 : max(0,age)
        let target = heading.isFinite ? heading : 0
        if reset || quiet {
            facing = target
            direction = .zero
            walk = 0
            opening = exposed ? 1 : 0
        }
        let lock = wide || stage == .active || (stage == .wind && progress >= 0.76)
        if lock {
            facing = target
        } else {
            // Turn along the short arc across the -pi/pi seam. An unexpectedly
            // close player can still be tracked during the early warning.
            let delta = atan2(sin(target-facing),cos(target-facing))
            let pace = dt * (stage == .wind ? 10.2 : 7.4)
            facing += min(pace,max(-pace,delta))
        }
        if dt > 0 && !quiet {
            let dx = position.x-lastPoint.x, dy = position.y-lastPoint.y
            let distance = hypot(dx,dy)
            if distance < 24 {
                let speed = min(1,distance/(dt*35))
                let unit = SIMD2(dx,dy)/max(distance,0.0001)
                let pace = wide ? 44.0 : 38.0
                walk += min(dt*14.5,distance*(2*Double.pi/pace))
                direction += (unit*speed-direction)*(1-exp(-dt*(speed < 0.01 ? 23:19)))
            } else {
                direction = .zero
            }
            if abs(direction.x)+abs(direction.y) < 0.001 { direction = .zero }
            opening = min(opening+dt*5.6,max(opening-dt*6.4,exposed ? 1 : 0))
        }
        lastTime = t
        lastPoint = position
        let sn = sin(facing), cs = cos(facing)
        let across = direction.x*sn-direction.y*cs
        let forward = direction.x*cs+direction.y*sn
        let weight = hypot(across,forward)
        let advance = SIMD2(across*4.5,forward*7.4)*sin(walk)
        let breathe = quiet ? 0 : sin(t*3.6)*(1-weight*0.68)
        return Pose(heading:facing,travel:advance,step:sin(walk)*weight,
                    lift:cos(walk)*weight*(wide ? 4.1:5.6),
                    opening:opening*opening*(3-2*opening),idle:breathe)
    }
}
