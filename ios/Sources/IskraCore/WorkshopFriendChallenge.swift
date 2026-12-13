import Foundation

/// A friendly, self-contained result and the exact robot used to set it.
public struct WorkshopFriendChallenge: Equatable, Sendable {
    public static let scenario = WorkshopPracticeScenario.boss
    // Bump when the scenario, combat rules or permitted changes invalidate old times.
    public static let rulesVersion = 1
    public static let maxInputBytes = 24_000
    static let bossHealthScale = 3.0

    public enum Outcome: Equatable, Sendable {
        case faster, tied, slower, unfinished
    }

    public enum ImportError: LocalizedError, Equatable {
        case oversized, unreadable, unsupportedRules, incompatibleBuild

        public var errorDescription: String? {
            switch self {
            case .oversized: "Код вызова слишком длинный."
            case .unreadable: "Не удалось открыть вызов. Вставьте код целиком."
            case .unsupportedRules: "Этот вызов создан для другой версии правил."
            case .incompatibleBuild: "В сборке вызова есть недоступная деталь."
            }
        }
    }

    public let build: WorkshopBlueprint
    private let hundredths: Int
    public var time: Double { Double(hundredths) / 100 }

    public init?(build: WorkshopBlueprint, result: BattleResult) {
        guard build.robot.data.isImplemented, let metrics = Self.metrics(for: build.robot, in: result),
              metrics.outcome == .complete, result.isVictory,
              let time = Self.score(metrics.seconds), time > 0 else { return nil }
        self.init(build: build, hundredths: time)
    }

    private init(build: WorkshopBlueprint, hundredths: Int) {
        self.build = build
        self.hundredths = hundredths
    }

    public static func == (left: Self, right: Self) -> Bool {
        left.hundredths == right.hundredths && left.build.name == right.build.name
            && left.build.robot == right.build.robot && left.build.loadout == right.build.loadout
            && left.build.chassis.forWorkshop() == right.build.chassis.forWorkshop()
    }

    /// An incompatible chassis, rank, rarity or slot arrangement returns nil.
    public func changeCount(in candidate: WorkshopBlueprint) -> Int? {
        guard candidate.robot == build.robot,
              candidate.loadout.weapons.map(\.slot) == build.loadout.weapons.map(\.slot) else { return nil }
        let original = build.chassis.forWorkshop()
        var restored = candidate.chassis.forWorkshop()
        var changes = 0
        for part in ChassisPart.allCases where restored[part] != original[part] {
            let old = original[part], new = restored[part]
            guard old.rank == new.rank,
                  (old.edition?.rarity ?? .standard) == (new.edition?.rarity ?? .standard) else { return nil }
            changes += 1
            restored.fit(old)
        }
        // The hull appearance and boss trophies also belong to the starting fit.
        guard restored == original else { return nil }
        for (old, new) in zip(build.loadout.weapons, candidate.loadout.weapons) where old != new {
            guard old.level == new.level, (old.evolution == nil) == (new.evolution == nil),
                  (old.variantDefinition?.rarity ?? .standard) == (new.variantDefinition?.rarity ?? .standard) else { return nil }
            changes += 1
        }
        return changes
    }

    public func weaponReplacements(in slot: MountSlot) -> [EquippedWeapon] {
        guard let original = build.loadout[slot] else { return [] }
        let rarity = original.variantDefinition?.rarity ?? .standard
        return WeaponID.allCases.filter { weapon in
            weapon.canMount(in: slot) && (weapon == original.weapon || build.loadout[weapon] == nil)
        }.flatMap { weapon -> [EquippedWeapon] in
            let evolutions: [EvolutionID?] = original.evolution == nil ? [nil] : weapon.evolutions.map(Optional.some)
            let variants: [String?] = rarity == .standard ? [nil] : weapon.variants.filter { $0.rarity == rarity }.map { $0.id }
            return evolutions.flatMap { evolution in
                variants.compactMap { variant in
                    EquippedWeapon(weapon: weapon, slot: slot, level: original.level, evolution: evolution, variant: variant)
                }
            }.filter { $0 != original }
        }
    }

    public func chassisReplacements(for part: ChassisPart) -> [ChassisModule] {
        let original = build.chassis[part]
        guard original.rank >= ChassisBuild.branchRank else { return [] }
        let rarity = original.edition?.rarity ?? .standard
        return part.chassisDefinition.activeBranches.flatMap { branch -> [ChassisModule] in
            let variants: [String?] = rarity == .standard ? [nil] : branch.variants.filter { $0.rarity == rarity }.map { $0.id }
            return variants.compactMap { variant in
                ChassisModule(part: part, rank: original.rank, branch: branch.id, variant: variant, finish: original.finish)
            }.filter { $0 != original }
        }
    }

