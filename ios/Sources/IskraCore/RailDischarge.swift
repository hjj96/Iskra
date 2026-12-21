import Foundation

/// A rail hit is instantaneous. Its filament stays in the world while
/// the two pressure ridges fly through the already ionised path.
public struct RailDischarge: Sendable, Equatable {
    public struct Ridge: Sendable, Equatable {
        public let position:Double
        public let radius:Double
        public let span:Double
        public let opacity:Double
    }

    public let phase:Double
    public let pulse:Double
    public let glow:Double
    public let core:Double
    public let hush:Bool

    public init(progress:Double, quiet:Bool) {
        let age = progress.isFinite ? min(1,max(0,progress)):1
        phase = age
        let life = 1-age
        pulse = life * life * (quiet ? 0.41:1)
        core = min(1,life*1.51) * (quiet ? 0.88:1)
        glow = min(1,life*1.32)*life*(quiet ? 0.44:1)
        hush = quiet
    }

    public func ridge(_ index:Int, length:Double) -> Ridge? {
        guard !hush,length.isFinite,length>18,(0..<2).contains(index) else { return nil }
        let delay = index == 0 ? 0.0:0.105
        let t=(phase-delay)/0.88
        guard t > 0 && t < 1 else { return nil }
        let p=min(1,t*(1.68-0.68*t))
        let gain=index == 0 ? 1.0:0.68
        let radius=min(0.11*length,8+14*t)*gain
        let size=min(length*p*0.75,radius*1.94)
        return Ridge(position:length*p,radius:radius,span:size,opacity:glow*gain*min(1,t*14,(1-t)*6))
    }
}
