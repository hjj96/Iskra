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
    let openOperations: () -> Void
    let openAbilityTrials: () -> Void
    let launchExpedition: (SupplementalSectorID) -> Void

    @State private var picker: PickerPage?
    @State private var openedPicker: PickerPage?
    @State private var showsDevelopment = false
    @State private var showsCampaignGuide = false
    @State private var showsExpeditions = false
    @State private var showsRunSetup = false
    @State private var pendingExpedition: SupplementalSectorID?
    @AccessibilityFocusState private var pickerFocus: PickerPage?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var minimumStageHeight: CGFloat = 166

    private var selectedRobot: RobotDefinition { profile.progress.selectedRobot.data }
    private var selectedMap: MapDefinition { profile.progress.selectedMap.data }
    var body: some View {
        let stageAssembly = HangarStageAssembly(progress: profile.progress)
        GeometryReader { proxy in
            if proxy.size.width >= 720, proxy.size.height >= 485 {
                HStack(spacing: 30) {
                    RobotStage(assembly: stageAssembly, isCovered: picker != nil, motion: settings.value.motion)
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
                        RobotStage(assembly: stageAssembly, isCovered: picker != nil, motion: settings.value.motion)
                            .frame(height: min(445, max(minimumStageHeight, proxy.size.height - 288))
                                   + (stageAssembly.draft == nil ? 0 : 42))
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
                case .maps, .robots, .controls:
                    pickerSheet(page)
                }
            }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "bolt.fill")
                    .font(.subheadline.weight(.bold))
                    .accessibilityHidden(true)
                Text("ИСКРА")
                    .font(.system(.title2, design: .monospaced, weight: .heavy))
                    .tracking(1.7)
            }
            .foregroundStyle(IskraStyle.cyan)
            .accessibilityLabel("Протокол Искра")
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 10)
            Button {
                showPicker(.upgrades)
            } label: {
                Label { Text(profile.progress.scrap.formatted()) } icon: { FieldLootIcon(.scrap) }
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
        }
        .frame(minHeight: 44)
    }

    private var choices: some View {
        VStack(spacing: 7) {
            let roster = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 7))
                : AnyLayout(HStackLayout(spacing: 7))
            roster {
                choice("Робот", value: selectedRobot.name, icon: "cpu", id: "pickRobot", compact: true) { showPicker(.robots) }
                    .accessibilityFocused($pickerFocus, equals: .robots)
                Button(action: openReadyBuilds) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2")
                            .foregroundStyle(IskraStyle.cyan)
                            .frame(width: 19)
                            .accessibilityHidden(true)
                        Text("Готовые сборки")
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 36)
                }
                .buttonStyle(PanelAction())
                .accessibilityHint("Открывает собранных роботов для испытания и примерки")
                .accessibilityIdentifier("openHangarReadyBuilds")
            }
            HStack(spacing: 7) {
                Button {
                    showPicker(.abilities)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "book.closed")
                            .foregroundStyle(IskraStyle.cyan)
                            .frame(width: 19)
                            .accessibilityHidden(true)
                        Text("Все способности").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(IskraStyle.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("openAbilityIndex")
                .accessibilityFocused($pickerFocus, equals: .abilities)
                Button { showPicker(.settings) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Настройки")
                    .accessibilityIdentifier("openSettings")
                    .accessibilityFocused($pickerFocus, equals: .settings)
            }
            Button {
                showsRunSetup.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(IskraStyle.cyan)
                        .frame(width: 19)
                        .accessibilityHidden(true)
                    Text("Цель и протокол").font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    Image(systemName: showsRunSetup ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(IskraStyle.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("toggleRunSetup")
            .accessibilityValue((showsRunSetup ? "Развёрнуто" : "Свёрнуто").gameLocalized)
            if showsRunSetup {
                let setup = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 7))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 7))
                setup {
                    choice("Цель сборки", value: buildGoal?.name ?? "Без цели", icon: "scope", id: "openBuildGoal", compact: true) {
                        showPicker(.buildGoal)
                    }
                    .accessibilityFocused($pickerFocus, equals: .buildGoal)
                    choice("Протокол", value: campaignProtocol?.name ?? "Без протокола", icon: "shield.lefthalf.filled",
                           id: "openCampaignProtocol", compact: true) { showPicker(.campaignProtocol) }
                    .accessibilityFocused($pickerFocus, equals: .campaignProtocol)
                }
            }
        }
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

    private var launchControls: some View {
        VStack(spacing: 7) {
            if let savedRun {
                let map = savedRun.setup.map.data.name
                let mode = (savedRun.setup.isQuickSortie ? "Быстрая вылазка" : map).gameLocalized
                if isRestoringRun {
                    ProgressView("Восстановление вылазки…")
                        .accessibilityIdentifier("restoringSavedRun")
                    Button("Отмена", action: cancelRestore).buttonStyle(PanelAction())
                } else {
                    Button("Продолжить вылазку", action: continueRun)
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("resumeSavedRun")
                }
                Text("\(mode) · \(IskraStyle.elapsed(savedRun.elapsed)) · Ур. \(savedRun.level)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("savedRunSummary")
            }
            if let recoveryWarning {
                Text(recoveryWarning.gameLocalized).font(.footnote).foregroundStyle(IskraStyle.gold)
            }
            VStack(spacing: 3) {
                let sector = MapID.rust
                let targets = BattleConfiguration.quickSortieBosses.map { sector.bossDefinition($0).name.gameLocalized }
                Text(sector.data.name.gameLocalized + " · " + targets.joined(separator: " → "))
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("quickSortieTargets")
                Text("Лом и привод Молота · без зачёта кампании")
                    .foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("quickSortieRewards")
            }
            .font(.caption)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            Button("Быстрая вылазка · 5–7 мин", action: launchQuickSortie)
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("launchQuickSortie")
                .accessibilityHint("Ржавые пустоши, три босса, \(selectedRobot.name.gameLocalized)")
                .disabled(isRestoringRun || !profile.progress.isUnlocked(selectedRobot.id))
            if let best = profile.progress.quickSortieBestTime {
                Text("Лучшее время · \(IskraStyle.elapsed(best))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
            }
            HStack(spacing: 7) {
                choice("Кампания", value: selectedMap.name, icon: "map", id: "pickMap", compact: true) { showPicker(.maps) }
                    .accessibilityFocused($pickerFocus, equals: .maps)
                Button(action: openOperations) { Image(systemName: "flag.checkered") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Операции")
                    .accessibilityIdentifier("openOperations")
                if let openGallery {
                    Button(action: openGallery) { Image(systemName: "rectangle.stack.person.crop") }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Галерея сборок")
                        .accessibilityIdentifier("openGallery")
                }
            }
            if selectedMap.id == .rust, !profile.progress.isUnlocked(RobotID.osa) {
                Label("Победите Молота в кампании, чтобы открыть ОСУ.", systemImage: "lock.open")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.gold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("campaignOsaUnlock")
            }
            if selectedRobot.id.prototype.starter == .randomDamaging {
                Text("На старте — случайное орудие")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("В бой со стартовой сборкой", action: launch)
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("launchRun")
                .accessibilityHint("\(selectedMap.name.gameLocalized), \(selectedRobot.name.gameLocalized)")
                .disabled(isRestoringRun || !profile.progress.isUnlocked(selectedMap.id) || !profile.progress.isUnlocked(selectedRobot.id))
        }
    }

    private func choice(_ name: String, value: String, icon: String, id: String, compact: Bool = false,
                        action: @escaping () -> Void) -> some View {
        let stacked = compact || dynamicTypeSize.isAccessibilitySize
        let fields = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 8))
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.cyan)
                    .frame(width: 19)
                    .accessibilityHidden(true)
                fields {
                    Text(name.gameLocalized)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                    if !stacked { Spacer(minLength: 2) }
                    Text(value.gameLocalized)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(stacked ? .leading : .trailing)
                        .layoutPriority(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !compact {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(IskraStyle.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityLabel(name.gameLocalized)
        .accessibilityValue(value.gameLocalized)
        .accessibilityIdentifier(id)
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
                    case .upgrades, .abilities, .settings, .buildGoal, .campaignProtocol:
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
    case maps, robots, controls, upgrades, abilities, settings, buildGoal, campaignProtocol
    var id: String { rawValue }

    var title: String {
        switch self {
        case .maps: "Карты кампании"
        case .robots: "Роботы"
        case .controls: "Управление"
        case .upgrades: "Улучшения за лом"
        case .abilities: "Все способности"
        case .settings: "Настройки"
        case .buildGoal: "Цель сборки"
        case .campaignProtocol: "Тактический протокол"
        }
    }

    var accessibilityID: String {
        switch self {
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
        let loadout: RobotLoadout
        switch prototype.starter {
        case .fixed: loadout = prototype.startingLoadout()
        case .randomDamaging: loadout = RobotLoadout()
        }
        starter = Fitting(chassis: prototype.startingChassis, loadout: loadout)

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
    @GestureState private var isTrackingDrag = false
    @State private var angle = Self.initialAngle
    @State private var dragOrigin: Double?
    @State private var lastInteraction = Date()
    @State private var showsDraft = false

    private static let headingCount = 8
    private static let tau = 2 * Double.pi
    private static let headingStep = tau / Double(headingCount)
    private static let initialAngle = -headingStep
    private static let turnSpeed = 0.42

    private var turnsAutomatically: Bool {
        !motion.reducesMotion(system: systemReducesMotion) && !isCovered && scenePhase == .active
    }

    private var fittingTitle: String {
        showsDraft && assembly.draft != nil ? "Примерка сборки" : "Стартовая сборка"
    }

    private var assemblyPicker: some View {
        Picker("Сборка в ангаре", selection: $showsDraft) {
            Text("Стартовая").tag(false)
            Text("Примерка сборки").tag(true)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if assembly.draft != nil {
                if dynamicTypeSize.isAccessibilitySize {
                    Menu {
                        assemblyPicker
                    } label: {
                        Label(fittingTitle, systemImage: "chevron.up.chevron.down")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityLabel("Сборка в ангаре")
                    .accessibilityValue(fittingTitle.gameLocalized)
                    .accessibilityIdentifier("hangarAssemblyPicker")
                } else {
                    assemblyPicker
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("hangarAssemblyPicker")
                }
            } else {
                Text(fittingTitle.gameLocalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.secondary)
            }
            GeometryReader { proxy in
                let fitting = (showsDraft ? assembly.draft : nil) ?? assembly.starter
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !turnsAutomatically)) { timeline in
                    let visibleAngle = turnAngle(at: timeline.date, automatic: turnsAutomatically)
                    WorkshopAssemblySurface(robot: assembly.robot, chassis: fitting.chassis, loadout: fitting.loadout,
                                            heading: Self.heading(at: visibleAngle), fitsAllHeadings: true) { _, _ in
                        EmptyView()
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .updating($isTrackingDrag) { _, active, _ in active = true }
                        .onChanged { gesture in
                            let offset = Double(gesture.translation.width / max(proxy.size.width, 1)) * Self.tau
                            if let dragOrigin {
                                angle = dragOrigin - offset
                            } else if abs(gesture.translation.width) > abs(gesture.translation.height) {
                                let displayed = turnAngle(at: Date(), automatic: turnsAutomatically)
                                dragOrigin = displayed + offset
                                angle = displayed
                            }
                        }
                        .onEnded { _ in finishDrag() }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Модель робота \(assembly.robot.data.name.gameLocalized)")
                .accessibilityValue(fittingTitle.gameLocalized)
                .accessibilityHint("Смахните вверх или вниз, чтобы повернуть модель")
                .accessibilityAdjustableAction { direction in
                    let displayed = turnAngle(at: Date(), automatic: turnsAutomatically)
                    switch direction {
                    case .increment: angle = displayed + Self.headingStep
                    case .decrement: angle = displayed - Self.headingStep
                    @unknown default: return
                    }
                    lastInteraction = Date()
                }
                .accessibilityIdentifier("hangarRobotStage")
            }
        }
        .onChange(of: assembly.robot) { _, _ in
            showsDraft = false
            angle = Self.initialAngle
            dragOrigin = nil
            lastInteraction = Date()
        }
        .onChange(of: assembly.draft != nil) { _, hasDraft in
            if !hasDraft { showsDraft = false }
        }
        .onChange(of: isTrackingDrag) { _, tracking in
            if !tracking { finishDrag() }
        }
        .onChange(of: turnsAutomatically) { wasTurning, _ in
            let now = Date()
            if wasTurning { angle = turnAngle(at: now, automatic: true) }
            lastInteraction = now
        }
    }

    private static func heading(at angle: Double) -> Int {
        let turn = Int((angle.truncatingRemainder(dividingBy: tau) / headingStep).rounded())
        return (turn + headingCount) % headingCount
    }

    private func finishDrag() {
        guard dragOrigin != nil else { return }
        dragOrigin = nil
        lastInteraction = Date()
    }

    private func turnAngle(at date: Date, automatic: Bool) -> Double {
        guard automatic, dragOrigin == nil else { return angle }
        return angle + max(0, date.timeIntervalSince(lastInteraction) - 0.8) * Self.turnSpeed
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
