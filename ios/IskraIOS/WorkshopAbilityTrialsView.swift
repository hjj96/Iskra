import IskraCore
import SwiftUI
import UIKit

@MainActor
struct WorkshopAbilityTrialsView: View {
    let duelRobot: RobotID
    let usesTrainingBlaster: Bool
    let back: () -> Void
    let launch: (WorkshopAbilityTrial) -> Void
    let launchDuel: (WorkshopPracticeScenario) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            WorkshopPageTitle(title: "Быстрые испытания", previous: "В конструктор", action: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("Дуэли с боссами")
                    Text("Сборка из конструктора · \(duelRobot.data.name)")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if usesTrainingBlaster {
                        Text("На время дуэли полигон выдаст бластер МК-I.")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(IskraStyle.gold)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(WorkshopPracticeScenario.bossDuels) { scenario in
                        if let boss = scenario.duelBoss {
                            duelCard(scenario, boss: boss)
                        }
                    }
                    sectionTitle("Приёмы модулей")
                        .padding(.top, 6)
                    ForEach(WorkshopAbilityTrial.allCases) { trial in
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
        Text(title)
            .font(.headline.weight(.bold))
            .accessibilityAddTraits(.isHeader)
    }

    private func duelCard(_ scenario: WorkshopPracticeScenario, boss: BossID) -> some View {
        let tint = Color(hex: boss.data.accentHex)
        return practiceCard(title: scenario.displayName, subtitle: "\(scenario.map.data.name) · \(Int(scenario.duration)) с",
                            hint: scenario.summary, tint: tint, identifier: "launchBossDuel-\(scenario.rawValue)",
                            action: { launchDuel(scenario) }) {
            Image(systemName: boss == .twins ? "square.on.square" : "square.split.2x2")
                .font(.title2.weight(.semibold))
                .foregroundStyle(tint)
        }
    }

    private func trialCard(_ trial: WorkshopAbilityTrial) -> some View {
        let preset = trial.blueprint
        return practiceCard(title: trial.title, subtitle: "\(preset.name) · \(Int(trial.duration)) с", hint: trial.tip,
                            tint: IskraStyle.cyan, identifier: "launchAbilityTrial-\(trial.rawValue)", action: { launch(trial) }) {
            art(for: trial, preset: preset)
        }
    }

    private func practiceCard<Artwork: View>(title: String, subtitle: String, hint: String, tint: Color,
                                               identifier: String, action: @escaping () -> Void,
                                               @ViewBuilder artwork: () -> Artwork) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 11) {
                artwork()
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(hint)
                        .font(.subheadline)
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
        case .family(let family): UIImage(named: "form-tree-\(family.rawValue)-A")
        case .weapon(let weapon): preset.loadout[weapon].flatMap { UIImage(named: ArmoryArt.iconKey(for: $0)) }
        case .part(let part, _): ChassisArt.partImage(robot: preset.robot, module: preset.chassis[part])
        }
        if let icon {
            Image(uiImage: icon).resizable().scaledToFit()
        } else {
            Image(systemName: "bolt.circle").font(.title2).foregroundStyle(IskraStyle.cyan)
        }
    }
}
