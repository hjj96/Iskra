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
        return reducesMotion ? max(montageRate, duration / 0.72) : montageRate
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
