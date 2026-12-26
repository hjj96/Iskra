import Foundation
import IskraCore

/// A short, one-shot motion when a fitted model is revealed. All times are
/// normalized. The last sample matches the idle rig exactly. This also lets
/// Reduce Motion skip the entire transition without choosing a different art.
struct SpatialReveal {
    static let duration = 0.78
    static let rest = SpatialReveal(progress: 1)
    let t: Double
    let yaw: Double
    let scan: Double
    let beat: Double
    let travel: Double

    init(progress: Float, turn: Double = 0) {
        let v = min(1, max(0, Double(progress)))
        let u = 1 - v
        t = v
        let lift = v == 1 ? 0 : sin(.pi * v)
        yaw = -0.51 * u * u * u + 0.043 * lift + (turn.isFinite ? turn.truncatingRemainder(dividingBy: 2 * .pi) : 0)
        scan = 0.195 * lift * cos(v * .pi)
        beat = lift * lift
        travel = v * (2 - v)
    }

    /// A preview runs the actual bearings. Integer turns land exactly
    /// on the idle pose so a card can stop drawing once it is at rest.
    func toolPose(heading: Double) -> LiveHeroMeshPresentation.Pose {
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading,
            headHeading: heading, stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
        if t < 1 {
            let spin = 4 * Double.pi * (travel - 1)
            // A standalone tool has a single spindle. Belt drums need
            // their physical mount identifier, including the second wrist.
            pose.drumAngles = ["armL": spin, "armR": spin, "shL": spin, "shR": spin]
        }
        return pose
    }

    var turbine: ReactorMotion {
        var rotor = ReactorMotion.rest
        rotor.wheel = -2 * .pi * (1 - travel)
        rotor.open = 0.65 * beat
        rotor.output += 0.61 * beat
        rotor.visor = 0.79 * beat
        rotor.antenna = 4 * scan
        return rotor
    }
}

/// Cards and slots use the same rigs as the field, including the
/// handedness of the mount, branch, rank and edition.
@MainActor
enum SpatialCatalog {
    nonisolated private static let bearing = -Double.pi/3.3

    static func weapon(_ id: WeaponID, stage: Int, evolution: EvolutionID?=nil, variant: String?=nil,
                       reveal: SpatialReveal = .rest) -> SpatialMesh? {
        let rank=max(1,min(4,stage))
        let upgrade=rank==4 ? (evolution ?? id.evolutions.first):nil
        let payload=[id.rawValue,upgrade?.rawValue ?? String(rank),variant].compactMap{$0}.joined(separator:"-")
        let angle=(id == .missiles ? -1.02:bearing) + reveal.yaw
        let pose = reveal.toolPose(heading: angle)
        for key in ["tool-armR-","mount-shR-","mount-back-","mount-chest-","tool-armL-"] {
            if let part=LiveHeroMeshPresentation.partPortrait(key+payload,pose:pose) {return part.volume}
        }
        if variant != nil {return weapon(id,stage:rank,evolution:upgrade,reveal:reveal)}
        return nil
    }