    public func replacing(weapon: EquippedWeapon) -> WorkshopBlueprint? {
        guard weaponReplacements(in: weapon.slot).contains(weapon),
              let loadout = RobotLoadout(weapons: build.loadout.weapons.map { $0.slot == weapon.slot ? weapon : $0 }) else { return nil }
        return WorkshopBlueprint(name: build.name, robot: build.robot, loadout: loadout, chassis: build.chassis)
    }

    public func replacing(module: ChassisModule) -> WorkshopBlueprint? {
        guard chassisReplacements(for: module.part).contains(module) else { return nil }
        var chassis = build.chassis
        chassis.fit(module)
        return WorkshopBlueprint(name: build.name, robot: build.robot, loadout: build.loadout, chassis: chassis)
    }

    public func outcome(for candidate: WorkshopBlueprint, result: BattleResult) -> Outcome? {
        guard let changes = changeCount(in: candidate), changes <= 1,
              let metrics = Self.metrics(for: candidate.robot, in: result), let score = Self.score(metrics.seconds) else { return nil }
        guard metrics.outcome == .complete, result.isVictory else { return .unfinished }
        guard score > 0 else { return nil }
        if score < hundredths { return .faster }
        return score == hundredths ? .tied : .slower
    }

    public func code() throws -> String {
        let fit = try WorkshopBlueprintExchange.code(robot: build.robot, loadout: build.loadout, chassis: build.chassis)
        let payload = Payload(version: Self.rulesVersion, hundredths: hundredths, name: build.name, fit: fit)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let token = try encoder.encode(payload).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let code = "challenge=" + token
        guard code.utf8.count <= Self.maxInputBytes else { throw ImportError.oversized }
        return code
    }

    public static func recognizes(_ source: String) -> Bool {
        let input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        return input.hasPrefix("challenge=") || input.hasPrefix("iskra://challenge?")
    }

    public static func decode(_ source: String) throws -> Self {
        guard source.utf8.count <= maxInputBytes else { throw ImportError.oversized }
        let input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let token: String
        if input.hasPrefix("challenge=") {
            token = String(input.dropFirst("challenge=".count))
        } else if let url = URLComponents(string: input), url.scheme == "iskra", url.host == "challenge",
                  url.path.isEmpty, url.fragment == nil, url.user == nil, url.password == nil, url.port == nil,
                  let items = url.queryItems, items.count == 1, items.first?.name == "challenge", let value = items.first?.value {
            token = value
        } else {
            throw ImportError.unreadable
        }
        guard !token.isEmpty, token.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }) else { throw ImportError.unreadable }
        var base64 = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              let versioned = try? JSONDecoder().decode(Version.self, from: data) else { throw ImportError.unreadable }
        guard versioned.version == rulesVersion else { throw ImportError.unsupportedRules }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              (1...Int(scenario.duration * 100)).contains(payload.hundredths) else { throw ImportError.unreadable }
        guard let decoded = try? WorkshopBlueprintExchange.decode(payload.fit), decoded.robot.data.isImplemented,
              let build = WorkshopBlueprint(name: payload.name, robot: decoded.robot, loadout: decoded.loadout,
                                            chassis: decoded.chassis) else { throw ImportError.incompatibleBuild }
        return Self(build: build, hundredths: payload.hundredths)
    }

    private static func score(_ seconds: Double) -> Int? {
        guard seconds.isFinite, (0...scenario.duration).contains(seconds) else { return nil }
        return Int((seconds * 100).rounded())
    }

    private static func metrics(for robot: RobotID, in result: BattleResult) -> WorkshopBenchmarkMetrics? {
        guard result.isPractice, result.map == scenario.map, result.robot == robot,
              result.operation == nil, result.abilityTrial == nil, result.supplementalArena == nil, result.supplementalExpedition == nil,
              let metrics = result.workshopBenchmarkMetrics, metrics.scenario == scenario, metrics.seed == scenario.seed,
              metrics.friendChallengeRules == rulesVersion else { return nil }
        return metrics
    }

    private struct Version: Decodable { let version: Int }
    private struct Payload: Codable {
        let version: Int
        let hundredths: Int
        let name: String
        let fit: String
    }
}
