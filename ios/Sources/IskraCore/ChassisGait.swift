import Foundation

public struct SpiderFootstep: Equatable, Sendable {
    public let lateral: Double
    public let forward: Double
    public let lift: Double
}

public struct SpiderLeapPose: Equatable, Sendable {
    /// The accepted dash's start in gameplay time, before the chassis moves.
    public let takeoffAt: Double
    public let origin: Vector2
    public let duration: Double
    public let elapsed: Double
    public let heading: Double

    public var progress: Double { elapsed / duration }
    public var fold: Double {
        let progress = progress
        return progress > 0 && progress < 1 ? sin(.pi * progress) : 0
    }
    /// The web hop is applied in screen-up art points, outside the mesh projection.
    public var lift: Double { fold * 26 }

    public func sample(at gameplayTime: Double) -> Self {
        let elapsed = gameplayTime >= takeoffAt + duration ? duration : max(0, gameplayTime - takeoffAt)
        return Self(takeoffAt: takeoffAt, origin: origin, duration: duration, elapsed: elapsed, heading: heading)
    }
}

public struct SpiderGaitPose: Equatable, Sendable {
    public static let stepLength = 32.0
    public static let touchdownDuration = 0.18

    /// Accumulated resolved travel in the model's length units.
    public let travel: Double
    public let weight: Double
    public let lateral: Double
    public let forward: Double
    public let bodyBob: Double
    public let touchdownAt: Double?
    public let compression: Double
    public var groundBodyLift: Double { bodyBob - 2.45 * compression }

    public init(travel: Double, weight: Double, lateral: Double, forward: Double,
                bodyBob: Double = 0, touchdownAt: Double? = nil, compression: Double = 0) {
        self.travel = travel
        self.weight = weight
        self.lateral = lateral
        self.forward = forward
        self.bodyBob = bodyBob
        self.touchdownAt = touchdownAt
        self.compression = compression
    }

    public func footstep(group: Int) -> SpiderFootstep {
        let stance = 0.57
        let turn = travel / Self.stepLength + Double(group) * 0.5
        let phase = turn - floor(turn)
        let swing = max(0, (phase - stance) / (1 - stance))
        let lead = (swing > 0 ? (Self.cubic(swing) - 0.5) * stance : stance * 0.5 - phase) * Self.stepLength * weight
        let raised = sin(.pi * swing)
        return SpiderFootstep(lateral: lead * lateral, forward: lead * forward, lift: 7.3 * raised * raised * weight)
    }

    public static func touchdownCompression(age: Double) -> Double {
        guard age >= 0, age < touchdownDuration else { return 0 }
        let rise = 1 - min(1, age / 0.036)
        let settle = max(0, (age - 0.04) / (touchdownDuration - 0.04))
        return (1 - rise * rise * rise) * (1 - cubic(settle))
    }

    private static func cubic(_ progress: Double) -> Double {
        let remainder = 1 - progress
        return progress < 0.5 ? 4 * progress * progress * progress : 1 - 4 * remainder * remainder * remainder
    }
}

struct SpiderGaitMotion {
    private static let depthCorrection = min(1.48, 0.74 / sin(0.42))

    private var travel = 0.0
    private var weight = 0.0
    private var lateral = 0.0
    private var forward = 1.0
    private var walkPhase = 0.0
    private var walkSignal = 0.0
    var touchdownAt: Double?

    mutating func advance(seconds dt: Double, displacement: BattlePoint, input: Double, walkingSpeed: Double,
                          bobSpeed: Double, legsHeading: Double, modelScale: Double, walkingAllowed: Bool) {
        let distance = displacement.length
        let walking = input > 0.1
        let step = walking && walkingAllowed ? min(distance, walkingSpeed * dt) : 0
        let blend = 1 - exp(-19 * dt)
        let speedLimit = walkingSpeed * dt
        weight += ((speedLimit > 0 ? step / speedLimit : 0) - weight) * blend
        walkPhase = (walkPhase + dt * (6 + bobSpeed / 30) * input).truncatingRemainder(dividingBy: 2 * .pi)
        walkSignal += ((walking ? 1 : 0) - walkSignal) * (1 - exp(-10 * dt))
        guard step >= 1e-6 else { return }

        // The floor and the mesh have different depth projections, and native battle Y points up.
        let x = displacement.x / distance
        let y = displacement.y / distance * Self.depthCorrection
        let sine = sin(legsHeading), cosine = cos(legsHeading)
        lateral += (sine * x - cosine * y - lateral) * blend
        forward += (cosine * x + sine * y - forward) * blend
        travel += step / modelScale
    }

    func pose(time: Double, grounded: Bool) -> SpiderGaitPose {
        let landing = touchdownAt.flatMap { time - $0 < SpiderGaitPose.touchdownDuration ? $0 : nil }
        let compression = grounded ? landing.map { SpiderGaitPose.touchdownCompression(age: time - $0) } ?? 0 : 0
        return SpiderGaitPose(travel: travel, weight: grounded ? weight : 0, lateral: lateral, forward: forward,
                              bodyBob: grounded ? 0.8 * abs(sin(walkPhase)) * walkSignal : 0, touchdownAt: landing,
                              compression: compression)
    }
}

/// Drives the artwork for the v34 chassis without changing movement or collision.
public struct ChassisGait: Sendable {
    public static let frameCount = 8
    private static let turn = 2 * Double.pi

    public struct Pose: Equatable, Sendable {
        public let walkFrame: Int?
        public let legFrame: Int?
        public let hoverHeight: Double?
    }

    public struct WalkMotion: Equatable, Sendable {
        public let phase: Double
        public let weight: Double
    }

