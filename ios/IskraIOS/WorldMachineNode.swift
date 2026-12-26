import Foundation
import IskraCore

/// Keep the armour as local 3D meshes. Only the spindle needs a new basis
/// when it spins. Translating joints retain every original bevel.
struct SpatialMachine {
    private struct Plate {
        let part: WorldMachine.Piece
        let geometry: SpatialMesh
        let rotates: Bool
    }
    private let parts: [Plate]
    let bounds: CGRect
    let bytes: Int

    private static func convert(_ local:WorldMachine.V) -> XYZ {
        XYZ(Float(local.x),-Float(local.y)*SpatialAxes.stretch,Float(local.z))
    }

    private static func build(_ piece:WorldMachine.Piece, angle:Double = 0) -> SpatialMesh {
        let result=SpatialMesh()
        let c=cos(angle),s=sin(angle)
        for f in piece.facets {
            let paint=ink(WorldMachine.palette[f.tone],1,f.tone==18 ? 1.74:1)
            let rim=ink(WorldMachine.palette[f.rim],f.rim==16 ? 0.94 : 0.80)
            let points=f.vertices.map { vertex in
                convert(WorldMachine.V(c*vertex.x-s*vertex.y,s*vertex.x+c*vertex.y,vertex.z))
            }
            result.polygon(points,paint,edge:f.width>0 ? rim:nil,width:Float(f.width))
        }
        return result
    }

    init(_ machine:WorldMachine) {
        let rig=machine.makeRig()
        bounds=rig.envelope
        parts=rig.pieces.enumerated().map { index,piece in
            Plate(part:piece,geometry:Self.build(piece),rotates:index==rig.spindle)
        }
        bytes = parts.reduce(0) { total,item in
            total+item.geometry.solids.count*MemoryLayout<SpatialVertex>.stride
                + item.geometry.edges.count*MemoryLayout<SpatialEdge>.stride
        }
    }

    func emit(_ state:WorldMachine.Motion, at center:XYZ, opacity:Float = 1, to mesh:SpatialMesh) {
        for p in parts {
            let part=p.part
            let alpha=opacity*Float(part.opacity(state))
            if alpha<0.003 {continue}
            let shift=part.offset+part.stroke*state.stroke+part.release*state.release+part.power*state.power
            let shape = p.rotates && state.turn != 0 ? Self.build(part,angle:state.turn) : p.geometry
            let tint = part.lamp ? state.signal.map { ink($0, 1, 1.28) } ?? .zero : .zero
            mesh.merge(shape, at: center + Self.convert(shift), opacity: alpha, tint: tint)
        }
    }
}

final class SpatialMachines {
    private var cache = [WorldMachine:SpatialMachine]()
    private var order = [WorldMachine]()
    private var cost = 0
    private let budget = 12*1024*1024

    func model(_ key:WorldMachine) -> SpatialMachine {
        if let source=cache[key] { return source }
        let source=SpatialMachine(key)
        while cost+source.bytes > budget, let first=order.first {
            cost -= cache.removeValue(forKey:first)?.bytes ?? 0
            order.removeFirst()
        }
        if source.bytes<=budget {
            cache[key]=source
            order.append(key)
            cost += source.bytes
        }
        return source
    }
}

/// A pickup is a closed local solid. Recompute light on its outward planes
/// as it turns. Crates and hatches have zero yaw and touch the deck.
enum SpatialLoot {
    private struct Face {
        let vertices:[XYZ]
        let normal:XYZ
        let paint:LightInk
        let rim:LightInk
        let width:Float
    }
    private static let solids:[FieldLootFigure:[Face]] = {
        Dictionary(uniqueKeysWithValues: FieldLootFigure.allCases.map { kind in
            let faces=FieldLootMesh(kind).faces.compactMap { f -> Face? in
                let v=f.vertices.map(SpatialAxes.point)
                guard v.count>=3 else {return nil}
                let n=(v[1]-v[0]).cross3(v[2]-v[0]).unit
                return Face(vertices:v,normal:n,paint:ink(f.surface),rim:ink(f.rim),width:Float(f.width))
            }
            return (kind,faces)
        })
    }()

    static func angle(_ kind:FieldLootFigure,id:Int,time:Double,quiet:Bool) -> Float {
        let phase=Double(id & 255)*2.39996323
        let a=Float((time*(kind == .experience || kind == .scrap ? 1.84:1.36)+phase).truncatingRemainder(dividingBy:20*Double.pi))
        let swing=quiet ? 0.45:sin(a)
        switch kind {
        case .experience: return quiet ? 0.32:a
        case .scrap:return swing*0.92
        case .largeTrophy,.trophy:return 0.51+swing*0.35
        case .supply,.cache:return 0
        default:return swing*0.6
        }
    }

    static func emit(_ kind:FieldLootFigure, at center:XYZ, yaw:Float, to mesh:SpatialMesh) {
        guard let faces=solids[kind] else {return}
        let cs=cos(yaw),sn=sin(yaw)
        func turn(_ p:XYZ) -> XYZ { XYZ(p.x*cs-p.y*sn,p.x*sn+p.y*cs,p.z) }
        let lit=XYZ(-0.46,0,0)+SpatialAxes.up*0.72+SpatialAxes.eye*0.52
        let key=XYZ(-0.27,0,0)+SpatialAxes.up*0.41+SpatialAxes.eye*0.87
        for f in faces {
            let n=turn(f.normal)
            let facing=n.dot3(SpatialAxes.eye)
            guard facing>0.00001 else {continue}
            let intensity=max(0.54+0.62*max(0,n.dot3(lit)),0.52+0.57*facing)
            var specular=pow(max(0,n.dot3(key)),18)*0.26
            if kind == .scrap {
                let metal=XYZ(-0.46,0,0)-SpatialAxes.up*0.35+SpatialAxes.eye*0.81
                specular += pow(max(0,n.dot3(metal)),26)*0.21
            }
            let tint=f.paint.lit(intensity) + LightInk(specular,specular,specular,0)
            let start=center+turn(f.vertices[0])
            var a=start
            for i in 1..<f.vertices.count {
                let b=center+turn(f.vertices[i])
                if i>=2 { mesh.triangle(start,a,b,tint) }
                if f.width>0 { mesh.line(a,b,f.rim.lit(1.35),f.width,bias:0.11) }
                a=b
            }
            if f.width>0 {mesh.line(a,start,f.rim.lit(1.35),f.width,bias:0.11)}
        }
        if kind == .experience {
            mesh.beacon(center,radius:1.65,color:ink(0x43F9FF,0.77))
        }
    }
}
