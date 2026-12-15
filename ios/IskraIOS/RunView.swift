import Combine
import GameController
import IskraCore
import SpriteKit
import SwiftUI
import UIKit

@MainActor
struct RunView: View {
    let request: RunRequest
    let isSavingAvailable: Bool
    let music: BattleMusic
    let settings: GameSettings
    let pilotProgress: PilotProgress?
    let onBuildGoalChange: (BuildGoal?) -> Void
    let onSaveWorkshopRunBuild: (WorkshopBlueprint) -> Bool
    let onStartFriendBenchmark: (WorkshopBlueprint) -> Void
    let onPracticeBuild: (LastCombatBuild) -> Void
    let onNextMap: (MapID) -> Void
    let onRetry: (BuildGoal?) -> Void
    let onReturn: () -> Void

    @StateObject private var presentation: RunPresentation
    @State private var confirmWithdrawal = false
    @State private var isChoosingBanish = false
    @State private var showsBuildGoalPicker = false
    @State private var showsDevelopment = false
    @State private var inspection: Inspection?
    @State private var buildToSave: WorkshopRunBuild?
    @State private var buildToShare: RunBuildShare?
    @State private var showsWinningBuild = false
    @State private var showsShareError = false
    @State private var copiedFriendCode = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var focus: BattleFocus?

    init(
        request: RunRequest,
        isSavingAvailable: Bool,
        music: BattleMusic,
        settings: GameSettings = .init(),
        pilotProgress: PilotProgress? = nil,
        restoredRun: RestoredCampaignRun? = nil,
        checkpointsEnabled: Bool = false,
        saveCheckpoint: @escaping (SavedCampaignRun, Bool) -> Void = { _, _ in },
        onResult: @escaping (BattleResult) -> [RobotID],
        onOperationResult: @escaping (OperationResult) -> OperationSettlement? = { _ in nil },
        onExpeditionResult: @escaping (BattleResult) -> (SupplementalExpeditionSettlement?, [RobotID]) = { _ in (nil, []) },
        onEditionDiscoveries: @escaping ([CampaignEditionFind]) -> Void = { _ in },
        onAssemblyDiscoveries: @escaping (Set<String>) -> Void = { _ in },
        onHammerDriveDiscovery: @escaping () -> Void = {},
        onSnakeDriveDiscovery: @escaping () -> Void = {},
        onSpiderDriveDiscovery: @escaping () -> Void = {},
        onPrototypeMilestones: @escaping (Set<PrototypeMilestone>) -> [RobotID] = { _ in [] },
        onEncounterDiscoveries: @escaping (EncounterObservation) -> Void = { _ in },
        onBuildGoalChange: @escaping (BuildGoal?) -> Void,
        onSaveWorkshopRunBuild: @escaping (WorkshopBlueprint) -> Bool,
        onStartFriendBenchmark: @escaping (WorkshopBlueprint) -> Void = { _ in },
        onPracticeBuild: @escaping (LastCombatBuild) -> Void,
        onNextMap: @escaping (MapID) -> Void,
        onRetry: @escaping (BuildGoal?) -> Void,
        onReturn: @escaping () -> Void
    ) {
        self.request = request
        self.isSavingAvailable = isSavingAvailable
        self.music = music
        self.settings = settings
        self.pilotProgress = pilotProgress
        self.onBuildGoalChange = onBuildGoalChange
        self.onSaveWorkshopRunBuild = onSaveWorkshopRunBuild
        self.onStartFriendBenchmark = onStartFriendBenchmark
        self.onPracticeBuild = onPracticeBuild
        self.onNextMap = onNextMap
        self.onRetry = onRetry
        self.onReturn = onReturn
        _presentation = StateObject(wrappedValue: RunPresentation(request: request, restoredRun: restoredRun,
                                                                   checkpointsEnabled: checkpointsEnabled,
                                                                   saveCheckpoint: saveCheckpoint, saveOutcome: onResult,
                                                                   saveDiscoveries: onEditionDiscoveries,
                                                                   knownAssemblies: pilotProgress?.discoveredChassisAssemblies ?? [],
                                                                   saveAssemblies: onAssemblyDiscoveries,
                                                                   discoverHammerDrive: onHammerDriveDiscovery,
                                                                   discoverSnakeDrive: onSnakeDriveDiscovery,
                                                                   discoverSpiderDrive: onSpiderDriveDiscovery,
                                                                   saveMilestones: onPrototypeMilestones,
                                                                   saveEncounters: onEncounterDiscoveries,
                                                                   saveOperation: onOperationResult,
                                                                   saveExpedition: onExpeditionResult))
    }

