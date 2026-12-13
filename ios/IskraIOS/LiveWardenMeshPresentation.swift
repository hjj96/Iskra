import Foundation
import SpriteKit

/// Presents the Warden's authored assembly, independently aimed turret and charging relay.
@MainActor
final class LiveWardenMeshPresentation {
    struct Transition {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
    }

    private let projection = LiveHeroMeshPresentation(family: .warden)
    private var actorID: Int?
    private var activeTransition: Transition?

    static func prepare(sector: String) {
        LiveHeroMeshPresentation.prepareWardenModel(sector)
    }

    func render(id: Int, sector: String, chassisHeading: Double, turretHeading: Double, charge: Double,
                opening: Double, at position: CGPoint, depth: CGFloat, radius: Double, alpha: CGFloat = 1,
                transition: Transition? = nil, in parent: SKNode) -> Bool {
        guard chassisHeading.isFinite, turretHeading.isFinite, charge.isFinite, opening.isFinite,
              radius.isFinite, radius > 0, transition?.progress.isFinite != false,
              let reference = LiveHeroMeshPresentation.wardenReferenceRadius(for: sector, requiresParts: transition != nil) else {
            hide()
            return false
        }
        let startsBlank = transition?.kind == .arrival && (transition?.progress ?? 1) <= 0
        let wasBlank = activeTransition?.kind == .arrival && (activeTransition?.progress ?? 1) <= 0
        if actorID != id || (startsBlank && !wasBlank) {
            projection.recycle()
            actorID = id
        }
        activeTransition = transition
        if projection.parent !== parent {
            projection.removeFromParent()
            parent.addChild(projection)
        }
        let actorScale = radius / reference
        let animation = transition.map {
            LiveHeroMeshPresentation.PieceAnimation(kind: $0.kind, progress: $0.progress, seed: id, actorScale: actorScale)
        }
        // The lifecycle parts reference the seated turret and closed reactor shutters.
        let liveTurretHeading = transition == nil ? turretHeading : chassisHeading
        let vent = transition == nil ? min(1, max(0, opening)) : 0
        let lens = transition == nil ? min(1, max(0, charge)) : 0
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: chassisHeading, legsHeading: chassisHeading,
                                                 headHeading: liveTurretHeading, stridePhase: 0, strideWeight: 0,
                                                 recoil: vent, pieceAnimation: animation,
                                                 worldGlowScale: reference / radius, lensCharge: lens)
        projection.alpha = alpha
        let ready = projection.render(model: sector, pose: pose, at: position, depth: depth, scale: CGFloat(actorScale))
        return ready || startsBlank
    }

    func socket(named name: String, matchingTurretHeading: Double? = nil) -> CGPoint? {
        guard activeTransition == nil else { return nil }
        return projection.socket(named: name, matchingHeadHeading: matchingTurretHeading)
    }

    func wreckPieces(for id: Int) -> [BossWreckPiece] {
        guard actorID == id else { return [] }
        return projection.wreckPieces(limit: 12)
    }

    func hide() {
        if actorID != nil {
            projection.recycle()
            actorID = nil
            activeTransition = nil
        }
    }
}
