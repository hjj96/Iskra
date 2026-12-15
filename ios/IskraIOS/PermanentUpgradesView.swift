import IskraCore
import SwiftUI

@MainActor
struct PermanentUpgradesView: View {
    @ObservedObject var profile: PilotProfile
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var confirmsRefund = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if !profile.isSavingAvailable { TemporaryProgressNotice() }
                    ForEach(PermanentUpgradeCategory.allCases) { category in
                        categorySection(category)
                    }
                    refundButton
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
        .confirmationDialog("Вернуть весь лом?", isPresented: $confirmsRefund, titleVisibility: .visible) {
            Button("Вернуть \(profile.progress.spentOnPermanentUpgrades.formatted())", role: .destructive) {
                profile.refundPermanentUpgrades()
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Ранги постоянных улучшений будут сброшены.")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Постоянные улучшения")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("permanentUpgradePicker")
                Label { Text("Лом \(profile.progress.scrap.formatted())") } icon: { FieldLootIcon(.scrap) }
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .accessibilityIdentifier("shopScrapBalance")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(IconAction())
                .accessibilityLabel("Закрыть")
        }
        .padding(.horizontal, 18)
        .padding(.top, 23)
        .padding(.bottom, 14)
    }

    private func categorySection(_ category: PermanentUpgradeCategory) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(category.name)
                .font(.headline)
                .foregroundStyle(IskraStyle.cyan)
                .accessibilityAddTraits(.isHeader)

            ForEach(PermanentUpgradeID.allCases.map(\.data).filter { $0.category == category }) { upgrade in
                upgradeRow(upgrade)
            }
        }
    }

    private func upgradeRow(_ upgrade: PermanentUpgradeDefinition) -> some View {
        let rank = profile.progress.upgradeRank(upgrade.id)
        let cost = upgrade.cost(at: rank)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return layout {
            VStack(alignment: .leading, spacing: 5) {
                Text(upgrade.name)
                    .font(.subheadline.weight(.bold))
                Text("\(upgrade.summary) за ранг")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                HStack(spacing: 5) {
                    HStack(spacing: 3) {
                        ForEach(0..<upgrade.maxRank, id: \.self) { mark in
                            Capsule()
                                .fill(mark < rank ? IskraStyle.cyan : IskraStyle.line)
                                .frame(width: 10, height: 4)
                        }
                    }
                    .accessibilityHidden(true)
                    Text("\(rank)/\(upgrade.maxRank)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(IskraStyle.secondary)
                        .accessibilityLabel("Ранг \(rank) из \(upgrade.maxRank)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("shop-rank-\(upgrade.id.rawValue)")

            if let cost {
                purchaseButton(upgrade, cost: cost)
            } else {
                Text("Максимум")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityLabel("\(upgrade.name), максимальный ранг")
            }
        }
        .padding(12)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    private func purchaseButton(_ upgrade: PermanentUpgradeDefinition, cost: Int) -> some View {
        let canBuy = profile.isSavingAvailable && profile.progress.canBuy(upgrade.id)
        return Button {
            profile.buy(upgrade.id)
        } label: {
            VStack(spacing: 2) {
                Text("Купить").font(.caption2.weight(.semibold))
                Label { Text(cost.formatted()) } icon: { FieldLootIcon(.scrap) }
                    .font(.subheadline.monospacedDigit().weight(.semibold))
            }
            .foregroundStyle(canBuy ? IskraStyle.gold : IskraStyle.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .frame(minWidth: 76, minHeight: 44)
            .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(!canBuy)
        .accessibilityLabel("Купить \(upgrade.name) за \(cost.formatted()) лома")
        .accessibilityIdentifier("upgrade-\(upgrade.id.rawValue)")
    }

    private var refundButton: some View {
        Button("Вернуть весь лом") { confirmsRefund = true }
            .buttonStyle(PanelAction())
            .disabled(!profile.isSavingAvailable || profile.progress.spentOnPermanentUpgrades == 0)
            .accessibilityIdentifier("refundPermanentUpgrades")
    }
}
