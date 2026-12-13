import Foundation
import IskraCore
import SwiftUI
import UIKit

@MainActor
struct EncounterNotebookView: View {
    @ObservedObject var profile: PilotProfile
    @State private var page: NotebookPage = .enemies
    @State private var bossMap: MapID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    switch page {
                    case .enemies: enemyEntries
                    case .bosses: bossEntries
                    case .combat: combatEntries
                    case .records: records
                    }
                }
                .padding(18)
            }
            .id(page)
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Журнал вылазок")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("encounterNotebook")
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }
            if dynamicTypeSize.isAccessibilitySize {
                pagePicker.pickerStyle(.menu)
            } else {
                pagePicker.pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 23)
        .padding(.bottom, 12)
    }

    private var pagePicker: some View {
        Picker("Раздел журнала", selection: $page) {
            ForEach(NotebookPage.allCases, id: \.self) { item in
                Text(item.title).tag(item)
            }
        }
        .accessibilityIdentifier("encounterNotebookPage")
    }

    @ViewBuilder
    private var enemyEntries: some View {
        let seen = profile.progress.seenEnemies()
        let variants = profile.progress.seenEnemyVariants()
        if seen.isEmpty {
            ContentUnavailableView("Враги ещё не встречены", systemImage: "scope",
                                   description: Text("Встреченные в кампании и операциях враги появятся здесь."))
        } else {
            sectionHeading("Обнаружено \(seen.count) из \(EncounterCatalog.enemies.count)")
            ForEach(EncounterCatalog.enemies.filter(seen.contains), id: \.self) { enemy in
                let info = enemy.data
                let isShieldNode = enemy == .coreNode
                let image = isShieldNode ? "hive-core-shield-node-portrait" : "enemy-\(enemy.rawValue)"
                let tint = Color(hex: isShieldNode ? "#46e3ff" : info.accentHex)
                encounterCard(image: image, tint: tint, icon: "scope") {
                    Text(EncounterCatalog.name(of: enemy)).font(.headline)
                    Text(EncounterCatalog.behavior(of: enemy)).foregroundStyle(IskraStyle.secondary)
                    Text(isShieldNode ? "Прочность 2,5% от максимального здоровья Ядра"
                                      : "Базовая прочность \(Int(info.maxHealth)) · Скорость \(Int(info.moveSpeed))")
                        .font(.caption.monospacedDigit())
                }
                .accessibilityIdentifier("notebook-enemy-\(enemy.rawValue)")
            }
        }
        if !variants.isEmpty {
            sectionHeading("Цветные варианты · \(variants.count) из \(EnemyVariant.allCases.count)")
                .padding(.top, 6)
            ForEach(EnemyVariant.allCases.filter(variants.contains), id: \.self) { variant in
                let accent = Color(hex: String(format: "%06X", variant.accentHex))
                encounterCard(image: nil, tint: accent, icon: "diamond.fill") {
                    Text(variant.name).font(.headline)
                    Text(variant.description).foregroundStyle(IskraStyle.secondary)
                }
                .accessibilityIdentifier("notebook-variant-\(variant.rawValue)")
            }
        }
    }

    @ViewBuilder
    private var bossEntries: some View {
        let map = bossMap ?? profile.progress.selectedMap
        let menu = Binding(get: { map }, set: { bossMap = $0 })
        Picker("Сектор", selection: menu) {
            ForEach(MapID.campaignCases, id: \.self) { item in Text(item.data.name).tag(item) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("notebookBossSector")

        if map == .rust {
            sectionHeading("Быстрая вылазка".gameLocalized)
            bossCards(on: map, quick: true)
            sectionHeading("Кампания".gameLocalized).padding(.top, 6)
        }
        bossCards(on: map, quick: false)
    }

    private func bossCards(on map: MapID, quick: Bool) -> some View {
        let source = quick ? EncounterSource.quickSortie : .campaign(map)
        let ids = quick ? BattleConfiguration.quickSortieBosses : map.data.bosses
        let key = quick ? "quick" : map.rawValue
        return ForEach(Array(ids.enumerated()), id: \.element) { index, id in
            let boss = map.bossDefinition(id)
            let arrival = quick ? BattleConfiguration.quickSortieArrivals[index] : boss.appearsAt
            let status = profile.progress.bossStatus(id, in: source)
            let unknown = status == .unknown
            let specific = "boss-\(map.rawValue)-\(boss.id.rawValue)"
            let image = UIImage(named: specific) != nil ? specific : "boss-\(boss.id.rawValue)"
            encounterCard(image: unknown ? nil : image, tint: unknown ? IskraStyle.secondary : Color(hex: boss.accentHex),
                          icon: unknown ? "questionmark" : "exclamationmark.triangle") {
                Text(unknown ? "Неизвестный босс" : boss.name).font(.headline)
                if !unknown {
                    Text(boss.tactic).font(.subheadline.weight(.semibold))
                    Text(EncounterCatalog.advice(for: boss.id, on: map)).foregroundStyle(IskraStyle.secondary)
                }
                Text("С \(IskraStyle.elapsed(arrival)) · \(bossLabel(status))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(status == .defeated ? IskraStyle.cyan : IskraStyle.secondary)
            }
            .accessibilityIdentifier("notebook-boss-\(key)-\(boss.id.rawValue)")
        }
    }

    @ViewBuilder
    private var combatEntries: some View {
        let progress = profile.progress
        let reactions = progress.discoveredStatusReactions
        let links = progress.discoveredWeaponLinks

        sectionHeading("Реакции · \(reactions.count) из \(StatusReaction.allCases.count)")
        if reactions.isEmpty {
            Text("Совмещайте статусы на одной цели в кампании, чтобы открыть реакции.")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        }
        ForEach(StatusReaction.allCases.filter(reactions.contains), id: \.self) { reaction in
            encounterCard(image: nil, tint: Color(hex: reaction.colorHex), icon: "flask") {
                Text(reaction.displayName).font(.headline)
                Text(reaction.summary).foregroundStyle(IskraStyle.secondary)
            }
            .accessibilityIdentifier("notebook-reaction-\(reaction.rawValue)")
        }

        sectionHeading("Связки · \(links.count) из \(WeaponLink.allCases.count)").padding(.top, 6)
        if links.isEmpty {
            Text("Установите два совместимых орудия в одной вылазке кампании.")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        }
        ForEach(WeaponLink.allCases.filter(links.contains)) { link in
            encounterCard(image: nil, tint: Color(hex: link.colorHex), icon: "link") {
                Text(link.displayName).font(.headline)
                Text(link.weapons.map(\.displayName).joined(separator: " + ")).font(.subheadline.weight(.semibold))
                Text(link.summary).foregroundStyle(IskraStyle.secondary)
            }
            .accessibilityIdentifier("notebook-link-\(link.rawValue)")
        }

        sectionHeading("Достижения").padding(.top, 6)
        ForEach(CombatNotebookAchievement.allCases) { achievement in
            let unlocked = progress.combatNotebookAchievements.contains(achievement)
            encounterCard(image: nil, tint: unlocked ? IskraStyle.gold : IskraStyle.secondary,
                          icon: unlocked ? "medal.fill" : "lock") {
                Text(achievement.name).font(.headline)
                Text(achievement.requirement).foregroundStyle(IskraStyle.secondary)
                Text(unlocked ? "Награда получена" : "+\(achievement.scrapReward) лома")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            .accessibilityIdentifier("notebook-achievement-\(achievement.rawValue)")
        }
    }

    @ViewBuilder
    private var records: some View {
        sectionHeading("Кампания")
        ForEach(MapID.campaignCases, id: \.self) { map in
            let result = profile.progress.sectorRecord(on: map)
            encounterCard(image: nil, tint: Color(hex: map.data.accentHex), icon: "map") {
                Text(map.data.name).font(.headline)
                if profile.progress.isUnlocked(map) {
                    let defeated = profile.progress.bestBosses(on: map)
                    Text("Боссы \(defeated)/\(map.data.bosses.count)")
                        .font(.subheadline.monospacedDigit())
                    if result.attempts > 0 {
                        LabeledContent("Время", value: IskraStyle.elapsed(result.bestTime))
                        LabeledContent("Уровень", value: result.bestLevel.formatted())
                        LabeledContent("Побеждено врагов", value: result.bestKills.formatted())
                    } else {
                        Text("Личные рекорды пока не записаны").foregroundStyle(IskraStyle.secondary)
                    }
                } else {
                    Text(map.data.availabilityNote).foregroundStyle(IskraStyle.secondary)
                }
            }
            .accessibilityIdentifier("notebook-record-\(map.rawValue)")
        }

        let played = OperationID.allCases.filter { profile.progress.operationRecord(for: $0).attempts > 0 }
        if !played.isEmpty {
            sectionHeading("Операции").padding(.top, 6)
            ForEach(played) { operation in
                let result = profile.progress.operationRecord(for: operation)
                encounterCard(image: nil, tint: IskraStyle.cyan, icon: "flag.checkered") {
                    Text(operation.data.name).font(.headline)
                    Text("Попытки \(result.attempts) · Выполнено \(result.clears)")
                    OperationPersonalRecord(id: operation, record: result)
                }
            }
        }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
            .foregroundStyle(IskraStyle.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func encounterCard<Detail: View>(image: String?, tint: Color, icon: String,
                                             @ViewBuilder detail: () -> Detail) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 11))
        return layout {
            Group {
                if let image, let portrait = UIImage(named: image) {
                    Image(uiImage: portrait).resizable().scaledToFit()
                } else {
                    Image(systemName: icon).foregroundStyle(tint)
                }
            }
            .frame(width: 48, height: 48)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4, content: detail)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(11)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func bossLabel(_ status: EncounterBossStatus) -> String {
        switch status {
        case .unknown: "Не встречен"
        case .sighted: "Встречен"
        case .defeated: "Повержен"
        }
    }
}

private enum NotebookPage: CaseIterable {
    case enemies, bosses, combat, records

    var title: String {
        switch self {
        case .enemies: "Враги"
        case .bosses: "Боссы"
        case .combat: "Тактика"
        case .records: "Рекорды"
        }
    }
}