    static func hero(_ robot:RobotID, build:ChassisBuild?=nil, loadout:RobotLoadout?=nil,
                     reveal: SpatialReveal = .rest) -> SpatialMesh? {
        var tools=loadout ?? RobotLoadout()
        if loadout==nil { _=tools.equip(.blaster,in:.armR) }
        let chassis=build ?? ChassisBuild(robot:robot)
        guard let fit=LiveMixedHeroFit.match(robot:robot,chassis:chassis,loadout:tools) else {return nil}
        let rig=LiveHeroMeshPresentation(family:.mixedHero)
        let angle = bearing + reveal.yaw
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: angle, legsHeading: angle - reveal.scan * 0.5,
            headHeading: angle + reveal.scan, stridePhase: reveal.travel, strideWeight: 0.56 * reveal.beat, recoil: 0)
        pose.reactor = reveal.turbine
        pose.helmetSignal = reveal.beat
        pose.radarSweep = 4 * reveal.scan
        guard rig.render(fit:fit,pose:pose,at:.zero,depth:0) else {return nil}
        return rig.shape
    }

    static func drive(_ fit: LiveMixedHeroFit, reveal: SpatialReveal = .rest) -> SpatialMesh? {
        guard let unit = fit.retrofit else { return nil }
        let turn: Double = switch unit {
        case .hammerArms: 3.80
        case .snakeLegs: 2.40
        default: 1.07
        }
        let angle = turn + reveal.yaw
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                                                stridePhase: 0, strideWeight: 0, recoil: 0, blueprint: true)
        pose.sleeveLock = min(1, 0.32 + 0.86 * reveal.travel)
        pose.sleeveLoad = 0.74 * reveal.beat
        pose.sleeveSweep = unit == .snakeLegs ? reveal.scan * 1.6 : 0
        return LiveHeroMeshPresentation.drivePortrait(fit, pose: pose)
    }

    static func form(_ family:ChassisFamily, path:ChassisFormPath, reveal: SpatialReveal = .rest) -> SpatialMesh? {
        var shell=ChassisBuild(robot:.iskra)
        for item in family.definition.requirements {
            if let part=ChassisModule(part:item.part,rank:max(item.rank,4),branch:item.branch) {shell.fit(part)}
        }
        shell.setWorkshopForm(.colossus)
        shell.setFormAppearance(.init(family:family,profile:path))
        return hero(.iskra,build:shell,reveal:reveal)
    }

    private static func posed(_ family:LiveHeroMeshPresentation.AssetFamily,key:String,
                              heading:Double=bearing, reveal: SpatialReveal = .rest) -> SpatialMesh? {
        let rig=LiveHeroMeshPresentation(family:family)
        let angle = heading + reveal.yaw
        let pose = LiveHeroMeshPresentation.Pose(torsoHeading: angle, legsHeading: angle - reveal.scan * 0.5,
            headHeading: angle + reveal.scan, stridePhase: 0.14 + reveal.travel,
            strideWeight: 0.32 + 0.61 * reveal.beat, recoil: 0)
        guard rig.render(model:key,pose:pose,at:.zero,depth:0) else {return nil}
        return rig.shape
    }

    static func enemy(_ id:EnemyKind,sector:String="rust") -> SpatialMesh? {
        if let name=BattleScene.liveEnemyName(for:id) {
            return posed(.enemy,key:sector+"-"+name) ?? posed(.enemy,key:"rust-"+name)
        }
        let result=SpatialMesh()
        let center=XYZ(0,0,14)
        result.tube(.zero,center,8.5,ink(0x272038),end:5.3,sides:6,edge:ink(0xAA8CFF))
        result.gem(center+XYZ(0,0,10),XYZ(7.4,7.4,11.4),ink(0xB971FF),edge:ink(0xF5EAFF))
        return result
    }

    static func boss(_ id:BossID,sector:String, reveal: SpatialReveal = .rest) -> SpatialMesh? {
        func model(_ family:LiveHeroMeshPresentation.AssetFamily,_ base:String,_ suffix:String="") -> SpatialMesh? {
            posed(family,key:sector+suffix,reveal:reveal) ?? posed(family,key:base+suffix,reveal:reveal)
        }
        switch id {
        case .hammer:return model(.hammer,"rust","-walk")
        case .hive:return model(.hive,"hive")
        case .warden:return model(.warden,"neon")
        case .reaper:return model(.reaper,"orbit")
        case .sluice:return model(.sluice,"cryo")
        case .dockkeeper:return model(.dockkeeper,"orbit")
        case .serpent:
            guard let head=model(.serpent,"rust","-head") else {return nil}
            let length=Float(max(head.bounds.height,head.bounds.width))
            let group=SpatialMesh()
            group.merge(head,at:.zero)
            var cursor = XYZ.zero
            for i in 1...3 {
                let step = Double(i)
                let curl = 0.14 * step + 0.24 * reveal.beat * sin(reveal.t * .pi * 2 - 0.87 * step)
                let turn = reveal.yaw + curl
                cursor += XYZ(-length * 0.36, length * 0.49, 0).yaw(Float(turn - 0.14 * step))
                func part(_ name: String) -> SpatialMesh? {
                    posed(.serpent, key: name + "-link", heading: bearing + curl, reveal: reveal)
                }
                if let link = part(sector) ?? part("rust") {
                    group.merge(link, at: cursor, scale: 1 - Float(step) * 0.05)
                }
            }
            return group
        case .arachna:
            guard let art=ArachnaWalkArt.make(sector:sector) ?? ArachnaWalkArt.make(sector:"rust") else {return nil}
            art.apply(radius:53, heading:bearing + reveal.yaw, phase:0.17 + 2 * .pi * (reveal.travel - 1),
                      weight:0.6 + 0.35 * reveal.beat, time:0.2 * reveal.t)
            return art.shape
        case .core:
            guard let art=HiveCoreArt.make() else {return nil}
            art.apply(radius:56, time:reveal.t - 1, rotation:reveal.yaw, phase:2,
                      armorGap:16.36 + reveal.beat * 4.8, exposure:0.72 + 0.25 * reveal.beat,
                      heading:bearing + reveal.yaw, laser:false, reduceMotion:false)
            return art.shape
        case .twins,.breaker:
            let group=SpatialMesh()
            let roles:[WorkshopBossRole] = id == .twins ? [.twinLeader,.twinPartner]:[.breaker]
            for role in roles {
                let partner=role == .twinPartner
                let art=WorkshopBossModel(role:role,groundScale:CGFloat(SpatialAxes.ground))
                let angle = partner ? -.pi - bearing - reveal.yaw : bearing + reveal.yaw
                art.apply(heading:angle,pose:.inspection(role),vulnerable:true,
                          reduceMotion:false,pilot:.zero,stroke:1,time:reveal.t - 1,health:1,maximum:1,
                          light:.unlit,bearing:Vector2(x:0,y:-1),position:.zero)
                group.merge(art.shape,at:partner ? XYZ(64,21,0):.zero)
            }
            return group
        }
    }

    static func landmark(_ sector:MapID) -> SpatialMesh {
        let key:WorldMachine=switch sector {
        case .rust:.press
        case .cryo:.vent
        case .neon:.structure(.tower,.init(.rectangle(halfWidth:23,halfDepth:17)))
        case .orbit:.beacon(.orbit)
        case .hive:.geyser
        case .spillway:.structure(.sluicebank,.init(.rectangle(halfWidth:38,halfDepth:19)))
        }
        return machine(key)
    }

    static func machine(_ key:WorldMachine) -> SpatialMesh {
        let result=SpatialMesh()
        SpatialMachine(key).emit(.init(stroke:0.83,release:0.17,power:0.31,lamp:1),at:.zero,to:result)
        return result
    }

    static func pickup(_ item:FieldLootFigure) -> SpatialMesh {
        let result=SpatialMesh()
        SpatialLoot.emit(item,at:.zero,yaw:SpatialLoot.angle(item,id:0,time:0,quiet:true),to:result)
        return result
    }

    static func symbol(_ key:String, reveal: SpatialReveal = .rest) -> SpatialMesh? {
        if key.hasPrefix("tool-") || key.hasPrefix("mount-") {
            let angle = (key.contains("-missiles-") ? -1.02 : bearing) + reveal.yaw
            let pose = reveal.toolPose(heading: angle)
            return LiveHeroMeshPresentation.partPortrait(key, pose: pose)?.volume
        }
        let components=key.split(separator:"-").map(String.init)
        guard components.count>=3 else {return nil}
        let name=components[2]
        if key.hasPrefix("armory-icon-"),let id=WeaponID(rawValue:name),components.count>3 {
            if components[3]=="edition" {
                let rank=Armory.stage(at:id.definition.variantMinimumLevel ?? 1)
                return weapon(id,stage:rank,variant:components.dropFirst(4).joined(separator:"-"),reveal:reveal)
            }
            let evolution=components.count>4 ? EvolutionID(rawValue:components[4]):nil
            return weapon(id,stage:Int(components[3]) ?? 1,evolution:evolution,reveal:reveal)
        }
        if key.hasPrefix("equipment-mark-"),let id=WeaponID(rawValue:name) {return weapon(id,stage:1,reveal:reveal)}
        if key.hasPrefix("form-tree-"),let family=ChassisFamily(rawValue:name) {
            return form(family,path:components.last=="B" ? .b:.a,reveal:reveal)
        }
        if key.hasPrefix("module-icon-"),let part=ChassisPart(rawValue:name),
           let sample=ChassisModule(part:part,rank:2),
           let source=LiveMixedHeroFit.portrait(robot:.iskra,module:sample) {
            let angle=(part == .back ? Double.pi*0.75:bearing) + reveal.yaw
            let pose=LiveHeroMeshPresentation.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                            stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
            return LiveHeroMeshPresentation.partPortrait(source,pose:pose)?.volume
        }
        return nil
    }
}

