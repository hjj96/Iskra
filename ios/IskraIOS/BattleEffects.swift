import Foundation
import IskraCore

@inline(__always) func lightCode(_ code: String, _ fallback: UInt32 = 0x7FEFFF) -> UInt32 {
    let source = code.first == "#" ? code.dropFirst() : code[...]
    return UInt32(source,radix:16) ?? fallback
}

/// All transient light has a position and depth. Opaque cores, translucent
/// moving facets and additive emission are batched separately. No textured
/// quads, camera-facing billboards or per-particle scene nodes.
struct CombatLight {
    let mesh: SpatialMesh
    let time: Double
    let quiet: Bool
    let crowded: Bool
    let viewport: CGRect

    var deck: Deck { Deck(mesh:mesh) }
    var now: Float { quiet ? 0:Float(time.truncatingRemainder(dividingBy:1200)) }
    func sees(_ p:XYZ, margin:Float=31) -> Bool {
        let v=CGFloat(margin)
        return viewport.insetBy(dx:-v,dy:-v).contains(SpatialAxes.screen(p))
    }

    /// A luminous dart with a white-hot, depth-writing point and a hollow,
    /// tapered tail. Only the bright core occludes another projectile.
    func tracer(_ point: XYZ, direction: XYZ, reach: Float, radius: Float,
                color: LightInk, hot: LightInk, nose: Float=1.6) {
        let d=direction.unit
        let r=max(0.7,radius)
        let tip=point+d*(r*nose)
        let foot=point-d*r
        let back=foot-d*max(0.36,reach)
        mesh.tube(foot,tip,r*0.68,hot.lit(1.38),end:r*0.16,sides:5)
        mesh.tube(back,point,0.07,color.alpha(0.79).lit(1.26),end:r,sides:4,pass:.light,caps:false)
        mesh.tube(foot,tip,r*1.14,color.alpha(0.38).lit(1.4),end:r*0.56,sides:5,pass:.light,caps:false)
    }

    func impulse(_ a: XYZ,_ b: XYZ, radius: Float, color: LightInk, opacity k: Float) {
        guard k>0.005 else {return}
        let core=max(0.47,radius*0.39)
        mesh.tube(a,b,core,ink(0xEBFDFF,k,1.52),end:core*0.76,sides:5,pass:.light,caps:false)
        mesh.tube(a,b,radius,color.alpha(0.55*k),end:radius*0.74,sides:6,pass:.light,caps:false)
        if !crowded {
            mesh.tube(a,b,radius*1.74,color.alpha(0.136*k),end:radius*1.58,sides:6,pass:.light,caps:false)
        }
    }

    /// The two transverse axes are tied to the bolt, not to the camera.
    /// The ends always stay on the physical emitters as the branches move.
    func lightning(_ a:XYZ,_ b:XYZ, color:LightInk, strength:Float, seed:Int,
                   thickness:Float=1, fork:Bool=true) {
        let v=b-a
        let length=v.magnitude
        guard length>0.04, strength>0.006 else {return}
        let dir=v.unit
        let u=dir.cross3(abs(dir.z)>0.88 ? XYZ(0,1,0):XYZ(0,0,1)).unit
        let w=dir.cross3(u)
        let count=min(crowded ? 8:16,max(3,Int(length/12)))
        let phase=Float(seed%281)*1.62+now*41
        let amplitude=min(quiet ? 2:10,length*0.085)
        var at=a
        for i in 1...count {
            let t=Float(i)/Float(count)
            let sign:Float=i.isMultiple(of:2) ? 1:-1
            let wave=phase+Float(i)*2.1
            let span=sin(t * .pi)*amplitude
            let skew=u*((0.46*sign+0.58*sin(wave))*span)+w*(cos(wave*0.72)*span*0.73)
            var p=i==count ? b : a+v*t+skew
            p.z=max(0.24,p.z)
            let r=thickness*(0.83+0.36*abs(cos(wave*0.3)))
            mesh.tube(at,p,r*0.53,ink(0xD6FCFF,strength,1.06),sides:4,pass:.light,caps:false)
            mesh.tube(at,p,r*1.78,color.alpha(0.29*strength).lit(1.03),sides:4,pass:.light,caps:false)
            if fork && !crowded && !quiet && i%5==2 && i<count-1 {
                let q=p+dir*(amplitude*0.98)+u*(sign*amplitude)+w*(span*0.56)
                let end=q+dir*(amplitude*1.31)-u*(sign*amplitude*0.37)
                mesh.tube(p,q,r*0.61,color.alpha(strength).lit(1.4),end:r*0.38,sides:3,pass:.light)
                mesh.tube(q,end,r*0.38,color.alpha(strength).lit(1.4),end:0.03,sides:3,pass:.light)
            }
            at=p
        }
        mesh.beacon(b,radius:max(1.1,2.1*thickness),color:color.alpha(strength))
    }

