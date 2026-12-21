import Foundation

/// A split shoulder closes around a punching drive. Once released, the
/// point of contact is at the nose of the fist, 13 units ahead of the
/// battle pivot. The motor moves around the elbow and vents behind it.
public struct BreakerDrive: Equatable, Sendable {
    public static let reach = 13.0
    public static let attachedNose = 35.0

    public let phase: BossPoseStage?
    public let progress: Double
    public let fold: Double
    public let preload: Double
    public let charge: Double
    public let extensionLength: Double
    public let exhaust: Double

    /// A cosmetic metal impact at the endpoint of the already swept lane.
    /// No radial hit and no new warning area.
    public struct Contact: Equatable, Sendable {
        public let position: Vector2
        public let fraction: Double
    }
    public internal(set) var contact: Contact?

    public init(phase: BossPoseStage? = nil, progress t: Double = 0, separation: Double = 0) {
        self.phase = phase
        progress = t.isFinite ? min(1,max(0,t)) : 0
        fold = separation.isFinite ? min(1,max(0,separation)) : 0
        var energy = 0.0, kick = 0.0, compression = 0.0
        switch phase {
        case .wind:
            energy = progress*progress
            compression = sin(min(1,progress/0.85)*Double.pi*0.5)
            exhaust = 0
        case .active:
            let spent = min(1,(1-progress)/0.28)
            energy = spent*spent*(3-2*spent)
            let ramp = min(1,progress/0.16)
            kick = ramp*ramp*(3-2*ramp)
            compression = 1-kick
            exhaust = kick*energy
        case .recover,nil:
            exhaust = 0
        }
        charge = energy
        preload = compression*fold
        extensionLength = Self.attachedNose + (Self.reach-Self.attachedNose)*fold
    }

    /// The motor rolls around the elbow while it unlocks. Its counterpart
    /// rolls the other way. No pivot drift during reduced-motion playback.
    public func motorRoll(side: Int, quiet: Bool) -> Double {
        guard !quiet else { return 0 }
        let spin = phase == .active ? sin(.pi*progress) : 0
        return (side < 0 ? -1 : 1)*(0.64*sin(.pi*fold)+0.4*spin)
    }

    public var motorPitch: Double { .pi*0.50*fold }
}
