import Foundation

public enum EnemyCombatStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case burn, chill, frost, frozen, corrode, shock
}

public enum StatusReaction: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case thermo, plasma, thermite, brittle, short
    case superconductor = "super"

    public static let allCases: [Self] = [.thermo, .plasma, .thermite, .superconductor, .brittle, .short]

    public var id: String { rawValue }
    public var discoveryKey: String { "reaction.\(rawValue)" }

    public init?(discoveryKey: String) {
        guard discoveryKey.hasPrefix("reaction.") else { return nil }
        self.init(rawValue: String(discoveryKey.dropFirst("reaction.".count)))
    }

    public var displayName: String {
        switch self {
        case .thermo: "Термошок"
        case .plasma: "Плазменный пробой"
        case .thermite: "Термит"
        case .superconductor: "Сверхпроводник"
        case .brittle: "Хрупкость"
        case .short: "Короткое замыкание"
        }
    }

    public var colorHex: String {
        switch self {
        case .thermo: "#ffd36b"
        case .plasma: "#ff9a5a"
        case .thermite: "#ffe08a"
        case .superconductor: "#9ff0ff"
        case .brittle: "#c8ffd8"
        case .short: "#c9a6ff"
        }
    }

    public var statuses: [EnemyCombatStatus] {
        switch self {
        case .thermo: [.burn, .chill]
        case .plasma: [.burn, .shock]
        case .thermite: [.burn, .corrode]
        case .superconductor: [.chill, .shock]
        case .brittle: [.chill, .corrode]
        case .short: [.shock, .corrode]
        }
    }

    public var summary: String {
        switch self {
        case .thermo:
            "Подожгите замороженную машину (боссу хватит холода) — взрыв льда и пламени: огромный урон по цели и осколки вокруг."
        case .plasma:
            "Шок по горящей машине: пламя прыгает по молниям на четыре соседние и поджигает их."
        case .thermite:
            "Огонь по разъеденной броне: термитная вспышка и лужа расплава, которая жжёт и разъедает."
        case .superconductor:
            "Шок по охлаждённой машине: ледяная молния бежит по пяти целям и быстро их замораживает."
        case .brittle:
            "Разъеденная машина замерзает и раскалывается: тяжёлый урон и ледяные осколки вокруг."
        case .short:
            "Шок по разъеденной машине: электрический взрыв по площади."
        }
    }
}

public struct StatusReactionPulse: Identifiable, Equatable, Sendable {
    public let id: Int
    public let reaction: StatusReaction
    public let origin: Vector2
    public let targetPoints: [Vector2]
    public let radius: Double
    public let impactTime: Double
    public let duration: Double
    public let showsCaption: Bool
    public let poolRadius: Double?
    public let poolDuration: Double?
}
