import Foundation

/// All measurements are in rig units. A barrel stows against the elbow,
/// then reaches the gameplay socket before the danger interval. Recoil
/// works through a sliding jacket and the hips, never through that socket.
public struct DuelWeaponAction: Equatable, Sendable {
    public let pitch: Double
    public let slide: Double
    public let preload: Double
    public let pressure: Double
    public let heat: Double
    public let recoil: Double
    public let tilt: Double
    public let pulse: Double

    public init(weapon: WorkshopTwinWeapon, stage: BossPoseStage?, progress: Double,
                vent: Double, reduceMotion: Bool) {
        func ease(_ x: Double) -> Double {
            let t = min(1,max(0,x))
            return t*t*(3 - 2*t)
        }
        let t = progress.isFinite ? min(1,max(0,progress)) : 0
        let cool = vent.isFinite ? min(1,max(0,vent)) : 0
        let hot = weapon == .flame
        let loaded: Double
        let pressure: Double
        let tilt: Double
        let recoil: Double
        let beat: Double
        switch stage {
        case .wind:
            loaded = ease((t-0.045)/0.82)
            pressure = ease((t-0.15)/0.85)
            tilt = -0.86 * ease(t/0.53) + 1.40 * ease((t-0.59)/0.41)
            recoil = 0
            beat = ease(t/0.32)*(1-ease((t-0.77)/0.23))*pow(sin(t * 3 * .pi),2)
        case .active:
            loaded = 1
            pressure = 1
            // A short impulse followed by damped recoil. The cryo
            // rails kick once. The twin injectors then pump in sequence.
            let strike = sin(.pi * min(1,t/(hot ? 0.24:0.38)))
            let pulse = pow(sin(.pi * t * (hot ? 4:2)),2)
            beat = (1 - ease((t-0.76)/0.24))*pulse
            recoil = (hot ? 0.79:0.94)*strike + (hot ? 0.24:0.06)*beat
            tilt = 0.54 - recoil*0.78 - ease((t-0.75)/0.25)*0.82
        case nil, .recover:
            loaded = ease((cool-0.10)/0.80)
            pressure = cool
            tilt = -0.28*cool
            recoil = 0
            beat = 0
        }
        let parked = reduceMotion ? 0 : 1 - loaded
        pitch = -(hot ? 0.44:0.33) * parked
        slide = -(hot ? 2.8:3.9) * parked
        preload = 1 - parked
        self.pressure = reduceMotion && stage == .wind ? 0.6 : pressure
        self.heat = max(self.pressure, cool)
        self.recoil = reduceMotion ? 0 : min(1,recoil)
        self.tilt = reduceMotion ? 0 : tilt
        self.pulse = reduceMotion ? 0 : beat
    }
}
