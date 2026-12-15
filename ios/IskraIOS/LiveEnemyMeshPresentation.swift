import Foundation
import IskraCore
import SpriteKit

/// Keeps the nearby enemy poses live while the authored atlases carry the rest of the horde.
@MainActor
final class LiveEnemyMeshPresentation {
    static let maxLiveEnemies = 6
    private static let freshResidencyTime = 0.160
    private static let freshDistanceWeight = 0.60
    private static let residentDistanceWeight = 0.82

    @MainActor private final class Slot {
        let projection = LiveHeroMeshPresentation(family: .enemy)
        var model: String?
        var pose: LiveHeroMeshPresentation.Pose?
        var shownAt: Double?
    }

    struct GroundStance {
        let pitch: Double
        let height: CGFloat
    }

    struct BlinkerPresentation {
        let endpoint: Vector2?
        let isPhased: Bool
        let holdsDeparture: Bool

        init?(from earlier: EnemyState, to latest: EnemyState, showsLatest: Bool) {
            guard earlier.id == latest.id, earlier.kind == .blinker, latest.kind == .blinker,
                  earlier.boss == nil, latest.boss == nil, earlier.variant == nil, latest.variant == nil,
                  earlier.elite == nil, latest.elite == nil else { return nil }
            let dx = latest.position.x - earlier.position.x
            let dy = latest.position.y - earlier.position.y
            guard dx.isFinite, dy.isFinite, latest.radius.isFinite else { return nil }
            let shown = showsLatest ? latest : earlier
            let leavesPhase = earlier.isPhased && !latest.isPhased
            // A frozen Phantom's phase flag may expire before its stored jump
            // is processed. Treat the later large position change as a cut too.
            let discontinuous = leavesPhase || hypot(dx, dy) > max(24, 2.4 * latest.radius)
            endpoint = discontinuous ? shown.position : nil
            isPhased = shown.isPhased
            holdsDeparture = discontinuous && !showsLatest
        }
    }

    struct WingStance {
        let liftPerRadius: CGFloat
        let atlasTilt: CGFloat
    }

    struct SwarmStance {
        let width: CGFloat
        let height: CGFloat

        static func primed(_ progress: Double) -> Self {
            let t = min(1, max(0, progress / 0.78))
            let tension = t * t * (3 - 2 * t)
            return Self(width: CGFloat(1 - 0.22 * tension), height: CGFloat(1 + 0.07 * tension))
        }
    }

    enum SwarmCue {
        case fuse(center: Vector2, progress: Double)
        case ambiguous

        static func index(_ marks: [TelegraphState]) -> [Int: Self] {
            var cues: [Int: Self] = [:]
            for mark in marks where mark.kind == .detonation && !mark.isActive {
                guard case .circle(let center, _) = mark.shape, mark.progress.isFinite else { continue }
                cues[mark.id] = cues[mark.id] == nil
                    ? .fuse(center: center, progress: min(1, max(0, mark.progress))) : .ambiguous
            }
            return cues
        }

        func progress(for actor: EnemyState) -> Double? {
            guard actor.kind == .swarm, actor.health > 0, !actor.isPhased, actor.elite == nil, actor.variant == nil,
                  case .fuse(let center, let p) = self, center == actor.position else { return nil }
            return p
        }
    }

    struct MotionSample {
        let heading: Double
        let phase: Double
        let weight: Double
        let lean: SIMD2<Double>
        let atlasFrame: Int
        var chargerVerticalScale: CGFloat = 1
        var ground: GroundStance? = nil
        var wing: WingStance? = nil
        var primingSwarm: SwarmStance? = nil

        static func still(heading: Double, ground: GroundStance? = nil) -> Self {
            Self(heading: heading, phase: 0, weight: 0, lean: .zero, atlasFrame: 0, ground: ground)
        }

        func holding(_ brace: ChargeBrace) -> Self {
            Self(heading: heading, phase: phase, weight: weight, lean: lean + SIMD2(0, brace.meshPitch),
                 atlasFrame: atlasFrame, chargerVerticalScale: brace.meshHeight)
        }
    }

    enum ChargeWarning {
        case lane(origin: Vector2, progress: Double)
        case ambiguous

