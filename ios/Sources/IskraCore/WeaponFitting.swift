import Foundation

/// A purely visual interval following an accepted equipment choice. Battle has
/// already installed the payload and journaled the command. No extra ticks,
/// damage, drops, or gameplay input belong to this close-up.
public struct WeaponFitting: Equatable, Sendable {
    public let before: RobotLoadout
    public let after: RobotLoadout
    public let mount: EquippedWeapon
    public let duration: Double
    /// A newly installed copy seats first. Other members of the same
    /// family answer in physical socket order, even after diverging in rank.
    /// This is a presentation cue only. It must not advance a firing cycle.
    public let wakeSequence: [MountSlot]
    /// Stat ranks energize the installed tool without pulling an identical mesh off the arm.
    public let replacesPayload: Bool
    public let quiet: Bool
    public private(set) var progress: Double = 0

    public init?(before: RobotLoadout, after: RobotLoadout, weapon: WeaponID, slot: MountSlot? = nil, quiet: Bool) {
        guard let item = after.resolved(weapon, at: slot),
              before[item.slot].map({ $0.weapon == weapon }) ?? true,
              before.weapons.allSatisfy({ after[$0.slot] != nil }) else { return nil }
        self.init(before: before, after: after, item: item, quiet: quiet, preview: false)
    }

    /// Workshop previews can replace the weapon type, but cannot move or
    /// overwrite a second socket while animating the one selected by the player.
    public static func preview(before: RobotLoadout, after: RobotLoadout, at slot: MountSlot) -> Self? {
        guard let item = after[slot],
              MountSlot.allCases.allSatisfy({ $0 == slot || before[$0] == after[$0] }) else { return nil }
        return Self(before: before, after: after, item: item, quiet: false, preview: true)
    }

    private init?(before: RobotLoadout, after: RobotLoadout, item: EquippedWeapon, quiet: Bool, preview: Bool) {
        let old = before[item.slot]
        guard old != item else { return nil }
        self.before = before
        self.after = after
        self.mount = item
        let matching = before.weapons.filter {
            $0.weapon == item.weapon && $0.slot != item.slot && after[$0.slot] == $0
        }
        wakeSequence = !quiet && old?.weapon != item.weapon && !matching.isEmpty
            ? [item.slot] + matching.map(\.slot) : []
        self.quiet = quiet
        replacesPayload = old?.weapon != item.weapon || old?.stage != item.stage
            || old?.evolution != item.evolution || old?.variant != item.variant
        if preview {
            duration = replacesPayload ? 0.96 : 0.56
        } else {
            duration = quiet ? 0.95 : item.evolution != nil ? 2.45 : replacesPayload ? 2.05 : 1.65
        }
    }

    /// Keep a shoulder rack clear of the top of a small editor viewport.
    /// The frame is back at its inspection size before controls take focus.
    public var previewFraming: Double {
        guard !quiet, replacesPayload else { return 1 }
        let ceiling = mount.slot == .shL || mount.slot == .shR ? 0.21 : 0.14
        return 1 - ceiling * smooth((progress - 0.06) / 0.27) * (1 - smooth((progress - 0.52) / 0.30))
    }

    public mutating func advance(seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        progress = min(1, progress + seconds / duration)
    }

    public var isComplete: Bool { progress >= 1 }
    public var loadout: RobotLoadout { quiet || progress >= 0.39 ? after : before }
    public var focus: Double { quiet ? 1 : smooth(progress / 0.21) * smooth((1 - progress) / 0.17) }
    public var extensionAmount: Double {
        guard !quiet, replacesPayload else { return 0 }
        // Unlatch, park during the mesh swap at 39%, then seat with a single
        // small rebound. A negative displacement would bury the tool in its cuff.
        let release = smooth((progress - 0.18) / 0.17)
        let seat = smooth((progress - 0.46) / 0.11)
        let settle = max(0, min(1, (progress - 0.57) / 0.06))
        return release * (1 - seat) + 0.048 * 16 * settle * settle * (1 - settle) * (1 - settle)
    }

    /// The coupling is open while the replacement is visible on the axis.
    /// The returning part has to be straight before it touches the seat.
    public var alignmentTurn: SIMD4<Double> {
        guard !quiet, replacesPayload else { return .zero }
        let excursion = smooth((progress - 0.21) / 0.15) * (1 - smooth((progress - 0.44) / 0.09))
        let sign: Double = mount.slot == .armL || mount.slot == .shL ? -1 : 1
        switch mount.slot {
        case .armL, .armR:
            // Roll around the tool shaft, never swing the muzzle across the face.
            return SIMD4(sign * 0.05, 1, 0, sign * 0.24 * excursion)
        case .shL, .shR:
            return SIMD4(0, 0, 1, sign * 0.22 * excursion)
        case .back, .chest:
            return SIMD4(0, 1, 0, 0.16 * excursion)
        }
    }