    var body: some View {
        ZStack {
            SpriteView(scene: presentation.scene, preferredFramesPerSecond: 60, options: [.ignoresSiblingOrder])
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .allowsHitTesting(!isOverlayOpen)

            battleControls
                .allowsHitTesting(!isOverlayOpen)
                .accessibilityHidden(isOverlayOpen)

            if let result = presentation.result {
                curtain(scrolls: false) {
                    resultPanel(result)
                }
            } else if let inspection {
                RunBlueprintView(robot: request.robot, chassis: inspection.chassis, loadout: inspection.loadout,
                                 hud: inspection.hud, map: inspection.map, returnTitle: inspection.origin.title,
                                 choosingPart: presentation.choosingChassisPart,
                                 selectGoal: { refreshBlueprint(after: setDevelopmentGoal($0)) },
                                 selectPlan: { refreshBlueprint(after: presentation.setEvolutionPlan($0)) },
                                 clearGoal: {
                                     guard refreshBlueprint(after: presentation.setBuildGoal(nil)) else { return false }
                                     onBuildGoalChange(nil)
                                     return true
                                 },
                                 equipFamily: { family in
                                     presentation.scene.selectChassisFamily(family)
                                     return refreshBlueprint(after: presentation.scene.currentSnapshot.chassis?.resolvedFormAppearance.family == family)
                                 },
                                 close: closeBlueprint)
            } else if presentation.isPaused {
                curtain(scrolls: false) {
                    if let practice = request.startingModulePractice {
                        modulePracticePausePanel(practice)
                    } else {
                        pausePanel
                    }
                }
            } else if presentation.hammerSalvagePending {
                if presentation.hammerSalvageReady {
                    curtain { hammerDrivePanel }
                }
            } else if presentation.snakeSalvagePending {
                if presentation.snakeSalvageReady {
                    curtain { snakeDrivePanel }
                }
            } else if presentation.spiderSalvagePending {
                if presentation.spiderSalvageReady {
                    curtain { spiderDrivePanel }
                }
            } else if presentation.hasChoices {
                curtain {
                    upgradePanel
                }
            }
        }
        .foregroundStyle(IskraStyle.ink)
        .onChange(of: settings, initial: true) { _, value in
            presentation.scene.applyGameSettings(value)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase != .active {
                if presentation.isPaused { presentation.scene.flushCheckpoint() }
                else { presentation.pause() }
            }
        }
        .onChange(of: allowsGamepadInput, initial: true) { _, enabled in
            presentation.setGamepadEnabled(enabled)
        }
        .onChange(of: isOverlayOpen) { _, isOpen in
            if !isOpen { focus = .pauseButton }
        }
        .onChange(of: presentation.armoryChoices) { _, _ in isChoosingBanish = false }
        .onChange(of: presentation.hud.boss != nil, initial: true) { _, isBossFight in
            if presentation.result == nil { music.select(isBossFight ? .boss : .battle) }
        }
        .onChange(of: presentation.result != nil) { _, hasResult in
            if hasResult { music.select(.hangar) }
        }
        .onChange(of: isMusicSoftened, initial: true) { _, softened in
            music.setSoftened(softened)
        }
        .onAppear {
            presentation.publishRestoredSnapshot()
            presentation.setGamepadEnabled(allowsGamepadInput)
            if scenePhase == .active, !presentation.isPaused { presentation.scene.setSuspended(false) }
        }
        .onDisappear {
            presentation.setGamepadEnabled(false)
            presentation.scene.setSuspended(true)
        }
        .sheet(isPresented: $showsBuildGoalPicker, onDismiss: {
            if presentation.isPaused { focus = .buildGoalButton }
        }) {
            BuildGoalPicker(selected: presentation.buildGoal?.goal, achievements: request.chassisAchievements,
                            robot: request.robot, chassis: presentation.chassis, loadout: presentation.loadout,
                            progress: presentation.buildGoalProgress(for:)) { goal in
                guard presentation.setBuildGoal(goal) else { return false }
                onBuildGoalChange(goal)
                return true
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsDevelopment, onDismiss: {
            if presentation.isPaused { focus = .developmentButton }
        }) {
            let snapshot = presentation.scene.currentSnapshot
            let progress = DevelopmentProgress(snapshot: snapshot, achievements: request.chassisAchievements,
                                               isPractice: request.isPractice,
                                               knownEvolutions: pilotProgress?.discoveredEvolutions ?? [],
                                               knownEditions: pilotProgress?.discoveredEditionKeys ?? [])
            DevelopmentTreeView(progress: progress, selectedGoal: snapshot.buildGoal?.goal,
                                selectGoal: request.isCampaign ? setDevelopmentGoal : nil,
                                canSelectGoal: request.isCampaign ? canSelectDevelopmentGoal : nil,
                                evolutionPlans: snapshot.evolutionPlans,
                                selectEvolution: request.isCampaign ? presentation.setEvolutionPlan : nil)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $buildToSave, onDismiss: {
            focus = presentation.result == nil ? .pauseBuildSave : .resultBuildSave
        }) { capture in
            RunBuildSaveView(build: capture, isSavingAvailable: isSavingAvailable, save: onSaveWorkshopRunBuild)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $buildToShare, onDismiss: {
            if presentation.result != nil { focus = .resultBuildShare }
        }) { share in
            RunBuildShareOptions(share: share)
        }
        .alert("Не удалось подготовить чертёж", isPresented: $showsShareError) {
            Button("Закрыть", role: .cancel) {}
        }
        .alert("\(withdrawActionTitle.gameLocalized)?", isPresented: $confirmWithdrawal) {
            Button("Остаться", role: .cancel) {}
            Button("Закончить", role: .destructive) { presentation.withdraw() }
                .accessibilityIdentifier("confirmQuit")
        } message: {
            if request.startingOperation != nil {
                Text("Попытка попадёт в статистику операции.")
            } else {
                Text((request.isPractice ? "Результат останется на полигоне." : isSavingAvailable ? "Собранный лом и результат сохранятся." : "Собранный лом и результат останутся в этой сессии.").gameLocalized)
            }
        }
    }

    private var isOverlayOpen: Bool {
        presentation.isPaused || presentation.result != nil || presentation.hasChoices || presentation.bossSalvagePending
    }

    private var allowsGamepadInput: Bool {
        scenePhase == .active && inspection == nil && !confirmWithdrawal && !showsBuildGoalPicker
            && !showsDevelopment && buildToSave == nil
    }

    private var isMusicSoftened: Bool {
        presentation.result == nil && isOverlayOpen
    }

    private var battleControls: some View {
        GeometryReader { viewport in
            // Transparent space must still send drags to SpriteKit.
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .overlay(alignment: .top) {
                    battleHUD(compact: viewport.size.width < 375)
                        .padding(.horizontal, 12).padding(.top, 4)
                        .background {
                            GeometryReader { header in
                                Color.clear.preference(key: CombatControlInsetsKey.self, value: .init(
                                    top: header.size.height + viewport.safeAreaInsets.top
                                ))
                            }
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 8) {
                        equipmentDock
                        Spacer(minLength: 0)
                        combatActions(compact: viewport.size.width < 375).layoutPriority(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .background {
                        GeometryReader { dock in
                            Color.clear.preference(key: CombatControlInsetsKey.self, value: .init(
                                bottom: dock.size.height + viewport.safeAreaInsets.bottom
                            ))
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onPreferenceChange(CombatControlInsetsKey.self) { insets in
            presentation.scene.setCombatControlInsets(top: insets.top, bottom: insets.bottom)
        }
    }

    private enum InspectionOrigin {
        case combat, pause, choice

        var title: String {
            switch self {
            case .combat: "В бой"
            case .pause: "К паузе"
            case .choice: "К улучшениям"
            }
        }
    }

    // The combat HUD is throttled. Read all card data from one simulation tick.
    private struct Inspection {
        let origin: InspectionOrigin
        let chassis: ChassisBuild
        let loadout: RobotLoadout
        let hud: BattleHUD
        var map: RunBlueprint
    }

    private var canInspect: Bool { presentation.loadout != nil && presentation.chassis != nil }

    private var equipmentDock: some View {
        VStack(alignment: .leading, spacing: 0) {
            robotCardButton("runRobotCard")
            // Keep individual cooldowns available to VoiceOver while extending
            // the same touch target across the equipment strip.
            CombatEquipmentHUD(weapons: presentation.weaponCycles)
                .overlay {
                    if canInspect {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(perform: openBlueprint)
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    @ViewBuilder
    private func robotCardButton(_ id: String) -> some View {
        if canInspect {
            Button(action: openBlueprint) {
                HStack(spacing: 5) {
                    Image(systemName: "cube")
                    if !dynamicTypeSize.isAccessibilitySize {
                        Text("Робот").font(.caption.weight(.bold))
                    }
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(IskraStyle.cyan)
                .padding(.horizontal, 9)
                .frame(minWidth: 44, minHeight: 34)
                .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(IskraStyle.cyan.opacity(0.54)) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Карточка робота")
            .accessibilityHint("Открывает карту развития на паузе")
            .accessibilityIdentifier(id)
        }
    }

    private func openBlueprint() {
        let snapshot = presentation.scene.currentSnapshot
        guard scenePhase == .active, inspection == nil, snapshot.result == nil,
              let chassis = snapshot.chassis, let loadout = snapshot.loadout else { return }
        let origin: InspectionOrigin = presentation.isPaused ? .pause : presentation.hasChoices ? .choice : .combat
        // Suspend before constructing the map. This also clears pending touch
        // and controller input, resets the scene clock and saves a checkpoint.
        presentation.setGamepadEnabled(false)
        presentation.pause()
        inspection = Inspection(origin: origin, chassis: chassis, loadout: loadout, hud: snapshot.hud,
                                map: RunBlueprint(snapshot: snapshot, achievements: request.chassisAchievements))
    }

    private func refreshBlueprint(after accepted: Bool) -> Bool {
        guard accepted else { return false }
        let snapshot = presentation.scene.currentSnapshot
        guard let origin = inspection?.origin, let chassis = snapshot.chassis, let loadout = snapshot.loadout else { return false }
        inspection = Inspection(origin: origin, chassis: chassis, loadout: loadout, hud: snapshot.hud,
                                map: RunBlueprint(snapshot: snapshot, achievements: request.chassisAchievements))
        return true
    }

    private func closeBlueprint() {
        guard scenePhase == .active, let origin = inspection?.origin else { return }
        inspection = nil
        // The choice screen owns its own simulation freeze. Resume only the
        // additional manual pause introduced when opening this inspection.
        if origin != .pause { resumeRun() }
    }

    private func battleHUD(compact: Bool) -> some View {
        let hud = presentation.hud
        let shortLabels = compact && !dynamicTypeSize.isAccessibilitySize
        let hp = hud.health / max(1, hud.maxHealth)
        let critical = hp <= 0.25
        let chassisTint = critical ? IskraStyle.danger : hp <= 0.55 ? IskraStyle.gold : Color(hex: "#74E2B2")
        let expedition = presentation.scene.currentSnapshot.supplementalExpedition
        return VStack(spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 7) {
                    runCounters(hud)
                    let meters = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
                    meters {
                        VStack(alignment: .leading, spacing: 4) {
                            IntegrityDigits(current: Int(hud.health.rounded(.up)), maximum: Int(hud.maxHealth),
                                            ceiling: Int(hud.maxHealth.rounded(.up)), critical: critical)
                            InterfaceMeter(progress: hp, color: chassisTint, thickness: shortLabels ? 5 : 6)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Прочность")
                        .accessibilityValue("\(Int(hud.health.rounded(.up))) из \(Int(hud.maxHealth))")
                        VStack(alignment: .leading, spacing: 4) {
                            Label(shortLabels ? "Ур. \(hud.level)" : "Уровень \(hud.level)", systemImage: "diamond.fill")
                            InterfaceMeter(progress: hud.experienceProgress, color: IskraStyle.cyan, thickness: shortLabels ? 4 : 5)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Уровень \(hud.level)")
                        .accessibilityValue("\(Int(hud.experienceProgress * 100)) процентов опыта")
                    }
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(IskraStyle.secondary)
                    if hud.playerChilled {
                        Label("Ход замедлен", systemImage: "snowflake")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(IskraStyle.cyan)
                            .accessibilityIdentifier("playerChilled")
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, shortLabels ? 6 : 8)
                .background(IskraStyle.background.opacity(0.88), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder((critical ? IskraStyle.danger : IskraStyle.line).opacity(critical ? 0.62 : 0.80))
                }
                .allowsHitTesting(false)

                Button { presentation.pause() } label: { Image(systemName: "pause.fill") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Пауза")
                    .accessibilityIdentifier("pauseRun")
                    .accessibilityFocused($focus, equals: .pauseButton)
            }

            if let boss = hud.boss {
                VStack(alignment: .leading, spacing: 4) {
                    BossStatusHeading(name: (expedition?.activeBoss?.name ?? request.map.bossDefinition(boss).name).gameLocalized,
                                      phase: hud.bossPhase, vulnerable: hud.bossVulnerable)
                    InterfaceMeter(progress: hud.bossHealth, color: hud.bossVulnerable ? IskraStyle.gold : IskraStyle.danger, thickness: 4)
                    if let transition = hud.bossTransition {
                        Label((transition.kind == .arrival ? "Высадка" : "Смена фазы").gameLocalized,
                              systemImage: transition.kind == .arrival ? "arrow.down.to.line" : "shield.lefthalf.filled")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IskraStyle.gold)
                    } else if let cue = hud.bossCue {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Image(systemName: cue.stage == .wind ? "exclamationmark.triangle" : cue.stage == .recover ? "scope" : "bolt.fill")
                                .accessibilityHidden(true)
                            Text(cue.title.gameLocalized)
                            if let beat = cue.beat {
                                Text("\(beat)/\(cue.beatCount)")
                                    .monospacedDigit()
                                    .accessibilityLabel("Удар \(beat) из \(cue.beatCount)")
                            }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(cue.stage == .active ? IskraStyle.danger : IskraStyle.gold)
                        Text(cue.hint.gameLocalized)
                            .font(.caption)
                            .foregroundStyle(IskraStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .combine)
                .accessibilityValue(hud.bossHealth > 0 && hud.bossHealth < 0.01
                    ? Text("Менее 1% прочности")
                    : Text("\(Int(hud.bossHealth * 100)) процентов прочности"))
                .accessibilityIdentifier("battleBossStatus")
                .allowsHitTesting(false)
            }

            if let assembly = presentation.chassisAssembly, assembly.showsRunNotice {
                assemblyNotice(assembly)
            } else if let mount = presentation.recentHammerDrive, !hud.prioritizesBossHUD {
                Label("Привод Молота · \(mount.title.gameLocalized)", systemImage: "wrench.and.screwdriver")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(IskraStyle.background.opacity(0.94), in: Capsule())
                    .accessibilityIdentifier("hammerDriveInstalled")
                    .allowsHitTesting(false)
            }

            if !hud.prioritizesBossHUD {
                if hud.fieldFreezeRemaining > 0 || presentation.relaySurgeSeconds > 0 {
                    let effectsLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                        : AnyLayout(HStackLayout(spacing: 10))
                    effectsLayout {
                        if hud.fieldFreezeRemaining > 0 {
                            Label("Стоп-кадр", systemImage: "snowflake")
                                .foregroundStyle(IskraStyle.cyan)
                                .accessibilityValue("\(Int(hud.fieldFreezeRemaining.rounded(.up))) с")
                        }
                        if presentation.relaySurgeSeconds > 0 {
                            Label("Урон +25% · \(presentation.relaySurgeSeconds) с", systemImage: "bolt.fill")
                                .foregroundStyle(IskraStyle.gold)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 9))
                    .allowsHitTesting(false)
                }

                if let trophy = presentation.recentExpeditionTrophy {
                    fieldTrophyNotice(trophy, title: "Золотой трофей", accessibilityID: "supplementalExpeditionTrophyNotice")
                } else if let trophy = presentation.recentOperationTrophy {
                    fieldTrophyNotice(trophy, title: "Трофей элиты", accessibilityID: "operationTrophyNotice")
                } else if let edition = presentation.recentEdition {
                    editionNotice(edition)
                } else if presentation.recentHammerDrive == nil,
                          let assembly = presentation.chassisAssembly, !assembly.showsRunNotice {
                    Label("Монтаж", systemImage: "wrench.and.screwdriver")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(IskraStyle.background.opacity(0.94), in: Capsule())
                        .accessibilityIdentifier("compactChassisAssemblyNotice")
                        .allowsHitTesting(false)
                } else if presentation.recentHammerDrive == nil, let pulse = presentation.recentStatusReaction {
                    Label(pulse.reaction.displayName.gameLocalized, systemImage: "sparkles")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: pulse.reaction.colorHex))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(IskraStyle.background.opacity(0.94), in: Capsule())
                        .allowsHitTesting(false)
                } else if presentation.recentHammerDrive == nil, let pulse = presentation.recentWeaponLink {
                    let name = pulse.link?.displayName ?? pulse.technique?.displayName ?? ""
                    let tint = pulse.link?.colorHex ?? pulse.technique?.colorHex
                    Label(name.gameLocalized, systemImage: "link")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tint.map { Color(hex: $0) } ?? IskraStyle.cyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(IskraStyle.background.opacity(0.94), in: Capsule())
                        .allowsHitTesting(false)
                }

                if let operation = presentation.operation {
                    operationHUD(operation)
                } else if let expedition {
                    if expedition.activeBoss == nil { expeditionHUD(expedition) }
                } else if let arena = presentation.scene.currentSnapshot.supplementalArena {
                    supplementalArenaHUD(arena)
                } else if presentation.beaconIsNewlyLinked || !presentation.campaignRouteObjectives.isEmpty {
                    campaignRouteHUD
                }
            }
        }
    }

    private struct IntegrityDigits: View {
        let current: Int
        let maximum: Int
        let ceiling: Int
        let critical: Bool

        var body: some View {
            // Reserve the widest normal numerator, not a hard-coded digit count.
            // Never clamp an actual overheal or alter the authored rounding.
            let amount = ZStack(alignment: .trailing) {
                Text(max(ceiling, current), format: .number)
                    .hidden()
                    .accessibilityHidden(true)
                Text(current, format: .number)
            }
            let denominator = HStack(spacing: 3) {
                Text(verbatim: "/")
                Text(maximum, format: .number)
            }
            return HStack(spacing: 4) {
                ZStack {
                    // Hold the larger symbol footprint across the 25% boundary.
                    Image(systemName: critical ? "shield.fill" : "exclamationmark.shield.fill")
                        .hidden()
                    Image(systemName: critical ? "exclamationmark.shield.fill" : "shield.fill")
                }
                .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 3) { amount; denominator }.fixedSize()
                    VStack(alignment: .trailing, spacing: 1) {
                        amount
                        denominator
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .monospacedDigit()
            .foregroundStyle(critical ? IskraStyle.danger : IskraStyle.ink)
        }
    }

    // No prediction from health: phase changes are committed by the encounter.
    private struct BossStatusHeading: View {
        let name: String
        let phase: Int
        let vulnerable: Bool
        @Environment(\.dynamicTypeSize) private var size
        @ScaledMetric(relativeTo: .caption) private var strokeHeight: CGFloat = 10

        private var phaseName: String? {
            switch phase {
            case 2: "Фаза II".gameLocalized
            case 3: "Фаза III".gameLocalized
            default: nil
            }
        }

        var body: some View {
            // Fixed ideal sizes make ViewThatFits reject a truncated first row.
            ViewThatFits(in: .horizontal) {
                row(.subheadline)
                if !size.isAccessibilitySize { row(.footnote) }
                // Keep the status in the same lane when two shorter lines
                // of the name fit next to it. Never force a smaller AX font.
                if let splitName {
                    row(.subheadline, splitTitle: splitName)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.subheadline.weight(.bold))
                    // On the narrowest fallback, status already reserves its
                    // localized text and hides inactive content from VoiceOver.
                    // Removing it in phase I moves the meter at every opening.
                    status
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private var splitName: String? {
            // Candidate only; ViewThatFits measures the actual localized text.
            // Never split graphemes, names without spaces or a nonbreaking pair.
            let last = name.count - 1
            var best = Int.max
            var cut: Int?
            for (offset, character) in name.enumerated() {
                if character.isNewline { return nil }
                guard character == " ", offset > 0, offset < last else { continue }
                let score = abs(last - 2 * offset)
                if score < best {
                    cut = offset
                    best = score
                }
            }
            guard let cut else { return nil }
            return String(name.prefix(cut)) + "\n" + String(name.dropFirst(cut + 1))
        }

        private func row(_ font: Font, splitTitle: String? = nil) -> some View {
            HStack(spacing: 0) {
                if let splitTitle {
                    Text(splitTitle).font(font.weight(.bold)).fixedSize()
                        .accessibilityLabel(Text(name))
                } else {
                    Text(name).font(font.weight(.bold)).fixedSize()
                }
                Spacer(minLength: 6)
                status.fixedSize()
            }
        }

        private var status: some View {
            HStack(spacing: 5) {
                if let phaseName {
                    // Show only the current phase, never empty slots for future phases.
                    HStack(spacing: 2) {
                        ForEach(0..<phase, id: \.self) { _ in
                            Capsule()
                                .fill(IskraStyle.gold)
                                .frame(width: 2.5, height: strokeHeight)
                        }
                    }
                    .rotationEffect(.degrees(9))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(phaseName)
                    .accessibilityHidden(!vulnerable)
                }
                // Reserve the wider localized state. Opening the weak point must not
                // shrink the name or move the controls on a single-row heading.
                ZStack(alignment: .trailing) {
                    if let phaseName {
                        Text(phaseName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IskraStyle.gold)
                            .opacity(vulnerable ? 0 : 1)
                            .accessibilityHidden(vulnerable)
                    }
                    Text("Уязвим")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(IskraStyle.buttonText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(IskraStyle.gold, in: Capsule())
                        .opacity(vulnerable ? 1 : 0)
                        .accessibilityHidden(!vulnerable)
                }
            }
        }
    }

    private func assemblyNotice(_ assembly: ChassisAssembly) -> some View {
        let title: String
        let detail: String
        let symbol: String
        switch assembly.kind {
        case .module(let part):
            let module = assembly.after[part]
            let rank = ["0", "I", "II", "III", "IV", "V"][module.rank]
            title = String(localized: "\(part.displayName.gameLocalized) МК-\(rank)")
            detail = (assembly.hasCommitted ? module.rankDefinition?.name ?? "Установлено" : "Монтаж").gameLocalized
            symbol = chassisIcon(part)
        case .form:
            title = assembly.afterForm.displayName.gameLocalized
            detail = String(localized: "Форма \(assembly.afterForm.code)")
            symbol = "square.stack.3d.up"
        }
        return VStack(alignment: .leading, spacing: 4) {
            if assembly.montageCount > 1 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Монтаж трофея")
                    Spacer(minLength: 4)
                    Text("\(assembly.montageIndex)/\(assembly.montageCount)")
                        .monospacedDigit()
                        .accessibilityLabel("Этап \(assembly.montageIndex) из \(assembly.montageCount)")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(IskraStyle.gold)
            }
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(IskraStyle.cyan)
            if assembly.montageCount == 1 {
                Text(detail)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(IskraStyle.secondary)
                InterfaceMeter(progress: assembly.elapsed / assembly.duration, color: IskraStyle.cyan)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: 250, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chassisAssemblyNotice")
        .allowsHitTesting(false)
    }

    private var campaignRouteHUD: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            if presentation.beaconIsNewlyLinked {
                Label("Маяк на связи", systemImage: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(IskraStyle.cyan)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(IskraStyle.background.opacity(0.94), in: Capsule())
                    .accessibilityIdentifier("campaignBeaconLinked")
            }
            ForEach(presentation.campaignRouteObjectives) { objective in
                HStack(spacing: 4) {
                    Image(systemName: "arrow.right")
                        .rotationEffect(.degrees(Double(objective.direction)))
                        .accessibilityHidden(true)
                    Text(objective.title.gameLocalized).lineLimit(1)
                    Text("\(objective.distance) м").monospacedDigit().fixedSize()
                }
                .foregroundStyle(objective.id == .cache ? IskraStyle.gold : IskraStyle.cyan)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(IskraStyle.background.opacity(0.94), in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(objective.title.gameLocalized)
                .accessibilityValue("\(objective.distance) м, \(objective.bearing.gameLocalized)")
                .accessibilityIdentifier("campaignRouteObjective-\(objective.id.rawValue)")
            }
        }
        .font(.caption.weight(.semibold))
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func runCounters(_ hud: BattleHUD) -> some View {
        if request.isQuickSortie {
            quickSortieCounters(hud)
        } else {
            standardRunCounters(hud)
        }
    }

    private func quickSortieCounters(_ hud: BattleHUD) -> some View {
        // Use the simulation stamp already delivered to the HUD. A paused or
        // restored sortie must not create an independent wall clock.
        let remaining = max(0, BattleConfiguration.quickSortieDuration - hud.elapsed)
        let time = IskraStyle.elapsed(remaining.rounded(.up))
        let count = BattleConfiguration.quickSortieBosses.count
        let clock = Label {
            Text(time)
                .overlay(alignment: .bottom) {
                    // One lit tooth for every ten seconds still in progress.
                    // Paint only below this value, without affecting its size.
                    if remaining > 0 && remaining < 60 {
                        HStack(spacing: 1.5) {
                            ForEach(0..<6, id: \.self) { index in
                                let live = remaining > Double(index * 10)
                                Capsule()
                                    .fill(live ? IskraStyle.gold : IskraStyle.secondary.opacity(0.55))
                                    .frame(height: live ? 1.5 : 0.5)
                            }
                        }
                        .frame(height: 1.5)
                        .offset(y: 1.5)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                    }
                }
        } icon: {
            Image(systemName: "timer").accessibilityHidden(true)
        }
        .font(.subheadline.monospacedDigit().weight(.bold))
        .foregroundStyle(remaining < 60 ? IskraStyle.gold : IskraStyle.ink)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("До эвакуации \(time)")
        .accessibilityIdentifier("quickSortieTimer")
        let bosses = Label("\(hud.bossesDefeated)/\(count)", systemImage: "target")
            .accessibilityLabel("Боссы")
            .accessibilityValue("\(hud.bossesDefeated) из \(count)")
        let scrapValue = hud.scrap.formatted()
        let scrap = ZStack(alignment: .trailing) {
            if !dynamicTypeSize.isAccessibilitySize {
                // Reserve the entire group so the hexagon stays with its value.
                // This is a minimum, never a cap on the localized total.
                Label { Text(99_999, format: .number) } icon: {
                    Image(systemName: "hexagon.fill")
                }
                .hidden()
                .accessibilityHidden(true)
            }
            Label(scrapValue, systemImage: "hexagon.fill")
        }
        .accessibilityElement(children: .ignore)
        .foregroundStyle(IskraStyle.gold)
        .accessibilityLabel("Лом")
        .accessibilityValue(scrapValue)

        return ViewThatFits(in: .horizontal) {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 8) {
                    clock
                    Spacer(minLength: 0)
                    bosses.fixedSize()
                    scrap.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    clock
                    HStack(spacing: 8) { bosses.fixedSize(); scrap.fixedSize() }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                clock
                bosses
                scrap
            }
        }
        .font(.caption.monospacedDigit().weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func standardRunCounters(_ hud: BattleHUD) -> some View {
        let scenario = request.startingPracticeScenario
        let seconds = presentation.operation?.remaining ?? scenario.map { max(0, $0.duration - hud.elapsed) } ?? hud.elapsed
        let time = IskraStyle.elapsed(seconds)
        let bossCount = request.startingSupplementalExpedition?.definition.bossSchedule.count ?? request.map.data.bosses.count
        let counterLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return counterLayout {
            Text(time)
                .font(.subheadline.monospacedDigit().weight(.bold))
                .layoutPriority(request.startingModulePractice == nil ? 0 : 1)
                .accessibilityLabel((scenario == nil && request.startingOperation == nil ? "Время" : "Осталось времени").gameLocalized)
                .accessibilityValue(time)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let mission = request.startingOperation {
                Text(mission.data.name.gameLocalized)
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityIdentifier("activeOperationName")
            } else if let arena = request.startingSupplementalArena {
                Text(arena.definition.name.gameLocalized)
                    .foregroundStyle(Color(hex: arena.definition.palette.accentHex))
                    .accessibilityIdentifier("activeSupplementalArenaName")
            } else if let practice = request.startingModulePractice {
                Text(practice.subject.title.gameLocalized)
                    .foregroundStyle(IskraStyle.cyan)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .accessibilityIdentifier("activePracticeModule")
            } else if let challenge = request.friendAttempt {
                Label(challenge.target.map { String(localized: "Друг · \(WorkshopFriendChallengeView.seconds($0.time))") } ?? "Вызов другу".gameLocalized,
                      systemImage: "flag.checkered")
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityIdentifier("activeFriendChallenge")
            } else if request.isPractice {
                if bossDuel == nil {
                    Label(hud.kills.formatted(), systemImage: "target")
                        .accessibilityLabel("Побеждено")
                        .accessibilityValue(hud.kills.formatted())
                }
            } else {
                Label("\(hud.bossesDefeated)/\(bossCount)", systemImage: "target")
                    .accessibilityLabel("Боссы")
                    .accessibilityValue("\(hud.bossesDefeated) из \(bossCount)")
                Label(hud.scrap.formatted(), systemImage: "hexagon.fill")
                    .foregroundStyle(IskraStyle.gold)
                    .accessibilityLabel("Лом")
                    .accessibilityValue(hud.scrap.formatted())
            }
        }
        .font(.caption.monospacedDigit().weight(.semibold))
    }

    private func operationHUD(_ mission: OperationProgress) -> some View {
        let next = mission.goals.first { !$0.isComplete }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: next == nil ? "checkmark.circle.fill" : "scope")
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityHidden(true)
                Text((next?.label ?? "Цели выполнены").gameLocalized)
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let detail = next?.detail {
                    Text(detail.gameLocalized).font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                }
            }
            if mission.id == .distributor, mission.progress < mission.target {
                InterfaceMeter(progress: mission.progress / max(1, mission.target), color: mission.inZone && mission.flowing ? IskraStyle.cyan : IskraStyle.gold)
                    .accessibilityHidden(true)
                Text((mission.inZone ? mission.flowing ? "Сброс идёт · время засчитывается" : "В зоне · дождитесь сброса" : "Войдите в кольцо у канала").gameLocalized)
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("operationObjectives")
        .allowsHitTesting(false)
    }

    private func supplementalArenaHUD(_ arena: SupplementalArenaSnapshot) -> some View {
        let next = arena.cacheCollected ? arena.route.beaconName : "Заберите груз"
        return Label(next.gameLocalized, systemImage: arena.cacheCollected ? "antenna.radiowaves.left.and.right" : "shippingbox")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(arena.cacheCollected ? IskraStyle.cyan : IskraStyle.gold)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("supplementalArenaObjective")
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func expeditionHUD(_ expedition: SupplementalExpeditionProgress) -> some View {
        if let next = expedition.nextBoss {
            let remaining = IskraStyle.elapsed(max(0, next.appearsAt - expedition.elapsed))
            VStack(alignment: .leading, spacing: 4) {
                Text(expedition.id.definition.name.gameLocalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: expedition.id.definition.palette.accentHex))
                    .accessibilityIdentifier("activeSupplementalExpeditionName")
                HStack(spacing: 8) {
                    Label(next.name.gameLocalized, systemImage: "target")
                    Spacer(minLength: 4)
                    Text(remaining).monospacedDigit()
                        .accessibilityLabel("До боя \(remaining)")
                }
                .font(.footnote.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 10))
            .allowsHitTesting(false)
        }
    }

    private func editionNotice(_ event: CampaignEditionEvent) -> some View {
        let title: String
        let rarity: WeaponRarity
        switch event.change {
        case .installed(let find): (title, rarity) = (find.name, find.rarity)
        case .reserved(let reserve): (title, rarity) = (reserve.offer?.name ?? "Исполнение в резерве", reserve.rarity)
        }
        return Label("\(rarity.displayName.gameLocalized) · \(title.gameLocalized)", systemImage: "sparkle")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(hex: rarity.colorHex))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(IskraStyle.background.opacity(0.94), in: Capsule())
            .allowsHitTesting(false)
    }

    private func fieldTrophyNotice(_ receipt: BattleTrophyReceipt, title: String, accessibilityID: String) -> some View {
        let names = receipt.reward.items.map { $0.readout.title.gameLocalized }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 3) {
            Label("\(title.gameLocalized) · +\(receipt.reward.scrap) лома", systemImage: "trophy.fill")
                .font(.caption.weight(.bold)).foregroundStyle(IskraStyle.gold)
            if !names.isEmpty {
                Text(names).font(.caption2.weight(.semibold)).foregroundStyle(IskraStyle.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityID)
        .allowsHitTesting(false)
    }

    private func combatActions(compact: Bool) -> some View {
        let shortLabels = compact && !dynamicTypeSize.isAccessibilitySize
        // The two dials share a thumb line, even with unequal caption heights.
        return HStack(alignment: .top, spacing: shortLabels ? 8 : 12) {
            CombatAction(
                name: "Рывок", isCompact: shortLabels,
                icon: "hare.fill", color: IskraStyle.cyan,
                state: presentation.dashState,
                dashStock: .init(charges: presentation.dashCharges, capacity: presentation.dashCapacity),
                accessibilityID: "dashRun",
                action: presentation.requestDash
            )
            CombatAction(
                name: request.robot.data.overdriveName, compactName: "Овердрайв", isCompact: shortLabels,
                icon: "bolt.fill", color: IskraStyle.gold,
                state: presentation.overdriveState, promotesActivityGlyph: true, accessibilityID: "overdriveRun",
                action: presentation.requestOverdrive
            )
        }
    }

    private func curtain<Content: View>(scrolls: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.76).ignoresSafeArea()
            Group {
                if scrolls {
                    ViewThatFits(in: .vertical) {
                        content()
                        ScrollView { content() }
                            .scrollBounceBehavior(.basedOnSize)
                    }
                } else {
                    content()
                }
            }
            .padding(14)
            .frame(maxWidth: 445)
        }
    }

    private var hammerDrivePanel: some View {
        modalPanel {
            Label("Привод Молота", systemImage: "wrench.and.screwdriver")
                .font(.title2.weight(.heavy))
                .foregroundStyle(IskraStyle.gold)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("hammerDriveTitle")
                .accessibilityFocused($focus, equals: .hammerDriveTitle)
                .onAppear { focus = .hammerDriveTitle }
            Text("Выбери, куда поставить трофей.")
                .foregroundStyle(IskraStyle.secondary)
            ForEach(BossSalvageMount.allCases, id: \.rawValue) { mount in
                Button { presentation.installHammerDrive(mount) } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Image("module-icon-\(mount == .arms ? "arms" : "legs")")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 45, height: 45)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mount.title.gameLocalized)
                                .font(.headline)
                            Text(mount.detail.gameLocalized)
                                .font(.footnote)
                                .foregroundStyle(IskraStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(IskraStyle.gold)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 3)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("hammerDrive-\(mount.rawValue)")
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    private var snakeDrivePanel: some View {
        modalPanel {
            Label("Хвост Змея", systemImage: "link")
                .font(.title2.weight(.heavy))
                .foregroundStyle(Color(uiColor: SnakeDriveArt.light))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("snakeDriveTitle")
                .accessibilityFocused($focus, equals: .snakeDriveTitle)
                .onAppear { focus = .snakeDriveTitle }
            if presentation.chassis?.hammerDrive != nil || presentation.chassis?.spiderDrive != nil {
                Text("Установка заменит текущий трофей.")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
            }
            ForEach(SnakeSalvageMount.allCases, id: \.rawValue) { mount in
                Button { presentation.installSnakeDrive(mount) } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Image("module-icon-\(mount.rawValue)")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 45, height: 45)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mount.title.gameLocalized).font(.headline)
                            Text(mount.detail.gameLocalized)
                                .font(.footnote)
                                .foregroundStyle(IskraStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Color(uiColor: SnakeDriveArt.light))
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 3)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("snakeDrive-\(mount.rawValue)")
            }
            Button("Забрать без установки", action: presentation.storeSnakeDrive)
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("storeSnakeDrive")
        }
        .accessibilityAddTraits(.isModal)
    }

    private var spiderDrivePanel: some View {
        modalPanel {
            Label("Паучий привод", systemImage: "hexagon")
                .font(.title2.weight(.heavy))
                .foregroundStyle(Color(uiColor: SpiderDriveArt.light))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("spiderDriveTitle")
                .accessibilityFocused($focus, equals: .spiderDriveTitle)
                .onAppear { focus = .spiderDriveTitle }
            if presentation.chassis?.hammerDrive != nil || presentation.chassis?.snakeDrive != nil {
                Text("Установка заменит текущий трофей.")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
            }
            ForEach(SpiderSalvageMount.allCases, id: \.self) { mount in
                Button { presentation.installSpiderDrive(mount) } label: {
                    HStack(spacing: 10) {
                        Image("module-icon-\(mount.rawValue)")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 45, height: 45)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mount.title.gameLocalized).font(.headline)
                            Text(mount.detail.gameLocalized)
                                .font(.footnote)
                                .foregroundStyle(IskraStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Color(uiColor: SpiderDriveArt.light))
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 3)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("spiderDrive-\(mount.rawValue)")
            }
            Button("Забрать без установки", action: presentation.storeSpiderDrive)
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("storeSpiderDrive")
        }
        .accessibilityAddTraits(.isModal)
    }

    private var pausePanel: some View {
        pinnedModalPanel {
            HStack {
                Text("Пауза")
                    .font(.title.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .pauseTitle)
                    .onAppear { focus = .pauseTitle }
                Spacer(minLength: 4)
                robotCardButton("pauseRobotCard")
                if request.allowsBuildExport, presentation.loadout != nil, presentation.chassis != nil {
                    Button(action: prepareWorkshopSave) { Image(systemName: "square.and.arrow.down") }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Сохранить сборку")
                        .accessibilityIdentifier("pauseSaveRunBuild")
                        .accessibilityFocused($focus, equals: .pauseBuildSave)
                }
            }
            Text((supplementalLocationName ?? bossDuel?.displayName ?? (request.isPractice ? "Полигон" : request.map.data.name)).gameLocalized)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        } actions: {
            resumeButton
        } details: {
            if let bossDuel {
                Text(bossDuel.summary.gameLocalized)
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let protocolChoice = presentation.campaignProtocol {
                CampaignProtocolReadout(protocolChoice: protocolChoice, repairUsed: presentation.campaignProtocolRepairUsed)
            }
            if let loadout = presentation.loadout, !loadout.weapons.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 9) {
                        ForEach(loadout.weapons, id: \.slot) { weapon in
                            VStack(spacing: 4) {
                                gunIcon(weapon)
                                Text("МК-\(stageLabel(weapon.stage))")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(IskraStyle.secondary)
                            }
                            .frame(minWidth: 48)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(weapon.displayName.gameLocalized), \(slotLabel(weapon.slot).gameLocalized), МК-\(stageLabel(weapon.stage))")
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            ChassisModuleReadout(chassis: presentation.chassis)
            if request.friendAttempt == nil, let mount = presentation.chassis?.hammerDrive, !presentation.bossSalvagePending {
                let other: BossSalvageMount = mount == .arms ? .legs : .arms
                VStack(alignment: .leading, spacing: 6) {
                    Label("Привод Молота · \(mount.title.gameLocalized)", systemImage: "wrench.and.screwdriver")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IskraStyle.gold)
                    Text(mount.detail.gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                    Button {
                        presentation.installHammerDrive(other)
                    } label: {
                        Text((other == .arms ? "Переставить на руки" : "Переставить на ходовую").gameLocalized)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("remountHammerDrive")
                }
            }
            if request.friendAttempt == nil, let mount = presentation.chassis?.snakeDrive, !presentation.bossSalvagePending {
                let other: SnakeSalvageMount = mount == .legs ? .back : .legs
                VStack(alignment: .leading, spacing: 6) {
                    Label("Хвост Змея · \(mount.title.gameLocalized)", systemImage: "link")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(uiColor: SnakeDriveArt.light))
                    Text(mount.detail.gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                    Button((other == .back ? "Переставить на спину" : "Переставить на ходовую").gameLocalized) {
                        presentation.installSnakeDrive(other)
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("remountSnakeDrive")
                }
            }
            if request.friendAttempt == nil, let mount = presentation.chassis?.spiderDrive, !presentation.bossSalvagePending {
                let other: SpiderSalvageMount = mount == .legs ? .back : .legs
                VStack(alignment: .leading, spacing: 6) {
                    Label("Паучий привод · \(mount.title.gameLocalized)", systemImage: "hexagon")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(uiColor: SpiderDriveArt.light))
                    Text(mount.detail.gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                    Button((other == .back ? "Переставить на спину" : "Переставить на ходовую").gameLocalized) {
                        presentation.installSpiderDrive(other)
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("remountSpiderDrive")
                }
            }
            if request.friendAttempt == nil, let reserve = presentation.editionReserve {
                EditionReserveView(reserve: reserve, comparison: presentation.editionComparison, install: presentation.installEditionReserve)
            }
            if let links = presentation.loadout?.activeWeaponLinks, !links.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(links, id: \.self) { link in
                        Label(link.displayName.gameLocalized, systemImage: "link")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(hex: link.colorHex))
                            .accessibilityValue(link.summary.gameLocalized)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { showsDevelopment = true } label: {
                Label("Дерево развития", systemImage: "arrow.triangle.branch")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("pauseDevelopment")
            .accessibilityFocused($focus, equals: .developmentButton)
            if request.isCampaign {
                Button { showsBuildGoalPicker = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "scope").foregroundStyle(IskraStyle.cyan).accessibilityHidden(true)
                        Text("Цель сборки")
                        Spacer(minLength: 4)
                        Text((presentation.buildGoal?.goal.name ?? "Без цели").gameLocalized)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityLabel("Цель сборки")
                .accessibilityValue((presentation.buildGoal?.goal.name ?? "Без цели").gameLocalized)
                .accessibilityIdentifier("pauseBuildGoal")
                .accessibilityFocused($focus, equals: .buildGoalButton)
            }
            // The early unlock note belongs to a full-length campaign.
            // Short sorties and preset tests retain their existing menu gate.
            let showsCampaignFormProgress = request.isCampaign && !request.isQuickSortie
            if request.friendAttempt == nil, let chassis = presentation.chassis,
               showsCampaignFormProgress || chassis.form.rawValue >= ChassisForm.assault.rawValue {
                battleFormPicker(chassis)
            }
            if request.friendAttempt == nil, presentation.scene.chassisWeaponMovesRemaining > 0, let loadout = presentation.loadout {
                let movable = loadout.weapons.filter { !loadout.compatibleMoves(for: $0.weapon).isEmpty }
                if !movable.isEmpty {
                    Menu("Переставить орудие") {
                        ForEach(movable) { weapon in
                            Menu(weapon.displayName.gameLocalized) {
                                ForEach(loadout.compatibleMoves(for: weapon.weapon), id: \.self) { slot in
                                    Button(slotLabel(slot).gameLocalized) { presentation.repositionChassisWeapon(weapon.weapon, to: slot) }
                                }
                            }
                        }
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("repositionChassisWeapon")
                }
            }
            if request.readyBuild != nil {
                Button("Итоги испытания", action: presentation.withdraw)
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("readyBuildPracticeResults")
                Button("К сборкам", action: onReturn)
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("returnReadyBuilds")
            } else {
                Button(withdrawActionTitle.gameLocalized, role: .destructive) { confirmWithdrawal = true }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("quitRun")
            }
        }
        .accessibilityAction(.escape) { resumeRun() }
    }

    private func modulePracticePausePanel(_ practice: WorkshopModulePractice) -> some View {
        pinnedModalPanel {
            HStack {
                Text("Пауза")
                    .font(.title.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .pauseTitle)
                    .onAppear { focus = .pauseTitle }
                Spacer(minLength: 4)
                robotCardButton("pauseRobotCard")
            }
        } actions: {
            practiceActions {
                resumeButton
                Button("К модулю", action: onReturn)
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("returnToPracticeModule")
            }
        } details: {
            moduleReadout(practice)
            if let tip = presentation.modulePracticeCue?.tip ?? practice.subject.summary {
                Text(tip.gameLocalized)
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Итоги испытания", action: presentation.withdraw)
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("modulePracticeResults")
        }
        .accessibilityAction(.escape) { resumeRun() }
    }

    private var resumeButton: some View {
        Button("Продолжить", action: resumeRun)
            .buttonStyle(PrimaryAction())
            .accessibilityIdentifier("resumeRun")
    }

    private func moduleReadout(_ practice: WorkshopModulePractice) -> some View {
        let subject = practice.subject
        let mark = subject.rank == 0 ? "База".gameLocalized : String(localized: "МК-\(stageLabel(subject.rank))")
        return HStack(spacing: 10) {
            modulePracticeIcon(subject)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(subject.title.gameLocalized).font(.headline)
                Text("\(mark) · \(practice.scenario.displayName.gameLocalized)")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                if let edition = subject.edition {
                    Text(edition.name.gameLocalized)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: edition.rarity.colorHex))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func modulePracticeIcon(_ subject: WorkshopModulePractice.Subject) -> some View {
        switch subject {
        case .weapon(let weapon):
            gunIcon(weapon)
        case .chassis(let module):
            Image("module-icon-\(module.part.rawValue)")
                .resizable().scaledToFit().frame(width: 36, height: 36)
        }
    }

    private func setDevelopmentGoal(_ goal: BuildGoal) -> Bool {
        guard canSelectDevelopmentGoal(goal), presentation.setBuildGoal(goal) else { return false }
        onBuildGoalChange(goal)
        return true
    }

    private var selectedResultBuild: LastCombatBuild? {
        guard let result = presentation.result else { return nil }
        return showsWinningBuild ? result.winningBuild : result.lastCombatBuild
    }

    private func captureBuild() -> WorkshopRunBuild? {
        if let selectedResultBuild { return WorkshopRunBuild(build: selectedResultBuild) }
        return WorkshopRunBuild(snapshot: presentation.scene.currentSnapshot, robot: request.robot,
                                isCampaign: request.isCampaign)
    }

    private func prepareWorkshopSave() {
        guard presentation.isPaused || presentation.result != nil else { return }
        buildToSave = captureBuild()
    }

    private func prepareWorkshopShare(_ result: BattleResult) {
        let history = showsWinningBuild ? presentation.buildHistory.before(result.elapsed) : presentation.buildHistory
        guard let capture = captureBuild(),
              let share = RunBuildShare(build: capture, result: result, history: history) else {
            showsShareError = true
            return
        }
        buildToShare = share
    }

    private func prepareFriendBenchmark() {
        guard let capture = captureBuild(),
              let build = capture.named(capture.suggestedName) else {
            showsShareError = true
            return
        }
        onStartFriendBenchmark(build)
    }

    @ViewBuilder
    private func friendChallengeReadout(_ result: BattleResult, attempt: WorkshopFriendAttempt) -> some View {
        if let target = attempt.target, let outcome = target.outcome(for: attempt.build, result: result) {
            let verdict = switch outcome {
            case .faster: "Быстрее результата друга"
            case .tied: "Одинаковое время"
            case .slower: "Друг прошёл быстрее"
            case .unfinished: "Молот не побеждён"
            }
            VStack(alignment: .leading, spacing: 5) {
                Label(verdict.gameLocalized, systemImage: outcome == .faster ? "trophy" : "flag.checkered")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(outcome == .faster ? IskraStyle.gold : IskraStyle.ink)
                    .accessibilityIdentifier("friendChallengeResult")
                Text("Время друга · \(WorkshopFriendChallengeView.seconds(target.time))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
        if let challenge = WorkshopFriendChallenge(build: attempt.build, result: result),
           let code = try? challenge.code() {
            ShareLink(item: "iskra://challenge?" + code, subject: Text("Вызов друга из «Искры»")) {
                Label((attempt.target == nil ? "Поделиться вызовом" : "Отправить ответный вызов").gameLocalized,
                      systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("shareFriendChallenge")
            Button((copiedFriendCode ? "Код скопирован" : "Скопировать код").gameLocalized) {
                UIPasteboard.general.string = code
                copiedFriendCode = true
            }
            .font(.subheadline)
            .accessibilityIdentifier("copyFriendChallenge")
        } else if attempt.target == nil {
            Text("Победи Молота за 55 секунд, чтобы отправить вызов.")
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
        }
    }

    private func canSelectDevelopmentGoal(_ goal: BuildGoal) -> Bool {
        guard let progress = presentation.buildGoalProgress(for: goal) else { return false }
        return progress.status != .unavailable && progress.status != .locked
    }

    @ViewBuilder
    private func battleFormPicker(_ chassis: ChassisBuild) -> some View {
        let appearance = chassis.resolvedFormAppearance
        let families = chassis.eligibleFamilies(includeArchived: true)
        // A family recipe can already be satisfied below the form at which
        // Battle accepts a selection. Mirror the core gate, not the recipe.
        let canChooseFamily = chassis.form.rawValue >= ChassisForm.assault.rawValue
        let canChooseProfile = chassis.form.rawValue >= ChassisForm.colossus.rawValue
        let familyTitle = appearance.family?.displayName.gameLocalized
        let profileTitle = canChooseProfile
            ? appearance.family.map { $0.definition.displayName(for: appearance.profile).gameLocalized }
            : nil
        if !families.isEmpty && !canChooseFamily {
            VStack(alignment: .leading, spacing: 4) {
                Label("Форма шасси", systemImage: "lock.fill")
                    .font(.subheadline.weight(.semibold))
                Text("Достигните Формы III")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(IskraStyle.panel.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
            .accessibilityValue("Недоступно")
        } else if canChooseFamily && (!families.isEmpty || profileTitle != nil) {
            Menu {
                ForEach(families) { family in
                    Button {
                        presentation.scene.selectChassisFamily(family)
                    } label: {
                        if appearance.family == family { Label(family.displayName.gameLocalized, systemImage: "checkmark") }
                        else { Text(family.displayName.gameLocalized) }
                    }
                }
                if let family = appearance.family, canChooseProfile {
                    Section("Профиль") {
                        ForEach(ChassisFormPath.allCases, id: \.self) { path in
                            Button {
                                presentation.scene.selectChassisFormProfile(path)
                            } label: {
                                let title = family.definition.displayName(for: path)
                                if appearance.profile == path { Label(title.gameLocalized, systemImage: "checkmark") }
                                else { Text(title.gameLocalized) }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(familyTitle ?? "Форма шасси".gameLocalized)
                            .font(.subheadline.weight(.semibold))
                        if let profileTitle {
                            Text(profileTitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(IskraStyle.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("selectChassisForm")
            .accessibilityLabel("Форма шасси")
            .accessibilityValue([familyTitle ?? "Базовая".gameLocalized, profileTitle].compactMap { $0 }.joined(separator: ", "))
        }
    }

    private var upgradePanel: some View {
        modalPanel {
            let offers = presentation.armoryChoices.map(armoryOffer)
            let evolution = offers.contains { $0.choice.isEvolution }
            let part = presentation.choosingChassisPart
            HStack {
                Text(part?.displayName.gameLocalized ?? (evolution ? "Золотой трофей".gameLocalized : String(localized: "Уровень \(presentation.hud.level)")))
                    .font(.title2.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .upgradeTitle)
                    .onAppear { focus = .upgradeTitle }
                    .onChange(of: part != nil) { _, _ in focus = .upgradeTitle }
                Spacer(minLength: 4)
                robotCardButton("upgradeRobotCard")
            }
            if isChoosingBanish {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "minus.circle.fill")
                        .accessibilityHidden(true)
                    Text("Что больше не предлагать?")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IskraStyle.gold)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(IskraStyle.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                Button("Отменить") { isChoosingBanish = false }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("banishArmory")
            } else {
                Text((part != nil ? "Выберите ветку МК-III" : evolution ? "Выберите эволюцию" : "Выберите улучшение").gameLocalized)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
                if let goal = presentation.buildGoal { BuildGoalProgressLine(progress: goal) }
            }
            let cancelBranch = Button("К улучшениям") { presentation.cancelChassisBranch() }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("cancelChassisBranch")
            // Avoid making a player scroll past every lengthy, irreversible
            // branch choice just to go back at large accessibility sizes.
            if part != nil && dynamicTypeSize.isAccessibilitySize {
                cancelBranch
            }
            ForEach(offers, id: \.choice.id) { offer in
                let removesOption = isChoosingBanish && presentation.banishableArmoryChoices.contains(offer.choice)
                Button {
                    if isChoosingBanish { presentation.banish(offer.choice) }
                    else { presentation.choose(offer.choice) }
                } label: {
                    armoryChoiceCard(offer, removesOption: removesOption)
                }
                .buttonStyle(PanelAction())
                .disabled(isChoosingBanish && !removesOption)
                .accessibilityElement(children: .combine)
                .accessibilityValue(removesOption ? Text("Исключить вариант") : Text(verbatim: ""))
                .accessibilityIdentifier("armory-\(offer.choice.id)")
            }
            if part != nil {
                if !dynamicTypeSize.isAccessibilitySize { cancelBranch }
            } else if !isChoosingBanish && !evolution && !offers.isEmpty {
                upgradeUtilityActions
            }
            let detailedOffers = offers.compactMap { offer -> ArmoryUpgradeDetail? in
                guard let detail = upgradeAdditionalDetails(offer) else { return nil }
                return ArmoryUpgradeDetail(id: offer.choice.id, title: offer.title, text: detail)
            }
            if !isChoosingBanish && !detailedOffers.isEmpty {
                DisclosureGroup("Подробности улучшений") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(detailedOffers) { detail in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(detail.title.gameLocalized).font(.footnote.weight(.semibold))
                                Text(detail.text).font(.footnote).foregroundStyle(IskraStyle.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.semibold))
                .tint(IskraStyle.cyan)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
            }
            ForEach(presentation.armoryChoices.isEmpty ? presentation.upgrades : []) { upgrade in
                Button {
                    presentation.choose(upgrade)
                } label: {
                    upgradeRow {
                        upgradePortrait(tint: IskraStyle.cyan) {
                            Image(systemName: upgrade.iconName).font(.system(size: 25, weight: .semibold))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(upgrade.name.gameLocalized).font(.headline.weight(.semibold))
                            Text(upgrade.summary.gameLocalized).font(.subheadline).foregroundStyle(IskraStyle.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("upgrade-\(upgrade.id)")
            }
        }
    }

    @ViewBuilder
    private var upgradeUtilityActions: some View {
        // Secondary actions are full-width text controls, not more equipment cards.
        let reroll = presentation.canRerollArmoryChoices
        let banish = !presentation.banishableArmoryChoices.isEmpty
        if reroll || banish {
            VStack(alignment: .leading, spacing: 7) {
                Rectangle().fill(IskraStyle.line).frame(height: 1)
                    .accessibilityHidden(true)
                if reroll {
                    let title = String(localized: "Другие варианты ×\(presentation.rerollsRemaining)")
                    Button { presentation.reroll() } label: {
                        upgradeUtilityLabel(title, icon: "arrow.triangle.2.circlepath", opensSelection: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(title))
                    .accessibilityIdentifier("rerollArmory")
                }
                if banish {
                    let title = String(localized: "Исключить вариант ×\(presentation.banishesRemaining)")
                    Button { isChoosingBanish = true } label: {
                        upgradeUtilityLabel(title, icon: "minus.circle.fill", opensSelection: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(title))
                    .accessibilityIdentifier("banishArmory")
                }
            }
        }
    }

    // Split only a final, space-delimited ×N. Other translations keep
    // their authored word order. VoiceOver always receives the entire localized action.
    private func utilityBalance(_ title: String) -> (action: String, balance: String?) {
        guard let marker = title.lastIndex(of: "×"), marker != title.startIndex else {
            return (title, nil)
        }
        let digits = title[title.index(after: marker)...]
        let label = title[..<marker]
        guard (1...4).contains(digits.count), digits.allSatisfy({ $0.isWholeNumber }),
              label.last?.isWhitespace == true, label.count > 1,
              label.dropLast().last?.isWhitespace == false else {
            return (title, nil)
        }
        return (String(label.dropLast()), String(title[marker...]))
    }

    private func upgradeUtilityLabel(_ title: String, icon: String, opensSelection: Bool) -> some View {
        let parts = utilityBalance(title)
        let tint = opensSelection ? IskraStyle.gold : IskraStyle.cyan
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(parts.action)
                    .foregroundStyle(IskraStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if opensSelection {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let balance = parts.balance {
                Text(balance)
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: true, vertical: true)
            }
        }
        .font(.subheadline.weight(.semibold))
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func armoryOffer(_ choice: ArmoryChoice) -> ArmoryUpgradeOffer {
        let current = presentation.loadout?.weapons.first { $0.weapon == choice.weapon }
        let part = choice.chassisPart
        let currentModule = part.flatMap { presentation.chassis?[$0] }
        let targetModule = part.flatMap {
            ChassisModule(part: $0, rank: choice.level, branch: choice.chassisBranch ?? currentModule?.branch,
                          variant: currentModule?.variant, finish: currentModule?.finish)
        }
        return ArmoryUpgradeOffer(choice: choice, weapon: proposedWeapon(for: choice, current: current),
                                  previousStage: current?.stage, module: targetModule, previousRank: currentModule?.rank ?? 0)
    }

    private func armoryChoiceCard(_ offer: ArmoryUpgradeOffer, removesOption: Bool) -> some View {
        let tint = removesOption ? IskraStyle.gold : (offer.tint.map { Color(hex: $0) } ?? IskraStyle.cyan)
        return VStack(alignment: .leading, spacing: 6) {
            armoryChoiceHeader(offer, tint: tint, removesOption: removesOption)
            // A second stat may be the reason to pick this card. Give the
            // benefit the full width, independently of the portrait column.
            Text(upgradeBenefit(offer))
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
    }

    private func upgradeBenefit(_ offer: ArmoryUpgradeOffer) -> String {
        switch offer.choice.kind {
        case .rankUp: return offer.summary
        // At the irreversible MK-III branch choice the second sentence can
        // be the distinctive mechanic, not just another stat.
        case .branch: return offer.summary
        // An evolution spends a gold trophy immediately. Keep the full tradeoff on the choice.
        case .evolve: return offer.summary
        // These ranks spend the choice directly; surface their behavior before selection.
        case .module where offer.choice.level > ChassisBuild.branchRank: return offer.summary
        case .module: return offer.summary.components(separatedBy: ". ").first ?? offer.summary
        default: return offer.lead
        }
    }

    private func upgradeAdditionalDetails(_ offer: ArmoryUpgradeOffer) -> String? {
        let summary = offer.summary
        let visible = upgradeBenefit(offer)
        // The card already speaks its lead. Keep only the localized suffix.
        guard summary != visible, summary.hasPrefix(visible) else { return nil }
        let tail = String(summary.dropFirst(visible.count).drop(while: { $0 == "." || $0.isWhitespace }))
        return tail.isEmpty ? nil : tail
    }

    private func armoryChoiceHeader(_ offer: ArmoryUpgradeOffer, tint: Color, removesOption: Bool) -> some View {
        let choice = offer.choice
        return upgradeRow {
            upgradePortrait(tint: tint) {
                if removesOption {
                    Image(systemName: "minus.circle.fill").font(.system(size: 25, weight: .semibold))
                } else if let weapon = offer.weapon {
                    gunIcon(weapon, size: 54)
                } else if let module = offer.module, let art = ChassisArt.partImage(robot: request.robot, module: module) {
                    Image(uiImage: art).resizable().scaledToFit().frame(width: 56, height: 50)
                } else {
                    Image(systemName: upgradeSymbol(choice)).font(.system(size: 25, weight: .semibold))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(offer.title.gameLocalized).font(.headline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let weapon = offer.weapon {
                    let mark = String(localized: "МК-\(stageLabel(weapon.stage))")
                    let stage = offer.previousStage.flatMap { $0 != weapon.stage ? String(localized: "МК-\(stageLabel($0)) → \(mark)") : nil } ?? mark
                    let socket = slotLabel(weapon.slot).gameLocalized
                    if case .evolve(let sourceWeapon, _) = choice.kind {
                        let family = sourceWeapon.displayName.gameLocalized
                        upgradeStage("\(family) · \(stage)", tint: tint,
                                     spokenLabel: "\(family), \(socket), \(stage)")
                    } else {
                        upgradeStage("\(socket) · \(stage)", tint: tint)
                    }
                } else if let part = choice.chassisPart {
                    let rank = offer.previousRank > 0 ? String(localized: "МК-\(stageLabel(offer.previousRank))") : "База".gameLocalized
                    upgradeStage(String(localized: "\(part.displayName.gameLocalized) · \(rank) → МК-\(stageLabel(choice.level))"), tint: tint)
                }
                if let rarity = offer.rarity, rarity != .standard {
                    upgradeRarity(rarity)
                }
                if let progress = presentation.buildGoal {
                    if progress.matches(choice) {
                        let label = progress.isGuaranteed && choice.chassisBranch == nil
                            ? "Предложение гарантировано" : "Шаг к цели"
                        Label(label.gameLocalized, systemImage: "scope")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IskraStyle.cyan)
                    } else if progress.trophyReady, choice.isEvolution,
                              let weapon = choice.weapon, progress.goal == .weapon(weapon) {
                        Label("Трофей для цели", systemImage: "trophy.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IskraStyle.gold)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func upgradeRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 11))
        return layout { content() }
    }

    private func upgradePortrait<Content: View>(tint: Color, @ViewBuilder content: () -> Content) -> some View {
        let sector = request.startingSupplementalExpedition ?? request.startingSupplementalArena
        let accent = Color(hex: sector?.definition.palette.accentHex ?? request.map.data.accentHex)
        let bezel = RoundedRectangle(cornerRadius: 7)
        return content()
            .foregroundStyle(tint)
            .frame(width: 64, height: 58)
            .background {
                // A quiet blueprint grid on the glass, never over the artwork.
                ZStack {
                    IskraStyle.background
                    RadialGradient(colors: [tint.opacity(0.18), .clear], center: .center, startRadius: 4, endRadius: 36)
                    Path { grid in
                        for offset in [-16, 0, 16] {
                            let x = 32 + CGFloat(offset)
                            let y = 29 + CGFloat(offset)
                            grid.move(to: CGPoint(x: x, y: 0))
                            grid.addLine(to: CGPoint(x: x, y: 58))
                            grid.move(to: CGPoint(x: 0, y: y))
                            grid.addLine(to: CGPoint(x: 64, y: y))
                        }
                    }
                    .stroke(accent.opacity(0.14), lineWidth: 0.5)
                }
                .clipShape(bezel)
                .allowsHitTesting(false)
            }
            .overlay {
                bezel.strokeBorder(
                    LinearGradient(colors: [accent.opacity(0.85), IskraStyle.line, tint.opacity(0.50)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }

    private func upgradeStage(_ mark: String, tint: Color, spokenLabel: String? = nil) -> some View {
        // Preserve the localized label for speech. On compact widths keep a
        // whole MK transition together rather than dangling the separator.
        ViewThatFits(in: .horizontal) {
            Text(mark).fixedSize()
            Text(mark.replacingOccurrences(of: " · ", with: "\n"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel ?? mark)
    }

    private func upgradeRarity(_ rarity: WeaponRarity) -> some View {
        let tint = Color(hex: rarity.colorHex)
        return HStack(spacing: 5) {
            HStack(spacing: 2) {
                ForEach(0..<rarity.badgeMarkCount, id: \.self) { _ in
                    Capsule().fill(tint).frame(width: 3, height: 8)
                }
            }
            .accessibilityHidden(true)
            Text(rarity.displayName.gameLocalized).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
    }

    private func upgradeSymbol(_ choice: ArmoryChoice) -> String {
        switch choice.kind {
        case .upgrade(let upgrade): upgrade.iconName
        case .expeditionFiller(let filler): switch filler {
            case .repair: "cross.case"
            case .scrap: "hexagon"
            case .damage: "scope"
            case .recharge: "bolt.badge.clock"
            case .health: "shield.lefthalf.filled"
            case .area: "circle.dashed"
        }
        default: choice.chassisPart.map(chassisIcon) ?? "scope"
        }
    }

    private func chassisIcon(_ part: ChassisPart) -> String {
        switch part {
        case .head: "eye"
        case .core: "shield.lefthalf.filled"
        case .arms: "arrow.up.left.and.arrow.down.right"
        case .legs: "figure.walk"
        case .back: "bolt.horizontal"
        }
    }

    private func proposedWeapon(for choice: ArmoryChoice, current: EquippedWeapon?) -> EquippedWeapon? {
        switch choice.kind {
        case let .equip(weapon, slot):
            return EquippedWeapon(weapon: weapon, slot: slot)
        case .rankUp:
            guard let current else { return nil }
            return EquippedWeapon(weapon: current.weapon, slot: current.slot, level: current.level + 1, variant: current.variant)
        case let .evolve(weapon, branch):
            guard let current else { return nil }
            return EquippedWeapon(weapon: weapon, slot: current.slot, level: current.level, evolution: branch, variant: current.variant)
        default:
            return nil
        }
    }

    @ViewBuilder private func gunIcon(_ weapon: EquippedWeapon, size: CGFloat = 36) -> some View {
        if let texture = UIImage(named: ArmoryArt.iconKey(for: weapon)) {
            Image(uiImage: texture).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Image(systemName: "scope").foregroundStyle(IskraStyle.cyan).frame(width: size, height: size)
        }
    }

    private func stageLabel(_ stage: Int) -> String {
        ["I", "II", "III", "IV", "V"][max(0, min(4, stage - 1))]
    }

    private func slotLabel(_ slot: MountSlot) -> String {
        switch slot {
        case .armR: "Правый манипулятор"
        case .armL: "Левый манипулятор"
        case .shR: "Правое плечо"
        case .shL: "Левое плечо"
        case .back: "Спинная рама"
        case .chest: "Грудной порт"
        }
    }

    private func resultPanel(_ result: BattleResult) -> some View {
        let nextMap = continuationMap(for: result)
        let resultChassis = selectedResultBuild?.chassis ?? presentation.chassis
        let returnsToEditor = request.startingModulePractice != nil || request.readyBuild != nil
        let showsEarlyDefeatReturn = result.phase == .defeated && !returnsToEditor && bossDuel == nil
        let retryTitle = if bossDuel != nil { "Повторить дуэль" }
            else if request.startingOperation != nil { "Повторить операцию" }
            else if request.isPractice { "Повторить испытание" }
            else { "Повторить вылазку" }
        return pinnedModalPanel {
            Text(resultTitle(result).gameLocalized)
                .font(.title.weight(.heavy))
                .foregroundStyle(result.isVictory ? IskraStyle.cyan : IskraStyle.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("runResultTitle")
                .accessibilityFocused($focus, equals: .resultTitle)
                .onAppear { focus = .resultTitle }
        } actions: {
            if bossDuel != nil {
                practiceActions {
                    Button(retryTitle.gameLocalized, action: retryRun)
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("retryRun")
                    Button((request.comparisonAttempt == nil ? "К испытаниям" : "К сравнению").gameLocalized, action: onReturn)
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("returnHangar")
                }
            } else if returnsToEditor {
                practiceActions {
                    Button((request.startingModulePractice == nil ? "К сборкам" : "К модулю").gameLocalized, action: onReturn)
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("returnHangar")
                    Button(retryTitle.gameLocalized, action: retryRun)
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("retryRun")
                }
            } else if let nextMap {
                Button(action: { onNextMap(nextMap) }) {
                    Label(nextMap.data.name.gameLocalized, systemImage: "arrow.right.circle.fill")
                }
                .buttonStyle(PrimaryAction())
                .accessibilityLabel("Следующая карта · \(nextMap.data.name.gameLocalized)")
                .accessibilityIdentifier("launchNextCampaignMap")
            } else {
                Button(retryTitle.gameLocalized, action: retryRun)
                    .buttonStyle(PrimaryAction())
                    .accessibilityIdentifier("retryRun")
            }
        } details: {
            if showsEarlyDefeatReturn { resultReturnAction }
            if let practice = request.startingModulePractice {
                moduleReadout(practice)
                    .accessibilityIdentifier("resultPracticeModule")
                if let cue = presentation.modulePracticeCue {
                    Label((presentation.moduleActivationObserved ? cue.outcome : "Срабатывание не зафиксировано").gameLocalized,
                          systemImage: presentation.moduleActivationObserved ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(presentation.moduleActivationObserved ? IskraStyle.cyan : IskraStyle.secondary)
                        .accessibilityIdentifier("modulePracticeOutcome")
                }
            } else {
                Text((request.startingOperation?.data.name ?? supplementalLocationName ?? result.abilityTrial?.trial.title
                      ?? request.startingPracticeScenario?.displayName ?? (request.isPractice ? "Полигон" : result.map.data.name)).gameLocalized)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
            }
            if let trial = result.abilityTrial {
                Label((trial.didDemonstrate ? "Приём выполнен" : "Приём не зафиксирован").gameLocalized,
                      systemImage: trial.didDemonstrate ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(trial.didDemonstrate ? IskraStyle.cyan : IskraStyle.secondary)
                    .accessibilityIdentifier("abilityTrialResult")
                if !trial.didDemonstrate {
                    Text(trial.trial.tip.gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let operation = result.operation {
                operationResultMetrics(operation)
            } else if let arena = result.supplementalArena {
                supplementalArenaResultMetrics(arena, result: result)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        resultMetric("Время", IskraStyle.elapsed(result.elapsed))
                        if !request.isPractice {
                            let scrap = presentation.expeditionSettlement?.reward ?? result.scrap
                            resultMetric("Лом", "+\(scrap.formatted())", tint: IskraStyle.gold)
                        }
                    }
                    GridRow {
                        if !request.isPractice {
                            let count = request.startingSupplementalExpedition?.definition.bossSchedule.count ?? result.scheduledBossCount
                            resultMetric("Боссы", "\(result.bossesDefeated) / \(count)")
                        }
                        resultMetric("Побеждено", result.kills.formatted())
                    }
                }
                .padding(.vertical, 6)
            }
            if result.isQuickSortie, result.bossesDefeated > 0, pilotProgress?.isUnlocked(RobotID.osa) != true {
                Label("В быстрой вылазке ОСА не открывается. Победите Молота в кампании или экспедиции.", systemImage: "lock")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("quickSortieOsaUnlock")
            }
            if let metrics = result.workshopBenchmarkMetrics {
                WorkshopTrialMetricsCard(metrics: metrics)
            }
            if let attempt = request.friendAttempt {
                friendChallengeReadout(result, attempt: attempt)
            }
            ForEach(presentation.unlockedRobots, id: \.self) { robot in
                Label("Новый робот · \(robot.data.name.gameLocalized)", systemImage: "lock.open.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            if let trophy = result.finalTrophy {
                FinalTrophyCard(trophy: trophy, motion: settings.motion, winningBuild: result.winningBuild,
                                rewardedBuild: result.lastCombatBuild, showsWinningBuild: $showsWinningBuild,
                                practice: onPracticeBuild)
            }
            if let mount = resultChassis?.hammerDrive {
                Label("Привод Молота · \(mount.title.gameLocalized)", systemImage: "wrench.and.screwdriver")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .accessibilityIdentifier("resultHammerDrive")
            } else if let mount = resultChassis?.snakeDrive {
                Label("Хвост Змея · \(mount.title.gameLocalized)", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(uiColor: SnakeDriveArt.light))
                    .accessibilityIdentifier("resultSnakeDrive")
            } else if let mount = resultChassis?.spiderDrive {
                Label("Паучий привод · \(mount.title.gameLocalized)", systemImage: "hexagon")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(uiColor: SpiderDriveArt.light))
                    .accessibilityIdentifier("resultSpiderDrive")
            }
            if request.allowsBuildExport, presentation.loadout != nil, presentation.chassis != nil {
                Button(action: prepareFriendBenchmark) {
                    Label("Подготовить вызов другу", systemImage: "flag.checkered")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("startFriendBenchmarkFromResult")
                Button(action: { prepareWorkshopShare(result) }) {
                    Label("Поделиться роботом", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("resultShareRunBuild")
                .accessibilityFocused($focus, equals: .resultBuildShare)
                Button(action: prepareWorkshopSave) {
                    Label("Сохранить сборку", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("resultSaveRunBuild")
                .accessibilityFocused($focus, equals: .resultBuildSave)
            }
            if !isSavingAvailable && !request.isPractice { TemporaryProgressNotice() }
            if !returnsToEditor && bossDuel == nil {
                if nextMap != nil {
                    Button(retryTitle.gameLocalized, action: retryRun)
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("retryRun")
                }
                if !showsEarlyDefeatReturn { resultReturnAction }
            }
        }
        .accessibilityAction(.escape) { onReturn() }
    }

    private var resultReturnAction: some View {
        let returnTitle = if request.startingOperation != nil { "К операциям" }
            else if request.startingAbilityTrial != nil { "К испытаниям" }
            else if request.startingSupplementalArena != nil { "В конструктор" }
            else if request.friendAttempt?.target != nil { "К вызову" }
            else if request.isPractice { "Вернуться" }
            else { "В ангар" }
        Button(returnTitle.gameLocalized, action: onReturn)
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("returnHangar")
    }

    private func retryRun() { onRetry(presentation.buildGoal?.goal) }

    private var bossDuel: WorkshopPracticeScenario? {
        guard let scenario = request.startingPracticeScenario, scenario.duelBoss != nil else { return nil }
        return scenario
    }

    private var withdrawActionTitle: String {
        if bossDuel != nil { return "Закончить дуэль" }
        return request.startingOperation == nil ? "Закончить вылазку" : "Прервать операцию"
    }

    private func practiceActions<Actions: View>(@ViewBuilder _ actions: () -> Actions) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 7))
            : AnyLayout(HStackLayout(spacing: 7))
        return layout { actions() }
    }

    private var supplementalLocationName: String? {
        (request.startingSupplementalExpedition ?? request.startingSupplementalArena)?.definition.name
    }

    private func continuationMap(for result: BattleResult) -> MapID? {
        guard request.isCampaign, !request.isQuickSortie, result.isVictory, let next = result.map.nextCampaignMap,
              pilotProgress?.isUnlocked(next) == true else { return nil }
        return next
    }

    private func resumeRun() {
        guard scenePhase == .active else { return }
        presentation.resume()
    }

    private func resultMetric(_ name: String, _ value: String, tint: Color = IskraStyle.ink) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name.gameLocalized).font(.caption).foregroundStyle(IskraStyle.secondary)
            Text(value).font(.title3.monospacedDigit().weight(.bold)).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func operationResultMetrics(_ result: OperationResult) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(result.goals) { goal in
                Label(goal.detail.map { "\(goal.label.gameLocalized) · \($0.gameLocalized)" } ?? goal.label.gameLocalized,
                      systemImage: goal.isComplete ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline)
                    .foregroundStyle(goal.isComplete ? IskraStyle.cyan : IskraStyle.secondary)
                    .accessibilityValue((goal.isComplete ? "Выполнено" : "Не выполнено").gameLocalized)
            }
            HStack {
                resultMetric("Время", IskraStyle.elapsed(result.elapsed))
                resultMetric("Прочность", Int(result.hp.rounded(.up)).formatted())
                if let reward = presentation.operationSettlement?.reward, reward > 0 {
                    resultMetric("Награда", "+\(reward.formatted())", tint: IskraStyle.gold)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityIdentifier("operationResultMetrics")
    }

    private func supplementalArenaResultMetrics(_ arena: SupplementalArenaResult, result: BattleResult) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            routeResult("Забрать груз", completed: arena.cacheCollected)
            routeResult("Активировать маяк", completed: arena.beaconReached)
            HStack {
                resultMetric("Время", IskraStyle.elapsed(result.elapsed))
                resultMetric("Побеждено", result.kills.formatted())
            }
        }
        .padding(.vertical, 6)
        .accessibilityIdentifier("supplementalArenaResult")
    }

    private func routeResult(_ title: String, completed: Bool) -> some View {
        Label(title.gameLocalized, systemImage: completed ? "checkmark.circle.fill" : "circle")
            .font(.subheadline)
            .foregroundStyle(completed ? IskraStyle.cyan : IskraStyle.secondary)
            .accessibilityValue((completed ? "Выполнено" : "Не выполнено").gameLocalized)
    }

    private func resultTitle(_ result: BattleResult) -> String {
        if result.isQuickSortie {
            if result.isVictory { return "Быстрая вылазка пройдена" }
            if result.phase == .withdrawn, result.elapsed + 1e-8 >= BattleConfiguration.quickSortieDuration {
                return "Время вышло"
            }
        }
        if let operation = result.operation { return operation.outcome.title }
        if result.supplementalExpedition != nil {
            if result.isVictory { return "Экспедиция пройдена" }
            return result.phase == .defeated ? "Робот выбыл" : "Экспедиция завершена"
        }
        if let arena = result.supplementalArena {
            if arena.isComplete { return "Маршрут пройден" }
            return result.phase == .defeated ? "Робот выбыл" : "Испытание завершено"
        }
        if result.abilityTrial != nil && result.phase != .defeated { return "Испытание завершено" }
        switch result.phase {
        case .victory:
            if bossDuel != nil { return "Босс побеждён" }
            return request.isPractice ? "Испытание пройдено" : "Сектор очищен"
        case .defeated: return "Робот выбыл"
        default:
            if let scenario = request.startingPracticeScenario, result.elapsed + 1e-8 >= scenario.duration {
                return "Время истекло"
            }
            return request.isPractice ? "Испытание завершено" : "Вылазка завершена"
        }
    }

    private func modalPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(IskraStyle.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    private func pinnedModalPanel<Header: View, Actions: View, Details: View>(
        @ViewBuilder _ header: () -> Header,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder details: () -> Details
    ) -> some View {
        modalPanel {
            header()
            actions()
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 12, content: details)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12, content: details)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

private struct ArmoryUpgradeDetail: Identifiable {
    let id: String
    let title: String
    let text: String
}

private struct ArmoryUpgradeOffer {
    let choice: ArmoryChoice
    let weapon: EquippedWeapon?
    let previousStage: Int?
    let module: ChassisModule?
    let previousRank: Int

    var title: String {
        if case .module(let part) = choice.kind { return module?.rankDefinition?.name ?? part.displayName }
        if case .rankUp(let weapon) = choice.kind {
            let rank = String(localized: "Ур. \(choice.level)")
            return "\(weapon.displayName.gameLocalized) · \(rank)"
        }
        return choice.name
    }

    var summary: String { (module?.rankDefinition?.summary ?? choice.summary).gameLocalized }
    var rarity: WeaponRarity? { weapon?.variantDefinition?.rarity ?? module?.edition?.rarity }
    var tint: String? { weapon?.colorHex ?? module?.chassisBranch?.colorHex }
    var lead: String {
        let sentence = summary.components(separatedBy: ". ").first ?? summary
        switch choice.kind {
        case .rankUp, .module:
            return sentence.components(separatedBy: ", ").first ?? sentence
        default:
            return sentence
        }
    }
}

private struct FinalTrophyCard: View {
    let trophy: BattleTrophyReward
    let motion: GameMotionPreference
    let winningBuild: LastCombatBuild?
    let rewardedBuild: LastCombatBuild?
    @Binding var showsWinningBuild: Bool
    let practice: (LastCombatBuild) -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "trophy.fill")
                    .scaleEffect(revealed || motion.reducesMotion(system: systemReducesMotion) ? 1 : 0.65)
                    .accessibilityHidden(true)
                Text("Трофей последнего босса")
                    .font(.subheadline.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(IskraStyle.gold)
            Label("+\(trophy.scrap.formatted()) лома", systemImage: "hexagon.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(IskraStyle.gold)
            if let winningBuild, let rewardedBuild, winningBuild != rewardedBuild {
                let selected = showsWinningBuild ? winningBuild : rewardedBuild
                Picker("Сборка", selection: $showsWinningBuild) {
                    Text("В бою").tag(true)
                    Text("С трофеем").tag(false)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("resultBuildVersion")
                changes(in: selected, comparedTo: showsWinningBuild ? rewardedBuild : winningBuild)
                Button { practice(selected) } label: {
                    Label("Испытать на полигоне", systemImage: "scope")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("practiceResultBuild")
            } else {
                ForEach(Array(trophy.items.enumerated()), id: \.offset) { _, item in
                    reward(item)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.gold.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(IskraStyle.gold.opacity(0.4)).allowsHitTesting(false) }
        .accessibilityIdentifier("finalCampaignTrophy")
        .onAppear {
            if motion.reducesMotion(system: systemReducesMotion) { revealed = true }
            else { withAnimation(.easeOut(duration: 0.22)) { revealed = true } }
        }
    }

    @ViewBuilder
    private func changes(in build: LastCombatBuild, comparedTo other: LastCombatBuild) -> some View {
        ForEach(build.loadout.weapons.filter { $0 != other.loadout[$0.weapon] }) { mount in
            let item = mount.evolution.map { BattleTrophyItem.evolution(weapon: mount.weapon, evolution: $0) }
                ?? .weaponRank(weapon: mount.weapon, level: mount.level)
            reward(item, edition: mount.variantDefinition?.name)
        }
        ForEach(build.chassis.modules.filter { $0 != other.chassis[$0.part] }, id: \.part) { module in
            reward(.chassisRank(part: module.part, rank: module.rank, branch: module.branch),
                   edition: module.edition?.name)
        }
    }

    private func reward(_ item: BattleTrophyItem, edition: String? = nil) -> some View {
        let info = item.readout
        return HStack(spacing: 8) {
            Image(info.icon).resizable().scaledToFit().frame(width: 29, height: 29).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title.gameLocalized).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: info.colorHex))
                Text([info.detail, edition].compactMap { $0?.gameLocalized }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(IskraStyle.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension BattleTrophyItem {
    var readout: (title: String, detail: String, icon: String, colorHex: String) {
        switch self {
        case let .evolution(weapon, evolution):
            return (evolution.displayName, weapon.displayName, weapon.iconName(stage: 4, evolution: evolution), evolution.colorHex)
        case let .weaponRank(weapon, level):
            return (weapon.displayName, String(localized: "Уровень \(level)"), weapon.iconName(stage: Armory.stage(at: level)), weapon.colorHex)
        case let .chassisRank(part, rank, branch):
            let name = branch.flatMap(part.chassisDefinition.branch)?.name ?? part.displayName
            let roman = [1: "I", 2: "II", 3: "III", 4: "IV", 5: "V"][rank] ?? String(rank)
            return (name, String(localized: "МК-\(roman)"), "module-icon-\(part.rawValue)", part.colorHex)
        }
    }
}

private enum BattleFocus: Hashable {
    case pauseButton, pauseTitle, upgradeTitle, hammerDriveTitle, snakeDriveTitle, spiderDriveTitle, resultTitle, buildGoalButton, developmentButton, pauseBuildSave, resultBuildSave, resultBuildShare
}

private struct CampaignRouteObjective: Identifiable, Equatable {
    enum Kind: String { case beacon, cache }
    private static let bearings = ["справа", "справа внизу", "внизу", "слева внизу", "слева",
                                   "слева вверху", "вверху", "справа вверху"]

    let id: Kind
    let title: String
    let distance: Int
    let direction: Int

    var bearing: String {
        let index = Int((Double(direction) / 45).rounded())
        return Self.bearings[(index + Self.bearings.count) % Self.bearings.count]
    }

    @MainActor
    init(id: Kind, title: String, position: Vector2, player: Vector2) {
        self.id = id
        self.title = title
        let x = position.x - player.x, y = position.y - player.y
        distance = Int((hypot(x, y) / 10).rounded())
        direction = Int((atan2(-y * Double(BattleScene.groundScale), x) * 180 / .pi).rounded())
    }
}

private extension WorkshopModulePractice.Subject {
    var title: String {
        switch self {
        case .weapon(let weapon): weapon.displayName
        case .chassis(let module): module.chassisBranch?.name ?? module.part.displayName
        }
    }

    var rank: Int {
        switch self {
        case .weapon(let weapon): weapon.stage
        case .chassis(let module): module.rank
        }
    }

    var edition: (name: String, rarity: WeaponRarity)? {
        switch self {
        case .weapon(let weapon): weapon.variantDefinition.map { ($0.name, $0.rarity) }
        case .chassis(let module): module.edition.map { ($0.name, $0.rarity) }
        }
    }

    var summary: String? {
        switch self {
        case .weapon(let weapon): weapon.summary
        case .chassis(let module): module.rankDefinition?.summary
        }
    }
}

private enum ModulePracticeCue {
    case radar, visor, hacker

    init?(_ practice: WorkshopModulePractice) {
        guard case .chassis(let module) = practice.subject, module.part == .head else { return nil }
        switch module.branch {
        case .b where module.rank >= 4: self = .radar
        case .c: self = .visor
        case .e: self = .hacker
        default: return nil
        }
    }

    var tip: String {
        switch self {
        case .radar: "Дождитесь первого импульса. Он притянет синие кристаллы."
        case .visor: "Подойдите к цели. Визор выстрелит автоматически."
        case .hacker: "Подойдите к лёгкому врагу. Хакер переключит его на вашу сторону."
        }
    }

    var outcome: String {
        switch self {
        case .radar: "Импульс радара сработал"
        case .visor: "Визор выпустил лучи"
        case .hacker: "Хакер перехватил врага"
        }
    }

    func matches(_ effect: ChassisEffectState) -> Bool {
        switch self {
        case .radar: effect.mechanic == .radarPulse && effect.kind == .blast
        case .visor: effect.mechanic == .visor && effect.kind == .beam
        case .hacker: effect.mechanic == .hacker && effect.kind == .beam && effect.emitter == "hackEmitter"
        }
    }
}

@MainActor
private struct BattleGamepadInput {
    struct Buttons: OptionSet {
        let rawValue: UInt8

        static let a = Self(rawValue: 1 << 0)
        static let b = Self(rawValue: 1 << 1)
        static let x = Self(rawValue: 1 << 2)
        static let y = Self(rawValue: 1 << 3)
        static let rightShoulder = Self(rawValue: 1 << 4)
        static let rightTrigger = Self(rawValue: 1 << 5)
        static let menu = Self(rawValue: 1 << 6)
    }

    struct Frame {
        var movement = Vector2.zero
        var pressed: Buttons = []
    }

    private weak var previousPad: GCExtendedGamepad?
    private var previousButtons: Buttons = []
    private var requiresNeutral = true

    mutating func stopMovement() { requiresNeutral = true }

    mutating func poll(movementAllowed: Bool) -> Frame {
        guard let pad = GCController.current?.extendedGamepad
            ?? GCController.controllers().lazy.compactMap(\.extendedGamepad).first else {
            self = Self()
            return Frame()
        }
        var buttons: Buttons = []
        if pad.buttonA.isPressed { buttons.insert(.a) }
        if pad.buttonB.isPressed { buttons.insert(.b) }
        if pad.buttonX.isPressed { buttons.insert(.x) }
        if pad.buttonY.isPressed { buttons.insert(.y) }
        if pad.rightShoulder.isPressed { buttons.insert(.rightShoulder) }
        if pad.rightTrigger.isPressed { buttons.insert(.rightTrigger) }
        if pad.buttonMenu.isPressed { buttons.insert(.menu) }

        if previousPad !== pad {
            previousPad = pad
            previousButtons = buttons
            stopMovement()
        }
        let pressed = buttons.subtracting(previousButtons)
        previousButtons = buttons

        guard movementAllowed else {
            stopMovement()
            return Frame(pressed: pressed)
        }
        let movement = Self.movement(on: pad)
        if movement == .zero { requiresNeutral = false }
        return Frame(movement: requiresNeutral ? .zero : movement, pressed: pressed)
    }

    private static func movement(on pad: GCExtendedGamepad) -> Vector2 {
        // Game Controller and the battle scene both use positive Y for up.
        let x = Double(pad.leftThumbstick.xAxis.value)
        let y = Double(pad.leftThumbstick.yAxis.value)
        let length = hypot(x, y)
        let deadZone = 0.2
        if length > deadZone {
            let strength = min(1, (length - deadZone) / (1 - deadZone))
            return Vector2(x: x / length * strength, y: y / length * strength)
        }
        let horizontal = Double((pad.dpad.right.isPressed ? 1 : 0) - (pad.dpad.left.isPressed ? 1 : 0))
        let vertical = Double((pad.dpad.up.isPressed ? 1 : 0) - (pad.dpad.down.isPressed ? 1 : 0))
        let dpadLength = max(1, hypot(horizontal, vertical))
        return Vector2(x: horizontal / dpadLength, y: vertical / dpadLength)
    }
}

@MainActor
private final class RunPresentation: ObservableObject {
    let scene: BattleScene
    let campaignProtocol: CampaignProtocol?
    let modulePracticeCue: ModulePracticeCue?
    @Published private(set) var hud: BattleHUD
    @Published private(set) var result: BattleResult?
    @Published private(set) var operation: OperationProgress?
    @Published private(set) var buildGoal: BuildGoalProgress?
    @Published private(set) var campaignProtocolRepairUsed: Bool
    @Published private(set) var relaySurgeSeconds = 0
    @Published private(set) var campaignRouteObjectives: [CampaignRouteObjective] = []
    @Published private(set) var beaconIsNewlyLinked = false
    @Published private(set) var operationSettlement: OperationSettlement?
    @Published private(set) var expeditionSettlement: SupplementalExpeditionSettlement?
    @Published private(set) var upgrades: [Upgrade] = []
    @Published private(set) var armoryChoices: [ArmoryChoice] = []
    @Published private(set) var loadout: RobotLoadout?
    @Published private(set) var chassis: ChassisBuild?
    @Published private(set) var weaponCycles: [WeaponCycleReadout]
    @Published private(set) var choosingChassisPart: ChassisPart?
    @Published private(set) var dashCharges = 1
    @Published private(set) var dashCapacity = 1
    @Published private(set) var recentEdition: CampaignEditionEvent?
    @Published private(set) var recentOperationTrophy: BattleTrophyReceipt?
    @Published private(set) var recentExpeditionTrophy: BattleTrophyReceipt?
    @Published private(set) var recentWeaponLink: WeaponLinkPulse?
    @Published private(set) var recentStatusReaction: StatusReactionPulse?
    @Published private(set) var editionReserve: CampaignEditionReserve?
    @Published private(set) var editionComparison: CampaignEditionComparison?
    @Published private(set) var rerollsRemaining = 0
    @Published private(set) var banishesRemaining = 0
    @Published private(set) var canRerollArmoryChoices = false
    @Published private(set) var banishableArmoryChoices: [ArmoryChoice] = []
    @Published private(set) var isPaused = false
    @Published private(set) var unlockedRobots: [RobotID] = []
    @Published private(set) var moduleActivationObserved = false
    @Published private var overdriveTransition: Double?
    @Published private(set) var chassisAssembly: ChassisAssembly?
    @Published private(set) var hammerSalvagePending = false
    @Published private(set) var hammerSalvageReady = false
    @Published private(set) var snakeSalvagePending = false
    @Published private(set) var snakeSalvageReady = false
    @Published private(set) var spiderSalvagePending = false
    @Published private(set) var spiderSalvageReady = false
    var bossSalvagePending: Bool { hammerSalvagePending || snakeSalvagePending || spiderSalvagePending }
    @Published private(set) var recentHammerDrive: BossSalvageMount?
    @Published private var pendingCommands: Set<CombatCommand> = []
    @Published private var hasCombatOutcome: Bool

    private enum CombatCommand: Hashable {
        case dash, overdrive
    }

    private let saveOutcome: (BattleResult) -> [RobotID]
    private let saveDiscoveries: ([CampaignEditionFind]) -> Void
    private let saveAssemblies: (Set<String>) -> Void
    private let discoverHammerDrive: () -> Void
    private let discoverSnakeDrive: () -> Void
    private let discoverSpiderDrive: () -> Void
    private let saveMilestones: (Set<PrototypeMilestone>) -> [RobotID]
    private let saveEncounters: (EncounterObservation) -> Void
    private let saveOperation: (OperationResult) -> OperationSettlement?
    private let saveExpedition: (BattleResult) -> (SupplementalExpeditionSettlement?, [RobotID])
    private let tracksMilestones: Bool
    private let showcaseRobot: RobotID?
    private(set) var buildHistory = BuildShowcaseHistory()
    private var needsRestoredSnapshot = false
    private var didSaveOutcome = false
    private var encounterTracker: EncounterTracker?
    private var knownDiscoveries: [CampaignEditionFind] = []
    private var knownAssemblies: Set<String>
    private var knownMilestones = Set<PrototypeMilestone>()
    private var nextRouteObjectiveUpdate = 0.0
    private var fieldTrophyNotice: (id: Int, remaining: Double)?
    private var queuedEditionNotice: (event: CampaignEditionEvent, remaining: Double)?
    private var lastNoticeUpdate: Double?
    private var hammerSalvageRevealedAt: Double?
    private var snakeSalvageRevealedAt: Double?
    private var spiderSalvageRevealedAt: Double?
    private var hammerDriveInstalledAt: Double?
    private var gamepadEnabled = false
    private var gamepadInput = BattleGamepadInput()

    init(request: RunRequest, restoredRun: RestoredCampaignRun?, checkpointsEnabled: Bool,
         saveCheckpoint: @escaping (SavedCampaignRun, Bool) -> Void,
         saveOutcome: @escaping (BattleResult) -> [RobotID],
         saveDiscoveries: @escaping ([CampaignEditionFind]) -> Void,
         knownAssemblies: Set<String>, saveAssemblies: @escaping (Set<String>) -> Void,
         discoverHammerDrive: @escaping () -> Void,
         discoverSnakeDrive: @escaping () -> Void,
         discoverSpiderDrive: @escaping () -> Void,
         saveMilestones: @escaping (Set<PrototypeMilestone>) -> [RobotID],
         saveEncounters: @escaping (EncounterObservation) -> Void,
         saveOperation: @escaping (OperationResult) -> OperationSettlement?,
         saveExpedition: @escaping (BattleResult) -> (SupplementalExpeditionSettlement?, [RobotID])) {
        let setup = checkpointsEnabled && restoredRun == nil ? request.checkpointSetup(discoveredAssemblies: knownAssemblies) : nil
        let scene = BattleScene(map: request.map, robot: request.robot, seed: request.seed,
                                configuration: request.configuration,
                                startingLoadout: request.loadout, sandbox: request.isPractice,
                                permanentUpgrades: request.startingBonuses, startingChassis: request.startingChassis,
                                chassisAchievements: request.chassisAchievements,
                                startingPracticeScenario: request.startingPracticeScenario,
                                startingOperation: request.startingOperation, startingBuildGoal: request.startingBuildGoal,
                                startingCampaignProtocol: request.startingCampaignProtocol,
                                unlockedCampaignProtocols: request.unlockedCampaignProtocols,
                                startingAbilityTrial: request.startingAbilityTrial,
                                startingSupplementalArena: request.startingSupplementalArena,
                                startingSupplementalExpedition: request.startingSupplementalExpedition,
                                discoveredChassisAssemblies: knownAssemblies,
                                startingModulePractice: request.startingModulePractice,
                                restoredBattle: restoredRun?.battle, checkpointSetup: setup,
                                checkpointRunID: checkpointsEnabled ? request.id : nil)
        self.scene = scene
        self.modulePracticeCue = request.startingModulePractice.flatMap(ModulePracticeCue.init)
        self.campaignProtocol = scene.currentSnapshot.campaignProtocol
        self.campaignProtocolRepairUsed = scene.currentSnapshot.campaignProtocolRepairUsed
        self.hud = scene.currentSnapshot.hud
        self.hasCombatOutcome = scene.currentSnapshot.result != nil
        self.operation = scene.currentSnapshot.operation
        self.buildGoal = scene.currentSnapshot.buildGoal
        self.loadout = scene.currentSnapshot.loadout
        self.chassis = scene.currentSnapshot.chassis
        self.weaponCycles = scene.currentSnapshot.weaponCycles
        self.dashCharges = scene.currentSnapshot.dashCharges
        self.dashCapacity = scene.currentSnapshot.dashCapacity
        self.saveOutcome = saveOutcome
        self.saveDiscoveries = saveDiscoveries
        self.knownAssemblies = knownAssemblies
        self.saveAssemblies = saveAssemblies
        self.discoverHammerDrive = discoverHammerDrive
        self.discoverSnakeDrive = discoverSnakeDrive
        self.discoverSpiderDrive = discoverSpiderDrive
        self.saveMilestones = saveMilestones
        self.saveEncounters = saveEncounters
        self.saveOperation = saveOperation
        self.saveExpedition = saveExpedition
        self.tracksMilestones = request.isCampaign && !request.isQuickSortie
        self.showcaseRobot = request.allowsBuildExport ? request.robot : nil
        if let restoredRun {
            self.buildHistory = restoredRun.saved.history
            self.isPaused = true
            self.needsRestoredSnapshot = true
        }
        let encounterSource = request.startingOperation.map(EncounterSource.operation)
            ?? (request.isCampaign ? .campaign(request.map) : nil)
        self.encounterTracker = encounterSource.map { EncounterTracker(source: $0) }
        recordShowcase(scene.currentSnapshot)
        updateCampaignRouteHUD(scene.currentSnapshot)
        scene.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        if checkpointsEnabled {
            scene.onCheckpoint = { [weak self] checkpoint, immediately in
                guard let self else { return }
                recordShowcase(self.scene.currentSnapshot)
                saveCheckpoint(SavedCampaignRun(checkpoint: checkpoint, history: buildHistory), immediately)
            }
        }
        scene.pollGamepad = { [weak self] in self?.pollGamepad() ?? .zero }
    }

    func publishRestoredSnapshot() {
        guard needsRestoredSnapshot else { return }
        needsRestoredSnapshot = false
        // A pending upgrade freezes simulation and may never produce a new
        // update callback. Publish that choice before accepting resume input.
        receive(scene.currentSnapshot)
    }

    var hasChoices: Bool { !armoryChoices.isEmpty || !upgrades.isEmpty }

    var dashState: CombatAction.State {
        if hasCombatOutcome || chassisAssembly != nil || overdriveTransition != nil || pendingCommands.contains(.dash) { return .locked }
        return hud.dashProgress >= 1 ? .ready : .charging(hud.dashProgress)
    }

    var overdriveState: CombatAction.State {
        if hasCombatOutcome || chassisAssembly != nil { return .locked }
        if let overdriveTransition { return .transforming(overdriveTransition) }
        if hud.overdriveRemaining > 0 { return .active(hud.overdriveProgress) }
        if pendingCommands.contains(.overdrive) { return .locked }
        return hud.overdriveProgress >= 1 ? .ready : .charging(hud.overdriveProgress)
    }

    func requestDash() {
        guard result == nil, !isPaused, !hasChoices, !bossSalvagePending, dashState == .ready else { return }
        pendingCommands.insert(.dash)
        scene.requestDash()
    }

    func requestOverdrive() {
        guard result == nil, !isPaused, !hasChoices, !bossSalvagePending, overdriveState == .ready else { return }
        pendingCommands.insert(.overdrive)
        scene.requestOverdrive()
    }

    func pause() {
        guard result == nil, !isPaused else { return }
        gamepadInput.stopMovement()
        scene.setSuspended(true)
        if !pendingCommands.isEmpty { pendingCommands.removeAll() }
        isPaused = true
    }

    func resume() {
        guard result == nil, isPaused else { return }
        scene.setSuspended(false)
        isPaused = false
    }

    func setGamepadEnabled(_ enabled: Bool) {
        guard gamepadEnabled != enabled else { return }
        gamepadEnabled = enabled
        gamepadInput = BattleGamepadInput()
    }

    private func pollGamepad() -> Vector2 {
        guard gamepadEnabled, result == nil else { return .zero }
        let snapshot = scene.currentSnapshot
        let isFighting = snapshot.phase == .playing && !hasChoices && !snapshot.bossSalvagePending
        let controlsRobot = isFighting && !isPaused && snapshot.chassisAssembly == nil
        let frame = gamepadInput.poll(movementAllowed: controlsRobot)
        if isPaused {
            if !frame.pressed.isDisjoint(with: [.b, .menu]) { resume() }
            return .zero
        }
        if snapshot.hammerSalvagePending, hammerSalvageReady {
            if frame.pressed.contains(.a) { installHammerDrive(.arms) }
            else if frame.pressed.contains(.x) { installHammerDrive(.legs) }
            return .zero
        }
        if snapshot.snakeSalvagePending, snakeSalvageReady {
            if frame.pressed.contains(.a) { installSnakeDrive(.legs) }
            else if frame.pressed.contains(.x) { installSnakeDrive(.back) }
            else if frame.pressed.contains(.b) { storeSnakeDrive() }
            return .zero
        }
        if snapshot.spiderSalvagePending, spiderSalvageReady {
            if frame.pressed.contains(.a) { installSpiderDrive(.legs) }
            else if frame.pressed.contains(.x) { installSpiderDrive(.back) }
            else if frame.pressed.contains(.b) { storeSpiderDrive() }
            return .zero
        }
        guard isFighting else { return .zero }
        if frame.pressed.contains(.menu) {
            pause()
            return .zero
        }
        if controlsRobot {
            if !frame.pressed.isDisjoint(with: [.a, .rightShoulder]) { requestDash() }
            if !frame.pressed.isDisjoint(with: [.x, .y, .rightTrigger]) { requestOverdrive() }
        }
        return frame.movement
    }

    func choose(_ upgrade: Upgrade) {
        guard !isPaused, armoryChoices.isEmpty, upgrades.contains(upgrade) else { return }
        scene.chooseUpgrade(upgrade)
    }

    func choose(_ choice: ArmoryChoice) {
        guard !isPaused, armoryChoices.contains(where: { $0.id == choice.id }) else { return }
        scene.chooseArmory(choice)
    }

    func reroll() {
        guard !isPaused else { return }
        scene.rerollArmory()
    }

    func cancelChassisBranch() {
        guard !isPaused else { return }
        scene.cancelChassisBranch()
    }

    func installEditionReserve() {
        guard isPaused else { return }
        scene.installEditionReserve()
    }

    func repositionChassisWeapon(_ weapon: WeaponID, to slot: MountSlot) {
        guard isPaused else { return }
        scene.repositionChassisWeapon(weapon, to: slot)
    }

    func buildGoalProgress(for goal: BuildGoal) -> BuildGoalProgress? { scene.buildGoalProgress(for: goal) }

    func setBuildGoal(_ goal: BuildGoal?) -> Bool {
        isPaused && scene.setBuildGoal(goal)
    }

    func setEvolutionPlan(_ evolution: EvolutionID) -> Bool {
        isPaused && scene.setEvolutionPlan(evolution)
    }

    func banish(_ choice: ArmoryChoice) {
        guard !isPaused, armoryChoices.contains(choice) else { return }
        scene.banishArmory(choice)
    }

    func withdraw() {
        guard result == nil, isPaused else { return }
        scene.withdraw()
    }

    func installHammerDrive(_ mount: BossSalvageMount) {
        guard (hammerSalvageReady && !isPaused) || (isPaused && !bossSalvagePending) else { return }
        scene.installHammerDrive(mount)
    }

    func installSnakeDrive(_ mount: SnakeSalvageMount) {
        guard (snakeSalvageReady && !isPaused) || (isPaused && !bossSalvagePending) else { return }
        scene.installSnakeDrive(mount)
    }

    func storeSnakeDrive() {
        guard snakeSalvageReady, !isPaused else { return }
        scene.storeSnakeDrive()
    }

    func installSpiderDrive(_ mount: SpiderSalvageMount) {
        guard (spiderSalvageReady && !isPaused) || (isPaused && !bossSalvagePending) else { return }
        scene.installSpiderDrive(mount)
    }

    func storeSpiderDrive() {
        guard spiderSalvageReady, !isPaused else { return }
        scene.storeSpiderDrive()
    }

    private func receive(_ snapshot: BattleSnapshot) {
        // Victory can still animate while the simulation has already ended.
        let hasOutcome = snapshot.result != nil
        if hasCombatOutcome != hasOutcome { hasCombatOutcome = hasOutcome }
        if snapshot.hammerSalvagePending != hammerSalvagePending {
            hammerSalvagePending = snapshot.hammerSalvagePending
            hammerSalvageRevealedAt = hammerSalvagePending ? snapshot.visualTime : nil
            if hammerSalvagePending { discoverHammerDrive() }
        }
        let hold = scene.prefersReducedMotion ? 0.1 : 0.72
        if snapshot.snakeSalvagePending != snakeSalvagePending {
            snakeSalvagePending = snapshot.snakeSalvagePending
            snakeSalvageRevealedAt = snakeSalvagePending ? snapshot.visualTime : nil
            if snakeSalvagePending { discoverSnakeDrive() }
        }
        let snakeReady = snakeSalvageRevealedAt.map { snapshot.visualTime - $0 >= hold } ?? false
        if snakeSalvageReady != snakeReady { snakeSalvageReady = snakeReady }
        if snapshot.spiderSalvagePending != spiderSalvagePending {
            spiderSalvagePending = snapshot.spiderSalvagePending
            spiderSalvageRevealedAt = spiderSalvagePending ? snapshot.visualTime : nil
            if spiderSalvagePending { discoverSpiderDrive() }
        }
        let spiderReady = spiderSalvageRevealedAt.map { snapshot.visualTime - $0 >= hold } ?? false
        if spiderSalvageReady != spiderReady { spiderSalvageReady = spiderReady }
        let ready = hammerSalvageRevealedAt.map { snapshot.visualTime - $0 >= hold } ?? false
        if hammerSalvageReady != ready { hammerSalvageReady = ready }
        if let mount = snapshot.chassis?.hammerDrive, chassis?.hammerDrive != mount {
            hammerDriveInstalledAt = snapshot.visualTime
            recentHammerDrive = mount
        }
        if let installed = hammerDriveInstalledAt, snapshot.visualTime - installed >= 2.4 {
            hammerDriveInstalledAt = nil
            recentHammerDrive = nil
        }
        if !moduleActivationObserved, let cue = modulePracticeCue, snapshot.chassisEffects.contains(where: cue.matches) {
            moduleActivationObserved = true
        }
        if let discovered = encounterTracker?.observe(snapshot, viewport: scene.encounterViewport) {
            saveEncounters(discovered)
        }
        if operation != snapshot.operation { operation = snapshot.operation }
        updateCampaignRouteHUD(snapshot)
        if buildGoal != snapshot.buildGoal { buildGoal = snapshot.buildGoal }
        if campaignProtocolRepairUsed != snapshot.campaignProtocolRepairUsed {
            campaignProtocolRepairUsed = snapshot.campaignProtocolRepairUsed
        }
        let surgeSeconds = Int(snapshot.relaySurgeRemaining.rounded(.up))
        if relaySurgeSeconds != surgeSeconds { relaySurgeSeconds = surgeSeconds }
        let transition = snapshot.overdriveTransitionElapsed.map { _ in snapshot.overdrivePoseProgress }
        if overdriveTransition != transition { overdriveTransition = transition }
        if chassisAssembly != snapshot.chassisAssembly { chassisAssembly = snapshot.chassisAssembly }
        if hud != snapshot.hud { hud = snapshot.hud }
        if weaponCycles != snapshot.weaponCycles { weaponCycles = snapshot.weaponCycles }
        if recentWeaponLink != snapshot.weaponLinkPulses.last { recentWeaponLink = snapshot.weaponLinkPulses.last }
        let reaction = snapshot.statusReactions.last { pulse in
            guard pulse.showsCaption, snapshot.visualTime - pulse.impactTime < 0.9 else { return false }
            guard let viewport = scene.encounterViewport else { return true }
            return abs(pulse.origin.x - viewport.center.x) <= viewport.halfExtent.x + pulse.radius
                && abs(pulse.origin.y - viewport.center.y) <= viewport.halfExtent.y + pulse.radius
        }
        if recentStatusReaction != reaction { recentStatusReaction = reaction }
        if upgrades != snapshot.upgradeChoices { upgrades = snapshot.upgradeChoices }
        if armoryChoices != snapshot.armoryChoices { armoryChoices = snapshot.armoryChoices }
        if rerollsRemaining != snapshot.rerollsRemaining { rerollsRemaining = snapshot.rerollsRemaining }
        if banishesRemaining != snapshot.banishesRemaining { banishesRemaining = snapshot.banishesRemaining }
        if canRerollArmoryChoices != snapshot.canRerollArmoryChoices { canRerollArmoryChoices = snapshot.canRerollArmoryChoices }
        if banishableArmoryChoices != snapshot.banishableArmoryChoices { banishableArmoryChoices = snapshot.banishableArmoryChoices }
        if loadout != snapshot.loadout || chassis != snapshot.chassis { recordShowcase(snapshot) }
        if loadout != snapshot.loadout { loadout = snapshot.loadout }
        if chassis != snapshot.chassis { chassis = snapshot.chassis }
        if choosingChassisPart != snapshot.choosingChassisPart { choosingChassisPart = snapshot.choosingChassisPart }
        if dashCharges != snapshot.dashCharges { dashCharges = snapshot.dashCharges }
        if dashCapacity != snapshot.dashCapacity { dashCapacity = snapshot.dashCapacity }
        updateBattleNotices(snapshot)
        if editionReserve != snapshot.editionReserve { editionReserve = snapshot.editionReserve }
        if editionComparison != snapshot.editionComparison { editionComparison = snapshot.editionComparison }
        if knownDiscoveries != snapshot.editionFinds {
            knownDiscoveries = snapshot.editionFinds
            saveDiscoveries(knownDiscoveries)
        }
        if knownAssemblies != snapshot.discoveredChassisAssemblies {
            let newlySeen = snapshot.discoveredChassisAssemblies.subtracting(knownAssemblies)
            knownAssemblies.formUnion(newlySeen)
            if !newlySeen.isEmpty { saveAssemblies(newlySeen) }
        }
        if tracksMilestones {
            let observed = PrototypeMilestone.observed(in: snapshot).subtracting(knownMilestones)
            if !observed.isEmpty {
                knownMilestones.formUnion(observed)
                recordUnlocks(saveMilestones(observed))
            }
        }
        if !pendingCommands.isEmpty { pendingCommands.removeAll() }
        if result == nil, let outcome = snapshot.result {
            // Settle rewards before a presentation delay can be interrupted by leaving the app.
            if !didSaveOutcome {
                didSaveOutcome = true
                if let operation = outcome.operation {
                    operationSettlement = saveOperation(operation)
                } else if outcome.supplementalExpedition != nil {
                    let (settlement, unlocked) = saveExpedition(outcome)
                    expeditionSettlement = settlement
                    recordUnlocks(unlocked)
                } else {
                    recordUnlocks(saveOutcome(outcome))
                }
            }
            if !scene.showsVictoryWreck { result = outcome }
        }
    }

    private func recordShowcase(_ snapshot: BattleSnapshot) {
        guard let showcaseRobot, let chassis = snapshot.chassis, let loadout = snapshot.loadout else { return }
        buildHistory.record(.init(robot: showcaseRobot, chassis: chassis, loadout: loadout, elapsed: snapshot.hud.elapsed))
    }

    private func updateCampaignRouteHUD(_ snapshot: BattleSnapshot) {
        guard let route = snapshot.campaignRoute else { return }
        let time = snapshot.hud.elapsed
        let awaitsFirstBoss = snapshot.hud.boss == nil && snapshot.hud.bossesDefeated == 0
        let showsLink = awaitsFirstBoss && (route.beaconActivatedAt.map { snapshot.visualTime - $0 < 2.8 } ?? false)
        if beaconIsNewlyLinked != showsLink { beaconIsNewlyLinked = showsLink }

        guard route.showsGuidance, time >= nextRouteObjectiveUpdate else { return }
        nextRouteObjectiveUpdate = time + 0.2
        let hero = snapshot.playerPosition
        var objectives: [CampaignRouteObjective] = []
        if route.showsCacheObjective {
            objectives.append(CampaignRouteObjective(id: .cache, title: "Запас лома", position: route.cache, player: hero))
        }
        if route.showsBeaconObjective {
            objectives.append(CampaignRouteObjective(id: .beacon, title: route.beaconName, position: route.beacon, player: hero))
        }
        if campaignRouteObjectives != objectives { campaignRouteObjectives = objectives }
    }

    private func updateBattleNotices(_ snapshot: BattleSnapshot) {
        let elapsed = max(0, snapshot.visualTime - (lastNoticeUpdate ?? snapshot.visualTime))
        lastNoticeUpdate = snapshot.visualTime

        let fieldTrophy = snapshot.expeditionTrophy ?? snapshot.operationTrophy
        if fieldTrophyNotice?.id != fieldTrophy?.id {
            fieldTrophyNotice = fieldTrophy.map { ($0.id, 3.2) }
        }
        if let edition = snapshot.editionEvents.last, queuedEditionNotice?.event.id != edition.id {
            queuedEditionNotice = (edition, 2.8)
        }

        // Hold the timers while the boss or assembly occupies the notice area.
        let canShow = !snapshot.hud.prioritizesBossHUD && snapshot.chassisAssembly?.showsRunNotice != true
            && !bossSalvagePending && recentHammerDrive == nil
        let showsTrophy = canShow && (fieldTrophyNotice?.remaining ?? 0) > 0
        if showsTrophy { fieldTrophyNotice?.remaining -= elapsed }
        let showsEdition = canShow && !showsTrophy && (queuedEditionNotice?.remaining ?? 0) > 0
        if showsEdition { queuedEditionNotice?.remaining -= elapsed }

        let operationTrophy = showsTrophy ? snapshot.operationTrophy : nil
        if recentOperationTrophy != operationTrophy { recentOperationTrophy = operationTrophy }
        let expeditionTrophy = showsTrophy ? snapshot.expeditionTrophy : nil
        if recentExpeditionTrophy != expeditionTrophy { recentExpeditionTrophy = expeditionTrophy }
        let edition = showsEdition ? queuedEditionNotice?.event : nil
        if recentEdition != edition { recentEdition = edition }
    }

    private func recordUnlocks(_ robots: [RobotID]) {
        let achieved = robots.filter { !unlockedRobots.contains($0) }
        if !achieved.isEmpty { unlockedRobots.append(contentsOf: achieved) }
    }
}

private extension ChassisAssembly {
    var showsRunNotice: Bool { !compact || montageCount > 1 }
}

private extension BattleHUD {
    var prioritizesBossHUD: Bool { boss != nil && (bossTransition != nil || bossCue != nil) }
}

private struct CombatControlInsetsKey: PreferenceKey {
    struct Insets: Equatable {
        var top: CGFloat = 0
        var bottom: CGFloat = 0
    }

    static let defaultValue = Insets()

    static func reduce(value: inout Insets, nextValue: () -> Insets) {
        let next = nextValue()
        value.top = max(value.top, next.top)
        value.bottom = max(value.bottom, next.bottom)
    }
}

private struct CombatAction: View {
    let name: String
    var compactName: String? = nil
    let isCompact: Bool
    let icon: String
    let color: Color
    let state: State
    var dashStock: DashStock? = nil
    var promotesActivityGlyph = false
    let accessibilityID: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    struct DashStock {
        let charges: Int
        let capacity: Int
    }

    private struct DialPress: ButtonStyle {
        let tint: Color
        let diameter: CGFloat
        let ready: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(alignment: .top) {
                    // Draw behind the existing button, not in its layout. The
                    // outer rim fits within 59 pt and clears the caption below.
                    if ready && configuration.isPressed {
                        Circle().strokeBorder(tint, lineWidth: 1.25)
                            .frame(width: diameter + 5, height: diameter + 5)
                            .offset(y: -2.5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    private var reserve: DashStock? {
        guard let dashStock, dashStock.capacity > 1 else { return nil }
        return dashStock
    }

    private var activityGlyph: String? {
        guard promotesActivityGlyph else { return nil }
        switch state {
        case .transforming, .active: return state.badge
        default: return nil
        }
    }

    private var activityIsTransforming: Bool {
        guard promotesActivityGlyph, case .transforming = state else { return false }
        return true
    }

    private var activityIsActive: Bool {
        guard promotesActivityGlyph, case .active = state else { return false }
        return true
    }

    private var controlCaption: String {
        (isCompact ? compactName ?? name : name).gameLocalized
    }

    private var controlInputLabels: [Text] {
        let fullName = name.gameLocalized
        let caption = controlCaption
        if caption == fullName { return [Text(verbatim: fullName)] }
        return [Text(verbatim: caption), Text(verbatim: fullName)]
    }

    private var accessibilityStatus: String {
        let status = state.status.gameLocalized
        guard let reserve else { return status }
        return String(localized: "\(reserve.charges) из \(reserve.capacity) зарядов. \(status)")
    }

    enum State: Equatable {
        case ready, locked, charging(Double), transforming(Double), active(Double)

        var progress: Double {
            switch self {
            case .ready: 1
            case .locked: 0
            case let .charging(value), let .transforming(value), let .active(value): min(1, max(0, value))
            }
        }

        var emphasized: Bool {
            switch self {
            case .ready, .active, .transforming: true
            case .locked, .charging: false
            }
        }

        var badge: String? {
            switch self {
            case .locked: "lock.fill"
            case .ready: "checkmark"
            case .transforming: "sparkles"
            case .active: "flame.fill"
            case .charging: nil
            }
        }

        var status: String {
            switch self {
            case .ready: "Готов"
            case .locked: "Временно недоступен"
            case .charging: String(localized: "Заряд \(Int(progress * 100)) процентов")
            case .transforming: "Активация"
            case .active: String(localized: "Активен, осталось \(Int((progress * 100).rounded(.up))) процентов")
            }
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(IskraStyle.background.opacity(0.94))
                    Circle().fill(color.opacity(state.emphasized ? 0.115 : 0.025)).padding(4)
                    Circle().strokeBorder(IskraStyle.line, lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: CGFloat(state.progress))
                        .stroke(color, style: StrokeStyle(lineWidth: activityIsTransforming ? 3 : (state.emphasized ? 4 : 3),
                                                         lineCap: activityIsTransforming ? .butt : .round,
                                                         dash: activityIsTransforming ? [4, 4] : []))
                        .rotationEffect(.degrees(-90))
                        .padding(activityIsActive ? 6 : 2)
                    Image(systemName: activityGlyph ?? icon)
                        .font(.system(size: reserve == nil ? 21 : 18, weight: .semibold))
                        .foregroundStyle(state.emphasized ? color : IskraStyle.secondary)
                        .offset(y: reserve == nil ? 0 : -5)
                    if let reserve {
                        dashCells(reserve)
                            .offset(y: 10.5)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: isCompact ? 50 : 53, height: isCompact ? 50 : 53)
                .overlay(alignment: .topTrailing) {
                    if let badge = state.badge, reserve == nil || state != .ready, activityGlyph == nil {
                        Image(systemName: badge)
                            .font(.system(size: state == .ready ? 9 : 8, weight: .bold))
                            .foregroundStyle(state == .ready ? IskraStyle.buttonText
                                : (state.emphasized ? color : IskraStyle.secondary))
                            .frame(width: 16, height: 16)
                            .background(state == .ready ? color : IskraStyle.background, in: Circle())
                            .overlay {
                                Circle().strokeBorder(state == .ready ? IskraStyle.background : IskraStyle.line,
                                                      lineWidth: state == .ready ? 1.5 : 1)
                            }
                            .accessibilityHidden(true)
                    }
                }
                Text(controlCaption)
                    .font((dynamicTypeSize.isAccessibilitySize ? Font.caption : .caption2).weight(.semibold))
                    .foregroundStyle(IskraStyle.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(isCompact ? 0.87 : 1)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, isCompact ? 3 : 5)
                    .padding(.vertical, 2)
                    .background(IskraStyle.background.opacity(0.90), in: Capsule())
                    .overlay {
                        // A nearly closed recharge arc is not a ready action.
                        // This remains visible when reserve cells replace the tick.
                        if state == .ready {
                            Capsule().strokeBorder(color.opacity(0.80), lineWidth: 1)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .frame(minWidth: 59, minHeight: 65)
            .frame(width: isCompact ? 59 : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(DialPress(tint: color, diameter: isCompact ? 50 : 53, ready: state == .ready))
        .disabled(state != .ready)
        .accessibilityLabel(name.gameLocalized)
        .accessibilityValue(accessibilityStatus)
        .accessibilityInputLabels(controlInputLabels)
        .accessibilityIdentifier(accessibilityID)
    }

    @ViewBuilder
    private func dashCells(_ stock: DashStock) -> some View {
        // The arc reports action readiness, not time until a reserve is filled.
        // Never derive individual recharge from the arc when a dash is ready.
        if stock.capacity <= 4 {
            HStack(spacing: 2) {
                ForEach(0..<stock.capacity, id: \.self) { index in
                    let cell = RoundedRectangle(cornerRadius: 1.5)
                    let filled = index < stock.charges
                    cell
                        .fill(filled ? (state == .ready ? color : IskraStyle.secondary) : Color.clear)
                        .overlay { cell.strokeBorder(IskraStyle.secondary, lineWidth: filled ? 0 : 1.25) }
                        .frame(width: 6, height: 4.5)
                }
            }
        } else {
            // Future capacity must not let more cells overflow the dial.
            Text("\(stock.charges)/\(stock.capacity)")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(IskraStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 30)
        }
    }
}

private extension Upgrade {
    var iconName: String {
        switch self {
        case .arsenal: "scope"
        case .capacitor: "bolt.badge.clock"
        case .armor: "shield.lefthalf.filled"
        case .servos: "gearshape"
        case .magnet: "dot.radiowaves.left.and.right"
        case .repair: "cross.case"
        }
    }
}
