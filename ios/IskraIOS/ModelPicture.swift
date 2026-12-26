import IskraCore
import SwiftUI
import UIKit

/// Metal is also the source of the small, static UI marks. Their cache is
/// independent of gameplay and can be dropped entirely under memory pressure.
@MainActor
final class ModelPicture {
    static let shared=ModelPicture()
    private let cache=NSCache<NSString,UIImage>()
    private let renderer=IskraMetal.shared.map { MetalStage($0) }
    private init() {
        cache.totalCostLimit=12*1024*1024
        cache.countLimit=98
    }

    static func frame(_ model:SpatialMesh,bounds:CGRect,canvas:CGSize,zoom:CGFloat) -> SpatialFrame {
        let scene=SpatialFrame()
        let unit=max(0.001,zoom)
        let size=CGSize(width:max(1,canvas.width)/unit,height:max(1,canvas.height)/unit)
        scene.begin(focus:CGPoint(x:bounds.midX,y:bounds.midY),span:size,transparent:true)
        scene.mesh.merge(model,at:.zero)
        scene.glow=0.37
        return scene
    }

    private func render(_ id:String,size:CGSize=CGSize(width:174,height:174),
                        build:() -> SpatialMesh?) -> UIImage? {
        let key=id as NSString
        if let result=cache.object(forKey:key) {return result}
        guard let renderer,let mesh=build(),!mesh.isEmpty else {return nil}
        let bounds=mesh.bounds
        guard bounds.width.isFinite,bounds.height.isFinite,!bounds.isEmpty else {return nil}
        let zoom=0.89*min(size.width/bounds.width,size.height/bounds.height)
        let frame=Self.frame(mesh,bounds:bounds,canvas:size,zoom:zoom)
        guard let image=renderer.portrait(frame,size:size) else {return nil}
        cache.setObject(image,forKey:key,cost:Int(size.width*size.height)*4)
        return image
    }

    func symbol(_ name:String) -> UIImage? {
        render(name) {SpatialCatalog.symbol(name)}
    }
    func part(_ name:String,heading:Int) -> UIImage? {
        render("part_\(name)_\(heading)") {ChassisArt.portraitFrame(donor:name,heading:heading)?.volume}
    }
    func pickup(_ item:FieldLootFigure) -> UIImage? {
        render("item_\(item.rawValue)",size:CGSize(width:90,height:90)) {SpatialCatalog.pickup(item)}
    }
    func robot(_ id:RobotID) -> UIImage? {
        render("pilot_\(id.rawValue)") {SpatialCatalog.hero(id)}
    }
    func assembly(_ key:String,robot:RobotID,build:ChassisBuild,gear:RobotLoadout) -> UIImage? {
        render("assembly_"+key,size:CGSize(width:248,height:248)) {
            SpatialCatalog.hero(robot,build:build,loadout:gear)
        }
    }
    func enemy(_ id:EnemyKind) -> UIImage? {
        render("enemy_\(id.rawValue)") {SpatialCatalog.enemy(id)}
    }
    func boss(_ id:BossID,sector:String) -> UIImage? {
        render("boss_\(id.rawValue)_\(sector)",size:CGSize(width:244,height:244)) {
            SpatialCatalog.boss(id,sector:sector)
        }
    }
    func landmark(_ sector:MapID) -> UIImage? {
        render("landmark_\(sector.rawValue)") {SpatialCatalog.landmark(sector)}
    }
    func apparatus(_ sector:SupplementalSectorID) -> UIImage? {
        render("apparatus_\(sector.rawValue)") {
            SpatialCatalog.machine(sector == .foundry ? .induction:.shutter(width:16,depth:9))
        }
    }
    func route(_ sector:SupplementalSectorID) -> UIImage? {
        render("expedition_\(sector.rawValue)",size:CGSize(width:750,height:388)) {
            let route=sector.definition.route
            let model=SpatialMesh()
            let machines=SpatialMachines()
            for item in route.obstacles {
                let p=SpatialAxes.floor(item.position)
                machines.model(.init(item)).emit(.init(),at:p,to:model)
            }
            let at=SpatialAxes.floor(route.beacon)
            machines.model(.beacon(.orbit)).emit(.station(time:0,progress:0,linked:false,reduced:true),at:at,to:model)
            model.ring(at,34,ink(0x67F4FF),width:2.4,squash:SpatialAxes.stretch)
            let stash=SpatialAxes.floor(route.cache)
            machines.model(.cache).emit(.supply(time:0,distance:0,reduced:true),at:stash,to:model)
            model.ring(stash,24,ink(0xFFC979),width:2.4,squash:SpatialAxes.stretch)
            return model
        }
    }
}

@MainActor
extension Image {
    static func model(_ picture:UIImage?) -> Image {
        if let picture {return Image(uiImage:picture)}
        return Image(systemName:"cube")
    }
    static func mark(_ name:String) -> Image { .model(ModelPicture.shared.symbol(name)) }
}