        static func index(_ marks: [TelegraphState]) -> [Int: Self] {
            var result: [Int: Self] = [:]
            for mark in marks where mark.kind == .attack && !mark.isActive {
                guard case .lane(let origin, _, _) = mark.shape, mark.progress.isFinite else { continue }
                if result[mark.id] != nil {
                    result[mark.id] = .ambiguous
                } else {
                    result[mark.id] = .lane(origin: origin, progress: min(1, max(0, mark.progress)))
                }
            }
            return result
        }

        func progress(for carrier: EnemyState) -> Double? {
            guard carrier.kind == .charger, carrier.chargerPose == .windup,
                  case .lane(let origin, let progress) = self, origin == carrier.position else { return nil }
            return progress
        }
    }

    struct ChargeBrace {
        let atlasHeight: CGFloat
        let atlasTilt: CGFloat
        let meshPitch: Double
        let meshHeight: CGFloat

        static let unchanged = Self(atlasHeight: 0.80, atlasTilt: 0.17, meshPitch: 0, meshHeight: 1)

        static func at(progress: Double) -> Self {
            // Complete the load before the warning releases. Keep the final
            // silhouette steady so the imminent rush is easy to anticipate.
            let p = min(1, max(0, progress / 0.82))
            let load = p * p * (3 - 2 * p)
            return Self(atlasHeight: CGFloat(0.99 - 0.13 * load),
                        atlasTilt: CGFloat(0.028 + 0.102 * load), meshPitch: 0.065 * load,
                        meshHeight: CGFloat(1 + 0.14 * (1 - load)))
        }
    }

    private struct ObservedCharge {
        let progress: Double
        var lastFrame: UInt64
    }

    private struct Cycle {
        let frames: Int
        let fps: Double
        var period: Double { Double(frames) / fps }

        static func forKind(_ kind: EnemyKind) -> Self {
            // The authored atlas pose indices run around these same loops.
            switch kind {
            case .skitter: Self(frames: 4, fps: 11)
            case .brute: Self(frames: 4, fps: 6)
            case .gunner: Self(frames: 4, fps: 7)
            case .swarm: Self(frames: 2, fps: 14)
            case .drone, .wingdrone: Self(frames: 2, fps: 6)
            case .charger: Self(frames: 4, fps: 7)
            case .shielder: Self(frames: 4, fps: 6)
            case .medic: Self(frames: 2, fps: 10)
            case .egg: Self(frames: 2, fps: 3)
            case .mini: Self(frames: 4, fps: 13)
            case .blinker: Self(frames: 2, fps: 8)
            case .saucer: Self(frames: 2, fps: 4)
            case .splitter: Self(frames: 4, fps: 6)
            case .spitter: Self(frames: 4, fps: 7)
            case .eater: Self(frames: 4, fps: 8)
            case .nest: Self(frames: 6, fps: 5)
            case .coreNode: Self(frames: 4, fps: 6)
            @unknown default: Self(frames: 1, fps: 1)
            }
        }
    }

    private struct GroundRide {
        let response: Double
        let pitchLimit: Double
        let squash: Double
        let rest: Double
        let otherRest: Double?
        var weight = 0.0
        var forwardDrive = 0.0
        var pitch = 0.0
        var settling = false
        var plantedAt: Double?
        private var retreat: Bool? = nil
        private var pendingReversal = false

        static func fit(_ kind: EnemyKind) -> Self? {
            // The nearest-to-idle samples from the authored four-frame atlas.
            switch kind {
            case .skitter: Self(response: 17, pitchLimit: 0.10, squash: 0.041, rest: 0, otherRest: 0.50)
            case .mini: Self(response: 17, pitchLimit: 0.10, squash: 0.041, rest: 0.50, otherRest: nil)
            case .brute, .eater, .shielder: Self(response: 7.5, pitchLimit: 0.085, squash: 0.048, rest: 0, otherRest: 0.50)
            case .gunner, .splitter: Self(response: 12, pitchLimit: 0.105, squash: 0.045, rest: 0.50, otherRest: nil)
            case .spitter: Self(response: 12, pitchLimit: 0.105, squash: 0.045, rest: 0.25, otherRest: 0.75)
            case .charger: Self(response: 12, pitchLimit: 0.105, squash: 0.045, rest: 0, otherRest: 0.50)
            default: nil
            }
        }

        mutating func clearDirection() {
            retreat = nil
            pendingReversal = false
        }

