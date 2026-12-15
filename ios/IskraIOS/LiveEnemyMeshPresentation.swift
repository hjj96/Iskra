import Foundation
import SpriteKit
import IskraCore

/// Keeps the nearby enemy poses live while the authored atlases carry the rest of the horde.
@MainActor
final class LiveEnemyMeshPresentation {
    static let maxLiveEnemies = 6

    @MainActor private final class Slot {
        let projection = LiveHeroMeshPresentation(family: .enemy)
        var model: String?
        var lastStrideSample: Int?
        var pose: LiveHeroMeshPresentation.Pose?
    }

    private var active: [Int: Slot] = [:]
    private var available: [Slot] = []
    private var cadence = EnemyPoseCadence()

    func recordFrame(at time: TimeInterval) {
        cadence.recordFrame(at: time)
    }

    private var seen: Set<Int> = []

    static func cyclePeriod(for model: String) -> Double? {
        LiveHeroMeshPresentation.enemyCyclePeriod(for: model)
    }

    func isActive(id: Int) -> Bool {
        active[id].map { !$0.projection.isHidden } ?? false
    }

    func beginFrame(preferredIDs: Set<Int>? = nil) {
        seen.removeAll(keepingCapacity: true)
        if let preferredIDs {
            for id in active.keys.filter({ !preferredIDs.contains($0) }) { release(id) }
        }
    }

    func render(id: Int, model: String, heading: Double, stridePhase: Double, strideWeight: Double,
                at position: CGPoint, depth: CGFloat, radius: Double? = nil,
                scale: CGFloat = 1, alpha: CGFloat = 1, in parent: SKNode) -> Bool {
        if seen.contains(id) { return isActive(id: id) }
        guard active[id] != nil || active.count < Self.maxLiveEnemies,
              let referenceRadius = LiveHeroMeshPresentation.enemyReferenceRadius(for: model),
              heading.isFinite, stridePhase.isFinite, strideWeight.isFinite else { return false }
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

        let weight = min(max(strideWeight, 0), 1)
        let phase = weight == 0 ? 0 : stridePhase - floor(stridePhase)
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: phase, strideWeight: weight, recoil: 0)
        let sample = cadence.strideSample(for: id)
        let refreshStride = sample == nil || sample != slot.lastStrideSample
        let needsPaint = slot.pose.map { Self.needsPaint(from: $0, to: pose, refreshStride: refreshStride) } ?? true
        if slot.model != model || needsPaint {
            slot.lastStrideSample = sample
            slot.pose = pose
            slot.model = model
        }
        slot.projection.alpha = alpha
        return slot.projection.render(model: model, pose: slot.pose ?? pose, at: position, depth: depth, scale: hullScale)
    }

    func socket(named name: String, id: Int) -> CGPoint? {
        active[id]?.projection.socket(named: name)
    }

    func endFrame() {
        for id in active.keys.filter({ !seen.contains($0) }) { release(id) }
    }

    func removeAll() {
        for id in Array(active.keys) { release(id) }
        seen.removeAll(keepingCapacity: true)
    }

    private func release(_ id: Int) {
        guard let slot = active.removeValue(forKey: id) else { return }
        slot.projection.recycle()
        slot.model = nil
        slot.pose = nil
        slot.lastStrideSample = nil
        available.append(slot)
    }

    private static func needsPaint(from previous: LiveHeroMeshPresentation.Pose, to next: LiveHeroMeshPresentation.Pose,
                                   refreshStride: Bool) -> Bool {
        let turn = (next.torsoHeading - previous.torsoHeading).truncatingRemainder(dividingBy: 2 * .pi)
        let headingChange = min(abs(turn), 2 * .pi - abs(turn))
        let phaseChange = abs(next.stridePhase - previous.stridePhase)
        let animationChange = min(phaseChange, 1 - phaseChange)
        return headingChange > .pi / 120
            || (previous.strideWeight == 0) != (next.strideWeight == 0)
            || abs(next.strideWeight - previous.strideWeight) > 0.02
            || (refreshStride && animationChange * max(previous.strideWeight, next.strideWeight) > 1 / 120)
    }
}
