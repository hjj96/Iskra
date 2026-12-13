import Foundation
import IskraCore
import SwiftUI
import UIKit

@MainActor
struct CampaignFieldGuideView: View {
    let progress: PilotProgress
    let back: () -> Void

    @State private var page: Page = .campaign
    @State private var selectedMap: MapID?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    switch page {
                    case .campaign: campaign
                    case .operations: operations
                    case .arenas: arenas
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
        .accessibilityAction(.escape) { back() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Полевой справочник")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("campaignFieldGuide")
                Button(action: back) { Image(systemName: "xmark") }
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
        Picker("Раздел справочника", selection: $page) {
            Text("Кампания").tag(Page.campaign)
            Text("Операции").tag(Page.operations)
            Text("Площадки").tag(Page.arenas)
        }
        .accessibilityIdentifier("campaignFieldGuidePage")
    }

    @ViewBuilder
    private var campaign: some View {
        let map = selectedMap ?? progress.selectedMap
        let selection = Binding(get: { map }, set: { selectedMap = $0 })
        Picker("Сектор кампании", selection: selection) {
            ForEach(Array(MapID.campaignCases.enumerated()), id: \.element) { index, sector in
                Text("\(index + 1). \(sector.data.name)").tag(sector)
            }
        }
        .pickerStyle(.menu)
        .tint(IskraStyle.cyan)
        .accessibilityIdentifier("campaignFieldGuideSector")

        sectorOverview(map)

        ForEach(Array(map.data.encounters.enumerated()), id: \.element.id) { index, boss in
            bossCard(boss, on: map, ordinal: index + 1)
        }

        protocolMastery
    }

    private func sectorOverview(_ map: MapID) -> some View {
        let sector = map.data
        let victories = progress.bestBosses(on: map)
        let count = sector.bosses.count
        let next = MapID.campaignCases.drop(while: { $0 != map }).dropFirst().first

        return panel {
            Text(sector.name)
                .font(.headline)
                .foregroundStyle(Color(hex: sector.accentHex))
                .accessibilityAddTraits(.isHeader)
            if victories == count {
                Text("Сектор пройден · \(victories) из \(count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(IskraStyle.cyan)
            } else if progress.isUnlocked(map) {
                Text("Доступен · Рекорд \(victories) из \(count) за вылазку")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(IskraStyle.cyan)
            } else {
                Label(sector.availabilityNote, systemImage: "lock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            Text(sector.summary)
            if let next {
                Text("Победите всех \(count) за одну вылазку, чтобы открыть сектор «\(next.data.name)».")
            } else {
                Text("Победите всех \(count) за одну вылазку, чтобы завершить кампанию.")
            }
            Text("Указано самое раннее время выхода каждого босса. Следующий появляется после победы над предыдущим.")
                .font(.caption)
                .foregroundStyle(IskraStyle.secondary)
        }
    }

    private func bossCard(_ boss: BossDefinition, on map: MapID, ordinal: Int) -> some View {
        let tint = Color(hex: boss.accentHex)
        let status = progress.bossStatus(boss.id, on: map)
        let notes = CampaignBossBriefing.forEncounter(boss.id, on: map)
        let portrait = UIImage(named: "boss-\(map.rawValue)-\(boss.id.rawValue)")
            ?? UIImage(named: "boss-\(boss.id.rawValue)")

        return panel {
            HStack(alignment: .top, spacing: 11) {
                if !dynamicTypeSize.isAccessibilitySize {
                    Group {
                        if let portrait {
                            Image(uiImage: portrait).resizable().scaledToFit()
                        } else {
                            Image(systemName: "scope").foregroundStyle(tint)
                        }
                    }
                    .frame(width: 48, height: 48)
                    .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(boss.name).font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("Этап \(ordinal) · с \(IskraStyle.elapsed(boss.appearsAt)) · \(statusLabel(status))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(status == .defeated ? IskraStyle.cyan : IskraStyle.secondary)
                    Text(boss.tactic)
                        .fontWeight(.semibold)
                        .foregroundStyle(tint)
                }
            }
            Text(notes?.counterplay ?? EncounterCatalog.advice(for: boss.id, on: map))
            if let unlocks = unlocks(boss.id, on: map) {
                Label(unlocks, systemImage: "key")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            DisclosureGroup("Фазы и награды") {
                VStack(alignment: .leading, spacing: 6) {
                    if let notes {
                        Text(notes.phaseChange)
                    }
                    Text("Шанс издания · \(editionOdds(CampaignRewards.editionOdds(for: .boss(ordinal))))")
                    if ordinal == 4 {
                        Text("Если за вылазку ещё не было изданий и резерв пуст · \(editionOdds(CampaignRewards.editionOdds(for: .boss(ordinal), dry: true)))")
                    }
                }
                .foregroundStyle(IskraStyle.secondary)
                .padding(.top, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .tint(IskraStyle.cyan)
        }
        .accessibilityIdentifier("field-guide-boss-\(map.rawValue)-\(boss.id.rawValue)")
    }

    private var protocolMastery: some View {
        let item = CampaignProtocol.calibration
        let mastery = progress.campaignProtocolMastery
        return panel {
            Label("Протокол «\(item.name)»", systemImage: "scope")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if mastery.isComplete {
                Text("Открыт").foregroundStyle(IskraStyle.cyan)
            } else {
                Text(item.requirement)
                Text("Пройдено секторов \(min(2, mastery.sectorsCleared)) из 2 · Прототипов \(min(2, mastery.prototypesUsed)) из 2")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
            }
            Text(item.effect)
                .foregroundStyle(IskraStyle.secondary)
        }
    }

    @ViewBuilder
    private var operations: some View {
        ForEach(OperationID.allCases) { operation in
            operationCard(operation)
        }
    }

    private func operationCard(_ operation: OperationID) -> some View {
        let data = operation.data
        let record = progress.operationRecord(for: operation)
        return panel {
            Label(data.name, systemImage: operationIcon(operation))
                .font(.headline)
                .foregroundStyle(Color(hex: data.map.data.accentHex))
                .accessibilityAddTraits(.isHeader)
            Text("\(data.map.data.name) · Эвакуация в \(IskraStyle.elapsed(data.duration))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(IskraStyle.secondary)
            Text(data.summary)
            if let condition = progress.operationUnlockNote(for: operation) {
                Label(condition, systemImage: "lock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                if condition != data.unlockNote {
                    Text(data.unlockNote).font(.caption)
                }
            } else {
                Label(record.clears > 0 ? "Выполнена" : "Доступна",
                      systemImage: record.clears > 0 ? "checkmark.circle" : "flag")
                    .foregroundStyle(IskraStyle.cyan)
                    .font(.caption.weight(.semibold))
            }
            Text("Первое выполнение · +\(OperationID.firstClearReward) лома")
                .font(.caption.weight(.semibold))
                .foregroundStyle(IskraStyle.gold)
        }
        .accessibilityIdentifier("field-guide-operation-\(operation.rawValue)")
    }

    private var arenas: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Маршруты площадок конструктора")
                .font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(SupplementalSectorID.allCases) { id in
                supplementalCard(id)
            }
        }
    }

    private func supplementalCard(_ id: SupplementalSectorID) -> some View {
        let definition = id.definition
        let route = definition.route
        return panel {
            Text(definition.name)
                .font(.headline)
                .foregroundStyle(Color(hex: definition.palette.accentHex))
                .accessibilityAddTraits(.isHeader)
            Image("sector-\(id.rawValue)-preview")
                .resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Маршрут к точке «\(route.beaconName)»")
            Label(route.bypassName, systemImage: "arrow.up.right")
                .foregroundStyle(IskraStyle.cyan)
            Label(route.shortcutName, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                .foregroundStyle(IskraStyle.gold)
            Text(definition.hazard.summary).foregroundStyle(IskraStyle.secondary)
            DisclosureGroup("Расписание экспедиции") {
                if let gate = progress.supplementalSectorUnlockNote(for: id) {
                    Label(gate, systemImage: "lock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.secondary)
                } else {
                    Label("Условие открытия экспедиции выполнено", systemImage: "checkmark.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                }
                ForEach(definition.bossSchedule) { fight in
                    LabeledContent(fight.name, value: IskraStyle.elapsed(fight.appearsAt))
                        .font(.footnote)
                        .padding(.top, 5)
                }
            }
            .tint(IskraStyle.secondary)
        }
        .accessibilityIdentifier("field-guide-web-sector-\(id.rawValue)")
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7, content: content)
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    private func statusLabel(_ status: EncounterBossStatus) -> String {
        switch status {
        case .unknown: "Не встречен"
        case .sighted: "Встречен"
        case .defeated: "Повержен"
        }
    }

    private func editionOdds(_ odds: CampaignEditionOdds) -> String {
        [WeaponRarity.rare, .epic, .legendary].map { rarity in
            let percent = odds.percent(for: rarity).formatted(.number.locale(Locale(identifier: "ru_RU")))
            return "\(rarity.displayName) \(percent)%"
        }.joined(separator: " · ")
    }

    private func unlocks(_ boss: BossID, on map: MapID) -> String? {
        switch (map, boss) {
        case (.rust, .hammer):
            "Открывает «\(RobotID.osa.data.name)», протокол «\(CampaignProtocol.reserve.name)» и операцию «\(OperationID.intercept.data.name)»."
        case (.rust, .hive):
            "Открывает протокол «\(CampaignProtocol.repair.name)»."
        case (.cryo, .sluice):
            ChassisPart.core.chassisDefinition.branch(.e).map { "Открывает ветку корпуса «\($0.name)»." }
        case (.orbit, .dockkeeper):
            "Открывает протокол «\(CampaignProtocol.dockDrive.name)»."
        case (.orbit, .warden):
            "Открывает операцию «\(OperationID.distributor.data.name)»."
        case (.hive, .core):
            "Открывает «\(RobotID.omega.data.name)» и протокол «\(CampaignProtocol.coreShield.name)»."
        default:
            nil
        }
    }

    private func operationIcon(_ operation: OperationID) -> String {
        switch operation {
        case .beacon: "antenna.radiowaves.left.and.right"
        case .intercept: "scope"
        case .distributor: "water.waves"
        }
    }

    private enum Page: Hashable {
        case campaign, operations, arenas
    }
}
