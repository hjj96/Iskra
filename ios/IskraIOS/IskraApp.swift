import Foundation
import IskraCore
import SwiftUI

@main
@MainActor
struct IskraApp: App {
    @StateObject private var profile = PilotProfile()
    @StateObject private var settings = GameSettingsStore()
    @StateObject private var recovery = RunRecovery()

    var body: some Scene {
        WindowGroup {
            GameRoot(profile: profile, settings: settings, recovery: recovery)
                .preferredColorScheme(.dark)
                .tint(IskraStyle.cyan)
        }
    }
}

@MainActor
private struct GameRoot: View {
    @ObservedObject var profile: PilotProfile
    @ObservedObject var settings: GameSettingsStore
    @ObservedObject var recovery: RunRecovery
    @StateObject private var music = BattleMusic()
    @State private var activeRun: RunRequest?
    @State private var restoredRun: RestoredCampaignRun?
    @State private var replacementRun: RunRequest?
    @State private var section: HangarSection = .hangar
    @State private var campaignSelected = false
    @State private var showsOperations = false
    @State private var lastOperation: OperationID?
    @State private var workshopDraft: RobotLoadout?
    @State private var chassisDraft: ChassisBuild?
    @State private var workshopRobot: RobotID?
    @State private var workshopMode: WorkshopMode = .weapons
    @State private var workshopPage: WorkshopPage = .editor
    @State private var friendChallenge: WorkshopFriendChallenge?
    @State private var friendReplacement: WorkshopBlueprint?
    @State private var queuedChallenge: WorkshopFriendChallenge?
    @State private var challengeLinkError: String?
    @State private var workshopInspection = WorkshopInspection()
    @State private var showsReadyBuilds = false
    @State private var readyBuildSelection: ChassisFinish = .tank
    @State private var showsBastionSnakeVariant = false
    @State private var pendingReadyBuild: WorkshopReadyBuild?
    @State private var comparison = WorkshopComparison()
    @State private var arsenalArticle: ArmoryCatalogEntry?
    @State private var showsGallery = false
    @State private var galleryPublication: String?
    @AppStorage("iskra.ios.buildGoal") private var preferredBuildGoalID = ""
    @AppStorage("iskra.ios.campaignProtocol") private var preferredCampaignProtocolID = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            IskraStyle.background.ignoresSafeArea()
            if let activeRun {
                let readyRestore = restoredRun.flatMap { $0.saved.checkpoint.runID == activeRun.id ? $0 : nil }
                RunView(
                    request: activeRun,
                    isSavingAvailable: profile.isSavingAvailable,
                    music: music,
                    settings: settings.value,
                    pilotProgress: profile.progress,
                    restoredRun: readyRestore,
                    checkpointsEnabled: recovery.tracks(activeRun.id),
                    saveCheckpoint: { run, immediately in recovery.save(run, immediately: immediately) },
                    onResult: { [profile] result in
                        if let attempt = activeRun.comparisonAttempt { comparison.record(result, for: attempt) }
                        guard activeRun.isCampaign else { return [] }
                        let before = profile.progress
                        profile.record(result, runID: activeRun.id)
                        recovery.finish(activeRun.id, settled: profile.isSavingAvailable
                            && profile.progress.hasSettledCampaignRun(activeRun.id))
                        return RobotID.allCases.filter { !before.isUnlocked($0) && profile.progress.isUnlocked($0) }
                    },
                    onOperationResult: { [profile] result in
                        guard activeRun.startingOperation == result.id else { return nil }
                        return profile.recordOperation(result, runID: activeRun.id)
                    },
                    onExpeditionResult: { [profile] result in
                        guard let expedition = result.supplementalExpedition,
                              activeRun.startingSupplementalExpedition == expedition.id else { return (nil, []) }
                        let before = profile.progress
                        let settlement = profile.recordSupplementalExpedition(result, runID: activeRun.id)
                        let unlocked = RobotID.allCases.filter { !before.isUnlocked($0) && profile.progress.isUnlocked($0) }
                        return (settlement, unlocked)
                    },
                    onEditionDiscoveries: { [profile] finds in
                        if activeRun.isCampaign { profile.discoverEditions(finds) }
                    },
                    onAssemblyDiscoveries: { [profile] keys in
                        if activeRun.isCampaign || activeRun.startingSupplementalExpedition != nil {
                            profile.discoverChassisAssemblies(keys)
                        }
                    },
                    onHammerDriveDiscovery: profile.discoverHammerDrive,
                    onSnakeDriveDiscovery: profile.discoverSnakeDrive,
                    onSpiderDriveDiscovery: profile.discoverSpiderDrive,
                    onPrototypeMilestones: { [profile] milestones in
                        guard activeRun.isCampaign else { return [] }
                        let before = profile.progress
                        profile.recordPrototypeMilestones(milestones)
                        return RobotID.allCases.filter { !before.isUnlocked($0) && profile.progress.isUnlocked($0) }
                    },
                    onEncounterDiscoveries: { [profile] discovery in
                        if activeRun.isCampaign || activeRun.startingOperation != nil { profile.recordEncounters(discovery) }
                    },
                    onBuildGoalChange: { goal in
                        guard self.activeRun?.id == activeRun.id, activeRun.isCampaign else { return }
                        preferredBuildGoalID = goal?.id ?? ""
                    },
                    onSaveWorkshopRunBuild: { blueprint in
                        guard self.activeRun?.id == activeRun.id, activeRun.allowsBuildExport else { return false }
                        return profile.saveRunBuildToWorkshop(blueprint)
                    },
                    onStartFriendBenchmark: { build in
                        guard self.activeRun?.id == activeRun.id, activeRun.allowsBuildExport else { return }
                        launchFriendBenchmark(build)
                    },
                    onPracticeBuild: { build in
                        guard self.activeRun?.id == activeRun.id, activeRun.isCampaign else { return }
                        restoredRun = nil
                        self.activeRun = RunRequest(map: .rust, robot: build.robot, loadout: build.loadout,
                                                    isPractice: true, startingChassis: build.chassis)
                    },
                    replacesWorkshopDraft: hasUnsavedWorkshopDraft,
                    onEditTrial: {
                        guard self.activeRun?.id == activeRun.id, let trial = activeRun.startingAbilityTrial,
                              trial.isBattery else { return }
                        self.activeRun = nil
                        restoredRun = nil
                        loadGalleryBuild(trial.blueprint)
                        workshopMode = .weapons
                        workshopInspection.mount = trial.blueprint.loadout.weapons.first?.slot
                    },
                    onNextMap: { nextMap in
                        guard self.activeRun?.id == activeRun.id, activeRun.isCampaign, !activeRun.isQuickSortie,
                              activeRun.map.nextCampaignMap == nextMap,
                              profile.progress.isUnlocked(nextMap) else { return }
                        profile.selectMap(nextMap)
                        launchCampaignRun(campaignRequest(map: nextMap, robot: activeRun.robot))
                    },
                    onRetry: { goal in
                        guard self.activeRun?.id == activeRun.id else { return }
                        let next = activeRun.freshAttempt(startingBuildGoal: goal)
                        if next.isCampaign { launchCampaignRun(next) }
                        else { self.activeRun = next }
                    },
                    onReturn: {
                        guard self.activeRun?.id == activeRun.id else { return }
                        self.activeRun = nil
                        restoredRun = nil
                        if let build = activeRun.readyBuild {
                            readyBuildSelection = build
                            showsReadyBuilds = true
                        }
                    }
                )
                .id(activeRun.id)
            } else {
                home
                    .onAppear {
                        music.select(.hangar)
                        music.setSoftened(false)
                    }
            }
        }
        .onChange(of: recovery.offer?.checkpoint.runID, initial: true) { _, id in
            if let id, profile.progress.hasSettledCampaignRun(id) { recovery.discardSettled(id) }
        }
        .alert("Начать новую вылазку?", isPresented: Binding(
            get: { replacementRun != nil },
            set: { if !$0 { replacementRun = nil } }
        ), presenting: replacementRun) { request in
            Button("Начать новую", role: .destructive) { launchCampaignRun(request, replacingSaved: true) }
                .accessibilityIdentifier("replaceSavedRun")
            Button("Отмена", role: .cancel) {}
        } message: { _ in
            Text("Новая вылазка заменит незавершённый забег.")
        }
        .sheet(isPresented: $showsReadyBuilds, onDismiss: launchPendingReadyBuild) {
            WorkshopReadyBuildGallery(selection: $readyBuildSelection, showsBastionSnakeVariant: $showsBastionSnakeVariant,
                                      hasUnsavedDraft: hasUnsavedWorkshopDraft,
                                      open: editReadyBuild) { build in
                pendingReadyBuild = build
                showsReadyBuilds = false
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsGallery, onDismiss: { galleryPublication = nil }) {
            if let endpoint = GalleryEndpoint.configured {
                IskraGalleryView(endpoint: endpoint, suggestedBuild: galleryBuild, openingID: galleryPublication,
                                 replacesDraft: hasUnsavedWorkshopDraft, openDraft: loadGalleryBuild)
            }
        }
        .onOpenURL { url in
            if WorkshopFriendChallenge.recognizes(url.absoluteString) {
                do {
                    queuedChallenge = try WorkshopFriendChallenge.decode(url.absoluteString)
                    openQueuedChallenge()
                } catch {
                    challengeLinkError = error.localizedDescription
                }
                return
            }
            guard GalleryEndpoint.configured != nil, let id = GalleryEndpoint.publicationID(from: url) else { return }
            galleryPublication = id
            if activeRun == nil && !showsReadyBuilds { showsGallery = true }
        }
        .onChange(of: activeRun?.id) { _, id in
            if id == nil, galleryPublication != nil { showsGallery = true }
            if id == nil { openQueuedChallenge() }
        }
        .onChange(of: showsGallery) { _, shown in if !shown { openQueuedChallenge() } }
        .onChange(of: showsReadyBuilds) { _, shown in if !shown { openQueuedChallenge() } }
        .alert("Не удалось открыть вызов", isPresented: Binding(
            get: { challengeLinkError != nil && activeRun == nil && !showsReadyBuilds && !showsGallery },
            set: { if !$0 { challengeLinkError = nil } }
        )) {
            Button("Закрыть", role: .cancel) { challengeLinkError = nil }
        } message: {
            Text(challengeLinkError ?? "")
        }
        .onChange(of: settings.value.musicVolume) { _, volume in
            music.setVolume(volume)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            music.setVolume(settings.value.musicVolume)
            music.setForeground(phase == .active)
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            Group {
                switch section {
                case .hangar:
                    if showsOperations {
                        OperationsView(profile: profile, returningTo: lastOperation,
                                       close: { showsOperations = false }, launch: startOperation)
                    } else {
                        HangarView(profile: profile, settings: settings, campaignSelected: $campaignSelected,
                                   coveredByParent: showsReadyBuilds || showsGallery || replacementRun != nil || challengeLinkError != nil,
                                   buildGoal: preferredBuildGoal,
                                   chassisAchievements: chassisAchievements, selectBuildGoal: setPreferredBuildGoal,
                                   campaignProtocol: preferredCampaignProtocol, selectCampaignProtocol: setPreferredCampaignProtocol,
                                   launch: startCampaign, launchQuickSortie: startQuickSortie,
                                   savedRun: availableSavedRun?.checkpoint, recoveryWarning: recovery.warning,
                                   isRestoringRun: recovery.isRestoring, continueRun: restoreCampaign,
                                   cancelRestore: recovery.cancelRestore,
                                   openGallery: GalleryEndpoint.configured == nil ? nil : { showsGallery = true },
                                   openReadyBuilds: showReadyBuildGallery,
                                   openOperations: showOperations, openAbilityTrials: openAbilityTrials,
                                   launchExpedition: startSupplementalExpedition)
                    }
                case .workshop:
                    workshop
                case .collection:
                    ArsenalView(profile: profile, article: $arsenalArticle) { startPractice(editingRobot, $0) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HangarNavigation(selection: $section)
        }
    }

    private func showOperations() {
        lastOperation = nil
        showsOperations = true
    }

    private func startOperation(_ id: OperationID) {
        guard activeRun == nil, profile.progress.isOperationUnlocked(id) else { return }
        lastOperation = id
        activeRun = RunRequest(map: id.data.map, robot: .iskra, startingOperation: id)
    }

    private var savedDraftLoadout: RobotLoadout { profile.workshopBlueprint ?? WorkshopView.defaultLoadout }
    private var savedDraftChassis: ChassisBuild {
        (profile.workshopChassis ?? ChassisBuild(robot: profile.workshopRobot)).forWorkshop()
    }
    private var editingLoadout: RobotLoadout { workshopDraft ?? savedDraftLoadout }
    private var editingChassis: ChassisBuild { chassisDraft ?? savedDraftChassis }
    private var editingRobot: RobotID { workshopRobot ?? profile.workshopRobot }
    private var hasUnsavedWorkshopDraft: Bool {
        editingLoadout != savedDraftLoadout || editingChassis != savedDraftChassis || editingRobot != profile.workshopRobot
    }

    private var galleryBuild: WorkshopBlueprint? {
        if section == .workshop || hasUnsavedWorkshopDraft {
            return WorkshopBlueprint(name: editingRobot.data.name, robot: editingRobot,
                                     loadout: editingLoadout, chassis: editingChassis)
        }
        if let last = profile.lastCombatBuild { return last.named(last.suggestedName) }
        return profile.progress.savedWorkshopBuilds.first
    }

    private func loadGalleryBuild(_ build: WorkshopBlueprint) {
        workshopDraft = build.loadout
        chassisDraft = build.chassis.forWorkshop()
        workshopRobot = build.robot
        workshopInspection = WorkshopInspection()
        workshopPage = .editor
        section = .workshop
    }

    @ViewBuilder
    private var workshop: some View {
        switch workshopPage {
        case .editor:
            WorkshopView(
                profile: profile,
                draft: Binding(get: { editingLoadout }, set: { workshopDraft = $0 }),
                chassis: Binding(get: { editingChassis }, set: { chassisDraft = $0 }),
                robot: Binding(get: { editingRobot }, set: { workshopRobot = $0 }),
                mode: $workshopMode,
                selected: $workshopInspection.mount,
                preview: $workshopInspection.weaponPreview,
                chassisEditor: $workshopInspection.chassisPage,
                chassisPreview: $workshopInspection.chassisPreview,
                motion: settings.value.motion,
                launch: startPractice,
                launchModulePractice: startModulePractice,
                openReadyBuilds: showReadyBuildGallery,
                openLibrary: { workshopPage = .library },
                openAbilityTrials: openAbilityTrials,
                launchArena: startWorkshopArena
            )
        case .library:
            WorkshopLibraryView(
                profile: profile, robot: editingRobot, loadout: editingLoadout, chassis: editingChassis,
                hasUnsavedDraft: hasUnsavedWorkshopDraft,
                back: { workshopPage = .editor }, compare: { workshopPage = .comparison },
                open: { build in
                    workshopDraft = build.loadout
                    chassisDraft = build.chassis.forWorkshop()
                    workshopRobot = build.robot
                    workshopInspection = WorkshopInspection()
                    workshopPage = .editor
                },
                openChallenge: openFriendChallenge,
                launchFriendBenchmark: { build in
                    if activeRun == nil { launchFriendBenchmark(build) }
                }
            )
        case .comparison:
            WorkshopComparisonView(
                profile: profile, comparison: $comparison, robot: editingRobot, loadout: editingLoadout, chassis: editingChassis,
                back: { workshopPage = .library }, launch: startComparison
            )
        case .abilityTrials:
            WorkshopAbilityTrialsView(duelRobot: editingRobot, usesTrainingBlaster: editingLoadout.weapons.isEmpty,
                                      back: { workshopPage = .editor }, launch: startAbilityTrial,
                                      launchDuel: startBossDuel)
        case .friendChallenge:
            if let friendChallenge {
                WorkshopFriendChallengeView(
                    challenge: friendChallenge, replacement: $friendReplacement, motion: settings.value.motion,
                    back: { workshopPage = .library },
                    launch: { build in
                        guard activeRun == nil, let changes = friendChallenge.changeCount(in: build), changes <= 1 else { return }
                        launchFriendBenchmark(build, target: friendChallenge)
                    })
            }
        }
    }

    private func openFriendChallenge(_ challenge: WorkshopFriendChallenge) {
        friendChallenge = challenge
        friendReplacement = nil
        workshopPage = .friendChallenge
        section = .workshop
    }

    private func openQueuedChallenge() {
        guard activeRun == nil, !showsReadyBuilds, !showsGallery,
              pendingReadyBuild == nil, let queuedChallenge else { return }
        self.queuedChallenge = nil
        challengeLinkError = nil
        openFriendChallenge(queuedChallenge)
    }

    private func launchFriendBenchmark(_ build: WorkshopBlueprint, target: WorkshopFriendChallenge? = nil) {
        let scenario = WorkshopFriendChallenge.scenario
        activeRun = RunRequest(map: scenario.map, robot: build.robot, loadout: build.loadout,
                               startingChassis: build.chassis, fixedSeed: scenario.seed,
                               startingPracticeScenario: scenario,
                               friendAttempt: WorkshopFriendAttempt(build: build, target: target))
    }

    private var chassisAchievements: Set<String> { profile.progress.chassisAchievementIDs }

    private var preferredBuildGoal: BuildGoal? {
        guard let goal = BuildGoal(id: preferredBuildGoalID), goal.isAvailable(achievements: chassisAchievements) else { return nil }
        return goal
    }

    private func setPreferredBuildGoal(_ goal: BuildGoal?) -> Bool {
        guard goal?.isAvailable(achievements: chassisAchievements) != false else { return false }
        preferredBuildGoalID = goal?.id ?? ""
        return true
    }

    private var preferredCampaignProtocol: CampaignProtocol? {
        guard let option = CampaignProtocol(rawValue: preferredCampaignProtocolID), profile.progress.isUnlocked(option) else { return nil }
        return option
    }

    private func setPreferredCampaignProtocol(_ option: CampaignProtocol?) -> Bool {
        if let option, !profile.progress.isUnlocked(option) { return false }
        preferredCampaignProtocolID = option?.rawValue ?? ""
        return true
    }

    private func startCampaign() {
        let selection = profile.progress
        guard activeRun == nil,
              selection.isUnlocked(selection.selectedMap),
              selection.isUnlocked(selection.selectedRobot) else { return }
        launchCampaignRun(campaignRequest(map: selection.selectedMap, robot: selection.selectedRobot))
    }

    private func startQuickSortie() {
        let selection = profile.progress
        guard activeRun == nil, selection.isUnlocked(selection.selectedRobot) else { return }
        launchCampaignRun(RunRequest(map: .rust, robot: selection.selectedRobot,
                                    startingBonuses: selection.permanentBonuses,
                                    chassisAchievements: chassisAchievements, startingBuildGoal: preferredBuildGoal,
                                    isQuickSortie: true))
    }

    private var availableSavedRun: SavedCampaignRun? {
        guard let saved = recovery.offer, !profile.progress.hasSettledCampaignRun(saved.checkpoint.runID) else { return nil }
        return saved
    }

    private func launchCampaignRun(_ request: RunRequest, replacingSaved: Bool = false) {
        guard !recovery.isRestoring else { return }
        if availableSavedRun != nil, profile.isSavingAvailable, !replacingSaved {
            replacementRun = request
            return
        }
        replacementRun = nil
        if profile.isSavingAvailable { recovery.begin(request.id) }
        restoredRun = nil
        activeRun = request
    }

    private func restoreCampaign() {
        guard activeRun == nil, !recovery.isRestoring, availableSavedRun != nil else { return }
        Task { @MainActor in
            guard let restored = await recovery.restore(), activeRun == nil,
                  !profile.progress.hasSettledCampaignRun(restored.saved.checkpoint.runID),
                  recovery.acceptRestored(restored.saved) else { return }
            restoredRun = restored
            activeRun = RunRequest(restoring: restored.saved.checkpoint)
        }
    }

    private func campaignRequest(map: MapID, robot: RobotID) -> RunRequest {
        RunRequest(
            map: map, robot: robot,
            startingBonuses: profile.progress.permanentBonuses,
            chassisAchievements: chassisAchievements, startingBuildGoal: preferredBuildGoal,
            startingCampaignProtocol: preferredCampaignProtocol, unlockedCampaignProtocols: profile.progress.unlockedCampaignProtocols
        )
    }

    private func startPractice(_ robot: RobotID, _ loadout: RobotLoadout, chassis: ChassisBuild? = nil) {
        guard activeRun == nil else { return }
        activeRun = RunRequest(map: .rust, robot: robot, loadout: loadout, isPractice: true, startingChassis: chassis?.forWorkshop())
    }

    private func startModulePractice(_ practice: WorkshopModulePractice) {
        guard activeRun == nil else { return }
        activeRun = RunRequest(map: practice.scenario.map, robot: practice.robot, startingModulePractice: practice)
    }

    private func showReadyBuildGallery() {
        showsReadyBuilds = true
    }

    private func editReadyBuild(_ build: WorkshopReadyBuild) {
        workshopDraft = build.blueprint.loadout
        chassisDraft = build.blueprint.chassis.forWorkshop()
        workshopRobot = build.blueprint.robot
        workshopInspection = WorkshopInspection()
        if build.id == .rocket {
            workshopMode = .chassis
            workshopInspection.chassisPage = .part(.legs)
        } else if build.id == .tank {
            workshopMode = .weapons
            workshopInspection.mount = .armL
        }
        workshopPage = .editor
        section = .workshop
        showsReadyBuilds = false
    }

    private func launchPendingReadyBuild() {
        guard let build = pendingReadyBuild else { return }
        pendingReadyBuild = nil
        guard activeRun == nil else { return }
        let blueprint = build.blueprint
        activeRun = RunRequest(map: build.map, robot: blueprint.robot, loadout: blueprint.loadout,
                               isPractice: true, startingChassis: blueprint.chassis, readyBuild: build.id)
    }

    private func startComparison(_ run: WorkshopComparisonRun) {
        guard activeRun == nil else { return }
        activeRun = RunRequest(
            map: run.attempt.scenario.map, robot: run.build.robot, loadout: run.build.loadout,
            isPractice: true, startingChassis: run.build.chassis.forWorkshop(), fixedSeed: run.attempt.seed,
            startingPracticeScenario: run.attempt.scenario, comparisonAttempt: run.attempt
        )
    }

    private func startWorkshopArena(_ arena: SupplementalSectorID) {
        guard activeRun == nil else { return }
        activeRun = RunRequest(map: .rust, robot: editingRobot, loadout: editingLoadout,
                               startingChassis: editingChassis, startingSupplementalArena: arena)
    }

    private func startSupplementalExpedition(_ sector: SupplementalSectorID) {
        let progress = profile.progress
        guard activeRun == nil, progress.isUnlocked(sector), progress.isUnlocked(progress.selectedRobot) else { return }
        activeRun = RunRequest(map: .rust, robot: progress.selectedRobot, startingBonuses: progress.permanentBonuses,
                               chassisAchievements: chassisAchievements, startingSupplementalExpedition: sector)
    }

    private func openAbilityTrials() {
        workshopPage = .abilityTrials
        section = .workshop
    }

    private func startAbilityTrial(_ trial: WorkshopAbilityTrial) {
        guard activeRun == nil else { return }
        activeRun = RunRequest(map: trial.map, robot: trial.blueprint.robot, startingAbilityTrial: trial)
    }

    private func startBossDuel(_ scenario: WorkshopPracticeScenario) {
        guard activeRun == nil, scenario.duelBoss != nil else { return }
        activeRun = RunRequest(map: scenario.map, robot: editingRobot, loadout: editingLoadout,
                               startingChassis: editingChassis, startingPracticeScenario: scenario)
    }
}

struct RunRequest: Identifiable {
    let id: UUID
    let map: MapID
    let robot: RobotID
    let loadout: RobotLoadout?
    let isPractice: Bool
    let startingBonuses: PermanentBonuses
    let startingChassis: ChassisBuild?
    let chassisAchievements: Set<String>
    let startingPracticeScenario: WorkshopPracticeScenario?
    let comparisonAttempt: WorkshopComparisonAttempt?
    let startingOperation: OperationID?
    let startingBuildGoal: BuildGoal?
    let startingCampaignProtocol: CampaignProtocol?
    let unlockedCampaignProtocols: Set<CampaignProtocol>
    let startingAbilityTrial: WorkshopAbilityTrial?
    let startingModulePractice: WorkshopModulePractice?
    let startingSupplementalArena: SupplementalSectorID?
    let startingSupplementalExpedition: SupplementalSectorID?
    let readyBuild: ChassisFinish?
    let isQuickSortie: Bool
    let friendAttempt: WorkshopFriendAttempt?
    let seed: UInt64
    private let fixedSeed: UInt64?

    var isCampaign: Bool { !isPractice && startingOperation == nil && startingSupplementalExpedition == nil }
    var allowsBuildExport: Bool { isCampaign || startingSupplementalExpedition != nil }
    var configuration: BattleConfiguration {
        if friendAttempt != nil { return .friendChallenge }
        if isQuickSortie {
            return .init(bossHealthScale: 0.82, waveIntervalScale: 0.84, restBetweenBosses: 10,
                         quickSortie: true, offersHammerSalvage: true, hybridTechniques: true,
                         earnedFirstUpgrade: true)
        }
        return .init(offersHammerSalvage: isCampaign && map == .rust, offersSnakeSalvage: isCampaign,
                     offersSpiderSalvage: isCampaign, hybridTechniques: true, earnedFirstUpgrade: isCampaign)
    }

    init(
        map: MapID,
        robot: RobotID,
        loadout: RobotLoadout? = nil,
        isPractice: Bool = false,
        startingBonuses: PermanentBonuses = PermanentBonuses(),
        startingChassis: ChassisBuild? = nil,
        chassisAchievements: Set<String> = [],
        fixedSeed: UInt64? = nil,
        startingPracticeScenario: WorkshopPracticeScenario? = nil,
        comparisonAttempt: WorkshopComparisonAttempt? = nil,
        startingOperation: OperationID? = nil,
        startingBuildGoal: BuildGoal? = nil,
        startingCampaignProtocol: CampaignProtocol? = nil,
        unlockedCampaignProtocols: Set<CampaignProtocol> = [],
        startingAbilityTrial: WorkshopAbilityTrial? = nil,
        startingSupplementalArena: SupplementalSectorID? = nil,
        startingSupplementalExpedition: SupplementalSectorID? = nil,
        startingModulePractice: WorkshopModulePractice? = nil,
        readyBuild: ChassisFinish? = nil,
        isQuickSortie: Bool = false,
        friendAttempt: WorkshopFriendAttempt? = nil,
        runID: UUID = UUID(),
        restoredSeed: UInt64? = nil
    ) {
        self.id = runID
        let arena = startingSupplementalExpedition == nil ? startingSupplementalArena : nil
        let isSupplemental = arena != nil || startingSupplementalExpedition != nil
        let operation = isSupplemental ? nil : startingOperation
        let isOperation = operation != nil
        let trial = isOperation || isSupplemental ? nil : startingAbilityTrial
        let preset = trial?.blueprint
        let module = isOperation || trial != nil || isSupplemental ? nil : startingModulePractice
        let scenario = isOperation || trial != nil || isSupplemental ? nil : (module?.scenario ?? startingPracticeScenario)
        let practice = startingSupplementalExpedition == nil && !isOperation
            && (isPractice || scenario != nil || trial != nil || arena != nil)
        let isCampaign = !isOperation && !practice && !isSupplemental
        self.isQuickSortie = isQuickSortie && isCampaign && map == .rust
        let protocols = isCampaign ? unlockedCampaignProtocols : []
        let keptSeed = operation?.data.seed ?? trial?.seed ?? module?.scenario.seed ?? fixedSeed ?? scenario?.seed
            ?? arena?.practiceSeed
        var providedLoadout = preset?.loadout ?? module?.loadout ?? loadout
        if scenario?.duelBoss != nil, var empty = providedLoadout, empty.weapons.isEmpty {
            empty.equip(.blaster)
            providedLoadout = empty
        }
        self.seed = restoredSeed ?? keptSeed ?? UInt64.random(in: UInt64.min...UInt64.max)
        self.fixedSeed = keptSeed
        self.map = operation?.data.map ?? trial?.map ?? scenario?.map ?? map
        self.robot = isOperation ? .iskra : preset?.robot ?? module?.robot ?? robot
        self.loadout = isOperation ? nil : providedLoadout
        self.isPractice = practice
        let usesPresetRules = isOperation || trial != nil || arena != nil || module != nil
        self.startingBonuses = usesPresetRules ? PermanentBonuses() : startingBonuses
        self.startingChassis = isOperation ? nil : preset?.chassis ?? module?.chassis ?? startingChassis
        self.chassisAchievements = usesPresetRules ? [] : chassisAchievements
        self.startingPracticeScenario = scenario
        self.comparisonAttempt = usesPresetRules || isSupplemental ? nil : comparisonAttempt
        self.startingOperation = operation
        self.startingBuildGoal = isCampaign ? startingBuildGoal : nil
        self.startingCampaignProtocol = startingCampaignProtocol.flatMap { protocols.contains($0) ? $0 : nil }
        self.unlockedCampaignProtocols = protocols
        self.startingAbilityTrial = trial
        self.startingModulePractice = module
        self.startingSupplementalArena = arena
        self.startingSupplementalExpedition = startingSupplementalExpedition
        self.readyBuild = practice && scenario == nil && trial == nil && arena == nil ? readyBuild : nil
        self.friendAttempt = practice && scenario == WorkshopFriendChallenge.scenario && trial == nil && module == nil
            && arena == nil ? friendAttempt : nil
    }

    init(restoring checkpoint: BattleCheckpoint) {
        let setup = checkpoint.setup
        self.init(map: setup.map, robot: setup.robot, loadout: setup.startingLoadout,
                  startingBonuses: setup.permanentUpgrades, startingChassis: setup.startingChassis,
                  chassisAchievements: setup.chassisAchievements, startingBuildGoal: setup.startingBuildGoal,
                  startingCampaignProtocol: setup.startingCampaignProtocol,
                  unlockedCampaignProtocols: setup.unlockedCampaignProtocols, isQuickSortie: setup.isQuickSortie,
                  runID: checkpoint.runID, restoredSeed: setup.seed)
    }

    func checkpointSetup(discoveredAssemblies: Set<String>) -> BattleCheckpoint.Setup {
        .init(map: map, robot: robot, seed: seed, configuration: configuration,
              startingLoadout: loadout, permanentUpgrades: startingBonuses, startingChassis: startingChassis,
              chassisAchievements: chassisAchievements, startingBuildGoal: startingBuildGoal,
              startingCampaignProtocol: startingCampaignProtocol, unlockedCampaignProtocols: unlockedCampaignProtocols,
              discoveredChassisAssemblies: discoveredAssemblies)
    }

    func freshAttempt(startingBuildGoal: BuildGoal?) -> RunRequest {
        RunRequest(map: map, robot: robot, loadout: loadout, isPractice: isPractice,
                   startingBonuses: startingBonuses, startingChassis: startingChassis,
                   chassisAchievements: chassisAchievements, fixedSeed: fixedSeed,
                   startingPracticeScenario: startingPracticeScenario, comparisonAttempt: comparisonAttempt,
                   startingOperation: startingOperation, startingBuildGoal: startingBuildGoal,
                   startingCampaignProtocol: startingCampaignProtocol, unlockedCampaignProtocols: unlockedCampaignProtocols,
                   startingAbilityTrial: startingAbilityTrial, startingSupplementalArena: startingSupplementalArena,
                   startingSupplementalExpedition: startingSupplementalExpedition, startingModulePractice: startingModulePractice,
                   readyBuild: readyBuild, isQuickSortie: isQuickSortie, friendAttempt: friendAttempt)
    }
}
