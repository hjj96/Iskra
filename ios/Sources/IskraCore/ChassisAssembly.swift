/// A stage of the existing chassis transformation, with an authored and a combat clock.
public struct ChassisAssembly: Identifiable, Equatable, Sendable {
    struct RankChange {
        let part: ChassisPart
        let before: ChassisBuild
        let after: ChassisBuild
    }

    public enum Kind: Equatable, Sendable {
        case module(ChassisPart)
        case form

        var impactRadius: Double {
            switch self {
            case .module: 150
            case .form: 380
            }
        }

        var impactDamage: Double {
            switch self {
            case .module: 25
            case .form: 9999
            }
        }
    }

    public let id: Int
    public let kind: Kind
    public let before: ChassisBuild
    public let after: ChassisBuild
    public let beforeForm: ChassisForm
    public let afterForm: ChassisForm
    public let compact: Bool
    public let montageIndex: Int
    public let montageCount: Int
    public internal(set) var startedAt: Double
    public internal(set) var elapsed: Double = 0
    let discoveryKey: String
    // Prior journals encode input ticks against the shorter repeat clock.
    let extendedRepeat: Bool
    public internal(set) var isFreeReward = false
    public internal(set) var followedByForm = false
    public var isRecipeReveal: Bool {
        kind == .form && beforeForm == afterForm && after.resolvedFormAppearance.family != nil
    }
    public var revealName: String? {
        isRecipeReveal ? after.resolvedFormAppearance.family?.displayName : nil
    }

    public var duration: Double {
        switch kind {
        case .module: compact ? 0.67 : 2.10
        case .form: compact ? 0.86 : 3.10
        }
    }

    public var commitTime: Double {
        switch kind {
        case .module: compact ? 0.475 : 1.52
        case .form: compact ? 0.47 : 1.60
        }
    }

    public var hasCommitted: Bool { elapsed >= commitTime }
    public var displayChassis: ChassisBuild { hasCommitted ? after : before }
    public var displayForm: ChassisForm { hasCommitted ? afterForm : beforeForm }

    public func playbackRate(reducesMotion: Bool) -> Double {
        let montageRate = montageCount > 1 && duration > 1 ? 1.18 : 1
        if reducesMotion { return max(montageRate, duration / 0.72) }
        // Keep authored timing, seating and impact in phase. Multi-item trophies
        // share a single camera move so they retain their original pacing.
        if compact && extendedRepeat && montageCount == 1 {
            return kind == .form ? 0.48 : 0.40
        }
        return montageRate
    }

    /// Keep a single continuous close-up across a rank and its form change.
    /// The new module stays in view after the impact before the camera releases.
    public func closeUpFocus(at elapsed: Double, reducesMotion: Bool) -> Double {
        if reducesMotion { return 1 }
        let progress = max(0, min(1, elapsed / duration))
        let continued = montageIndex > 1 || kind == .form
        let follows = followedByForm || montageIndex < montageCount || (kind != .form && before.form != after.form)
        func smooth(_ value: Double) -> Double {
            let t = max(0, min(1, value))
            return t * t * (3 - 2 * t)
        }
        let enter = continued ? 1 : smooth(progress / 0.20)
        let leave = follows ? 1 : smooth((1 - progress) / 0.16)
        return enter * leave
    }

    /// Visual timing for a single physical module. The old part pauses at
    /// full extension before its replacement appears, then the part straightens
    /// and seats on the authoritative commit. No additional simulation ticks.
    public struct ModuleMotion: Equatable, Sendable {
        public let showsReplacement: Bool
        public let separation: Double
        public let turn: Double
        public let lockProgress: Double
    }

    public var releaseTime: Double { compact ? 0.12 : 0.42 }

    public func moduleMotion(at elapsed: Double) -> ModuleMotion {
        let q = (elapsed - releaseTime) / (commitTime - releaseTime)
        func smooth(_ value: Double) -> Double {
            let t = max(0, min(1, value))
            return t * t * (3 - 2 * t)
        }
        let release = smooth(q / 0.38)
        let seat = smooth((q - 0.60) / 0.40)
        let turn = smooth(q / 0.40) * (1 - smooth((q - 0.54) / 0.34))
        let settle = max(0, min(1, (elapsed - commitTime) / (compact ? 0.052 : 0.13)))
        // Rebound toward the outside only, under one model point at full travel.
        let rebound = 0.045 * 16 * settle * settle * (1 - settle) * (1 - settle)
        return ModuleMotion(showsReplacement: q >= 0.5, separation: release * (1 - seat) + rebound,
                            turn: turn, lockProgress: seat)
    }

    /// Dimensions in unzoomed world points after reserving the HUD. A larger
    /// form, a split pose and an extended arm need room inside the same shot.
    public func closeUpZoom(robot: RobotID, viewportWidth: Double, viewportHeight: Double) -> Double {
        let scale = ChassisGait.modelScale(robot: robot, formScale: max(before.form.scale, after.form.scale))
        let wide = kind == .module(.arms) || kind == .form || montageCount > 1 || before.form != after.form
        let horizontalFit = viewportWidth / ((wide ? 94 : 84) * scale)
        let verticalFit = viewportHeight / (105 * scale)
        return max(1, min(3.25, horizontalFit, verticalFit))
    }

    static func moduleKey(_ module: ChassisModule) -> String {
        let branch = module.rank >= ChassisBuild.branchRank ? module.branch?.rawValue ?? "-" : "-"
        return "part/\(module.part.rawValue)/\(branch)/\(module.rank)"
    }

    static func formKey(_ build: ChassisBuild, robot: RobotID) -> String {
        let appearance = build.resolvedFormAppearance
        return "form/\(robot.rawValue)/\(appearance.family?.rawValue ?? "-")/\(appearance.profile.rawValue)/\(build.form.rawValue)"
    }
}

public struct ChassisAssemblyCommit: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: ChassisAssembly.Kind
    public let position: Vector2
    public let visualTime: Double
    public let compact: Bool
    public let radius: Double
}