        // A single weak backward component while strafing may come from
        // neighbor separation. Confirm it for one more sample only within
        // the narrow band. An unambiguous turn always wins on this tick.
        mutating func gunnerStep(_ raw: Double, along: Double, distance: Double) -> Double {
            let wantsRetreat = raw < 0
            if let retreat, retreat != wantsRetreat, !pendingReversal,
               distance > 0, along >= -0.56 * distance, along <= -0.44 * distance {
                pendingReversal = true
                return -raw
            }
            pendingReversal = false
            retreat = wantsRetreat
            return raw
        }

        mutating func clear() {
            clearDirection()
            weight = 0
            forwardDrive = 0
            pitch = 0
            settling = false
            plantedAt = nil
        }

        mutating func advance(phase: Double, step: Double, effort: Double, forward: Double, dt: Double) -> Double {
            let blend = 1 - exp(-response * dt)
            settling = effort < (settling ? 0.16 : 0.10)
            let stride = settling ? 0 : min(1, max(0, (effort - 0.10) / 0.70))
            let amplitude = stride * stride * (3 - 2 * stride)
            weight += (amplitude - weight) * blend
            if amplitude == 0, weight < 0.012 { weight = 0 }

            let oldDrive = forwardDrive
            forwardDrive += ((settling ? 0 : forward) - forwardDrive) * blend
            let acceleration = (forwardDrive - oldDrive) / dt
            let targetPitch = min(pitchLimit, max(-pitchLimit, 0.085 * acceleration))
            pitch += (targetPitch - pitch) * blend
            if abs(targetPitch) < 0.001, abs(pitch) < 0.001 { pitch = 0 }

            if !settling {
                plantedAt = nil
                return phase + step
            }

            clearDirection()
            // Choose the near planted stride once, not again every paint.
            // At rest 3D is at authored idle; the atlas is kept at this angle.
            func turn(to target: Double) -> Double {
                let delta = target - phase
                return delta - floor(delta + 0.5)
            }
            if plantedAt == nil {
                if let otherRest, abs(turn(to: otherRest)) < abs(turn(to: rest)) { plantedAt = otherRest }
                else { plantedAt = rest }
            }
            let target = plantedAt ?? rest
            let remaining = turn(to: target)
            if weight == 0, abs(remaining) < 0.008 { return target }
            return phase + remaining * (blend * 0.72)
        }

        func stance(phase: Double) -> GroundStance {
            // Subtle compression through ground contact; no vertical movement
            // of the actor's position, marker, collision volume, or shadow.
            let contact = weight > 0 ? 0.5 + 0.5 * cos(4 * .pi * phase) : 0
            let height = 1 - squash * weight * contact - 0.022 * abs(pitch) / pitchLimit
            return GroundStance(pitch: pitch, height: CGFloat(height))
        }
    }

    /// Wingdrone and its legacy alias share the same flight rig. All twelve
    /// walk samples are the idle geometry and hull socket translated along Z.
    /// Keep a small beat on that clock, but move the whole assembly together:
    /// no six-step atlas bounce or full mesh repaint just for a vertical lift.
    private struct WingRide {
        var beat: Double
        var velocity = SIMD2<Double>.zero
        var recovery = 1.0

        mutating func clear() {
            velocity = .zero
            recovery = 0
        }

        mutating func advance(right: Double, forward: Double, bank: Double, dt: Double) -> SIMD2<Double> {
            beat = (beat + 6 * dt).truncatingRemainder(dividingBy: 2 * .pi)
            recovery = min(1, recovery + dt / 0.18)
            let request = SIMD2(right, forward) / max(1, hypot(right, forward))
            let change = request - velocity
            velocity += change * (1 - exp(-8 * dt))
            // Pitch through a stop, then level out. A retreat must lift the
            // nose even when the actor's heading is unchanged.
            let roll = bank + 0.135 * request.x + 0.060 * change.x
            let pitch = 0.115 * request.y + 0.098 * change.y
            let magnitude = hypot(roll, pitch)
            let limit = min(1, 0.215 / max(0.001, magnitude))
            return SIMD2(roll, pitch) * limit
        }

