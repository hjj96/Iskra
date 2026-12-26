import Foundation
import IskraCore

// Right handed world: +x east, +y away from the pilot, +z above the floor.
// Keep simulation units on the ground independent from the local model basis.
typealias XYZ = SIMD3<Float>
typealias LightInk = SIMD4<Float>

enum SpatialAxes {
    static let tilt: Float = 0.42
    static let s = sin(tilt)
    static let c = cos(tilt)
    static let ground: Float = 0.74
    static let stretch = ground / s
    static let eye = XYZ(0, -c, s)
    static let up = XYZ(0, s, c)

    @inline(__always) static func floor(_ p: Vector2, height: Float = 0) -> XYZ {
        XYZ(Float(p.x), Float(p.y) * stretch, height)
    }
    @inline(__always) static func at(_ anchor: CGPoint, lift: Float = 0) -> XYZ {
        XYZ(Float(anchor.x), (Float(anchor.y) - lift * c) / s, lift)
    }
    @inline(__always) static func screen(_ p: XYZ) -> CGPoint {
        CGPoint(x: CGFloat(p.x), y: CGFloat(p.y * s + p.z * c))
    }
    @inline(__always) static func depth(_ p: XYZ) -> Float { -p.y * c + p.z * s }
    @inline(__always) static func north(_ a: Float) -> XYZ { XYZ(cos(a), sin(a), 0) }
    @inline(__always) static func course(_ a: Float) -> XYZ { XYZ(cos(a), sin(a)*stretch, 0) }
    @inline(__always) static func point(_ p: SIMD3<Double>) -> XYZ { XYZ(Float(p.x), Float(p.y), Float(p.z)) }
}

@inline(__always) func ink(_ rgb: UInt32, _ opacity: Float = 1, _ power: Float = 1) -> LightInk {
    let light = power / 255
    return LightInk(Float((rgb >> 16) & 255)*light, Float((rgb >> 8) & 255)*light, Float(rgb & 255)*light, opacity)
}

extension SIMD4 where Scalar == Float {
    @inline(__always) func alpha(_ a: Float) -> Self { Self(x,y,z,w*a) }
    /// Source palettes include compositing opacity for painted steel. Physical
    /// armour occludes objects behind it. Only assembly and cloaking may fade it.
    @inline(__always) func armour(_ visibility: Float) -> Self { Self(x,y,z,visibility) }
    @inline(__always) func lit(_ a: Float) -> Self { Self(x*a,y*a,z*a,w) }
}
extension SIMD3 where Scalar == Float {
    @inline(__always) var magnitude: Float { sqrt(x*x+y*y+z*z) }
    @inline(__always) var unit: Self { self / Swift.max(0.00001,magnitude) }
    @inline(__always) func dot3(_ b: Self) -> Float { x*b.x+y*b.y+z*b.z }
    @inline(__always) func cross3(_ b: Self) -> Self {
        Self(y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x)
    }
    @inline(__always) func yaw(_ angle: Float) -> Self {
        let c = cos(angle), s = sin(angle)
        return Self(x*c-y*s,x*s+y*c,z)
    }
}

// Matches the float4 layout consumed by the device vertex function.
// Surface tag 1 identifies the gridded ground.
struct SpatialVertex {
    var p: SIMD4<Float>
    var color: LightInk
    init(_ point: XYZ, _ color: LightInk, surface: Float = 0) {
        p = .init(point, surface)
        self.color = color
    }
    var point: XYZ { XYZ(p.x,p.y,p.z) }
}
struct SpatialEdge {
    var start: SIMD4<Float>
    var end: SIMD4<Float>
    var color: LightInk
    var a: XYZ { XYZ(start.x,start.y,start.z) }
    var b: XYZ { XYZ(end.x,end.y,end.z) }
}
enum SurfacePass { case solid, glass, light }

final class SpatialMesh {
    var solids: [SpatialVertex] = []
    var glass: [SpatialVertex] = []
    var light: [SpatialVertex] = []
    var edges: [SpatialEdge] = []
    var count: Int { (solids.count + glass.count + light.count) / 3 }
    var isEmpty: Bool { solids.isEmpty && glass.isEmpty && light.isEmpty && edges.isEmpty }

