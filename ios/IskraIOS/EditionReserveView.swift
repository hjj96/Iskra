import IskraCore
import SwiftUI

struct EditionReserveView: View {
    let reserve: CampaignEditionReserve
    let comparison: CampaignEditionComparison?
    let install: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Резерв исполнения")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(source)
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                Text(reserve.rarity.displayName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(hex: reserve.rarity.colorHex))
            }

            if let comparison {
                Text(comparison.equipmentName)
                    .font(.subheadline.weight(.semibold))
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 7))
                layout {
                    if let current = comparison.current {
                        edition("Установлено", name: current.name, gain: current.gain, cost: current.cost)
                    } else {
                        edition("Установлено", name: "Штатное исполнение")
                    }
                    edition("Найдено", name: comparison.found.name, gain: comparison.found.gain,
                            cost: comparison.found.cost)
                }
                Button("Установить", action: install)
                    .buttonStyle(PanelAction())
                    .accessibilityLabel("Установить исполнение «\(comparison.found.name)»")
                    .accessibilityIdentifier("installEditionReserve")
            } else {
                Text("Ожидает подходящую деталь со штатным исполнением.")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityIdentifier("campaignEditionReserve")
    }

    private var source: String {
        switch reserve.source {
        case .cache: "Полевой тайник"
        case .elite: "Элитная машина"
        case .boss(let number): "Победа над боссом \(number)"
        }
    }

    private func edition(_ title: String, name: String, gain: String? = nil, cost: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(IskraStyle.secondary)
            Text(name)
                .font(.footnote.weight(.semibold))
            if let gain {
                Text(gain).font(.footnote)
            }
            if let cost {
                Text(cost).font(.footnote).foregroundStyle(IskraStyle.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement(children: .combine)
    }
}
