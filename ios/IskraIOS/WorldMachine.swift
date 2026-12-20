import Foundation
import IskraCore

/// Fixed camera, same floor projection as BattleScene and the same vertical
/// pitch as the live armour. Coordinates are (right, towards pilot, up).
/// An actuator moves a complete solid. Its silhouette never stretches.
enum WorldMachine: Hashable {
    case press, vent, pylon, airlock, geyser, induction
    case shutter(width: Double, depth: Double)
    case relay, beacon(MapID), cache
    case structure(Structure, Extents)

    enum Structure: String, CaseIterable {
        case icewall, pipes, tank, kiosk, tower, billboard, crate, console, spire, pod, arch, sluicebank
        case silo, reactor, dockpost, wall, container
    }

    struct Extents: Hashable {
        let w, d, h, gap: Double
        init(_ shape: BattleObstacleShape, height: Double = 0) {
            switch shape {
            case let .rectangle(halfWidth, halfDepth): (w,d,gap) = (halfWidth,halfDepth,0)
            case let .circle(radius): (w,d,gap) = (radius,radius,0)
            case let .posts(radius, halfSpan): (w,d,gap) = (radius,radius,halfSpan)
            }
            h = height
        }
    }

    init(_ obstacle: BattleObstacleState) {
        let kind: Structure = switch obstacle.kind {
        case .icewall: .icewall
        case .pipes: .pipes
        case .tank: .tank
        case .kiosk: .kiosk
        case .tower: .tower
        case .billboard: .billboard
        case .crate: .crate
        case .console: .console
        case .spire: .spire
        case .pod: .pod
        case .arch: .arch
        case .sluicebank: .sluicebank
        }
        self = .structure(kind, Extents(obstacle.shape))
    }

    init(_ obstacle: SupplementalSectorObstacle) {
        let kind: Structure = switch obstacle.kind {
        case .pipes: .pipes
        case .silo: .silo
        case .console: .console
        case .crate: .crate
        case .tank: .tank
        case .reactor: .reactor
        case .dockpost: .dockpost
        case .wall: .wall
        case .container: .container
        }
        self = .structure(kind, Extents(obstacle.shape, height:obstacle.height))
    }

    init?(_ kind: BattleHazardKind) {
        switch kind {
        case .press: self = .press
        case .cryovent: self = .vent
        case .fence: self = .pylon
        case .airlock: self = .airlock
        case .geyser: self = .geyser
        case .current: return nil  // Flow is a floor effect.
        }
    }

    /// The phase, not a local animation clock, determines the moving parts.
    /// A culled machine returns in the correct pose on its first visible frame.
    struct Motion: Equatable {
        var stroke = 0.0
        var release = 0.0
        var power = 0.0
        var turn = 0.0
        var lamp = 0.0

        private static func unit(_ value: Double) -> Double {
            value.isFinite ? min(1,max(0,value)) : 0
        }

        private static func step(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let x = unit((t-a)/(b-a))
            return x*x*(3-2*x)
        }

        static func hazard(_ kind: BattleHazardKind, _ phase: BattleHazardPhase,
                           _ progress: Double, reduced: Bool) -> Self {
            let t = unit(progress)
            if kind == .press {
                // BattleHazard.struck occurs at the first active instant.
                // The final 144 ms of the warning are the downstroke.
                switch phase {
                case .idle: return Self(stroke:0.76, lamp:0.17)
                case .warning:
                    if reduced { return Self(stroke:0.76, release:0.5, lamp:0.82) }
                    let fall = unit((t-0.82)/0.18)
                    return Self(stroke:(0.76+0.24*step(t,0,0.43))*(1-fall*fall),
                                release:step(t,0,0.7),lamp:0.17+0.83*step(t,0,0.65))
                case .active:
                    if reduced { return Self(lamp:1) }
                    let rebound = 0.058 * step(t,0,0.095) * (1-step(t,0.095,0.22))
                    return Self(stroke:rebound+0.76*step(t,0.44,1),release:1-step(t,0.12,0.51),
                                power:1-step(t,0,0.24),lamp:1-0.83*step(t,0.25,0.71))
                }
            }
            // The fan has eight identical blades. Returning to a whole
            // blade interval makes every phase boundary continuous, even
            // when the plant was outside the viewport for several seconds.
            let stepAngle = kind == .cryovent && !reduced ? Double.pi / 4 : 0
            switch phase {
            case .idle:
                if kind == .fence && !reduced {
                    let latch = 1 - step(t,0,0.15)
                    return Self(stroke:latch,release:1-step(t,0.04,0.19),lamp:0.14+0.86*latch)
                }
                return Self(turn:stepAngle*2*t, lamp:0.14)
            case .warning:
                if reduced { return Self(stroke:0.52, release:0.77, lamp:0.73) }
                return Self(stroke:step(t,0.23,1), release:step(t,0,0.68),
                            turn:stepAngle*4*t*t, lamp:0.14+0.86*step(t,0,0.93))
            case .active:
                if reduced { return Self(stroke:1, release:1, power:1, lamp:1) }
                // A fence remains latched at beam height until power is cut.
                let hold = kind == .fence
                return Self(stroke:hold ? 1 : 1-step(t,0.52,0.93),
                            release:hold ? 1 : 1-step(t,0.67,1),
                            power:step(t,0,0.11)*(1-step(t,0.27,0.81)),
                            turn:stepAngle*6*t*(2-t),lamp:hold ? 1 : 1-0.86*step(t,0.59,1))
            }
        }

        static func gate(_ phase: SupplementalDockShutterPhase, _ progress: Double, secondsOpen: Double, reduced: Bool) -> Self {
            switch phase {
            case .open:
                let retreat = reduced ? 0 : 1 - step(secondsOpen,0,0.21)
                return Self(stroke:retreat,release:retreat,lamp:0.17+0.83*retreat)
            case .warning:
                let t = reduced ? 0.5 : unit(progress)
                return Self(stroke:step(t,0.19,1),release:step(t,0,0.69),lamp:0.17+0.83*t)
            case .closed: return Self(stroke:1,release:1,lamp:1)
            }
        }

        static func station(time: Double, progress: Double, linked: Bool, offline: Bool = false,
                            reduced: Bool) -> Self {
            if offline { return Self() }
            let t = reduced || !time.isFinite ? 0 : time
            let q = reduced ? (linked ? 1.0 : 0.0) : unit(progress)
            let beat = reduced ? 0 : 0.5 - 0.5*cos(2.4*t)
            let pulse = step(q,0.79,1)
            return Self(stroke:0.07*beat+(0.93-0.07*beat)*step(q,0.15,0.92),
                        release:step(q,0,0.54), power:pulse,
                        turn:t*0.52+q*Double.pi, lamp:0.40+0.26*beat+(0.6-0.26*beat)*step(q,0,0.8))
        }

