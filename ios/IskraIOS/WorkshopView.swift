import IskraCore
import SwiftUI

enum WorkshopMode: Hashable {
    case weapons, chassis
}

struct WorkshopInspection {
    var mount: MountSlot?
    var weaponPreview: EquippedWeapon?
    var chassisPage: ChassisWorkshopPage = .parts
    var chassisPreview: ChassisModule?
}

@MainActor
struct WorkshopView: View {
    @ObservedObject var profile: PilotProfile
    @Binding var draft: RobotLoadout
    @Binding var chassis: ChassisBuild
    @Binding var robot: RobotID
    @Binding var mode: WorkshopMode
    @Binding var selected: MountSlot?
    @Binding var preview: EquippedWeapon?
    @Binding var chassisEditor: ChassisWorkshopPage
    @Binding var chassisPreview: ChassisModule?
    var motion: GameMotionPreference = .system
    let launch: (RobotID, RobotLoadout, ChassisBuild?) -> Void
    let launchModulePractice: (WorkshopModulePractice) -> Void
    let openReadyBuilds: () -> Void
    let openLibrary: () -> Void
    let openAbilityTrials: () -> Void
    let launchArena: (SupplementalSectorID) -> Void

    @State private var saveMessage: String?
    @State private var previewBase: RobotLoadout?
    @State private var showsArenas = false
    @State private var pendingArena: SupplementalSectorID?
    @AccessibilityFocusState private var mountFocus: MountSlot?
    @AccessibilityFocusState private var arenaButtonFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let defaultLoadout: RobotLoadout = {
        var loadout = RobotLoadout()
        _ = loadout.equip(.blaster)
        return loadout
    }()

    private var rig: RobotLoadout {
        preview.map { draft.workshopFit($0).loadout } ?? draft
    }

    private var fittedChassis: ChassisBuild {
        guard mode == .chassis, let chassisPreview else { return chassis }
        var fitted = chassis
        fitted.fit(chassisPreview)
        return fitted
    }

    private var practiceLoadout: RobotLoadout { mode == .weapons ? rig : draft }

    private var showsFittingPreview: Bool { practiceLoadout != draft || fittedChassis != chassis }