    /// Rebuild the changing device from its contour outward. The old
    /// mesh is gone before a new topology appears. The carrier, vacant
    /// hand, installed neighbours and stat-only changes remain opaque.
    public var materialProgress: Double {
        guard replacesPayload, !quiet, loadout[mount.slot] != nil else { return 1 }
        return progress < 0.39 ? 1 - smooth((progress - 0.284) / 0.106)
                               : smooth((progress - 0.39) / 0.135)
    }

    public var lockProgress: Double { quiet ? 1 : smooth((progress - 0.46) / 0.11) }

    public struct Wake: Equatable, Sendable {
        public let phase: Double
        public let brightness: Double
        public let turn: Double
    }

    /// The new connection lights at the locking click. An answering
    /// sequence finishes while the camera is still holding the close-up.
    public func wake(at slot: MountSlot) -> Wake? {
        guard let index = wakeSequence.firstIndex(of: slot) else { return nil }
        let start = 0.57 + Double(index) * 0.095 / Double(max(1, wakeSequence.count - 1))
        let phase = (progress - start) / 0.16
        guard phase > 0, phase < 1 else { return nil }
        let wave = sin(phase * .pi)
        return Wake(phase: phase, brightness: wave * wave, turn: 2 * .pi * smooth(phase))
    }

    public var guideOpacity: Double {
        guard !quiet else { return 0 }
        return smooth((progress - 0.16) / 0.10) * (1 - smooth((progress - 0.58) / 0.13))
    }
    public var light: Double {
        if quiet { return 0.18 }
        let scanning = smooth((progress - 0.19) / 0.16) * (1 - smooth((progress - 0.43) / 0.15))
        let seated = smooth((progress - 0.51) / 0.06) * (1 - smooth((progress - 0.60) / 0.20))
        return 0.25 * scanning + 0.62 * seated
    }
    /// Wrist mounts share their arm's motion during a dash. Only the tool
    /// should come off the coupling when the player changes equipment.
    public var attachmentKey: String {
        switch mount.slot {
        case .armL, .armR: "tool_" + mount.slot.rawValue
        default: "slot_" + mount.slot.rawValue
        }
    }

    public var offset: SIMD3<Double> {
        let direction: SIMD3<Double> = switch mount.slot {
        // Wrist couplings point forward, splayed by about 0.05 radians.
        // Slide along the tool's shaft, keeping the forearm in its socket.
        case .armL: .init(-0.55, 11, 0)
        case .armR: .init(0.55, 11, 0)
        case .shL: .init(-3, 0, 10)
        case .shR: .init(3, 0, 10)
        case .back: .init(0, -9, 6)
        case .chest: .init(0, 11, 0)
        }
        return direction * extensionAmount
    }

    public func heading(from heading: Double) -> Double {
        let target: Double = switch mount.slot {
        // Open the changing side toward the empty edge of the frame.
        // On the old side view the nearer shoulder covered the visor.
        case .armR: -.pi / 2 - 0.37
        case .armL: -.pi / 2 + 0.37
        case .shR: -.pi / 2 - 0.27
        case .shL: -.pi / 2 + 0.27
        case .back: 0.92
        case .chest: -.pi / 2 + 0.27
        }
        return heading + atan2(sin(target - heading), cos(target - heading)) * focus
    }

    /// Lead the camera gently toward a long payload without changing
    /// the aiming coordinates. Fully centred before returning control.
    public var lateralFocus: Double {
        guard !quiet else { return 0 }
        switch mount.slot {
        case .armL: return 7.6 * focus
        case .armR: return -7.6 * focus
        case .shL: return 3.2 * focus
        case .shR: return -3.2 * focus
        default: return 0
        }
    }

    public func zoom(modelScale: Double, width: Double, height: Double) -> Double {
        let fit = min(3.2, width / (94 * modelScale), height / (96 * modelScale))
        return 1 + max(0, fit - 1) * focus
    }

    private func smooth(_ value: Double) -> Double {
        let x = min(1, max(0, value))
        return x * x * (3 - 2 * x)
    }
}
