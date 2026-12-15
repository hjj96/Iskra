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
                Text("Бестиарий")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("encounterNotebook")
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }
            if dynamicTypeSize >= .xxLarge {
                pagePicker.pickerStyle(.menu).frame(minHeight: 44)
            } else {
                pagePicker.pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 23)
        .padding(.bottom, 12)
    }

    private var pagePicker: some View {
        Picker("Раздел бестиария", selection: $page) {
            ForEach(NotebookPage.allCases, id: \.self) { item in
                Text(item.title.gameLocalized).tag(item)
            }
        }
        .accessibilityIdentifier("encounterNotebookPage")
    }

    private func collectionHeading(_ title: LocalizedStringKey, count: Int, total: Int) -> some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                Spacer(minLength: 0)
                Text("\(count) из \(total)").monospacedDigit().foregroundStyle(IskraStyle.cyan)
            }
            .font(.subheadline.weight(.semibold))
            InterfaceMeter(progress: Double(count) / Double(max(1, total)), color: IskraStyle.cyan)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var enemyEntries: some View {
        let seen = profile.progress.seenEnemies()
        let known = EncounterCatalog.enemies.filter(seen.contains)
        let variants = profile.progress.seenEnemyVariants()
        collectionHeading("Открыто врагов", count: known.count, total: EncounterCatalog.enemies.count)
        if known.isEmpty {
            ContentUnavailableView("Первая встреча", systemImage: "scope",
                                   description: Text("Начните вылазку. Здесь появятся карточки встреченных врагов и подсказки для боя."))
        }
        ForEach(known, id: \.self) { enemy in
            let info = enemy.data
            let isShieldNode = enemy == .coreNode
            let tint = Color(hex: isShieldNode ? "#46e3ff" : info.accentHex)
            fieldCard(tint: tint) {
                enemyPortrait(enemy, side: 84)
            } summary: {
                Text(EncounterCatalog.name(of: enemy).gameLocalized).font(.headline)
                Text(enemyCue(enemy).gameLocalized).foregroundStyle(IskraStyle.secondary)
            } details: {
                Text(EncounterCatalog.behavior(of: enemy).gameLocalized)
                Group {
                    if isShieldNode {
                        Text("Прочность 2,5% от максимального здоровья Ядра")
                    } else {
                        Text("Базовая прочность \(Int(info.maxHealth)) · Скорость \(Int(info.moveSpeed))")
                    }
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(IskraStyle.secondary)
            }
            .accessibilityIdentifier("notebook-enemy-\(enemy.rawValue)")
        }
        if !variants.isEmpty {
            collectionHeading("Особые варианты", count: variants.count, total: EnemyVariant.allCases.count)
                .padding(.top, 6)
            ForEach(EnemyVariant.allCases.filter(variants.contains), id: \.self) { variant in
                let accent = Color(hex: String(format: "%06X", variant.accentHex))
                encounterCard(tint: accent, icon: variantIcon(variant)) {
                    Text(variant.name.gameLocalized).font(.headline)
                    Text(variant.description.gameLocalized).foregroundStyle(IskraStyle.secondary)
                }
                .accessibilityIdentifier("notebook-variant-\(variant.rawValue)")
            }
        }
    }

    @ViewBuilder
    private var bossEntries: some View {
        let selected = bossMap ?? profile.progress.selectedMap
        let map = MapID.campaignCases.contains(selected) ? selected : .rust
        let menu = Binding(get: { map }, set: { bossMap = $0 })
        Picker("Сектор", selection: menu) {
            ForEach(MapID.campaignCases, id: \.self) { item in Text(item.data.name.gameLocalized).tag(item) }
        }
        .pickerStyle(.menu)
        .tint(IskraStyle.cyan)
        .frame(minHeight: 44)
        .accessibilityIdentifier("notebookBossSector")

        if map == .rust {
            bossCards(on: map, quick: true)
        }
        bossCards(on: map, quick: false)
            .id(map)
    }

    @ViewBuilder
    private func bossCards(on map: MapID, quick: Bool) -> some View {
        let source = quick ? EncounterSource.quickSortie : .campaign(map)
        let ids = quick ? BattleConfiguration.quickSortieBosses : map.data.bosses
        let key = quick ? "quick" : map.rawValue
        let seen = ids.filter { profile.progress.bossStatus($0, in: source) != .unknown }
        let locked = !quick && !profile.progress.isUnlocked(map)
        collectionHeading(quick ? "Быстрая вылазка" : "Кампания", count: seen.count, total: ids.count)
        if locked {
            Label(map.data.availabilityNote.gameLocalized, systemImage: "lock")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        }
        ForEach(Array(ids.enumerated()), id: \.element) { index, id in
            let boss = map.bossDefinition(id)
            let arrival = quick ? BattleConfiguration.quickSortieArrivals[index] : boss.appearsAt
            let status = profile.progress.bossStatus(id, in: source)
            Group {
                if status == .unknown {
                    // Reveal the schedule while keeping the boss identity hidden.
                    encounterCard(tint: IskraStyle.secondary, icon: "lock") {
                        Text("Босс \(index + 1)").font(.headline)
                        if !locked {
                            Text("Доживите до \(IskraStyle.elapsed(arrival))")
                                .monospacedDigit().foregroundStyle(IskraStyle.secondary)
                        }
                    }
                } else {
                    fieldCard(tint: Color(hex: boss.accentHex)) {
                        BossPortrait(boss: boss.id, artwork: BossArrival.portrait(for: boss.id, on: map), side: 96)
                    } summary: {
                        Text(boss.name.gameLocalized).font(.headline)
                        Text(BossArrival.cue(for: boss.id, on: map).gameLocalized)
                            .foregroundStyle(IskraStyle.secondary)
                        Group {
                            if status == .defeated {
                                Label("Повержен · \(IskraStyle.elapsed(arrival))", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(IskraStyle.cyan)
                            } else {
                                Label("Встречен · \(IskraStyle.elapsed(arrival))", systemImage: "eye")
                                    .foregroundStyle(IskraStyle.secondary)
                            }
                        }
                        .font(.caption.weight(.semibold).monospacedDigit())
                    } details: {
                        Text(boss.tactic.gameLocalized).fontWeight(.semibold)
                        Text(EncounterCatalog.advice(for: boss.id, on: map).gameLocalized)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                }
            }
            .accessibilityIdentifier("notebook-boss-\(key)-\(boss.id.rawValue)")
        }
    }

    private func fieldCard<Portrait: View, Summary: View, Details: View>(
        tint: Color, @ViewBuilder portrait: () -> Portrait, @ViewBuilder summary: () -> Summary,
        @ViewBuilder details: @escaping () -> Details
    ) -> some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            : AnyLayout(HStackLayout(spacing: 11))
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Divider().overlay(IskraStyle.line)
                details()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 5)
        } label: {
            layout {
                portrait()
                    .background { BlueprintGrid(accent: tint) }
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5, content: summary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .tint(IskraStyle.cyan)
        .font(.subheadline)
        .padding(11)
        .blueprintPanel(tint: tint)
    }

    @ViewBuilder
    private var combatEntries: some View {
        let progress = profile.progress
        let reactions = progress.discoveredStatusReactions
        let links = progress.discoveredWeaponLinks

        sectionHeading("Реакции · \(reactions.count) из \(StatusReaction.allCases.count)")
        if reactions.isEmpty {
            Text("Совместите два эффекта на одной цели.")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        }
        ForEach(StatusReaction.allCases.filter(reactions.contains), id: \.self) { reaction in
            encounterCard(tint: Color(hex: reaction.colorHex), icon: "flask") {
                Text(reaction.displayName.gameLocalized).font(.headline)
                Text(reaction.summary.gameLocalized).foregroundStyle(IskraStyle.secondary)
            }
            .accessibilityIdentifier("notebook-reaction-\(reaction.rawValue)")
        }

        sectionHeading("Связки · \(links.count) из \(WeaponLink.allCases.count)").padding(.top, 6)
        if links.isEmpty {
            Text("Установите два совместимых орудия за одну вылазку.")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        }
        ForEach(WeaponLink.allCases.filter(links.contains)) { link in
            encounterCard(tint: Color(hex: link.colorHex), icon: "link") {
                Text(link.displayName.gameLocalized).font(.headline)
                Text(link.weapons.map { $0.displayName.gameLocalized }.joined(separator: " + ")).font(.subheadline.weight(.semibold))
                Text(link.summary.gameLocalized).foregroundStyle(IskraStyle.secondary)
            }
            .accessibilityIdentifier("notebook-link-\(link.rawValue)")
        }

        sectionHeading("Достижения").padding(.top, 6)
        ForEach(CombatNotebookAchievement.allCases) { achievement in
            let unlocked = progress.combatNotebookAchievements.contains(achievement)
            encounterCard(tint: unlocked ? IskraStyle.gold : IskraStyle.secondary,
                          icon: unlocked ? "medal.fill" : "lock") {
                Text(achievement.name.gameLocalized).font(.headline)
                Text(achievement.requirement.gameLocalized).foregroundStyle(IskraStyle.secondary)
                Group {
                    if unlocked { Text("Награда получена") }
                    else { Text("+\(achievement.scrapReward) лома") }
                }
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
            encounterCard(tint: Color(hex: map.data.accentHex), icon: "map") {
                Text(map.data.name.gameLocalized).font(.headline)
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
                    Text(map.data.availabilityNote.gameLocalized).foregroundStyle(IskraStyle.secondary)
                }
            }
            .accessibilityIdentifier("notebook-record-\(map.rawValue)")
        }

        let played = OperationID.allCases.filter { profile.progress.operationRecord(for: $0).attempts > 0 }
        if !played.isEmpty {
            sectionHeading("Операции").padding(.top, 6)
            ForEach(played) { operation in
                let result = profile.progress.operationRecord(for: operation)
                encounterCard(tint: IskraStyle.cyan, icon: "flag.checkered") {
                    Text(operation.data.name.gameLocalized).font(.headline)
                    Text("Попытки \(result.attempts) · Выполнено \(result.clears)")
                    OperationPersonalRecord(id: operation, record: result)
                }
            }
        }
    }

    private func sectionHeading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
            .foregroundStyle(IskraStyle.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func encounterCard<Detail: View>(tint: Color, icon: String,
                                             @ViewBuilder detail: () -> Detail) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 11))
        return layout {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4, content: detail)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(11)
        .blueprintPanel(tint: tint)
        .accessibilityElement(children: .combine)
    }

    private func variantIcon(_ variant: EnemyVariant) -> String {
        switch variant {
        case .ice: "snowflake"
        case .acid: "drop.fill"
        case .shield: "shield.fill"
        case .blink: "arrow.left.and.right"
        case .volatile: "burst.fill"
        }
    }

    // Combat sprites pivot around the ground contact point. Center the visible
    // chassis on the card, especially for flying enemies with a high altitude.
    private func enemyPortrait(_ enemy: EnemyKind, side: CGFloat) -> some View {
        let fit: (scale: CGFloat, x: CGFloat, y: CGFloat) = switch enemy {
        case .skitter: (1.19, 0.49, 0.62)
        case .brute: (1.02, 0.48, 0.64)
        case .swarm: (1.02, 0.50, 0.38)
        case .gunner: (1.41, 0.57, 0.58)
        case .charger: (1.37, 0.52, 0.61)
        case .splitter: (1.67, 0.48, 0.57)
        case .shielder: (1.29, 0.57, 0.47)
        case .medic: (1.44, 0.53, 0.45)
        case .blinker: (1.43, 0.44, 0.41)
        case .eater: (1.24, 0.49, 0.59)
        case .spitter: (1.19, 0.48, 0.58)
        case .saucer: (1.51, 0.50, 0.41)
        case .wingdrone: (1.66, 0.53, 0.30)
        case .mini: (1.69, 0.54, 0.62)
        case .drone: (1.79, 0.47, 0.26)
        case .nest: (1.51, 0.50, 0.64)
        case .egg: (1.62, 0.52, 0.55)
        case .coreNode: (1.54, 0.50, 0.50)
        }
        let asset = switch enemy {
        case .coreNode: "hive-core-shield-node-portrait"
        case .wingdrone: "enemy-wingdrone-heading-2-walk-1"
        default: "enemy-\(enemy.rawValue)"
        }
        let span = side * fit.scale
        return Image(asset).resizable().scaledToFit()
            .frame(width: span, height: span)
            .offset(x: span * (0.5 - fit.x), y: span * (0.5 - fit.y))
            .frame(width: side, height: side)
    }

    private func enemyCue(_ enemy: EnemyKind) -> String {
        switch enemy {
        case .skitter: "Не дайте стае вас окружить."
        case .brute: "Держите дистанцию, пока пробиваете броню."
        case .swarm: "Отступите до взрыва."
        case .gunner: "Сойдите с линии прицела."
        case .charger: "Когда замрёт, шагните вбок."
        case .splitter: "Отойдите перед последним ударом."
        case .shielder: "Выманите врагов из-под щита."
        case .medic: "Уничтожьте до следующего ремонта."
        case .blinker: "Берегите рывок на случай телепортации."
        case .eater: "Верните опыт, уничтожив Пожирателя."
        case .spitter: "Выйдите из метки до падения кислоты."
        case .saucer: "Пройдите между полосами налёта."
        case .wingdrone: "После падения тарелки уходите от выстрелов."
        case .mini: "Уходите от осколков по дуге."
        case .drone: "Уводите дрон от Улья."
        case .nest: "Разбейте гнездо до выхода элиты."
        case .egg: "Разбейте кладку до вылупления."
        case .coreNode: "Сбейте все узлы, чтобы снять щит."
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

/// The combat portraits include the actor's pivot and space for its moving parts.
/// Frame the opaque model, not the original square it was exported into.
struct BossPortrait: View {
    let boss: BossID
    let artwork: String
    let side: CGFloat

    private var framing: (scale: CGFloat, x: CGFloat, y: CGFloat) {
        switch boss {
        case .hammer: (1.15, 0.57, 0.445)
        case .serpent where artwork == "boss-hive-serpent": (1.31, 0.586, 0.624)
        case .serpent: (1.54, 0.53, 0.615)
        case .arachna: (1.58, 0.50, 0.655)
        case .reaper where artwork == "boss-orbit-reaper": (1.63, 0.52, 0.427)
        case .reaper where artwork == "boss-hive-reaper": (1.59, 0.589, 0.444)
        case .reaper: (1.56, 0.56, 0.435)
        case .sluice: (1.48, 0.51, 0.60)
        case .warden where artwork == "boss-neon-warden": (1.51, 0.50, 0.533)
        case .warden: (1.55, 0.50, 0.565)
        case .hive, .dockkeeper, .core: (1.55, 0.50, 0.55)
        case .twins, .breaker: (1, 0.5, 0.5)
        }
    }

    var body: some View {
        let fit = framing
        let imageSide = side * fit.scale
        Image(artwork)
            .resizable()
            .scaledToFit()
            .frame(width: imageSide, height: imageSide)
            .offset(x: imageSide * (0.5 - fit.x), y: imageSide * (0.5 - fit.y))
            .frame(width: side, height: side)
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Occupies the same slot as boss status. No modal presentation, tap or timer.
struct BossArrivalCard: View {
    let intro: BossArrival
    let health: Double
    let reduceMotion: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 10) {
            if !typeSize.isAccessibilitySize {
                scan
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("Босс")
                        .textCase(.uppercase)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(IskraStyle.cyan)
                        .fixedSize()
                    Text(intro.name.gameLocalized)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(IskraStyle.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.78)
                }
                InterfaceMeter(progress: health, color: IskraStyle.danger, thickness: 4)
                Text(intro.hint.gameLocalized)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(IskraStyle.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .blueprintPanel(tint: IskraStyle.cyan, radius: 10)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(Int(health * 100)) процентов прочности")
        .accessibilityIdentifier("battleBossStatus")
        .allowsHitTesting(false)
    }

    private var scan: some View {
        let side: CGFloat = 48
        let sweep = reduceMotion ? 1 : CGFloat(min(1, intro.progress * 3))
        return BossPortrait(boss: intro.boss, artwork: intro.artwork, side: side)
            .overlay(alignment: .top) {
                if !reduceMotion {
                    LinearGradient(colors: [.clear, IskraStyle.cyan.opacity(0.42)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 8)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(IskraStyle.cyan).frame(height: 1)
                        }
                        .offset(y: sweep * (side + 8) - 8)
                }
            }
            .clipped()
            .animation(reduceMotion ? nil : .linear(duration: 0.1), value: sweep)
            .id(intro.id)
            .accessibilityHidden(true)
    }
}