        static func supply(time: Double, distance: Double, reduced: Bool) -> Self {
            let near = reduced ? 0 : 1-step(distance,26,82)
            let pulse = reduced || !time.isFinite ? 0.5 : 0.5 - 0.5*cos(3*time)
            return Self(stroke:step(near,0.32,1), release:step(near,0,0.45),lamp:0.43+0.24*pulse+0.33*near)
        }
    }
}


extension WorldMachine {
    typealias V = SIMD3<Double>
    typealias XY = (Double,Double)

    static func project(_ p: V) -> CGPoint {
        CGPoint(x:p.x,y:0.9130889403123083*p.z-0.74*p.y)
    }

    /// The same tonal ladder as the armour. The final six entries are
    /// reserved for the rim, folds, a lamp and cut crystal.
    static let palette: [UInt32] = [
        0x08121E, 0x0B1522, 0x101D2D, 0x152233,
        0x19283C, 0x1D2D42, 0x233349, 0x293950,
        0x2F4157, 0x35485F, 0x3D5068, 0x455973,
        0x4F627B, 0x5C6E87, 0x6B7E96, 0x8092AA,
        0xF0F7FF, 0x88A1BD, 0xF6FCFF, 0x88ABCB, 0xAEC7DE, 0xD6E8F8
    ]

    struct Facet {
        let vertices: [V]
        let tone: Int
        let rim: Int
        let width: Double
        var points: [CGPoint] { vertices.map(WorldMachine.project) }
    }

    struct Piece {
        var facets: [Facet] = []
        var stroke = V.zero
        var release = V.zero
        var power = V.zero
        var lamp = false
        var offset: V = .zero

        func position(_ state: Motion) -> CGPoint {
            WorldMachine.project(offset + stroke*state.stroke + release*state.release + power*state.power)
        }

        func opacity(_ state: Motion) -> CGFloat { lamp ? state.lamp : 1 }

        mutating func face(_ vertices: [V], _ tone: Int, rim: Int = 17, width: Double = 0.63) {
            facets.append(Facet(vertices:vertices, tone:tone, rim:rim, width:width))
        }

        // A two-stage bevel follows a convex profile in a vertical
        // plane. The front cap is a homothetic copy, so there are no
        // twisted faces even at the sharp tip of a claw.
        mutating func armour(_ path: [XY], _ back: Double, _ front: Double, _ shade: Int,
                             bevel: Double = 0.18, depth: Double = 1.4) {
            var area = 0.0, u = 0.0, h = 0.0
            for (i,p) in path.enumerated() {
                let q = path[(i+1) % path.count]
                area += p.0*q.1-p.1*q.0
                u += p.0
                h += p.1
            }
            u /= Double(path.count)
            h /= Double(path.count)
            let section = area < 0 ? path : Array(path.reversed())
            let heel = section.map { V($0.0,back,$0.1) }
            let rim = section.map { V($0.0,front-depth,$0.1) }
            let face = section.map { V($0.0+bevel*(u-$0.0),front,$0.1+bevel*(h-$0.1)) }
            band(heel,rim,shade:shade-3)
            band(rim,face,shade:shade+2,trim:true)
            self.face(face,shade,rim:17,width:0.54)
        }

        mutating func bearing(_ x: Double, _ y: Double, _ z: Double, _ r: Double,
                              tone: Int = 6, sides: Int = 8, key: Bool = false) {
            func section(_ radius: Double) -> [XY] {
                (0..<sides).map { i in
                    let a = Double.pi * (Double(i*2)+1) / Double(sides)
                    return (x+radius*cos(a),z+radius*sin(a))
                }
            }
            armour(section(r),y-r*0.84,y,tone,bevel:0.21,depth:min(1,r*0.30))
            inset(section(r*0.57),at:y,tone:key ? 18 : 2,line:!key)
        }

        // A cut gemstone. Its equatorial corners are shared by the bright
        // and shadowed facets. No flat rectangle or billboard at its centre.
        mutating func cell(_ z: Double, radius r: Double, angle: Double) {
            let crown = V(0,0,z+r*1.35), toe = V(0,0,z-r*1.35)
            let ring = (0..<4).map { k -> V in
                let t = angle + Double(k) * .pi / 2
                return V(cos(t)*r,sin(t)*r,z)
            }
            for apex in [toe,crown] {
                var exposed: [(Double,Facet)] = []
                for i in ring.indices {
                    let p = ring[i], q = ring[(i+1)%ring.count]
                    let normal = (p+q) * 0.5
                    let slope = apex.z > z ? r/2.7 : -r/2.7
                    let front = normal.y*0.9130889403123083 + slope*0.74
                    guard front > 0.0001 else { continue }
                    let light = max(0.0,min(1.0,0.50-0.60*normal.x/r+0.13*normal.y/r))
                    let tone = apex.z > z ? (light < 0.53 ? 21 : 18) : (light < 0.56 ? 19 : 20)
                    exposed.append((front,Facet(vertices:[p,q,apex],tone:tone,rim:18,width:0.74)))
                }
                facets.append(contentsOf:exposed.sorted { $0.0 < $1.0 }.map(\.1))
            }
        }

        // Join two convex sections in winding order, using the camera ray
        // to discard hidden sides. The broad upper plane stays unbroken.
        mutating func band(_ lo: [V], _ hi: [V], shade: Int, trim: Bool = false) {
            for i in lo.indices {
                let j = (i+1) % lo.count
                let u = lo[j]-lo[i], v = hi[i]-lo[i]
                let n = V(u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x)
                let length = sqrt(n.x*n.x + n.y*n.y + n.z*n.z)
                guard length > 0.0001, n.y*0.9130889403123083+n.z*0.74 > 0.0001 else { continue }
                let light = (-n.x*6.7 + n.z*7.4 + n.y*0.6) / length
                let tone = max(0,min(15,shade+Int(light.rounded())))
                face([lo[i],lo[j],hi[j],hi[i]],tone,rim:trim ? 16 : 17,width:trim ? 0.80 : 0.49)
            }
        }

        mutating func stack(_ rings: [[V]], _ tone: Int = 5, trim: Bool = false) {
            guard let top = rings.last else { return }
            for i in 1..<rings.count { band(rings[i-1],rings[i],shade:tone,trim:trim) }
            face(top,min(15,tone+6),rim:trim ? 16 : 17,width:trim ? 0.97 : 0.75)
        }