        func stance(phase: Double, heading: Double, lean: SIMD2<Double>) -> WingStance {
            let blend = recovery * recovery * (3 - 2 * recovery)
            let speed = min(1, hypot(velocity.x, velocity.y))
            let hover = (1.12 - 0.72 * speed) * sin(beat)
            let lift = blend * (hover + 0.18 * cos(2 * .pi * phase) - 0.60)
            // Same pitch and reference radius as the authored Wingdrone mesh.
            let vertical = cos(0.42)
            let slope = lean.x * sin(heading) + lean.y * cos(heading)
            return WingStance(liftPerRadius: CGFloat(lift * vertical / 8.6),
                              atlasTilt: CGFloat(-slope * vertical))
        }
    }

    /// Kept by actor ID, not by render slot. Missing geometry and promotion/
    /// demotion never detach the gait clock from a visible actor.
    private struct Locomotion {
        enum Style {
            case authored
            case walk(period: Double)
            case bank(limit: Double, response: Double)
        }

        let style: Style
        let cycle: Cycle
        let speed: Double
        var position: CGPoint
        var heading: Double
        var time: Double
        var phase: Double
        var lean = SIMD2<Double>.zero
        private var shieldFacing: Double?
        var groundRide: GroundRide?
        var wingRide: WingRide?
        var lastFrame: UInt64 = 0

        init(id: Int, kind: EnemyKind, at position: CGPoint, heading: Double, time: Double) {
            self.position = position
            self.heading = heading
            self.time = time
            cycle = Cycle.forKind(kind)
            speed = kind.data.moveSpeed
            groundRide = GroundRide.fit(kind)
            let offset = time.truncatingRemainder(dividingBy: cycle.period) / cycle.period + Double(id % 13) / 13
            phase = offset - floor(offset)
            switch kind {
            case .drone, .wingdrone:
                style = .bank(limit: 0.19, response: 13)
                let beat = time.truncatingRemainder(dividingBy: 2 * .pi / 6) * 6
                wingRide = WingRide(beat: beat + Double(id % 13) * (2 * .pi / 13))
            case .saucer: style = .bank(limit: 0.10, response: 8)
            case .skitter, .brute, .gunner, .charger, .shielder, .mini, .splitter, .spitter, .eater:
                style = speed > 0 ? .walk(period: cycle.period) : .authored
            default: style = .authored
            }
        }

        mutating func advance(to next: CGPoint, heading newHeading: Double, time now: Double,
                              frozen: Bool, holdsSpecialPose: Bool, groundScale: Double,
                              easesShieldTurn: Bool, steadiesGunner: Bool, holdsKnockbackGait: Bool) {
            let dt = now - time
            let dx = Double(next.x - position.x)
            let dy = Double(next.y - position.y) / groundScale
            let delta = newHeading - heading
            // This is the decorative shield shell only. The heading below
            // remains authoritative for stride effort, attack and protection.
            if easesShieldTurn {
                if shieldFacing == nil { shieldFacing = heading }
            } else {
                shieldFacing = nil
            }
            position = next
            time = now
            heading = newHeading
            if dt < 0, shieldFacing != nil { shieldFacing = newHeading }
            if !steadiesGunner || frozen { groundRide?.clearDirection() }
            if frozen || holdsSpecialPose {
                // Keep the frame of impact when frozen. Wind-up/strike use
                // distinct authored geometry; blend the flight bank back in afterwards.
                if holdsSpecialPose {
                    lean = .zero
                    groundRide?.clear()
                    wingRide?.clear()
                    shieldFacing = nil
                }
                return
            }
            if dt == 0 { return }
            let distance = hypot(dx, dy)
            guard dt > 0, dt <= 0.15, distance.isFinite, distance <= max(8, speed * dt * 4) else {
                lean = .zero
                groundRide?.clear()
                wingRide?.clear()
                if shieldFacing != nil { shieldFacing = newHeading }
                return
            }
            if let facing = shieldFacing {
                let turn = atan2(sin(newHeading - facing), cos(newHeading - facing))
                let step = min(0.49, 12.5 * dt, abs(turn) * (1 - exp(-19 * dt)))
                let nextFacing = facing + (turn < 0 ? -step : step)
                shieldFacing = abs(turn) < 0.0025 ? newHeading : atan2(sin(nextFacing), cos(nextFacing))
            }
            switch style {
            case .authored:
                phase += dt / cycle.period
            case .walk(let period):
                // Position/time and shield facing have already advanced normally.
                // An actual stun can leave body travel, but it is not a new footstep.
                if holdsKnockbackGait { return }
                let along = dx * cos(heading) + dy * sin(heading)
                let travel = min(distance, 1.5 * speed * dt)
                let step = (along < -0.5 * distance ? -travel : travel) / (speed * period)
                let effort = min(1.5, distance / (dt * speed))
                let forward = min(1.30, max(-1.30, along / (dt * speed)))
                if var ground = groundRide {
                    let stride = steadiesGunner ? ground.gunnerStep(step, along: along, distance: distance) : step
                    phase = ground.advance(phase: phase, step: stride, effort: effort, forward: forward, dt: dt)
                    groundRide = ground
                } else {
                    phase += step
                }
            case .bank(let limit, let response):
                phase += dt / cycle.period
                let turn = atan2(sin(delta), cos(delta))
                let drive = min(1, distance / (dt * max(1, speed)))
                // Local +x points right. A positive turn is left, so tip left.
                let roll = -limit * min(1, max(-1, turn / (4 * dt)))
                let target: SIMD2<Double>
                if var wing = wingRide {
                    let norm = dt * max(1, speed)
                    let c = cos(heading), s = sin(heading)
                    target = wing.advance(right: (dx * s - dy * c) / norm,
                                          forward: (dx * c + dy * s) / norm,
                                          bank: roll * drive, dt: dt)
                    wingRide = wing
                } else {
                    target = SIMD2(roll, limit * 0.32) * drive
                }
                lean += (target - lean) * (1 - exp(-response * dt))
            }
            phase -= floor(phase)
        }

