import IskraCore
import SwiftUI

@MainActor
struct CampaignProtocolPicker: View {
    let selected: CampaignProtocol?
    let unlocked: Set<CampaignProtocol>
    let mastery: CampaignProtocolMastery
    let select: (CampaignProtocol?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Тактический протокол")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("campaignProtocolPicker")
                    .accessibilityFocused($headingFocused)
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .padding(.top, 23)
            Divider().overlay(IskraStyle.line)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Один протокол на вылазку")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(IskraStyle.secondary)
                    protocolRow(nil)
                    ForEach(CampaignProtocol.allCases) { option in protocolRow(option) }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { headingFocused = true }
    }

    private func protocolRow(_ option: CampaignProtocol?) -> some View {
        let isSelected = selected == option
        let isAvailable = option.map(unlocked.contains) ?? true
        return Button {
            if select(option) { dismiss() }
        } label: {
            HStack(alignment: .top, spacing: 11) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((option?.name ?? "Без протокола").gameLocalized)
                        .font(.subheadline.weight(.semibold))
                    Text((option?.effect ?? "У каждого прототипа свой овердрайв.").gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let option, !isAvailable {
                        Text(option.requirement.gameLocalized)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(IskraStyle.gold)
                            .fixedSize(horizontal: false, vertical: true)
                        if option == .calibration, mastery.sectorsCleared > 0 {
                            Text("Карты \(min(mastery.sectorsCleared, 2))/2 · Прототипы \(min(mastery.prototypesUsed, 2))/2")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(IskraStyle.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isSelected || !isAvailable {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "lock.fill")
                        .foregroundStyle(isSelected ? IskraStyle.cyan : IskraStyle.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(PanelAction())
        .disabled(!isAvailable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("campaignProtocol-\(option?.rawValue ?? "none")")
    }
}

struct CampaignProtocolReadout: View {
    let protocolChoice: CampaignProtocol
    let repairUsed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(protocolChoice.name.gameLocalized, systemImage: "shield.lefthalf.filled")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IskraStyle.cyan)
            Text(protocolChoice.effect.gameLocalized)
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if protocolChoice == .repair {
                Text((repairUsed ? "Ремонт израсходован" : "Ремонт готов").gameLocalized)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(repairUsed ? IskraStyle.secondary : IskraStyle.gold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("campaignProtocolReadout")
    }
}