        /// A bevel is geometry. The top section reduces on both axes.
        mutating func block(_ w: Double, _ d: Double, _ foot: Double, _ top: Double,
                            _ tone: Int = 5, cut: Double = 2, bevel: Double = 0,
                            x: Double = 0, y: Double = 0, trim: Bool = false) {
            let b = max(0,min(bevel,min(w,d)*0.46,(top-foot)*0.8))
            func ring(_ j: Double, _ z: Double) -> [V] {
                let u = w-j, v = d-j, k = min(cut,u*0.76,v*0.76)
                let section: [XY] = [(-u+k,-v),(u-k,-v),(u,-v+k),(u,v-k),
                                     (u-k,v),(-u+k,v),(-u,v-k),(-u,-v+k)]
                return section.map { V($0.0+x,$0.1+y,z) }
            }
            var sections = [ring(0,foot),ring(0,top-b)]
            if b > 0 { sections.append(ring(b,top)) }
            stack(sections,tone,trim:trim)
        }

        /// A lathed casting with a finite number of flats.
        mutating func drum(_ profile: [(Double,Double)], _ tone: Int = 5, sides: Int = 8,
                           x: Double = 0, y: Double = 0, skew: Double = 0,
                           angle: Double = 0, trim: Bool = false) {
            let phase = Double.pi / Double(sides)
            var sections = [[V]]()
            for (k,(z,r)) in profile.enumerated() {
                let dx = x + skew*Double(k)/Double(max(1,profile.count-1))
                let ring = (0..<sides).map { i -> V in
                    let a = Double(i*2+1)*phase+angle
                    return V(dx + cos(a)*r, y + sin(a)*r, z)
                }
                sections.append(ring)
            }
            stack(sections,tone,trim:trim)
        }

        /// A section in the front elevation extruded along the floor.
        /// Section order is resolved here, including mirrored parts.
        mutating func casting(_ outline: [XY], _ back: Double, _ front: Double,
                              _ tone: Int = 5, trim: Bool = false) {
            var a = 0.0
            for (i,p) in outline.enumerated() {
                let q = outline[(i+1)%outline.count]
                a += p.0*q.1-p.1*q.0
            }
            let section = a < 0 ? outline : Array(outline.reversed())
            let lo = section.map { V($0.0,back,$0.1) }
            let hi = section.map { V($0.0,front,$0.1) }
            band(lo,hi,shade:tone,trim:trim)
            face(hi,tone,rim:trim ? 16 : 17,width:trim ? 0.93 : 0.59)
        }

        mutating func inset(_ path: [XY], at y: Double, tone: Int = 1, line: Bool = true) {
            face(path.map { V($0.0,y,$0.1) },tone,rim:tone==18 ? 16 : 17,width:line ? 0.65 : 0)
        }

        mutating func slit(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ h: Double, _ tone: Int) {
            let k = min(w,h)*0.65
            inset([(x-w,z-h+k),(x-w+k,z-h),(x+w,z-h),(x+w,z+h-k),(x+w-k,z+h),(x-w,z+h)],
                  at:y,tone:tone,line:tone != 18)
        }
    }

    struct Rig {
        typealias V = WorldMachine.V
        typealias XY = WorldMachine.XY
        var pieces = [Piece]()
        var spindle: Int?
        var bearings: [Piece] = []

        mutating func part(stroke: V = .zero, release: V = .zero, power: V = .zero,
                           lamp: Bool = false, draw: (inout Piece) -> Void) {
            var piece = Piece(stroke:stroke, release:release, power:power, lamp:lamp)
            draw(&piece)
            pieces.append(piece)
        }

        var period = Double.pi / 2

        /// Cache one rotational period. Only animated, symmetric solids
        /// need a set of views. Linear joints have continuous translation.
        mutating func wheel(symmetry: Int, stroke: V = .zero, power: V = .zero,
                            draw: (inout Piece,Double) -> Void) {
            period = 2 * Double.pi / Double(symmetry)
            spindle = pieces.count
            for i in 0..<32 {
                var sample = Piece(stroke:stroke,power:power)
                draw(&sample,Double(i)*period/32)
                bearings.append(sample)
            }
            pieces.append(bearings[0])
        }

        mutating func spindle(z: Double, radius r: Double, lift: Double) {
            wheel(symmetry:4,stroke:V(0,0,lift),power:V(0,0,1.9)) { p,a in
                p.cell(z,radius:r,angle:a)
            }
        }

        func bearingIndex(_ angle: Double) -> Int {
            guard !bearings.isEmpty, angle.isFinite else { return 0 }
            let turns = angle.truncatingRemainder(dividingBy:period) / period
            let n = bearings.count
            return (n+Int((turns*Double(n)).rounded())) % n
        }
    }
}


extension WorldMachine {
    func makeRig() -> Rig {
        var rig = Rig()
        switch self {
        case .press: rig.press()
        case .vent: rig.vent()
        case .geyser: rig.geyser()
        case .airlock: rig.airlock()
        case .pylon, .induction: rig.pylon(induction:self == .induction)
        case let .shutter(w,d): rig.shutter(w,d)
        case .relay: rig.mast(sector:nil)
        case let .beacon(map): rig.mast(sector:map)
        case .cache: rig.cache()
        case let .structure(style,box): rig.obstacle(style,box)
        }
        return rig
    }
}

private extension WorldMachine.Rig {

    mutating func press() {
        let travel = V(0,0,29)
        // The feet flank a full-width opening. The dies meet at z = 7
        // exactly on the first frame of damage.
        part { p in
            p.armour([(-23,0),(-19,7),(19,7),(23,0)],-5,11,6,bevel:0.14)
            p.inset([(-14,0),(-13,3),(13,3),(14,0)],at:11,tone:2)
            for s in [-1.0,1.0] {
                p.block(8.3,12,0,7,4,cut:2.4,bevel:1.55,x:35*s)
                let rail: [XY] = [(26,70),(33,68),(39,25),(31,25)]
                p.casting(rail.map { ($0.0*s,$0.1) },-5,1.9,2)
                let ram: [XY] = [(27,67),(31.6,67),(37,29),(32,29)]
                p.casting(ram.map { ($0.0*s,$0.1) },1.9,3.8,12)
                let head: [XY] = [(24.5,65),(32.4,69),(34.5,55),(26.5,54)]
                p.armour(head.map { ($0.0*s,$0.1) },-6,5,4,bevel:0.14)
            }
        }
        part(stroke:travel) { p in
            p.drum([(20,5.3),(45,5.3)],14)
            p.inset([(-2.2,25),(-0.3,25),(-0.3,44),(-2.2,44)],at:4.9,tone:20,line:false)
            p.drum([(22,7),(23,7),(24,6)],5)
        }
        part(stroke:travel*0.47) { p in
            p.drum([(41,6.6),(43,7.3),(66,7.3)],11)
            p.inset([(-2.2,43),(-0.3,43),(-0.3,66),(-2.2,66)],at:6.74,tone:20,line:false)
        }
        part { p in p.drum([(65,8.5),(68,10),(74,10)],4) }
        part(stroke:travel) { p in
            p.armour([(-19,9),(-16,7),(16,7),(19,9),(19,20),(16,23),(-16,23),(-19,20)],
                     -2.5,9,7,bevel:0.15,depth:2)
            p.inset([(-6,19),(0,14.4),(6,19),(6,15),(0,10.4),(-6,15)],at:9,tone:1)
        }
        part(stroke:travel,lamp:true) { p in
            p.inset([(-5.3,18.1),(0,14),(5.3,18.1),(5.3,15.2),(0,11.1),(-5.3,15.2)],at:9,tone:18,line:false)
        }
        part(release:V(0,0,5)) { p in
            for s in [-1.0,1.0] {
                p.block(5.1,5,34,41,4,cut:1,x:32.7*s)
                p.block(4.5,4.6,41,42.5,10,cut:1,x:32.7*s)
            }
        }
        part { p in
            for s in [-1.0,1.0] {
                let profile: [XY] = [(25,6),(25,15),(28,35),(37,35),(42,12),(42,6)]
                p.armour(profile.map { ($0.0*s,$0.1) },-8,9,6,bevel:0.22,depth:3)
                p.block(6.7,5.2,5,14,4,cut:1.8,bevel:1.7,x:s*35,y:6)
            }
            // Chamfered yoke and a single sunken socket for the cylinder.
            p.armour([(-34,67),(-36,70),(-36,77),(-27,85),(27,85),(36,77),(36,70),(34,67)],
                     -9,6,7,bevel:0.14,depth:2.2)
            p.inset([(-13,83),(-10,76),(10,76),(13,83)],at:6,tone:1)
            p.drum([(79,10),(87,10),(92,6.5)],6,y:0,trim:true)
            for s in [-1.0,1.0] {
                p.inset([(15*s,81),(23*s,81),(24*s,78),(16*s,78)],at:6,tone:1)
            }
        }
    }