    func reset() {
        solids.removeAll(keepingCapacity: true)
        glass.removeAll(keepingCapacity: true)
        light.removeAll(keepingCapacity: true)
        edges.removeAll(keepingCapacity: true)
    }

    /// The small bias protects a rim on its own plate. Another closer
    /// part still occludes the line through the shared scene depth buffer.
    @inline(__always) func line(_ a: XYZ, _ b: XYZ, _ color: LightInk, _ width: Float = 0.74, bias: Float = 0.23) {
        guard width > 0, color.w > 0.002 else { return }
        edges.append(.init(start: .init(a,width), end: .init(b,bias), color: color))
    }

    @inline(__always) func triangle(_ a: XYZ, _ b: XYZ, _ c: XYZ, _ color: LightInk,
                                    _ pass: SurfacePass = .solid, surface: Float = 0) {
        guard color.w > 0.002 else { return }
        let x = SpatialVertex(a,color,surface:surface)
        let y = SpatialVertex(b,color,surface:surface)
        let z = SpatialVertex(c,color,surface:surface)
        switch pass {
        case .solid where color.w >= 0.995:
            solids.append(x); solids.append(y); solids.append(z)
        case .solid, .glass:
            glass.append(x); glass.append(y); glass.append(z)
        case .light:
            light.append(x); light.append(y); light.append(z)
        }
    }

    func polygon(_ points: [XYZ], _ color: LightInk, edge: LightInk? = nil, width: Float = 0.65,
                 pass: SurfacePass = .solid) {
        guard points.count >= 3 else { return }
        for i in 2..<points.count { triangle(points[0],points[i-1],points[i],color,pass) }
        if let edge {
            var a=points[points.count-1]
            for b in points { line(a,b,edge,width); a=b }
        }
    }

    @inline(__always) func quad(_ a: XYZ, _ b: XYZ, _ c: XYZ, _ d: XYZ, _ color: LightInk,
                                _ pass: SurfacePass = .solid) {
        triangle(a,b,c,color,pass); triangle(a,c,d,color,pass)
    }

    /// Even a very thin tracer has a cross-section normal to its flight.
    func tube(_ a: XYZ, _ b: XYZ, _ radius: Float, _ color: LightInk,
              end: Float? = nil, sides: Int = 5, edge: LightInk? = nil,
              pass: SurfacePass = .solid, caps: Bool = true, spin: Float = 0) {
        guard color.w > 0.002, radius > 0 || (end ?? 0) > 0, sides >= 3 else { return }
        let d = b-a
        guard d.dot3(d)>0.00001 else { return }
        let w = d.unit
        let u = w.cross3(abs(w.z)>0.9 ? XYZ(0,1,0) : XYZ(0,0,1)).unit
        let v = w.cross3(u)
        let r = end ?? radius
        let step = (2 * Float.pi) / Float(sides)
        var x = cos(spin), y = sin(spin)
        let c = cos(step), s = sin(step)
        var n = u*x+v*y
        var p = a+n*radius, q = b+n*r
        for _ in 0..<sides {
            (x,y) = (x*c-y*s,x*s+y*c)
            let next=u*x+v*y
            let p1=a+next*radius, q1=b+next*r
            let tint = color.lit(pass == .light ? 0.59 : 0.76 + 0.22 * n.dot3(XYZ(-0.49,-0.47,0.73)))
            if radius>0 { triangle(p,p1,q1,tint,pass) }
            if r>0 { triangle(p,q1,q,tint,pass) }
            if caps {
                if radius>0 { triangle(a,p1,p,color.lit(0.82),pass) }
                if r>0 { triangle(b,q,q1,color,pass) }
            }
            if let edge {
                if radius>0 { line(p,p1,edge) }
                if r>0 { line(q,q1,edge) }
                if max(radius,r)>1 { line(p,q,edge.alpha(0.55),0.45) }
            }
            p=p1; q=q1; n=next
        }
    }
    func gem(_ center: XYZ, _ size: XYZ, _ color: LightInk, angle: Float = 0,
             edge: LightInk? = nil, pass: SurfacePass = .solid) {
        let i=SpatialAxes.north(angle)*size.x, j=XYZ(-sin(angle),cos(angle),0)*size.y
        let k=XYZ(0,0,size.z)
        let axis = [i,j,-i,-j]
        var a = center-j
        for (index,step) in axis.enumerated() {
            let b=center+step
            let col = color.lit(index==0 ? 1.16 : (index==3 ? 0.86 : 0.7))
            triangle(a,b,center+k,col,pass)
            triangle(b,a,center-k,col.lit(0.63),pass)
            if let edge {
                line(a,b,edge,0.5); line(b,center+k,edge,0.55); line(b,center-k,edge,0.5)
            }
            a=b
        }
    }

