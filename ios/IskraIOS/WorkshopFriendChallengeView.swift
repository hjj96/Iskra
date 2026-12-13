import IskraCore
import SwiftUI

/// A fit captured before the benchmark starts. Retries reuse it and the same opponent.
struct WorkshopFriendAttempt {
    let build: WorkshopBlueprint
    let target: WorkshopFriendChallenge?
}

@MainActor
struct WorkshopFriendChallengeView: View {
    let challenge: WorkshopFriendChallenge
    @Binding var replacement: WorkshopBlueprint?
    let motion: GameMotionPreference
    let back: () -> Void
    let launch: (WorkshopBlueprint) -> Void

    @State private var heading = 7

    private var fitted: WorkshopBlueprint { replacement ?? challenge.build }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorkshopPageTitle(title: "Вызов друга", previous: "В библиотеку", action: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(challenge.build.name).font(.headline)
                        Text("\(WorkshopFriendChallenge.scenario.displayName.gameLocalized) · \(Int(WorkshopFriendChallenge.scenario.duration)) с")
                            .font(.subheadline)
                            .foregroundStyle(IskraStyle.secondary)
                        Text("Время друга · \(Self.seconds(challenge.time))")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(IskraStyle.gold)
                            .accessibilityIdentifier("friendChallengeTarget")
                    }

                    ArmoryRigModel(robot: fitted.robot, chassis: fitted.chassis, loadout: fitted.loadout,
                                   selected: nil, showsMounts: false, fixedHeading: heading,
                                   motion: motion) { _ in }
                        .id(fitted.id)
                    Button {
                        heading = (heading + 1) % 8
                    } label: {
                        Label("Повернуть", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("rotateFriendChallenge")

                    Text("Испытай ту же сборку или замени одну деталь. Уровень и редкость сохранятся.")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    replacementMenu
                    if let replacement {
                        Label("Заменено · \(changeLabel(replacement))", systemImage: "wrench.and.screwdriver")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(IskraStyle.cyan)
                            .accessibilityIdentifier("friendChallengeReplacement")
                        Button("Вернуть сборку друга") { self.replacement = nil }
                            .buttonStyle(PanelAction())
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button("Испытать сборку") { launch(fitted) }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("startFriendChallenge")
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
    }

    private var replacementMenu: some View {
        Menu {
            ForEach(challenge.build.loadout.weapons, id: \.slot) { mount in
                let alternatives = challenge.weaponReplacements(in: mount.slot)
                if !alternatives.isEmpty {
                    Menu(mount.displayName) {
                        ForEach(alternatives.indices, id: \.self) { index in
                            let alternative = alternatives[index]
                            Button(Self.weaponName(alternative).gameLocalized) {
                                replacement = challenge.replacing(weapon: alternative)
                            }
                            .accessibilityIdentifier("friendWeapon-\(mount.slot.rawValue)-\(index)")
                        }
                    }
                    .accessibilityIdentifier("friendReplacementSlot-\(mount.slot.rawValue)")
                }
            }
            ForEach(challenge.build.chassis.modules, id: \.part) { module in
                let alternatives = challenge.chassisReplacements(for: module.part)
                if !alternatives.isEmpty {
                    Menu(module.part.displayName) {
                        ForEach(alternatives.indices, id: \.self) { index in
                            let alternative = alternatives[index]
                            Button(Self.moduleName(alternative).gameLocalized) {
                                replacement = challenge.replacing(module: alternative)
                            }
                        }
                    }
                }
            }
        } label: {
            Label("Заменить одну деталь", systemImage: "arrow.triangle.swap")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PanelAction())
        .disabled(!canReplace)
        .accessibilityIdentifier("chooseFriendChallengeReplacement")
    }

    private var canReplace: Bool {
        challenge.build.loadout.weapons.contains { !challenge.weaponReplacements(in: $0.slot).isEmpty }
            || challenge.build.chassis.modules.contains { !challenge.chassisReplacements(for: $0.part).isEmpty }
    }

    private func changeLabel(_ build: WorkshopBlueprint) -> String {
        if let mount = build.loadout.weapons.first(where: { $0 != challenge.build.loadout[$0.slot] }) {
            return Self.weaponName(mount)
        }
        if let module = build.chassis.modules.first(where: { $0 != challenge.build.chassis[$0.part] }) {
            return Self.moduleName(module)
        }
        return "Стартовая сборка"
    }

    private static func weaponName(_ weapon: EquippedWeapon) -> String {
        guard let variant = weapon.variantDefinition else { return weapon.displayName }
        return "\(weapon.displayName) · \(variant.name)"
    }

    private static func moduleName(_ module: ChassisModule) -> String {
        let name = module.chassisBranch?.name ?? module.part.displayName
        guard let edition = module.edition else { return name }
        return "\(name) · \(edition.name)"
    }

    static func seconds(_ time: Double) -> String {
        "\(time.formatted(.number.precision(.fractionLength(2)))) с"
    }
}
