import Foundation
import SpriteKit

/// Projects the Hive's fixed cowl, rotating ring and six articulated launch bays.
@MainActor
final class LiveHiveMeshPresentation {
    struct Transition {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
    }

    private static let hullHeading = -Double.pi / 2
    private let projection = LiveHeroMeshPresentation(family: .hive)
    private var actorID: Int?
    private var activeTransition: Transition?

    static func prepare(sector: String) {
        LiveHeroMeshPresentation.prepareHiveModel(sector)
    }

    func render(id: Int, sector: String, rotor: Double, hatch: Double, fire: Double, exposure: Double,
                launching: Bool, time: Double, at position: CGPoint, depth: CGFloat, radius: Double,
                alpha: CGFloat = 1, reduceMotion: Bool = false, transition: Transition? = nil, in parent: SKNode) -> Bool {
        let lifecycle = reduceMotion ? nil : transition
        guard rotor.isFinite, hatch.isFinite, fire.isFinite, exposure.isFinite, time.isFinite,
              radius.isFinite, radius > 0, lifecycle?.progress.isFinite != false,
              let reference = LiveHeroMeshPresentation.hiveReferenceRadius(for: sector, requiresParts: lifecycle != nil) else {
            hide()
            return false
        }
        let startsBlank = lifecycle?.kind == .arrival && (lifecycle?.progress ?? 1) <= 0
        let wasBlank = activeTransition?.kind == .arrival && (activeTransition?.progress ?? 1) <= 0
        if actorID != id || (startsBlank && !wasBlank) {
            projection.recycle()
            actorID = id
        }
        activeTransition = lifecycle
        if projection.parent !== parent {
            projection.removeFromParent()
            parent.addChild(projection)
        }
        let facing = Self.hullHeading
        let engineTime = reduceMotion ? 0 : time
        let hatchOpening = lifecycle == nil ? min(1, max(0, hatch)) : 0
        let signal = lifecycle?.kind == .arrival ? 0 : min(1, max(0, fire))
        let vent = lifecycle == nil ? min(1, max(0, exposure)) : 0
        let hive = LiveHeroMeshPresentation.HiveMotion(fire: signal, exposure: vent,
                                                      time: engineTime, launching: lifecycle == nil && launching)
        let actorScale = radius / reference
        let animation = lifecycle.map {
            LiveHeroMeshPresentation.PieceAnimation(kind: $0.kind, progress: $0.progress, seed: id, actorScale: actorScale)
        }
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: facing, legsHeading: facing, headHeading: facing + rotor,
                                                 stridePhase: 0, strideWeight: hatchOpening, recoil: 0, pieceAnimation: animation,
                                                 worldGlowScale: reference / radius, hiveMotion: hive)
        projection.alpha = alpha
        let ready = projection.render(model: sector, pose: pose, at: position, depth: depth, scale: CGFloat(actorScale))
        return ready || startsBlank
    }

    func baySocket(matchingHeading heading: Double) -> CGPoint? {
        guard activeTransition == nil else { return nil }
        return projection.hiveBaySocket(matchingHeading: heading)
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