    func box(_ center: XYZ, _ half: XYZ, _ color: LightInk, angle: Float = 0, edge: LightInk? = nil,
             width: Float = 0.66, pass: SurfacePass = .solid) {
        let u=SpatialAxes.north(angle)*half.x, v=XYZ(-sin(angle),cos(angle),0)*half.y, h=XYZ(0,0,half.z)
        let low = center-v, high = center+v
        let corners: [XYZ] = [low-u,low+u,high+u,high-u]
        var p=corners[3]
        for (i,q) in corners.enumerated() {
            quad(p-h,q-h,q+h,p+h,color.lit(i.isMultiple(of:2) ? 0.68:0.87),pass)
            if let edge {
                line(p-h,p+h,edge,width);line(p-h,q-h,edge,width);line(p+h,q+h,edge,width)
            }
            p=q
        }
        quad(low-u+h,low+u+h,high+u+h,high-u+h,color,pass)
        quad(low-u-h,high-u-h,high+u-h,low+u-h,color.lit(0.49),pass)
    }

    func disc(_ center: XYZ, _ x: Float, _ y: Float, _ color: LightInk, sides: Int = 18, pass: SurfacePass = .glass) {
        guard sides>=3 else {return}
        var a=center+XYZ(x,0,0)
        for i in 1...sides {
            let t=2*Float.pi*Float(i)/Float(sides)
            let b=center+XYZ(cos(t)*x,sin(t)*y,0)
            triangle(center,a,b,color,pass)
            a=b
        }
    }

    func ring(_ center: XYZ, _ radius: Float, _ color: LightInk, width: Float = 1,
              squash: Float = 1, start: Float = 0, span: Float = .pi*2, sides: Int = 36,
              normal: XYZ = XYZ(0,0,1)) {
        guard radius > 0, width > 0, sides > 0, color.w > 0.002 else { return }
        let axis = normal.unit
        let u = abs(axis.z)>0.999 ? XYZ(1,0,0) : XYZ(-axis.y,axis.x,0).unit
        let v = axis.cross3(u)*squash
        func p(_ t: Float) -> XYZ { center + (u*cos(t)+v*sin(t))*radius }
        var a=p(start)
        for i in 1...sides {
            let b=p(start+span*Float(i)/Float(sides))
            line(a,b,color,width,bias:0.085)
            a=b
        }
    }

    func merge(_ mesh: SpatialMesh, at origin: XYZ, scale: Float = 1, angle: Float = 0,
               opacity: Float = 1, tint: LightInk = .zero) {
        guard mesh !== self, opacity > 0.001, scale > 0 else { return }
        let cs = cos(angle)*scale, sn = sin(angle)*scale
        let ta = min(1,max(0,tint.w))
        let shift = LightInk(tint.x*ta,tint.y*ta,tint.z*ta,0)
        let weight = LightInk(1-ta,1-ta,1-ta,opacity)
        @inline(__always) func transformed(_ p: SIMD4<Float>) -> SIMD4<Float> {
            SIMD4(origin.x+p.x*cs-p.y*sn,origin.y+p.x*sn+p.y*cs,origin.z+p.z*scale,p.w)
        }
        @inline(__always) func put(_ source: [SpatialVertex], _ target: inout [SpatialVertex]) {
            for var v in source {
                v.p=transformed(v.p)
                v.color=v.color*weight+shift
                target.append(v)
            }
        }
        if opacity >= 0.995 { put(mesh.solids,&solids) } else { put(mesh.solids,&glass) }
        put(mesh.glass,&glass)
        put(mesh.light,&light)
        for var e in mesh.edges {
            e.start=transformed(e.start); e.end=transformed(e.end)
            e.start.w *= scale
            e.end.w *= scale
            e.color = e.color*weight+shift
            edges.append(e)
        }
    }