        func sample(holdsSpecialPose: Bool) -> MotionSample {
            if holdsSpecialPose { return .still(heading: heading) }
            if let wing = wingRide {
                return MotionSample(heading: heading, phase: phase, weight: 0, lean: lean, atlasFrame: 0,
                                    wing: wing.stance(phase: phase, heading: heading, lean: lean))
            }
            let index = Int((phase * Double(cycle.frames)).rounded()) % cycle.frames
            let ground = groundRide.map { $0.stance(phase: phase) }
            return MotionSample(heading: shieldFacing ?? heading, phase: phase, weight: groundRide?.weight ?? 1,
                                lean: lean + SIMD2(0, ground?.pitch ?? 0), atlasFrame: index, ground: ground)
        }
    }

    /// One observed health delta triggers a short, bounded material accent.
    /// No hit stops, projected-geometry repaint, or new scene nodes.
    private struct Impact {
        static let brightTime = 0.018
        static let duration = 0.118
        static let rearm = 0.350
        static let maxObservationGap = 0.150
        private static let braceLoad = 0.032
        private static let braceRelease = 0.170

        var health: Double
        var maxHealth: Double
        var time: Double
        var lastFrame: UInt64
        var firedAt = -Double.infinity
        var peak = 0.0
        var bracing = false

        mutating func observe(health next: Double, maxHealth capacity: Double, at now: Double,
                              frame: UInt64, permitsBrace: Bool) -> CGFloat {
            let dt = now - time
            let damage = health - next
            // A frozen target must not replay the same suspension response
            // when it thaws, even if the original flash is still fading.
            if !permitsBrace { bracing = false }
            if dt < 0 {
                firedAt = -.infinity
                peak = 0
            } else if dt > Self.maxObservationGap || capacity != maxHealth {
                // App focus/clock discontinuity or a changed health pool: rebase.
                // Keep the rearm time when the timeline hasn't moved backwards.
                peak = 0
            } else if damage > max(0.001, capacity * 0.000001), now - firedAt >= Self.rearm {
                let fraction = min(1, damage / capacity / 0.24)
                peak = 0.14 + 0.18 * sqrt(fraction)
                bracing = permitsBrace
                firedAt = now
            }
            health = next
            maxHealth = capacity
            time = now
            lastFrame = frame

            let age = now - firedAt
            guard age >= 0, age < Self.duration, peak > 0 else { return 0 }
            let remaining = 1 - max(0, age - Self.brightTime) / (Self.duration - Self.brightTime)
            return CGFloat(peak * remaining * remaining)
        }

