import IskraCore
import SwiftUI

@MainActor
struct SupplementalExpeditionPickerView: View {
    let progress: PilotProgress
    let robot: RobotID
    let launch: (SupplementalSectorID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                let columns = dynamicTypeSize.isAccessibilitySize
                    ? [GridItem(.flexible())]
                    : [GridItem(.adaptive(minimum: 268), spacing: 10, alignment: .top)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    ForEach(SupplementalSectorID.allCases) { sector in
                        sectorCard(sector)
                    }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { headingFocused = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Экспедиции")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("supplementalExpeditionsTitle")
                    .accessibilityFocused($headingFocused)
                Text("Стартовая сборка · \(robot.data.name)")
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("supplementalExpeditionRobot")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(IconAction())
                .accessibilityLabel("Закрыть")
                .accessibilityIdentifier("closeSupplementalExpeditions")
        }
        .padding(.horizontal, 18)
        .padding(.top, 21)
        .padding(.bottom, 12)
    }

    private func sectorCard(_ sector: SupplementalSectorID) -> some View {
        let definition = sector.definition
        let gate = progress.supplementalSectorUnlockNote(for: sector)
        let canLaunch = gate == nil && progress.isUnlocked(robot)
        let accent = Color(hex: definition.palette.accentHex)
        let record = progress.supplementalExpeditionRecord(for: sector)
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                Image(sector == .foundry ? "supplemental-foundry-induction-post" : "supplemental-dock-shutter-closed")
                    .resizable().scaledToFit()
                    .frame(width: 57, height: 57)
                    .padding(4)
                    .background(Color(hex: definition.palette.groundSecondaryHex), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(definition.name)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(accent)
                        .accessibilityAddTraits(.isHeader)
                    Text(definition.hazard.name)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            archive(record, for: definition)

            DisclosureGroup("Маршрут и противники") {
                routeDetails(definition, defeated: record.defeatedBosses)
            }
            .tint(accent)
            .font(.subheadline.weight(.semibold))
            .accessibilityIdentifier("supplementalExpeditionDetails-\(sector.rawValue)")

            if let gate {
                Label(gate, systemImage: "lock.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("supplementalExpeditionGate-\(sector.rawValue)")
            }
            Button("В экспедицию") {
                guard canLaunch else { return }
                launch(sector)
            }
            .buttonStyle(PrimaryAction())
            .disabled(!canLaunch)
            .accessibilityLabel("В экспедицию · \(definition.name)")
            .accessibilityIdentifier("launchSupplementalExpedition-\(sector.rawValue)")
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(accent.opacity(0.25), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("supplementalExpedition-\(sector.rawValue)")
    }

    @ViewBuilder
    private func archive(_ record: SupplementalExpeditionRecord, for arena: SupplementalSectorDefinition) -> some View {
        if record.attempts > 0 {
            VStack(alignment: .leading, spacing: 3) {
                Text("Личный рекорд").font(.caption.weight(.semibold))
                Text("Боссы \(record.bestBosses) из \(arena.bossSchedule.count) · Время \(IskraStyle.elapsed(record.bestTime))")
                    .font(.footnote.monospacedDigit().weight(.medium))
                Text("Уровень \(record.bestLevel) · Уничтожено \(record.bestKills)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
                Text("Попыток \(record.attempts) · Побед \(record.clears)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("supplementalExpeditionRecord-\(arena.id.rawValue)")
        }
    }

    private func routeDetails(_ arena: SupplementalSectorDefinition, defeated: Set<BossID>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(arena.hazard.summary)
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Label(arena.route.bypassName, systemImage: "arrow.turn.up.left")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(IskraStyle.cyan)
            ForEach(arena.bossSchedule) { encounter in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if defeated.contains(encounter.id) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(IskraStyle.cyan)
                            .accessibilityLabel("Побеждён")
                    }
                    Text(encounter.name).font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("от \(IskraStyle.elapsed(encounter.appearsAt))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(IskraStyle.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
    }
}
