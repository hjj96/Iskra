import Foundation

/// One finite section of a flame cone. The two ends use the emitter's
/// positions at the last and first births respectively. Old fire cannot
/// swing back across the arena when the player aims or dashes.
public struct FlamePacket: Sendable {
    public let tail: CGPoint
    public let nose: CGPoint
    public let flame: [CGPoint]
    public let tongue: [CGPoint]
    public let heart: [CGPoint]
    public let opacity: CGFloat

    public init?(first: CGPoint, last: CGPoint, span: CGPoint, radius: CGFloat, floor: CGFloat,
                 age: Double, duration: Double, lifetime: Double, seed: Int, quiet: Bool) {
        guard first.x.isFinite,first.y.isFinite,last.x.isFinite,last.y.isFinite,
              span.x.isFinite,span.y.isFinite,floor.isFinite,radius.isFinite,
              age.isFinite,duration.isFinite,lifetime.isFinite,
              age > 0,duration > 0,lifetime > 0,age < duration+lifetime else { return nil }
        let g = max(0.01,min(1,floor))
        let length = hypot(span.x,span.y/g)
        guard length > 0.1, length.isFinite else { return nil }
        let lag = CGFloat(max(0,(age-duration)/lifetime))
        let lead = CGFloat(min(1,age/lifetime))
        let range = max(0.01,(lead-lag)*length)
        // Do not connect a discontinuity in muzzle position (dash,
        // reattachment, restitution) with a long slash through the hero.
        let drift = CGPoint(x:last.x-first.x,y:last.y-first.y)
        let retained = min(1,range*0.52 / max(0.01,hypot(drift.x,drift.y/g)))
        let start = CGPoint(x:first.x+drift.x*retained+lag*span.x,y:first.y+drift.y*retained+lag*span.y)
        let stop = CGPoint(x:first.x+lead*span.x,y:first.y+lead*span.y)
        let dx = stop.x-start.x, dy = stop.y-start.y
        let height = max(0.01,hypot(dx,dy/g))
        guard height > 0.64 else { return nil }
        let across = CGPoint(x: -dy/g/height, y: dx*g/height)
        let clock = (quiet ? 0:CGFloat(age)*20.5)+CGFloat(seed%113)*0.426
        let w = min(0.23*height, max(2.4, radius)*(0.57+0.49*lead))
        let lengthFactor = max(0.0,1.0 - lag*lag)
        func point(_ travel: CGFloat, _ side: CGFloat) -> CGPoint {
            let wave = sin(8.7*travel-clock)*0.127 + sin(15.1*travel-clock*0.73)*0.054
            let skew = (wave*sin(.pi*travel) + side)*w
            return CGPoint(x:start.x+travel*dx+skew*across.x, y:start.y+travel*dy+skew*across.y)
        }
        // Irregular long forks have a common spine. Shape changes over
        // physical time rather than randomizing a path on each display tick.
        func shape(_ width: CGFloat, reach: CGFloat, phase: CGFloat) -> [CGPoint] {
            var poly = [CGPoint]()
            let count = quiet ? 7 : 12
            poly.reserveCapacity(count*2+2)
            for s in [-1,1] {
                let sign = CGFloat(s)
                for i in 0..<count {
                    let u = CGFloat(s<0 ? i : count-i)/CGFloat(count)
                    let angle = 20*u-clock+phase+sign*1.6
                    let intensity = 0.72+0.24*sin(angle)+0.13*cos(angle*1.63)
                    let swell = max(0,sin(.pi*pow(u,1.31)))
                    let back = (1-u)*0.16*max(0,1-lag*12)
                    let side = sign * width * (back+swell*intensity)
                    poly.append(point(reach*u,side))
                }
            }
            poly.append(point(0,width*0.16*max(0,1-lag*12)))
            return poly
        }
        tail = start
        nose = stop
        opacity = min(1,height/9)*lengthFactor*(quiet ? 0.72:1)
        flame = shape(1,reach:1,phase:0)
        tongue = shape(0.67,reach:0.91,phase:0.4)
        heart = shape(0.34,reach:0.71,phase:0.7)
    }
}

/// A single, continuous sweep for one Supernova outlet. Gameplay resolves
/// damage in discrete sectors. A display frame samples the emitter clock
/// between those sectors. This keeps the leading edge and its embers together
/// regardless of how often the renderer runs.
public struct SolarPlume: Sendable {
    public struct Ember: Sendable {
        public let head: CGPoint
        public let tail: CGPoint
    }
    public let root: CGPoint
    public let tip: CGPoint
    public let glow: CGPoint
    public let intensity: CGFloat
    public let sheath: [CGPoint]
    public let stream: [CGPoint]
    public let core: [CGPoint]
    public let embers: [Ember]

