import Foundation
import SpriteKit

/// Presents the Hammer's authored poses and moving pieces at the actor's facing.
@MainActor
final class LiveHammerMeshPresentation {
    enum Motion: String {
        case walk, wind, charge, recover, summon, slam
        case slamRecover = "slam-recover"
        case arrival, reconfigure

        var loops: Bool { self == .walk || self == .charge }
        var isTransition: Bool { self == .arrival || self == .reconfigure }
    }

    private let projection = LiveHeroMeshPresentation(family: .hammer)
    private var actorSeed: Int?
    private var isTransitioning = false
    // Corrections relative to the fully drawn arm, not a second animation clock.
    private static let restingEntry = SIMD2<Double>(1.15, -0.35)
    private var windEntry = LiveHammerMeshPresentation.restingEntry
    private var walkClock: WalkClock?
    private var walkSector: String?

    private struct WalkClock {
        var position: CGPoint
        var time: Double
        private(set) var phase = 0.0
        private(set) var weight = 0.0
        private var held = false

        init(at position: CGPoint, time: Double) {
            self.position = position
            self.time = time
        }

        mutating func advance(to next: CGPoint, at now: Double, radius: Double, moving: Bool, holdsPose: Bool,
                              groundScale: Double) {
            let dt = now - time
            let distance = hypot(Double(next.x - position.x), Double(next.y - position.y) / groundScale)
            if dt < 0 || distance > max(18, radius * 0.65) || (!holdsPose && !held && dt > 0.140) {
                self = Self(at: next, time: now)
                return
            }
            position = next
            time = now
            if holdsPose || held {
                // Pause redraws can sample a newer ground point. Do not spend
                // that displacement during the pause or on the first resume frame.
                held = holdsPose
                return
            }
            guard dt > 1e-8 else { return }
            let travel = moving ? distance : 0
            let drive = min(1, travel / dt / (radius * 1.30))
            let blend = 1 - exp(-(drive > 0 ? 11 : 12) * dt)
            weight += (drive - weight) * blend
            if drive == 0, weight < 0.012 {
                weight = 0
                phase = 0
            } else if travel > 0 {
                phase += travel / (radius * 2.12)
                phase -= floor(phase)
            }
        }
    }

    static func prepareTransition(sector: String) {
        LiveHeroMeshPresentation.prepareHammerModels(["\(sector)-transition"])
    }

    static func prepare(sector: String) {
        prepareTransition(sector: sector)
        let motions: [Motion] = [.walk, .wind, .charge, .recover, .summon, .slam, .slamRecover]
        LiveHeroMeshPresentation.prepareHammerModels(motions.map { "\(sector)-\($0.rawValue)" })
    }

    func render(sector: String, motion: Motion, progress: Double = 0, cycle: Double = 0, time: Double,
                heading: Double, radius: Double, at origin: CGPoint, depth: CGFloat,
                alpha: CGFloat = 1, moving: Bool = true, holdsWalkPose: Bool = false,
                reduceMotion: Bool = false, seed: Int = 73, in parent: SKNode) -> Bool {
        guard progress.isFinite, cycle.isFinite, radius.isFinite, radius > 0,
              time.isFinite, origin.x.isFinite, origin.y.isFinite else {
            hide()
            return false
        }
        let clip: Motion = reduceMotion && motion.isTransition ? .walk : motion
        let key = "\(sector)-\(clip.isTransition ? "transition" : clip.rawValue)"
        guard let referenceRadius = LiveHeroMeshPresentation.hammerReferenceRadius(for: key, requiresParts: clip.isTransition),
              (0.25...4).contains(radius / referenceRadius) else {
            hide()
            return false
        }
        if actorSeed != seed {
            projection.recycle()
            actorSeed = seed
            windEntry = Self.restingEntry
            walkClock = nil
        }
        if walkSector != sector { walkClock = nil }
        walkSector = sector
        if projection.parent !== parent {
            projection.removeFromParent()
            parent.addChild(projection)
        }
        let scale = radius / referenceRadius
        isTransitioning = clip.isTransition
        let planted = clip.isTransition || (clip.loops && (!moving || reduceMotion))
        let phase = clip.loops ? cycle : progress
        let stridePhase: Double
        let strideWeight: Double
        if clip == .walk && !reduceMotion {
            var walk = walkClock ?? WalkClock(at: origin, time: time)
            walk.advance(to: origin, at: time, radius: radius, moving: moving, holdsPose: holdsWalkPose,
                         groundScale: Double(BattleScene.groundScale))
            walkClock = walk
            stridePhase = walk.phase
            strideWeight = walk.weight
        } else {
            walkClock = nil
            stridePhase = planted ? 0 : phase
            strideWeight = planted ? 0 : 1
        }
        let animation = clip.isTransition ? LiveHeroMeshPresentation.PieceAnimation(
            kind: clip == .arrival ? .arrival : .reconfigure, progress: progress, seed: seed, actorScale: scale
        ) : nil
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: stridePhase, strideWeight: strideWeight,
                                                 recoil: 0, repeatsCycle: clip.loops, pieceAnimation: animation)
        if reduceMotion {
            windEntry = Self.restingEntry
        } else {
            switch clip {
            case .walk:
                let sway = 0.20 * strideWeight * sin(2 * .pi * stridePhase)
                windEntry = Self.restingEntry + SIMD2(sway, 0)
            case .charge:
                // A chained rush starts from the extended arm, not the idle pose.
                windEntry = SIMD2(2.04, -0.50)
            case .wind:
                pose.hammerWindEntry = windEntry
            default:
                windEntry = Self.restingEntry
            }
        }
        projection.alpha = alpha
        return projection.render(model: key, pose: pose, at: origin, depth: depth, scale: CGFloat(scale))
    }

    func socket(named name: String) -> CGPoint? {
        isTransitioning ? nil : projection.socket(named: name)
    }

    func wreckPieces(for id: Int) -> [BossWreckPiece] {
        guard actorSeed == id else { return [] }
        return projection.wreckPieces(limit: 12)
    }

    func hide() {
        projection.hide()
        isTransitioning = false
        windEntry = Self.restingEntry
        walkClock = nil
        walkSector = nil
    }
}
