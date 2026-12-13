import Foundation
import SpriteKit

/// Projects the Dockkeeper's source gantry, selected hoist and independently exposed drive.
@MainActor
final class LiveDockkeeperMeshPresentation {
    enum HoistSide: Int {
        case localLeft = -1
        case localRight = 1
    }

    struct Transition {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
    }

    private let projection = LiveHeroMeshPresentation(family: .dockkeeper)
    private var actorID: Int?
    private var activeTransition: Transition?

    static func prepare(sector: String) {
        LiveHeroMeshPresentation.prepareDockkeeperModel(sector)
    }

    func render(id: Int, sector: String, heading: Double, press: Double, exposure: Double,
                hoistSide: HoistSide? = nil, closed: Bool = false,
                at position: CGPoint, depth: CGFloat, radius: Double, alpha: CGFloat = 1,
                transition: Transition? = nil, in parent: SKNode) -> Bool {
        guard heading.isFinite, press.isFinite, exposure.isFinite, radius.isFinite, radius > 0,
              transition?.progress.isFinite != false,
              let reference = LiveHeroMeshPresentation.dockkeeperReferenceRadius(for: sector, requiresParts: transition != nil) else {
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
        let selected = transition == nil ? hoistSide : nil
        let hoist = selected.map { LiveHeroMeshPresentation.DockHoist(side: $0.rawValue, closed: closed) }
        let pressure = transition == nil ? min(1, max(0, press)) : 0
        let vent = transition == nil ? min(1, max(0, exposure)) : 0
        // The pressure frame addresses left, central-hook-only or right motion.
        let phase = Double((selected?.rawValue ?? 0) + 1) / 2
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: phase, strideWeight: pressure, recoil: vent, repeatsCycle: false,
                                                 pieceAnimation: animation, worldGlowScale: reference / radius, dockHoist: hoist)
        projection.alpha = alpha
        let ready = projection.render(model: sector, pose: pose, at: position, depth: depth, scale: CGFloat(actorScale))
        return ready || startsBlank
    }

    func socket(named name: String, matchingHeading: Double? = nil) -> CGPoint? {
        guard activeTransition == nil else { return nil }
        return projection.socket(named: name, matchingHeadHeading: matchingHeading)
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
