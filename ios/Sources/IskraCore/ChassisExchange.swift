import Foundation

/// A change of architecture has a single mechanical seam. The outgoing
/// assembly retracts from its outer end. The incoming shoes and rails
/// emerge from the same bearings. This clock is sampled, never integrated.
public struct ChassisExchange: Equatable, Sendable {
    public let part: ChassisPart
    public let incoming: Bool
    public let presence: Double
    public let carriage: Double
    public let travel: Double
    public let tracks: Double
    public let changesDrive: Bool

    public init?(_ stage: ChassisAssembly, elapsed: Double) {
        guard case .module(let part)=stage.kind, elapsed.isFinite else { return nil }
        let old = stage.before[part], new = stage.after[part]
        let q = (elapsed - stage.releaseTime)/(stage.commitTime-stage.releaseTime)
        guard q > 0.045, q < 0.965 else { return nil }
        let change = old.branch != new.branch
        self.init(part:part,change:change,oldTracks:old.branch == .a,newTracks:new.branch == .a,
                  phase:q,compact:stage.compact)
    }

    init(part:ChassisPart, change:Bool, oldTracks:Bool, newTracks:Bool,
         phase:Double, compact:Bool) {
        func ease(_ v:Double) -> Double {
            let t=max(0,min(1,v))
            return t*t*(3-2*t)
        }
        let q = phase.isFinite ? phase:0
        self.part = part
        changesDrive = part == .legs && change
        incoming = q >= 0.5
        // At a rank-only change, retain a glowing line on the original
        // casting. On a branch change the topology may entirely differ.
        let width = change ? (q<0.5 ? 0.29:0.36) : (q<0.5 ? 0.18:0.23)
        let d = min(1,abs(q-0.5)/width)
        let amount = change ? 1.0:0.77
        presence = 1 - amount*(1-d)
        carriage = ease((q-0.105)/0.79)
        travel = (1-ease(d)) * (compact ? 0.82:1) * (change ? 1:0.55)
        tracks = part == .legs
            ? (oldTracks ? 1-ease((q-0.5)/0.41):newTracks ? ease((q-0.09)/0.41):0)
            : 0
    }

    /// The five strata are the socket, bearing, piston, shoe and latch.
    /// No complete rigid body is visible without its inner neighbour.
    public func reveal(_ layer:Int) -> Double {
        let delay = 0.117 * Double(max(0,min(4,layer)))
        let t = min(1,max(0,(presence-delay)/0.53))
        return t*t*(3-2*t)
    }

    /// Assembly strokes never light the outlet of a detached engine.
    public var ignition: Double {
        guard part == .legs else { return 1 }
        let q = max(0,min(1,(presence-0.79)/0.21))
        return q*q*(3-2*q)
    }
}

/// A whole machine is built out from the rotor. Use one continuous dial in
/// both directions so a hand-off never crossfades complete robot silhouettes.
public struct RigAssembly: Sendable, Equatable {
    public static let swap = 0.43
    public static let unveiling = 1.16
    public let phase: Double
    public let incoming: Bool
    public let extent: Double
    public let focus: Double
    public let chassis: ChassisExchange
    public let drive: ChassisExchange

    /// A manual selection starts with the visible hub of the requested rig.
    public static func arrival(at seconds: Double, quiet: Bool) -> Self? {
        guard !quiet, seconds.isFinite, seconds >= 0, seconds < unveiling else { return nil }
        return Self(phase: swap + (1-swap)*seconds/unveiling)
    }

    public init?(phase: Double) {
        guard phase.isFinite, phase > 0, phase < 1 else { return nil }
        self.phase = phase
        incoming = phase >= Self.swap
        let travel = incoming ? (phase-Self.swap) / 0.48 : (Self.swap-phase) / 0.35
        let x = min(1, max(0, travel))
        extent = x
        // Leave the rotor alone in close-up. The crossmember can be
        // four times wider and needs to arrive after the lens pulls out.
        let d = min(1, x / 0.27)
        focus = 1 - d*d*(3-2*d)

        func part(_ id: ChassisPart, at value: Double) -> ChassisExchange {
            ChassisExchange(part: id, change: true, oldTracks: false, newTracks: false,
                            phase: 0.5 + (phase >= Self.swap ? 0.36 : -0.29) * value, compact: true)
        }
        chassis = part(.core, at: Self.amount(x, 0.14, 0.57))
        drive = part(.legs, at: Self.amount(x, 0.19, 0.72))
    }

    private static func amount(_ value: Double, _ start: Double, _ end: Double) -> Double {
        min(1, max(0, (value-start)/(end-start)))
    }

    /// The intake is never detached. Install the surrounding shell,
    /// legs and shoulder joints, then the outer tools. Reverse on release.
    public func material(_ key: String) -> Double {
        switch key {
        case "part_core", "part_trim": return chassis.presence
        case "part_legs": return drive.presence
        case "part_back": return Self.amount(extent, 0.23, 0.64)
        case "slot_armL", "slot_armR": return Self.amount(extent, 0.29, 0.77)
        case "part_head": return Self.amount(extent, 0.32, 0.79)
        case "slot_back", "slot_chest": return Self.amount(extent, 0.41, 0.83)
        case "tool_armL", "tool_armR": return Self.amount(extent, 0.55, 0.96)
        case "slot_shL", "slot_shR": return Self.amount(extent, 0.63, 1)
        default: return Self.amount(extent, 0.17, 0.73)
        }
    }

    /// Keep a common centre while the support height and deck width change.
    /// No camera integration or look-ahead is needed on scrubbing and resume.
    public func framing(canvas: CGSize, origin: CGPoint, scale: CGFloat,
                        hub: CGPoint, rim: CGPoint) -> (origin: CGPoint, scale: CGFloat) {
        let span = hypot(rim.x-hub.x, rim.y-hub.y)
        guard span > 0.01, span.isFinite, scale > 0, canvas.width > 0, canvas.height > 0 else {
            return (origin, scale)
        }
        let limit = min(canvas.width,canvas.height)
        let target = min(scale*3.2, limit*0.075 / span)
        let f = CGFloat(focus)
        let zoom = scale+(target-scale)*f
        let offset = CGPoint(x:canvas.width/2-hub.x*zoom, y:canvas.height/2-hub.y*zoom)
        return (CGPoint(x:origin.x+(offset.x-origin.x)*f, y:origin.y+(offset.y-origin.y)*f), zoom)
    }
}
