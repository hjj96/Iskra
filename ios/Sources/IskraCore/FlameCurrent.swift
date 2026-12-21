import Foundation

/// A pressurised jet has one moving nozzle, even if its damage arrives in
/// several ticks. History lives on the physical outlet, never on a tick.
/// Coordinates are projected once so a vertical stream is foreshortened.
public struct FlameCurrent: Sendable {
    public struct Facet: Sendable {
        public let a, b, c: CGPoint
    }
    public struct Frame: Sendable {
        public let root, throat, heart, lip: CGPoint
        public let rind, body, light: [CGPoint]
        public let tongues, cinders: [Facet]
        public let energy: CGFloat
        public let width: CGFloat
    }
    private struct Birth: Sendable {
        let time: Double
        let point: CGPoint
        let span: CGPoint
    }
    private var births = [Birth]()
    private var began = -Double.infinity
    public init() {}

    public mutating func clear() {
        births.removeAll(keepingCapacity:true)
        began = -.infinity
    }

    /// Measured along the floor, independently of camera tilt and barrel height.
    public static func flightTime(over range: Double) -> Double {
        min(0.215, max(0.095, 0.079 + range*0.00052))
    }

    /// The caster advertises an open interval and the actual muzzle of
    /// that frame. Once it closes, even the last maps of light advect.
    public mutating func sample(from muzzle: CGPoint, vector: CGPoint, radius: CGFloat, floor: CGFloat,
                                time: Double, ignition: Double, shutoff: Double, seed: Int, quiet: Bool,
                                fixedRange: Double? = nil) -> Frame? {
        guard time.isFinite, ignition.isFinite, shutoff.isFinite, ignition < shutoff, time >= ignition,
              muzzle.x.isFinite, muzzle.y.isFinite, vector.x.isFinite, vector.y.isFinite,
              radius > 0, radius.isFinite, floor > 0, floor.isFinite else { return nil }
        let g = min(1,max(0.12,floor))
        let length = hypot(vector.x,vector.y/g)
        guard length > 2, length < 2000 else { return nil }
        let transit = Self.flightTime(over:fixedRange ?? Double(length))
        if time >= shutoff + transit { clear(); return nil }

        var aimed = vector
        if let prior = births.last, time <= shutoff {
            let dt = time - prior.time
            let separation = hypot(muzzle.x-prior.point.x,(muzzle.y-prior.point.y)/g)
            let dot = (vector.x*prior.span.x + vector.y*prior.span.y/(g*g))/(length*length)
            // Teleports and abrupt switches shed the previous cloud locally.
            // A new nozzle must not stretch a strip between unrelated poses.
            if dt < 0 || dt > 0.115 || ignition > prior.time + 0.045 ||
                separation > max(28,length*0.29) || dot < -0.10 {
                clear()
                began = max(ignition,time-min(0.024,max(0,dt)))
            } else if dt < 0.00001 {
                aimed = prior.span
                births.removeLast()
            } else {
                // A simulation tick can acquire another target. Track the
                // short turn without ever shrinking the stream to a point.
                let old = atan2(prior.span.y/g,prior.span.x)
                let delta = atan2(vector.y/g,vector.x)-old
                let turn = atan2(sin(delta),cos(delta))
                let heading = old + turn*CGFloat(1-exp(-dt/0.038))
                aimed = CGPoint(x:length*cos(heading),y:g*length*sin(heading))
            }
        }
        // A locked ground lane is already burning if it enters the viewport
        // mid-attack. Only moving nozzles have to re-establish their trail.
        if !began.isFinite || fixedRange != nil { began = ignition }
        if time <= shutoff || births.isEmpty {
            births.append(Birth(time:min(time,shutoff),point:muzzle,span:aimed))
        }
        if births.count > 2 {
            let earliest = time-transit-0.037
            var past = 0
            while past+2 < births.count && births[past+1].time < earliest { past += 1 }
            if past > 0 || births.count > 42 { births.removeFirst(max(past,births.count-42)) }
        }
        let low = CGFloat(max(0,(time-shutoff)/transit))
        let high = CGFloat(min(1,(time-began)/transit))
        let active = high-low
        guard active*length > 0.60, let latest = births.last else { return nil }
        let span = min(26,max(3,radius*0.72))
        let clock = CGFloat(time.truncatingRemainder(dividingBy:120))
        let cycle = quiet ? CGFloat.zero : 23*clock
        let phase = CGFloat(seed % 103)*0.71
        let scale = span*min(1,0.19+active*1.12)
        let energy = (quiet ? 0.79:CGFloat(1)) * min(1,active*5.2) * max(0,1-low*low)
        let n = quiet ? 13:21
        var center = [CGPoint](), normal = [CGPoint](), widths = [CGFloat]()
        center.reserveCapacity(n+1); normal.reserveCapacity(n+1); widths.reserveCapacity(n+1)
        // Estimate the older gas in the plane normal to today's nozzle.
        // Parameterising the entire tongue along one axis makes it
        // monotonic, even when two consecutive ticks target opposite sides.
        let axisLength = max(1,hypot(latest.span.x,latest.span.y/g))
        let across = CGPoint(x:-latest.span.y/(g*axisLength),y:latest.span.x*g/axisLength)
        var at = births.count-1
        var bend:CGFloat = 0
        for fraction in [0.50,0.75,1.0] {
            let released = min(shutoff,time-transit*fraction)
            while at>0 && births[at-1].time>=released { at-=1 }
            let a = births[max(0,at-1)], b = births[at]
            let f = CGFloat(max(0,min(1,(released-a.time)/max(1e-6,b.time-a.time))))
            let px = a.point.x + f*(b.point.x-a.point.x)-latest.point.x
            let py = a.point.y + f*(b.point.y-a.point.y)-latest.point.y
            let vx = a.span.x + f*(b.span.x-a.span.x)
            let vy = a.span.y + f*(b.span.y-a.span.y)
            let offset = (px+0.58*vx)*across.x + (py+0.58*vy)*across.y/(g*g)
            bend += offset/3
        }
        let limit = min(0.39*axisLength,5.6*scale)
        bend = min(limit,max(-limit,bend))
        let shortening = min(0.084,abs(bend)*0.20/axisLength)
        for j in 0...n {
            let u = CGFloat(j)/CGFloat(n)
            let v = low + u*active
            let lag = v*v*(2-v)
            let along = v*(1-shortening*lag)
            let px = latest.point.x+latest.span.x*along
            let py = latest.point.y+latest.span.y*along
            let turbulence = CGFloat(0.29)*sin(11*v-cycle+phase) + 0.129*sin(18*v-cycle*1.22-phase)
            let curl = bend*lag + scale*v*turbulence
            let x = px + across.x*curl
            let y = py + across.y*curl
            center.append(CGPoint(x:x,y:y))
            normal.append(across)
            let tip = min(1,(1-u)*2.72)
            let taper = (0.21 + 0.75*sin(v*2.35))*tip
            widths.append(scale*taper*min(1,0.74 + u*4 + low*3))
        }

        func flank(_ j:Int, _ side:CGFloat) -> CGPoint {
            let c = center[j], a = normal[j]
            return CGPoint(x:c.x+side*a.x,y:c.y+side*a.y)
        }
        func surface(_ finish:Int, width:CGFloat, shift:CGFloat) -> [CGPoint] {
            var strip = [CGPoint]()
            strip.reserveCapacity(2*finish+2)
            for s in [-1,1] {
                let sign = CGFloat(s)
                for k in 0...finish {
                    let i = s < 0 ? k : finish-k
                    let u = CGFloat(i)/CGFloat(finish)
                    let w = 16*u-cycle+phase+shift+sign*1.35
                    let edge = 0.91+0.232*sin(w)+0.129*cos(w*1.83)
                    let pinch = min(1,(1-u)*4.5)
                    let spread = widths[i]*width*edge*pinch
                    strip.append(flank(i,sign*spread))
                }
            }
            return strip
        }
        let mid = n-2
        let inner = max(4,Int(CGFloat(n)*(0.62+0.068*sin(cycle+phase))))
        var tongues = [Facet](), cinders = [Facet]()
        let count = quiet ? 4:8
        for i in 0..<count {
            let side:CGFloat = i.isMultiple(of:2) ? -1:1
            let beat = phase*0.13+CGFloat(i)*0.618+cycle*0.076
            let life = beat-Foundation.floor(beat)
            let u = 0.13+0.865*life
            let j = min(n-1,max(2,Int(CGFloat(n)*u)))
            let back = max(0,j-4)
            let outer = min(n,j+2)
            let away = widths[j]*(0.98+0.18*life)
            let length = scale*(0.62+0.37*sin(phase+cycle+3*u))*u
            // Long, narrow tongues carry the eye forward. Leave open
            // gaps at the trailing edge, so the floor still shows through.
            tongues.append(Facet(a:flank(back,side*widths[back]*0.56),
                                 b:flank(j,side*away),
                                 c:flank(outer,side*(away+length))))
            if !quiet && u > 0.27 {
                let pitch = away+scale*(life*0.52+0.17)
                cinders.append(Facet(a:flank(j,side*pitch),
                                     b:flank(j,side*(pitch+scale*0.131)),
                                     c:flank(j+1,side*(pitch+scale*0.13))))
            }
        }
        return Frame(root:center[0],throat:center[n/6],heart:center[n*2/5],lip:center[n],
                     rind:surface(n,width:1,shift:0),body:surface(mid,width:0.65,shift:0.41),
                     light:surface(inner,width:0.28,shift:1.04),tongues:tongues,cinders:cinders,
                     energy:energy,width:scale)
    }
}
