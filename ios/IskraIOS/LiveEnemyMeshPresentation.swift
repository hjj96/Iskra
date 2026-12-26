import Foundation
import IskraCore

/// Every visible hostile, ally and escort owns a continuously posed hull.
/// Frozen units retain their last joint state until the ice breaks.
@MainActor
final class LiveEnemyMeshPresentation {
    private static let spareLimit = 24

    struct Contact {
        let time: Double
        let health: Double
        let maximum: Double
        let bearing: Vector2
    }

    @MainActor private final class Slot {
        var impact = ArmorImpact()
        let projection = LiveHeroMeshPresentation(family: .enemy)
        var model: String?
        var pose: LiveHeroMeshPresentation.Pose?
    }

    private var active: [Int: Slot] = [:]
    private var available: [Slot] = []
    private var seen: Set<Int> = []

    static func cyclePeriod(for model: String) -> Double? {
        LiveHeroMeshPresentation.enemyCyclePeriod(for: model)
    }

    func isActive(id: Int) -> Bool {
        active[id].map { !$0.projection.isHidden } ?? false
    }


    private(set) var ports = [Int:[String:XYZ]]()
    var visibleCount: Int { seen.count }
    func beginFrame() {
        seen.removeAll(keepingCapacity:true)
        ports.removeAll(keepingCapacity:true)
    }

    func socket3(named name:String, id:Int) -> XYZ? {
        ports[id]?[name] ?? active[id]?.projection.socket3(name)
    }

    func track(_ rig: LiveHeroMeshPresentation, id: Int) {
        ports[id] = rig.worldSockets()
    }

    func track(_ sockets: [String: XYZ], id: Int) {
        ports[id] = sockets
    }

    @discardableResult
    func render(id: Int, model: String, heading: Double, stridePhase: Double, strideWeight: Double,
                at position: CGPoint, depth: CGFloat, radius: Double? = nil,
                scale: CGFloat = 1, alpha: CGFloat = 1, opening: Double = 0, integrity: CGFloat? = nil,
                drive: VanguardPose? = nil, progress: Double? = nil, quiet: Bool = false, frozen: Bool = false,
                light: ArmorLight = .unlit, contact: Contact? = nil, height: Float = 0, allied: Bool = false,
                in parent: SpatialMesh) -> Bool {
        if seen.contains(id) { return isActive(id: id) }
        guard let referenceRadius = LiveHeroMeshPresentation.enemyReferenceRadius(for: model),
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
        seen.insert(id)

        let weight = min(max(strideWeight, 0), 1)
        let phase = weight == 0 ? 0 : stridePhase - floor(stridePhase)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: phase, strideWeight: weight, recoil: opening)
        if let contact {
            pose.armorLight = slot.impact.sample(light:light,at:contact.time,health:contact.health,maximum:contact.maximum,
                                                 towardsPilot:contact.bearing,quiet:quiet || frozen)
        }
        if slot.model != model || !frozen {
            slot.model = model
            slot.pose = pose
        } else {
            slot.pose?.armorLight = pose.armorLight
            slot.pose?.recoil = opening
        }
        let rig = slot.projection
        rig.alpha = alpha
        rig.lift = height
        rig.setFrostCast(frozen)
        if allied { rig.tint = ink(0x49DBFF,0.53) }
        guard rig.render(model:model, pose:slot.pose ?? pose, at:position, depth:depth, scale:hullScale) else { return false }
        rig.emit(to:parent)
        if let integrity, integrity < 0.999 || drive?.phase == .vent {
            let rise = Float(max(22, (rig.geometryBounds.maxY + 5) * hullScale))
            parent.integrity(at:rig.origin+XYZ(0,0,rise/SpatialAxes.c),fraction:Float(integrity),
                             width:24, tint:ink(drive?.phase == .vent ? 0xFFF9DC : 0xFF7861))
        }
        if let drive, drive.phase != .pursue {
            Self.actuate(drive, at:Float(progress ?? drive.progress), heading:Float(heading),
                         rig:rig, opening:Float(opening), quiet:quiet, batch:parent)
        }
        return true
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
        slot.impact = ArmorImpact()
        slot.pose = nil
        if available.count < Self.spareLimit { available.append(slot) }
    }


    private static func actuate(_ drive: VanguardPose, at t: Float, heading: Float,
                                 rig: LiveHeroMeshPresentation, opening: Float, quiet: Bool, batch: SpatialMesh) {
        guard let vent = rig.socket3("vent") else { return }
        let forward = SpatialAxes.north(heading)
        let strength: Float = quiet ? 0.53 : 0.48+0.49*t
        if drive.phase == .vent {
            let radius = 2.8+1.9*opening
            batch.beacon(vent,radius:radius,color:ink(0xFFDA77,0.64))
            batch.ring(vent,radius*1.4,ink(0xFFF6DC),width:0.84,sides:6,normal:forward)
            return
        }
        switch drive.kind {
        case .ram:
            for key in ["exhaustL","exhaustR"] {
                guard let pipe = rig.socket3(key) else { continue }
                let length: Float = drive.phase == .strike ? 18 : 6
                batch.tube(pipe,pipe-forward*length,2.4,ink(0xFF7048,strength,1.62),end:0,pass:.light)
                batch.beacon(pipe,radius:1.75,color:ink(0xFFBE82,strength))
            }
        case .fork:
            for key in ["muzzleL","muzzleR"] {
                guard let bore = rig.socket3(key) else { continue }
                let hot = drive.phase == .strike
                batch.tube(bore,bore+forward*(hot ? 10 : 2),2.4,ink(0xFF559B,strength),end:0,pass:.light)
                batch.beacon(bore,radius:1.6+0.8*strength,color:ink(0xFF599F,strength))
            }
        case .rotor:
            guard drive.phase != .strike else { return }
            for i in 0..<3 {
                let bearing = heading + 2.0944*Float(i) + (quiet ? 0 : t*5)
                let d = SpatialAxes.north(bearing)
                let low = vent + d*2, high = vent + d*(5 + t*4) + XYZ(0,0,1.1)
                batch.tube(low,high,0.9,ink(0xFFC663,0.81),end:0.3,sides:4,pass:.light)
            }
        }
    }
}
