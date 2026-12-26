import Combine
import GameController
import IskraCore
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
    let replacesWorkshopDraft: Bool
    let onEditTrial: () -> Void
    let onNextMap: (MapID) -> Void
    let onRetry: (BuildGoal?) -> Void
    let onReturn: () -> Void

    @StateObject private var presentation: RunPresentation
    @State private var confirmWithdrawal = false
    @State private var isChoosingBanish = false
    private enum MountSelection {
        case add
        case rank(ArmoryChoice)
    }

    @State private var mountSelection: MountSelection?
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
        onEvolutionDiscovery: @escaping (Set<EvolutionEntry>) -> Void = { _ in },
        onHammerDriveDiscovery: @escaping () -> Void = {},
        onSnakeDriveDiscovery: @escaping () -> Void = {},
        onSpiderDriveDiscovery: @escaping () -> Void = {},
        onPrototypeMilestones: @escaping (Set<PrototypeMilestone>) -> [RobotID] = { _ in [] },
        onEncounterDiscoveries: @escaping (EncounterObservation) -> Void = { _ in },
        onBuildGoalChange: @escaping (BuildGoal?) -> Void,
        onSaveWorkshopRunBuild: @escaping (WorkshopBlueprint) -> Bool,
        onStartFriendBenchmark: @escaping (WorkshopBlueprint) -> Void = { _ in },
        onPracticeBuild: @escaping (LastCombatBuild) -> Void,
        replacesWorkshopDraft: Bool,
        onEditTrial: @escaping () -> Void,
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
        self.replacesWorkshopDraft = replacesWorkshopDraft
        self.onEditTrial = onEditTrial
        self.onNextMap = onNextMap
        self.onRetry = onRetry
        self.onReturn = onReturn
        _presentation = StateObject(wrappedValue: RunPresentation(request: request, restoredRun: restoredRun,
                                                                   checkpointsEnabled: checkpointsEnabled,
                                                                   saveCheckpoint: saveCheckpoint, saveOutcome: onResult,
                                                                   saveDiscoveries: onEditionDiscoveries,
                                                                   knownAssemblies: request.invitation == nil
                                                                    ? pilotProgress?.discoveredChassisAssemblies ?? [] : [],
                                                                   saveAssemblies: onAssemblyDiscoveries,
                                                                   collection: pilotProgress?.evolutionCollection ?? [],
                                                                   saveEvolutions: onEvolutionDiscovery,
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
            MetalBattleView(scene: presentation.scene)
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
                                 reactorBonusEnabled: request.configuration.evolutionRules == true,
                                 selectGoal: { refreshBlueprint(after: setDevelopmentGoal($0)) },
                                 selectPlan: { refreshBlueprint(after: presentation.setEvolutionPlan($0, at: $1)) },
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
        .onChange(of: presentation.armoryChoices) { _, _ in
            isChoosingBanish = false
            mountSelection = nil
        }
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
                                selectEvolution: request.isCampaign ? { presentation.setEvolutionPlan($0) } : nil)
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
        .sheet(item: $buildToShare) { share in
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

    private var combatFocus: CombatReadout.Focus {
        CombatReadout.focus(assembling: presentation.chassisAssembly != nil,
                            fitting: presentation.fittingMount != nil, boss: presentation.hud.boss)
    }

    private var battleControls: some View {
        GeometryReader { viewport in
            // Transparent space must still send drags to the game view.
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .overlay(alignment: .top) {
                    battleHUD.padding(.horizontal, 12).padding(.top, 4)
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
                        if combatFocus == .installation {
                            Color.clear.frame(height: 1).allowsHitTesting(false)
                        } else {
                            equipmentDock
                            Spacer(minLength: 0)
                            combatActions(compact: viewport.size.width < 375).layoutPriority(1)
                        }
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
                    BlueprintMark().frame(width: 16, height: 16)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Text("Робот").font(.caption.weight(.bold))
                    }
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(IskraStyle.cyan)
                .padding(.horizontal, 9)
                .frame(minWidth: 44, minHeight: 34)
                .blueprintPanel(radius: 9)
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

    private static let integrityTint = Color(hex: "#73E4B3")

    private func combatMeters(_ hud: BattleHUD) -> some View {
        let integrity = hud.health / max(1, hud.maxHealth)
        let critical = integrity <= 0.25
        let meters = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return meters {
            VStack(alignment: .leading, spacing: 4) {
                Label("\(Int(hud.health.rounded(.up))) / \(Int(hud.maxHealth))",
                      systemImage: critical ? "exclamationmark.shield.fill" : "shield.fill")
                    .foregroundStyle(critical ? IskraStyle.danger : IskraStyle.ink)
                InterfaceMeter(progress: integrity, color: critical ? IskraStyle.danger : Self.integrityTint, thickness: 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Прочность")
            .accessibilityValue("\(Int(hud.health.rounded(.up))) из \(Int(hud.maxHealth))")
            VStack(alignment: .leading, spacing: 4) {
                Label { Text("Уровень \(hud.level)") } icon: { FieldLootIcon(.experience) }
                InterfaceMeter(progress: hud.experienceProgress, color: IskraStyle.cyan, thickness: 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Уровень \(hud.level)")
            .accessibilityValue("\(Int(hud.experienceProgress * 100)) процентов опыта")
        }
        .font(.caption2.monospacedDigit().weight(.semibold))
        .foregroundStyle(IskraStyle.secondary)
    }

    // Keep timed effects with player vitals so boss cues never displace them.
    @ViewBuilder
    private func combatEffects(_ hud: BattleHUD) -> some View {
        if hud.playerChilled {
            Label("Ход замедлен", systemImage: "snowflake")
                .foregroundStyle(IskraStyle.cyan)
                .accessibilityIdentifier("playerChilled")
        }
        if hud.fieldFreezeRemaining > 0 {
            Label("Стоп-кадр · \(Int(hud.fieldFreezeRemaining.rounded(.up))) с", systemImage: "pause.circle")
                .foregroundStyle(IskraStyle.cyan)
        }
        if presentation.relaySurgeSeconds > 0 {
            Label("Урон +25% · \(presentation.relaySurgeSeconds) с", systemImage: "bolt.fill")
                .foregroundStyle(IskraStyle.gold)
        }
    }

    private var battleHUD: some View {
        let hud = presentation.hud
        let expedition = presentation.scene.currentSnapshot.supplementalExpedition
        return VStack(spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                if let mount = presentation.fittingMount {
                    fittingNotice(mount)
                } else if let assembly = presentation.chassisAssembly {
                    assemblyNotice(assembly)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        runCounters(hud)
                        combatMeters(hud)
                        if hud.playerChilled || hud.fieldFreezeRemaining > 0 || presentation.relaySurgeSeconds > 0 {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) { combatEffects(hud) }.fixedSize()
                                VStack(alignment: .leading, spacing: 3) { combatEffects(hud) }
                            }
                            .font(.caption2.monospacedDigit().weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .blueprintPanel(tint: hud.health <= hud.maxHealth * 0.25 ? IskraStyle.danger : IskraStyle.cyan)
                    .allowsHitTesting(false)
                }

                Button { presentation.pause() } label: {
                    Image(systemName: "pause.fill")
                }
                .buttonStyle(IconAction())
                .accessibilityLabel("Пауза")
                .accessibilityIdentifier("pauseRun")
                .accessibilityFocused($focus, equals: .pauseButton)
            }

            if let trial = request.evolutionTrial, presentation.result == nil,
               presentation.trialActivatedAt.map({ hud.elapsed - $0 < 2.2 }) ?? true {
                let completed = presentation.trialActivatedAt != nil
                Label((completed ? "Приём выполнен" : trial.drill).gameLocalized,
                      systemImage: completed ? "checkmark.circle.fill" : "scope")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(completed ? IskraStyle.cyan : IskraStyle.ink)
                    .padding(9).blueprintPanel()
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("evolutionTrialPrompt")
            } else if let intro = presentation.bossArrival {
                BossArrivalCard(intro: intro, health: hud.bossHealth, reduceMotion: presentation.scene.prefersReducedMotion)
            } else if combatFocus == .boss, let boss = hud.boss {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text((expedition?.activeBoss?.name ?? request.map.bossDefinition(boss).name).gameLocalized)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if hud.bossVulnerable {
                            Text("Уязвим").font(.caption.weight(.bold)).foregroundStyle(IskraStyle.gold)
                                .lineLimit(1)
                        } else if hud.bossPhase > 1 {
                            Text((hud.bossPhase == 2 ? "Фаза II" : "Фаза III").gameLocalized)
                                .font(.caption.weight(.semibold)).foregroundStyle(IskraStyle.gold)
                                .lineLimit(1)
                        }
                    }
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
                .blueprintPanel(tint: hud.bossVulnerable ? IskraStyle.gold : IskraStyle.danger)
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(Int(hud.bossHealth * 100)) процентов прочности")
                .accessibilityIdentifier("battleBossStatus")
                .allowsHitTesting(false)
            }

            if combatFocus == .field, let mount = presentation.recentHammerDrive {
                DriveBadge(title: "Привод Молота · \(mount.title.gameLocalized)", unit: mount == .arms ? .hammerArms : .hammerLegs,
                           robot: request.robot, chassis: presentation.chassis, gear: presentation.loadout)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(IskraStyle.background.opacity(0.94), in: Capsule())
                    .accessibilityIdentifier("hammerDriveInstalled")
                    .allowsHitTesting(false)
            }

            if combatFocus == .field {
                if let trophy = presentation.recentExpeditionTrophy {
                    fieldTrophyNotice(trophy, title: "Золотой трофей", accessibilityID: "supplementalExpeditionTrophyNotice")
                } else if let trophy = presentation.recentOperationTrophy {
                    fieldTrophyNotice(trophy, title: "Трофей элиты", accessibilityID: "operationTrophyNotice")
                } else if let edition = presentation.recentEdition {
                    editionNotice(edition)
                } else if presentation.showsPatrolBonus {
                    Label("Патруль разбит · Орудие +2".gameLocalized, systemImage: "chevron.up.2")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(IskraStyle.background.opacity(0.94), in: Capsule())
                        .accessibilityIdentifier("patrolBonusNotice")
                        .allowsHitTesting(false)
                } else if presentation.recentHammerDrive == nil, let pulse = presentation.recentStatusReaction {
                    Label {
                        Text(pulse.reaction.displayName.gameLocalized)
                    } icon: {
                        ModelLibrary.shared.ability(id: "reaction/" + pulse.reaction.rawValue)
                            .frame(width: 25, height: 25).accessibilityHidden(true)
                    }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: pulse.reaction.colorHex))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(IskraStyle.background.opacity(0.94), in: Capsule())
                        .allowsHitTesting(false)
                } else if presentation.recentHammerDrive == nil, let pulse = presentation.recentWeaponLink {
                    let name = pulse.link?.displayName ?? pulse.technique?.displayName ?? ""
                    let tint = pulse.link?.colorHex ?? pulse.technique?.colorHex
                    let entryID = pulse.link.map { "link/" + $0.rawValue }
                        ?? pulse.technique.map { "technique/" + $0.rawValue }
                    Label {
                        Text(name.gameLocalized)
                    } icon: {
                        if let entryID {
                            ModelLibrary.shared.ability(id: entryID)
                                .frame(width: 25, height: 25).accessibilityHidden(true)
                        }
                    }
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
                } else if presentation.recentHammerDrive == nil && presentation.recentEdition == nil
                            && !presentation.showsPatrolBonus && presentation.recentWeaponLink == nil && presentation.recentStatusReaction == nil
                            && (presentation.beaconIsNewlyLinked || !presentation.campaignRouteObjectives.isEmpty) {
                    campaignRouteHUD
                }
            }
        }
    }

    private func fittingNotice(_ mount: EquippedWeapon) -> some View {
        let before = presentation.scene.fittingBeforeMount
        let count = presentation.scene.currentSnapshot.loadout?.weapons.filter { $0.weapon == mount.weapon }.count ?? 1
        let isEvolution = mount.evolution != nil && mount.evolution != before?.evolution
        let accent = isEvolution ? IskraStyle.gold : IskraStyle.cyan
        return HStack(spacing: 10) {
            gunIcon(mount, size: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(mount.displayName.gameLocalized)
                        .font(.subheadline.weight(.bold))
                    if before == nil && count > 1 {
                        Text(verbatim: "×\(count)")
                            .font(.subheadline.monospacedDigit().weight(.heavy))
                            .foregroundStyle(IskraStyle.cyan)
                            .fixedSize()
                    }
                }
                HStack(spacing: 5) {
                    if isEvolution {
                        Label("Эволюция", systemImage: "sparkles")
                    } else if let before {
                        Text("Уровень \(before.level)")
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                        Text(mount.level.formatted())
                    } else {
                        Text("Установка")
                        Text("·")
                        Text(slotLabel(mount.slot).gameLocalized)
                    }
                }
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(accent)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .blueprintPanel(tint: accent)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weaponFittingNotice")
        .allowsHitTesting(false)
    }

    private func assemblyNotice(_ assembly: ChassisAssembly) -> some View {
        let isDiscovery = !assembly.compact && (request.earnsProgress || request.startingSupplementalExpedition != nil)
        let accent = assembly.kind == .form ? IskraStyle.gold : IskraStyle.cyan
        return HStack(spacing: 10) {
            Group {
                if case .module(let part) = assembly.kind,
                   let icon = ChassisArt.partModel(robot: request.robot, module: assembly.after[part]) {
                    icon
                } else {
                    BlueprintMark()
                }
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    switch assembly.kind {
                    case .module(let part):
                        let module = assembly.after[part]
                        Text((module.rankDefinition?.name ?? part.displayName).gameLocalized)
                    case .form:
                        Text((assembly.revealName ?? assembly.afterForm.displayName).gameLocalized)
                    }
                    Spacer(minLength: 0)
                    if assembly.montageCount > 1 {
                        Text("\(assembly.montageIndex)/\(assembly.montageCount)")
                            .monospacedDigit()
                            .accessibilityLabel("Этап \(assembly.montageIndex) из \(assembly.montageCount)")
                    }
                }
                .font(.subheadline.weight(.bold))
                HStack(spacing: 5) {
                    if let move = assembly.after.evolutionMove,
                       (assembly.kind == .form || move == .serpent && assembly.before.evolutionMove != move),
                       request.configuration.evolutionRules == true {
                        Text(move.instruction.gameLocalized)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if assembly.isFreeReward && !assembly.hasCommitted {
                        Label("Деталь босса", systemImage: "gearshape.2")
                    } else if assembly.kind == .module(.core) && request.configuration.evolutionRules == true {
                        let reactor = assembly.after.reactor
                        Label(reactor.code + " · " + reactor.chargeLabel, systemImage: "bolt.circle")
                    } else if assembly.hasCommitted && isDiscovery {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                        Text((assembly.kind == .form ? "Новая форма" : "Модуль открыт").gameLocalized)
                    } else if case .module(let part) = assembly.kind {
                        Text(part.displayName.gameLocalized)
                        let old = assembly.before[part].rank
                        if old > 0 {
                            Text("МК-\(stageLabel(old))")
                            Image(systemName: "arrow.right").accessibilityHidden(true)
                        }
                        Text("МК-\(stageLabel(assembly.after[part].rank))")
                    } else {
                        Text("Форма \(assembly.afterForm.code)")
                    }
                }
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(accent)
                InterfaceMeter(progress: assembly.elapsed / assembly.duration, color: accent, thickness: 3)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .blueprintPanel(tint: accent)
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

    private func runCounters(_ hud: BattleHUD) -> some View {
        let display = CombatReadout(elapsed: hud.elapsed, quickSortie: request.isQuickSortie,
                                     operationRemaining: presentation.operation?.remaining,
                                     practiceDuration: request.startingPracticeScenario?.duration,
                                     scheduledBosses: request.startingSupplementalExpedition?.definition.bossSchedule.count
                                        ?? request.map.data.bosses.count)
        let time = IskraStyle.elapsed(display.seconds)
        let bossCount = display.bossCount
        let counterLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return counterLayout {
            if display.clock == .evacuation {
                Label(time, systemImage: "timer")
                    .font(.title3.monospacedDigit().weight(.bold))
                    .foregroundStyle(display.seconds <= 60 ? IskraStyle.gold : IskraStyle.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .accessibilityLabel("До эвакуации \(time)")
                    .accessibilityIdentifier("quickSortieTimer")
            } else {
                Text(time)
                    .font(.title3.monospacedDigit().weight(.bold))
                    .foregroundStyle(IskraStyle.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .accessibilityLabel((display.clock == .elapsed ? "Время" : "Осталось времени").gameLocalized)
                    .accessibilityValue(time)
            }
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
            } else if let trial = request.evolutionTrial {
                Label(trial.title.gameLocalized, systemImage: "scope")
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityIdentifier("activeEvolutionTrial")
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
                if let invite = request.invitation {
                    Label(hud.kills.formatted(), systemImage: invite.day == nil ? "flag.checkered" : "calendar")
                        .foregroundStyle(IskraStyle.cyan)
                        .accessibilityLabel("Побеждено")
                } else {
                    Label { Text(hud.scrap.formatted()) } icon: { FieldLootIcon(.scrap) }
                        .foregroundStyle(IskraStyle.gold)
                        .accessibilityLabel("Лом")
                        .accessibilityValue(hud.scrap.formatted())
                }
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
        .blueprintPanel(radius: 10)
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
            Label {
                Text("\(title.gameLocalized) · +\(receipt.reward.scrap) лома")
            } icon: { FieldLootIcon(.trophy, side: 17) }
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
        let shortLabels = compact || dynamicTypeSize >= .xxLarge
        return HStack(alignment: .top, spacing: dynamicTypeSize.isAccessibilitySize ? 8 : 13) {
            CombatAction(
                name: presentation.dashCapacity > 1 ? String(localized: "Рывок \(presentation.dashCharges)/\(presentation.dashCapacity)") : "Рывок",
                isCompact: shortLabels,
                icon: "chevron.forward.2", color: IskraStyle.cyan,
                state: presentation.dashState, accessibilityID: "dashRun",
                action: presentation.requestDash
            )
            CombatAction(
                name: request.robot.data.overdriveName, compactName: "Овердрайв", isCompact: shortLabels,
                icon: "bolt.fill", color: IskraStyle.gold,
                state: presentation.overdriveState, accessibilityID: "overdriveRun",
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

    private func salvageModel(_ drive: LiveMixedHeroFit.Retrofit) -> some View {
        let side: CGFloat = dynamicTypeSize.isAccessibilitySize ? 48 : 68
        return ModelLibrary.shared.drive(drive, robot: request.robot, chassis: presentation.chassis,
                                         gear: presentation.loadout)
            .unveiling(!presentation.scene.prefersReducedMotion)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    private var hammerDrivePanel: some View {
        modalPanel {
            Label {
                Text("Привод Молота")
            } icon: {
                ModelLibrary.shared.boss(.hammer, sector: request.map.rawValue)
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
            }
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
                        salvageModel(mount == .arms ? .hammerArms : .hammerLegs)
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
            Label {
                Text("Хвост Змея")
            } icon: {
                ModelLibrary.shared.boss(.serpent, sector: request.map.rawValue)
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
            }
                .font(.title2.weight(.heavy))
                .foregroundStyle(IskraStyle.snakeDrive)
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
                        salvageModel(mount == .legs ? .snakeLegs : .snakeBack)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mount.title.gameLocalized).font(.headline)
                            Text(mount.detail.gameLocalized)
                                .font(.footnote)
                                .foregroundStyle(IskraStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(IskraStyle.snakeDrive)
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
            Label {
                Text("Паучий привод")
            } icon: {
                ModelLibrary.shared.boss(.arachna, sector: request.map.rawValue)
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
            }
                .font(.title2.weight(.heavy))
                .foregroundStyle(IskraStyle.spiderDrive)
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
                        salvageModel(mount == .legs ? .spiderLegs : .spiderBack)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mount.title.gameLocalized).font(.headline)
                            Text(mount.detail.gameLocalized)
                                .font(.footnote)
                                .foregroundStyle(IskraStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(IskraStyle.spiderDrive)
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
            Text((supplementalLocationName ?? (bossDuel ?? request.soloFieldDrill)?.displayName ?? (request.isPractice ? "Полигон" : request.map.data.name)).gameLocalized)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
        } actions: {
            resumeButton
        } details: {
            if let scenario = bossDuel ?? request.soloFieldDrill {
                Text(scenario.summary.gameLocalized)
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
            ChassisModuleReadout(robot: request.robot, chassis: presentation.chassis)
            if request.friendAttempt == nil, let mount = presentation.chassis?.hammerDrive, !presentation.bossSalvagePending {
                let other: BossSalvageMount = mount == .arms ? .legs : .arms
                VStack(alignment: .leading, spacing: 6) {
                    DriveBadge(title: "Привод Молота · \(mount.title.gameLocalized)", unit: mount == .arms ? .hammerArms : .hammerLegs,
                               robot: request.robot, chassis: presentation.chassis, gear: presentation.loadout)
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
                    DriveBadge(title: "Хвост Змея · \(mount.title.gameLocalized)", unit: mount == .back ? .snakeBack : .snakeLegs,
                               robot: request.robot, chassis: presentation.chassis, gear: presentation.loadout)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IskraStyle.snakeDrive)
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
                    DriveBadge(title: "Паучий привод · \(mount.title.gameLocalized)", unit: mount == .back ? .spiderBack : .spiderLegs,
                               robot: request.robot, chassis: presentation.chassis, gear: presentation.loadout)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IskraStyle.spiderDrive)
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
            if let invite = request.invitation {
                Label((invite.day == nil ? "Общая вылазка" : "Вылазка дня").gameLocalized, systemImage: "flag.checkered")
                Text("Результат не влияет на кампанию и запас лома.")
                    .font(.footnote).foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("independentSortieInfo")
            }
            if request.configuration.evolutionRules == true, let shell = presentation.chassis, let kit = presentation.loadout {
                let equipped = EvolutionEntry.discoveries(chassis: shell, loadout: kit)
                ForEach(EvolutionEntry.allCases.filter { equipped.contains($0) }) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Label(entry.title.gameLocalized, systemImage: entry.secret ? "sparkles" : "move.3d")
                            .font(.subheadline.weight(.bold)).foregroundStyle(IskraStyle.cyan)
                        Text(entry.instruction.gameLocalized).font(.footnote).foregroundStyle(IskraStyle.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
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
            if request.friendAttempt == nil, let chassis = presentation.chassis, chassis.form.rawValue >= ChassisForm.assault.rawValue {
                battleFormPicker(chassis)
            }
            if request.friendAttempt == nil, presentation.scene.chassisWeaponMovesRemaining > 0, let loadout = presentation.loadout {
                let movable = loadout.weapons.filter { !loadout.compatibleMoves(from: $0.slot).isEmpty }
                if !movable.isEmpty {
                    Menu("Переставить орудие") {
                        ForEach(movable) { weapon in
                            Menu(weapon.displayName.gameLocalized + " · " + slotLabel(weapon.slot).gameLocalized) {
                                ForEach(loadout.compatibleMoves(from: weapon.slot), id: \.self) { slot in
                                    Button(slotLabel(slot).gameLocalized) { presentation.repositionChassisWeapon(from: weapon.slot, to: slot) }
                                }
                            }
                        }
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("repositionChassisWeapon")
                }
            }
            if request.readyBuild != nil || request.evolutionTrial != nil {
                Button("Итоги испытания", action: presentation.withdraw)
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("readyBuildPracticeResults")
                if request.evolutionTrial != nil {
                    Button("К коллекции", action: onReturn)
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("returnToCollection")
                } else {
                    Button("К сборкам", action: onReturn)
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("returnReadyBuilds")
                }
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
            (ChassisArt.partModel(robot: request.robot, module: module, heading: module.part == .back ? 3 : 7)
             ?? ModelPreview.mark("module-icon-\(module.part.rawValue)"))
                .frame(width: 36, height: 36)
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
              let share = RunBuildShare(build: capture, result: result, history: history,
                                        invitation: request.shareStart) else {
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
        if !families.isEmpty || appearance.family != nil && chassis.form.rawValue >= ChassisForm.colossus.rawValue {
            Menu {
                ForEach(families) { family in
                    Button {
                        presentation.scene.selectChassisFamily(family)
                    } label: {
                        if appearance.family == family { Label(family.displayName.gameLocalized, systemImage: "checkmark") }
                        else { Text(family.displayName.gameLocalized) }
                    }
                }
                if let family = appearance.family, chassis.form.rawValue >= ChassisForm.colossus.rawValue {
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
                HStack {
                    Image(systemName: "square.stack.3d.up")
                    Text((appearance.family?.displayName ?? "Форма шасси").gameLocalized)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("selectChassisForm")
            .accessibilityLabel("Форма шасси")
            .accessibilityValue((appearance.family?.displayName ?? "Базовая").gameLocalized)
        }
    }

    @ViewBuilder
    private var upgradePanel: some View {
        let copies = presentation.scene.additionalMountChoices
        switch mountSelection {
        case .add where !copies.isEmpty:
            copyWeaponPanel(copies)
        case .rank(let choice) where presentation.armoryChoices.contains(choice):
            rankMountPanel(presentation.scene.rankOptions(for: choice))
        default:
            standardUpgradePanel(copies)
        }
    }

    private func rankMountPanel(_ choices: [ArmoryChoice]) -> some View {
        let offers = choices.map {
            ArmoryChoicePreview(choice: $0, loadout: presentation.loadout, chassis: presentation.chassis)
        }
        return VStack(alignment: .leading, spacing: 10) {
            Button { mountSelection = nil } label: {
                Label("К улучшениям", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("cancelMountRank")
            Text("Что улучшить?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(offers, id: \.choice.id) { offer in
                Button {
                    mountSelection = nil
                    presentation.choose(offer.choice)
                } label: {
                    armoryChoiceCard(offer, tint: IskraStyle.cyan)
                }
                .buttonStyle(PanelAction())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("rank-\(offer.choice.id)")
            }
            upgradeDetails(offers)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .blueprintPanel(radius: 16)
        .accessibilityAction(.escape) { mountSelection = nil }
    }

    private func copyWeaponPanel(_ choices: [ArmoryChoice]) -> some View {
        let families = WeaponID.allCases.filter { id in choices.contains { $0.weapon == id } }
        return VStack(alignment: .leading, spacing: 12) {
            Button { mountSelection = nil } label: {
                Label("К улучшениям", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("cancelWeaponCopy")
            Text("Ещё одно орудие").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("Вместо улучшения поставьте такое же орудие 1-го уровня. Каждое развивается отдельно.")
                .font(.subheadline).foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(families) { family in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        WeaponThumbnail(name: family.iconName(stage: 1), size: 46).accessibilityHidden(true)
                        Text(family.displayName.gameLocalized)
                            .font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                    let sockets = choices.filter { $0.weapon == family }
                    let count = sockets.count > 1 && dynamicTypeSize < .xxLarge ? 2 : 1
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: count), spacing: 7) {
                        ForEach(sockets) { choice in
                            if let slot = choice.slot {
                                Button {
                                    mountSelection = nil
                                    presentation.choose(choice)
                                } label: {
                                    Label(slotLabel(slot).gameLocalized, systemImage: "plus")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(IskraStyle.cyan)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(IskraStyle.cyan.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(family.displayName.gameLocalized + " · " + slotLabel(slot).gameLocalized)
                                .accessibilityIdentifier("copy-\(family.rawValue)-\(slot.rawValue)")
                            }
                        }
                    }
                }
                .padding(10)
                .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(14)
        .blueprintPanel(radius: 16)
        .accessibilityAction(.escape) { mountSelection = nil }
    }

    // The preview has no direct purchase action. Entering the existing
    // socket picker leaves the offered cards, seed and battle clock intact.
    private func openingPairCard(_ preview: ArmoryChoicePreview.Pair, chassis: ChassisBuild,
                                 loadout: RobotLoadout) -> some View {
        let wide = dynamicTypeSize < .xxLarge
        let layout = wide ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        let weapon = preview.second.displayName.gameLocalized
        let slot = slotLabel(preview.second.slot).gameLocalized
        return Button { mountSelection = .add } label: {
            layout {
                ArmoryRigModel(robot: request.robot, chassis: chassis, loadout: preview.loadout,
                               selected: preview.second.slot, showsMounts: false, fixedHeading: preview.heading,
                               motion: settings.motion, previewBase: loadout) { _ in }
                    .frame(width: wide ? 132 : 174, height: wide ? 114 : 142)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Примерка").font(.caption.weight(.bold)).foregroundStyle(IskraStyle.cyan)
                    Text(verbatim: weapon + " ×2").font(.headline.weight(.bold))
                    Text(slot).font(.subheadline).foregroundStyle(IskraStyle.secondary)
                    HStack(spacing: 4) {
                        Text("Выбрать крепление")
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(IskraStyle.cyan)
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 4)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .blueprintPanel(radius: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ещё одно орудие")
        .accessibilityValue(weapon + " ×2 · " + slot)
        .accessibilityHint("Выбрать орудие для свободного крепления")
        .accessibilityIdentifier("openWeaponCopy")
    }

    private func standardUpgradePanel(_ copies: [ArmoryChoice]) -> some View {
        let offers = presentation.armoryChoices.map {
            ArmoryChoicePreview(choice: $0, loadout: presentation.loadout, chassis: presentation.chassis)
        }
        let evolution = offers.contains { $0.choice.isEvolution }
        let part = presentation.choosingChassisPart
        let opening = !isChoosingBanish && part == nil && !evolution && !offers.isEmpty
            && presentation.hud.level <= 2 && presentation.buildGoal == nil
        let pair = opening ? presentation.loadout.flatMap { ArmoryChoicePreview.openingPair(in: $0, offers: copies) } : nil
        let accent = isChoosingBanish ? IskraStyle.danger : evolution ? IskraStyle.gold : IskraStyle.cyan
        return VStack(alignment: .leading, spacing: 10) {
            upgradeHeading(part: part, evolution: evolution, tint: accent)
                .id(part)
            if !isChoosingBanish, part == nil, !evolution, presentation.hud.patrolBonusReady {
                patrolHint(offers)
            }
            if let pair, let chassis = presentation.chassis, let loadout = presentation.loadout {
                openingPairCard(pair, chassis: chassis, loadout: loadout)
            } else if !isChoosingBanish, let guide = presentation.evolutionGuide,
                      let chassis = presentation.chassis, let loadout = presentation.loadout {
                EvolutionFittingView(robot: request.robot, offers: offers, chassis: chassis,
                                     loadout: loadout, guide: guide, motion: settings.motion,
                                     snapshot: presentation.scene.currentSnapshot)
                    .id(offers.map(\.choice.id))
            }
            ForEach(offers, id: \.choice.id) { offer in
                let unavailable = isChoosingBanish && !presentation.banishableArmoryChoices.contains(offer.choice)
                let sockets = presentation.scene.rankOptions(for: offer.choice)
                Button {
                    if isChoosingBanish { presentation.banish(offer.choice) }
                    else if sockets.count > 1 { mountSelection = .rank(offer.choice) }
                    else { presentation.choose(offer.choice) }
                } label: {
                    if sockets.count > 1, let family = offer.choice.weapon {
                        rankGroup(family, options: sockets, tint: accent)
                    } else {
                        armoryChoiceCard(offer, tint: accent)
                    }
                }
                .buttonStyle(PanelAction())
                .disabled(unavailable)
                .opacity(unavailable ? 0.53 : 1)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("armory-\(offer.choice.id)")
            }
            if offers.isEmpty {
                ForEach(presentation.upgrades) { upgrade in
                    Button { presentation.choose(upgrade) } label: {
                        upgradeRow {
                            upgradePortrait(tint: accent) { upgradeIcon(.upgrade(upgrade)) }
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
            } else if presentation.choosingRewardBranch {
                EmptyView()
            } else if part != nil {
                Button("К улучшениям") { presentation.cancelChassisBranch() }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("cancelChassisBranch")
            } else if !evolution {
                if !copies.isEmpty && !isChoosingBanish && (pair == nil || presentation.chassis == nil) {
                    Button { mountSelection = .add } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "plus.square.on.square")
                            Text("Ещё одно орудие")
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.weight(.bold))
                        }
                        .foregroundStyle(IskraStyle.cyan)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Выбрать орудие для свободного крепления")
                    .accessibilityIdentifier("openWeaponCopy")
                }
                upgradeControls
            }
            if !offers.isEmpty && !isChoosingBanish {
                upgradeDetails(offers.filter { presentation.scene.rankOptions(for: $0.choice).count < 2 })
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .blueprintPanel(tint: accent, radius: 16)
    }

    private func hasPatrolBonus(_ options: [ArmoryChoice]) -> Bool {
        options.contains {
            ArmoryChoicePreview(choice: $0, loadout: presentation.loadout, chassis: presentation.chassis).usesPatrolBonus
        }
    }

    private func patrolHint(_ offers: [ArmoryChoicePreview]) -> some View {
        let ready = offers.contains {
            $0.usesPatrolBonus || hasPatrolBonus(presentation.scene.rankOptions(for: $0.choice))
        }
        let title = ready ? "Две ступени за одно улучшение" : "Орудие +2 · Бонус сохранён"
        return Label(title.gameLocalized, systemImage: "chevron.up.2")
            .font(.caption.weight(.semibold))
            .foregroundStyle(IskraStyle.cyan)
            .accessibilityIdentifier("patrolUpgradeHint")
    }

    private func rankGroup(_ family: WeaponID, options: [ArmoryChoice], tint: Color) -> some View {
        let count = options.count
        let bonus = hasPatrolBonus(options)
        return upgradeRow {
            upgradePortrait(tint: tint) {
                WeaponThumbnail(name: family.iconName(stage: 1), size: 66)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(family.displayName.gameLocalized + " ×\(count)").font(.headline.weight(.semibold))
                if isChoosingBanish {
                    Text("Скрыть улучшения всех копий до конца боя").font(.subheadline).foregroundStyle(tint)
                } else {
                    HStack(spacing: 5) {
                        if bonus { Text("Патруль +2".gameLocalized) }
                        Text("Выбрать крепление")
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                    if presentation.buildGoal?.goal == .weapon(family) {
                        Label("Цель", systemImage: "scope").font(.caption.weight(.semibold))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func upgradeHeading(part: ChassisPart?, evolution: Bool, tint: Color) -> some View {
        let context = presentation.choosingRewardBranch ? "Деталь босса".gameLocalized : (part?.displayName.gameLocalized
            ?? (evolution ? "Золотой трофей".gameLocalized : String(localized: "Уровень \(presentation.hud.level)")))
        let prompt = part != nil ? "Выберите ветку МК-III" : evolution ? "Выберите эволюцию"
            : isChoosingBanish ? "Что больше не предлагать?" : "Выберите улучшение"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(context)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
                Text(prompt.gameLocalized)
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($focus, equals: .upgradeTitle)
            .onAppear { focus = .upgradeTitle }
            Spacer(minLength: 0)
            robotCardButton("upgradeRobotCard")
        }
    }

    private var upgradeControls: some View {
        let layout = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if presentation.canRerollArmoryChoices && !isChoosingBanish {
                Button { presentation.reroll() } label: {
                    Label("Сменить ×\(presentation.rerollsRemaining)", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(PanelAction())
                .accessibilityLabel("Другие варианты ×\(presentation.rerollsRemaining)")
                .accessibilityIdentifier("rerollArmory")
            }
            if !presentation.banishableArmoryChoices.isEmpty || isChoosingBanish {
                Button { isChoosingBanish.toggle() } label: {
                    if isChoosingBanish {
                        Label("Отменить", systemImage: "arrow.uturn.backward")
                    } else {
                        Label("Исключить ×\(presentation.banishesRemaining)", systemImage: "minus.circle")
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityLabel(isChoosingBanish ? "Отменить".gameLocalized
                    : String(localized: "Исключить вариант ×\(presentation.banishesRemaining)"))
                .accessibilityIdentifier("banishArmory")
            }
        }
        .font(.footnote.weight(.semibold))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func upgradeDetails(_ offers: [ArmoryChoicePreview]) -> some View {
        let detailed = offers.filter { $0.showsComparison || $0.lead != $0.summary.gameLocalized }
        if !detailed.isEmpty || presentation.buildGoal != nil {
            DisclosureGroup("Подробности улучшений") {
                VStack(alignment: .leading, spacing: 12) {
                    if let goal = presentation.buildGoal { BuildGoalProgressLine(progress: goal) }
                    ForEach(detailed, id: \.choice.id) { offer in
                        VStack(alignment: .leading, spacing: 4) {
                            if let slot = offer.choice.addressedSlot {
                                Text(slotLabel(slot).gameLocalized).font(.caption.bold()).foregroundStyle(IskraStyle.cyan)
                            }
                            Text(offer.title.gameLocalized).font(.subheadline.weight(.semibold))
                            if offer.showsComparison {
                                HStack(spacing: 10) {
                                    upgradeModel(offer, previous: true, size: 60)
                                    Image(systemName: "arrow.right").foregroundStyle(IskraStyle.cyan)
                                    upgradeModel(offer, previous: false, size: 60)
                                }
                                .accessibilityHidden(true)
                            }
                            Text(offer.summary.gameLocalized)
                                .font(.footnote)
                                .foregroundStyle(IskraStyle.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 8)
            }
            .id(offers.map(\.choice.id))
            .font(.subheadline.weight(.semibold))
            .tint(IskraStyle.cyan)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
        }
    }

    private func armoryChoiceCard(_ offer: ArmoryChoicePreview, tint: Color) -> some View {
        let choice = offer.choice
        let accent = isChoosingBanish ? tint : offer.rarity.map { Color(hex: $0.colorHex) } ?? tint
        let route = isChoosingBanish ? nil : offer.evolutionStep(in: presentation.scene.currentSnapshot)
        return upgradeRow {
            upgradePortrait(tint: accent) {
                upgradeModel(offer, previous: offer.opensBranch, size: 72)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let change = upgradeChange(offer) {
                    Text(change)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(accent)
                }
                Text(offer.title.gameLocalized).font(.headline.weight(.semibold))
                Text(offer.lead)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
                if let rarity = offer.rarity, rarity != .standard {
                    upgradeRarity(rarity)
                }
                if let route, route.assembled {
                    Label(route.outcome, systemImage: route.hasTrophy ? "sparkles" : "trophy")
                        .font(.caption.weight(.bold)).foregroundStyle(IskraStyle.gold)
                } else if let guide = presentation.evolutionGuide, let chassis = presentation.chassis, let family = guide.family,
                   choice.chassisPart != nil, guide.recommends(choice, in: chassis), !isChoosingBanish {
                    Label(family.displayName.gameLocalized, systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.caption.weight(.bold)).foregroundStyle(IskraStyle.cyan)
                } else if let route, route.suppliesPart, choice.chassisBranch == nil,
                          presentation.buildGoal?.matches(choice) != true {
                    Label(route.weapon.displayName.gameLocalized, systemImage: "link")
                        .font(.caption.weight(.semibold)).foregroundStyle(IskraStyle.cyan)
                } else if let progress = presentation.buildGoal {
                    if progress.matches(choice) {
                        let label = progress.isGuaranteed && choice.chassisBranch == nil
                            ? "Предложение гарантировано".gameLocalized
                            : String(localized: "Цель · \(progress.goal.name.gameLocalized)")
                        Label(label, systemImage: "scope")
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
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func upgradeChange(_ offer: ArmoryChoicePreview) -> String? {
        if let weapon = offer.weapon {
            let slot = slotLabel(weapon.slot).gameLocalized
            guard let prior = offer.previousWeapon else { return String(localized: "Новое · \(slot)") }
            if offer.choice.isEvolution { return slot + " · " + prior.displayName.gameLocalized }
            if offer.usesPatrolBonus {
                return slot + " · " + "Патруль +2".gameLocalized + " · \(prior.level) → \(weapon.level)"
            }
            let nextMark = String(localized: "МК-\(stageLabel(weapon.stage))")
            let change = prior.stage == weapon.stage
                ? String(localized: "Уровень \(prior.level) → \(weapon.level)")
                : String(localized: "МК-\(stageLabel(prior.stage)) → \(nextMark)")
            return "\(slot) · \(change)"
        }
        if let part = offer.choice.chassisPart, let prior = offer.previousModule {
            let before = prior.rank == 0 ? "База".gameLocalized : String(localized: "МК-\(stageLabel(prior.rank))")
            let change = String(localized: "\(before) → МК-\(stageLabel(offer.choice.level))")
            return offer.opensBranch || offer.choice.chassisBranch != nil ? change : "\(part.displayName.gameLocalized) · \(change)"
        }
        return nil
    }

    @ViewBuilder
    private func upgradeModel(_ offer: ArmoryChoicePreview, previous: Bool, size: CGFloat) -> some View {
        if let weapon = previous ? offer.previousWeapon : offer.weapon {
            gunIcon(weapon, size: size, reveal: !previous)
        } else if let module = previous ? offer.previousModule : offer.module,
                  let art = ChassisArt.partModel(robot: request.robot, module: module) {
            art.unveiling(!previous && !presentation.scene.prefersReducedMotion).frame(width: size, height: size)
        } else {
            upgradeIcon(offer.choice.kind, part: offer.choice.chassisPart)
        }
    }

    private func upgradeRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 11))
        return layout { content() }
            .multilineTextAlignment(.leading)
    }

    private func upgradePortrait<Content: View>(tint: Color, @ViewBuilder content: () -> Content) -> some View {
        content()
            .foregroundStyle(tint)
            .frame(width: 72, height: 72)
            .background {
                RadialGradient(colors: [tint.opacity(0.13), .clear], center: .center, startRadius: 2, endRadius: 36)
            }
            .overlay(alignment: .bottomTrailing) {
                if isChoosingBanish {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(IskraStyle.danger, IskraStyle.background)
                        .font(.headline)
                }
            }
            .accessibilityHidden(true)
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

    @ViewBuilder
    private func upgradeIcon(_ kind: ArmoryChoice.Kind, part: ChassisPart? = nil) -> some View {
        switch kind {
        case .upgrade(.repair), .expeditionFiller(.repair):
            FieldLootIcon(.repair, side: 30)
        case .upgrade(.magnet):
            FieldLootIcon(.attractor, side: 30)
        case .expeditionFiller(.scrap):
            FieldLootIcon(.scrap, side: 30)
        case .upgrade(.arsenal), .expeditionFiller(.damage):
            passive(.arsenal)
        case .upgrade(.capacitor), .expeditionFiller(.recharge):
            passive(.capacitor)
        case .upgrade(.armor), .expeditionFiller(.health):
            passive(.armour)
        case .upgrade(.servos):
            passive(.servos)
        case .expeditionFiller(.area):
            passive(.area)
        default:
            if let part {
                ModelPreview.mark("module-icon-\(part.rawValue)").frame(width: 36, height: 36)
            } else {
                BlueprintMark().frame(width: 36, height: 36)
            }
        }
    }

    private func passive(_ type: SpatialUpgrade) -> some View {
        ModelLibrary.shared.upgrade(type).unveiling(!presentation.scene.prefersReducedMotion)
            .frame(width: 34, height: 34)
    }

    private func gunIcon(_ weapon: EquippedWeapon, size: CGFloat = 36, reveal: Bool = false) -> some View {
        ModelPreview.mark(weapon.workshopModel).unveiling(reveal && !presentation.scene.prefersReducedMotion)
            .frame(width: size, height: size)
    }

    private func stageLabel(_ stage: Int) -> String {
        ["I", "II", "III", "IV", "V"][max(0, min(4, stage - 1))]
    }

    private func slotLabel(_ slot: MountSlot) -> String { slot.title }

    private func resultPanel(_ result: BattleResult) -> some View {
        let nextMap = continuationMap(for: result)
        let resultChassis = selectedResultBuild?.chassis ?? presentation.chassis
        let returnsToEditor = request.startingModulePractice != nil || request.readyBuild != nil || request.evolutionTrial != nil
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
            if bossDuel != nil || request.soloFieldDrill != nil {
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
                    let returnLabel = request.evolutionTrial != nil ? "К коллекции" :
                        (request.startingModulePractice == nil ? "К сборкам" : "К модулю")
                    Button(returnLabel.gameLocalized, action: onReturn)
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
            if bossDuel != nil, request.comparisonAttempt == nil {
                Label("Прочность босса ×\(request.startingDuelArmor.rawValue)", systemImage: "shield")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(IskraStyle.secondary)
            }
            if let item = request.evolutionTrial {
                let achieved = presentation.trialActivatedAt != nil
                Label((achieved ? "Приём выполнен" : "Приём не зафиксирован").gameLocalized,
                      systemImage: achieved ? "checkmark.circle.fill" : "circle")
                    .font(.headline).foregroundStyle(achieved ? IskraStyle.cyan : IskraStyle.secondary)
                    .accessibilityIdentifier("evolutionTrialResult")
                Text((achieved ? item.instruction : item.drill).gameLocalized)
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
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
                if trial.trial.isBattery {
                    TrialBuildAction(replacesDraft: replacesWorkshopDraft, edit: onEditTrial)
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
                        if request.invitation != nil {
                            resultMetric("Уровень", result.level.formatted())
                        } else if !request.isPractice {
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
            if let invite = request.invitation {
                Label((invite.day == nil ? "Общая вылазка" : "Вылазка дня").gameLocalized, systemImage: "flag.checkered")
                    .font(.headline).foregroundStyle(IskraStyle.cyan)
                if let day = invite.day, let best = pilotProgress?.dailyResults.first(where: { $0.day == day }) {
                    DailyRecordLine(record: best)
                }
                Text("Результат не влияет на кампанию и запас лома.")
                    .font(.footnote).foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("independentSortieResult")
            }
            ForEach(EvolutionEntry.allCases.filter { presentation.newEvolutions.contains($0) }) { item in
                Label("В коллекции · \(item.title.gameLocalized)", systemImage: "checkmark.seal")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityIdentifier("evolutionFound-\(item.id)")
            }
            if request.earnsProgress, result.isQuickSortie, result.bossesDefeated > 0, pilotProgress?.isUnlocked(RobotID.osa) != true {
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
                Label {
                    Text("Новый робот · \(robot.data.name.gameLocalized)")
                } icon: {
                    (ModelLibrary.shared.robot(robot) ?? ModelLibrary.shared.blueprint)
                        .frame(width: 36, height: 36).accessibilityHidden(true)
                }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            if let trophy = result.finalTrophy {
                FinalTrophyCard(trophy: trophy, robot: request.robot, motion: settings.motion, winningBuild: result.winningBuild,
                                rewardedBuild: result.lastCombatBuild, showsWinningBuild: $showsWinningBuild,
                                practice: onPracticeBuild)
            }
            if let mount = resultChassis?.hammerDrive {
                DriveBadge(title: "Привод Молота · \(mount.title.gameLocalized)", unit: mount == .arms ? .hammerArms : .hammerLegs,
                           robot: request.robot, chassis: resultChassis,
                           gear: selectedResultBuild?.loadout ?? presentation.loadout)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .accessibilityIdentifier("resultHammerDrive")
            } else if let mount = resultChassis?.snakeDrive {
                DriveBadge(title: "Хвост Змея · \(mount.title.gameLocalized)", unit: mount == .back ? .snakeBack : .snakeLegs,
                           robot: request.robot, chassis: resultChassis,
                           gear: selectedResultBuild?.loadout ?? presentation.loadout)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.snakeDrive)
                    .accessibilityIdentifier("resultSnakeDrive")
            } else if let mount = resultChassis?.spiderDrive {
                DriveBadge(title: "Паучий привод · \(mount.title.gameLocalized)", unit: mount == .back ? .spiderBack : .spiderLegs,
                           robot: request.robot, chassis: resultChassis,
                           gear: selectedResultBuild?.loadout ?? presentation.loadout)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.spiderDrive)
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
                Button(action: prepareWorkshopSave) {
                    Label("Сохранить сборку", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("resultSaveRunBuild")
                .accessibilityFocused($focus, equals: .resultBuildSave)
            }
            if !isSavingAvailable && !request.isPractice { TemporaryProgressNotice() }
            if !returnsToEditor && bossDuel == nil && request.soloFieldDrill == nil {
                if nextMap != nil {
                    Button(retryTitle.gameLocalized, action: retryRun)
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("retryRun")
                }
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
        }
        .accessibilityAction(.escape) { onReturn() }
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

private extension ArmoryChoicePreview {
    var showsComparison: Bool {
        if let previousWeapon, let weapon { return previousWeapon.stage != weapon.stage }
        return previousModule != nil && module != nil
    }

    var lead: String {
        if opensBranch { return "Сначала выберите новую форму".gameLocalized }
        if let highlight { return highlight.gameLocalized }
        let text = summary.gameLocalized
        guard text.count > 46 else { return text }
        return text.components(separatedBy: ". ").first ?? text
    }
}

@MainActor
private struct FinalTrophyCard: View {
    let trophy: BattleTrophyReward
    let robot: RobotID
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
                FieldLootIcon(.largeTrophy, side: 22)
                    .scaleEffect(revealed || motion.reducesMotion(system: systemReducesMotion) ? 1 : 0.65)
                    .accessibilityHidden(true)
                Text("Трофей последнего босса")
                    .font(.subheadline.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(IskraStyle.gold)
            Label { Text("+\(trophy.scrap.formatted()) лома") } icon: { FieldLootIcon(.scrap) }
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
        ForEach(build.loadout.weapons.filter { $0 != other.loadout[$0.slot] }) { mount in
            let item = mount.evolution.map { BattleTrophyItem.evolution(weapon: mount.weapon, evolution: $0) }
                ?? .weaponRank(weapon: mount.weapon, level: mount.level)
            reward(item, edition: mount.variantDefinition?.name, volume: ModelPreview.mark(mount.workshopModel))
        }
        ForEach(build.chassis.modules.filter { $0 != other.chassis[$0.part] }, id: \.part) { module in
            reward(.chassisRank(part: module.part, rank: module.rank, branch: module.branch),
                   edition: module.edition?.name, volume: ChassisArt.partModel(robot: build.robot, module: module,
                        heading: module.part == .back ? 3 : 7))
        }
    }

    private func trophyVolume(_ item: BattleTrophyItem, icon: String) -> ModelPreview {
        if case let .chassisRank(part, rank, branch) = item,
           let module = ChassisModule(part: part, rank: rank, branch: branch),
           let part = ChassisArt.partModel(robot: robot, module: module, heading: part == .back ? 3 : 7) {
            return part
        }
        return .mark(icon)
    }

    private func reward(_ item: BattleTrophyItem, edition: String? = nil, volume: ModelPreview? = nil) -> some View {
        let info = item.readout
        let model = volume ?? trophyVolume(item, icon: info.icon)
        return HStack(spacing: 8) {
            model.unveiling(!motion.reducesMotion(system: systemReducesMotion))
                .frame(width: 29, height: 29).accessibilityHidden(true)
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
    case pauseButton, pauseTitle, upgradeTitle, hammerDriveTitle, snakeDriveTitle, spiderDriveTitle, resultTitle, buildGoalButton, developmentButton, pauseBuildSave, resultBuildSave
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
    private let evolutionTrial: EvolutionEntry?
    @Published private(set) var trialActivatedAt: Double?
    @Published private(set) var hud: BattleHUD
    private let bossMap: MapID

    // Computed from the published simulation frame. A pause or restored save
    // must not start a second landing timer or interrupt an installation.
    var bossArrival: BossArrival? {
        guard hud.bossTransition?.kind == .arrival, chassisAssembly == nil, fittingMount == nil else { return nil }
        return BossArrival(hud, on: bossMap, expedition: scene.currentSnapshot.supplementalExpedition)
    }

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
    @Published private(set) var evolutionGuide: EvolutionGuide?
    @Published private(set) var choosingRewardBranch = false
    @Published private(set) var dashCharges = 1
    @Published private(set) var dashCapacity = 1
    @Published private(set) var recentEdition: CampaignEditionEvent?
    @Published private(set) var showsPatrolBonus = false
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
    @Published private(set) var holdingWreck = false
    @Published private(set) var fittingMount: EquippedWeapon?
    @Published private(set) var hammerSalvagePending = false
    @Published private(set) var hammerSalvageReady = false
    @Published private(set) var snakeSalvagePending = false
    @Published private(set) var snakeSalvageReady = false
    @Published private(set) var spiderSalvagePending = false
    @Published private(set) var spiderSalvageReady = false
    var bossSalvagePending: Bool { hammerSalvagePending || snakeSalvagePending || spiderSalvagePending }
    @Published private(set) var recentHammerDrive: BossSalvageMount?
    @Published private var pendingCommands: Set<CombatCommand> = []

    private enum CombatCommand: Hashable {
        case dash, overdrive
    }

    private let saveOutcome: (BattleResult) -> [RobotID]
    private let saveDiscoveries: ([CampaignEditionFind]) -> Void
    private let saveAssemblies: (Set<String>) -> Void
    private let saveEvolutions: ((Set<EvolutionEntry>) -> Void)?
    private var knownEvolutions: Set<EvolutionEntry>
    private var checksCollection = true
    @Published private(set) var newEvolutions = Set<EvolutionEntry>()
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
    private var patrolNoticeRemaining: Double?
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
         collection: Set<EvolutionEntry>, saveEvolutions: @escaping (Set<EvolutionEntry>) -> Void,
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
                                startingDuelArmor: request.startingDuelArmor,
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
        self.evolutionTrial = request.evolutionTrial
        self.campaignProtocol = scene.currentSnapshot.campaignProtocol
        self.campaignProtocolRepairUsed = scene.currentSnapshot.campaignProtocolRepairUsed
        self.bossMap = request.startingOperation?.data.map ?? request.map
        self.hud = scene.currentSnapshot.hud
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
        self.saveEvolutions = request.earnsProgress && request.configuration.evolutionRules == true ? saveEvolutions : nil
        self.knownEvolutions = collection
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
            ?? (request.earnsProgress ? .campaign(request.map) : nil)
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
        if holdingWreck || fittingMount != nil || chassisAssembly != nil || overdriveTransition != nil || pendingCommands.contains(.dash) { return .locked }
        return hud.dashProgress >= 1 ? .ready : .charging(hud.dashProgress)
    }

    var overdriveState: CombatAction.State {
        if holdingWreck || fittingMount != nil || chassisAssembly != nil { return .locked }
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
        let controlsRobot = isFighting && !isPaused && !holdingWreck && snapshot.chassisAssembly == nil && fittingMount == nil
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
        guard !isPaused, scene.accepts(choice) else { return }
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

    func repositionChassisWeapon(from origin: MountSlot, to slot: MountSlot) {
        guard isPaused else { return }
        scene.repositionChassisWeapon(from: origin, to: slot)
    }

    func buildGoalProgress(for goal: BuildGoal) -> BuildGoalProgress? { scene.buildGoalProgress(for: goal) }

    func setBuildGoal(_ goal: BuildGoal?) -> Bool {
        isPaused && scene.setBuildGoal(goal)
    }

    func setEvolutionPlan(_ evolution: EvolutionID, at slot: MountSlot? = nil) -> Bool {
        isPaused && scene.setEvolutionPlan(evolution, at: slot)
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
        if let evolutionTrial, trialActivatedAt == nil, evolutionTrial.demonstrated(in: snapshot) {
            trialActivatedAt = snapshot.hud.elapsed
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
        if holdingWreck != scene.showsTrophyWreck { holdingWreck = scene.showsTrophyWreck }
        let visibleAssembly = holdingWreck ? nil : snapshot.chassisAssembly
        if chassisAssembly != visibleAssembly { chassisAssembly = visibleAssembly }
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
        let installing = scene.fittingMount
        if fittingMount != installing { fittingMount = installing }
        let visibleUpgrades = installing == nil ? snapshot.upgradeChoices : []
        let visibleChoices = installing == nil ? snapshot.armoryChoices : []
        if upgrades != visibleUpgrades { upgrades = visibleUpgrades }
        if armoryChoices != visibleChoices { armoryChoices = visibleChoices }
        if rerollsRemaining != snapshot.rerollsRemaining { rerollsRemaining = snapshot.rerollsRemaining }
        if banishesRemaining != snapshot.banishesRemaining { banishesRemaining = snapshot.banishesRemaining }
        if canRerollArmoryChoices != snapshot.canRerollArmoryChoices { canRerollArmoryChoices = snapshot.canRerollArmoryChoices }
        if banishableArmoryChoices != snapshot.banishableArmoryChoices { banishableArmoryChoices = snapshot.banishableArmoryChoices }
        if loadout != snapshot.loadout || chassis != snapshot.chassis {
            recordShowcase(snapshot)
            checksCollection = true
        }
        // An offer or a half-assembled hologram cannot unlock a collection entry.
        if checksCollection, !holdingWreck, installing == nil, snapshot.chassisAssembly == nil {
            checksCollection = false
            if let saveEvolutions, let kit = snapshot.loadout, let shell = snapshot.chassis {
                let found = EvolutionEntry.discoveries(chassis: shell, loadout: kit).subtracting(knownEvolutions)
                if !found.isEmpty {
                    knownEvolutions.formUnion(found)
                    newEvolutions.formUnion(found)
                    saveEvolutions(found)
                }
            }
        }
        if loadout != snapshot.loadout { loadout = snapshot.loadout }
        if chassis != snapshot.chassis { chassis = snapshot.chassis }
        if evolutionGuide != snapshot.evolutionGuide { evolutionGuide = snapshot.evolutionGuide }
        if choosingRewardBranch != snapshot.choosingRewardBranch { choosingRewardBranch = snapshot.choosingRewardBranch }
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
        let focus = CombatReadout.focus(assembling: snapshot.chassisAssembly != nil,
                                        fitting: scene.fittingMount != nil, boss: snapshot.hud.boss)
        let canShow = focus == .field && !bossSalvagePending && recentHammerDrive == nil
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
        if !snapshot.hud.patrolBonusReady { patrolNoticeRemaining = nil }
        else if patrolNoticeRemaining == nil { patrolNoticeRemaining = 1.65 }
        let showPatrol = canShow && !showsTrophy && !showsEdition && (patrolNoticeRemaining ?? 0) > 0
        if showPatrol { patrolNoticeRemaining? -= elapsed }
        if showsPatrolBonus != showPatrol { showsPatrolBonus = showPatrol }
    }

    private func recordUnlocks(_ robots: [RobotID]) {
        let achieved = robots.filter { !unlockedRobots.contains($0) }
        if !achieved.isEmpty { unlockedRobots.append(contentsOf: achieved) }
    }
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

/// A thin, continuous edge stays legible on both cold and warm sector floors.
private struct CombatAction: View {
    let name: String
    var compactName: String? = nil
    let isCompact: Bool
    let icon: String
    let color: Color
    let state: State
    let accessibilityID: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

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

    // A solid centre marks a running ability; a complete rim marks one
    // available to tap. Cooldown stays readable without animating or flashing.
    private var dial: some View {
        let running = if case .active = state { true } else { false }
        let tone = state.emphasized ? color : IskraStyle.secondary
        return ZStack {
            Circle().fill(IskraStyle.background.opacity(0.92))
            Circle().strokeBorder(IskraStyle.line, lineWidth: 2)
            if state.progress > 0 {
                let thickness: CGFloat = state.emphasized ? 2.5 : 2
                Circle()
                    .inset(by: thickness / 2)
                    .trim(from: 0, to: CGFloat(state.progress))
                    .stroke(color, style: StrokeStyle(lineWidth: thickness, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Circle()
                .fill(color.opacity(running ? 1 : (state.emphasized ? 0.12 : 0)))
                .padding(running ? 4 : 2.5)
            Image(systemName: icon)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(running ? IskraStyle.background : tone)
        }
        .frame(width: 53, height: 53)
        .accessibilityHidden(true)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                dial
                Text((isCompact ? compactName ?? name : name).gameLocalized)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(IskraStyle.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : (isCompact ? 0.84 : 1))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, isCompact ? 3 : 5)
                    .padding(.vertical, 2)
                    .background(IskraStyle.background.opacity(0.91),
                                in: RoundedRectangle(cornerRadius: 5, style: .circular))
            }
            .frame(minWidth: 59, minHeight: 65)
            .frame(width: typeSize.isAccessibilitySize ? 99 : isCompact ? (typeSize >= .xxLarge ? 75 : 61) : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state != .ready)
        .accessibilityLabel(name.gameLocalized)
        .accessibilityValue(state.status.gameLocalized)
        .accessibilityIdentifier(accessibilityID)
    }
}

/// A trial leaves the current draft alone. Importing it is a separate
/// player action and never writes to the saved blueprint.
private struct TrialBuildAction: View {
    let replacesDraft: Bool
    let edit: () -> Void
    @State private var confirmsReplacement = false

    var body: some View {
        Button {
            if replacesDraft { confirmsReplacement = true }
            else { edit() }
        } label: {
            Label("Изменить в конструкторе", systemImage: "slider.horizontal.3")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PanelAction())
        .accessibilityIdentifier("editTrialBuild")
        .confirmationDialog("Заменить текущий черновик?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
            Button("Открыть сборку", role: .destructive, action: edit)
            Button("Отмена", role: .cancel) {}
        }
    }
}

/// One native model for the entire hand. A tap here changes the comparison,
/// a tap on a card below still installs it in one step.
private extension EvolutionStep {
    var outcome: String {
        if opensEvolution { return "Откроется выбор эволюции".gameLocalized }
        if assembled { return "Остался золотой трофей".gameLocalized }
        return "Путь к эволюции".gameLocalized
    }

    var previewDetail: String {
        let title = plan?.displayName.gameLocalized ?? weapon.displayName.gameLocalized
        let part = catalyst.displayName.gameLocalized
        return [outcome,title,slot.title.gameLocalized,"\(level) / \(requiredLevel)",
                part,"\(rank) / \(requiredRank)",hasTrophy ? "Трофей собран".gameLocalized : "Нужен золотой трофей".gameLocalized]
            .joined(separator:" · ")
    }
}

/// Read the counters after the shown choice, even on a +2 promotion.
/// A card is descriptive until the player taps the row below the fitting.
private struct EvolutionCounters: View {
    let step: EvolutionStep

    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:4) {
                Image(systemName:step.assembled ? "trophy.fill" : "link")
                Text(step.outcome)
                    .fixedSize(horizontal:false,vertical:true)
            }
            .foregroundStyle(step.assembled ? IskraStyle.gold : IskraStyle.cyan)
            if let plan = step.plan {
                Text(plan.displayName.gameLocalized)
                    .fixedSize(horizontal:false,vertical:true)
            }
            counter(step.weapon.displayName,step.level,step.requiredLevel)
            counter(step.catalyst.displayName,step.rank,step.requiredRank)
        }
        .font(.caption.weight(.semibold))
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(step.previewDetail)
        .accessibilityIdentifier("evolutionRecipe")
    }

    private func counter(_ name: String, _ amount: Int, _ cap: Int) -> some View {
        let met = amount >= cap
        return HStack(alignment:.firstTextBaseline,spacing:5) {
            Text(name.gameLocalized)
                .foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            if met {
                Image(systemName:"checkmark.circle.fill")
                    .foregroundStyle(IskraStyle.cyan)
            } else {
                Text(verbatim:"\(amount)/\(cap)")
                    .monospacedDigit().foregroundStyle(IskraStyle.ink)
                    .fixedSize()
            }
        }
    }
}

private struct EvolutionFittingView: View {
    let robot: RobotID
    let offers: [ArmoryChoicePreview]
    let chassis: ChassisBuild
    let loadout: RobotLoadout
    let guide: EvolutionGuide
    let motion: GameMotionPreference
    let snapshot: BattleSnapshot
    @State private var selectedID: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Option: Identifiable {
        let offer: ArmoryChoicePreview
        let image: ArmoryChoicePreview.Projection
        var id: String { offer.choice.id }
    }

    var body: some View {
        let items = offers.compactMap { offer in
            offer.projection(chassis: chassis, loadout: loadout, guide: guide).map { Option(offer: offer, image: $0) }
        }
        let recommended = items.first { guide.recommends($0.offer.choice, in: chassis) }
        if let item = items.first(where: { $0.id == selectedID }) ?? recommended ?? items.first {
            let index = items.firstIndex(where: { $0.id == item.id }) ?? 0
            let route = item.offer.evolutionStep(in:snapshot)
            let active = item.image.chassis.resolvedFormAppearance.family
            let familyChange = active != nil && active != chassis.resolvedFormAppearance.family
            let reactor = item.offer.choice.chassisPart == .core ? item.image.chassis.reactor : nil
            let rear = reactor == nil && (item.offer.choice.chassisPart == .back || item.offer.weapon?.slot == .back || active == .trapper)
            let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 10))
            let title = familyChange ? active?.displayName ?? item.offer.title : item.offer.title
            let label = item.image.opensBranch ? "Возможная ветка" : familyChange ? "Новая форма" : "Примерка"
            layout {
                let slot = item.offer.weapon?.slot
                ArmoryRigModel(robot: robot, chassis: item.image.chassis, loadout: item.image.loadout,
                               selected: slot, showsMounts: false, fixedHeading: rear ? 3 : ArmoryChoicePreview.inspectionHeading(for: slot),
                               motion: motion, previewBase: slot == nil ? nil : loadout) { _ in }
                    .frame(width: typeSize.isAccessibilitySize ? 174 : 132, height: typeSize.isAccessibilitySize ? 142 : 114)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label.gameLocalized)
                        .font(.caption.weight(.bold)).foregroundStyle(IskraStyle.cyan)
                    Text(title.gameLocalized)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let reactor {
                        Label(reactor.code + " · " + reactor.chargeLabel, systemImage: "bolt.circle")
                            .font(.caption.monospacedDigit()).foregroundStyle(IskraStyle.cyan)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let family = active, familyChange {
                        Text(family.definition.requirements.compactMap {
                            $0.part.chassisDefinition.branch($0.branch)?.name.gameLocalized
                        }.joined(separator: " + "))
                        .font(.caption).foregroundStyle(IskraStyle.secondary)
                    }
                    if let route {
                        EvolutionCounters(step:route)
                    }
                    if items.count > 1 {
                        HStack(spacing: 4) {
                            ForEach(items.indices, id: \.self) { i in
                                Capsule().fill(i == index ? IskraStyle.cyan : IskraStyle.secondary.opacity(0.45))
                                    .frame(width: i == index ? 15 : 6, height: 4)
                            }
                        }
                        .padding(.top, 3).accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if items.count > 1 {
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(IskraStyle.cyan)
                        .accessibilityHidden(true)
                }
            }
            .padding(.trailing, 10)
            .blueprintPanel(tint: IskraStyle.cyan)
            .contentShape(Rectangle())
            .onTapGesture { selectedID = items[(index + 1) % items.count].id }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label.gameLocalized + " · " + title.gameLocalized + (reactor.map { " · " + $0.chargeLabel } ?? ""))
            .accessibilityValue("\(index+1) / \(items.count)" + (route.map { " · " + $0.previewDetail } ?? ""))
            .accessibilityAdjustableAction { direction in
                selectedID = items[(index + (direction == .increment ? 1 : items.count - 1)) % items.count].id
            }
            .accessibilityIdentifier("evolutionFitting")
        }
    }
}