/// A miniature of the actual training arena. The practice seed, obstacle
/// volumes, shutter clock and damage-side test are shared with the live run.
@MainActor
final class SpatialRouteBriefing {
    let sector: SupplementalSectorID
    let frame = SpatialFrame()
    private let world: BattleSnapshot
    private let pilot = LiveHeroMeshPresentation(family: .mixedHero)
    private let fit: LiveMixedHeroFit?
    private let scenery = SpatialArena()
    private let framing: CGRect
    private let cueTime: Double

    init(_ sector: SupplementalSectorID) {
        self.sector = sector
        let definition = sector.definition
        let route = definition.route
        world = Battle(seed: sector.practiceSeed, armoryEnabled: true, startingSupplementalArena: sector).snapshot
        fit = LiveMixedHeroFit.match(robot: .iskra, chassis: world.chassis, loadout: world.loadout)
        let color = SectorLighting.forArena(.rust, supplemental: sector)
        frame.background = ink(color.ground)
        frame.grid = ink(color.major)
        frame.glow = 0.43
        let points = route.safePath + route.shortcutPaths.flatMap { $0 }
            + route.obstacles.map(\.position) + [route.beacon, route.cache]
        var area = CGRect.null
        for p in points {
            let at = SpatialAxes.screen(SpatialAxes.floor(p))
            area = area.union(CGRect(x: at.x - 58, y: at.y - 36, width: 116, height: 106))
        }
        framing = area
        let hazard = definition.hazard
        switch hazard.geometry {
        case .inductionPlate(_, _, let start, let strike, _, _):
            cueTime = max(0, start + (strike - start) * 0.54 - hazard.phaseOffset)
        case .dockShutters(_, _, _, _, let duration):
            cueTime = duration * 0.54
        }
    }

