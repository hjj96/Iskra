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

    static func prepareTransition(sector: String) {
        LiveHeroMeshPresentation.prepareHammerModels(["\(sector)-transition"])
    }

    static func prepare(sector: String) {
        prepareTransition(sector: sector)
        let motions: [Motion] = [.walk, .wind, .charge, .recover, .summon, .slam, .slamRecover]
        LiveHeroMeshPresentation.prepareHammerModels(motions.map { "\(sector)-\($0.rawValue)" })
    }

    func render(sector: String, motion: Motion, progress: Double = 0, cycle: Double = 0,
                heading: Double, radius: Double, at origin: CGPoint, depth: CGFloat,
                alpha: CGFloat = 1, moving: Bool = true, reduceMotion: Bool = false, seed: Int = 73, in parent: SKNode) -> Bool {
        guard progress.isFinite, cycle.isFinite, radius.isFinite, radius > 0 else {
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
        }
        if projection.parent !== parent {
            projection.removeFromParent()
            parent.addChild(projection)
        }
        let scale = radius / referenceRadius
        isTransitioning = clip.isTransition
        let planted = clip.isTransition || (clip.loops && (!moving || reduceMotion))
        let phase = clip.loops ? cycle : progress
        let animation = clip.isTransition ? LiveHeroMeshPresentation.PieceAnimation(
            kind: clip == .arrival ? .arrival : .reconfigure, progress: progress, seed: seed, actorScale: scale
        ) : nil
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: planted ? 0 : phase, strideWeight: planted ? 0 : 1,
                                                 recoil: 0, repeatsCycle: clip.loops, pieceAnimation: animation)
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
    }
}