    mutating func vent() {
        // A rotating set of eight separate, pitched blades. Only the
        // narrow leading edge catches the light above the dark throat.
        part { p in
            p.drum([(0,30),(3,30),(8,27.5)],4,sides:8,trim:true)
            p.drum([(8,22),(8.2,22)],0,sides:16)
            p.face((0..<16).map { i in
                let a = Double(i)*Double.pi/8
                return V(21.3*cos(a),21.3*sin(a),8.22)
            },0,width:0)
            p.inset([(8,1.2),(9,5.5),(-9,5.5),(-8,1.2)],at:26,tone:1)
            for s in [-1.0,1.0] {
                let cutout: [XY] = [(21,10),(25,12),(18,19),(15,15)]
                p.face(cutout.map { V($0.0*s,$0.1,8.05) },3,rim:17,width:0.43)
            }
        }
        let lift = V(0,0,1.0)
        wheel(symmetry:8,stroke:lift) { p,phase in
            for i in 0..<8 {
                let a = Double(i)*Double.pi/4+phase
                func q(_ r: Double,_ offset: Double,_ z: Double) -> V {
                    V(cos(a+offset)*r,sin(a+offset)*r,z)
                }
                let leading = [q(4,0,10.6),q(13,0.12,10.4),q(20.3,0.40,10.2)]
                let trailing = [q(4,0.60,8.46),q(13,0.72,8.52),q(20.3,0.95,8.6)]
                for k in 0..<2 {
                    let l = leading[k], r = leading[k+1]
                    let low = trailing[k], high = trailing[k+1]
                    let shine = 10 + Int((3*cos(a+0.74)).rounded())
                    p.face([l,r,high],shine,rim:17,width:0)
                    p.face([l,high,low],shine-1,rim:17,width:0)
                    p.face([l,r,r+(high-r)*0.26,l+(low-l)*0.26],20,rim:16,width:0.27)
                }
            }
        }
        part(stroke:lift) { p in
            p.drum([(7,5.45),(10.72,5.45),(11.48,4.7)],5,sides:8)
        }
        part(stroke:lift,lamp:true) { p in
            p.face((0..<10).map { i in
                let t = Double(i)*Double.pi/5
                return V(3.23*cos(t),3.23*sin(t),11.56)
            },18,rim:16)
        }
        for s in [-1.0,1.0] {
            part(release:V(s*3,0,1.8)) { p in
                p.block(3.3,8.4,2,9,5,cut:2,bevel:1.55,x:24.6*s)
            }
        }
    }

    mutating func geyser() {
        part { p in
            p.drum([(0,30),(4,30),(7,26)],4,sides:8)
            p.drum([(7,23),(7.5,23)],1,sides:8)
        }
        func shard(_ p: inout WorldMachine.Piece, _ x: Double, _ w: Double, _ h: Double,
                   _ lean: Double, _ y: Double, _ base: Double, tip: Bool) {
            let b = V(x,y,base)
            let l = b + V(lean*0.4-w,0,h*0.53)
            let m = b + V(lean*0.62,0.64*w,h*0.65)
            let r = b + V(lean*0.49+w,0,h*0.59)
            let top = b + V(lean,0,h)
            if tip {
                let t = 0.53
                p.face([top,top+(l-top)*t,top+(m-top)*t],18,rim:18,width:0.5)
                p.face([top,top+(m-top)*t,top+(r-top)*t],20,rim:18,width:0.5)
                return
            }
            p.face([b-V(w*0.47,0,0),b+V(0,w*0.45,0),m,l],8,rim:16,width:0.76)
            p.face([b+V(0,w*0.45,0),b+V(w*0.47,0,0),r,m],3,rim:17)
            p.face([l,m,top],14,rim:16,width:0.83)
            p.face([m,r,top],7,rim:16,width:0.76)
        }
        part(stroke:V(0,0,5.6),power:V(0,0,1.4)) { p in
            p.drum([(0,7.8),(10.4,7.8),(11.3,6.6)],3,sides:6)
        }
        let main = V(0,0,11)
        part(stroke:main,power:V(0,0,5)) { p in
            p.drum([(0,7),(5,7),(6,9)],3,sides:6)
            shard(&p,0,10,37,2.4,-1,0,tip:false)
        }
        part(stroke:main,power:V(0,0,5),lamp:true) { p in
            shard(&p,0,10,37,2.4,-1,0,tip:true)
        }
        for s in [-1.0,1.0] {
            let rise = V(s*2,0,2.3)
            for tip in [false,true] {
                part(stroke:rise,lamp:tip) { p in shard(&p,s*11,5.7,23,s*11,0,5,tip:tip) }
            }
            part(release:V(s*3,0,0)) { p in
                let jaw: [XY] = [(2,5),(21,4),(27,10),(24,17),(14,14)]
                p.armour(jaw.map { (s*$0.0,$0.1) },4,13,6)
                p.bearing(17*s,13.4,10.5,2.4)
            }
        }
    }

