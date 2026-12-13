import Foundation
import SpriteKit

/// Draws the source Serpent head and each link at their interpolated battle positions.
@MainActor
final class LiveSerpentMeshPresentation {
    struct Transition {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
    }

    static let maxLiveLinks = 16
    private static let linkUpdatesPerFrame = 8
    private static let linkInterval = 1.0 / 30

    @MainActor private final class LinkSlot {
        let projection = LiveHeroMeshPresentation(family: .serpent)
        var model: String?
        var pose: LiveHeroMeshPresentation.Pose?
        var lastUpdate = -Double.infinity
    }

    private let head = LiveHeroMeshPresentation(family: .serpent)
    private var headID: Int?
    private var headWasSeen = false
    private var activeHeadTransition: LiveMeshPieceAnimation.Kind?
    private var combatPoseOrigin: Double?
    private var links: [Int: LinkSlot] = [:]
    private var available: [LinkSlot] = []
    private var seen: Set<Int> = []
    private var lane = 1
    private var updatesLeft = 0

    static func prepare(sector: String) {
        LiveHeroMeshPresentation.prepareSerpentModels(["\(sector)-head", "\(sector)-link", "\(sector)-turret"])
    }

    func beginFrame() {
        headWasSeen = false
        seen.removeAll(keepingCapacity: true)
        lane = 1 - lane
        updatesLeft = Self.linkUpdatesPerFrame
    }

    func renderHead(id: Int, sector: String, heading: Double, jaw: Double, exposure: Double, time: Double,
                    at position: CGPoint, depth: CGFloat, radius: Double, alpha: CGFloat = 1,
                    reduceMotion: Bool = false, frozen: Bool = false, transition: Transition? = nil, in parent: SKNode) -> Bool {
        let model = "\(sector)-head"
        let lifecycle = reduceMotion ? nil : transition
        guard heading.isFinite, jaw.isFinite, exposure.isFinite, time.isFinite, radius.isFinite, radius > 0,
              lifecycle?.progress.isFinite != false,
              let reference = LiveHeroMeshPresentation.serpentReferenceRadius(for: model, requiresParts: lifecycle != nil) else { return false }
        let arrival = lifecycle?.kind == .arrival
        let startsBlank = arrival && (lifecycle?.progress ?? 1) <= 0
        if headID != id || (startsBlank && activeHeadTransition != .arrival) {
            head.recycle()
            headID = id
            activeHeadTransition = nil
            combatPoseOrigin = nil
        }
        if lifecycle == nil, activeHeadTransition != nil { combatPoseOrigin = time }
        activeHeadTransition = lifecycle?.kind
        mount(head, in: parent)
        headWasSeen = true
        head.alpha = alpha
        let actorScale = radius / reference
        let timeFromEndpoint = combatPoseOrigin.map { max(0, time - $0) }
        let progress = reduceMotion ? 1 : timeFromEndpoint.map { min(1, $0 / 0.12) } ?? 1
        let blend = progress * progress * (3 - 2 * progress)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                stridePhase: min(max(jaw / 1.22, 0), 1), strideWeight: blend,
                                                recoil: blend * min(max(exposure, 0), 1), repeatsCycle: false)
        if let lifecycle {
            // The transition primitives reference the fully seated, neutral head geometry.
            pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: 0, strideWeight: 0, recoil: 0, repeatsCycle: false,
                                                 pieceAnimation: .init(kind: lifecycle.kind, progress: lifecycle.progress,
                                                                       seed: id, actorScale: actorScale))
        } else if !reduceMotion, !frozen {
            pose.secondaryPhase = (timeFromEndpoint ?? time) * 12 / (2 * .pi)
        }
        pose.worldGlowScale = reference / radius
        let isReady = head.render(model: model, pose: pose, at: position, depth: depth, scale: CGFloat(actorScale))
        return isReady || startsBlank
    }

    func renderLink(id: Int, sector: String, index: Int, heading: Double, time: Double, hitFlash: Double,
                    at position: CGPoint, depth: CGFloat, radius: Double, alpha: CGFloat = 1,
                    reduceMotion: Bool = false, frozen: Bool = false, in parent: SKNode) -> Bool {
        if seen.contains(id) { return links[id]?.projection.isHidden == false }
        guard (0..<Self.maxLiveLinks).contains(index), alpha > 0, heading.isFinite, time.isFinite,
              hitFlash.isFinite, radius.isFinite, radius > 0 else { return false }
        let model = "\(sector)-\(index % 3 == 1 ? "turret" : "link")"
        let mayUpdate = lane == index % 2 && updatesLeft > 0
        guard let reference = LiveHeroMeshPresentation.serpentReferenceRadius(for: model) else { return false }

        let slot: LinkSlot
        if let current = links[id] {
            slot = current
        } else {
            guard mayUpdate, links.count < Self.maxLiveLinks else { return false }
            slot = available.popLast() ?? LinkSlot()
            links[id] = slot
        }
        seen.insert(id)

        let angle = max(0, time) * 11 + Double(index) * 0.85
        let phase = reduceMotion ? 0 : frozen ? (slot.pose?.stridePhase ?? 0) : (angle / (2 * .pi)).truncatingRemainder(dividingBy: 1)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                stridePhase: phase, strideWeight: 1, recoil: 0)
        pose.reactorOpacity = reduceMotion ? 0.35 : frozen ? (slot.pose?.reactorOpacity ?? 0.35) : 0.35 + sin(time * 4 + Double(index)) * 0.2
        pose.turretRadius = hitFlash > 0 ? 7 : 3
        pose.worldGlowScale = reference / radius
        if mayUpdate && (slot.model != model || (pose != slot.pose && time - slot.lastUpdate >= Self.linkInterval - 0.000001)) {
            slot.model = model
            slot.pose = pose
            slot.lastUpdate = time
            updatesLeft -= 1
        }
        guard let cached = slot.pose, slot.model == model else { return false }

        mount(slot.projection, in: parent)
        let bodyScale = radius / reference
        // Match the authored segment atlas, whose image sits around the z=12 body pivot.
        let anchor = CGPoint(x: position.x, y: position.y - 12 * 1.3 * cos(0.42) * bodyScale)
        slot.projection.alpha = alpha
        slot.projection.setHitFlash(CGFloat(min(max(hitFlash, 0), 1) * 0.4))
        return slot.projection.render(model: model, pose: cached, at: anchor, depth: depth, scale: CGFloat(bodyScale))
    }

    func wreckPieces(for id: Int) -> [BossWreckPiece] {
        if headID == id { return head.wreckPieces(limit: 8) }
        return links[id]?.projection.wreckPieces(limit: 1) ?? []
    }

    func endFrame() {
        if !headWasSeen, headID != nil {
            head.recycle()
            headID = nil
            activeHeadTransition = nil
            combatPoseOrigin = nil
        }
        for id in links.keys.filter({ !seen.contains($0) }) { release(id) }
    }

    func removeAll() {
        head.recycle()
        headID = nil
        activeHeadTransition = nil
        combatPoseOrigin = nil
        for id in Array(links.keys) { release(id) }
        seen.removeAll(keepingCapacity: true)
    }

    private func release(_ id: Int) {
        guard let slot = links.removeValue(forKey: id) else { return }
        slot.projection.recycle()
        slot.model = nil
        slot.pose = nil
        slot.lastUpdate = -.infinity
        available.append(slot)
    }

    private func mount(_ projection: SKNode, in parent: SKNode) {
        if projection.parent !== parent {
            projection.removeFromParent()
            parent.addChild(projection)
        }
    }
}