    func prepare() async {
        if let fit { await LiveHeroMeshPresentation.awaitMixedHero(fit) }
    }

    func pose(size: CGSize, elapsed: Double, quiet: Bool) -> SpatialFrame {
        let scale = min(max(1, size.width) / framing.width, max(1, size.height) / framing.height)
        let span = CGSize(width: max(1, size.width) / scale, height: max(1, size.height) / scale)
        frame.begin(focus: CGPoint(x: framing.midX, y: framing.midY), span: span)
        frame.groundPlane()
        let clock = cueTime + (quiet ? 0 : max(0, elapsed))
        var hazard = SupplementalArenaHazards(sector: sector)
        let preview = hazard.advance(to: clock).snapshot
        scenery.render(world, previous: world, fraction: 1, viewport: framing.insetBy(dx: -100, dy: -100),
                       to: frame.mesh, time: clock, clock: clock, reduced: quiet, priorLoot: [:],
                       previousSpread: [:], currentSpread: [:], practice: false, briefing: preview)
        let deck = Deck(mesh: frame.mesh)
        deck.arc(deck.point(sector.definition.route.cache), 25, color: ink(0xFFC16A, 0.95), thickness: 2.3)
        let p = world.playerPosition
        frame.illuminate(SpatialAxes.floor(p), radius: 59, power: 0.065, hot: false)
        deck.arc(deck.point(p), 27, color: ink(0x72EAFF, 0.85), thickness: 1.65)
        if let fit {
            let pose = LiveHeroMeshPresentation.Pose(torsoHeading: 1.86, legsHeading: 1.86, headHeading: 1.86,
                                                      stridePhase: 0, strideWeight: 0, recoil: 0)
            if pilot.render(fit: fit, pose: pose, at: SpatialAxes.screen(SpatialAxes.floor(p)), depth: 0) {
                pilot.emit(to: frame.mesh)
            }
        }
        return frame
    }
}

/// A reusable volume for inventory slots and menu cards. It owns vertex data
/// only. Each view has its own lens, pose, and render target. An introductory
/// scan runs along real ridges as the object turns into its inspection pose.
final class SpatialModel {
    // When a source rig can move, rebuild its posed facets for the new
    // bearing. Rotating a mesh that only contains the previously visible
    // faces would expose missing panels along the trailing silhouette.
    typealias Motion = @MainActor (SpatialReveal) -> SpatialMesh?
    private let motion: Motion?
    let source: SpatialMesh
    let bounds: CGRect
    private let pivot: XYZ
    private let base: Float
    private let height: Float
    var memoryCost: Int {
        let vertices = source.solids.count + source.glass.count + source.light.count
        return vertices * MemoryLayout<SpatialVertex>.stride + source.edges.count * MemoryLayout<SpatialEdge>.stride
    }

