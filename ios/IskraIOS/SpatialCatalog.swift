import Foundation
import IskraCore

/// Cards and captions can request stills. The source of a still is always
/// one of the real rigs, including the slot, branch, rank and edition.
@MainActor
enum SpatialCatalog {
    nonisolated private static let bearing = -Double.pi/3.3

    static func weapon(_ id: WeaponID, stage: Int, evolution: EvolutionID?=nil, variant: String?=nil) -> SpatialMesh? {
        let rank=max(1,min(4,stage))
        let upgrade=rank==4 ? (evolution ?? id.evolutions.first):nil
        let payload=[id.rawValue,upgrade?.rawValue ?? String(rank),variant].compactMap{$0}.joined(separator:"-")
        let angle=id == .missiles ? -1.02:bearing
        let pose=LiveHeroMeshPresentation.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                                stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
        for key in ["tool-armR-","mount-shR-","mount-back-","mount-chest-","tool-armL-"] {
            if let part=LiveHeroMeshPresentation.partPortrait(key+payload,pose:pose) {return part.volume}
        }
        if variant != nil {return weapon(id,stage:rank,evolution:upgrade)}
        return nil
    }

    static func hero(_ robot:RobotID, build:ChassisBuild?=nil, loadout:RobotLoadout?=nil) -> SpatialMesh? {
        var tools=loadout ?? RobotLoadout()
        if loadout==nil { _=tools.equip(.blaster,in:.armR) }
        let chassis=build ?? ChassisBuild(robot:robot)
        guard let fit=LiveMixedHeroFit.match(robot:robot,chassis:chassis,loadout:tools) else {return nil}
        let rig=LiveHeroMeshPresentation(family:.mixedHero)
        let pose=LiveHeroMeshPresentation.Pose(torsoHeading:bearing,legsHeading:bearing,
                     headHeading:bearing,stridePhase:0,strideWeight:0,recoil:0)
        guard rig.render(fit:fit,pose:pose,at:.zero,depth:0) else {return nil}
        return rig.shape
    }

    static func form(_ family:ChassisFamily, path:ChassisFormPath) -> SpatialMesh? {
        var shell=ChassisBuild(robot:.iskra)
        for item in family.definition.requirements {
            if let part=ChassisModule(part:item.part,rank:max(item.rank,4),branch:item.branch) {shell.fit(part)}
        }
        shell.setWorkshopForm(.colossus)
        shell.setFormAppearance(.init(family:family,profile:path))
        return hero(.iskra,build:shell)
    }

    private static func posed(_ family:LiveHeroMeshPresentation.AssetFamily,key:String,
                              heading:Double=bearing) -> SpatialMesh? {
        let rig=LiveHeroMeshPresentation(family:family)
        let pose=LiveHeroMeshPresentation.Pose(torsoHeading:heading,legsHeading:heading,
                          headHeading:heading,stridePhase:0.14,strideWeight:0.32,recoil:0)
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

    static func boss(_ id:BossID,sector:String) -> SpatialMesh? {
        func model(_ family:LiveHeroMeshPresentation.AssetFamily,_ base:String,_ suffix:String="") -> SpatialMesh? {
            posed(family,key:sector+suffix) ?? posed(family,key:base+suffix)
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
            if let link=model(.serpent,"rust","-link") {
                for i in 1...3 {
                    let step=Float(i)
                    let pos=XYZ(-length*0.36*step,length*0.49*step,0)
                    group.merge(link,at:pos,scale:1-step*0.05,angle:0.14*step)
                }
            }
            return group
        case .arachna:
            guard let art=ArachnaWalkArt.make(sector:sector) ?? ArachnaWalkArt.make(sector:"rust") else {return nil}
            art.apply(radius:53,heading:bearing,phase:0.17,weight:0.6,time:0.2)
            return art.shape
        case .core:
            guard let art=HiveCoreArt.make() else {return nil}
            art.apply(radius:56,time:0,rotation:0,phase:2,armorGap:3,exposure:0.72,
                      heading:bearing,laser:false,reduceMotion:true)
            return art.shape
        case .twins,.breaker:
            let group=SpatialMesh()
            let roles:[WorkshopBossRole] = id == .twins ? [.twinLeader,.twinPartner]:[.breaker]
            for role in roles {
                let partner=role == .twinPartner
                let art=WorkshopBossModel(role:role,groundScale:CGFloat(SpatialAxes.ground))
                art.apply(heading:partner ? -.pi-bearing:bearing,pose:.inspection(role),vulnerable:true,
                          reduceMotion:true,pilot:.zero,stroke:1,time:0,health:1,maximum:1,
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

    static func symbol(_ key:String) -> SpatialMesh? {
        let components=key.split(separator:"-").map(String.init)
        guard components.count>=3 else {return nil}
        let name=components[2]
        if key.hasPrefix("armory-icon-"),let id=WeaponID(rawValue:name),components.count>3 {
            if components[3]=="edition" {
                let rank=Armory.stage(at:id.definition.variantMinimumLevel ?? 1)
                return weapon(id,stage:rank,variant:components.dropFirst(4).joined(separator:"-"))
            }
            let evolution=components.count>4 ? EvolutionID(rawValue:components[4]):nil
            return weapon(id,stage:Int(components[3]) ?? 1,evolution:evolution)
        }
        if key.hasPrefix("equipment-mark-"),let id=WeaponID(rawValue:name) {return weapon(id,stage:1)}
        if key.hasPrefix("form-tree-"),let family=ChassisFamily(rawValue:name) {
            return form(family,path:components.last=="B" ? .b:.a)
        }
        if key.hasPrefix("module-icon-"),let part=ChassisPart(rawValue:name),
           let sample=ChassisModule(part:part,rank:2),
           let source=LiveMixedHeroFit.portrait(robot:.iskra,module:sample) {
            let angle=part == .back ? Double.pi*0.75:bearing
            let pose=LiveHeroMeshPresentation.Pose(torsoHeading:angle,legsHeading:angle,headHeading:angle,
                                            stridePhase:0,strideWeight:0,recoil:0,blueprint:true)
            return LiveHeroMeshPresentation.partPortrait(source,pose:pose)?.volume
        }
        return nil
    }
}
