import Foundation

/// Reads and writes the web Workshop's `build` fragment. The fragment describes a fit, not a local library entry.
public enum WorkshopBlueprintExchange {
    public static let maxInputBytes = 24_000

    public enum ImportError: LocalizedError, Equatable {
        case oversized, unreadable, unsupportedPart, unsupportedWeapon, duplicateWeapon

        public var errorDescription: String? {
            switch self {
            case .oversized: "Код сборки слишком длинный."
            case .unreadable: "Не удалось прочитать чертёж. Проверьте, что ссылка или код вставлены целиком."
            case .unsupportedPart: "В чертеже есть несовместимая деталь шасси."
            case .unsupportedWeapon: "В чертеже есть орудие, исполнение или крепление, недоступное на iOS."
            case .duplicateWeapon: "В чертеже повторяется орудие."
            }
        }
    }

    public static func code(robot: RobotID, loadout: RobotLoadout, chassis: ChassisBuild) throws -> String {
        let appearance = chassis.forWorkshop().formAppearance
        let wire = WebBuild(
            base: robot,
            parts: Dictionary(uniqueKeysWithValues: chassis.modules.map { ($0.part.rawValue, WebPart($0)) }),
            slots: Dictionary(uniqueKeysWithValues: MountSlot.allCases.map { ($0.rawValue, loadout[$0].map(WebWeapon.init)) }),
            family: appearance.family,
            path: appearance.profile,
            hammerDrive: chassis.hammerDrive,
            snakeDrive: chassis.snakeDrive,
            spiderDrive: chassis.spiderDrive,
            mountOrder: loadout.weapons.map(\.slot)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let token = try encoder.encode(wire).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "build=" + token
    }

    public static func decode(_ source: String) throws -> WorkshopBlueprint {
        guard source.utf8.count <= maxInputBytes else { throw ImportError.oversized }
        let input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = try input.first == "{" ? Data(input.utf8) : decodeToken(input)
        guard let wire = try? JSONDecoder().decode(WebBuild.self, from: data) else { throw ImportError.unreadable }

        let modules = try wire.parts.map { key, value in
            guard let part = ChassisPart(rawValue: key) else { throw ImportError.unsupportedPart }
            return try value.fit(part)
        }
        guard !wire.slots.contains(where: { key, value in value != nil && MountSlot(rawValue: key) == nil }) else {
            throw ImportError.unsupportedWeapon
        }
        let occupied = Set(MountSlot.allCases.filter { wire.slots[$0.rawValue, default: nil] != nil })
        if let order = wire.mountOrder, order.count != occupied.count || Set(order) != occupied {
            throw ImportError.unsupportedWeapon
        }
        let weapons = try (wire.mountOrder ?? MountSlot.allCases).compactMap { slot in
            try wire.slots[slot.rawValue, default: nil]?.fit(slot)
        }
        guard let loadout = RobotLoadout(weapons: weapons) else { throw ImportError.duplicateWeapon }
        guard var chassis = ChassisBuild(modules: modules) else { throw ImportError.unsupportedPart }
        chassis.setFormAppearance(.init(family: wire.family, profile: wire.path ?? .a))
        let trophies = [wire.hammerDrive != nil, wire.snakeDrive != nil, wire.spiderDrive != nil]
        guard trophies.filter({ $0 }).count <= 1 else { throw ImportError.unsupportedPart }
        chassis.hammerDrive = wire.hammerDrive
        chassis.snakeDrive = wire.snakeDrive
        chassis.spiderDrive = wire.spiderDrive
        let name = "\(wire.base.data.name) · \(chassis.resolvedFormAppearance.family?.displayName ?? "чертёж")"
        guard let blueprint = WorkshopBlueprint(name: name, robot: wire.base, loadout: loadout, chassis: chassis) else {
            throw ImportError.unreadable
        }
        return blueprint
    }

    private static func decodeToken(_ input: String) throws -> Data {
        let fragment = input.firstIndex(of: "#").map { String(input[input.index(after: $0)...]) } ?? input
        let parameters = URLComponents(string: "?" + fragment)?.queryItems
        let query = URLComponents(string: input)?.queryItems
        let token = parameters?.first { $0.name == "build" }?.value
            ?? query?.first { $0.name == "build" }?.value
            ?? fragment
        var base64 = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: base64), !data.isEmpty else { throw ImportError.unreadable }
        return data
    }

    private struct WebBuild: Codable {
        let base: RobotID
        let parts: [String: WebPart]
        let slots: [String: WebWeapon?]
        let family: ChassisFamily?
        let path: ChassisFormPath?
        let hammerDrive: BossSalvageMount?
        let snakeDrive: SnakeSalvageMount?
        let spiderDrive: SpiderSalvageMount?
        let mountOrder: [MountSlot]?
    }

    private struct WebPart: Codable {
        let rank: Int?
        let branch: ChassisBranchID?
        let variant: String?
        let finish: ChassisFinish?

        init(_ module: ChassisModule) {
            rank = module.rank
            branch = module.branch
            variant = module.variant
            finish = module.finish
        }

        func fit(_ part: ChassisPart) throws -> ChassisModule {
            let rank = rank ?? 0
            let fittedBranch: ChassisBranchID? = rank < ChassisBuild.branchRank ? nil : branch ?? .a
            guard let module = ChassisModule(part: part, rank: rank, branch: fittedBranch, variant: variant, finish: finish) else {
                throw ImportError.unsupportedPart
            }
            return module
        }
    }

    private struct WebWeapon: Codable {
        let id: String
        let stage: Int?
        let level: Int?
        let evolution: EvolutionID?
        let variant: String?

        init(_ fitted: EquippedWeapon) {
            id = fitted.weapon.rawValue
            stage = fitted.stage
            level = fitted.level
            evolution = fitted.evolution
            variant = fitted.variant
        }

        func fit(_ slot: MountSlot) throws -> EquippedWeapon {
            let embeddedEvolution = EvolutionID(rawValue: id)
            let weapon = embeddedEvolution?.definition.weapon ?? WeaponID(rawValue: id) ?? Self.retiredWeapons[id]
            let stage = embeddedEvolution != nil || id == "bladestorm" || id == "bladedance" ? 4 : stage ?? 1
            guard let weapon, (1 ... Armory.workshopPreviewLevels.count).contains(stage) else {
                throw ImportError.unsupportedWeapon
            }
            let evolved = stage == 4 ? embeddedEvolution ?? evolution ?? weapon.evolutions.first : nil
            let level = level ?? Armory.workshopPreviewLevels[stage - 1]
            guard let fitted = EquippedWeapon(weapon: weapon, slot: slot, level: level, evolution: evolved, variant: variant),
                  fitted.stage == stage, stage == 4 || evolution == nil else {
                throw ImportError.unsupportedWeapon
            }
            return fitted
        }

        private static let retiredWeapons: [String: WeaponID] = [
            "blade": .saw, "bladestorm": .saw, "glaive": .trigon, "bladedance": .trigon,
        ]
    }
}