    init?(_ mesh: SpatialMesh, motion: Motion? = nil) {
        self.motion = motion
        let bounds = mesh.bounds
        guard !mesh.isEmpty, bounds.width.isFinite, bounds.height.isFinite, !bounds.isEmpty else { return nil }
        var lo = XYZ(repeating: .greatestFiniteMagnitude)
        var hi = -lo
        func sample(_ p: XYZ) {
            lo = XYZ(min(lo.x,p.x), min(lo.y,p.y), min(lo.z,p.z))
            hi = XYZ(max(hi.x,p.x), max(hi.y,p.y), max(hi.z,p.z))
        }
        for vertices in [mesh.solids, mesh.glass, mesh.light] {
            for vertex in vertices { sample(vertex.point) }
        }
        for edge in mesh.edges { sample(edge.a); sample(edge.b) }
        self.source = mesh
        self.bounds = bounds
        pivot = (lo + hi) * 0.5
        base = lo.z
        height = max(0.01, hi.z - lo.z)
    }

    /// One camera for the entire sweep. Relative to the local pivot, a
    /// vertex at radius r spans [-r, r] horizontally. At the field pitch
    /// its projected height ranges from z·cos - r·sin to z·cos + r·sin.
    /// Include ridge lines and a margin for the far-side bevels that are
    /// culled on the reference pose. A parked badge never pays this cost.
    @MainActor private lazy var turntable: CGSize = {
        var radius: Float = 0
        var low = Float.greatestFiniteMagnitude
        var high = -low
        func sample(_ p: XYZ) {
            let d = p - pivot
            let r = sqrt(d.x * d.x + d.y * d.y)
            radius = max(radius, r)
            let z = d.z * SpatialAxes.c
            low = min(low, z - r * SpatialAxes.s)
            high = max(high, z + r * SpatialAxes.s)
        }
        for vertices in [source.solids, source.glass, source.light] {
            for vertex in vertices { sample(vertex.point) }
        }
        for edge in source.edges { sample(edge.a); sample(edge.b) }
        return CGSize(width: CGFloat(radius * 2) * 1.04, height: CGFloat(high - low) * 1.07)
    }()

    @MainActor func pose(in frame: SpatialFrame, size: CGSize, progress: Float = 1, turn: Double? = nil) {
        let t = min(1, max(0, progress))
        frame.begin(focus: .zero, span: size, transparent: true)
        let mesh = frame.mesh
        let reveal = SpatialReveal(progress: t, turn: turn ?? 0)
        let atRest = t == 1 && reveal.yaw == 0
        if !atRest {
            if let posed = motion?(reveal), !posed.isEmpty {
                mesh.solids = posed.solids
                mesh.glass = posed.glass
                mesh.light = posed.light
                mesh.edges = posed.edges
            } else if motion == nil {
                // Fully enclosed, generated solids such as passive upgrades.
                let angle = Float(reveal.yaw)
                mesh.merge(source, at: pivot - pivot.yaw(angle), angle: angle)
            } else {
                // An asset may still be loading. Hold its known-good volume
                // for this tick and let the next update retry.
                mesh.merge(source, at: .zero)
            }
            if t < 1 {
                let scan = t * 1.35 - 0.16
                for i in mesh.edges.indices {
                    let edge = mesh.edges[i]
                    let h = ((edge.a.z + edge.b.z) * 0.5 - base) / height
                    let power = max(0, 1 - abs(h - scan) * 6.25)
                    if power > 0 {
                        let light = ink(0xB7F5FF, edge.color.w, 1.61)
                        mesh.edges[i].color += (light - edge.color) * (power * power)
                    }
                }
            }
        } else {
            // Swift arrays share storage until mutated. The badge therefore
            // keeps neither a second copy of the rig nor a rendered picture.
            mesh.solids = source.solids
            mesh.glass = source.glass
            mesh.edges = source.edges
            mesh.light = source.light
        }
        let box = atRest ? bounds : mesh.bounds
        let w = max(1, size.width), h = max(1, size.height)
        let span = turn == nil ? bounds.size : turntable
        let zoom = 0.89 * min(w / max(span.width, box.width), h / max(span.height, box.height))
        frame.focus = CGPoint(x: box.midX, y: box.midY)
        frame.span = CGSize(width: w / zoom, height: h / zoom)
        frame.glow = 0.37
    }

