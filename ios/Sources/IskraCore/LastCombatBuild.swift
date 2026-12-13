/// The mounted build from the most recent settled campaign or expedition run.
public struct LastCombatBuild: Codable, Equatable, Sendable {
    public enum Location: Codable, Equatable, Sendable {
        case campaign(MapID)
        case expedition(SupplementalSectorID)
        case quickSortie

        public var displayName: String {
            switch self {
            case .campaign(let map): map.data.name
            case .expedition(let sector): sector.definition.name
            case .quickSortie: "Быстрая вылазка"
            }
        }

        var canArchive: Bool {
            switch self {
            case .campaign(let map): MapID.campaignCases.contains(map) && map.data.isImplemented
            case .expedition, .quickSortie: true
            }
        }
    }

    public let location: Location
    public let robot: RobotID
    public let loadout: RobotLoadout
    public let chassis: ChassisBuild

    init?(location: Location, robot: RobotID, loadout: RobotLoadout?, chassis: ChassisBuild?) {
        guard location.canArchive, robot.data.isImplemented, let loadout, var chassis else { return nil }
        chassis.setFormAppearance(chassis.resolvedFormAppearance)
        self.location = location
        self.robot = robot
        self.loadout = loadout
        self.chassis = chassis
    }

    public var suggestedName: String {
        "\(robot.data.name) · \(chassis.formAppearance.family?.displayName ?? "сборка")"
    }

    public func named(_ name: String) -> WorkshopBlueprint? {
        WorkshopBlueprint(name: name, robot: robot, loadout: loadout, chassis: chassis)
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let location = try fields.decode(Location.self, forKey: .location)
        let robot = try fields.decode(RobotID.self, forKey: .robot)
        let loadout = try fields.decode(RobotLoadout.self, forKey: .loadout)
        let chassis = try fields.decode(ChassisBuild.self, forKey: .chassis)
        guard let archived = Self(location: location, robot: robot, loadout: loadout, chassis: chassis) else {
            throw DecodingError.dataCorruptedError(forKey: .location, in: fields, debugDescription: "Invalid combat build archive")
        }
        self = archived
    }

    private enum CodingKeys: String, CodingKey {
        case location, robot, loadout, chassis
    }
}