    mutating func airlock() {
        part { p in
            p.drum([(0,23),(3,23),(6,19)],3)
            p.face((0..<8).map { i in
                let t = Double(i)*Double.pi/4+Double.pi/8
                return V(15*cos(t),15*sin(t),6.1)
            },0)
            for s in [-1.0,1.0] { p.block(4,8,6,11,2,cut:2,x:s*13) }
        }
        // Positive space opens outwards. The centre remains a true dark
        // well at full suction rather than a pole floating in the hazard.
        for s in [-1.0,1.0] {
            let path: [XY] = [(1,7),(3,14),(12,17),(17,12),(17,7)]
            part(stroke:V(9*s,0,0),release:V(0,0,3)) { p in
                p.casting(path.map { ($0.0*s,$0.1) },-9,9,5,trim:true)
                p.slit(s*9,9,10,3,1,1)
            }
            part(stroke:V(9*s,0,0),release:V(0,0,3),lamp:true) { p in p.slit(s*9,9,10,2.5,0.78,18) }
        }
    }

    mutating func pylon(induction: Bool) {
        if induction {
            part { p in
                p.block(11,7,0,6,4,cut:3,bevel:1.6)
                p.block(6,4,4,12,2,cut:1)
            }
            part(stroke:V(0,0,4)) { p in
                p.casting([(-10,6),(10,6),(10,12),(6,16),(-6,16),(-10,12)],-5,5,6,trim:true)
                p.slit(0,5,11,6,2,1)
            }
            part(stroke:V(0,0,4),lamp:true) { p in p.slit(0,5,11,5,1.3,18) }
            return
        }
        part { p in
            p.drum([(0,11.4),(2,11.4),(6,8.35),(8,8.35)],4,sides:8,trim:true)
            p.armour([(-5.3,6),(-3.2,22),(3.2,22),(5.3,6)],-4,4,4,bevel:0.17)
        }
        for s in [-1.0,1.0] {
            part(stroke:V(0,0,5),release:V(s*1.72,0,0)) { p in
                let side: [XY] = [(1.4,18),(5.3,24),(5.3,29),(2.3,34.5),(9,29.4),(9,23),(3,16.9)]
                p.casting(side.map { ($0.0*s,$0.1) },-2.1,2.1,6,trim:true)
                p.inset([(2.3*s,34.5),(9*s,29.4),(6*s,28.5)],at:2.1,tone:14,line:false)
            }
        }
        // The centre of this contact is also the world-space endpoint
        // of the live beam. The inactive warning still sits on the floor.
        part { p in
            p.armour([(-3.2,13),(-4.3,16),(-4.3,21),(-2.4,24),
                      (2.4,24),(4.3,21),(4.3,16),(3.2,13)],0,5,7,bevel:0.17)
            p.slit(0,5,18.3,2.44,3.8,1)
        }
        part(lamp:true) { p in p.slit(0,5,18.3,1.49,2.86,18) }
        part(stroke:V(0,0,5),lamp:true) { p in
            let arc: [XY] = [(-4,33.5),(-1.1,32.2),(-0.2,33),(1.2,31.8),(4,33.4),(1.24,30.42),
                             (-0.48,31.65),(-1.42,30.57)]
            p.inset(arc,at:0,tone:18,line:false)
        }
    }

    mutating func shutter(_ w: Double, _ d: Double) {
        part { p in
            p.block(w,d,0,2,2,cut:3)
            p.block(w-4,d*0.52,2,2.4,0,cut:3)
            p.block(w-4,0.83,2,3,8,cut:0.34,y:d*0.68)
        }
        // The stationary frame straddles the sliding leaves. Its projected
        // width is the physical width of the dock obstacle.
        for s in [-1.0,1.0] {
            let travel = V(-s*w*0.33,0,0), x = s*w*0.63
            part { p in
                p.block(w*0.14,d*0.62,2,11,3,cut:2,bevel:1.55,x:s*w*0.86)
                p.block(w*0.235,d*0.2,9,15,12,cut:1,x:s*w*0.68)
                p.block(w*0.11,d*0.31,7,17,5,cut:1.5,x:s*w*0.79)
            }
            part(stroke:travel) { p in
                p.block(w*0.30-0.46,d*0.38,2,21,6,cut:2.1,bevel:1.8,x:x)
                p.block(w*0.29,d*0.44,2,5,3,cut:2,x:x)
                p.block(w*0.29,d*0.43,18.75,22.5,4,cut:1.63,bevel:1.05,x:x)
            }
            part(stroke:travel,lamp:true) { p in
                // The sloped marks point in the direction of closure.
                let arrow: [XY] = [(-5,12),(1,17),(4,17),(-1.5,12),(4,7),(1,7)]
                p.inset(arrow.map { (x+s*($0.0-6),$0.1) },at:d*0.38,tone:18,line:false)
            }
            part { p in
                let rail: [XY] = [(w,3),(w,18),(w*0.78,30),(w*0.61,30),
                                  (w*0.61,24),(w*0.83,15),(w*0.83,3)]
                p.casting(rail.map { ($0.0*s,$0.1) },d*0.42,d*0.75,5,trim:true)
                p.block(w*0.11,d*0.42,1,7,5,cut:1.6,x:s*w*0.89,y:d*0.51)
            }
        }
    }
}


private extension WorldMachine.Rig {
    /// Four independent jaws around a clear bore. The lower two are
    /// pinned to the readout, the upper pair rides on the side guides.
    mutating func relay() {
        let path: [XY] = [(1.7,18),(8.2,18),(18,8.2),(18,1.7),
                          (12.6,1.7),(12.6,6.1),(6.1,12.6),(1.7,12.6)]
        let axis = 40.0
        part { p in
            for s in [-1.0,1.0] {
                p.block(1.44,2,axis-5,axis+11,5,cut:0.65,x:15*s)
                p.block(2,2,16,27,3,cut:0.7,x:s*10)
            }
            p.block(9,1.6,axis-16.9,axis-14.2,3,cut:0.5)
        }
        part(stroke:V(0,0,4.8),release:V(0,0,1)) { p in
            p.block(9,1.6,axis+14.2,axis+16.9,3,cut:0.5)
        }
        for h in [-1.0,1.0] {
            for s in [-1.0,1.0] {
                part(stroke:V(s*1.6,0,h > 0 ? 4.8 : 0),release:V(0,0,h > 0 ? 1 : 0)) { p in
                    let section = path.map { ($0.0*s,axis+$0.1*h) }
                    p.casting(section,-3.3,3.3,7,trim:true)
                    let bevel: [XY] = [(8.2,18),(18,8.2),(16.6,7.63),(7.63,16.6)]
                    p.inset(bevel.map { ($0.0*s,axis+$0.1*h) },at:3.3,tone:h>0 ? 13 : 4,line:false)
                }
            }
        }
        spindle(z:axis,radius:6.42,lift:1.9)
        part { p in
            p.armour([(-19,0),(-12,23),(12,23),(19,0)],-8,6,6,bevel:0.16,depth:2.1)
            p.inset([(-8,5),(-8,20),(-6,22),(6,22),(8,20),(8,5)],at:6,tone:1)
            for s in [-1.0,1.0] {
                p.bearing(10*s,6.2,23.1,3.9)
                p.block(3,5.6,0,6,3,cut:1,x:s*15.3)
            }
        }
    }

