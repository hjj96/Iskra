import Foundation

/// A mechanical pose in model coordinates. All moving parts use the same
/// presentation clock, including when a frame is interpolated or paused.
public struct AssemblyStroke: Sendable, Equatable {
    public enum Target: Sendable, Equatable {
        case tool(MountSlot)
        case module(ChassisPart)
        case form
    }

    public let target: Target
    /// Lift and open the arms before releasing a coupling.
    public let brace: Double
    /// Opposed casing halves slide apart and hinge around the central spine.
    public let panels: Double
    /// The forward section seats independently of the outer casing.
    public let extensionAmount: Double
    /// The assembly absorbs one short impulse when the joint catches.
    public let rebound: Double
    /// Bright travelling contact, sampled by the mounting guide.
    public let spark: Double

    public init(target: Target, phase: Double, swap: Double, lock: Double, size: Double = 1, opens: Bool = true) {
        self.target = target
        let t = Self.clamp(phase)
        let gain = Self.clamp(size)
        func rise(_ start: Double, _ end: Double) -> Double {
            let f = Self.clamp((t - start) / max(0.001, end - start))
            return f * f * (3 - 2 * f)
        }
        let gap = max(0.055, lock - swap)
        let press = rise(swap * 0.17, swap * 0.81)
        let lower = rise(lock + (1-lock)*0.12, lock + (1-lock)*0.88)
        brace = gain * press * (1 - lower)
        if opens {
            let lift = rise(swap * 0.47, swap * 0.94)
            let reach = rise(swap * 0.63, swap)
            panels = gain * lift * (1 - rise(swap + 0.27*gap, lock))
            extensionAmount = gain * reach * (1 - rise(swap, lock - 0.17*gap))
        } else {
            panels = 0
            extensionAmount = 0
        }
        let hit = Self.clamp((t - lock) / min(0.127, max(0.001, (1-lock) * 0.58)))
        rebound = gain * 16 * hit * hit * (1-hit) * (1-hit)
        spark = Self.clamp((t-lock) / min(0.24, max(0.001, 1-lock)))
    }

    public var isMoving: Bool { brace > 0 || panels > 0 || extensionAmount > 0 || rebound > 0 }

    public static func installation(_ fitting: WeaponFitting) -> Self? {
        guard !fitting.quiet else { return nil }
        return Self(target: .tool(fitting.mount.slot), phase: fitting.progress, swap: 0.39, lock: 0.57,
                    size: fitting.replacesPayload ? 1 : 0.37, opens: fitting.replacesPayload)
    }

    public static func chassis(_ stage: ChassisAssembly, elapsed: Double) -> Self {
        let lock = stage.commitTime / stage.duration
        let phase = elapsed / stage.duration
        let size = stage.compact ? 0.58 : 1.0
        switch stage.kind {
        case .module(let part):
            let swap = (stage.releaseTime + stage.commitTime) / (2 * stage.duration)
            return Self(target: .module(part), phase: phase, swap: swap, lock: lock, size: size)
        case .form:
            // While the six assemblies are separated, turn the linkages.
            // Close them in the first part of the return.
            return Self(target: .form, phase: phase, swap: lock, lock: lock + (1-lock)*0.48, size: size)
        }
    }

    public static func showcase(_ transition: Double) -> Self {
        Self(target: .form, phase: transition, swap: 0.43, lock: 0.74, size: 0.87)
    }

    public func opens(_ component: String) -> Bool {
        switch target {
        case .tool(let slot):
            let wrist = slot == .armL || slot == .armR
            return component == (wrist ? "tool_" : "slot_") + slot.rawValue
        case .module(.arms): return component == "slot_armL" || component == "slot_armR"
        case .module(let part): return component == "part_" + part.rawValue
        case .form:
            return component == "part_core" || component == "part_head" || component == "part_legs"
                || component == "part_back" || component == "slot_armL" || component == "slot_armR"
        }
    }

    /// The opposite arm is a counterweight, not a second disassembly.
    public func armLift(left: Bool) -> Double {
        var amount = 0.27
        if case .tool(let slot) = target {
            let same = (left && (slot == .armL || slot == .shL)) || (!left && (slot == .armR || slot == .shR))
            if slot == .armR || slot == .armL { amount = same ? 0.49 : 0.13 }
            else if slot == .shL || slot == .shR { amount = same ? -0.12 : 0.08 }
            else { amount = 0.10 }
        }
        return brace * amount - rebound * 0.092
    }

    public func armSplay(left: Bool) -> Double {
        let side: Double = left ? 1 : -1
        var distance = 0.27
        if case .tool(let slot) = target {
            distance = (slot == .armL || slot == .armR) ? 0.15 : 0.23
        }
        return side * (brace * distance + rebound * 0.025)
    }

    private static func clamp(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
}
