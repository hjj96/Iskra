import Foundation
import IskraCore
import SwiftUI
import UIKit

enum WorkshopPage {
    case editor, library, comparison, abilityTrials, friendChallenge
}

@MainActor
struct WorkshopLibraryView: View {
    @ObservedObject var profile: PilotProfile
    let robot: RobotID
    let loadout: RobotLoadout
    let chassis: ChassisBuild
    let hasUnsavedDraft: Bool
    let back: () -> Void
    let compare: () -> Void
    let open: (WorkshopBlueprint) -> Void
    let openChallenge: (WorkshopFriendChallenge) -> Void
    let launchFriendBenchmark: (WorkshopBlueprint) -> Void

    @State private var naming: Naming?
    @State private var pendingOpen: WorkshopBlueprint?
    @State private var pendingRemoval: WorkshopBlueprint?
    @State private var displayedBuild: WorkshopBlueprint?
    @State private var exchange: BlueprintExchangeSheet.Mode?
    @State private var imported: BlueprintExchangeSheet.Imported?
    @State private var status: String?
    @AccessibilityFocusState private var saveCurrentFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            WorkshopPageTitle(title: "Библиотека сборок", previous: "В конструктор", action: back)
            if !profile.isSavingAvailable { TemporaryProgressNotice() }
            if let status {
                Text(status)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.secondary)
                    .accessibilityIdentifier("workshopLibraryStatus")
            }
            HStack(spacing: 8) {
                Button("Сохранить текущую") { naming = .new(id: UUID()) }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("createLibraryBuild")
                    .accessibilityFocused($saveCurrentFocused)
                Button("Сравнить", action: compare)
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("openWorkshopComparison")
                Menu {
                    Button("Вставить чертёж или вызов", systemImage: "square.and.arrow.down") { exchange = .paste }
                        .accessibilityIdentifier("importWorkshopBuild")
                    Button("Вызов другу с текущей сборкой", systemImage: "flag.checkered") {
                        if let build = WorkshopBlueprint(name: "Текущая сборка", robot: robot, loadout: loadout, chassis: chassis) {
                            launchFriendBenchmark(build)
                        }
                    }
                    Button("Поделиться текущей сборкой", systemImage: "square.and.arrow.up") {
                        share(robot: robot, loadout: loadout, chassis: chassis)
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 44, height: 44)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                }
                .accessibilityLabel("Обмен чертежами")
                .accessibilityIdentifier("exchangeWorkshopBuilds")
            }

            if profile.savedWorkshopBuilds.isEmpty && profile.lastCombatBuild == nil {
                ContentUnavailableView("Нет сохранённых сборок", systemImage: "books.vertical")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if let latest = profile.lastCombatBuild { lastCombatRow(latest) }
                        ForEach(profile.savedWorkshopBuilds) { blueprint in
                            row(blueprint)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .sheet(item: $naming) { edit in
            WorkshopBuildNameSheet(title: edit.title, initial: edit.name) { name in
                save(name: name, edit: edit)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $displayedBuild) { WorkshopBuildPreview(build: $0) }
        .sheet(item: $exchange, onDismiss: openImportedExchange) { mode in
            BlueprintExchangeSheet(mode: mode) { imported = $0 }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Заменить текущий черновик?", isPresented: isOpening, presenting: pendingOpen) { build in
            Button("Загрузить") {
                pendingOpen = nil
                open(build)
            }
            Button("Отмена", role: .cancel) { pendingOpen = nil }
        } message: { build in
            Text(build.name)
        }
        .alert("Удалить сборку?", isPresented: isRemoving, presenting: pendingRemoval) { build in
            Button("Удалить", role: .destructive) {
                let removed = profile.removeWorkshopBuild(id: build.id)
                status = removed ? "Сборка удалена" : "Сборку не удалось удалить"
                pendingRemoval = nil
                // The confirmed row no longer exists; use a stable sibling, even for an empty library.
                if removed { saveCurrentFocused = true }
            }
            Button("Отмена", role: .cancel) { pendingRemoval = nil }
        } message: { build in
            Text(build.name)
        }
    }

    private var isOpening: Binding<Bool> {
        Binding(get: { pendingOpen != nil }, set: { if !$0 { pendingOpen = nil } })
    }

    private var isRemoving: Binding<Bool> {
        Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
    }

    private func lastCombatRow(_ latest: LastCombatBuild) -> some View {
        HStack(spacing: 7) {
            Button {
                displayedBuild = latest.named(latest.suggestedName)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(IskraStyle.cyan)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Последняя вылазка").font(.subheadline.weight(.semibold))
                        Text("\(latest.robot.data.name.gameLocalized) · \(latest.location.displayName.gameLocalized)")
                            .font(.footnote)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(IskraStyle.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityHint("Осмотреть сборку")
            .accessibilityIdentifier("lastCombatBuildPreview")

            Button {
                if let blueprint = latest.named(latest.suggestedName) { loadBuild(blueprint) }
            } label: { Image(systemName: "square.and.arrow.down") }
            .buttonStyle(IconAction())
            .accessibilityLabel("Загрузить последнюю сборку в конструктор")
            .accessibilityIdentifier("loadLastCombatBuild")
        }
    }

    private func loadBuild(_ blueprint: WorkshopBlueprint) {
        if hasUnsavedDraft, blueprint.robot != robot || blueprint.loadout != loadout || blueprint.chassis != chassis {
            pendingOpen = blueprint
        } else {
            open(blueprint)
        }
    }

    private func row(_ blueprint: WorkshopBlueprint) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Button(action: { loadBuild(blueprint) }) {
                WorkshopBuildSummary(build: blueprint)
            }
            .buttonStyle(PanelAction())
            .accessibilityHint("Загрузить в конструктор")
            .accessibilityIdentifier("library-build-\(blueprint.id.uuidString)")

            Menu {
                Button("Осмотреть", systemImage: "viewfinder") { displayedBuild = blueprint }
                Button("Поделиться", systemImage: "square.and.arrow.up") {
                    share(robot: blueprint.robot, loadout: blueprint.loadout, chassis: blueprint.chassis)
                }
                Button("Вызов другу", systemImage: "flag.checkered") { launchFriendBenchmark(blueprint) }
                Button("Переименовать", systemImage: "pencil") { naming = .rename(blueprint) }
                Button(role: .destructive) { pendingRemoval = blueprint } label: { Label("Удалить", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(IskraStyle.ink)
                    .frame(width: 44, height: 44)
                    .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Действия для сборки \(blueprint.name)")
        }
    }

    private func save(name: String, edit: Naming) -> Bool {
        let source = edit.build.flatMap { stored in profile.savedWorkshopBuilds.first { $0.id == stored.id } }
        if edit.build != nil && source == nil { return false }
        guard let fitted = WorkshopBlueprint(id: edit.id, name: name, robot: source?.robot ?? robot, loadout: source?.loadout ?? loadout,
                                              chassis: source?.chassis ?? chassis),
              profile.saveWorkshopBuild(fitted) else { return false }
        status = edit.build == nil ? "Сборка сохранена" : "Сборка переименована"
        return true
    }

    private func share(robot: RobotID, loadout: RobotLoadout, chassis: ChassisBuild) {
        do {
            let code = try WorkshopBlueprintExchange.code(robot: robot, loadout: loadout, chassis: chassis)
            exchange = .share(code)
        } catch {
            status = "Не удалось подготовить код сборки"
        }
    }

    private func openImportedExchange() {
        guard let imported else { return }
        self.imported = nil
        switch imported {
        case .build(let blueprint): loadBuild(blueprint)
        case .challenge(let challenge): openChallenge(challenge)
        }
    }

    private enum Naming: Identifiable {
        case new(id: UUID)
        case rename(WorkshopBlueprint)

        var id: UUID {
            switch self {
            case .new(let id): id
            case .rename(let build): build.id
            }
        }

        var build: WorkshopBlueprint? {
            if case .rename(let build) = self { return build }
            return nil
        }

        var title: String { build == nil ? "Новая сборка" : "Переименовать сборку" }
        var name: String { build?.name ?? "" }
    }
}

private struct BlueprintExchangeSheet: View {
    enum Imported {
        case build(WorkshopBlueprint), challenge(WorkshopFriendChallenge)
    }

    enum Mode: Identifiable {
        case paste, share(String)

        var id: String {
            switch self {
            case .paste: "paste"
            case .share: "share"
            }
        }

        var title: String {
            switch self {
            case .paste: "Открыть чертёж или вызов"
            case .share: "Поделиться сборкой"
            }
        }
    }

    let mode: Mode
    let open: (Imported) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(mode.title.gameLocalized).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Закрыть")
                }
                switch mode {
                case .paste:
                    Text("Вставьте ссылку, код сборки или вызов друга.")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                    TextEditor(text: $input)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 90)
                        .padding(6)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityLabel("Ссылка, код сборки или вызов")
                        .accessibilityIdentifier("workshopBlueprintCode")
                        .onChange(of: input) { _, _ in error = nil }
                    if let error {
                        Text(error).font(.footnote.weight(.semibold)).foregroundStyle(IskraStyle.gold)
                            .accessibilityIdentifier("workshopBlueprintError")
                    }
                    Button((WorkshopFriendChallenge.recognizes(input) ? "Открыть вызов" : "Открыть в конструкторе").gameLocalized,
                           action: importCode)
                        .buttonStyle(PrimaryAction())
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("openImportedWorkshopBuild")
                case .share(let code):
                    Text("Код открывается в конструкторе на iOS и в браузере.")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                    Button((copied ? "Код скопирован" : "Скопировать код").gameLocalized) {
                        UIPasteboard.general.string = code
                        copied = true
                    }
                    .buttonStyle(PrimaryAction())
                    ShareLink(item: code, subject: Text("Чертёж из «Искры»"))
                        .buttonStyle(PanelAction())
                }
            }
            .padding(18)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
    }

    private func importCode() {
        do {
            if WorkshopFriendChallenge.recognizes(input) {
                open(.challenge(try WorkshopFriendChallenge.decode(input)))
            } else {
                open(.build(try WorkshopBlueprintExchange.decode(input)))
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

@MainActor
struct WorkshopComparisonView: View {
    @ObservedObject var profile: PilotProfile
    @Binding var comparison: WorkshopComparison
    let robot: RobotID
    let loadout: RobotLoadout
    let chassis: ChassisBuild
    let back: () -> Void
    let launch: (WorkshopComparisonRun) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var displayedBuild: WorkshopBlueprint?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WorkshopPageTitle(title: "Сравнение сборок", previous: "В библиотеку", action: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    scenarioPicker
                    let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 290 : 253), spacing: 9)]
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 9) {
                        ForEach(WorkshopComparisonSide.allCases, id: \.self) { side in
                            sideCard(side)
                        }
                    }
                    if comparison.result(.a) != nil || comparison.result(.b) != nil {
                        results
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .sheet(item: $displayedBuild) { WorkshopBuildPreview(build: $0) }
    }

    private var scenarioPicker: some View {
        let scenario = comparison.scenario
        return VStack(alignment: .leading, spacing: 6) {
            Picker("Сценарий", selection: $comparison.scenario) {
                ForEach(WorkshopPracticeScenario.allCases) { option in
                    Text(option.displayName.gameLocalized).tag(option)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("comparisonScenario")
            Text("\(scenario.map.data.name.gameLocalized) · \(Int(scenario.duration)) с")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IskraStyle.ink)
            Text(scenario.summary.gameLocalized)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
            if scenario.duelBoss != nil,
               WorkshopComparisonSide.allCases.contains(where: { comparison.run($0)?.build.loadout.weapons.isEmpty == true }) {
                Text("Сборка без орудий получит бластер МК-I на время дуэли.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(IskraStyle.gold)
            }
            Text("Сид \(String(scenario.seed, radix: 16, uppercase: true))")
                .font(.caption.monospaced().weight(.medium))
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityIdentifier("comparisonSeed")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    private func sideCard(_ side: WorkshopComparisonSide) -> some View {
        let run = comparison.run(side)
        let last = profile.lastCombatBuild
        let actions = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 5))
            : AnyLayout(HStackLayout(spacing: 5))
        return VStack(alignment: .leading, spacing: 7) {
            Text("Сборка \(side.rawValue)")
                .font(.headline.weight(.bold))
                .foregroundStyle(IskraStyle.cyan)
                .accessibilityAddTraits(.isHeader)
            if let build = run?.build {
                Button { displayedBuild = build } label: { WorkshopBuildSummary(build: build) }
                    .buttonStyle(PanelAction())
                    .accessibilityHint("Осмотреть сборку")
                DisclosureGroup("Состав сборки") {
                    buildDetails(build)
                }
            }
            actions {
                Button("Текущая") {
                    if let build = WorkshopBlueprint(name: "Текущий черновик", robot: robot, loadout: loadout, chassis: chassis) {
                        comparison.select(build, for: side)
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityLabel("Взять текущую сборку для \(side.rawValue)")
                .accessibilityIdentifier("captureComparison-\(side.rawValue)")
                Menu {
                    if let last {
                        Button {
                            if let blueprint = last.named(last.suggestedName) { comparison.select(blueprint, for: side) }
                        } label: {
                            Text("Последняя вылазка")
                            Text(last.location.displayName.gameLocalized)
                        }
                        .accessibilityIdentifier("captureLastComparison-\(side.rawValue)")
                    }
                    ForEach(profile.savedWorkshopBuilds) { blueprint in
                        Button {
                            comparison.select(blueprint, for: side)
                        } label: {
                            Text(blueprint.name)
                            Text("\(blueprint.robot.data.name.gameLocalized) · орудия \(blueprint.loadout.weapons.count)")
                        }
                    }
                } label: {
                    Text((last == nil ? "Из библиотеки" : "Выбрать сборку").gameLocalized)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(IskraStyle.line, lineWidth: 1))
                }
                .disabled(last == nil && profile.savedWorkshopBuilds.isEmpty)
                .accessibilityLabel("Выбрать сборку \(side.rawValue)")
                .accessibilityIdentifier("chooseComparison-\(side.rawValue)")
            }
            Button(comparison.result(side) == nil ? String(localized: "Испытать \(side.rawValue)") : String(localized: "Повторить \(side.rawValue)")) {
                if let run { launch(run) }
            }
            .buttonStyle(PrimaryAction())
            .disabled(run == nil)
            .accessibilityIdentifier("runComparison-\(side.rawValue)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(IskraStyle.line.opacity(0.27), in: RoundedRectangle(cornerRadius: 10))
    }

    private func buildDetails(_ blueprint: WorkshopBlueprint) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(blueprint.chassis.modules.filter { $0.rank > 0 }, id: \.part) { module in
                let part = (module.chassisBranch?.name ?? module.part.displayName).gameLocalized
                let name = String(localized: "\(part) · ранг \(module.rank)")
                Text(module.edition.map { name + " · " + $0.name.gameLocalized } ?? name)
            }
            ForEach(blueprint.loadout.weapons, id: \.slot) { weapon in
                let name = String(localized: "\(weapon.displayName.gameLocalized) · уровень \(weapon.level)")
                Text(weapon.variantDefinition.map { name + " · " + $0.name.gameLocalized } ?? name)
            }
        }
        .font(.caption)
        .foregroundStyle(IskraStyle.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 5)
    }

    private var results: some View {
        WorkshopTrialComparisonCard(scenario: comparison.scenario, a: comparison.result(.a), b: comparison.result(.b))
    }
}

private struct WorkshopBuildSummary: View {
    let build: WorkshopBlueprint

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(build.name)
                .font(.subheadline.weight(.bold))
                .multilineTextAlignment(.leading)
            Text("\(build.robot.data.name.gameLocalized) · \(build.chassis.form.displayName.gameLocalized) · орудия \(build.loadout.weapons.count)")
                .font(.caption)
                .foregroundStyle(IskraStyle.secondary)
                .multilineTextAlignment(.leading)
            if !build.loadout.weapons.isEmpty {
                HStack(spacing: 4) {
                    ForEach(build.loadout.weapons, id: \.slot) { weapon in
                        WeaponThumbnail(name: weapon.workshopIconName, size: 23, rarity: weapon.variantDefinition?.rarity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private struct WorkshopBuildPreview: View {
    let build: WorkshopBlueprint
    @State private var heading = 7
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                WorkshopBuildSummary(build: build)
                Spacer(minLength: 4)
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
                    .accessibilityIdentifier("closeWorkshopBuildPreview")
            }
            ArmoryRigModel(robot: build.robot, chassis: build.chassis.forWorkshop(), loadout: build.loadout,
                           selected: nil, showsMounts: false, fixedHeading: heading) { _ in }
            Button {
                heading = (heading + 1) % 8
            } label: {
                Label("Повернуть", systemImage: "arrow.clockwise")
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("rotateWorkshopBuildPreview")
        }
        .padding(16)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
    }
}

struct WorkshopPageTitle: View {
    let title: String
    let previous: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) { Image(systemName: "chevron.left") }
                .buttonStyle(IconAction())
                .keyboardShortcut(.escape, modifiers: [])
                .accessibilityLabel(previous)
            Text(title.gameLocalized)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
        }
        .accessibilityAction(.escape, action)
    }
}

struct WorkshopBuildNameSheet: View {
    let title: String
    let isSavingAvailable: Bool
    let save: (String) -> Bool
    @State private var name: String
    @State private var saveFailed = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(title: String, initial: String, isSavingAvailable: Bool = true, save: @escaping (String) -> Bool) {
        self.title = title
        self.isSavingAvailable = isSavingAvailable
        self.save = save
        self._name = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(title.gameLocalized).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }
            if !isSavingAvailable { TemporaryProgressNotice() }
            TextField("Название сборки", text: $name)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .onSubmit(commit)
                .focused($focused)
                .padding(10)
                .frame(minHeight: 44)
                .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityIdentifier("libraryBuildName")
                .disabled(!isSavingAvailable)
                .onChange(of: name) { _, value in
                    if value.count > WorkshopBlueprint.maxNameLength { name = String(value.prefix(WorkshopBlueprint.maxNameLength)) }
                    saveFailed = false
                }
            if saveFailed {
                Text("Сборку не удалось сохранить")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            Button("Сохранить", action: commit)
                .buttonStyle(PrimaryAction())
                .disabled(!isSavingAvailable || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("saveLibraryBuild")
            Spacer(minLength: 0)
        }
        .padding(18)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .onAppear { focused = isSavingAvailable }
    }

    private func commit() {
        guard isSavingAvailable, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if save(name) { dismiss() }
        else { saveFailed = true }
    }
}
