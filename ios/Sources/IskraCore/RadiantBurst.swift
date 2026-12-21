import Foundation

/// A timed blast in the projected combat plane, sampled from an existing
/// damage event. The floor wave is independent of the rising fragments.
/// The bright center is always small enough to leave the rim visible.
public struct RadiantBurst: Equatable, Sendable {
    public enum Style: Sendable { case rocket, shell, grenade, mine, breakdown, electric, plasma, reactor }
    public struct Lance: Equatable, Sendable {
        public let foot: CGPoint
        public let left: CGPoint
        public let tip: CGPoint
        public let right: CGPoint
        public let spine: CGPoint
    }
    /// A six-sided pocket of burning propellant. The long ridge leads
    /// outward, while the near plane stays attached to the hot centre.
    public struct Pocket: Equatable, Sendable {
        public let foot: CGPoint
        public let heel: CGPoint
        public let left: CGPoint
        public let crest: CGPoint
        public let right: CGPoint
        public let toe: CGPoint
        public let ridge: CGPoint
    }
    public let pockets: [Pocket]
    public let origin: CGPoint
    public let wave: CGFloat
    public let glowRadius: CGFloat
    public let emission: CGFloat
    public let flash: CGFloat
    public let fade: CGFloat
    public let petals: [Lance]
    public let fragments: [Lance]

    public init(center: CGPoint, radius: CGFloat, floor: CGFloat, progress: CGFloat, heading: Double,
                seed: Int, style: Style, quiet: Bool, crowded: Bool) {
        let q = progress.isFinite ? min(1,max(0,progress)):1
        let r = radius.isFinite ? min(125,max(0,radius)):0
        let g = floor.isFinite ? max(0.1,min(1,floor)):1
        let x = center.x.isFinite ? center.x : 0
        let y = center.y.isFinite ? center.y : 0
        let charge = min(1,q*2.15)
        let release = 1 - (1-charge)*(1-charge)*(1-charge)
        let primary: CGFloat = switch style {
        case .breakdown: min(19,0.65*r)
        case .reactor: min(54,0.71*r)
        case .shell: min(37,0.62*r)
        case .rocket: min(31,0.64*r)
        case .grenade: min(36,0.68*r)
        case .mine: min(27,0.48*r)
        case .electric: min(22,0.61*r)
        case .plasma: min(28,0.65*r)
        }
        let energy: CGFloat = quiet ? 0.57 : crowded ? 0.82 : 1
        let rise: CGFloat = quiet ? 0 : (style == .mine ? 0.44 : style == .rocket ? 0.31 : 0.16)*primary*release
        let pivot = CGPoint(x:x,y:y+rise)
        origin = pivot
        wave = r*(quiet ? 0.97 : 0.12+0.88*release)
        glowRadius = primary*(quiet ? 1.28 : 1.4+release*0.71)
        emission = min(1,(1-q)*1.8)*energy*(1-0.64*q)
        flash = (quiet ? 0.24*(1-q) : max(0,1-q*2.93))*energy
        fade = min(1,(1-q)*2.34)*energy
        guard primary > 0.05, q<1 else { petals=[]; fragments=[]; pockets=[]; return }
        let phase = CGFloat(seed%983)*2.39996323
        let bearing = heading.isFinite ? CGFloat(heading.truncatingRemainder(dividingBy: 2 * .pi)):0
        let axis = atan2(sin(bearing)*g,cos(bearing))
        func sample(_ i: Int, _ salt: CGFloat) -> CGFloat {
            0.5 + 0.5*sin(phase*1.41 + 5.184*CGFloat(i)+salt)
        }
        func lance(_ root:CGPoint, _ theta:CGFloat, _ length:CGFloat, _ width:CGFloat,
                   _ waist:CGFloat, _ twist:CGFloat) -> Lance {
            let dx=cos(theta),dy=sin(theta)
            func mark(_ d:CGFloat, _ lateral:CGFloat) -> CGPoint {
                CGPoint(x:root.x+dx*d-dy*lateral,y:root.y+dy*d+dx*lateral)
            }
            return Lance(foot:root, left:mark(waist*length,width),tip:mark(length,width*twist),
                         right:mark(length*waist*0.87,-width*0.82),spine:mark(length*0.52,0))
        }
        let count = quiet ? 4 : crowded ? 5 : style == .reactor ? 10 : style == .rocket ? 8 : style == .electric ? 6 : 7
        // Burn in lobes, then tear open from the inside. The lobe angles
        // stay constant as the pressure front expands. No per-frame RNG.
        let thermal = style == .reactor || style == .shell || style == .grenade || style == .rocket || style == .mine
        var volumes = [Pocket]()
        if thermal && !quiet {
            let lobes = crowded ? 3 : style == .reactor ? 8 : style == .grenade ? 6 : 5
            volumes.reserveCapacity(lobes)
            for i in 0..<lobes {
                let lag = i == 0 ? 0 : sample(i,2.1) * 0.11
                let t = (q - lag) / (0.74 + 0.2 * sample(i,0.61))
                guard t > 0, t < 1 else { continue }
                let a = (style == .shell ? axis : phase) + (CGFloat(i) + 0.19 * sample(i,1.1)) * (2 * .pi / CGFloat(lobes))
                let dx = cos(a), dy = sin(a)
                let band = sin(t * .pi)
                let expansion = 1 - (1 - t) * (1 - t)
                let size = primary * (0.79 + 0.44 * sample(i,0.91))
                // Oblique shells punch through. Mines lift fragments. A
                // grenade rolls out low, a rocket leaves a climbing plume.
                let reach = style == .shell ? 0.77 + 0.57 * pow(max(0,cos(a-axis)),2) : 1
                let span = size * reach * (0.23 + expansion * 0.82)
                let breadth = size * min(1,t * 7) * (0.19 + 0.23 * band) * (1 - t * t)
                let height = style == .grenade ? 0.66 : style == .mine ? 1.15 : 0.94
                let lift: CGFloat = style == .reactor ? 0.52 : style == .mine ? 0.73 : style == .rocket ? 0.57 : style == .shell ? 0.3 : 0.22
                let up = size * t * lift
                let tear = t * t
                func plane(_ r: CGFloat, _ side: CGFloat) -> CGPoint {
                    let along = span * (r + (1 - r) * tear)
                    let cross = breadth * side
                    return CGPoint(x: pivot.x + dx * along - dy * cross,
                                   y: pivot.y + (dy * along + dx * cross) * height + up)
                }
                volumes.append(Pocket(foot: plane(0,0), heel: plane(0.35,0.89),
                                      left: plane(0.77,0.75), crest: plane(1,0.14),
                                      right: plane(0.81,-0.51), toe: plane(0.48,-0.84),
                                      ridge: plane(0.58,0.04)))
            }
        }
        pockets = volumes
        var blades=[Lance]()
        blades.reserveCapacity(count)
        let falloff: CGFloat = thermal ? 1.78 : 1.15
        let ignition = quiet ? 0.37 : min(1,0.43+q*5.2)*max(0,1-q*falloff)
        for index in 0..<count where ignition>0 {
            let t=CGFloat(index)/CGFloat(count)
            let phaseShift = style == .shell ? axis : phase
            let a = phaseShift + 2 * .pi*t + (quiet ? 0 : (sample(index,1.3)-0.5)*0.45)
            let k = 0.59+0.55*sample(index,0.2)
            let f = cos(a-axis)
            let elongated: CGFloat = style == .shell ? 0.53+0.88*abs(f*f) : 1
            let extent = primary * ignition * k * elongated * (thermal ? 1.21 : 1)
            let width=primary*ignition*(style == .electric ? 0.094:0.19)*(0.72+sample(index,1.7)*0.48)
            blades.append(lance(pivot,a,extent,width,0.38,0.39-sample(index,4)))
        }
        petals=blades
        guard !quiet else { fragments=[]; return }
        var shards=[Lance]()
        let pieces = crowded ? 3 : style == .reactor ? 15 : style == .breakdown ? 5 : style == .rocket ? 4 : 9
        shards.reserveCapacity(pieces)
        for index in 0..<pieces {
            let delay=0.105*sample(index,7.3)
            let t = (q-delay)/(1-delay)
            guard t>0 && t<1 else { continue }
            let fan = (CGFloat(index)+0.4*sample(index,1.1))/CGFloat(pieces)
            let angle = style == .shell ? bearing+4.3*(fan-0.5) : phase+fan*2 * .pi
            let flight = min(r,1.95*primary)*(0.55+0.46*sample(index,0.4))
            let up: CGFloat = style == .mine ? 0.58 : 0.35
            let height = flight*up*(0.36+0.6*sample(index,2.1))
            func ballistic(_ age:CGFloat)->CGPoint {
                let d = flight * (1-(1-age)*(1-age))
                let z = height*4*age*(1-age)
                return CGPoint(x:x+cos(angle)*d,y:y+sin(angle)*d*g+z)
            }
            let end = ballistic(t)
            let root = ballistic(max(0,t-0.23*(1-t)))
            let heading = atan2(end.y-root.y,end.x-root.x)
            let length = hypot(end.x-root.x,end.y-root.y)
            let w = min(2,primary*(style == .breakdown ? 0.114 : 0.062))*(1-0.67*t)
            shards.append(lance(root,heading,length,w,0.76,0))
        }
        fragments=shards
    }
}