        func braceHeight(at time: Double) -> CGFloat {
            let age = time - firedAt
            guard bracing, peak > 0, age > 0, age < Self.braceRelease else { return 1 }
            let t = age < Self.braceLoad ? age / Self.braceLoad
                : (Self.braceRelease - age) / (Self.braceRelease - Self.braceLoad)
            let suspension = t * t * (3 - 2 * t)
            let severity = max(0, min(1, (peak - 0.14) / 0.18))
            return CGFloat(1 - suspension * (0.065 + 0.05 * severity))
        }
    }

    private struct EaterGulp {
        private static let load = 0.058
        private static let swallow = 0.123
        private static let release = 0.258
        private static let rearm = 0.285
        private static let maxGap = 0.130

        var radius: Double
        var time: Double
        var lastFrame: UInt64
        private var started = -Double.infinity

        init(radius: Double, time: Double, frame: UInt64) {
            self.radius = radius
            self.time = time
            lastFrame = frame
        }

        mutating func observe(radius next: Double, at now: Double, frame: UInt64) -> CGFloat {
            let dt = now - time
            if dt < 0 || dt > Self.maxGap || next + 1e-6 < radius {
                started = -.infinity
            } else if dt > 0, next > radius + 1e-6, now - started >= Self.rearm {
                // This species' authoritative radius grows only when it eats
                // an XP crystal. No idle, spawn or re-entry animation trigger.
                started = now
            }
            radius = next
            time = now
            lastFrame = frame

            let age = now - started
            guard age > 0, age < Self.release else { return 1 }
            func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
            // A rounded lift of the hull and a small closing recoil; keep
            // the actor planted and retain the normal locomotion underneath.
            if age < Self.load { return CGFloat(1 + 0.22 * ease(age / Self.load)) }
            if age < Self.swallow {
                return CGFloat(1.22 - 0.29 * ease((age - Self.load) / (Self.swallow - Self.load)))
            }
            return CGFloat(0.93 + 0.07 * ease((age - Self.swallow) / (Self.release - Self.swallow)))
        }
    }

    private var active: [Int: Slot] = [:]
    private var available: [Slot] = []
    private var seen: Set<Int> = []
    private var clocks: [Int: Locomotion] = [:]
    private var impacts: [Int: Impact] = [:]
    private var chargeProgress: [Int: ObservedCharge] = [:]
    private var eaterGulps: [Int: EaterGulp] = [:]
    private var animationFrame: UInt64 = 0
    private var frameTime: Double?

    func sampleMotion(id: Int, kind: EnemyKind, heading: Double, time: Double, at position: CGPoint,
                      frozen: Bool, holdsSpecialPose: Bool, reduceMotion: Bool, easesShieldTurn: Bool = false,
                      steadiesGunner: Bool = false, holdsKnockbackGait: Bool = false) -> MotionSample {
        guard heading.isFinite, time.isFinite, position.x.isFinite, position.y.isFinite, !reduceMotion else {
            clocks.removeValue(forKey: id)
            let ground = GroundRide.fit(kind).map { _ in GroundStance(pitch: 0, height: 1) }
            return .still(heading: heading.isFinite ? heading : 0, ground: ground)
        }
        var state = clocks[id] ?? Locomotion(id: id, kind: kind, at: position, heading: heading, time: time)
        state.advance(to: position, heading: heading, time: time, frozen: frozen,
                      holdsSpecialPose: holdsSpecialPose, groundScale: Double(BattleScene.groundScale),
                      easesShieldTurn: easesShieldTurn && kind == .shielder,
                      steadiesGunner: steadiesGunner && kind == .gunner,
                      holdsKnockbackGait: holdsKnockbackGait && kind == .shielder)
        state.lastFrame = animationFrame
        clocks[id] = state
        return state.sample(holdsSpecialPose: holdsSpecialPose)
    }

    func sampleImpact(id: Int, health: Double, maxHealth: Double, at time: Double,
                      enabled: Bool, permitsBrace: Bool = false) -> CGFloat {
        guard enabled, health.isFinite, maxHealth.isFinite, maxHealth > 0, time.isFinite else {
            impacts.removeValue(forKey: id)
            return 0
        }
        var state = impacts[id] ?? Impact(health: health, maxHealth: maxHealth, time: time, lastFrame: animationFrame)
        let blend = state.observe(health: health, maxHealth: maxHealth, at: time, frame: animationFrame,
                                  permitsBrace: permitsBrace)
        impacts[id] = state
        return blend
    }

