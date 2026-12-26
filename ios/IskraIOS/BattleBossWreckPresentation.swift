import Foundation
import IskraCore

/// Keep only references to the last posed hulls. Split them in object
/// coordinates on a lethal hit, before the next pose can reuse the storage.
@MainActor
final class SpatialWrecks {
    static let endingHold = ReactorBreak.hold
    private struct Hull {
        let shape: SpatialMesh
        let origin: XYZ
        let scale: Float
    }
    private struct Chunk {
        let mesh: SpatialMesh
        let center: XYZ
        let velocity: XYZ
        let spin: Float
    }
    private struct Break {
        let chunks: [Chunk]
        let origin: XYZ
        let start: Double
        let lifetime: Double
        let fuel: ReactorBreak
        let link: Bool
    }
    private var hulls: [Int: Hull] = [:]
    private var active: [Break] = []
    private var extraTime = 0.0
    var isActive: Bool { !active.isEmpty }

    func retain(_ id:Int, shape:SpatialMesh, origin:XYZ, scale:Float = 1) {
        hulls[id]=Hull(shape:shape,origin:origin,scale:scale)
    }
    func endCapture() { hulls.removeAll(keepingCapacity:true) }
    func clear() {
        endCapture()
        active.removeAll(keepingCapacity:true)
        extraTime=0
    }
    func advanceHeldClock(by dt:Double) { if isActive { extraTime += max(0,dt) } }

    func begin(id:Int, at origin:XYZ, time:Double, reactor:ReactorBreak, duration:Double?, link:Bool) {
        let r = Float(reactor.radius)
        let n = link ? 2 : 12
        var fragments = [Chunk]()
        if let source=hulls[id] {
            let chunks = (0..<n).map { _ in SpatialMesh() }
            let local = source.shape
            func bin(_ p:XYZ) -> Int {
                let yaw = atan2(p.y,p.x) + Float.pi
                let layer = !link && p.z * source.scale > r ? n/2 : 0
                let step = link ? n : n/2
                return min(step-1,max(0,Int(yaw * Float(step)/(2 * Float.pi)))) + layer
            }
            for i in stride(from:0,to:local.solids.count,by:3) {
                let a=local.solids[i], b=local.solids[i+1], c=local.solids[i+2]
                let piece=chunks[bin((a.point+b.point+c.point)/3)]
                piece.solids.append(a)
                piece.solids.append(b)
                piece.solids.append(c)
            }
            for edge in local.edges { chunks[bin((edge.a+edge.b)*0.5)].edges.append(edge) }
            for (j,chunk) in chunks.enumerated() where !chunk.solids.isEmpty {
                let p = chunk.solids.reduce(XYZ.zero) { $0 + $1.point } / Float(chunk.solids.count)
                let mesh=SpatialMesh()
                mesh.merge(chunk,at: -p * source.scale,scale:source.scale)
                let a = Float(j) + Float(id % 101)*0.31
                let ray = (XYZ(p.x,p.y,0).unit + SpatialAxes.north(a)*0.29).unit
                let speed = r * (link ? 1.15 : 2.8+1.12*sin(a*7.7))
                let velocity = ray*speed + XYZ(0,0,r*(2.25+1.12*sin(a*4.1)))
                fragments.append(Chunk(mesh:mesh,center:source.origin+p*source.scale,velocity:velocity,spin:sin(a*15.3)*8))
            }
        }
        active.append(Break(chunks:fragments,origin:origin,start:time+extraTime,
                            lifetime:duration ?? ReactorBreak.lifetime+reactor.delay,fuel:reactor,link:link))
    }

    func render(to mesh:SpatialMesh, time:Double, viewport:CGRect) {
        guard isActive else {return}
        let now=time+extraTime
        active.removeAll { now-$0.start >= $0.lifetime }
        for item in active {
            let age=max(0,now-item.start)
            let seconds=Float(max(0,age-item.fuel.delay-0.058))
            let t=Float(age/item.lifetime)
            let alpha=max(0,min(1, (1-t)*3.2))
            let r=Float(item.fuel.radius)*(item.link ? 0.36:1)
            let center=item.origin+XYZ(0,0,r*0.98)
            let color:LightInk
            switch item.fuel.fuel {
            case .combustion:color=ink(0xFF833E)
            case .frost:color=ink(0x62EEFF)
            case .induction:color=ink(0xCB88FF)
            }
            let response = item.fuel.sample(at:age)
            for fragment in item.chunks {
                let drag=1-exp(-seconds*1.52)
                var p=fragment.center+fragment.velocity*(drag/1.52)
                let z=fragment.center.z+fragment.velocity.z*seconds-178*seconds*seconds
                p.z=max(2,z)
                if z<0 {p.z += max(0,10-abs(z+27)*0.35)}
                if !viewport.insetBy(dx:-CGFloat(r)*2,dy:-CGFloat(r)*2).contains(SpatialAxes.screen(p)) {continue}
                let scale=1-0.7*pow(t,3)
                let flash=Float(response.charge)
                mesh.merge(fragment.mesh,at:p,scale:scale,angle:fragment.spin*drag,
                           opacity:alpha,tint:color.alpha(flash*0.62))
            }
            let glow=Float(response.charge)+max(0,1-Float(response.burn))*min(1,seconds*12)
            if glow>0 {
                mesh.beacon(center,radius:r*0.62*glow,color:color.alpha(0.61))
                mesh.ring(item.origin+XYZ(0,0,0.42), r*(0.62+Float(response.shock)*2.1),
                          color.alpha(glow),width:2.6,squash:SpatialAxes.stretch)
            }
            if seconds>0 {
                mesh.burst(center,radius:r*2.7,phase:min(1,seconds*1.48),color:color,
                           count:item.link ? 4:19,seed:r)
                if !item.link {
                    let rotation=Float(response.ejection)*0.73
                    for i in 0..<7 {
                        let d=SpatialAxes.north(6.283*Float(i)/7+rotation)
                        let q=center+d*r*Float(response.burn)
                        let top=q+XYZ(0,0,r*(0.94+0.6*cos(Float(i)))*seconds)
                        let size=r*max(0,0.56-seconds*0.81)
                        if size>0.1 { mesh.gem(top,XYZ(size,size,size*1.32),color.alpha(0.67),angle:rotation,pass:.light) }
                    }
                }
            }
        }
        if !isActive { extraTime=0 }
    }
}