    /// Keep a single beacon language (paired actuators, a white crystal,
    /// dark plinth). Build its silhouette with the tools of each sector.
    mutating func mast(sector: MapID?) {
        guard let sector else { relay(); return }
        let h: Double = switch sector {
        case .rust, .neon: 35
        case .orbit: 36.8
        case .cryo: 38
        case .hive: 29
        case .spillway: 31
        }
        let wide = sector == .hive || sector == .spillway
        let lift = sector == .orbit ? 3.2 : 8.3
        let size = sector == .rust ? 8.4 : sector == .orbit ? 6.4 : 7.8
        let w = wide ? 18.0 : 14.3
        part { p in
            p.armour([(-w,0),(-w+4,10),(w-4,10),(w,0)],-8,7.6,6,bevel:0.17)
            p.inset([(-7,1),(-5,9),(5,9),(7,1)],at:7.6,tone:1)
            p.slit(0,7.6,4.7,4.6,1.53,4)
        }
        part(lamp:true) { p in p.slit(0,7.6,4.7,4.1,1.14,18) }
        for s in [-1.0,1.0] {
            func pair(_ path: [XY]) -> [XY] { path.map { (s*$0.0,$0.1) } }
            switch sector {
            case .rust:
                part { p in
                    p.armour(pair([(2,8),(5,22),(9,22),(10,8)]),-4,3.5,4,depth:1)
                }
                part(stroke:V(s*2.7,0,3.5),release:V(s*1.2,0,0)) { p in
                    p.casting(pair([(5,21),(11.5,32.2),(10,41),(7.6,49.5),(15.6,42),
                                    (18.2,31.7),(10.2,19.1)]),-3.1,3.2,6,trim:true)
                    p.inset(pair([(7.6,49.5),(15.6,42),(18.2,31.7),(15,32)]),at:3.2,tone:12,line:false)
                    p.inset(pair([(11.5,32.2),(14.6,32.6),(6.9,20.7)]),at:3.2,tone:3,line:false)
                }
                part(stroke:V(s*1.95,0,2.4)) { p in p.bearing(s*7.9,4.3,20,3.95) }
            case .cryo:
                part { p in
                    p.casting(pair([(4,8),(9,31),(13,8)]),-4,3,5)
                }
                part(stroke:V(s*2.3,0,6)) { p in
                    p.armour(pair([(6,13),(10.8,43),(16.3,53.8),(15,18),(11.9,11)]),-4,3,8,bevel:0.14)
                }
                part(release:V(s*3,0,0)) { p in
                    p.armour(pair([(11,9),(16,22),(21,26),(18,11)]),-1.6,4.3,5)
                }
            case .neon:
                part { p in
                    p.casting(pair([(4,8),(4,16),(15,23),(15,11),(10,8)]),-4,3,4)
                    p.block(1.9,1.9,16,29,10,cut:0.7,x:s*12.7)
                }
                part(stroke:V(0,0,5),release:V(s*2.7,0,0)) { p in
                    p.casting(pair([(6,15),(16,15),(18,17),(18,49),(15,52),
                                    (5,52),(5,47),(12.6,47),(12.6,21),(6,21)]),-3,3,6,trim:true)
                    p.slit(s*15.2,3,33.6,1.15,8.8,1)
                }
            case .orbit:
                part { p in
                    p.armour(pair([(2.3,9),(6,29),(11,27),(8.4,8)]),-3,3,4)
                }
                part(stroke:V(s*3.1,0,3)) { p in
                    p.casting(pair([(5,21),(9,21),(18.4,31),(18.4,47.5),(8.7,57),(1.5,57),
                                    (1.5,52.5),(6.8,52.5),(13.8,45.5),(13.8,33),(6.7,26),(5,26)]),
                              -2.6,3,7,trim:true)
                }
                part { p in p.bearing(7.7*s,4.1,23.5,3.7) }
            case .hive:
                part(stroke:V(s*3,0,2)) { p in
                    p.armour(pair([(6,9),(13,30),(20,38),(19,17),(13,9)]),-7,1,6)
                }
                part(stroke:V(0,0,2.1),release:V(s*3.4,0,0)) { p in
                    p.armour(pair([(2,8),(5,17),(16,26),(11,9)]),-2,5,4)
                    p.bearing(s*7,6,13,3.1)
                }
            case .spillway:
                part { p in
                    p.block(5.5,6.4,5,19,4,cut:2,bevel:1.6,x:s*11)
                    p.block(3.2,3.6,17,25,10,cut:1,x:12*s)
                }
                part(stroke:V(0,0,8),release:V(s*2.2,0,0)) { p in
                    p.armour(pair([(10,15),(10,30),(14,37),(20,37),(20,22),(17,15)]),-4,5,7)
                    p.slit(14.5*s,5,25,1.48,5,1)
                }
            }
        }
        spindle(z:h,radius:size,lift:lift)
    }

    mutating func cache() {
        // Both keys withdraw before the lid rises. The two telescopic
        // guides stay attached to the body throughout the stroke.
        part { p in
            p.block(16,8.5,0,12,4,cut:3,bevel:1.2)
            p.block(10.5,6.4,11.8,12.8,2,cut:2)
            for s in [-1.0,1.0] {
                p.drum([(11,1.65),(20.5,1.65)],13,sides:6,x:s*10.4,y:3.1)
                p.block(2.5,4,0,7,6,cut:1,x:s*13.4,y:4.85)
            }
            p.slit(0,8.5,7.9,10,2.7,7)
        }
        part(lamp:true) { p in
            p.face([V(-8.6,-4,12.8),V(8.6,-4,12.8),V(8.6,6,12.8),V(-8.6,6,12.8)],18,width:0)
        }
        let lift = V(0,-2.1,7.36)
        part(stroke:lift) { p in
            p.armour([(-16,13),(-16,16),(-13,20),(13,20),(16,16),(16,13)],-6.5,8.5,7,bevel:0.19)
            p.slit(0,8.5,16.4,5,1.86,1)
        }
        part(stroke:lift,lamp:true) { p in p.slit(0,8.5,16.4,3.1,0.88,18) }
        for s in [-1.0,1.0] {
            part(release:V(s*2.1,0,0)) { p in
                p.block(1.93,6,6,14,5,cut:0.77,x:s*13.44)
            }
        }
        part(release:V(0,0,-1.7)) { p in p.bearing(0,10.4,9.3,5.42,tone:8,sides:6,key:true) }
    }
}