    public init?(from nozzle: CGPoint, heading: Double, spin: Double, length: CGFloat,
                 floor: CGFloat, width: CGFloat, time: Double, burning: Double, stopped: Double,
                 phase: Int, quiet: Bool) {
        guard nozzle.x.isFinite, nozzle.y.isFinite, length.isFinite, length > 2,
              heading.isFinite, spin.isFinite, width.isFinite, width > 0, floor.isFinite, floor > 0,
              time.isFinite, burning.isFinite, stopped.isFinite, burning >= 0, stopped < 0.41 else { return nil }
        let g = min(1, floor)
        let height = min(600, length)
        let clock = CGFloat(time.truncatingRemainder(dividingBy: 4000))
        let seed = CGFloat(phase % 31) * 2.91
        let travel = CGFloat(SupernovaSweep.exposed(burning))
        let retreat = CGFloat(max(0, stopped / 0.41))
        let start = retreat * retreat * (3 - 2*retreat)
        let finish = travel
        guard (finish - start) * height > 0.6 else { return nil }
        let wobble: CGFloat = quiet ? 0 : clock*17.4
        let t = wobble + seed
        let yaw = CGFloat(heading.truncatingRemainder(dividingBy: 2 * .pi))
        let speed = CGFloat(max(-6, min(6, spin)))
        // The fluid at the far end was shed earlier than the fluid at
        // the nozzle. Preserve this angular delay in the ground plane.
        let halfWidth = min(17, min(height*0.095, width)) * (quiet ? 0.81 : 1)
        func center(_ u: CGFloat, _ side: CGFloat) -> CGPoint {
            let r = u * height
            let lag = CGFloat(SupernovaSweep.delay(Double(u)))
            let ripple = (sin(11*u-wobble) + 0.33*sin(20*u-0.8*wobble)) * 0.011 * u
            let theta = yaw - speed*lag + ripple
            let ca = cos(theta), sa = sin(theta)
            return CGPoint(x: nozzle.x + ca*r - sa*side, y: nozzle.y + (sa*r + ca*side)*g)
        }
        let first = center(start, 0)
        let end = center(finish, 0)
        root = first
        tip = end
        glow = center(start+(finish-start)*0.46, 0)
        intensity = min(1,(finish-start)*8) * (1-retreat*retreat) * (quiet ? 0.75 : 1)
        // Vary the two sides independently. Long pointed tongues on the
        // leeward side and a smoother leading edge read as a turbine sweep.
        func shell(_ size: CGFloat, reach: CGFloat, offset: CGFloat, steps: Int) -> [CGPoint] {
            var poly = [CGPoint]()
            let count = quiet ? max(5, steps/2) : steps
            poly.reserveCapacity(count*2+2)
            for s in [-1,1] {
                let sign = CGFloat(s)
                let leeward = sign*speed < 0
                for j in 0...count {
                    let v = CGFloat(s<0 ? j : count-j)/CGFloat(count)
                    let u = start+(finish-start)*v*reach
                    let a = 27.1*u-t+offset+sign
                    let taper = pow(1-v,0.61)
                    let lip = (0.17+1.09*sin(2.51*v)) * taper
                    let teeth = leeward ? 1.17+0.29*sin(a)+0.13*cos(1.7*a) : 0.85+0.14*sin(a)
                    let radius = halfWidth*size*teeth*lip*(1-0.6*retreat)
                    poly.append(center(u, sign*radius))
                }
            }
            return poly
        }
        sheath = shell(1,reach:1,offset:0,steps:19)
        stream = shell(0.66,reach:0.91,offset:0.81,steps:16)
        core = shell(0.24,reach:0.72,offset:1.04,steps:11)
        var sparks = [Ember]()
        if !quiet {
            sparks.reserveCapacity(7)
            for j in 0..<7 {
                let p = CGFloat(j) * 0.618 + clock * (1.24 + 0.14*CGFloat(j%3)) + seed
                let v = p - p.rounded(.down)
                let u = start+(finish-start)*(0.12+0.86*v)
                let side: CGFloat = j%3 == 0 ? 1 : -1
                let spread = halfWidth * (0.66+0.115*CGFloat(j%4)+0.69*v) * side
                let size = (0.022+0.04*v)*sin(.pi*v)
                let head = center(u,spread)
                let tail = center(max(start,u-size),spread*(1-size*3))
                sparks.append(Ember(head:head,tail:tail))
            }
        }
        embers = sparks
    }
}

/// Ground-plane envelope shared by the hit test and all three rendered
/// flame layers. The plume is curved even when tactical motion is reduced.
struct SupernovaSweep {
    var count: Int
    var radius: Double
    var spin: Double
    var heading: Double
    var age: Double
    var flameRate: Double
    var beamScale: Double

    static func exposed(_ age: Double) -> Double {
        let t = min(1, max(0,age/0.245))
        return t*(2-t)
    }

    static func delay(_ u: Double) -> Double {
        0.259 * u * (0.50 + 0.50*u)
    }

    /// The minimum gap is independent of which hand hosts the other rotor.
    /// Use the nearest spoke once so the centre never deals three hits.
    func contains(_ offset: BattlePoint, clearance: Double) -> Bool {
        guard count > 0, radius > 0, flameRate > 0, age > 0 else { return false }
        let reach = radius + clearance
        guard abs(offset.x) <= reach, abs(offset.y) <= reach,
              offset.dot(offset) <= reach*reach else { return false }
        let distance = offset.length
        let travel = min(1,distance/radius)
        let step = Double.pi * 2 / Double(count)
        let angle = offset.direction - heading + spin*Self.delay(travel)
        let nearest = (angle/step).rounded()
        let port = ((Int(nearest)%count)+count)%count
        let growth = Self.exposed(age-Double(port)/flameRate)
        guard growth > 0, distance <= radius*growth+clearance else { return false }
        let fraction = min(1,travel/growth)
        let lip = (0.17+1.09*sin(2.51*fraction))*pow(1-fraction,0.61)
        let width = max(2.3,14.3*lip*beamScale)
        let transverse = abs(sin(angle-nearest*step)) * distance
        return transverse <= width+clearance
    }
}
