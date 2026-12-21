import Foundation

/// A reaction reads first at the damaged machine and then travels along the
/// actual transfers or the footprint of the blast. No second target search,
/// emitter history or frame-count timer. Positions are projected once.
public struct StatusPulseArt: Sendable {
    public struct Link: Sendable {
        public let trace: DischargeArt
        public let target: CGPoint
        public let damage: Bool
    }

    public struct Flake: Equatable, Sendable {
        public let root, left, tip, right: CGPoint
    }

    public static let lifetime = 0.46
    public let origin: CGPoint
    public let phase, heat, ash: CGFloat
    public let links: [Link]
    public let flakes: [Flake]

    public init(event: StatusReactionPulse, time: Double, floor: CGFloat, quiet: Bool, crowded: Bool) {
        let age = time - event.impactTime
        let lift = CGFloat(6)
        func project(_ p: Vector2) -> CGPoint {
            CGPoint(x: p.x, y: CGFloat(p.y)*floor + lift)
        }
        let center = project(event.origin)
        origin = center
        guard age.isFinite, age >= 0, age < Self.lifetime else {
            phase = 1
            heat = 0
            ash = 0
            links = []
            flakes = []
            return
        }
        let kind = event.reaction
        let t = CGFloat(age/Self.lifetime)
        phase = t
        heat = (quiet ? 0.48 : 1) * (1-t)*(1-t)
        ash = (quiet ? 0.53 : 1) * min(1, (1-t)*2.35)
        let offset = CGFloat(event.id % 127)*2.3999632297
        let radius = max(8, min(155, CGFloat(event.radius)))
        var paths = [Link]()
        if kind == .superconductor || kind == .plasma || kind == .short {
            let chain = kind == .superconductor
            let surge = kind == .short
            let count = chain ? 5 : 4
            var start = center
            func join(_ end: CGPoint, _ i: Int, delay: Double, transfer: Bool) {
                let fraction = (age-delay)/(transfer ? 0.255 : 0.205)
                guard fraction>=0, fraction<1 else { return }
                let trace = DischargeArt(start:start, end:end, seed:event.id &+ i &* 103,
                                         progress:CGFloat(fraction), strength:transfer ? 0.98 : 0.67,
                                         quiet:quiet, crowded:crowded || surge)
                if !trace.conductor.isEmpty { paths.append(.init(trace:trace,target:end,damage:transfer)) }
            }
            // Plasma fans out at once. Cold runs in order from one target
            // to the next, conserving the endpoint even at 30 Hz.
            for (i,p) in event.targetPoints.prefix(count).enumerated() {
                let end = project(p)
                join(end,i,delay: chain && !quiet ? 0.043*Double(i) : 0,transfer:true)
                if chain { start=end }
            }
            if surge && !quiet {
                // Short surface sparks have no hit flare at the extremity.
                for i in 0..<(crowded ? 3 : 5) {
                    let a = offset + CGFloat(i)*2.3999632297
                    let r = radius*(0.39 + 0.38*min(1, t*3.1))
                    join(CGPoint(x:center.x+r*cos(a), y:center.y+r*floor*sin(a)-lift),
                         7+i,delay:0.018*Double(i%3),transfer:false)
                }
            }
        }
        links = paths
        guard !quiet else { flakes=[]; return }
        let ice = kind == .brittle || kind == .thermo || kind == .superconductor
        let spray = kind == .thermite || kind == .plasma
        let count = (kind == .brittle ? 13 : kind == .thermo ? 11 : spray ? 8 : 5)
        let n = crowded ? max(3,count/2) : count
        var fragments = [Flake]()
        fragments.reserveCapacity(n)
        for i in 0..<n {
            let angle = offset + CGFloat(i)*2.3999632297
            let noise = 0.5+0.5*sin(7.46*angle)
            let progress = (t-0.085*noise)/(1-0.085*noise)
            guard progress>0 else { continue }
            let travel = progress*(2-progress)
            let reach = min(radius, kind == .plasma || kind == .superconductor ? 30 : 83)
            let distance = (ice ? 7 : 3) + reach*(0.48+0.46*noise)*travel
            let arc = 4*progress*(1-progress)
            let height = (spray ? 24 : ice ? 12 : 5)*(0.47+noise*0.53)*arc
            let x = center.x + cos(angle)*distance
            let y = center.y + sin(angle)*distance*floor + height - lift*progress
            let twist = spray ? atan2(sin(angle)*floor + (1-2*progress)*2,cos(angle))
                              : angle + 1.28*progress*(noise-0.5)
            let breadth:CGFloat = kind == .brittle ? 3.60 : kind == .thermo ? 3.27 : ice ? 2.45 : spray ? 1.88 : 1.5
            let width = breadth*(1-progress*0.67)*(0.79+noise*0.49)
            let span = width * (spray ? 4.2 : ice ? 3.27 : 2.85)
            let dx=cos(twist), dy=sin(twist)
            fragments.append(.init(
                root: CGPoint(x:x-dx*span*0.83,y:y-dy*span*0.83),
                left: CGPoint(x:x-dy*width,y:y+dx*width),
                tip: CGPoint(x:x+dx*span,y:y+dy*span),
                right: CGPoint(x:x+dy*width*0.70-dx*span*0.15,y:y-dx*width*0.70-dy*span*0.15)))
        }
        flakes=fragments
    }
}