    func bruteBraceHeight(id: Int, at time: Double) -> CGFloat {
        impacts[id]?.braceHeight(at: time) ?? 1
    }

    func sampleEaterGulp(_ enemy: EnemyState, at time: Double, enabled: Bool) -> CGFloat {
        let id = enemy.id
        guard enabled, enemy.kind == .eater, enemy.health > 0, enemy.boss == nil,
              enemy.elite == nil, enemy.variant == nil, !enemy.isPhased,
              enemy.radius.isFinite, enemy.radius > 0, time.isFinite else {
            eaterGulps.removeValue(forKey: id)
            return 1
        }
        var state = eaterGulps[id] ?? EaterGulp(radius: enemy.radius, time: time, frame: animationFrame)
        let height = state.observe(radius: enemy.radius, at: time, frame: animationFrame)
        eaterGulps[id] = state
        return height
    }

    static func cryoGunnerStandIn(kind: EnemyKind, sector: String, heading: Int, frame: Int,
                                  texture: (String) -> SKTexture?) -> SKTexture? {
        guard kind == .gunner, sector == MapID.cryo.rawValue, (0..<5).contains(heading), (0..<4).contains(frame) else {
            return nil
        }
        // Cryo has a live rig but no directional atlas. Orbit's authored 2D
        // rig matches its shape and pink muzzle, without the amber Rust hull.
        let base = "enemy-orbit-gunner"
        guard let silhouette = texture(base) ?? texture("\(base)-walk-0") else { return nil }
        let view = heading == 3 ? base : "\(base)-heading-\(heading)"
        if let exact = texture("\(view)-walk-\(frame)") { return exact }
        // A partial pack must not alternate between cold and generic palettes.
        // Prefer a nearby phase at this angle, then the base angle in phase.
        for offset in [1, 3, 2] {
            if let neighbor = texture("\(view)-walk-\((frame + offset) % 4)") { return neighbor }
        }
        return texture("\(base)-walk-\(frame)") ?? silhouette
    }

    func sampleCharge(id: Int, progress: Double?, reduceMotion: Bool) -> ChargeBrace {
        guard !reduceMotion else {
            chargeProgress.removeValue(forKey: id)
            return .unchanged
        }
        if let progress, progress.isFinite {
            chargeProgress[id] = ObservedCharge(progress: progress, lastFrame: animationFrame)
            return .at(progress: progress)
        }
        if let held = chargeProgress[id] {
            // Freeze, stun or a hidden/cancelled warning may remove the
            // source cue. Never synthesize progress from elapsed time.
            chargeProgress[id]?.lastFrame = animationFrame
            return .at(progress: held.progress)
        }
        return .unchanged
    }

    static func canRender(model: String) -> Bool {
        guard let radius = LiveHeroMeshPresentation.enemyReferenceRadius(for: model) else { return false }
        return radius.isFinite && radius > 0
    }

    func isActive(id: Int) -> Bool {
        active[id].map { !$0.projection.isHidden } ?? false
    }

    func selectionWeight(id: Int, at time: Double) -> Double {
        guard let slot = active[id], !slot.projection.isHidden else { return 1 }
        // A newly projected hull gets a brief firm hold, not an absolute lock:
        // a genuinely nearer threat can still take the slot immediately.
        if let shownAt = slot.shownAt, time.isFinite, time >= shownAt,
           time - shownAt < Self.freshResidencyTime {
            return Self.freshDistanceWeight
        }
        return Self.residentDistanceWeight
    }

    func beginFrame(preferredIDs: Set<Int>? = nil, at time: Double) {
        seen.removeAll(keepingCapacity: true)
        animationFrame &+= 1
        frameTime = time.isFinite ? time : nil
        if let preferredIDs {
            for id in active.keys.filter({ !preferredIDs.contains($0) }) { release(id) }
        }
    }