    /// Pulse travels down the tube. Curling pentagonal lobes expose a
    /// concentrated hot centre and separate into embers past the nozzle.
    func flame(_ a:XYZ,_ b:XYZ, throat: Float=2.2, reach:Float, opacity:Float=1, seed:Int=0,
               boss:Bool=false, pressed:Bool=false) {
        let v=b-a
        let l=v.magnitude
        guard l>1.5 && opacity>0.01 else {return}
        let side=XYZ(-v.y,v.x,0).unit
        let up=v.unit.cross3(side)
        let heat=Float(seed%37)*1.1 + now*(pressed ? 9.2:7.8)
        let z=max(0.1,min(1,l/38))
        let r=max(throat*1.15,min(l*0.32,reach))
        let n=crowded ? 6:(boss ? 12:9)
        let shell=ink(0xFF4809,opacity*(boss ? 0.19:0.23))
        let hot=ink(0xFF9A2C,0.43*opacity,1.12)
        let t=pressed ? Float(0.82):0.49
        mesh.tube(a,a+v*t,throat*0.85,ink(0xFFEDA4,0.65*opacity,1.24),
                  end:0.18,sides:5,pass:.light,spin:heat)
        mesh.tube(a,a+v*0.87,throat*1.16,hot.alpha(0.91),
                  end:r*0.26,sides:6,pass:.light,caps:false,spin:heat*0.6)
        for i in 0..<n {
            let index=Float(i)
            let f=(index/Float(n)+heat*0.31).truncatingRemainder(dividingBy:1)
            let phase=f<0 ? 1+f:f
            let curl=heat + index*2.39
            let growth=phase*(2-phase)
            let width=(throat+growth*(r-throat))*z
            let swirl=side*sin(curl)+up*(0.71*cos(curl))
            let scatter=pressed ? Float(0.28):0.56
            var p=a+v*phase+swirl*(width*scatter)
            p.z=max(0.77,p.z+phase*phase*r*0.31)
            let tail=p-v*min(phase,0.105+0.077*growth)
            let tip=p+v*min(1.045-phase,0.18) + up*(phase*width*0.48)
            let k=min(1,(1-phase)*4)
            let hull=width*(0.27+0.21*abs(sin(index*4.85)))
            mesh.tube(tail,p,0.16,shell.alpha(k),end:hull,sides:5,pass:.light,caps:false,spin:curl)
            mesh.tube(p,tip,hull,shell.alpha(0.93*k),end:0.11,sides:5,pass:.light,caps:false,spin:curl)
            if !crowded && phase<0.82 {
                // Nested tongues follow the jet, including when a twin fires
                // towards the camera. The open tips keep the target visible.
                mesh.tube(p-(p-tail)*0.63,p+(tip-p)*0.79,hull*0.63,hot.alpha(k*0.94),
                          end:0.05,sides:4,pass:.light,caps:false,spin:curl+0.44)
            }
        }
        if !quiet && !crowded {
            for j in 0..<(boss ? 14:7) {
                let f=(heat*0.21+Float(j)*0.382).truncatingRemainder(dividingBy:1)
                let wave=Float(j)*3.81
                let t=0.28+0.72*abs(f)
                let dir=side*(r*sin(wave)*0.94)+up*(r*(cos(wave)*0.65+0.36))
                let p=a+(v+dir)*t
                mesh.tube(p,p+v*0.048,0.74,ink(0xFFBD48,opacity*(1-t)*1.7,1.62),end:0.08,sides:3,pass:.light)
            }
        }
        mesh.beacon(a,radius:throat*1.16,color:ink(0xFFB05D,opacity))
    }