    static func blueprint() -> SpatialMesh {
        let mesh = SpatialMesh()
        let c = ink(0x68E8FF, 1, 1.05)
        let size: Float = 5.2
        let p = XYZ(repeating: size)
        let angle = Float.pi / 4
        mesh.box(.zero, p, ink(0x19506A), angle: angle)
        let a = XYZ(-size, -size, size).yaw(angle)
        let b = XYZ(size, -size, size).yaw(angle)
        let d = XYZ(size, size, size).yaw(angle)
        let e = XYZ(-size, size, size).yaw(angle)
        let drop = XYZ(0,0,size*2)
        for (x,y) in [(a,b),(b,d),(d,e),(e,a)] {
            mesh.line(x,y,c,1.04)
            mesh.line(x,x-drop,c,1.04)
            mesh.line(x-drop,y-drop,c,1.04)
        }
        return mesh
    }
}

/// Passive upgrades do not mount a weapon. Use distinct mechanical volumes
/// so a health choice cannot be mistaken for a second copy of a gun.
enum SpatialUpgrade: String, CaseIterable {
    case arsenal, capacitor, armour, servos, area

    func build() -> SpatialMesh {
        let out = SpatialMesh()
        let rim = ink(0xD4E7F5)
        let steel = ink(0x64748B)
        let dark = ink(0x22334D)
        let light = ink(0x71EEFF, 1, 1.53)
        let k = XYZ(0,0,1)
        switch self {
        case .arsenal:
            // Three charge cells in a common magazine.
            let rack = XYZ(1,0.42,0).unit
            for i in -1...1 {
                let p = rack * (Float(i) * 5.7)
                out.tube(p, p + 10 * k, 2.65, steel, sides: 6, edge: rim)
                out.tube(p + 10 * k, p + 14 * k, 2.48, ink(0xFFD692, 1, 1.27), end: 0.62, sides: 6)
            }
            out.box(2.6 * k, XYZ(9.2,3.3,2.4), dark, angle: 0.4, edge: rim)
        case .capacitor:
            out.tube(2 * k, 14 * k, 4.3, dark, sides: 8, edge: rim)
            for z: Float in [4,8,12] {
                out.tube(k * z, k * (z + 1.84), 4.9, light, sides: 8)
            }
            out.tube(.zero, k * 3, 5.8, steel, sides: 8, edge: rim)
            out.tube(k * 14, k * 17, 5.8, steel, end: 4.7, sides: 8, edge: rim)
            out.tube(k * 17, k * 19, 2.4, dark, sides: 6, edge: rim)
        case .armour:
            // A central crease divides the two slanted faces of a shield.
            let top = XYZ(0,-3.4,18), bottom = XYZ(0,-2.8,0)
            for side: Float in [-1,1] {
                let u = XYZ(side * 9,0,15), v = XYZ(side * 8,0,6)
                let back = XYZ(0,3,-0.6)
                out.quad(top, u, v, bottom, side < 0 ? steel : ink(0x374C67))
                out.quad(top, u, u+back, top+back, steel)
                out.quad(u, v, v+back, u+back, dark)
                out.quad(v, bottom, bottom+back, v+back, dark)
                out.quad(top+back, bottom+back, v+back, u+back, dark)
                out.line(top, u, rim); out.line(u, v, rim); out.line(v, bottom, rim)
                out.line(top+back, u+back, rim); out.line(u+back, v+back, rim)
                out.line(u, u+back, rim)
            }
            out.line(top, bottom, light, 1.22)
        case .servos:
            let axis = XYZ(0.74,0,1).unit
            let across = XYZ(0.8,-1,0).unit
            for p in [XYZ.zero, axis * 14] {
                out.tube(p-across*3, p+across*3, 4.8, steel, sides: 8, edge: rim)
                out.tube(p+across*3, p+across*3.48, 2.3, dark, sides: 8, edge: light)
            }
            out.tube(axis * 3, axis * 8, 3.28, dark, sides: 6, edge: rim)
            out.tube(axis * 8, axis * 11, 1.88, light, sides: 6)
        case .area:
            out.tube(.zero, k * 5, 6.4, dark, end: 4.7, sides: 8, edge: rim)
            out.gem(k * 6, XYZ(3.2,3.2,5.1), light)
            for i in 0..<4 {
                let start = Float(i) * .pi / 2 + 0.14
                // Each open arc is made of short pentagonal pipes.
                var p = SpatialAxes.north(start) * 11 + k * 3
                for j in 1...4 {
                    let a = start + Float(j) * 0.315
                    let q = SpatialAxes.north(a) * 11 + k * 3
                    out.tube(p, q, 1.11, light, sides: 5)
                    p = q
                }
            }
        }
        return out
    }
}