    private var hasSavedDraft: Bool {
        profile.workshopBlueprint == draft && profile.workshopChassis == chassis && profile.workshopRobot == robot
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 500 || dynamicTypeSize.isAccessibilitySize
            let wide = proxy.size.width >= 730
            Group {
                if compact {
                    // On short screens and with large text the controls and dock
                    // can exceed the viewport together. Keep every action reachable.
                    ScrollView {
                        VStack(spacing: 14) {
                            workshopHeader
                            workshopControls
                            model.frame(height: 228)
                            inspector
                            actionDock
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        workshopHeader
                        workshopControls
                        if wide {
                            HStack(alignment: .top, spacing: 22) {
                                model.frame(maxWidth: .infinity, maxHeight: .infinity)
                                ScrollView { inspector }
                                    .scrollBounceBehavior(.basedOnSize)
                                    .frame(width: min(proxy.size.width * 0.43, 480))
                            }
                        } else {
                            model.frame(height: min(335, max(174, proxy.size.height * 0.39)))
                            ScrollView { inspector }
                                .scrollBounceBehavior(.basedOnSize)
                        }
                        actionDock
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 5)
            .padding(.bottom, 8)
            .frame(maxWidth: 1190)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(IskraStyle.ink)
        .sheet(isPresented: $showsArenas, onDismiss: finishArenaSelection) {
            WorkshopArenaPickerView { arena in
                pendingArena = arena
                showsArenas = false
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: mode) { _, _ in
            preview = nil
            chassisPreview = nil
        }
        .onChange(of: robot) { _, _ in
            preview = nil
            chassisPreview = nil
            saveMessage = nil
        }
        .onChange(of: hasSavedDraft) { _, saved in
            if !saved { saveMessage = nil }
        }
    }

    private var workshopHeader: some View {
        let links = dynamicTypeSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 7))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 9) {
            HStack(spacing: 8) {
                SectionTitle(title: "Конструктор", subtitle: nil)
                Button(action: openLibrary) { Image(systemName: "books.vertical") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Библиотека сборок")
                    .accessibilityIdentifier("openWorkshopLibrary")
            }
            links {
                Button(action: openAbilityTrials) {
                    Label("Испытания", systemImage: "bolt.circle")
                        .foregroundStyle(IskraStyle.cyan)
                }
                .buttonStyle(PanelAction())
                .accessibilityHint("Парные сборки, дуэли с боссами и приёмы модулей")
                .accessibilityIdentifier("openAbilityTrials")
                Button(action: openReadyBuilds) {
                    ViewThatFits(in: .horizontal) {
                        Label("Готовые сборки", systemImage: "square.grid.2x2").fixedSize()
                        Label("Сборки", systemImage: "square.grid.2x2")
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityLabel("Готовые сборки")
                .accessibilityIdentifier("openWorkshopReadyBuilds")
            }
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
        }
    }

    private var workshopControls: some View {
        let stack = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(spacing: 8))
        return stack {
            Menu {
                Picker("Основа", selection: $robot) {
                    ForEach(RobotID.allCases.filter { $0.data.isImplemented }, id: \.self) { base in
                        Text(base.data.name).tag(base)
                    }
                }
            } label: {
                Label {
                    Text(robot.data.name)
                } icon: {
                    (ModelLibrary.shared.robot(robot) ?? ModelLibrary.shared.blueprint)
                        .frame(width: 28, height: 28).accessibilityHidden(true)
                }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.cyan)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 44)
                    .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Основа прототипа")
            .accessibilityValue(robot.data.name)
            .accessibilityIdentifier("pickWorkshopRobot")

            Picker("Часть сборки", selection: $mode) {
                Text("Орудия").tag(WorkshopMode.weapons)
                Text("Корпус").tag(WorkshopMode.chassis)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("workshopMode")
        }
    }

    private var model: some View {
        let loadout = practiceLoadout
        let fitted = fittedChassis
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(showsFittingPreview ? "Примерка" : "Установлено")
                    .foregroundStyle(showsFittingPreview ? IskraStyle.cyan : IskraStyle.ink)
                    .accessibilityIdentifier("workshopFittingStatus")
                if mode == .weapons {
                    Text("\(loadout.weapons.count)/\(MountSlot.allCases.count) орудий")
                        .foregroundStyle(IskraStyle.secondary)
                } else if chassisEditor == .part(.arms) {
                    let arms = fitted[.arms]
                    let name = (arms.chassisBranch?.name ?? ChassisPart.arms.displayName).gameLocalized
                    Spacer(minLength: 4)
                    Text("\(name) · MK-\(ProgressionPreviewAssembly.rankCode(arms.rank))")
                        .foregroundStyle(IskraStyle.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.83)
                        .accessibilityHidden(true)
                }
            }
            .font(.caption.weight(.semibold))
            if mode == .weapons {
                if let selected {
                    Label(selected.displayName.gameLocalized, systemImage: "scope")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ArmoryRigModel(robot: robot, chassis: fitted, loadout: loadout, selected: selected, motion: motion,
                               previewBase: preview == nil ? nil : previewBase, select: chooseSlot)
            } else {
                ChassisWorkshopModel(robot: robot, build: fitted, loadout: loadout, page: chassisEditor, motion: motion,
                                     previewsReplacement: showsFittingPreview) { part in
                    chassisPreview = nil
                    chassisEditor = .part(part)
                }
            }
        }
    }

    @ViewBuilder
    private var inspector: some View {
        if mode == .weapons {
            weaponInspector
        } else {
            ChassisWorkshopInspector(robot: robot, installed: chassis, page: $chassisEditor, preview: $chassisPreview,
                                     launchModulePractice: launchModulePractice,
                                     updateForm: { build in
                                         chassis = build
                                         saveMessage = nil
                                     }) { module in
                chassis.fit(module)
                chassisPreview = nil
                saveMessage = nil
            }
            if chassisEditor == .parts && (profile.progress.hasHammerDrive || chassis.hammerDrive != nil) {
                hammerDrivePicker
            }
            if chassisEditor == .parts && (profile.progress.hasSnakeDrive || chassis.snakeDrive != nil) {
                snakeDrivePicker
            }
            if chassisEditor == .parts && (profile.progress.hasSpiderDrive || chassis.spiderDrive != nil) {
                spiderDrivePicker
            }
        }
    }

    private var hammerDrivePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                if profile.progress.hasHammerDrive {
                    ForEach(BossSalvageMount.allCases, id: \.self) { mount in
                        Button {
                            chassis.hammerDrive = mount
                            saveMessage = nil
                        } label: {
                            if chassis.hammerDrive == mount {
                                Label(mount.title, systemImage: "checkmark")
                            } else {
                                Text(mount.title)
                            }
                        }
                        .accessibilityIdentifier("workshopHammerDrive-\(mount.rawValue)")
                    }
                }
                if chassis.hammerDrive != nil {
                    Button("Снять привод") {
                        chassis.hammerDrive = nil
                        saveMessage = nil
                    }
                    .accessibilityIdentifier("workshopHammerDrive-remove")
                }
            } label: {
                HStack(spacing: 8) {
                    DriveBadge(title: "Привод Молота", unit: chassis.hammerDrive == .legs ? .hammerLegs : .hammerArms,
                               robot: robot, chassis: chassis, gear: rig)
                        .foregroundStyle(IskraStyle.gold)
                    Spacer(minLength: 4)
                    if let mount = chassis.hammerDrive {
                        Text(mount.title)
                            .font(.caption)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("workshopHammerDrive")
            if let mount = chassis.hammerDrive {
                Text(mount.detail)
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
    }

    private var snakeDrivePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                if profile.progress.hasSnakeDrive {
                    ForEach(SnakeSalvageMount.allCases, id: \.self) { mount in
                        Button {
                            chassis.snakeDrive = mount
                            saveMessage = nil
                        } label: {
                            if chassis.snakeDrive == mount {
                                Label(mount.title, systemImage: "checkmark")
                            } else {
                                Text(mount.title)
                            }
                        }
                        .accessibilityIdentifier("workshopSnakeDrive-\(mount.rawValue)")
                    }
                }
                if chassis.snakeDrive != nil {
                    Button("Снять хвост") {
                        chassis.snakeDrive = nil
                        saveMessage = nil
                    }
                    .accessibilityIdentifier("workshopSnakeDrive-remove")
                }
            } label: {
                HStack(spacing: 8) {
                    DriveBadge(title: "Хвост Змея", unit: chassis.snakeDrive == .back ? .snakeBack : .snakeLegs,
                               robot: robot, chassis: chassis, gear: rig)
                        .foregroundStyle(IskraStyle.snakeDrive)
                    Spacer(minLength: 4)
                    if let mount = chassis.snakeDrive {
                        Text(mount.title)
                            .font(.caption)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("workshopSnakeDrive")
            if let mount = chassis.snakeDrive {
                Text(mount.detail)
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
    }

    private var spiderDrivePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                if profile.progress.hasSpiderDrive {
                    ForEach(SpiderSalvageMount.allCases, id: \.self) { mount in
                        Button {
                            chassis.spiderDrive = mount
                            saveMessage = nil
                        } label: {
                            if chassis.spiderDrive == mount {
                                Label(mount.title.gameLocalized, systemImage: "checkmark")
                            } else {
                                Text(mount.title.gameLocalized)
                            }
                        }
                        .accessibilityIdentifier("workshopSpiderDrive-\(mount.rawValue)")
                    }
                }
                if chassis.spiderDrive != nil {
                    Button("Снять паучий привод") {
                        chassis.spiderDrive = nil
                        saveMessage = nil
                    }
                    .accessibilityIdentifier("workshopSpiderDrive-remove")
                }
            } label: {
                HStack(spacing: 8) {
                    DriveBadge(title: "Паучий привод", unit: chassis.spiderDrive == .back ? .spiderBack : .spiderLegs,
                               robot: robot, chassis: chassis, gear: rig)
                        .foregroundStyle(IskraStyle.spiderDrive)
                    Spacer(minLength: 4)
                    if let mount = chassis.spiderDrive {
                        Text(mount.title.gameLocalized)
                            .font(.caption)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("workshopSpiderDrive")
            if let mount = chassis.spiderDrive {
                Text(mount.detail.gameLocalized)
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
    }

    private var weaponInspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selected {
                mountEditor(selected)
            } else {
                Text("Крепления")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                mountList
            }
        }
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mountList: some View {
        let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 290 : 146), spacing: 7)]
        return LazyVGrid(columns: columns, spacing: 7) {
            ForEach(MountSlot.allCases, id: \.self) { slot in
                Button {
                    chooseSlot(slot)
                } label: {
                    mountLabel(slot)
                }
                .buttonStyle(PanelAction())
                .accessibilityAddTraits(selected == slot ? .isSelected : [])
                .accessibilityIdentifier("slot-\(slot.rawValue)")
            }
        }
    }

    private func mountLabel(_ slot: MountSlot) -> some View {
        let weapon = draft[slot]
        return HStack(spacing: 7) {
            if let weapon {
                WeaponThumbnail(name: weapon.workshopModel, size: 31, rarity: weapon.variantDefinition?.rarity)
            } else {
                Image(systemName: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.cyan)
                    .frame(width: 31, height: 31)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(slot.title.gameLocalized)
                    .font(.caption.weight(.semibold))
                Text((weapon?.displayName ?? "Свободно").gameLocalized)
                    .font(.caption2)
                    .foregroundStyle(IskraStyle.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func mountEditor(_ slot: MountSlot) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                Button {
                    selected = nil
                    preview = nil
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(IconAction())
                .keyboardShortcut(.escape, modifiers: [])
                .accessibilityLabel("Все крепления")
                .accessibilityIdentifier("showMounts")
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.title.gameLocalized)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($mountFocus, equals: slot)
                    Text((draft[slot]?.displayName ?? "Свободно").gameLocalized)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                }
                Spacer(minLength: 0)
                if draft[slot] != nil {
                    Button {
                        guard draft[slot] != nil else { return }
                        var edited = draft
                        _ = edited.remove(at: slot)
                        draft = edited
                        preview = nil
                        saveMessage = nil
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Снять орудие")
                }
            }

            if dynamicTypeSize.isAccessibilitySize {
                DisclosureGroup("Все крепления") { mountList.padding(.top, 6) }
            }

            if let installed = draft[slot], preview == nil {
                mountActions(installed)
            }
            donorWeapons(for: slot)

            if let preview, rig != draft {
                installPreview(preview)
            }

            if let fitted = rig[slot], let practice = WorkshopModulePractice(robot: robot, weapon: fitted) {
                WorkshopModulePracticeButton(practice: practice, moduleName: fitted.displayName, launch: launchModulePractice)
                    .accessibilityIdentifier("launchWeaponModulePractice")
            }

            Text("Совместимые орудия")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityAddTraits(.isHeader)
            let compatible = WeaponID.allCases.filter { $0.canMount(in: slot) }
            if dynamicTypeSize.isAccessibilitySize {
                ForEach(compatible) { fitButton($0, slot: slot) }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        ForEach(compatible) { fitButton($0, slot: slot).frame(width: 132) }
                    }
                }
                .scrollIndicators(.visible)
            }

            if let weapon = preview ?? draft[slot] {
                WeaponStagePicker(selection: weapon) { tryOn($0) }
            }
        }
        .accessibilityAction(.escape) {
            selected = nil
            preview = nil
        }
        .onChange(of: slot, initial: true) { _, value in mountFocus = value }
    }

    private func tryOn(_ next: EquippedWeapon?) {
        guard next != preview else { return }
        previewBase = rig
        preview = next
    }

    @ViewBuilder
    private func mountActions(_ installed: EquippedWeapon) -> some View {
        let moves = draft.compatibleMoves(from: installed.slot)
        let empty = moves.filter { draft[$0] == nil }
        if !moves.isEmpty {
            let layout = dynamicTypeSize >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if !empty.isEmpty {
                    Menu {
                        ForEach(empty, id: \.self) { target in
                            Button(target.title.gameLocalized) {
                                guard draft[target] == nil, draft[installed.slot] == installed,
                                      let twin = installed.remounted(in: target) else { return }
                                chooseSlot(target)
                                tryOn(twin)
                            }
                            .accessibilityIdentifier("workshopCopyTo-\(target.rawValue)")
                        }
                    } label: {
                        Label("Копировать", systemImage: "plus.square.on.square")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityValue(installed.displayName.gameLocalized)
                    .accessibilityHint("Примерить такое же орудие на свободном креплении")
                    .accessibilityIdentifier("workshopCopyWeapon")
                }
                Menu {
                    ForEach(moves, id: \.self) { target in
                        Button {
                            var updated = draft
                            if updated.move(from: installed.slot, to: target) {
                                draft = updated
                                chooseSlot(target)
                                saveMessage = nil
                            }
                        } label: {
                            Label(target.title.gameLocalized, systemImage: draft[target] == nil ? "arrow.right" : "arrow.left.arrow.right")
                        }
                    }
                } label: {
                    Label("Переставить", systemImage: "arrow.left.arrow.right")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityValue(installed.displayName.gameLocalized)
                .accessibilityIdentifier("workshopMoveWeapon")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(IskraStyle.cyan)
        }
    }

    private func installPreview(_ mount: EquippedWeapon) -> some View {
        let fit = draft.workshopFit(mount)
        let source = draft[mount.slot]
        let copying = source?.weapon != mount.weapon && draft[mount.weapon] != nil
        let title = if fit.displaced != nil { "Заменить орудие" }
            else if copying { "Установить копию" }
            else { "Установить на крепление" }
        return VStack(alignment: .leading, spacing: 6) {
            if let source, source.weapon == mount.weapon, source != mount {
                Text("\(moduleLabel(source)) → \(moduleLabel(mount))")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
            if let displaced = fit.displaced {
                Text("Будет снято орудие «\(displaced.displayName.gameLocalized)».")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
                    .accessibilityIdentifier("workshopDisplacedWeapon")
            }
            Button(title.gameLocalized) {
                draft = fit.loadout
                preview = nil
                saveMessage = nil
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("installWeapon")
            .accessibilityHint(fit.displaced.map { String(localized: "Снимает \($0.displayName.gameLocalized)") } ?? "")
        }
    }

    private struct DonorWeapon: Identifiable {
        let id: String
        let source: String
        let mount: EquippedWeapon
    }

    private func options(from loadout: RobotLoadout, name: String, id: String, for slot: MountSlot) -> [DonorWeapon] {
        loadout.weapons.compactMap { original in
            guard let mount = original.remounted(in: slot), mount != draft[slot] else { return nil }
            let repeated = loadout.singleMount(of: original.weapon) == nil
            let key = original.slot == slot ? id : "\(id)-\(mount.weapon.rawValue)"
            let suffix = repeated ? "-" + original.slot.rawValue : ""
            let label = repeated ? name + " · " + original.slot.title.gameLocalized : name
            return DonorWeapon(id: key + suffix, source: label, mount: mount)
        }
    }

    private func moduleLabel(_ mount: EquippedWeapon) -> String {
        let edition = mount.variantDefinition.map { " · \($0.name.gameLocalized)" } ?? ""
        return mount.displayName.gameLocalized + " · " + String(localized: "Уровень \(mount.level)") + edition
    }

    private func donorButton(_ option: DonorWeapon) -> some View {
        Button("\(option.source) · \(moduleLabel(option.mount))") {
            tryOn(option.mount)
        }
        .accessibilityIdentifier(option.id)
    }

    @ViewBuilder
    private func donorWeapons(for slot: MountSlot) -> some View {
        let ready = WorkshopReadyBuild.catalog.flatMap { build in
            options(from: build.blueprint.loadout, name: build.blueprint.name,
                    id: "weapon-ready-part-\(build.id.rawValue)", for: slot)
        }
        let saved = profile.savedWorkshopBuilds.flatMap { build in
            options(from: build.loadout, name: build.name, id: "weapon-saved-part-\(build.id)", for: slot)
        }
        let last = profile.workshopBlueprint.map {
            options(from: $0, name: "Последний чертёж", id: "weapon-saved-draft", for: slot)
        } ?? []
        if !ready.isEmpty || !saved.isEmpty || !last.isEmpty {
            Menu {
                ForEach(ready) { donorButton($0) }
                if !saved.isEmpty || !last.isEmpty {
                    Section("Мои чертежи") {
                        ForEach(last) { donorButton($0) }
                        ForEach(saved) { donorButton($0) }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Label("Орудие из сборки", systemImage: "square.grid.2x2")
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(PanelAction())
            .accessibilityHint("Примеряет орудие на этом креплении")
            .accessibilityIdentifier("weapon-ready-parts")
        }
    }

    private func fitButton(_ id: WeaponID, slot: MountSlot) -> some View {
        let existing = draft[slot]?.weapon == id ? draft[slot] : draft[id]
        let icon = existing?.workshopModel ?? id.iconName(stage: 1)
        let fitted = preview?.weapon == id
        let state = fitted ? "Примерка" : (existing?.slot == slot ? "Установлено" : existing == nil ? nil : "Копия")
        return Button {
            tryOn(EquippedWeapon(weapon: id, slot: slot, level: existing?.level ?? 1,
                                 evolution: existing?.evolution, variant: existing?.variant))
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                WeaponThumbnail(name: icon, size: 35, rarity: existing?.variantDefinition?.rarity)
                Text(id.displayName.gameLocalized)
                    .font(.caption.weight(.semibold))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                if let state {
                    Text(state.gameLocalized)
                        .font(.caption2)
                        .foregroundStyle(fitted ? IskraStyle.cyan : IskraStyle.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        }
        .buttonStyle(PanelAction())
        .accessibilityAddTraits(fitted ? .isSelected : [])
        .accessibilityIdentifier("fit-\(id.rawValue)")
    }

    private var actionDock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let saveMessage {
                Text(saveMessage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(profile.isSavingAvailable ? IskraStyle.cyan : IskraStyle.gold)
                    .accessibilityIdentifier("blueprintStatus")
            }
            if showsFittingPreview {
                Text("В чертёж попадут установленные детали")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("workshopSaveScope")
            }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Button(showsFittingPreview ? "Испытать примерку" : "Испытать сборку") {
                    launch(robot, practiceLoadout, fittedChassis)
                }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("launchPractice")
                HStack(spacing: 8) {
                    Button { showsArenas = true } label: { Image(systemName: "map") }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Арены полигона")
                        .accessibilityIdentifier("openWorkshopArenas")
                        .accessibilityFocused($arenaButtonFocused)
                    Button {
                        saveMessage = profile.saveBlueprint(draft, chassis: chassis, robot: robot) ? "Чертёж сохранён" : "Чертёж не удалось сохранить"
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .buttonStyle(IconAction())
                    .accessibilityLabel(showsFittingPreview ? "Сохранить установленные детали" : "Сохранить чертёж")
                    .accessibilityIdentifier("saveBlueprint")
                    .disabled(hasSavedDraft)
                    .opacity(hasSavedDraft ? 0.58 : 1)
                }
            }
        }
    }

    private func finishArenaSelection() {
        guard let arena = pendingArena else {
            arenaButtonFocused = true
            return
        }
        pendingArena = nil
        launchArena(arena)
    }

    private func chooseSlot(_ slot: MountSlot) {
        if selected != slot { preview = nil }
        selected = slot
    }
}

struct WorkshopModulePracticeButton: View {
    let practice: WorkshopModulePractice
    let moduleName: String
    let launch: (WorkshopModulePractice) -> Void

    var body: some View {
        Button { launch(practice) } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IskraStyle.cyan)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Испытать модуль").font(.subheadline.weight(.semibold))
                    Text("\(moduleName) · \(practice.scenario.displayName)")
                        .font(.caption)
                        .foregroundStyle(IskraStyle.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityHint("Запускает короткий бой с выбранным модулем. Примерка останется в конструкторе.")
    }
}

@MainActor
// Isolate the demo clock from the gallery grid. A robot change cancels
// the previous stroke. Only the single full-size mesh ever runs a clock.
private struct WorkshopShowcaseModel: View {
    let choice: WorkshopShowcase
    let motion: GameMotionPreference
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var heading = 7
    @State private var replay = 0
    @State private var turned = false
    @State private var sampleOwner: UUID?
    @State private var sampleTime: Double?
    @State private var lit: UUID?

    private struct Playback: Equatable {
        let selection: UUID
        let replay: Int
        let active: Bool
    }

    var body: some View {
        let build = choice.blueprint
        let reduced = motion.reducesMotion(system: systemReducesMotion) || voiceOver
        let play = Playback(selection: build.id, replay: replay,
                            active: !turned && !reduced && scenePhase == .active)
        let movingSample: Double? = play.active ? (sampleOwner == build.id ? sampleTime : 0) : nil
        let time: Double? = reduced ? (lit == build.id ? 1.08 : nil) : movingSample
        let sample = time.map {
            WorkshopModuleSample(subject: .reactor, time: $0, reduceMotion: reduced,
                                 fullRack: build.loadout, assembling: true)
        }
        WorkshopAssemblySurface(robot: build.robot, chassis: build.chassis, loadout: build.loadout,
                                heading: heading, fitsAllHeadings: true, moduleSample: sample) { _, _ in EmptyView() }
            .accessibilityLabel("Модель «\(build.name.gameLocalized)»")
            .accessibilityIdentifier("readyBuildModel")
            .overlay(alignment: .topTrailing) {
                Button {
                    turned = true
                    heading = (heading + 1) % 8
                } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Повернуть робота")
                    .accessibilityIdentifier("rotateReadyBuild")
                    .padding(8)
            }
            .overlay(alignment: .topLeading) {
                Button {
                    if reduced { lit = lit == build.id ? nil : build.id }
                    else {
                        turned = false
                        replay += 1
                    }
                } label: {
                    Image(systemName: reduced ? (lit == build.id ? "lightbulb.fill" : "lightbulb") : "play.fill")
                }
                .buttonStyle(IconAction())
                .accessibilityLabel(reduced && lit == build.id ? Text("Выключить реактор") : Text("Запустить реактор"))
                .accessibilityIdentifier("igniteReadyFrame")
                .padding(8)
            }
            .onChange(of: build.id) { _, _ in
                turned = false
                lit = nil
            }
            .task(id: play) {
                sampleTime = nil
                sampleOwner = play.selection
                guard play.active else { return }
                let start = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    if elapsed >= RigAssembly.unveiling + ReactorMotion.cycle + WorkshopModuleSample.onset {
                        sampleTime = nil
                        return
                    }
                    sampleTime = elapsed
                    do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                }
            }
    }
}

struct WorkshopReadyBuildGallery: View {
    @Binding var selection: WorkshopShowcase.ID
    @Binding var showsBastionSnakeVariant: Bool
    @Binding var showsFullFrame: Bool
    let hasUnsavedDraft: Bool
    let motion: GameMotionPreference
    let open: (WorkshopShowcase) -> Void
    let launch: (WorkshopShowcase) -> Void

    @State private var lastKit: WorkshopShowcase.ID = .kit(.tank)
    @State private var lastFrame: WorkshopShowcase.ID = .frame(nil)
    @State private var confirmsReplacement = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var choices: [WorkshopShowcase] {
        guard selection.isFrame else { return WorkshopShowcase.kits }
        return showsFullFrame ? WorkshopShowcase.loadedFrames : WorkshopShowcase.frames
    }

    private var selected: WorkshopShowcase {
        if selection == .kit(.tank) && showsBastionSnakeVariant { return .bastionSnake }
        return choices.first { $0.id == selection } ?? choices[0]
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Готовые сборки")
                            .font(.title2.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 4)
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .buttonStyle(IconAction())
                            .accessibilityLabel("Закрыть")
                            .accessibilityIdentifier("closeWorkshopReadyBuilds")
                    }
                    linePicker
                    buildPicker
                    if selection.isFrame {
                        Toggle("Все 6 креплений", isOn: $showsFullFrame)
                            .font(.subheadline.weight(.semibold))
                            .tint(IskraStyle.cyan)
                            .frame(minHeight: 44)
                            .accessibilityHint("По два огнемёта и ракетницы, нанорой и сейсмомины")
                            .accessibilityIdentifier("fullFrameRack")
                    } else if selection == .kit(.tank) {
                        Toggle("Бастион с хвостом", isOn: $showsBastionSnakeVariant)
                            .font(.subheadline.weight(.semibold))
                            .tint(IskraStyle.cyan)
                            .accessibilityIdentifier("bastionSnakeVariant")
                    }
                    WorkshopShowcaseModel(choice: selected, motion: motion)
                        .frame(height: min(390, max(210, proxy.size.height * (selection.isFrame ? 0.36 : 0.41))))
                    buildDetails
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .background(IskraStyle.background)
            }
        }
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background.ignoresSafeArea())
        .accessibilityAction(.escape) { dismiss() }
        .confirmationDialog("Заменить текущий черновик?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
            Button("Открыть сборку", role: .destructive) { open(selected) }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var linePicker: some View {
        let showsFrames = Binding<Bool>(
            get: { selection.isFrame },
            set: { frames in
                guard frames != selection.isFrame else { return }
                if frames {
                    lastKit = selection
                    selection = lastFrame
                } else {
                    lastFrame = selection
                    selection = lastKit
                }
            }
        )
        return Picker("Тип сборки", selection: showsFrames) {
            Text("Комплекты").tag(false)
            Text("Корпуса").tag(true)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("workshopSeries")
    }

    private var buildPicker: some View {
        let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 175 : 100), spacing: 6)]
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(choices) { build in
                let active = build.id == selection
                let layout = selection.isFrame ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
                Button {
                    selection = build.id
                } label: {
                    layout {
                        (ModelLibrary.shared.assembly(build.portraitKey,robot:build.blueprint.robot,
                                                    build:build.blueprint.chassis,gear:build.blueprint.loadout) ?? ModelLibrary.shared.blueprint)
                            .frame(width: selection.isFrame ? 60 : 36, height: selection.isFrame ? 48 : 39)
                            .accessibilityHidden(true)
                        Text(build.blueprint.name.gameLocalized)
                            .font((selection.isFrame ? Font.caption : Font.subheadline).weight(active ? .bold : .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, selection.isFrame ? 4 : 0)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(active ? IskraStyle.cyan.opacity(0.17) : IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(active ? IskraStyle.cyan : IskraStyle.line, lineWidth: 1)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("readyBuild-\(build.id.key)")
            }
        }
    }

    private var buildDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(selected.summary.gameLocalized)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            let weapons = selected.blueprint.loadout.weapons
            ForEach(weapons) { weapon in
                let matches = weapons.filter {
                    $0.weapon == weapon.weapon && $0.level == weapon.level &&
                    $0.evolution == weapon.evolution && $0.variant == weapon.variant
                }
                if matches.first?.slot == weapon.slot {
                    HStack(spacing: 7) {
                        WeaponThumbnail(name: weapon.workshopModel, size: 26, rarity: weapon.variantDefinition?.rarity)
                        Text(weapon.displayName.gameLocalized)
                            .font(.subheadline.weight(.semibold))
                        if matches.count > 1 {
                            Text(verbatim: "×\(matches.count)")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(IskraStyle.cyan)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Label("Полигон · \(selected.map.data.name.gameLocalized)", systemImage: "map")
                .font(.caption)
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityLabel("Полигон: \(selected.map.data.name.gameLocalized)")
        }
    }

    private var actions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button("Испытать сборку") { launch(selected) }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("launchWorkshopReadyBuild")
            Button("В конструктор") {
                if hasUnsavedDraft {
                    confirmsReplacement = true
                } else {
                    open(selected)
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityHint("Открывает копию сборки для редактирования")
            .accessibilityIdentifier("editWorkshopReadyBuild")
        }
    }
}

@MainActor
struct ArsenalView: View {
    @ObservedObject var profile: PilotProfile
    @Binding var article: ArmoryCatalogEntry?
    let launch: (RobotLoadout) -> Void

    @State private var query = ""
    @State private var filter = ArsenalFilter.all
    @State private var mounting = ArsenalMountFilter.all
    @State private var showsNotebook = false
    @AccessibilityFocusState private var notebookButtonFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var entries: [ArmoryCatalogEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return filter.entries.filter { entry in
            mounting.accepts(entry.weapon) &&
                (term.isEmpty || entry.name.localizedStandardContains(term) || entry.weapon.displayName.localizedStandardContains(term))
        }
    }

    var body: some View {
        Group {
            if let article {
                WeaponArticle(entry: article, close: { self.article = nil }, launch: launch)
                    .id(article)
            } else {
                catalogue
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
        .frame(maxWidth: 1030)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .sheet(isPresented: $showsNotebook, onDismiss: { notebookButtonFocused = true }) {
            EncounterNotebookView(profile: profile)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var catalogue: some View {
        VStack(alignment: .leading, spacing: 12) {
            let header = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 10))
            header {
                SectionTitle(title: "Коллекция", subtitle: nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { showsNotebook = true } label: { Label("Бестиарий", systemImage: "book.closed") }
                    .buttonStyle(PanelAction())
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
                    .accessibilityLabel("Бестиарий")
                    .accessibilityIdentifier("openEncounterNotebook")
                    .accessibilityFocused($notebookButtonFocused)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(IskraStyle.secondary)
                    .accessibilityHidden(true)
                TextField("Поиск орудий и эволюций", text: $query)
                    .accessibilityIdentifier("arsenalSearch")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Очистить поиск")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 8) {
                Picker("Тип", selection: $filter) {
                    ForEach(ArsenalFilter.allCases, id: \.self) { value in
                        Text(value.title).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("arsenalFilter")
                Menu {
                    Picker("Крепление", selection: $mounting) {
                        ForEach(ArsenalMountFilter.allCases, id: \.self) { value in
                            Text(value.title).tag(value)
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(mounting == .all ? IskraStyle.secondary : IskraStyle.cyan)
                        .frame(width: 44, height: 44)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                }
                .accessibilityLabel("Фильтр по креплению")
                .accessibilityValue(mounting.title)
            }

            if entries.isEmpty {
                ContentUnavailableView("Ничего не найдено", systemImage: "magnifyingglass")
            } else {
                ScrollView {
                    let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 250 : 145), spacing: 8)]
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(entries, id: \.self) { entry in
                            Button {
                                article = entry
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    WeaponThumbnail(name: entry.iconName, size: 49)
                                    Text(entry.name)
                                        .font(.subheadline.weight(.semibold))
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(PanelAction())
                            .accessibilityIdentifier("arsenal-\(entry.id)")
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }
}

private enum ArsenalMountFilter: CaseIterable {
    case all, arms, shoulders, back, chest

    var title: String {
        switch self {
        case .all: "Все крепления"
        case .arms: "Руки"
        case .shoulders: "Плечи"
        case .back: "Спина"
        case .chest: "Грудь"
        }
    }

    func accepts(_ weapon: WeaponID) -> Bool {
        switch self {
        case .all: true
        case .arms: weapon.canMount(in: .armL) || weapon.canMount(in: .armR)
        case .shoulders: weapon.canMount(in: .shL) || weapon.canMount(in: .shR)
        case .back: weapon.canMount(in: .back)
        case .chest: weapon.canMount(in: .chest)
        }
    }
}

struct ArmoryCatalogEntry: Hashable {
    let weapon: WeaponID
    var evolution: EvolutionID?

    var id: String { evolution?.rawValue ?? weapon.rawValue }
    var name: String { evolution?.displayName ?? weapon.displayName }
    var iconName: String { weapon.iconName(stage: evolution == nil ? 1 : 4, evolution: evolution) }
}

private enum ArsenalFilter: CaseIterable {
    case all, weapons, evolutions

    var title: String {
        switch self {
        case .all: "Все"
        case .weapons: "Орудия"
        case .evolutions: "Эволюции"
        }
    }

    var entries: [ArmoryCatalogEntry] {
        let weapons = WeaponID.allCases.map { ArmoryCatalogEntry(weapon: $0) }
        let evolutions = WeaponID.allCases.flatMap { weapon in
            weapon.evolutions.map { ArmoryCatalogEntry(weapon: weapon, evolution: $0) }
        }
        switch self {
        case .all: return weapons + evolutions
        case .weapons: return weapons
        case .evolutions: return evolutions
        }
    }
}

@MainActor
private struct WeaponArticle: View {
    let entry: ArmoryCatalogEntry
    let close: () -> Void
    let launch: (RobotLoadout) -> Void
    @State private var preview: EquippedWeapon?
    @State private var showMounts = false
    @State private var showEvolution = false
    @State private var showRanks = false

    private var equipped: EquippedWeapon? {
        guard let slot = entry.weapon.preferredSlots.first else { return nil }
        return preview ?? EquippedWeapon(weapon: entry.weapon, slot: slot,
                                        level: entry.evolution == nil ? 1 : Armory.operationLevelLimit,
                                        evolution: entry.evolution)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Button(action: close) { Image(systemName: "chevron.left") }
                    .buttonStyle(IconAction())
                    .keyboardShortcut(.escape, modifiers: [])
                    .accessibilityLabel("В коллекцию")
                SectionTitle(title: entry.name, subtitle: nil)
            }
            if let equipped {
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        WeaponThumbnail(name: equipped.workshopModel, size: 92, rarity: equipped.variantDefinition?.rarity)
                            .frame(maxWidth: .infinity)
                            .padding(12)
                            .background { BlueprintGrid() }
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        Text(equipped.summary)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                        WeaponStagePicker(selection: equipped) { preview = $0 }

                        DisclosureGroup("Крепления", isExpanded: $showMounts) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(entry.weapon.preferredSlots.map(\.displayName).joined(separator: " · "))
                                Text(entry.weapon.definition.mountDescription)
                            }
                            .font(.subheadline)
                            .foregroundStyle(IskraStyle.secondary)
                            .padding(.top, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))

                        DisclosureGroup("Рецепт эволюции", isExpanded: $showEvolution) {
                            VStack(alignment: .leading, spacing: 7) {
                                Text("Орудие уровня \(Armory.campaignLevelLimit)")
                                Text("Катализатор \(Armory.catalystRank)-го ранга")
                                Text(entry.weapon.catalysts(campaign: true).map(\.displayName).joined(separator: " / "))
                                    .foregroundStyle(IskraStyle.cyan)
                            }
                            .font(.subheadline)
                            .foregroundStyle(IskraStyle.secondary)
                            .padding(.top, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))

                        DisclosureGroup("Уровни", isExpanded: $showRanks) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(entry.weapon.definition.levels, id: \.level) { level in
                                    Text("\(level.level). \(level.summary)")
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(IskraStyle.secondary)
                            .padding(.top, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .padding(.bottom, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                Button("Испытать на полигоне") {
                    if let loadout = RobotLoadout(weapons: [equipped]) { launch(loadout) }
                }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("tryCatalogWeapon")
                .padding(.bottom, 8)
            }
        }
        .accessibilityAction(.escape, close)
    }
}

@MainActor
private struct WeaponStagePicker: View {
    let selection: EquippedWeapon
    let choose: (EquippedWeapon) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showVariants = false

    private var stages: [EquippedWeapon] {
        Armory.workshopPreviewLevels.enumerated().compactMap { index, level in
            let stage = index + 1
            if selection.stage == stage { return selection }
            if stage != 4 { return fitted(level: level) }
            guard let evolution = selection.weapon.evolutions.first else { return nil }
            return fitted(level: level, evolution: evolution)
        }
    }

    private var modelNote: String? {
        selection.evolution?.definition.modelDescription ??
            selection.weapon.definition.stages.dropFirst(selection.stage - 1).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 100 : 63), spacing: 6)]
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(stages, id: \.stage) { stage in
                    let selected = stage.stage == selection.stage
                    Button {
                        choose(stage)
                    } label: {
                        VStack(spacing: 3) {
                            WeaponThumbnail(name: stage.workshopModel, size: 39, rarity: stage.variantDefinition?.rarity)
                            Text(stageLabel(stage.stage))
                                .font(.caption.weight(.bold).monospaced())
                                .foregroundStyle(selected ? IskraStyle.cyan : IskraStyle.secondary)
                        }
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(selected ? IskraStyle.cyan.opacity(0.12) : IskraStyle.panel,
                                    in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("weapon-stage-\(stage.stage)")
                }
            }

            if let modelNote, !modelNote.isEmpty {
                Text(modelNote)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if selection.weapon == .volt, selection.evolution == nil {
                Text(selection.summary)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if selection.stage == 4 && selection.weapon.evolutions.count > 1 {
                ForEach(selection.weapon.evolutions, id: \.self) { evolution in
                    Button {
                        if let stage = fitted(level: selection.level, evolution: evolution) { choose(stage) }
                    } label: {
                        HStack(spacing: 8) {
                            WeaponThumbnail(name: selection.weapon.iconName(stage: 4, evolution: evolution), size: 31)
                            Text(evolution.displayName).font(.subheadline.weight(.semibold))
                            Spacer(minLength: 2)
                            if evolution == selection.evolution {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(IskraStyle.cyan)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityAddTraits(evolution == selection.evolution ? .isSelected : [])
                }
            }

            if !selection.weapon.variants.isEmpty {
                DisclosureGroup(selection.variantDefinition?.name ?? "Исполнения", isExpanded: $showVariants) {
                    variantList
                        .padding(.top, 8)
                }
                .padding(10)
                .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    @ViewBuilder
    private var variantList: some View {
        if let minimum = selection.weapon.definition.variantMinimumLevel, selection.level < minimum {
            Text("Доступны с \(minimum)-го уровня")
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if selection.variant != nil {
                    Button("Штатное исполнение") { chooseVariant(nil) }
                        .buttonStyle(PanelAction())
                }
                ForEach(selection.weapon.variants) { variant in
                    let isSelected = variant.id == selection.variant
                    Button {
                        chooseVariant(variant.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: 6) {
                                Text(variant.name).font(.subheadline.weight(.semibold))
                                Spacer(minLength: 4)
                                if isSelected { Image(systemName: "checkmark") }
                            }
                            Text(variant.rarity.displayName)
                                .foregroundStyle(Color(hex: variant.rarity.colorHex))
                            Text(variant.gain)
                            Text(variant.cost)
                            if let unlock = variant.unlock {
                                Text(unlock.detail)
                            }
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func chooseVariant(_ variant: String?) {
        if let variantWeapon = EquippedWeapon(weapon: selection.weapon, slot: selection.slot, level: selection.level,
                                              evolution: selection.evolution, variant: variant) {
            choose(variantWeapon)
        }
    }

    private func fitted(level: Int, evolution: EvolutionID? = nil) -> EquippedWeapon? {
        EquippedWeapon(weapon: selection.weapon, slot: selection.slot, level: level, evolution: evolution,
                       variant: level < (selection.weapon.definition.variantMinimumLevel ?? .max) ? nil : selection.variant)
    }

    private func stageLabel(_ stage: Int) -> String {
        switch stage {
        case 1: "МК-I"
        case 2: "МК-II"
        case 3: "МК-III"
        default: "МК-IV"
        }
    }
}

extension MountSlot {
    var title: String { displayName.prefix(1).uppercased() + String(displayName.dropFirst()) }
}

private struct SectionTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                heading
                if let subtitle {
                    Spacer(minLength: 8)
                    Text(subtitle)
                        .font(.subheadline.monospaced().weight(.semibold))
                        .foregroundStyle(IskraStyle.cyan)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                heading
                if let subtitle { Text(subtitle).font(.subheadline.weight(.semibold)) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var heading: some View {
        Text(title)
            .font(.title2.weight(.bold))
            .accessibilityAddTraits(.isHeader)
    }
}

extension WeaponID {
    func editionIconName(_ variant: String) -> String {
        "armory-icon-\(rawValue)-edition-\(variant)"
    }
}

extension EquippedWeapon {
    var workshopModel: String { LiveMixedHeroFit.portrait(weapon: self) }
}

struct WeaponThumbnail: View {
    let name: String
    let size: CGFloat
    var rarity: WeaponRarity? = nil

    var body: some View {
        ModelPreview.mark(name)
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                if let rarity, rarity != .standard {
                    EditionMark(rarity: rarity)
                }
            }
            .accessibilityHidden(true)
    }
}

struct EditionMark: View {
    let rarity: WeaponRarity

    var body: some View {
        let color = Color(hex: rarity.colorHex)
        if rarity == .legendary {
            Path { path in
                path.move(to: CGPoint(x: 0.5, y: 1))
                path.addLine(to: CGPoint(x: 0.5, y: 6.5))
                path.addLine(to: CGPoint(x: 7.5, y: 6.5))
                path.addLine(to: CGPoint(x: 7.5, y: 1))
            }
            .stroke(color, lineWidth: 1.5)
            .frame(width: 8, height: 8)
        } else {
            HStack(spacing: 2) {
                ForEach(0..<(rarity == .epic ? 2 : 1), id: \.self) { _ in
                    Capsule().fill(color).frame(width: 2, height: 7)
                }
            }
        }
    }
}

enum RobotHubPage: Hashable {
    case builds, collection, daily
}

@MainActor
struct RobotHub<Gallery: View>: View {
    @Binding var page: RobotHubPage
    @Binding var selection: EvolutionEntry
    let progress: PilotProgress
    let motion: GameMotionPreference
    let goal: BuildGoal?
    let selectGoal: (BuildGoal?) -> Bool
    let test: (EvolutionEntry) -> Void
    let start: (SharedSortie) -> Void
    @ViewBuilder let gallery: () -> Gallery

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var unlocked: Set<EvolutionEntry> { progress.evolutionCollection }
    private var hidden: Bool { selection.secret && !unlocked.contains(selection) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Роботы", selection: $page) {
                Text("Сборки").tag(RobotHubPage.builds)
                Text("Коллекция").tag(RobotHubPage.collection)
                Text("Сегодня").tag(RobotHubPage.daily)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("robotHubPage")
            .padding(.horizontal, 16)
            .padding(.top, 21)
            if page == .builds {
                gallery()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 9) {
                            if page == .collection {
                                Text("Коллекция").accessibilityAddTraits(.isHeader)
                                Text("\(unlocked.count)/\(EvolutionEntry.allCases.count)")
                                    .monospacedDigit().foregroundStyle(IskraStyle.cyan)
                            } else {
                                Text("Вылазка дня").accessibilityAddTraits(.isHeader)
                            }
                            Spacer(minLength: 0)
                            Button { dismiss() } label: { Image(systemName: "xmark") }
                                .buttonStyle(IconAction())
                                .accessibilityLabel("Закрыть")
                                .accessibilityIdentifier("closeRobotHub")
                        }
                        .font(.title2.weight(.bold))
                        if page == .daily {
                            TimelineView(.everyMinute) { tick in
                                DailySortiePanel(invite: .daily(at: tick.date), progress: progress,
                                                 motion: motion, start: start)
                            }
                        } else {
                            collection
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 650)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityAction(.escape) { dismiss() }
            }
        }
        .background(IskraStyle.background.ignoresSafeArea())
        .foregroundStyle(IskraStyle.ink)
    }

    private var collection: some View {
        let kit = selection.trial
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6),
                            count: dynamicTypeSize.isAccessibilitySize ? 1 : 3)
        return VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(EvolutionEntry.allCases.filter { $0.move?.family != nil }) { entry in tab(entry) }
            }
            tab(.serpent)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(EvolutionEntry.allCases.filter(\.secret)) { entry in tab(entry) }
            }
            RobotHubModel(robot: kit.robot, chassis: kit.chassis, loadout: kit.loadout, motion: motion,
                          label: hidden ? "Неизвестный гибрид" : selection.title, silhouette: hidden)
                .frame(height: 236)
            if hidden {
                Label("Секретный гибрид", systemImage: "lock")
                    .font(.headline)
                Text(selection.hint.gameLocalized)
                    .font(.subheadline)
                Text("Соедините детали в вылазке, чтобы открыть чертёж.")
                    .font(.footnote).foregroundStyle(IskraStyle.secondary)
            } else {
                Text(selection.title.gameLocalized)
                    .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text(selection.ingredients.map { $0.gameLocalized }.joined(separator: " + "))
                    .font(.callout.weight(.medium)).foregroundStyle(IskraStyle.cyan)
                Text(selection.instruction.gameLocalized)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                collectionActions
                if !unlocked.contains(selection) {
                    Text("Чтобы открыть чертёж, соберите эту форму в вылазке.")
                        .font(.footnote).foregroundStyle(IskraStyle.secondary)
                }
            }
        }
    }

    private func tab(_ entry: EvolutionEntry) -> some View {
        let found = unlocked.contains(entry)
        let active = entry == selection
        let locked = entry.secret && !found
        let index = EvolutionEntry.allCases.filter(\.secret).firstIndex(of: entry) ?? 0
        let name = locked ? String(localized: "Тайна \(index + 1)") : entry.title.gameLocalized
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { selection = entry } label: {
            HStack(spacing: 4) {
                Image(systemName: found ? "checkmark.circle.fill" : locked ? "lock.fill" : "circle")
                    .foregroundStyle(found || active ? IskraStyle.cyan : IskraStyle.secondary)
                Text(name).multilineTextAlignment(.leading)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .minimumScaleFactor(0.82)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 47)
            .background(active ? IskraStyle.cyan.opacity(0.12) : IskraStyle.panel, in: shape)
            .overlay { shape.strokeBorder(active ? IskraStyle.cyan : IskraStyle.line, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue((found ? "Открыто" : "Не открыто").gameLocalized)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("evolutionEntry-\(entry.id)")
    }

    @ViewBuilder private var collectionActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button("Испытать") { test(selection) }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("tryEvolution")
            if let target = selection.goal, target.isAvailable(achievements: progress.fieldAchievementIDs) {
                Button {
                    if selectGoal(target) { dismiss() }
                } label: {
                    if target == goal {
                        Label("Цель выбрана", systemImage: "checkmark")
                    } else {
                        Label("Выбрать цель", systemImage: "scope")
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityValue(target.name.gameLocalized)
                .accessibilityIdentifier("targetEvolution")
            }
        }
        if let target = selection.goal, !target.isAvailable(achievements: progress.fieldAchievementIDs) {
            Text(target.detail(achievements: progress.fieldAchievementIDs).gameLocalized)
                .font(.footnote).foregroundStyle(IskraStyle.gold)
        } else if selection.secret, let target = selection.goal {
            Text("Первый шаг · \(target.name.gameLocalized)")
                .font(.footnote).foregroundStyle(IskraStyle.secondary)
        }
    }
}

@MainActor
private struct DailySortiePanel: View {
    let invite: SharedSortie
    let progress: PilotProgress
    let motion: GameMotionPreference
    let start: (SharedSortie) -> Void

    var body: some View {
        // Use the real seed even for a prototype with a random starting gun.
        let setup = invite.setup.makeBattle(runID: UUID()).snapshot
        VStack(alignment: .leading, spacing: 12) {
            if let loadout = setup.loadout, let chassis = setup.chassis {
                RobotHubModel(robot: invite.robot, chassis: chassis, loadout: loadout, motion: motion,
                              label: invite.robot.data.name, silhouette: false)
                    .frame(height: 252)
            }
            Text(invite.robot.data.name.gameLocalized)
                .font(.title3.bold())
            if let goal = invite.goal {
                Label(goal.name.gameLocalized, systemImage: "scope")
                    .font(.headline).foregroundStyle(IskraStyle.cyan)
                Text(goal.detail(achievements: []).components(separatedBy: " + ").map { $0.gameLocalized }.joined(separator: " + "))
                    .font(.subheadline)
            }
            Text("Победите трёх боссов за 7 минут. У всех одинаковый старт без бонусов профиля.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if let record = progress.dailyResults.first(where: { $0.day == invite.day }) {
                DailyRecordLine(record: record)
            }
            Button("Начать вылазку") { start(invite) }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("startDailySortie")
            ShareLink(item: invite.url, subject: Text("Вызов в «Искре»")) {
                Label("Пригласить друга", systemImage: "link")
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("shareDailySortie")
            Text("Новый старт в 00:00 UTC. Здесь сохраняется личный рекорд. Лом и прогресс кампании не меняются.")
                .font(.footnote).foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DailyRecordLine: View {
    let record: DailySortieRecord
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Личный рекорд", systemImage: "flag.checkered")
                .font(.subheadline.bold()).foregroundStyle(IskraStyle.cyan)
            Text("Боссы \(record.bosses)/\(BattleConfiguration.quickSortieBosses.count) · Уничтожено \(record.kills) · \(IskraStyle.elapsed(record.seconds))")
                .font(.footnote.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

/// One native surface for the selected entry. A locked blueprint still shows its mass
/// and outline, but doesn't reveal its loadout or recipe through accessibility labels.
@MainActor
private struct RobotHubModel: View {
    let robot: RobotID
    let chassis: ChassisBuild
    let loadout: RobotLoadout
    let motion: GameMotionPreference
    let label: String
    let silhouette: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @State private var tour = HangarShowcase()
    @State private var began = Date()
    @State private var turn = 7
    @State private var automatic = true

    private var playing: Bool {
        phase == .active && !silhouette && automatic && !voiceOver && !motion.reducesMotion(system: reduced)
    }

    private func preview(time: Double, angle: Double) -> EvolutionPose? {
        guard playing, time >= 1.26, let move = chassis.evolutionMove else { return nil }
        let local = (time - 1.26).truncatingRemainder(dividingBy: 4.8)
        guard local < 1.6 else { return nil }
        return .preview(move, phase: local / 1.6, origin: .zero, heading: angle,
                        scale: ChassisGait.modelScale(robot: robot, formScale: chassis.form.scale))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !playing)) { tick in
            let time = max(0, tick.date.timeIntervalSince(began))
            // Use only the locking half of the same assembly motion as the hangar.
            let lock = playing ? (RigAssembly.arrival(at: time, quiet: false)?.phase ?? 1) : 1
            let frame = tour.frame(at: HangarShowcase.hold + HangarShowcase.change * lock)
            let angle = Double(turn) * Double.pi / 4 + (playing ? sin(time * 0.61) * 0.39 : 0)
            let stage = HangarStagePose(frame: frame, heading: angle, moving: playing,
                                        demonstration: preview(time: time, angle: angle),
                                        mechanics: playing ? .demonstration(at: time.truncatingRemainder(dividingBy: 4.8),
                                                                            time: time) : .rest)
            WorkshopAssemblySurface(robot: robot, chassis: chassis, loadout: loadout, heading: turn,
                                    serpentinePreviewTime: playing && chassis.hasBranch(.legs, .g) ? time : nil,
                                    fitsAllHeadings: true, stage: stage) { _, _ in EmptyView() }
                .colorMultiply(silhouette ? Color(red: 0.19, green: 0.33, blue: 0.42) : .white)
                .accessibilityHidden(true)
        }
        .background { BlueprintGrid().clipShape(RoundedRectangle(cornerRadius: 12)) }
        .blueprintPanel()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.gameLocalized)
        .accessibilityIdentifier("hubRobot")
        .overlay(alignment: .topTrailing) {
            if !silhouette {
                Button {
                    automatic = false
                    turn = (turn + 1) % 8
                } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Повернуть робота")
                    .padding(8)
            }
        }
        .onChange(of: label) { _, _ in
            began = Date()
            turn = 7
            automatic = true
        }
    }
}