    func frost(_ a:XYZ,_ b:XYZ, radius:Float, opacity:Float, seed:Int, boss:Bool=false) {
        let v=b-a, tint=ink(0x47CBFF,opacity)
        guard v.magnitude>0.01 && opacity>0 else {return}
        let r=min(boss ? 13:6.8,max(1.4,radius))
        impulse(a,b,radius:r*0.78,color:tint,opacity:opacity)
        let ortho=XYZ(-v.y,v.x,0).unit
        let up=v.unit.cross3(ortho)
        let n=crowded ? 5:(boss ? 16:9)
        let k=now*2.12+Float(seed%23)
        for i in 0..<n {
            let t=abs(k+Float(i)/Float(n)).truncatingRemainder(dividingBy:1)
            let turn=Float(i)*2.39+now*3.1
            let normal=ortho*cos(turn)+up*sin(turn)
            let center=a+v*t+normal*(r*(0.64+t*0.63))
            let size=min(2.42,r*0.44)*sin(t * .pi)
            mesh.gem(center,XYZ(size,size*0.79,size*1.84),tint.lit(1.5),angle:turn,pass:.light)
        }
        mesh.beacon(b,radius:r*0.69,color:tint)
    }

    func explosion(_ p:XYZ, radius:Float, age u:Float, hue:LightInk, seed:Int,
                   intensity:Float=1, fireworks:Bool=false) {
        guard u>=0,u<1,sees(p,margin:radius+25) else {return}
        let t=min(1,u), k=(1-t)*intensity
        let r=max(2.31,min(98,radius))
        let a=Float(seed%259)*2.39
        let expansion=1-(1-t)*(1-t)*(1-t)
        let peak=min(1,(1-t)*1.68)
        let flare=(0.19+0.67*expansion)*r*peak
        let core=p+XYZ(0,0,0.16*r*expansion)
        if t<0.72 {
            mesh.gem(core,XYZ(flare,flare,flare*1.18)*0.69,hue.alpha(0.74*k),angle:a,pass:.light)
            let spark=flare*max(0,1-t*1.56)
            mesh.gem(core,XYZ(repeating:spark*0.56),ink(0xFFF9E5,min(1,k*1.6),1.63),angle:a+0.63,pass:.light)
        }
        let base=XYZ(p.x,p.y,0.23)
        deck.arc(base,r*expansion,color:hue.alpha(0.76*k).lit(1.19),thickness:0.68+0.98*k)
        if r>=18 {
            mesh.disc(base,flare,flare*SpatialAxes.stretch,hue.alpha(0.16*k),sides:16,pass:.light)
        }
        guard !quiet else {return}
        let n=crowded ? 4:(fireworks ? 14:(r>26 ? 10:6))
        mesh.burst(p,radius:r*0.85,phase:t,color:hue.alpha(intensity),count:n,seed:a,upward:0.42)
        if !crowded && r>12 {
            for i in 0..<(fireworks ? 7:4) {
                let angle=Float(i)*2.39996+a
                let lift=0.42+0.48*cos(angle*1.7)
                let d=SpatialAxes.north(angle)*0.74 + XYZ(0,0,lift)
                var q=p+d*(r*expansion*0.86)
                q.z=max(0.83,q.z-t*t*r*0.43)
                let w=max(0.18,flare*(fireworks ? 0.135:0.213))
                mesh.gem(q,XYZ(w,w*0.92,w*1.27),hue.alpha(0.63*k),angle:angle+t*2,pass:.light)
                if fireworks && t>0.31 && t<0.91 {
                    let child=(t-0.31)/0.6
                    mesh.burst(q,radius:r*0.38,phase:child,color:ink(i%2==0 ? 0xFFE992:0xFF984A,k),
                               count:4,seed:angle,upward:0.23)
                }
            }
        }
    }
}
