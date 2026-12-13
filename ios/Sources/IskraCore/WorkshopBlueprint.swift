import Foundation

public struct WorkshopBlueprint: Codable, Equatable, Identifiable, Sendable {
    public static let maxNameLength = 64

    public let id: UUID
    public let name: String
    public let robot: RobotID
    public let loadout: RobotLoadout
    public let chassis: ChassisBuild

    public init?(id: UUID = UUID(), name: String, robot: RobotID = .iskra, loadout: RobotLoadout, chassis: ChassisBuild) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = String(trimmed.prefix(Self.maxNameLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        self.id = id
        self.name = normalized
        self.robot = robot
        self.loadout = loadout
        self.chassis = chassis
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let id = try values.decode(UUID.self, forKey: .id)
        let name = try values.decode(String.self, forKey: .name)
        let robot = (try? values.decode(RobotID.self, forKey: .robot)) ?? .iskra
        let loadout = try values.decode(RobotLoadout.self, forKey: .loadout)
        let chassis = try values.decode(ChassisBuild.self, forKey: .chassis)
        guard let blueprint = Self(id: id, name: name, robot: robot, loadout: loadout, chassis: chassis) else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: values, debugDescription: "Empty blueprint name")
        }
        self = blueprint
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, robot, loadout, chassis
    }
}

/// A named-save candidate frozen when a player opens the campaign save sheet.
public struct WorkshopRunBuild: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let robot: RobotID
    public let loadout: RobotLoadout
    public let chassis: ChassisBuild

    public init(id: UUID = UUID(), build: LastCombatBuild) {
        self.id = id
        self.robot = build.robot
        self.loadout = build.loadout
        self.chassis = build.chassis
    }

    public init?(id: UUID = UUID(), snapshot: BattleSnapshot, robot: RobotID, isCampaign: Bool) {
        let activeRobot = snapshot.result?.robot ?? robot
        guard isCampaign || snapshot.supplementalExpedition != nil,
              !snapshot.isPractice, activeRobot.data.isImplemented, snapshot.operation == nil,
              let loadout = snapshot.loadout, var chassis = snapshot.chassis else { return nil }
        // The Workshop treats an automatic campaign appearance as a legacy base
        // look. Freeze the appearance the player actually sees before importing it.
        chassis.setFormAppearance(chassis.resolvedFormAppearance)
        self.id = id
        self.robot = activeRobot
        self.loadout = loadout
        self.chassis = chassis
    }

    public var suggestedName: String {
        "\(robot.data.name) · \(chassis.formAppearance.family?.displayName ?? "сборка")"
    }

    public func named(_ name: String) -> WorkshopBlueprint? {
        WorkshopBlueprint(id: id, name: name, robot: robot, loadout: loadout, chassis: chassis)
    }
}
