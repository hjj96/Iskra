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
                Label(robot.data.name, systemImage: "cpu")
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
                    Label("Привод Молота", systemImage: "gearshape")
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
                    Label("Хвост Змея", systemImage: "link")
                        .foregroundStyle(Color(uiColor: SnakeDriveArt.light))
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
                    Label("Паучий привод", systemImage: "hexagon")
                        .foregroundStyle(Color(uiColor: SpiderDriveArt.light))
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
                WeaponThumbnail(name: weapon.workshopIconName, size: 31, rarity: weapon.variantDefinition?.rarity)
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
        let icon = existing?.workshopIconName ?? id.iconName(stage: 1)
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
struct WorkshopReadyBuildGallery: View {
    @Binding var selection: ChassisFinish
    @Binding var showsBastionSnakeVariant: Bool
    let hasUnsavedDraft: Bool
    let open: (WorkshopReadyBuild) -> Void
    let launch: (WorkshopReadyBuild) -> Void

    @State private var heading = 7
    @State private var confirmsReplacement = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var selected: WorkshopReadyBuild {
        if selection == .tank && showsBastionSnakeVariant { return .bastionSnake }
        return WorkshopReadyBuild.catalog.first { $0.id == selection } ?? WorkshopReadyBuild.catalog[0]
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
                    buildPicker
                    if selection == .tank {
                        Toggle("Бастион с хвостом", isOn: $showsBastionSnakeVariant)
                            .font(.subheadline.weight(.semibold))
                            .tint(IskraStyle.cyan)
                            .accessibilityIdentifier("bastionSnakeVariant")
                    }
                    model.frame(height: min(390, max(210, proxy.size.height * 0.43)))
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

    private var buildPicker: some View {
        let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 175 : 100), spacing: 6)]
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(WorkshopReadyBuild.catalog) { build in
                let active = build.id == selection
                let accent = IskraStyle.cyan
                Button {
                    selection = build.id
                } label: {
                    HStack(spacing: 6) {
                        Group {
                            if let artwork = UIImage(named: "ready-build-thumb-\(build.id.rawValue)") {
                                Image(uiImage: artwork)
                                    .resizable()
                                    .scaledToFit()
                            } else {
                                Image("robot-\(build.blueprint.robot.rawValue)")
                                    .resizable()
                                    .scaledToFit()
                            }
                        }
                            .frame(width: 36, height: 39)
                            .accessibilityHidden(true)
                        Text(build.blueprint.name.gameLocalized)
                            .font(.subheadline.weight(active ? .bold : .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(active ? accent.opacity(0.17) : IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(active ? accent : IskraStyle.line, lineWidth: 1)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("readyBuild-\(build.id.rawValue)")
            }
        }
    }

    private var model: some View {
        let build = selected.blueprint
        return ArmoryRigModel(robot: build.robot, chassis: build.chassis, loadout: build.loadout,
                              selected: nil, showsMounts: false, fixedHeading: heading) { _ in }
            .accessibilityLabel("Модель «\(build.name.gameLocalized)»")
            .accessibilityIdentifier("readyBuildModel")
            .overlay(alignment: .topTrailing) {
                Button { heading = (heading + 1) % 8 } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Повернуть робота")
                    .padding(8)
            }
    }

    private var buildDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(selected.summary.gameLocalized)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(selected.blueprint.loadout.weapons, id: \.slot) { weapon in
                HStack(spacing: 7) {
                    WeaponThumbnail(name: weapon.workshopIconName, size: 26, rarity: weapon.variantDefinition?.rarity)
                    Text(weapon.displayName.gameLocalized)
                        .font(.subheadline.weight(.semibold))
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
                        WeaponThumbnail(name: equipped.workshopIconName, size: 92, rarity: equipped.variantDefinition?.rarity)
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
                            WeaponThumbnail(name: stage.workshopIconName, size: 39, rarity: stage.variantDefinition?.rarity)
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
    // Edition portraits depict the unlock stage. Later stages need their own silhouette.
    var workshopIconName: String {
        guard let variant, let minimum = weapon.definition.variantMinimumLevel,
              stage == Armory.stage(at: minimum) else { return iconName }
        return weapon.editionIconName(variant)
    }
}

struct WeaponThumbnail: View {
    let name: String
    let size: CGFloat
    var rarity: WeaponRarity? = nil

    var body: some View {
        Image(name)
            .resizable()
            .scaledToFit()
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