/// A reactor overload is sampled on the scene clock. The same timing drives
/// the castings, charge arcs, pressure wave and the end-of-battle hold.
public struct ReactorBreak: Sendable, Equatable {
    public enum Fuel: Sendable, Equatable {
        case combustion, frost, induction
    }

    public static let lifetime: Double = 1.24
    public static let hold: Double = 1.04
    public let fuel: Fuel
    public let delay: Double
    public let radius: CGFloat

    public init(source: BossBreakPresentation, radius: CGFloat, cryo: Bool) {
        switch source.boss {
        case .twins: fuel = source.parentID == nil ? .combustion : .frost
        case .hammer, .arachna: fuel = cryo ? .frost : .combustion
        case .sluice: fuel = .frost
        case .reaper, .warden, .core: fuel = .induction
        default: fuel = .combustion
        }
        // The second body follows the same lethal hit by four display frames.
        delay = source.boss == .twins && source.parentID != nil ? 1.0/15 : 0
        self.radius = radius.isFinite ? min(63, max(24, radius)) : 35
    }

    public struct Frame: Equatable, Sendable {
        public let charge: CGFloat
        public let burn: CGFloat
        public let shock: CGFloat
        public let ejection: CGFloat
        public let echo: CGFloat
        public let arc: CGFloat
        public let fade: CGFloat
    }

    public func sample(at age: Double) -> Frame {
        let local = (age.isFinite ? age : Self.lifetime) - delay
        func ramp(_ first: Double, _ length: Double) -> CGFloat {
            CGFloat(max(0, min(1, (local-first)/length)))
        }
        let charge = ramp(0, 0.083) * (1-ramp(0.083, 0.21))
        let wave = ramp(0.096, 0.53)
        return Frame(charge: charge, burn: ramp(0.083, 0.52),
                     shock: 1 - (1-wave)*(1-wave)*(1-wave),
                     ejection: ramp(0.066, 0.99), echo: ramp(0.232, 0.44),
                     arc: ramp(0, fuel == .induction ? 0.48 : 0.32),
                     fade: 1-ramp(0.56, 0.47))
    }
}
