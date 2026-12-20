import IskraCore
import SwiftUI
import UIKit

enum HangarSection: String, CaseIterable {
    case hangar, workshop, collection

    var title: String {
        switch self {
        case .hangar: "Ангар"
        case .workshop: "Конструктор"
        case .collection: "Коллекция"
        }
    }

    var icon: String {
        switch self {
        case .hangar: "house"
        case .workshop: "wrench.and.screwdriver"
        case .collection: "square.grid.2x2"
        }
    }
}

struct HangarNavigation: View {
    @Binding var selection: HangarSection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 6) {
            ForEach(HangarSection.allCases, id: \.self) { section in
                let selected = section == selection
                Button {
                    selection = section
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: section.icon)
                            .font(.subheadline.weight(.semibold))
                            .accessibilityHidden(true)
                        if !dynamicTypeSize.isAccessibilitySize || selected {
                            Text(section.title.gameLocalized)
                                .font(.caption2.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(selected ? IskraStyle.cyan : IskraStyle.secondary)
                    .background(selected ? IskraStyle.cyan.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title.gameLocalized)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("home-\(section.rawValue)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
        .background(IskraStyle.panel.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Divider().overlay(IskraStyle.line) }
    }
}

@MainActor
struct HangarView: View {
    @ObservedObject var profile: PilotProfile
    @ObservedObject var settings: GameSettingsStore
    @Binding var campaignSelected: Bool
    let coveredByParent: Bool
    let buildGoal: BuildGoal?
    let chassisAchievements: Set<String>
    let selectBuildGoal: (BuildGoal?) -> Bool
    let campaignProtocol: CampaignProtocol?
    let selectCampaignProtocol: (CampaignProtocol?) -> Bool
    let launch: () -> Void
    let launchQuickSortie: () -> Void
    let savedRun: BattleCheckpoint?
    let recoveryWarning: String?
    let isRestoringRun: Bool
    let continueRun: () -> Void
    let cancelRestore: () -> Void
    let openGallery: (() -> Void)?
    let openReadyBuilds: () -> Void
    let openDaily: () -> Void
    let openOperations: () -> Void
    let openAbilityTrials: () -> Void
    let launchExpedition: (SupplementalSectorID) -> Void

    @State private var picker: PickerPage?
    @State private var openedPicker: PickerPage?
    @State private var showsDevelopment = false
    @State private var showsCampaignGuide = false
    @State private var showsExpeditions = false
    @State private var startingNew = false
    @State private var pendingExpedition: SupplementalSectorID?
    @AccessibilityFocusState private var pickerFocus: PickerPage?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var minimumStageHeight: CGFloat = 215

    private var stageCovered: Bool {
        coveredByParent || picker != nil || showsDevelopment || showsCampaignGuide || showsExpeditions || isRestoringRun
    }

    private var selectedRobot: RobotDefinition { profile.progress.selectedRobot.data }
    private var selectedMap: MapDefinition { profile.progress.selectedMap.data }
    var body: some View {
        let stageAssembly = HangarStageAssembly(progress: profile.progress)
        GeometryReader { proxy in
            if proxy.size.width >= 720, proxy.size.height >= 485 {
                HStack(spacing: 30) {
                    RobotStage(assembly: stageAssembly, isCovered: stageCovered, motion: settings.value.motion)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView {
                        VStack(spacing: 16) {
                            header
                            choices
                            if !profile.isSavingAvailable { TemporaryProgressNotice() }
                            launchControls
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: min(proxy.size.width * 0.39, 405))
                }
                .padding(24)
                .frame(maxWidth: 1190)
                .frame(maxWidth: .infinity)
            } else {
                let pinLaunchControls = !dynamicTypeSize.isAccessibilitySize && proxy.size.height >= 485
                ScrollView {
                    VStack(spacing: 11) {
                        header
                        RobotStage(assembly: stageAssembly, isCovered: stageCovered, motion: settings.value.motion)
                            .frame(height: min(445, max(minimumStageHeight, proxy.size.height - (campaignSelected ? 390 : 367))))
                        choices
                        if !profile.isSavingAvailable { TemporaryProgressNotice() }
                        if !pinLaunchControls { launchControls }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .frame(maxWidth: 500)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if pinLaunchControls {
                        launchControls
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .frame(maxWidth: 500)
                            .frame(maxWidth: .infinity)
                            .background(IskraStyle.background)
                    }
                }
            }
        }
        .sheet(item: $picker, onDismiss: restorePickerFocus) { page in
            Group {
                switch page {
                case .upgrades:
                    PermanentUpgradesView(profile: profile)
                case .abilities:
                    AbilityIndexView(openTrials: {
                        picker = nil
                        openedPicker = nil
                        openAbilityTrials()
                    }, openDevelopment: { showsDevelopment = true })
                    .sheet(isPresented: $showsDevelopment) {
                        DevelopmentTreeView(progress: DevelopmentProgress(profile: profile.progress), pilotProgress: profile.progress,
                                            selectedGoal: buildGoal, selectGoal: { selectBuildGoal($0) })
                            .presentationDetents([.large])
                            .presentationDragIndicator(.visible)
                    }
                case .bestiary:
                    EncounterNotebookView(profile: profile)
                case .settings:
                    SettingsView(settings: settings)
                case .buildGoal:
                    BuildGoalPicker(selected: buildGoal, achievements: chassisAchievements,
                                    robot: stageAssembly.robot, chassis: stageAssembly.starter.chassis,
                                    loadout: stageAssembly.starter.loadout,
                                    progress: nil, select: selectBuildGoal)
                case .campaignProtocol:
                    CampaignProtocolPicker(selected: campaignProtocol, unlocked: profile.progress.unlockedCampaignProtocols,
                                           mastery: profile.progress.campaignProtocolMastery,
                                           select: selectCampaignProtocol)
                case .maps, .robots, .controls, .sortie:
                    pickerSheet(page)
                }
            }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 9))
        return layout {
            HStack(spacing: 5) {
                BlueprintMark().frame(width: 24, height: 24)
                Text("ИСКРА")
                    .font(.system(.title2, design: .monospaced, weight: .heavy))
                    .tracking(1.7)
            }
            .foregroundStyle(IskraStyle.cyan)
            .accessibilityLabel("Протокол Искра")
            .accessibilityAddTraits(.isHeader)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .layoutPriority(1)
            HStack(spacing: 9) {
                Spacer(minLength: 0)
                Button {
                    showPicker(.upgrades)
                } label: {
                    Label { Text(profile.progress.scrap.formatted()) } icon: { FieldLootIcon(.scrap) }
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(IskraStyle.gold)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(BlueprintTileAction())
                .accessibilityLabel("Улучшения за лом")
                .accessibilityValue(profile.progress.scrap.formatted())
                .accessibilityIdentifier("permanentUpgrades")
                .accessibilityFocused($pickerFocus, equals: .upgrades)
                Button {
                    showPicker(.controls)
                } label: {
                    Image(systemName: "questionmark")
                }
                .buttonStyle(IconAction())
                .accessibilityLabel("Управление")
                .accessibilityIdentifier("controlHelp")
                .accessibilityFocused($pickerFocus, equals: .controls)
                Button { showPicker(.settings) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Настройки")
                    .accessibilityIdentifier("openSettings")
                    .accessibilityFocused($pickerFocus, equals: .settings)
            }
        }
        .frame(minHeight: 44)
    }

    private var choices: some View {
        VStack(spacing: 4) {
            let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 4),
                                count: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
            LazyVGrid(columns: columns, spacing: 6) {
                shortcut(selectedRobot.name, icon: "cpu", id: "pickRobot") { showPicker(.robots) }
                    .accessibilityLabel("Робот")
                    .accessibilityValue(selectedRobot.name.gameLocalized)
                    .accessibilityFocused($pickerFocus, equals: .robots)
                shortcut("Сборки", icon: "square.stack.3d.up", id: "openHangarReadyBuilds", action: openReadyBuilds)
                    .accessibilityLabel("Готовые сборки")
                    .accessibilityHint("Открывает собранных роботов для испытания и примерки")
                shortcut("Модули", icon: "square.grid.2x2", id: "openAbilityIndex") { showPicker(.abilities) }
                    .accessibilityLabel("Модули и способности")
                    .accessibilityFocused($pickerFocus, equals: .abilities)
                shortcut("Бестиарий", icon: "book.closed", id: "openHangarBestiary") { showPicker(.bestiary) }
                    .accessibilityFocused($pickerFocus, equals: .bestiary)
            }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4))
                : AnyLayout(HStackLayout(spacing: 14))
            layout {
                setupLink(buildGoal?.name, fallback: "Цель сборки", icon: "scope", page: .buildGoal)
                    .accessibilityValue((buildGoal?.name ?? "Без цели").gameLocalized)
                    .accessibilityIdentifier("openBuildGoal")
                if campaignSelected {
                    setupLink(campaignProtocol?.name, fallback: "Протокол", icon: "shield.lefthalf.filled", page: .campaignProtocol)
                        .accessibilityValue((campaignProtocol?.name ?? "Без протокола").gameLocalized)
                        .accessibilityIdentifier("openCampaignProtocol")
                } else {
                    Button(action: openDaily) {
                        Label("Сегодня", systemImage: "calendar")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel("Вылазка дня")
                    .accessibilityIdentifier("openDailySortie")
                }
                if let openGallery {
                    Button(action: openGallery) { Label("Галерея", systemImage: "rectangle.stack.person.crop") }
                        .frame(minHeight: 44)
                        .accessibilityLabel("Галерея сборок")
                        .accessibilityIdentifier("openGallery")
                }
            }
            .font(.subheadline.weight(.semibold))
            if selectedRobot.id.prototype.starter == .randomDamaging {
                Text("На старте — случайное орудие").font(.caption).foregroundStyle(IskraStyle.secondary)
            }
        }
    }

    private func setupLink(_ title: String?, fallback: String, icon: String, page: PickerPage) -> some View {
        Button { showPicker(page) } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).accessibilityHidden(true)
                Text((title ?? fallback).gameLocalized)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true)
            }
            .foregroundStyle(title == nil ? IskraStyle.secondary : IskraStyle.cyan)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fallback.gameLocalized)
        .accessibilityFocused($pickerFocus, equals: page)
    }

    private func shortcut(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(IskraStyle.cyan)
                    .frame(height: 22)
                    .accessibilityHidden(true)
                Text(title.gameLocalized)
                    .font(.caption.weight(.semibold))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.86)
            }
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(BlueprintTileAction())
        .accessibilityIdentifier(id)
    }

    private func showPicker(_ page: PickerPage) {
        openedPicker = page
        picker = page
    }

    private func restorePickerFocus() {
        if let expedition = pendingExpedition {
            pendingExpedition = nil
            openedPicker = nil
            launchExpedition(expedition)
            return
        }
        pickerFocus = openedPicker
        openedPicker = nil
    }

    // Keep a single primary action. Opening mode details never starts or replaces a run.
    private var launchControls: some View {
        VStack(spacing: 6) {
            if let recoveryWarning {
                Text(recoveryWarning.gameLocalized).font(.footnote).foregroundStyle(IskraStyle.gold)
            }
            if let savedRun, !startingNew || isRestoringRun {
                let map = savedRun.setup.map.data.name
                let mode = (savedRun.setup.isQuickSortie ? "Быстрая вылазка" : map).gameLocalized
                Text("\(mode) · \(IskraStyle.elapsed(savedRun.elapsed)) · Ур. \(savedRun.level)")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("savedRunSummary")
                if isRestoringRun {
                    ProgressView("Восстановление вылазки…")
                        .accessibilityIdentifier("restoringSavedRun")
                    Button("Отмена", action: cancelRestore).buttonStyle(PanelAction())
                } else {
                    Button("Продолжить вылазку", action: continueRun)
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("resumeSavedRun")
                    Button("Новая игра") { startingNew = true }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("chooseNewRun")
                }
            } else {
                if savedRun != nil {
                    Button { startingNew = false } label: {
                        Label("К сохранённой вылазке", systemImage: "chevron.left")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("backToSavedRun")
                }
                modePicker
                if campaignSelected {
                    campaignDestination
                } else {
                    sortieDestination
                }
                launchButton
            }
        }
    }

    private var modePicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 2))
            : AnyLayout(HStackLayout(spacing: 2))
        return layout {
            modeButton("Быстрая вылазка", campaign: false)
            modeButton("Кампания", campaign: true)
        }
        .padding(3)
        .background(IskraStyle.panel.opacity(0.64), in: RoundedRectangle(cornerRadius: 12, style: .circular))
    }

    private func modeButton(_ title: String, campaign: Bool) -> some View {
        let selected = campaignSelected == campaign
        return Button {
            campaignSelected = campaign
        } label: {
            Text(title.gameLocalized)
                .font(.subheadline.weight(selected ? .bold : .medium))
                .multilineTextAlignment(.center)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .foregroundStyle(selected ? IskraStyle.cyan : IskraStyle.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected { BlueprintControlSurface(radius: 9, selected: true) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(campaign ? "campaignMode" : "sortieMode")
    }

    private var sortieDestination: some View {
        Button { showPicker(.sortie) } label: {
            HStack(spacing: 7) {
                Image(systemName: "target").foregroundStyle(IskraStyle.cyan)
                Text("Победите трёх боссов")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "info.circle").foregroundStyle(IskraStyle.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Победите трёх боссов")
        .accessibilityHint("Показать маршрут и награды")
        .accessibilityIdentifier("sortieDetails")
        .accessibilityFocused($pickerFocus, equals: .sortie)
    }

    private var campaignDestination: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Button { showPicker(.maps) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "map").foregroundStyle(IskraStyle.cyan)
                        Text(selectedMap.name.gameLocalized).font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Карты кампании")
                .accessibilityValue(selectedMap.name.gameLocalized)
                .accessibilityIdentifier("pickMap")
                .accessibilityFocused($pickerFocus, equals: .maps)
                Button(action: openOperations) { Image(systemName: "flag.checkered") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Операции")
                    .accessibilityIdentifier("openOperations")
            }
            if selectedMap.id == .rust, !profile.progress.isUnlocked(RobotID.osa) {
                Label("Победите Молота в кампании, чтобы открыть ОСУ.", systemImage: "lock.open")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.gold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("campaignOsaUnlock")
            }
        }
    }

    private var launchButton: some View {
        let campaign = campaignSelected
        return Button(action: campaign ? launch : launchQuickSortie) {
            HStack(spacing: 9) {
                Image(systemName: "play.fill").font(.subheadline)
                Text("В бой!")
                if !campaign {
                    Text("5–7 мин").font(.subheadline.monospacedDigit().weight(.semibold))
                        .opacity(0.76)
                }
            }
        }
        .buttonStyle(PrimaryAction())
        .disabled(isRestoringRun || !profile.progress.isUnlocked(selectedRobot.id)
                  || (campaign && !profile.progress.isUnlocked(selectedMap.id)))
        .accessibilityIdentifier(campaign ? "launchRun" : "launchQuickSortie")
        .accessibilityLabel((campaign ? "В бой со стартовой сборкой" : "Быстрая вылазка · 5–7 мин").gameLocalized)
        .accessibilityHint(Text(campaign ? selectedMap.name.gameLocalized + " · " + selectedRobot.name.gameLocalized
             : String(localized: "Ржавые пустоши, три босса, \(selectedRobot.name.gameLocalized)")))
    }

    private var sortieBrief: some View {
        let sector = MapID.rust
        let targets = BattleConfiguration.quickSortieBosses.map { sector.bossDefinition($0).name.gameLocalized }
        return VStack(alignment: .leading, spacing: 12) {
            Label("Победите трёх боссов за 7 минут", systemImage: "target")
                .font(.headline.weight(.bold))
                .foregroundStyle(IskraStyle.cyan)
            Text(sector.data.name.gameLocalized + " · " + targets.joined(separator: " → "))
                .font(.subheadline.weight(.medium))
                .accessibilityIdentifier("quickSortieTargets")
            Text("Лом и привод Молота · без зачёта кампании")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityIdentifier("quickSortieRewards")
            if let best = profile.progress.quickSortieBestTime {
                Text("Лучшее время · \(IskraStyle.elapsed(best))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(IskraStyle.gold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .blueprintPanel()
    }

    private func pickerSheet(_ page: PickerPage) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(page.title.gameLocalized)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(page.accessibilityID)
                Spacer()
                Button { picker = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .padding(.top, 23)
            Divider().overlay(IskraStyle.line)
            ScrollView {
                VStack(spacing: 9) {
                    switch page {
                    case .maps:
                        ForEach(MapID.campaignCases, id: \.self) { mapRow($0.data) }
                        Divider().overlay(IskraStyle.line).padding(.vertical, 4)
                        operationPickerRow
                        Button { showsExpeditions = true } label: {
                            Label("Экспедиции", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(.headline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("mapPickerExpeditions")
                        Button { showsCampaignGuide = true } label: {
                            Label("Районы и боссы", systemImage: "map")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("openCampaignFieldGuide")
                    case .robots:
                        ForEach(RobotID.allCases, id: \.self) { robotRow($0.data) }
                    case .controls:
                        controlHelp
                    case .sortie:
                        sortieBrief
                    case .upgrades, .abilities, .settings, .buildGoal, .campaignProtocol, .bestiary:
                        EmptyView()
                    }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(isPresented: $showsCampaignGuide) {
            CampaignFieldGuideView(progress: profile.progress, back: { showsCampaignGuide = false })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsExpeditions, onDismiss: {
            if pendingExpedition != nil { picker = nil }
        }) {
            SupplementalExpeditionPickerView(progress: profile.progress, robot: profile.progress.selectedRobot) { sector in
                pendingExpedition = sector
                showsExpeditions = false
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { picker = nil }
    }

    private var operationPickerRow: some View {
        Button {
            picker = nil
            openedPicker = nil
            openOperations()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "flag.checkered")
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityHidden(true)
                Text("Операции").font(.headline.weight(.semibold))
                Spacer(minLength: 4)
                Text("6–8 мин")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityIdentifier("mapPickerOperations")
    }

    private func mapRow(_ map: MapDefinition) -> some View {
        let unlocked = profile.progress.isUnlocked(map.id)
        let isSelected = selectedMap.id == map.id
        let detail = unlocked ? String(localized: "Рекорд \(profile.progress.bestBosses(on: map.id))/\(map.bosses.count)") : map.availabilityNote
        let accent = Color(hex: map.accentHex)

        return listing(
            name: map.name, detail: detail, available: unlocked, selected: isSelected,
            accessibilityID: "map-\(map.id.rawValue)",
            icon: {
                Group {
                    if let image = UIImage(named: map.id.landmarkArtwork) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(3)
                    } else {
                        Image(systemName: map.id.iconName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(accent)
                    }
                }
                .frame(width: 43, height: 43)
                .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            },
            action: {
                profile.selectMap(map.id)
                picker = nil
            }
        )
    }

    private func robotRow(_ robot: RobotDefinition) -> some View {
        let unlocked = profile.progress.isUnlocked(robot.id)
        return listing(
            name: robot.name, detail: unlocked ? "\(robot.role) · \(robot.weaponName)" : robot.availabilityNote,
            available: unlocked, selected: selectedRobot.id == robot.id,
            accessibilityID: "robot-\(robot.id.rawValue)",
            icon: {
                RobotThumbnail(robot: robot.id)
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
            },
            action: {
                profile.selectRobot(robot.id)
                picker = nil
            }
        )
    }

    @ViewBuilder
    private func listing<Icon: View>(
        name: String, detail: String, available: Bool, selected: Bool,
        accessibilityID: String, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void
    ) -> some View {
        let content = HStack(alignment: .center, spacing: 11) {
            icon()
            VStack(alignment: .leading, spacing: 3) {
                Text(name.gameLocalized).font(.headline.weight(.semibold))
                Text(detail.gameLocalized).font(.subheadline).foregroundStyle(IskraStyle.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if selected || !available {
                Image(systemName: selected ? "checkmark.circle.fill" : "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? IskraStyle.cyan : IskraStyle.secondary)
                    .accessibilityHidden(true)
            }
        }
        if available {
            Button(action: action) { content }
                .buttonStyle(PanelAction())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(accessibilityID)
        } else {
            content
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(IskraStyle.panel.opacity(0.70), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .combine)
                .accessibilityHint("Недоступно")
                .accessibilityIdentifier(accessibilityID)
        }
    }

    private var controlHelp: some View {
        VStack(alignment: .leading, spacing: 16) {
            helpLine("Движение", "Проведите пальцем в левой части поля. Орудие само наводится и стреляет.", "hand.draw")
            helpLine("Рывок", "Нажмите кнопку рывка, чтобы уйти из зоны атаки.", "chevron.forward.2")
            helpLine("Овердрайв", "Когда заряд заполнится, активируйте усиление робота.", "bolt.fill")
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    lootHint(.experience, "Опыт приближает следующий уровень.")
                    lootHint(.scrap, "Лом можно потратить на улучшения в ангаре.")
                    lootHint(.repair, "Ремонт восстанавливает прочность робота.")
                    lootHint(.attractor, "Магнит притягивает весь опыт на поле.")
                    lootHint(.freeze, "Заморозка ненадолго останавливает врагов.")
                    lootHint(.emp, "ЭМИ наносит урон врагам поблизости.")
                    lootHint(.supply, "В контейнере лежит случайный бонус.")
                    lootHint(.cache, "Разбейте тайник, чтобы забрать бонус.")
                    lootHint(.trophy, "Трофей даёт награду за сильного врага.")
                    lootHint(.largeTrophy, "За босса экспедиции выпадает большой трофей.")
                }
                .padding(.top, 10)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    FieldLootIcon(.experience, side: 20).frame(width: 32, height: 29)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Бонусы").font(.headline)
                        Text("Подбирайте опыт, лом и ремонт. При повышении уровня выберите улучшение.")
                            .foregroundStyle(IskraStyle.secondary)
                    }
                }
            }
            .tint(IskraStyle.cyan)
            .accessibilityIdentifier("fieldLootGuide")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lootHint(_ figure: FieldLootFigure, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            FieldLootIcon(figure, side: 21).frame(width: 29, height: 29)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func helpLine(_ name: String, _ detail: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(IskraStyle.cyan)
                .frame(width: 32, height: 29)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name.gameLocalized).font(.headline)
                Text(detail.gameLocalized).foregroundStyle(IskraStyle.secondary)
            }
        }
    }
}

private enum PickerPage: String, Identifiable {
    case maps, robots, controls, upgrades, abilities, settings, buildGoal, campaignProtocol, bestiary, sortie
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sortie: "Быстрая вылазка"
        case .bestiary: "Бестиарий"
        case .maps: "Карты кампании"
        case .robots: "Роботы"
        case .controls: "Управление"
        case .upgrades: "Улучшения за лом"
        case .abilities: "Модули и способности"
        case .settings: "Настройки"
        case .buildGoal: "Цель сборки"
        case .campaignProtocol: "Тактический протокол"
        }
    }

    var accessibilityID: String {
        switch self {
        case .sortie: "sortieBrief"
        case .bestiary: "encounterNotebook"
        case .maps: "mapPicker"
        case .robots: "robotPicker"
        case .controls: "controlPicker"
        case .upgrades: "permanentUpgradePicker"
        case .abilities: "abilityIndex"
        case .settings: "settings"
        case .buildGoal: "buildGoalPicker"
        case .campaignProtocol: "campaignProtocolPicker"
        }
    }
}

private extension MapID {
    var landmarkArtwork: String {
        switch self {
        case .rust: "rust-press-0"
        case .cryo: "cryo-vent"
        case .neon: "neon-obstacle-2"
        case .orbit: "orbit-beacon-idle"
        case .hive: "hive-geyser"
        case .spillway: "spillway-obstacle-1"
        }
    }

    var iconName: String {
        switch self {
        case .rust: "rectangle.compress.vertical"
        case .cryo: "snowflake"
        case .neon: "building.2"
        case .orbit: "globe.americas"
        case .hive: "hexagon.grid"
        case .spillway: "water.waves"
        }
    }
}

private struct RobotThumbnail: View {
    let robot: RobotID

    var body: some View {
        if let texture = UIImage(named: "robot-\(robot.rawValue)") {
            Image(uiImage: texture).resizable().scaledToFit()
        } else {
            Image(systemName: "cpu")
                .font(.title2)
                .foregroundStyle(IskraStyle.cyan)
        }
    }
}

private struct HangarStageAssembly {
    struct Fitting: Equatable {
        let chassis: ChassisBuild
        let loadout: RobotLoadout
    }

    let robot: RobotID
    let starter: Fitting
    let draft: Fitting?

    @MainActor
    init(progress: PilotProgress) {
        robot = progress.selectedRobot
        let prototype = robot.prototype
        starter = Fitting(chassis: prototype.startingChassis, loadout: prototype.hangarLoadout)

        guard progress.workshopRobot == robot,
              progress.workshopChassis != nil || progress.workshopBlueprint != nil else {
            draft = nil
            return
        }
        let saved = Fitting(chassis: (progress.workshopChassis ?? starter.chassis).forWorkshop(),
                            loadout: progress.workshopBlueprint ?? WorkshopView.defaultLoadout)
        let defaultLook = Fitting(chassis: starter.chassis.forWorkshop(), loadout: starter.loadout)
        draft = saved == defaultLook ? nil : saved
    }
}

@MainActor
private struct RobotStage: View {
    let assembly: HangarStageAssembly
    let isCovered: Bool
    let motion: GameMotionPreference

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var isTrackingDrag = false
    @State private var tour = HangarShowcase()
    @State private var startedAt: Date?
    @State private var elapsed = 0.0
    @State private var angle = Self.initialAngle
    @State private var manualTurn: (start: Double, correction: Double)?
    @State private var dragOrigin: Double?
    @State private var showsDraft = false
    @State private var paused = false
    @State private var ignition: Date?

    private static let initialAngle = -Double.pi / 4

    private var reduced: Bool { voiceOver || motion.reducesMotion(system: systemReducesMotion) }

    private var playing: Bool {
        !reduced && !paused && !showsDraft && dragOrigin == nil && !isCovered && scenePhase == .active && ignition == nil
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing && (ignition == nil || reduced))) { timeline in
            let time = clock(at: timeline.date)
            let frame = tour.frame(at: time)
            let example = preview(frame.finish)
            let base = (showsDraft ? assembly.draft : nil) ?? assembly.starter
            let robot = example?.robot ?? assembly.robot
            let chassis = example?.chassis ?? base.chassis
            let loadout = example?.loadout ?? base.loadout
            let caption = title(for: example)
            let visible = heading(at: time, frame: frame)
            let age = ignition.map { max(0, timeline.date.timeIntervalSince($0)) } ?? 0
            let aim = ReactorMotion.heading(from: visible, at: age, reduceMotion: reduced)
            let stage = HangarStagePose(frame: frame, heading: aim,
                                        moving: playing || dragOrigin != nil || (ignition != nil && !reduced),
                                        mechanics: mechanics(at: timeline.date, time: time, frame: frame),
                                        service: ReactorMotion.service(at: age, reduceMotion: reduced))

            VStack(spacing: 0) {
                GeometryReader { proxy in
                    WorkshopAssemblySurface(robot: robot, chassis: chassis, loadout: loadout, heading: 7,
                                            serpentinePreviewTime: !reduced && chassis.hasBranch(.legs, .g) ? time : nil,
                                            fitsAllHeadings: true, stage: stage) { _, _ in
                        EmptyView()
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(turnGesture(width: proxy.size.width))
                    .onTapGesture { next() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Модель робота \(robot.data.name.gameLocalized)")
                    .accessibilityValue(caption)
                    .accessibilityHint("Смахните вверх или вниз, чтобы повернуть модель")
                    .accessibilityAdjustableAction { direction in
                        hold()
                        switch direction {
                        case .increment: angle += .pi / 4
                        case .decrement: angle -= .pi / 4
                        @unknown default: break
                        }
                    }
                    .accessibilityIdentifier("hangarRobotStage")
                }
                controls(title: caption, isExample: example != nil, reactor: chassis.reactor,
                         canIgnite: frame.transition == 0)
            }
            .onChange(of: frame.next, initial: true) { _, upcoming in
                let sample = preview(upcoming)
                if let fit = LiveMixedHeroFit.match(robot: sample?.robot ?? assembly.robot,
                                                     chassis: sample?.chassis ?? assembly.starter.chassis,
                                                     loadout: sample?.loadout ?? assembly.starter.loadout) {
                    LiveHeroMeshPresentation.prepareMixedHero(fit)
                }
            }
        }
        .task(id: ignition) {
            guard ignition != nil else { return }
            do { try await Task.sleep(for: .seconds(ReactorMotion.cycle)) }
            catch { return }
            if !Task.isCancelled { ignition = nil }
        }
        .onChange(of: isCovered) { _, covered in if covered { ignition = nil } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { ignition = nil } }
        .onChange(of: assembly.robot) { _, _ in
            tour = HangarShowcase()
            selectDraft(false)
            paused = false
        }
        .onChange(of: assembly.draft) { _, draft in
            if draft == nil && showsDraft { selectDraft(false) }
        }
        .onChange(of: isTrackingDrag) { _, tracking in
            if !tracking { dragOrigin = nil }
        }
        .onChange(of: reduced) { _, quiet in
            if quiet { hold() }
        }
        .onChange(of: playing, initial: true) { _, active in
            let now = Date()
            elapsed = clock(at: now)
            startedAt = active ? now : nil
        }
    }

    private func preview(_ finish: ChassisFinish?) -> WorkshopBlueprint? {
        guard !showsDraft, let finish else { return nil }
        return WorkshopReadyBuild.catalog.first { $0.id == finish }?.blueprint
    }

    private func title(for example: WorkshopBlueprint?) -> String {
        if let example { return "Пример".gameLocalized + " · " + example.name.gameLocalized }
        return (showsDraft ? "Примерка сборки" : "Стартовая сборка").gameLocalized
    }

    private func mechanics(at date: Date, time: Double, frame: HangarShowcase.Frame) -> ReactorMotion {
        if let ignition {
            let age = reduced ? 0.9 : max(0, date.timeIntervalSince(ignition))
            return .demonstration(at: age, time: time, reduceMotion: reduced)
        }
        return .active(time: time, charge: 0, impact: frame.glow, boost: 0, reduceMotion: reduced)
    }

    private func controls(title: String, isExample: Bool, reactor: ReactorDrive, canIgnite: Bool) -> some View {
        HStack(spacing: 2) {
            Group {
                if assembly.draft != nil {
                    Menu {
                        Button("Стартовая сборка") { selectDraft(false) }
                        Button("Примерка сборки") { selectDraft(true) }
                    } label: {
                        HStack(spacing: 6) {
                            Text(title)
                            Image(systemName: "chevron.up.chevron.down")
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityLabel("Сборка в ангаре")
                    .accessibilityValue(title)
                    .accessibilityIdentifier("hangarAssemblyPicker")
                } else if isExample {
                    Button { selectDraft(false) } label: {
                        Label(title, systemImage: "arrow.uturn.backward").frame(minHeight: 44)
                    }
                    .accessibilityHint("Вернуть стартовую сборку")
                } else {
                    Text(title)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isExample ? IskraStyle.cyan : IskraStyle.ink)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { ignition = Date() } label: {
                Image(systemName: ignition == nil ? "bolt.circle" : "bolt.circle.fill")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(!canIgnite || ignition != nil)
            .accessibilityLabel("Запустить реактор")
            .accessibilityValue(reactor.code + " · " + reactor.name.gameLocalized)
            .accessibilityIdentifier("hangarIgniteReactor")

            if !reduced && !showsDraft {
                Button {
                    if !paused { hold() }
                    paused.toggle()
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(paused ? "Продолжить показ".gameLocalized : "Приостановить показ".gameLocalized)
                .accessibilityIdentifier("hangarPausePreview")
            }
            Button { next() } label: {
                Image(systemName: "shuffle")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Следующая сборка")
            .accessibilityIdentifier("hangarNextPreview")
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(IskraStyle.cyan)
        .padding(.leading, 5)
    }

    private func turnGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($isTrackingDrag) { _, active, _ in active = true }
            .onChanged { gesture in
                let offset = Double(gesture.translation.width / max(width, 1)) * 2 * .pi
                if let dragOrigin {
                    angle = dragOrigin - offset
                } else if abs(gesture.translation.width) > abs(gesture.translation.height) {
                    hold()
                    if let ignition {
                        angle = ReactorMotion.heading(from: angle, at: Date().timeIntervalSince(ignition),
                                                      reduceMotion: reduced)
                        self.ignition = nil
                    }
                    dragOrigin = angle + offset
                }
            }
            .onEnded { _ in dragOrigin = nil }
    }

    private func clock(at date: Date) -> Double {
        elapsed + (startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    private func heading(at time: Double, frame: HangarShowcase.Frame) -> Double {
        let idle = angle + frame.yaw
        guard let turn = manualTurn else { return idle }
        // A manual skip starts from the actual displayed angle, including
        // any drag. Rejoin the normal orbit before docking the new rig.
        let t = max(0, min(1, (time - turn.start) / HangarShowcase.change))
        return idle + turn.correction * (1 - t * t * (3 - 2 * t))
    }

    private func hold() {
        let t = clock(at: Date())
        angle = heading(at: t, frame: tour.frame(at: t))
        manualTurn = nil
        elapsed = HangarShowcase.seek(from: t, next: false, animate: false)
        startedAt = nil
    }

    private func next() {
        guard dragOrigin == nil else { return }
        ignition = nil
        let now = Date()
        let t = clock(at: now)
        let animate = playing
        guard !animate || tour.frame(at: t).transition == 0 else { return }
        let visible = heading(at: t, frame: tour.frame(at: t))
        let target = HangarShowcase.seek(from: t, next: true, animate: animate)
        let delta = visible - Self.initialAngle - tour.frame(at: target).yaw
        manualTurn = animate ? (target, atan2(sin(delta), cos(delta))) : nil
        showsDraft = false
        elapsed = target
        startedAt = animate ? now : nil
        angle = Self.initialAngle
    }

    private func selectDraft(_ draft: Bool) {
        ignition = nil
        showsDraft = draft
        manualTurn = nil
        elapsed = 0
        angle = Self.initialAngle
        dragOrigin = nil
        startedAt = playing ? Date() : nil
    }
}

extension Color {
    init(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let rgb = UInt32(digits, radix: 16) else {
            self = IskraStyle.cyan
            return
        }
        self.init(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