    var bounds: CGRect {
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var hi = -lo
        func sample(_ p: XYZ) {
            let x = p.x, y = p.y * SpatialAxes.s + p.z * SpatialAxes.c
            lo.x = min(lo.x,x); lo.y = min(lo.y,y)
            hi.x = max(hi.x,x); hi.y = max(hi.y,y)
        }
        for list in [solids, glass, light] { for vertex in list { sample(vertex.point) } }
        for edge in edges { sample(edge.a); sample(edge.b) }
        guard lo.x <= hi.x else { return .null }
        return CGRect(x:CGFloat(lo.x),y:CGFloat(lo.y),width:CGFloat(hi.x-lo.x),height:CGFloat(hi.y-lo.y))
    }

    /// Called between the arena and the pilot. As the lens closes in, an
    /// adjacent machine or enemy must not write depth over a loose module.
    /// Keep the actual deck registered to the camera throughout the shot.
    func dimSurroundings(_ amount: Float, focus: Float) {
        let strength = max(0.055, 1 - amount * 1.04)
        let shade = LightInk(strength, strength * 1.03, strength * 1.1, 1)
        let t = min(1, max(0, (focus - 0.06) / 0.86))
        let visibility = 1 - t * t * (3 - 2 * t)
        let deckCount = solids.prefix(while: { $0.p.w == 1 }).count
        if visibility < 0.002 {
            solids.removeLast(solids.count - deckCount)
            glass.removeAll(keepingCapacity: true)
            light.removeAll(keepingCapacity: true)
            edges.removeAll(keepingCapacity: true)
        } else if visibility < 1 {
            glass.append(contentsOf: solids.dropFirst(deckCount))
            solids.removeLast(solids.count - deckCount)
        }
        let fade = shade.alpha(visibility)
        for i in solids.indices { solids[i].color *= shade }
        for i in glass.indices { glass[i].color *= fade }
        for i in light.indices { light[i].color *= fade }
        for i in edges.indices { edges[i].color *= fade }
    }

    func shadow(_ p: XYZ, radius: Float, opacity: Float = 0.6) {
        let a = XYZ(p.x,p.y,0.008)
        let penumbra = max(0.5, 1 - p.z*0.006)
        disc(a,radius*1.28,radius*1.48,ink(0x02060C,0.34*opacity*penumbra),sides:12)
        disc(a,radius,radius*1.05,ink(0x02050B,0.79*opacity*penumbra),sides:12)
    }

    func beacon(_ p: XYZ, radius: Float, color: LightInk, intensity: Float = 1) {
        gem(p, XYZ(repeating:radius), color.lit(1.65*intensity),pass:.light)
        gem(p, XYZ(repeating:radius*0.42), ink(0xECFFFF,color.w,1.3*intensity),pass:.light)
    }

    func burst(_ p: XYZ, radius: Float, phase: Float, color: LightInk,
               count: Int = 7, seed: Float = 0, upward: Float = 0.4) {
        guard phase >= 0, phase < 1, radius>0, count>0 else { return }
        let t = 1-(1-phase)*(1-phase)
        let w = min(1.7,max(0.38, radius*0.041))*(1-phase)
        for i in 0..<count {
            let a = Float(i)*2.399963+seed
            let ray = SpatialAxes.north(a) * (1+0.29*sin(5.1*a))
            let dir = ray + XYZ(0,0,upward + 0.6*sin(a*7.44))
            var tail = p + dir*(radius*(t * 0.89))
            var end = p + dir*(radius*(t+0.18))
            let drop = phase*phase*radius*0.45
            end.z = max(0.27,end.z-drop)
            tail.z = max(0.27,tail.z-drop)
            tube(tail,end,w,color.alpha(1-phase).lit(1.32),end:0.11,sides:3,pass:.light,caps:false)
        }
    }

    func integrity(at p: XYZ, fraction: Float, width: Float, tint: LightInk) {
        let f = min(1,max(0,fraction))
        box(p,XYZ(width/2+0.75,0.85,1.66),ink(0x04111D),edge:ink(0x4C6276,0.5),width:0.38)
        if f>0.001 {
            let center = p + XYZ(width*(f-1)*0.5,-1.15,0)
            box(center,XYZ(width*f*0.5,0.31,0.97),tint)
        }
    }
}