private extension WorldMachine.Rig {
    /// Each model takes its two extents from the collision shape. In
    /// particular a bridge has two feet, never a solid wall between them.
    mutating func obstacle(_ style: WorldMachine.Structure, _ b: WorldMachine.Extents) {
        let w = b.w, d = b.d, tall = d > w
        let r = min(w,d), span = max(w,d), s = [-1.0,1.0]
        switch style {
        case .icewall:
            part { p in
                p.block(w,d,0,6,3,cut:4,bevel:1.6)
                // A dark ridge between each pair of ice blades makes
                // the continuous wall readable from the high camera.
                for (i,h) in [36.0,28.0,22.0].enumerated() {
                    let y = Double(i-1)*d*0.61, rear = y-d*0.28, near = y+d*0.28
                    let a = w*0.87
                    let edge = (i == 1 ? 1.0 : -1.0)*w*0.64
                    let tip = V(edge,y-4,h), ridge = V(-edge,y+3,h*0.70)
                    let l = V(-a,near,5), r = V(a,near,5)
                    let left = V(-a,rear,6), right = V(a,rear,6)
                    p.face([left,right,tip],12)
                    if edge > 0 {
                        p.face([left,tip,ridge],14,rim:16)
                        p.face([r,right,tip],4)
                        p.face([l,left,ridge],8,rim:16)
                        p.face([l,ridge,tip],10,rim:16)
                        p.face([l,r,tip],4)
                    } else {
                        p.face([right,tip,ridge],12,rim:16)
                        p.face([l,left,tip],9)
                        p.face([r,right,ridge],4,rim:16)
                        p.face([r,ridge,tip],7,rim:16)
                        p.face([l,r,tip],9)
                    }
                }
            }
        case .pipes:
            part { p in
                let h = b.h > 0 ? b.h*0.75 : 19
                for a in s {
                    p.block(tall ? w : 4,tall ? 4 : d,0,h*0.69,3,cut:2,bevel:1,
                            x:tall ? 0 : a*(span-5),y:tall ? a*(span-5) : 0)
                }
                for a in s {
                    p.block(tall ? 3.1 : span-1.2,tall ? span-1.2 : 3.1,h*0.47,h,6,cut:1,bevel:1.4,
                            x:tall ? a*4 : 0,y:tall ? 0 : a*4)
                }
                for a in s {
                    p.block(tall ? w : 3,tall ? 3 : d,h*0.55,h+2,3,cut:1,
                            x:tall ? 0 : a*span*0.63,y:tall ? a*span*0.63 : 0)
                }
            }
        case .tank, .silo:
            let h = b.h > 0 ? b.h : 47
            let silo = style == .silo
            part { p in
                p.drum([(0,r),(6,r),(9,r*0.91)],3,sides:10)
                p.drum([(9,r*0.85),(h*0.50,r*0.85)],4,sides:10)
                p.drum([(h*0.5,r*0.90),(h*0.58,r*0.90)],3,sides:10)
                if silo {
                    p.drum([(h*0.58,r*0.85),(h*0.81,r*0.85),(h,r*0.20)],5,sides:10)
                    p.drum([(h,r*0.2),(h+4,r*0.2)],3,sides:6)
                    for a in s {
                        p.block(r*0.12,r*0.12,6,h*0.62,6,cut:1,x:a*r*0.62,y:r*0.55)
                    }
                } else {
                    p.drum([(h*0.58,r*0.85),(h*0.81,r*0.85),(h*0.96,r*0.57)],6)
                    p.drum([(h*0.96,r*0.41),(h,r*0.41)],2)
                    p.slit(0,r*0.8,h*0.37,r*0.30,2.25,2)
                    p.slit(0,r*0.8,h*0.37,r*0.2,0.93,13)
                }
            }
            if !silo {
                part(stroke:V(0,0,2)) { p in
                    p.drum([(h-3,r*0.28),(h+4,r*0.28)],7)
                }
            }
        case .reactor:
            let h = b.h
            part { p in
                p.drum([(0,r),(h*0.18,r),(h*0.26,r*0.7)],4)
                p.drum([(h*0.26,r*0.65),(h*0.68,r*0.45),(h*0.77,r*0.78)],3)
                for side in s {
                    let fin: [XY] = [(r*0.52,10),(r*0.87,14),(r*0.7,h*0.68),(r*0.46,h*0.67)]
                    p.casting(fin.map { ($0.0*side,$0.1) },-3,5,6)
                }
                p.drum([(h*0.76,r*0.82),(h*0.85,r*0.89),(h*0.91,r*0.79)],6,trim:true)
                p.drum([(h*0.91,r*0.6),(h*0.95,r*0.6)],2)
                p.drum([(h*0.94,r*0.32),(h,r*0.32)],4)
            }
            part(stroke:V(0,0,4)) { p in
                p.drum([(h*0.79,r*0.35),(h,r*0.43),(h+3,r*0.32)],7,sides:6)
            }
        case .kiosk:
            part { p in
                p.block(w,d,0,5,3,cut:4,bevel:1)
                p.block(w-2,d-2,5,23,4,cut:5)
                p.inset([(-8,9),(8,9),(8,19),(-8,19)],at:d-2)
                p.slit(0,d-2,15,4,1,14)
            }
            part(stroke:V(0,0,2)) { p in
                p.armour([(-w,20),(-w,26),(-w*0.53,34),(w*0.53,34),(w,26),(w,20)],
                         -d,d,6,bevel:0.19,depth:3)
                for a in s { p.slit(0.35*w*a,d,26.8,1.51,2.81,1) }
            }
        case .dockpost:
            let h = b.h > 0 ? b.h : 44.0
            part { p in
                p.drum([(0,r),(h*0.16,r),(h*0.23,r*0.7)],4)
                p.drum([(h*0.22,0.54*r),(h*0.73,0.54*r)],6,sides:8)
                for a in s {
                    let bar: [XY] = [(0.34*w,h*0.63),(w,h*0.77),(w,h),(w*0.45,h*0.88)]
                    p.armour(bar.map { ($0.0*a,$0.1) },-d*0.58,d*0.58,5)
                }
                p.block(w*0.7,d*0.74,h*0.54,h*0.73,3,cut:r*0.25,bevel:1.75)
            }
        case .tower:
            let h = b.h > 0 ? b.h : 59
            part { p in
                p.block(w,d,0,h*0.17,4,cut:w*0.28,bevel:3)
                p.block(w*0.59,d*0.5,h*0.16,h*0.72,3,cut:w*0.16)
                for a in s {
                    p.block(w*0.13,d*0.59,h*0.16,h*0.67,6,cut:2,x:w*0.62*a)
                }
                p.block(w*0.9,d*0.79,h*0.65,h*0.8,4,cut:w*0.24)
                p.slit(0,d*0.79,h*0.723,w*0.48,2.1,1)
                p.slit(0,d*0.79,h*0.723,w*0.31,0.9,14)
                p.block(w*0.93,d*0.83,h*0.80,h*0.91,7,cut:w*0.24,bevel:2.3,trim:true)
            }
            part(stroke:V(0,0,3)) { p in p.drum([(h*0.8,r*0.42),(h,r*0.35)],4) }
        case .billboard, .arch:
            let l = b.gap, arch = style == .arch
            part { p in
                for a in s {
                    p.drum([(0,r),(9,r),(12,r*0.7),(38,r*0.7)],4,sides:6,x:l*a)
                    if arch {
                        let beam: [XY] = [(l-4,30),(l+4,30),(l+4,43),(16,63),(0,63),(0,54),(13,54),(l-4,39)]
                        p.casting(beam.map { ($0.0*a,$0.1) },-4,4,5,trim:true)
                    }
                }
                if arch {
                    p.casting([(-9,57),(0,49),(9,57),(5,66),(-5,66)],-5,6,4)
                } else {
                    p.block(l+r,5,30,51,5,cut:3,bevel:2,trim:true)
                    p.inset([(-l,34),(l-6,34),(l,40),(l,47),(-l+6,47),(-l,41)],at:5)
                    for i in -1...1 {
                        let x = Double(i)*7
                        p.inset([(x-4,36),(x,45),(x+3.4,45),(x-0.6,36)],at:5,tone:13,line:false)
                    }
                }
            }
        case .crate:
            let h = b.h > 0 ? b.h : 24
            part { p in
                p.block(w,d,0,h,5,cut:4,bevel:3.3)
                let mark = min(r*0.59,span*0.31)
                let inset: [XY] = [(-mark,-mark),(-mark*0.50,-mark),
                                   (mark,mark),(mark*0.50,mark)]
                for dir in s {
                    p.face(inset.map { V(dir*$0.0,$0.1,h) },2,rim:17,width:0.42)
                }
                if !tall { p.slit(0,d,h*0.5,w*0.21,2.5,2) }
                for a in s {
                    let offset = a*span*0.59
                    p.block(tall ? w : 3,tall ? 3 : d,1,h+1.6,3,cut:1.3,bevel:1.3,
                            x:tall ? 0 : offset,y:tall ? offset : 0)
                }
            }
        case .container:
            let h = b.h
            part { p in
                p.block(w,d,0,h,4,cut:4,bevel:3)
                p.block(w-4,d-4,h,h+0.7,0,cut:2)
                for a in s {
                    p.block(tall ? 2 : w-8,tall ? d-8 : 2,h+0.7,h+2.5,6,
                            cut:1,x:tall ? a*3.5 : 0,y:tall ? 0 : a*3.5)
                }
            }
        case .console:
            part { p in
                p.block(w,d,0,6,3,cut:4,bevel:1)
                p.block(w-4,d-3,6,18,4,cut:3)
                p.block(w,d,14,20,5,cut:4,bevel:1.6)
                let deck = [V(-w+1,-d+2,20),V(w-1,-d+2,20),V(w-1,d-2,20),V(-w+1,d-2,20)]
                let slope = [V(-w+1,-d+2,29),V(w-1,-d+2,29),V(w-1,d-2,22),V(-w+1,d-2,22)]
                p.stack([deck,slope],5,trim:true)
                func vertex(_ x: Double,_ u: Double) -> V {
                    V(x,(d-2)*u,25.5-3.5*u)
                }
                let m = w*0.70
                p.face([vertex(-m,-0.83),vertex(m,-0.83),vertex(m,0.70),vertex(-m,0.70)],1)
                for i in 0...2 {
                    let t = -0.46+Double(i)*0.34
                    p.face([vertex(-m*0.72,t),vertex(m*t,t),vertex(m*t,t+0.12),vertex(-m*0.72,t+0.12)],11,width:0)
                }
            }
        case .spire:
            part { p in
                p.drum([(0,r),(6,r*0.95),(12,r*0.83)],3)
                for side in s {
                    p.drum([(8,9),(27,8),(41,1.6)],5,sides:5,x:r*side*0.49,y:-6,skew:side*6)
                }
                p.drum([(7,13),(43,10),(62,1.4)],5,sides:5,y:6,trim:true)
            }
        case .pod:
            part { p in
                p.drum([(0,r*0.82),(7,r),(18,r*0.80),(26,r*0.57)],4)
                p.drum([(24,r*0.64),(30,r*0.59)],3)
            }
            part(stroke:V(0,0,3)) { p in p.drum([(25,r*0.44),(35,r*0.33),(40,r*0.11)],6,trim:true) }
        case .sluicebank:
            part { p in
                p.block(w,d,0,6,3,cut:4,bevel:2)
                p.block(w*0.75,d*0.95,6,19,4,cut:2)
                for i in [-1,0,1] {
                    let y = Double(i)*d*0.6
                    p.block(w*0.88,12,17,26,6,cut:3,bevel:3,y:y)
                    p.block(w*0.48,2,26,26.8,1,cut:1,y:y-3)
                }
            }
        case .wall:
            let h = b.h > 0 ? b.h : 23
            part { p in
                p.block(w,d,0,h*0.72,4,cut:2,bevel:1.6)
                p.block(w*0.9,d*0.9,h*0.69,h,5,cut:2)
                for a in s {
                    p.block(tall ? w : 5,tall ? 5 : d,0,h+5,6,cut:2,bevel:1.8,
                            x:tall ? 0 : a*(span-5),y:tall ? a*(span-5) : 0)
                }
                p.block(tall ? 2 : w*0.6,tall ? d*0.6 : 2,h,h+0.8,1,cut:1)
            }
        }
    }
}


extension WorldMachine {
    static func bounds(_ contours: [[CGPoint]]) -> CGRect {
        var box = CGRect.null
        for line in contours {
            for p in line { box = box.union(CGRect(origin:p,size:.zero)) }
        }
        return box.insetBy(dx:-1,dy:-1).integral
    }
}

extension WorldMachine.Rig {
    /// Linear joints attain their extreme positions at the ends of travel.
    /// Include every spindle orientation when fading an occluding building.
    var envelope: CGRect {
        var result = CGRect.null
        for p in pieces + bearings.dropFirst() {
            let rect = WorldMachine.bounds(p.facets.map(\.points))
            for bits in 0..<8 {
                let motion = WorldMachine.Motion(stroke:bits & 1 == 0 ? 0 : 1,
                                                 release:bits & 2 == 0 ? 0 : 1,
                                                 power:bits & 4 == 0 ? 0 : 1)
                let delta = p.position(motion)
                result = result.union(rect.offsetBy(dx:delta.x,dy:delta.y))
            }
        }
        return result
    }
}
