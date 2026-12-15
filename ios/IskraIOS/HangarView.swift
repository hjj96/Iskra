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
                Label(profile.progress.scrap.formatted(), systemImage: "hexagon.fill")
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
            runSetup
        }
    }

    private var protocolPickerTitle: String {
        ["Кампания", "Протокол"].map(\.gameLocalized).joined(separator: " · ")
    }

    private var runSetup: some View {
        let goalName = buildGoal?.name.gameLocalized
        let protocolName = campaignProtocol?.name.gameLocalized
        let setupStatus = [
            (showsRunSetup ? "Развёрнуто" : "Свёрнуто").gameLocalized,
            goalName.map { "\("Цель сборки".gameLocalized): \($0)" },
            protocolName.map { "\(protocolPickerTitle): \($0)" }
        ].compactMap { $0 }.joined(separator: ". ")
        return VStack(spacing: 7) {
            Button {
                showsRunSetup.toggle()
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            Image(systemName: "slider.horizontal.3")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 19, height: 16)
                                .foregroundStyle(IskraStyle.cyan)
                                .accessibilityHidden(true)
                        }
                        Text("Цель и протокол").font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Image(systemName: showsRunSetup ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(showsRunSetup ? IskraStyle.cyan : IskraStyle.secondary)
                            .accessibilityHidden(true)
                    }
                    if !showsRunSetup {
                        if let goalName {
                            setupLine("\("Цель сборки".gameLocalized): \(goalName)", symbol: "scope")
                        }
                        if let protocolName {
                            setupLine("\("Кампания".gameLocalized): \(protocolName)", symbol: "shield.lefthalf.filled")
                        }
                    }
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("toggleRunSetup")
            .accessibilityLabel("Цель и протокол")
            .accessibilityValue(setupStatus)
            if showsRunSetup { runSetupChoices }
        }
    }

    @ViewBuilder
    private var runSetupChoices: some View {
        if dynamicTypeSize.isAccessibilitySize {
            setupChoiceColumn
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 7) {
                    setupGoalButton.fixedSize(horizontal: true, vertical: false)
                    setupProtocolButton.fixedSize(horizontal: true, vertical: false)
                }
                setupChoiceColumn
            }
        }
    }

    private var setupChoiceColumn: some View {
        VStack(spacing: 7) {
            setupGoalButton
            setupProtocolButton
        }
    }

    private var setupGoalButton: some View {
        choice("Цель сборки", value: buildGoal?.name ?? "Без цели", icon: "scope", id: "openBuildGoal", compact: true) {
            showPicker(.buildGoal)
        }
        .accessibilityFocused($pickerFocus, equals: .buildGoal)
    }

    private var setupProtocolButton: some View {
        choice(protocolPickerTitle, value: campaignProtocol?.name ?? "Без протокола", icon: "shield.lefthalf.filled",
               id: "openCampaignProtocol", compact: true) { showPicker(.campaignProtocol) }
            .accessibilityFocused($pickerFocus, equals: .campaignProtocol)
    }

    private func setupLine(_ title: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // Spare the full icon column for copy at accessibility sizes.
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 19, height: 13)
                    .foregroundStyle(IskraStyle.cyan)
            }
            Text(title)
                .foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.medium))
        .accessibilityHidden(true)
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
                // Quick sortie receives the build goal, not the campaign protocol.
                if let buildGoal {
                    Label("\("Цель сборки".gameLocalized): \(buildGoal.name.gameLocalized)", systemImage: "scope")
                        .foregroundStyle(IskraStyle.cyan)
                        .accessibilityLabel("Цель сборки")
                        .accessibilityValue(buildGoal.name.gameLocalized)
                        .accessibilityIdentifier("quickSortieBuildGoal")
                }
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
        let accent = Color(hex: map.accentHex)
        let bossRecord = unlocked && !map.bosses.isEmpty
            ? CampaignBossRecord(best: profile.progress.bestBosses(on: map.id), total: map.bosses.count, accent: accent)
            : nil

        return listing(
            name: map.name, detail: map.availabilityNote, available: unlocked, selected: isSelected,
            accessibilityID: "map-\(map.id.rawValue)", bossRecord: bossRecord,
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
        RobotPickerCard(robot: robot, unlocked: profile.progress.isUnlocked(robot.id),
                        selected: selectedRobot.id == robot.id) {
            profile.selectRobot(robot.id)
            picker = nil
        }
    }

    @ViewBuilder
    private func listing<Icon: View>(
        name: String, detail: String, available: Bool, selected: Bool,
        accessibilityID: String, bossRecord: CampaignBossRecord? = nil,
        @ViewBuilder icon: () -> Icon, action: @escaping () -> Void
    ) -> some View {
        let content = HStack(alignment: .center, spacing: 11) {
            icon()
            VStack(alignment: .leading, spacing: 3) {
                Text(name.gameLocalized).font(.headline.weight(.semibold))
                if let bossRecord {
                    bossRecord
                } else {
                    Text(detail.gameLocalized).font(.subheadline).foregroundStyle(IskraStyle.secondary)
                }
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
            gamepadHelp
            helpLine("Движение", "Проведите пальцем в левой части поля. Орудие само наводится и стреляет.", "hand.draw")
            helpLine("Рывок", "Чтобы выбрать направление, потяните палец слева в нужную сторону и, не отпуская, нажмите «Рывок» справа внизу.", "hare.fill")
            helpLine("Овердрайв", "Когда заряд заполнится, активируйте усиление робота.", "bolt.fill")
            helpLine("Бонусы", "Подбирайте опыт, лом и ремонт. При повышении уровня выберите улучшение.", "diamond.fill")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Describes the extended-controller bindings already used in RunView.
    // No detection, pairing prompt or input behavior belongs in this sheet.
    private var gamepadHelp: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                gamepadHelpLine("Движение", "Левый стик или крестовина", "gamecontroller")
                gamepadHelpLine("Рывок", "Правый бампер · RB / R1", "hare.fill")
                gamepadHelpLine("Овердрайв", "Правый триггер · RT / R2", "bolt.fill")
                gamepadHelpLine("Пауза", "Кнопка меню. Нажмите снова, чтобы продолжить.", "pause.fill")
            }
            .padding(.bottom, 8)
        } label: {
            Label("Геймпад", systemImage: "gamecontroller")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .padding(.horizontal, 10)
        .tint(IskraStyle.cyan)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityIdentifier("controlGamepad")
    }

    private func gamepadHelpLine(_ title: String, _ detail: String, _ icon: String) -> some View {
        let copy = detail.gameLocalized
        let tint = icon == "bolt.fill" ? IskraStyle.gold : IskraStyle.cyan
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 19, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.gameLocalized)
                    .font(.subheadline.weight(.semibold))
                gamepadBinding(copy, tint: tint)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func gamepadBinding(_ copy: String, tint: Color) -> some View {
        // Only lift the two exact published suffixes. A translation with
        // different ordering stays whole. Preserve the full spoken detail.
        let original = Text(copy)
            .font(.footnote)
            .foregroundStyle(IskraStyle.secondary)
        let separator = " · "
        if let key = ["RB / R1", "RT / R2"].first(where: { copy.hasSuffix(separator + $0) }),
           copy.dropLast(key.count + separator.count).contains(where: { !$0.isWhitespace }) {
            let words = Text(String(copy.dropLast(key.count + separator.count)))
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityLabel(Text(copy))
            let chord = Text(verbatim: key)
                .font(.caption.monospaced().weight(.bold))
                .foregroundStyle(tint)
                .fixedSize()
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    words.fixedSize()
                    chord
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 2) {
                    words.fixedSize(horizontal: false, vertical: true)
                    chord
                }
                original.fixedSize(horizontal: false, vertical: true)
            }
        } else {
            original.fixedSize(horizontal: false, vertical: true)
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

// Each slot is one boss in the personal best, not a difficulty rating.
private struct CampaignBossRecord: View {
    let best: Int
    let total: Int
    let accent: Color
    @Environment(\.dynamicTypeSize) private var size

    private var spokenRecord: String {
        String(localized: "Боссы") + ". " + String(localized: "Рекорд \(best)/\(total)")
    }

    var body: some View {
        Group {
            if size.isAccessibilitySize || total > 6 || total < 1 || best < 0 || best > total {
                fullRecord
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        bossTally
                        HStack(spacing: 3) {
                            ForEach(0..<total, id: \.self) { index in
                                let slot = RoundedRectangle(cornerRadius: 1.5)
                                let beaten = index < best
                                Group {
                                    if beaten {
                                        slot.fill(accent)
                                    } else {
                                        slot.strokeBorder(IskraStyle.secondary.opacity(0.82), lineWidth: 1)
                                    }
                                }
                                .frame(width: 8, height: 5)
                            }
                        }
                    }
                    .fixedSize()
                    // Drop the decorative slots before asking the record to wrap.
                    bossTally.fixedSize()
                    fullRecord
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(IskraStyle.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenRecord)
    }

    private var bossTally: some View {
        HStack(spacing: 5) {
            Image(systemName: "trophy.fill")
                .font(.caption2.weight(.semibold))
            Text("Боссы")
            Text(verbatim: "\(best.formatted())/\(total.formatted())")
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(IskraStyle.ink)
        }
    }

    private var fullRecord: some View {
        Text(spokenRecord)
            .fixedSize(horizontal: false, vertical: true)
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

private struct RobotPickerCard: View {
    let robot: RobotDefinition
    let unlocked: Bool
    let selected: Bool
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    @Environment(\.layoutDirection) private var direction
    @ScaledMetric(relativeTo: .subheadline) private var markSize: CGFloat = 18

    private var name: String { robot.name.gameLocalized }
    private var role: String { robot.role.gameLocalized }
    private var starter: String {
        if robot.id.prototype.starter == .randomDamaging {
            return String(localized: "На старте — случайное орудие")
        }
        return robot.weaponName.gameLocalized
    }
    private var unlockNote: String { robot.availabilityNote.gameLocalized }
    private var spokenIdentity: String { [name, role, starter].joined(separator: ", ") }

    var body: some View {
        if unlocked {
            Button(action: action) { identity }
                .buttonStyle(PanelAction())
                .accessibilityLabel(spokenIdentity)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("robot-\(robot.id.rawValue)")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                identity
                Divider().overlay(IskraStyle.line)
                    .accessibilityHidden(true)
                Label {
                    Text(unlockNote)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock.fill")
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(IskraStyle.secondary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IskraStyle.panel.opacity(0.70), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([spokenIdentity, String(localized: "Недоступно"), unlockNote].joined(separator: ". "))
            .accessibilityIdentifier("robot-\(robot.id.rawValue)")
        }
    }

    private var portrait: some View {
        let mark = min(22, max(18, markSize))
        return RobotThumbnail(robot: robot.id)
            .frame(width: 56, height: 56)
            .overlay {
                if unlocked && selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [IskraStyle.cyan, IskraStyle.cyan.opacity(0.35), IskraStyle.cyan],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 1.5
                        )
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                // A fixed seat on the thumbnail keeps the name column intact.
                // The mark stays on the outer edge in both layout directions.
                if unlocked && selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: mark * 0.52, weight: .bold))
                        .foregroundStyle(IskraStyle.buttonText)
                        .frame(width: mark, height: mark)
                        .background(IskraStyle.cyan, in: Circle())
                        .overlay { Circle().strokeBorder(IskraStyle.background, lineWidth: 1.5) }
                        .offset(x: direction == .rightToLeft ? 7 : -7, y: -7)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityHidden(true)
    }

    private var identity: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 11))
        return layout {
            portrait
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(role)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Label {
                    Text(starter)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "scope")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(IskraStyle.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