/// A stage submits a few contiguous primitive batches per frame. The same
/// pipeline draws the battlefield, hangar, equipment previews and recordings.
struct SpatialUniforms {
    var lens: SIMD4<Float>
    var screen: SIMD4<Float>
    var grid: SIMD4<Float>
    var levels: SIMD4<Float>
    var lamp: SIMD4<Float>

    static var matchesDeviceLayout: Bool {
        MemoryLayout<SpatialVertex>.stride == 32 && MemoryLayout<SpatialEdge>.stride == 48 &&
        MemoryLayout<SpatialUniforms>.stride == 80
    }

    init(_ frame: SpatialFrame, width: Int, height: Int) {
        lens=SIMD4(Float(frame.focus.x),Float(frame.focus.y),
                   2/max(0.01,Float(frame.span.width)),2/max(0.01,Float(frame.span.height)))
        screen=SIMD4(Float(width),Float(height),SpatialAxes.s,SpatialAxes.c)
        grid=frame.grid
        // At inspection distance an eight-unit drive is as tall as an
        // entire pilot. Keep the ratio of outer and inner line weights,
        // and scale down the depth offset along with the physical stroke.
        let shortSide = Float(min(frame.span.width, frame.span.height))
        grid.w = frame.transparent ? min(1, max(0.001, shortSide / 42)) : 1
        lamp=frame.floorLight
        levels=SIMD4(frame.glow,frame.exposure,SpatialAxes.ground,frame.transparent ? 1:0)
    }
}

final class SpatialFrame {
    private(set) var revision: UInt64 = 0
    let mesh = SpatialMesh()
    var focus = CGPoint.zero
    var span = CGSize(width:390,height:844)
    var background: LightInk = ink(0x050D19)
    var grid: LightInk = ink(0x193452)
    var glow: Float = 0.52
    var exposure: Float = 1
    var transparent = false
    private(set) var hasFloor = false
    // xy are world coordinates. z is the reach of the reactor spill and
    // the sign of w distinguishes a hot engine from the normal blue light.
    private(set) var floorLight = SIMD4<Float>(0, 0, 1, 0)

    func illuminate(_ source: XYZ, radius: Float, power: Float, hot: Bool) {
        floorLight = SIMD4(source.x, source.y, max(1, radius), (hot ? -1 : 1) * max(0, power))
    }

    func begin(focus: CGPoint, span: CGSize, transparent: Bool = false) {
        revision &+= 1
        self.focus=focus
        self.span=span
        self.transparent=transparent
        hasFloor = false
        floorLight = SIMD4(0, 0, 1, 0)
        mesh.reset()
    }
    func groundPlane() {
        hasFloor = true
        let rx=Float(span.width)*0.55
        let ry=Float(span.height)*0.55/SpatialAxes.s
        let o=SpatialAxes.at(focus)
        let a=o+XYZ(-rx,-ry,-1), b=o+XYZ(rx,-ry,-1)
        let c=o+XYZ(rx,ry,-1), d=o+XYZ(-rx,ry,-1)
        mesh.triangle(a,b,c,background,surface:1)
        mesh.triangle(a,c,d,background,surface:1)
    }
}

/// The original mesh uses a translated orthogonal basis for each rigid link.
struct ArticulatedLinkBasis {
    typealias Point = SIMD3<Double>
    let origin: Point
    var x = Point(1, 0, 0)
    var y = Point(0, 1, 0)
    var z = Point(0, 0, 1)

    func move(_ point: Point) -> Point { origin + x * point.x + y * point.y + z * point.z }

    static func strut(from start: Point, to end: Point) -> ArticulatedLinkBasis {
        let delta = end - start
        let flat = hypot(delta.x, delta.y)
        let length = hypot(flat, delta.z)
        if flat <= 0.000001 * length {
            let sign = delta.z < 0 ? -1.0 : 1.0
            return ArticulatedLinkBasis(origin: start, y: Point(0, sign, 0), z: delta)
        }
        let ax = -delta.y / flat, ay = delta.x / flat
        let cosine = delta.z / length, sine = flat / length, bend = 1 - cosine
        return ArticulatedLinkBasis(origin: start, x: Point(cosine + ax * ax * bend, ax * ay * bend, -ay * sine),
                     y: Point(ax * ay * bend, cosine + ay * ay * bend, ax * sine), z: delta)
    }
}