    func render(id: Int, model: String, motion: MotionSample,
                at position: CGPoint, depth: CGFloat, radius: Double? = nil,
                scale: CGFloat = 1, alpha: CGFloat = 1, hitFlash: CGFloat, in parent: SKNode) -> Bool {
        if seen.contains(id) { return isActive(id: id) }
        guard active[id] != nil || active.count < Self.maxLiveEnemies,
              let referenceRadius = LiveHeroMeshPresentation.enemyReferenceRadius(for: model),
              referenceRadius.isFinite, referenceRadius > 0 else { return false }
        let hullScale = scale * CGFloat((radius ?? referenceRadius) / referenceRadius)
        guard hullScale.isFinite, hullScale > 0 else { return false }

        let slot: Slot
        if let current = active[id] {
            slot = current
        } else {
            slot = available.popLast() ?? Slot()
            active[id] = slot
        }
        if slot.projection.parent !== parent {
            slot.projection.removeFromParent()
            parent.addChild(slot.projection)
        }
        seen.insert(id)

        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: motion.heading, legsHeading: motion.heading, headHeading: motion.heading,
                                                 stridePhase: motion.phase, strideWeight: motion.weight, recoil: 0)
        pose.upperLean = motion.lean
        let needsPaint = slot.pose.map { Self.needsPaint(from: $0, to: pose) } ?? true
        if slot.model != model || needsPaint {
            slot.pose = pose
            slot.model = model
        }
        slot.projection.alpha = alpha
        slot.projection.setHitFlash(hitFlash)
        let drawn = slot.projection.render(model: model, pose: slot.pose ?? pose, at: position, depth: depth, scale: hullScale)
        if drawn {
            // Scale only the already-projected hull about its scene origin.
            // LiveHeroMeshPresentation.render restores scale before reuse.
            if motion.chargerVerticalScale != 1 {
                slot.projection.yScale = hullScale * motion.chargerVerticalScale
            } else if let ground = motion.ground, ground.height != 1 {
                slot.projection.yScale = hullScale * ground.height
            }
            if let swarm = motion.primingSwarm {
                // Only the rendered shell changes, not its world origin,
                // depth, clock or geometry cache.
                slot.projection.xScale = hullScale * swarm.width
                slot.projection.yScale = hullScale * swarm.height
            }
            // Pose changes of the same visible actor do not renew this time.
            if slot.shownAt == nil { slot.shownAt = frameTime }
        } else {
            slot.shownAt = nil
        }
        return drawn
    }

    func socket(named name: String, id: Int) -> CGPoint? {
        active[id]?.projection.socket(named: name)
    }

    func endFrame() {
        for id in chargeProgress.keys.filter({ chargeProgress[$0]?.lastFrame != animationFrame }) { chargeProgress.removeValue(forKey: id) }
        for id in impacts.keys.filter({ impacts[$0]?.lastFrame != animationFrame }) { impacts.removeValue(forKey: id) }
        for id in clocks.keys.filter({ clocks[$0]?.lastFrame != animationFrame }) { clocks.removeValue(forKey: id) }
        for id in eaterGulps.keys.filter({ eaterGulps[$0]?.lastFrame != animationFrame }) { eaterGulps.removeValue(forKey: id) }
        for id in active.keys.filter({ !seen.contains($0) }) { release(id) }
    }

    func removeAll() {
        chargeProgress.removeAll()
        frameTime = nil
        impacts.removeAll()
        clocks.removeAll()
        eaterGulps.removeAll()
        for id in Array(active.keys) { release(id) }
        seen.removeAll(keepingCapacity: true)
    }

    private func release(_ id: Int) {
        guard let slot = active.removeValue(forKey: id) else { return }
        slot.projection.recycle()
        slot.model = nil
        slot.pose = nil
        slot.shownAt = nil
        available.append(slot)
    }

    private static func needsPaint(from previous: LiveHeroMeshPresentation.Pose, to next: LiveHeroMeshPresentation.Pose) -> Bool {
        let turn = (next.torsoHeading - previous.torsoHeading).truncatingRemainder(dividingBy: 2 * .pi)
        let headingChange = min(abs(turn), 2 * .pi - abs(turn))
        let phaseChange = abs(next.stridePhase - previous.stridePhase)
        let animationChange = min(phaseChange, 1 - phaseChange)
        let lean = next.upperLean - previous.upperLean
        return headingChange > .pi / 120
            || max(abs(lean.x), abs(lean.y)) > 0.012
            || (previous.strideWeight == 0) != (next.strideWeight == 0)
            || abs(next.strideWeight - previous.strideWeight) > 0.02
            || animationChange * max(previous.strideWeight, next.strideWeight) > 1 / 120
    }
}
