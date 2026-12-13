import Foundation
import IskraCore
import SpriteKit

/// Keeps the Reaper's two arm chains, held weapons and engine shutters in the same authored mesh.
@MainActor
final class LiveReaperMeshPresentation {
    typealias Motion = ReaperPoseKind

    struct Transition {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
    }

    private let projection = LiveHeroMeshPresentation(family: .reaper)
    private var actorID: Int?
    private var activeTransition: Transition?

    static func prepare(sector: String) {
        LiveHeroMeshPresentation.prepareReaperModel(sector)
    }

    func render(id: Int, sector: String, heading: Double, spin: Double, motion: Motion, progress: Double,
                exposure: Double, time: Double, leftScytheAway: Bool, rightScytheAway: Bool, at position: CGPoint,
                depth: CGFloat, radius: Double, alpha: CGFloat = 1, reduceMotion: Bool = false,
                transition: Transition? = nil, in parent: SKNode) -> Bool {
        let lifecycle = reduceMotion ? nil : transition
        guard heading.isFinite, spin.isFinite, progress.isFinite, exposure.isFinite, time.isFinite,
              radius.isFinite, radius > 0, lifecycle?.progress.isFinite != false,
              let reference = LiveHeroMeshPresentation.reaperReferenceRadius(for: sector, requiresParts: lifecycle != nil) else {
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

        let facing = heading + (reduceMotion || lifecycle != nil ? 0 : spin)
        let action: Motion = lifecycle == nil ? motion : .walk
        let q = min(1, max(0, progress))
        let vent: Double = if lifecycle != nil { 0 }
            else if reduceMotion { exposure > 0.05 ? 1 : 0 }
            else { min(1, max(0, exposure)) }
        let closedShoulder = 0.9
        let closedElbow = 0.3
        let exposedShoulder = closedShoulder - 1.18 * vent
        let exposedElbow = closedElbow + 0.48 * vent
        let angles: (shoulder: Double, elbow: Double, pitch: Double)
        switch action {
        case .walk: angles = (closedShoulder, closedElbow, 0)
        case .wind: angles = (-0.6, 0.1, 0.2 * (reduceMotion ? 1 : q))
        case .dash: angles = (-0.6, 0.1, -0.45)
        case .throwScythes: angles = (1.7 - (reduceMotion ? 0.5 : q) * 0.4, 0, 0)
        case .whirl: angles = (1.57, 0, 0)
        case .brake:
            let parked = reduceMotion ? 1 : 1 - pow(1 - min(1, q / 0.38), 3)
            angles = (1.57 + (exposedShoulder - 1.57) * parked, exposedElbow * parked, 0)
        case .signatureRecovery: angles = (exposedShoulder, exposedElbow, 0)
        }

        let mask: UInt8 = (leftScytheAway ? 1 : 0) | (rightScytheAway ? 2 : 0)
        let rig = LiveHeroMeshPresentation.ReaperMotion(shoulder: angles.shoulder, elbow: angles.elbow, pitch: angles.pitch,
                                                        time: reduceMotion || lifecycle != nil ? 0 : time, scytheMask: mask)
        let actorScale = radius / reference
        let animation = lifecycle.map {
            LiveHeroMeshPresentation.PieceAnimation(kind: $0.kind, progress: $0.progress, seed: id, actorScale: actorScale)
        }
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: facing, legsHeading: facing, headHeading: facing,
                                                 stridePhase: 0, strideWeight: 0, recoil: vent, pieceAnimation: animation,
                                                 worldGlowScale: reference / radius, reaperMotion: rig)
        projection.alpha = alpha
        let ready = projection.render(model: sector, pose: pose, at: position, depth: depth, scale: CGFloat(actorScale))
        return ready || startsBlank
    }

    func scytheSocket(id: Int, side: Int) -> CGPoint? {
        guard actorID == id, side != 0, activeTransition == nil else { return nil }
        return projection.socket(named: side < 0 ? "reaperScytheLeft" : "reaperScytheRight")
    }

    func wreckPieces(for id: Int) -> [BossWreckPiece] {
        guard actorID == id else { return [] }
        return projection.wreckPieces(limit: 12)
    }

    func hide() {
        guard actorID != nil else { return }
        projection.recycle()
        actorID = nil
        activeTransition = nil
    }
}