    private var walkTurns = 0.0
    private var walkWeight = 0.0
    private var spiderTurns = 0.0
    private var treadTurns = 0.0
    private var hasTurnedTreads = false
    private var walking = false

    public init() {}

    /// Alternates when a walking foot reaches its authored contact phase.
    public var footfall: Int { Int(floor(walkTurns * 2 + 0.5)) % 2 }

    public mutating func advance(seconds: Double, movement: Vector2, distance: Double,
                                 speed: Double, build: ChassisBuild?, robot: RobotID, walkingAllowed: Bool,
                                 backpedaling: Bool = false) {
        let input = min(1, hypot(movement.x, movement.y))
        walking = walkingAllowed && input > 0.1 && distance > 0.001
        let targetWeight = walking ? 1.0 : 0.0
        walkWeight += (targetWeight - walkWeight) * (1 - exp(-10 * max(0, seconds)))
        if walkWeight < 0.001 { walkWeight = 0 }
        guard walkingAllowed else { return }
        let direction: Double = backpedaling ? -1 : 1
        walkTurns = Self.wrapped(walkTurns + direction * seconds * (6 + speed / 30) * input / Self.turn)
        if input > 0 {
            // Treads follow distance commanded by the drive even when pressed against a barrier.
            treadTurns = Self.wrapped(treadTurns + direction * speed * input * seconds * 0.36 / 5)
            hasTurnedTreads = true
        }
        if walking, build?.hasBranch(.legs, .c) == true, build?.hovers != true {
            let modelScale = Self.modelScale(robot: robot, formScale: build?.form.scale ?? 1)
            // These fixed poses are authored for forward travel. Reverse their
            // order when the spider moves opposite its own facing.
            spiderTurns = Self.wrapped(spiderTurns + direction * min(distance, speed * seconds) / modelScale / 32)
        }
    }

    public func walkMotion(from previous: ChassisGait, fraction: Double) -> WalkMotion {
        let fraction = min(1, max(0, fraction))
        let phase = Self.interpolatedTurn(from: previous.walkTurns, to: walkTurns, fraction: fraction)
        return WalkMotion(phase: phase, weight: previous.walkWeight + (walkWeight - previous.walkWeight) * fraction)
    }

    /// Tread geometry follows commanded travel and holds its last phase when the tracks stop.
    public func treadMotion(from previous: ChassisGait, fraction: Double) -> Double? {
        guard hasTurnedTreads else { return nil }
        return Self.interpolatedTurn(from: previous.treadTurns, to: treadTurns, fraction: min(1, max(0, fraction)))
    }

    public func pose(build: ChassisBuild?, time: Double, reduceMotion: Bool) -> Pose {
        let step = walking ? Self.frame(walkTurns) : nil
        let legs: Int? = if build?.hasBranch(.legs, .a) == true { hasTurnedTreads ? Self.frame(treadTurns) : nil }
        else if build?.hasBranch(.legs, .c) == true { walking && build?.hovers != true ? Self.frame(spiderTurns) : nil }
        else { step }
        return Pose(walkFrame: reduceMotion ? nil : step, legFrame: reduceMotion ? nil : legs,
                    hoverHeight: Self.hoverHeight(build: build, time: reduceMotion ? nil : time))
    }

    public static func preview(build: ChassisBuild, time: Double, reduceMotion: Bool) -> Pose {
        guard !reduceMotion else {
            return Pose(walkFrame: nil, legFrame: nil, hoverHeight: hoverHeight(build: build, time: nil))
        }
        let step = frame(time * 7 / turn)
        let legs = build.hasBranch(.legs, .a) ? frame(time * 90 * 0.36 / 5)
            : build.hasBranch(.legs, .c) ? (build.hovers ? nil : frame(time * 57 / 32)) : step
        return Pose(walkFrame: step, legFrame: legs, hoverHeight: hoverHeight(build: build, time: time))
    }

    public static func previewStep(build: ChassisBuild, frame: Int) -> Pose {
        let frame = min(frameCount - 1, max(0, frame))
        let legs = build.hasBranch(.legs, .c) && build.hovers ? nil : frame
        return Pose(walkFrame: frame, legFrame: legs, hoverHeight: hoverHeight(build: build, time: nil))
    }

    public static func hoverHeight(build: ChassisBuild?, time: Double?) -> Double? {
        if build?.hovers == true { return 9 + (time.map { sin($0 * 2.2) * 2.2 } ?? 0) }
        if build?.hasBranch(.legs, .b) == true || build?.hasBranch(.legs, .e) == true {
            return 4.5 + (time.map { sin($0 * 3.2) * 1.3 } ?? 0)
        }
        return nil
    }

    /// The lower-body images use this phase and timestamp from the workshop builder.
    public static func renderedWalkTime(frame: Int) -> Double { Double(frame) / Double(frameCount) * 0.7 }

    public static func projectedHeight(_ height: Double, robot: RobotID, formScale: Double) -> Double {
        height * modelScale(robot: robot, formScale: formScale) * cos(0.42)
    }

    public static func stepHeight(frame: Int) -> Double { abs(sin(turn * Double(frame) / Double(frameCount))) * 0.8 }

    public static func modelScale(robot: RobotID, formScale: Double) -> Double {
        1.12 * 1.22 * robot.prototype.buildScale * formScale
    }

    private static func wrapped(_ turns: Double) -> Double { turns - floor(turns) }

    private static func interpolatedTurn(from start: Double, to end: Double, fraction: Double) -> Double {
        let turn = end - start
        return wrapped(start + (turn - turn.rounded()) * fraction)
    }

    private static func frame(_ turns: Double) -> Int { Int(wrapped(turns) * Double(frameCount)) }
}
