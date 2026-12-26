import IskraCore
import SwiftUI
import UIKit

@MainActor
struct WorkshopAbilityTrialsView: View {
    let duelRobot: RobotID
    let duelLoadout: RobotLoadout
    let back: () -> Void
    let launch: (WorkshopAbilityTrial) -> Void
    let launchPractice: (WorkshopPracticeScenario, WorkshopDuelArmor) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedArmor: WorkshopDuelArmor?
    private var armor: WorkshopDuelArmor { selectedArmor ?? .suggested(for: duelLoadout) }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            WorkshopPageTitle(title: "Быстрые испытания", previous: "В конструктор", action: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    currentBuild
                    fieldDrills
                    sectionTitle("Парные сборки")
                        .padding(.top, 6)
                    ForEach(WorkshopAbilityTrial.batteries) { trial in
                        trialCard(trial)
                    }
                    sectionTitle("Дуэли с боссами")
                        .padding(.top, 6)
                    currentBuild
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Прочность босса")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IskraStyle.secondary)
                        Picker("Прочность босса", selection: Binding(
                            get: { armor }, set: { selectedArmor = $0 }
                        )) {
                            ForEach(WorkshopDuelArmor.allCases, id: \.self) { strength in
                                Text(verbatim: "×\(strength.rawValue)").tag(strength)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("duelArmor")
                    }
                    ForEach(WorkshopPracticeScenario.bossDuels) { scenario in
                        if let boss = scenario.duelBoss {
                            duelCard(scenario, boss: boss)
                        }
                    }
                    sectionTitle("Приёмы модулей")
                        .padding(.top, 6)
                    ForEach(WorkshopAbilityTrial.allCases.filter { !$0.isBattery }) { trial in
                        trialCard(trial)
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .accessibilityAction(.escape, back)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.gameLocalized)
            .font(.headline.weight(.bold))
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var currentBuild: some View {
        Text("Сборка из конструктора · \(duelRobot.data.name.gameLocalized)")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(IskraStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if duelLoadout.weapons.isEmpty {
            Text("На время испытания вы получите бластер МК-I.")
                .font(.caption.weight(.medium))
                .foregroundStyle(IskraStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var fieldDrills: some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(WorkshopPracticeScenario.fieldDrills) { scenario in
                Button {
                    launchPractice(scenario, .standard)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(IskraStyle.elapsed(scenario.duration), systemImage: "play.fill")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(IskraStyle.cyan)
                        Text(scenario.displayName.gameLocalized)
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityLabel(scenario.displayName.gameLocalized)
                .accessibilityHint(scenario.summary.gameLocalized)
                .accessibilityIdentifier("launchFieldDrill-\(scenario.rawValue)")
            }
        }
    }

    private func duelCard(_ scenario: WorkshopPracticeScenario, boss: BossID) -> some View {
        let tint = Color(hex: boss.data.accentHex)
        return practiceCard(title: scenario.displayName, subtitle: "\(scenario.map.data.name.gameLocalized) · \(IskraStyle.elapsed(scenario.duration))",
                            hint: scenario.summary, tint: tint, identifier: "launchBossDuel-\(scenario.rawValue)",
                            action: { launchPractice(scenario, armor) }) {
            Image(systemName: boss == .twins ? "square.on.square" : "square.split.2x2")
                .font(.title2.weight(.semibold))
                .foregroundStyle(tint)
        }
    }

    private func trialCard(_ trial: WorkshopAbilityTrial) -> some View {
        let preset = trial.blueprint
        return practiceCard(title: trial.title, subtitle: "\(preset.name.gameLocalized) · \(IskraStyle.elapsed(trial.duration))", hint: trial.tip,
                            artSize: trial.isBattery ? 80 : 44, tint: IskraStyle.cyan, identifier: "launchAbilityTrial-\(trial.rawValue)", action: { launch(trial) }) {
            art(for: trial, preset: preset)
        }
    }

    private func practiceCard<Artwork: View>(title: String, subtitle: String, hint: String, artSize: CGFloat = 44, tint: Color,
                                               identifier: String, action: @escaping () -> Void,
                                               @ViewBuilder artwork: () -> Artwork) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                artwork()
                    .frame(width: artSize, height: artSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title.gameLocalized).font(.headline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(hint.gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.top, 4)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func art(for trial: WorkshopAbilityTrial, preset: WorkshopBlueprint) -> some View {
        let icon: UIImage? = switch trial.focus {

        case .family(let family): ModelPicture.shared.symbol("form-tree-\(family.rawValue)-A")
        case .weapon(let weapon): preset.loadout[weapon].flatMap { ModelPicture.shared.symbol($0.workshopIconName) }
        case .part(let part, _): ChassisArt.partImage(robot: preset.robot, module: preset.chassis[part])
        }

        let image = trial.isBattery ? ModelPicture.shared.assembly("trial_"+trial.rawValue,robot:preset.robot,
                                 build:preset.chassis,gear:preset.loadout) ?? icon : icon
        if let icon = image {
            Image(uiImage: icon).resizable().scaledToFit()
                .overlay(alignment: .bottomTrailing) {
                    if trial.isBattery {
                        Text(verbatim: "×\(preset.loadout.weapons.count)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(IskraStyle.cyan)
                            .padding(.horizontal, 4)
                            .background(Color.black.opacity(0.82), in: Capsule())
                    }
                }
        } else {
            Image(systemName: "bolt.circle").font(.title2).foregroundStyle(IskraStyle.cyan)
        }
    }
}
