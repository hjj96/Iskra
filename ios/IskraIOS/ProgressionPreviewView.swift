import IskraCore
import SwiftUI

@MainActor
struct ProgressionPreviewView: View {
    let target: DevelopmentPreview

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var rotation = 0
    @State private var previewOverride: DevelopmentPreview?
    @State private var comparesProfiles = false
    @State private var preferredProfile: ChassisFormPath?

    var body: some View {
        let visibleTarget = previewOverride ?? target
        let assembly = ProgressionPreviewAssembly.make(visibleTarget) { module in
            ChassisArt.canPreview(robot: .iskra, module: module)
        }
        let comparison = comparesProfiles ? ProfileComparison(visibleTarget) : nil
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(assembly?.title ?? "Примерка")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("progressionPreviewTitle")
                        .accessibilityFocused($headingFocused)
                    if let subtitle = comparison.map({ "Форма \($0.form.code)" }) ?? assembly?.subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(IskraStyle.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
                    .accessibilityIdentifier("closeProgressionPreview")
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 12)
            Divider().overlay(IskraStyle.line)

            GeometryReader { proxy in
                ScrollView {
                    if let assembly {
                        preview(assembly, target: visibleTarget, comparison: comparison,
                                height: min(440, max(220, proxy.size.height * 0.63)))
                            .padding(16)
                    } else {
                        ContentUnavailableView("Недоступная конфигурация", systemImage: "wrench.and.screwdriver")
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { headingFocused = true }
        .onChange(of: target) { _, _ in
            previewOverride = nil
            rotation = 0
            comparesProfiles = false
            preferredProfile = nil
        }
    }

    private func preview(_ assembly: ProgressionPreviewAssembly, target: DevelopmentPreview,
                         comparison: ProfileComparison?, height: CGFloat) -> some View {
        let firstHeading = ProfileComparison(self.target)?.preferredHeading ?? ArmoryRigModel.defaultHeading(for: assembly.angleSlot)
        let heading = (firstHeading + rotation) % 8
        return VStack(alignment: .leading, spacing: 10) {
            if assembly.hasModel {
                if let comparison {
                    comparedProfiles(comparison, chassis: assembly.chassis, heading: heading, height: height)
                } else {
                    model(chassis: assembly.chassis, loadout: assembly.loadout, heading: heading)
                        .frame(height: height)
                        .accessibilityIdentifier("progressionPreviewRobot")
                }
                modelControls(for: target, comparesProfiles: comparison != nil)
            } else {
                ContentUnavailableView("Модель детали недоступна", systemImage: "wrench.and.screwdriver")
            }
            formControls(for: target)
            if let stages = ModuleStages(target) { moduleControls(stages, heading: heading) }
            if comparison == nil || !assembly.hasModel, let detail = assembly.detail {
                Text(detail.gameLocalized).font(.subheadline).foregroundStyle(IskraStyle.secondary)
            }
            if let note = assembly.note {
                Text(note).font(.footnote.weight(.semibold)).foregroundStyle(IskraStyle.gold)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func model(chassis: ChassisBuild, loadout: RobotLoadout = RobotLoadout(), heading: Int) -> some View {
        ArmoryRigModel(robot: .iskra, chassis: chassis, loadout: loadout,
                       selected: nil, showsMounts: false, fixedHeading: heading) { _ in }
    }

    private func comparedProfiles(_ comparison: ProfileComparison, chassis: ChassisBuild, heading: Int, height: CGFloat) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            ForEach(ChassisFormPath.allCases, id: \.self) { path in
                let definition = comparison.family.definition
                let tint = path == .a ? IskraStyle.cyan : IskraStyle.gold
                VStack(alignment: .leading, spacing: 6) {
                    model(chassis: comparison.chassis(chassis, for: path), heading: heading)
                        .frame(height: max(150, height * 0.67))
                        .accessibilityHidden(true)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(path.rawValue).font(.caption.weight(.bold)).foregroundStyle(tint)
                        Text(definition.displayName(for: path)).font(.subheadline.weight(.semibold))
                    }
                    if let detail = definition.modelDescription(for: comparison.form, path: path) {
                        Text(detail).font(.footnote).foregroundStyle(IskraStyle.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("progressionPreviewComparison-\(path.rawValue)")
            }
        }
    }

    private func modelControls(for target: DevelopmentPreview, comparesProfiles: Bool) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { rotation = (rotation + 1) % 8 } label: {
                Label("Повернуть", systemImage: "arrow.clockwise")
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("rotateProgressionPreview")
            if ProfileComparison(target) != nil {
                Button { self.comparesProfiles.toggle() } label: {
                    Label(comparesProfiles ? "Один профиль" : "Сравнить A/B",
                          systemImage: comparesProfiles ? "rectangle" : "rectangle.split.2x1")
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("compareProgressionProfiles")
            }
        }
    }

    @ViewBuilder
    private func formControls(for target: DevelopmentPreview) -> some View {
        if case let .form(form, family?, path) = target {
            Picker("Форма корпуса", selection: Binding(get: { form }, set: { updated in
                if form != .assault { preferredProfile = path }
                let selectedPath: ChassisFormPath = updated == .assault ? .a : preferredProfile ?? path
                previewOverride = .form(updated, family: family, path: selectedPath)
            })) {
                ForEach([ChassisForm.assault, .colossus, .omega]) { stage in
                    Text(stage.code).tag(stage)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("progressionPreviewForms")
            if form.rawValue >= ChassisForm.colossus.rawValue && !comparesProfiles {
                Picker("Профиль", selection: Binding(get: { path }, set: {
                    preferredProfile = $0
                    previewOverride = .form(form, family: family, path: $0)
                })) {
                    Text("Профиль A").tag(ChassisFormPath.a)
                    Text("Профиль B").tag(ChassisFormPath.b)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("progressionPreviewProfiles")
            }
        }
    }

    private func moduleControls(_ stages: ModuleStages, heading: Int) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 6))
        let tint = Color(hex: stages.part.colorHex)
        return layout {
            ForEach(stages.ranks, id: \.self) { rank in
                if let module = ChassisModule(part: stages.part, rank: rank, branch: stages.branch) {
                    let active = rank == stages.rank
                    Button {
                        previewOverride = stages.branch.map { .branch(stages.part, $0, rank: rank) } ?? .module(stages.part, rank: rank)
                    } label: {
                        VStack(spacing: 5) {
                            ProgressionModuleArtwork(module: module, heading: heading, size: CGSize(width: 68, height: 48))
                            Text(rank == 0 ? "Основа" : "МК-\(ProgressionPreviewAssembly.rankCode(rank))")
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 65)
                        .padding(.vertical, 4)
                        .foregroundStyle(active ? tint : IskraStyle.secondary)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(active ? tint : IskraStyle.line) }
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(module.rankDefinition?.name ?? "Базовая деталь")
                    .accessibilityValue(rank == 0 ? "Базовая ступень" : "МК-\(ProgressionPreviewAssembly.rankCode(rank))")
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("progressionPreviewRank-\(rank)")
                }
            }
        }
    }

    private struct ProfileComparison {
        let form: ChassisForm
        let family: ChassisFamily

        init?(_ target: DevelopmentPreview) {
            guard case let .form(form, family?, _) = target, form.rawValue >= ChassisForm.colossus.rawValue else { return nil }
            self.form = form
            self.family = family
        }

        // Start from the quarter view that best reveals the two source trim layers.
        var preferredHeading: Int {
            switch (family, form) {
            case (.flywheel, .colossus), (.carousel, .omega), (.lancet, _), (.heron, _): 3
            case (.carousel, .colossus), (.fort, .colossus), (.forge, .omega), (.lighthouse, _), (.interceptor, .colossus): 5
            case (.interceptor, .omega), (.shuttle, .omega): 7
            default: 1
            }
        }

        func chassis(_ original: ChassisBuild, for path: ChassisFormPath) -> ChassisBuild {
            var chassis = original
            chassis.setFormAppearance(.init(family: family, profile: path))
            return chassis
        }
    }

    private struct ModuleStages {
        let part: ChassisPart
        let branch: ChassisBranchID?
        let rank: Int

        var ranks: ClosedRange<Int> {
            branch == nil ? 0 ... (ChassisBuild.branchRank - 1) : ChassisBuild.branchRank ... ChassisBuild.maxRank
        }

        init?(_ target: DevelopmentPreview) {
            switch target {
            case .module(let part, let rank):
                self.part = part
                self.branch = nil
                self.rank = rank
            case .branch(let part, let branch, let rank):
                self.part = part
                self.branch = branch
                self.rank = rank
            default:
                return nil
            }
        }
    }
}

@MainActor
struct ProgressionModuleArtwork: View {
    let module: ChassisModule
    let heading: Int
    let size: CGSize

    var body: some View {
        if let image = ChassisArt.partImage(robot: .iskra, module: module, heading: heading) {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)
        }
    }
}

struct ProgressionPreviewAssembly {
    let title: String
    let subtitle: String
    let detail: String?
    var note: String?
    var chassis: ChassisBuild = ChassisBuild().forWorkshop()
    var loadout = RobotLoadout()
    var angleSlot: MountSlot?
    var hasModel = true

    static func make(_ target: DevelopmentPreview, hasModuleArt: (ChassisModule) -> Bool) -> Self? {
        switch target {
        case .weapon(let weapon, let level):
            weaponPreview(weapon, level: level, evolution: nil, hasModuleArt: hasModuleArt)
        case .evolution(let evolution, let level):
            weaponPreview(evolution.definition.weapon, level: level, evolution: evolution, hasModuleArt: hasModuleArt)
        case .module(let part, let rank):
            chassisPreview(part, rank: rank, branch: nil, hasModuleArt: hasModuleArt)
        case .branch(let part, let branch, let rank):
            chassisPreview(part, rank: rank, branch: branch, hasModuleArt: hasModuleArt)
        case .form(let form, let family, let path):
            formPreview(form, family: family, path: path, hasModuleArt: hasModuleArt)
        }
    }

    private static func weaponPreview(_ weapon: WeaponID, level: Int, evolution: EvolutionID?,
                                      hasModuleArt: (ChassisModule) -> Bool) -> Self? {
        guard let slot = RobotLoadout().firstAvailableSlot(for: weapon),
              let mount = EquippedWeapon(weapon: weapon, slot: slot, level: level, evolution: evolution),
              let loadout = RobotLoadout(weapons: [mount]) else { return nil }
        let stage = rankCode(mount.stage)
        let detail = evolution?.definition.modelDescription ?? weapon.definition.stages[mount.stage - 1]
        var preview = Self(title: mount.displayName, subtitle: "\(slot.displayName) · МК-\(stage) · ур. \(level)",
                           detail: detail, loadout: loadout, angleSlot: slot)
        if evolution != nil {
            let part = weapon.definition.operationCatalyst
            let branches = [.a] + part.chassisDefinition.campaignBranches.map(\.id)
            if let module = branches.lazy.compactMap({ ChassisModule(part: part, rank: Armory.catalystRank, branch: $0) })
                .first(where: hasModuleArt) {
                preview.chassis.fit(module)
                if module.branch != .a {
                    preview.note = "Катализатор в примерке · \(module.chassisBranch?.name ?? part.displayName) МК-III"
                }
            }
        }
        return preview
    }

    private static func chassisPreview(_ part: ChassisPart, rank: Int, branch: ChassisBranchID?,
                                       hasModuleArt: (ChassisModule) -> Bool) -> Self? {
        guard let module = ChassisModule(part: part, rank: rank, branch: branch) else { return nil }
        let stage = rank == 0 ? "Базовая деталь" : "МК-\(rankCode(rank))"
        let detail = module.chassisBranch.map { $0.modelStages[rank - ChassisBuild.branchRank] }
            ?? part.chassisDefinition.baseModelStages[rank]
        var preview = Self(title: module.rankDefinition?.name ?? part.displayName,
                           subtitle: "\(part.displayName) · \(stage)", detail: detail,
                           angleSlot: part == .back ? .back : nil, hasModel: hasModuleArt(module))
        preview.chassis.fit(module)
        return preview
    }

    private static func formPreview(_ form: ChassisForm, family: ChassisFamily?, path: ChassisFormPath,
                                    hasModuleArt: (ChassisModule) -> Bool) -> Self {
        var chassis = ChassisBuild().forWorkshop()
        if let family, form.rawValue >= ChassisForm.assault.rawValue {
            for requirement in family.definition.requirements {
                let available = (requirement.rank...ChassisBuild.maxRank).allSatisfy { rank in
                    guard let module = ChassisModule(part: requirement.part, rank: rank, branch: requirement.branch) else { return false }
                    return hasModuleArt(module)
                }
                if available, let module = ChassisModule(part: requirement.part, rank: requirement.rank, branch: requirement.branch) {
                    chassis.fit(module)
                }
            }
        }
        chassis.setWorkshopForm(form)
        chassis.setFormAppearance(.init(family: family, profile: path))
        let appearance = chassis.resolvedFormAppearance
        let profile = form.rawValue >= ChassisForm.colossus.rawValue
            ? appearance.family?.definition.displayName(for: appearance.profile)
            : nil
        let detail = appearance.family?.definition.modelDescription(for: form, path: appearance.profile) ?? form.definition.summary
        let note: String?
        if family != nil && appearance.family == nil {
            note = "Семейства доступны с формы III."
        } else if path == .b && appearance.profile != .b {
            note = "Профиль B доступен для семейств форм IV и Ω."
        } else if let family = appearance.family, !chassis.eligibleFamilies(includeArchived: true).contains(family) {
            note = "Архивное семейство показано на доступных деталях корпуса."
        } else {
            note = nil
        }
        let subtitle = profile.map { "Форма \(form.code) · \($0)" } ?? "Форма \(form.code)"
        return Self(title: appearance.family?.displayName ?? form.displayName, subtitle: subtitle, detail: detail,
                    note: note, chassis: chassis, hasModel: chassis.modules.allSatisfy(hasModuleArt))
    }

    static func rankCode(_ rank: Int) -> String {
        [1: "I", 2: "II", 3: "III", 4: "IV", 5: "V"][rank] ?? String(rank)
    }
}
