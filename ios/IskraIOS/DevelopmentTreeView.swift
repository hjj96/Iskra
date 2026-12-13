import IskraCore
import SwiftUI

@MainActor
struct DevelopmentTreeView: View {
    let progress: DevelopmentProgress
    var pilotProgress: PilotProgress? = nil
    var selectedGoal: BuildGoal? = nil
    var selectGoal: ((BuildGoal) -> Bool)? = nil
    var canSelectGoal: ((BuildGoal) -> Bool)? = nil
    var evolutionPlans: [WeaponID: EvolutionID] = [:]
    var selectEvolution: ((EvolutionID) -> Bool)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var section = Section.chassis
    @State private var part = ChassisPart.core
    @State private var branch: ChassisBranchID?
    @State private var weapon = WeaponID.blaster
    @State private var focusedEvolution: EvolutionID?
    @State private var family: ChassisFamily?
    @State private var history: [Location] = []
    @State private var preview: DevelopmentPreview?
    @State private var showsCampaign = false
    @State private var showsArchivedBranches = false
    @State private var showsArchivedFamilies = false
    @State private var chosenGoal: BuildGoal?
    @State private var chosenPlans: [WeaponID: EvolutionID] = [:]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollViewReader { reader in
                ScrollView {
                    Color.clear.frame(height: 0).id("development-top")
                    VStack(alignment: .leading, spacing: 16) {
                        switch section {
                        case .chassis:
                            if let focus = progress.nextEvolution {
                                let title = focus.remainingSteps > 0 ? "Ближайшая эволюция" : "Рецепт готов"
                                Button { jump(to: .evolution(focus.evolution)) } label: {
                                    rowLabel(title, subtitle: focus.evolution.displayName, symbol: "trophy",
                                             color: IskraStyle.gold, trailing: "arrow.up.right")
                                }
                                .buttonStyle(PanelAction())
                                .accessibilityIdentifier("developmentNextEvolution")
                            }
                            chassisPage
                        case .weapons: weaponPage
                        case .forms: formsPage
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: location) { previous, current in
                    if let anchor = current.anchor, anchor != previous.anchor {
                        reader.scrollTo(anchor, anchor: .top)
                    } else if previous.section != current.section || previous.part != current.part || previous.weapon != current.weapon {
                        reader.scrollTo("development-top", anchor: .top)
                    }
                }
            }
        }
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .sheet(item: $preview) { target in
            ProgressionPreviewView(target: target)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsCampaign) {
            if let pilotProgress {
                CampaignFieldGuideView(progress: pilotProgress, back: { showsCampaign = false })
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .accessibilityAction(.escape) { dismiss() }
        .onAppear {
            chosenGoal = selectedGoal
            chosenPlans = evolutionPlans
            titleFocused = true
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if !history.isEmpty {
                    Button(action: restorePrevious) { Image(systemName: "chevron.left") }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Назад по дереву")
                        .accessibilityIdentifier("developmentTreeBack")
                }
                Text("Дерево развития")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                    .accessibilityIdentifier("developmentTree")
                if pilotProgress != nil {
                    Button { showsCampaign = true } label: { Image(systemName: "map") }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Районы и боссы")
                        .accessibilityIdentifier("openDevelopmentCampaign")
                }
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть дерево")
                    .accessibilityIdentifier("closeDevelopmentTree")
            }
            if dynamicTypeSize.isAccessibilitySize {
                sectionPicker.pickerStyle(.menu)
            } else {
                sectionPicker.pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 21)
        .padding(.bottom, 12)
    }

    private var sectionPicker: some View {
        Picker("Раздел дерева", selection: $section) {
            ForEach(Section.allCases, id: \.self) { page in Text(page.title).tag(page) }
        }
        .tint(IskraStyle.cyan)
        .accessibilityIdentifier("developmentSections")
    }

    private var chassisPage: some View {
        let entry = ProgressionMap.part(part)
        let color = Color(hex: part.colorHex)
        return VStack(alignment: .leading, spacing: 14) {
            partPicker
            subject(part.displayName, subtitle: entry.definition.role, image: "module-icon-\(part.rawValue)", color: color)
            nodeDetail(.part(part))
            rankTrack(entry.ranks, part: part, currentRank: progress.status(for: .part(part)).currentRank, color: color) { rank in
                preview = .module(part, rank: rank)
            }
            heading("Ветки с \(mk(ChassisBuild.branchRank))")
            VStack(alignment: .leading, spacing: 7) {
                ForEach(entry.branches, id: \.branch) { item in
                    branchCard(item)
                }
            }
            if !entry.weapons.isEmpty {
                heading("Орудия модуля")
                VStack(spacing: 7) {
                    ForEach(entry.weapons, id: \.weapon) { item in weaponLink(item.weapon) }
                }
            }
            techniqueLinks(entry.techniques)
            let archived = entry.branches(includeArchived: true).filter { !$0.definition.isActive }
            if !archived.isEmpty {
                DisclosureGroup("Ветки конструктора", isExpanded: $showsArchivedBranches) {
                    ForEach(archived) { item in branchCard(item) }
                }
                .tint(IskraStyle.secondary)
            }
        }
    }

    private var partPicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            ForEach(ProgressionMap.parts, id: \.part) { entry in
                let item = entry.part
                let tint = Color(hex: item.colorHex)
                Button {
                    part = item
                    branch = nil
                } label: {
                    VStack(spacing: 4) {
                        icon("module-icon-\(item.rawValue)", size: 31)
                        Text(partLabel(item))
                            .font(.caption2.weight(.semibold))
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 55)
                    .foregroundStyle(part == item ? tint : IskraStyle.secondary)
                    .background(part == item ? tint.opacity(0.13) : IskraStyle.panel,
                                in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(part == item ? tint.opacity(0.65) : IskraStyle.line) }
                    .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.displayName)
                .accessibilityAddTraits(part == item ? .isSelected : [])
                .accessibilityIdentifier("developmentPart-\(item.rawValue)")
            }
        }
    }

    private func branchCard(_ item: ProgressionMap.Branch) -> some View {
        let definition = item.definition
        let tint = Color(hex: definition.colorHex)
        let expanded = branch == item.branch
        let node = DevelopmentNode.branch(item.part, item.branch)
        let state = progress.status(for: node)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                branch = expanded ? nil : item.branch
            } label: {
                rowLabel(definition.name, subtitle: state.state == .available ? definition.tag : state.displayStatus ?? definition.tag,
                         symbol: "arrow.triangle.branch",
                         color: tint, trailing: expanded ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(PanelAction())
            .accessibilityValue(state.detail ?? state.displayStatus ?? "")
            .accessibilityIdentifier("developmentBranch-\(item.part.rawValue)-\(item.branch.rawValue)")
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    nodeDetail(node)
                    rankTrack(definition.ranks, part: item.part, branch: item.branch, currentRank: state.currentRank, color: tint) { rank in
                        preview = .branch(item.part, item.branch, rank: rank)
                    }
                    if let goal = item.goal { goalAction(goal) }
                    if let track = item.editionTrack {
                        DisclosureGroup("Исполнения с \(mk(track.minimumRank))") {
                            ForEach(track.editions) { edition in
                                editionRow(edition.name, rarity: edition.rarity, gain: edition.gain, cost: edition.cost,
                                           unlock: edition.unlock, known: progress.knowsEdition("\(track.group)/\(edition.id)"))
                            }
                        }
                        .tint(tint)
                    }
                    techniqueLinks(item.techniques)
                    let relatedFamilies = ProgressionMap.families(includeArchived: !definition.isActive).filter { family in
                        family.requirements.contains { $0.part == item.part && $0.branch == item.branch }
                    }
                    if !relatedFamilies.isEmpty {
                        heading("Формы с этой веткой")
                        ForEach(relatedFamilies, id: \.family) { entry in
                            action(entry.family.displayName, symbol: "shippingbox", id: "developmentFamilyLink-\(entry.family.rawValue)") {
                                jump(to: .family(entry.family))
                            }
                        }
                    }
                }
                .padding(.horizontal, 7)
                .padding(.bottom, 6)
            }
        }
        .id(node)
    }

    private var weaponPage: some View {
        let entry = ProgressionMap.weapon(weapon)
        let definition = entry.definition
        let tint = Color(hex: weapon.colorHex)
        let fitted = progress.status(for: .weapon(weapon)).currentRank
        let recipe = entry.recipe(progression: progress.armoryProgression)
        let limit = progress.armoryProgression.levelLimit
        return VStack(alignment: .leading, spacing: 15) {
            weaponPicker
            subject(weapon.displayName, subtitle: definition.summary, image: weapon.iconName(stage: 1), color: tint)
            if let recipe {
                recipeCard(recipe, tint: tint)
                heading("Эволюции")
                VStack(spacing: 8) {
                    ForEach(recipe.evolutions) { evolution in evolutionCard(evolution, recipe: recipe) }
                }
            } else {
                Label("Орудие для кампании, экспедиций и конструктора.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
            }
            goalAction(entry.goal)
            weaponStages(tint: tint, maxLevel: recipe == nil ? Armory.campaignLevelLimit : limit)
            DisclosureGroup("Все уровни") {
                ForEach(entry.levels(progression: recipe == nil ? .campaign : progress.armoryProgression), id: \.level) { level in
                    stepLabel("Ур. \(level.level)", title: level.summary, detail: nil,
                              reached: (fitted ?? 0) >= level.level, color: tint)
                }
            }
            .tint(tint)
            if let track = entry.editionTrack {
                DisclosureGroup("Исполнения с ур. \(track.minimumRank)") {
                    ForEach(track.editions) { edition in
                        editionRow(edition.name, rarity: edition.rarity, gain: edition.gain, cost: edition.cost,
                                   unlock: edition.unlock, known: progress.knowsEdition("\(track.group)/\(edition.id)"))
                    }
                }
                .tint(tint)
            }
            if !entry.links.isEmpty {
                heading("Связки")
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.links) { link in
                        DisclosureGroup(link.displayName) {
                            Text(link.summary).font(.footnote).foregroundStyle(IskraStyle.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 5)
                            ForEach(link.weapons.filter { $0 != weapon }) { partner in weaponLink(partner) }
                        }
                        .tint(Color(hex: link.colorHex))
                    }
                }
            }
            techniqueLinks(entry.techniques)
            if progress.mode == .campaign || progress.mode == .reference { editionOdds }
        }
    }

    private var weaponPicker: some View {
        Menu {
            ForEach(ProgressionMap.parts, id: \.part) { entry in
                Menu(entry.part.displayName) {
                    ForEach(entry.weapons, id: \.weapon) { item in
                        Button {
                            weapon = item.weapon
                            focusedEvolution = nil
                        } label: {
                            if item.weapon == weapon { Label(item.weapon.displayName, systemImage: "checkmark") }
                            else { Text(item.weapon.displayName) }
                        }
                    }
                }
            }
        } label: {
            rowLabel("Выбрать орудие", subtitle: weapon.displayName, symbol: "scope", color: IskraStyle.cyan, trailing: "chevron.down")
        }
        .buttonStyle(PanelAction())
        .accessibilityIdentifier("developmentWeaponPicker")
    }

    private func recipeCard(_ recipe: ProgressionMap.WeaponRecipe, tint: Color) -> some View {
        let liveState = progress.status(for: .weapon(weapon))
        let catalysts = recipe.evolutions.first.map { progress.status(for: .evolution($0)).catalysts } ?? []
        return VStack(alignment: .leading, spacing: 8) {
            heading("Рецепт эволюции")
            let level = liveState.currentRank.map { "\($0) / \(recipe.weaponLevel)" } ?? String(recipe.weaponLevel)
            Label("Орудие · уровень \(level)", systemImage: "scope")
                .foregroundStyle(tint)
                .font(.subheadline.weight(.semibold))
            Text(recipe.catalysts.count > 1 ? "Один из катализаторов · \(mk(recipe.catalystRank))" : "Катализатор · \(mk(recipe.catalystRank))")
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
            ForEach(recipe.catalysts) { catalyst in
                let state = catalysts.first { $0.part == catalyst }
                Button { jump(to: .part(catalyst)) } label: {
                    HStack(spacing: 8) {
                        icon("module-icon-\(catalyst.rawValue)", size: 26)
                        Text(catalyst.displayName).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        if let rank = state?.currentRank {
                            Text(mk(rank)).font(.caption.weight(.semibold))
                                .foregroundStyle(rank >= recipe.catalystRank ? IskraStyle.cyan : IskraStyle.secondary)
                        }
                        Image(systemName: "arrow.up.right").font(.caption).accessibilityHidden(true)
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("developmentCatalyst-\(catalyst.rawValue)")
            }
            if progress.mode != .operation && progress.mode != .practice {
                Label("Получить эволюцию из золотого трофея", systemImage: "trophy.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            } else if progress.mode == .operation {
                Label("Получить эволюцию из трофея элиты", systemImage: "trophy.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            }
            if let detail = liveState.detail {
                Text(detail).font(.footnote).foregroundStyle(IskraStyle.secondary)
            }
        }
        .padding(11)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.25)).allowsHitTesting(false) }
    }

    private func weaponStages(tint: Color, maxLevel: Int) -> some View {
        let levels = Set(Armory.workshopPreviewLevels).sorted().filter { $0 <= maxLevel }
        return VStack(alignment: .leading, spacing: 7) {
            heading("Ступени модели")
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 7))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 7))
            layout {
                ForEach(levels, id: \.self) { level in
                    Button { preview = .weapon(weapon, level: level) } label: {
                        VStack(spacing: 5) {
                            icon(weapon.iconName(stage: Armory.stage(at: level)), size: 45)
                            Text("Ур. \(level)").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(tint)
                        .frame(maxWidth: .infinity, minHeight: 66)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Примерить \(weapon.displayName), уровень \(level)")
                }
            }
        }
    }

    private func evolutionCard(_ evolution: EvolutionID, recipe: ProgressionMap.WeaponRecipe) -> some View {
        let tint = Color(hex: evolution.colorHex)
        let choice = chosenPlans[weapon] == evolution
        let state = progress.status(for: .evolution(evolution))
        let live = progress.status(for: .weapon(weapon))
        let hasEvolved = weapon.evolutions.contains { progress.status(for: .evolution($0)).state == .installed }
        let canPlan = (live.currentRank ?? 0) > 0 && !hasEvolved
        return VStack(alignment: .leading, spacing: 8) {
            subject(evolution.displayName, subtitle: evolution.definition.summary,
                    image: weapon.iconName(stage: 4, evolution: evolution), color: tint)
            if state.known, live.currentRank == nil {
                Label("Найдено в вылазке", systemImage: "checkmark.circle")
                    .font(.caption.weight(.semibold)).foregroundStyle(IskraStyle.cyan)
            }
            if live.currentRank != nil || !state.known { nodeDetail(.evolution(evolution)) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) { evolutionActions(evolution, recipe: recipe, planned: choice, canPlan: canPlan) }
                VStack(spacing: 7) { evolutionActions(evolution, recipe: recipe, planned: choice, canPlan: canPlan) }
            }
        }
        .padding(10)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.28)).allowsHitTesting(false) }
        .id(DevelopmentNode.evolution(evolution))
        .accessibilityIdentifier("developmentEvolution-\(evolution.rawValue)")
    }

    @ViewBuilder
    private func evolutionActions(_ evolution: EvolutionID, recipe: ProgressionMap.WeaponRecipe, planned: Bool, canPlan: Bool) -> some View {
        action("Примерить", symbol: "viewfinder", id: "developmentPreview-\(evolution.rawValue)") {
            preview = recipe.preview(evolution)
        }
        if let selectEvolution, canPlan, weapon.evolutions.count > 1 {
            action(planned ? "В плане" : "В план", symbol: planned ? "checkmark.circle.fill" : "pin", id: "developmentPlan-\(evolution.rawValue)") {
                if selectEvolution(evolution) { chosenPlans[weapon] = evolution }
            }
            .disabled(planned)
        }
    }

    private var formsPage: some View {
        let forms = ProgressionMap.forms
        return VStack(alignment: .leading, spacing: 15) {
            heading("Карта трансформаций")
            Text("Форма корпуса растёт вместе с суммой рангов пяти деталей.")
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
            if let ranks = progress.totalRanks {
                Label(progress.nextForm.map { "До формы «\($0.displayName)» · \(ranks) / \($0.threshold)" } ?? "Высшая форма · \(ranks) рангов",
                      systemImage: "shippingbox.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IskraStyle.cyan)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(forms) { form in
                    let state = progress.status(for: .form(form)).state
                    timeline(last: form == forms.last, color: IskraStyle.cyan) {
                        Button { preview = .form(form) } label: {
                            stepLabel(form.code, title: form.displayName,
                                      detail: form.threshold == 0 ? "Стартовая форма" : "От \(form.threshold) суммарных рангов",
                                      reached: state == .reached || state == .installed, color: IskraStyle.cyan,
                                      action: "viewfinder")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Примерить \(form.displayName) · от \(form.threshold) рангов")
                        .accessibilityIdentifier("developmentForm-\(form.rawValue)")
                    }
                }
            }
            heading("Семейства корпуса")
            Text("С формы «\(ChassisForm.assault.displayName)» облик меняют две нужные ветки. У «\(ChassisForm.colossus.displayName)» и «\(ChassisForm.omega.displayName)» можно переключать профили A и B в паузе.")
                .font(.footnote)
                .foregroundStyle(IskraStyle.secondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(ProgressionMap.families(), id: \.family) { entry in familyCard(entry) }
            }
            DisclosureGroup("Семейства конструктора", isExpanded: $showsArchivedFamilies) {
                ForEach(ProgressionMap.families(includeArchived: true).filter { !$0.definition.isActive }) { entry in
                    familyCard(entry)
                }
            }
            .tint(IskraStyle.secondary)
        }
    }

    private func familyCard(_ entry: ProgressionMap.Family) -> some View {
        let id = entry.family
        let state = progress.status(for: .family(id))
        let expanded = family == id
        return VStack(alignment: .leading, spacing: 10) {
            Button { family = expanded ? nil : id } label: {
                HStack(spacing: 8) {
                    icon("form-tree-\(id.rawValue)-A", size: 49)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(id.displayName).font(.subheadline.weight(.semibold))
                        Text(entry.requirements.map { $0.part.chassisDefinition.branch($0.branch)?.name ?? $0.part.displayName }
                            .joined(separator: " + "))
                            .font(.caption).foregroundStyle(IskraStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold)).foregroundStyle(IskraStyle.cyan)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityValue(state.detail ?? state.displayStatus ?? "")
            .accessibilityIdentifier("developmentFamily-\(id.rawValue)")
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    nodeDetail(.family(id))
                    if let goal = entry.node.buildGoal { goalAction(goal) }
                    ForEach(entry.requirements, id: \.part) { requirement in
                        let name = requirement.part.chassisDefinition.branch(requirement.branch)?.name ?? requirement.part.displayName
                        action("\(name) · \(mk(requirement.rank))", symbol: "arrow.up.right",
                               id: "developmentFamilyRequirement-\(requirement.part.rawValue)-\(requirement.branch.rawValue)") {
                            jump(to: .branch(requirement.part, requirement.branch))
                        }
                    }
                    action("Примерить форму \(ChassisForm.assault.code)", symbol: "viewfinder", id: "developmentFamilyAssault-\(id.rawValue)") {
                        preview = .form(.assault, family: id)
                    }
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    layout {
                        ForEach(ChassisFormPath.allCases, id: \.self) { path in
                            Button { preview = .form(.omega, family: id, path: path) } label: {
                                VStack(alignment: .center, spacing: 5) {
                                    icon("form-tree-\(id.rawValue)-\(path.rawValue)", size: 80)
                                    Text(entry.definition.displayName(for: path))
                                        .font(.subheadline.weight(.semibold))
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PanelAction())
                            .accessibilityLabel("Примерить \(entry.definition.displayName(for: path)), профиль \(path.rawValue)")
                            .accessibilityIdentifier("developmentProfile-\(id.rawValue)-\(path.rawValue)")
                        }
                    }
                }
                .padding(.horizontal, 7)
                .padding(.bottom, 7)
            }
        }
        .id(DevelopmentNode.family(id))
    }

    private var editionOdds: some View {
        DisclosureGroup("Шансы исполнений") {
            VStack(alignment: .leading, spacing: 8) {
                if let forecast = progress.nextEditionOdds {
                    oddsRow("Следующий босс · №\(forecast.bossNumber)", odds: forecast.odds)
                    if forecast.dry {
                        Text("Повышенные шансы четвёртого босса за вылазку без находок.")
                            .font(.caption).foregroundStyle(IskraStyle.secondary)
                    }
                } else if progress.mode == .reference {
                    oddsRow("Первый босс", odds: CampaignRewards.editionOdds(for: .boss(1)))
                }
                oddsRow("Элита", odds: CampaignRewards.editionOdds(for: .elite))
                oddsRow("Тайник", odds: CampaignRewards.editionOdds(for: .cache))
                DisclosureGroup("Все боссы") {
                    ForEach(1...5, id: \.self) { number in
                        oddsRow("Босс №\(number)", odds: CampaignRewards.editionOdds(for: .boss(number)))
                    }
                    oddsRow("4-й босс за вылазку без находок", odds: CampaignRewards.editionOdds(for: .boss(4), dry: true))
                }
                Text("Исполнение выпадает случайно и ставится на подходящую деталь. В резерве хранится одна находка. Более редкая заменяет её, а в конце вылазки остаток разбирается на лом.")
                    .font(.footnote).foregroundStyle(IskraStyle.secondary)
            }
            .padding(.vertical, 7)
        }
        .tint(IskraStyle.gold)
        .accessibilityIdentifier("developmentRarityOdds")
    }

    private func oddsRow(_ name: String, odds: CampaignEditionOdds) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.subheadline.weight(.semibold))
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                ForEach([WeaponRarity.rare, .epic, .legendary]) { rarity in
                    Text("\(rarity.displayName) \(odds.percent(for: rarity), format: .number.precision(.fractionLength(0...2)))%")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color(hex: rarity.colorHex))
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func editionRow(_ name: String, rarity: WeaponRarity, gain: String, cost: String,
                            unlock: WeaponVariantUnlock?, known: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(rarity.displayName)
                .font(.caption.weight(.semibold)).foregroundStyle(Color(hex: rarity.colorHex))
            Text(name).font(.subheadline.weight(.semibold))
            if known { Label("Найдено", systemImage: "checkmark.circle").font(.caption).foregroundStyle(IskraStyle.cyan) }
            if !gain.isEmpty { Text(gain).font(.footnote) }
            if !cost.isEmpty { Text(cost).font(.footnote).foregroundStyle(IskraStyle.secondary) }
            if let unlock {
                Label(unlock.detail, systemImage: "trophy").font(.caption).foregroundStyle(IskraStyle.secondary)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .padding(.top, 5)
    }

    @ViewBuilder
    private func techniqueLinks(_ techniques: [ProgressionMap.Technique]) -> some View {
        if !techniques.isEmpty {
            heading("Приёмы сборок")
            ForEach(techniques) { item in
                techniqueCard(item)
            }
        }
    }

    private func techniqueCard(_ item: ProgressionMap.Technique) -> some View {
        DisclosureGroup(item.technique.displayName) {
            VStack(alignment: .leading, spacing: 7) {
                Text(item.summary).font(.footnote).foregroundStyle(IskraStyle.secondary)
                if section != .weapons { weaponLink(item.weapon) }
                techniqueModule(item.module)
                if let auxiliary = item.auxiliaryModule { techniqueModule(auxiliary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 7)
        }
        .tint(Color(hex: item.technique.colorHex))
    }

    @ViewBuilder
    private func techniqueModule(_ node: DevelopmentNode) -> some View {
        if case let .branch(part, branch) = node, let entry = ProgressionMap.branch(part, branch) {
            action(entry.definition.name, symbol: "arrow.up.right", id: "developmentTechnique-\(part.rawValue)-\(branch.rawValue)") {
                jump(to: node)
            }
        } else if case let .part(part) = node, section != .chassis {
            action(part.displayName, symbol: "arrow.up.right", id: "developmentTechnique-\(part.rawValue)") {
                jump(to: node)
            }
        }
    }

    private func rankTrack(_ ranks: [ChassisRankDefinition], part: ChassisPart, branch: ChassisBranchID? = nil,
                           currentRank: Int?, color: Color, select: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 0) {
            ForEach(ranks) { rank in
                timeline(last: rank.rank == ranks.last?.rank, color: color) {
                    Button { select(rank.rank) } label: {
                        stepLabel(mk(rank.rank), title: rank.name, detail: rank.summary,
                                  reached: (currentRank ?? 0) >= rank.rank, color: color, action: "viewfinder",
                                  module: ChassisModule(part: part, rank: rank.rank, branch: branch))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Примерить модель")
                    .accessibilityIdentifier("developmentRank-\(rank.rank)")
                }
            }
        }
    }

    private func timeline<Content: View>(last: Bool, color: Color, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.vertical, 3)
            .padding(.leading, 17)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Rectangle().fill(color.opacity(0.35))
                        .frame(width: 1.5, height: proxy.size.height * (last ? 0.5 : 1))
                        .frame(width: proxy.size.width)
                    Circle().fill(color).frame(width: 8, height: 8)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                }
                .frame(width: 8)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
    }

    private func stepLabel(_ badge: String, title: String, detail: String?, reached: Bool, color: Color,
                           action: String? = nil, module: ChassisModule? = nil) -> some View {
        HStack(alignment: .top, spacing: 9) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if reached { Image(systemName: "checkmark.circle.fill").accessibilityLabel("Достигнуто") }
                    Text(badge)
                }
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                Text(title).font(.subheadline.weight(.semibold))
                if let detail { Text(detail).font(.footnote).foregroundStyle(IskraStyle.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let module, !dynamicTypeSize.isAccessibilitySize {
                ProgressionModuleArtwork(module: module, heading: module.part == .back ? 3 : 7,
                                         size: CGSize(width: 52, height: 44))
            }
            if let action {
                Image(systemName: action).font(.subheadline).foregroundStyle(color)
                    .padding(.top, 4).accessibilityHidden(true)
            }
        }
        .padding(9)
        .frame(minHeight: 46)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func nodeDetail(_ node: DevelopmentNode) -> some View {
        let status = progress.status(for: node)
        if let message = status.detail ?? status.displayStatus, status.state != .available {
            let locked = status.state == .locked || status.state == .blocked || status.state == .modeExcluded
            Label(message, systemImage: locked ? "lock" : "circle.dotted")
                .font(.footnote)
                .foregroundStyle(locked ? IskraStyle.gold : IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("developmentNodeStatus")
        }
    }

    @ViewBuilder
    private func goalAction(_ goal: BuildGoal) -> some View {
        if let selectGoal {
            let active = chosenGoal == goal
            let node: DevelopmentNode = switch goal {
            case let .part(part, branch): .branch(part, branch)
            case let .family(family): .family(family)
            case let .weapon(weapon): .weapon(weapon)
            }
            let state = progress.status(for: node).state
            let unavailable: [DevelopmentNodeState] = [.locked, .blocked, .alternate, .modeExcluded, .archived]
            if !unavailable.contains(state), canSelectGoal?(goal) ?? true {
                action(active ? "Цель выбрана" : "Сделать целью сборки", symbol: active ? "checkmark.circle.fill" : "scope",
                       id: "developmentGoal-\(goal.id)") {
                    if selectGoal(goal) { chosenGoal = goal }
                }
                .disabled(active)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.headline.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    private func action(_ title: String, symbol: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PanelAction())
        .accessibilityIdentifier(id)
    }

    private func weaponLink(_ weapon: WeaponID) -> some View {
        Button { jump(to: .weapon(weapon)) } label: {
            HStack(spacing: 9) {
                icon(weapon.iconName(stage: 1), size: 31)
                Text(weapon.displayName).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Color(hex: weapon.colorHex))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityIdentifier("developmentWeaponLink-\(weapon.rawValue)")
    }

    private func rowLabel(_ title: String, subtitle: String, symbol: String, color: Color, trailing: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                .frame(width: 23).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(IskraStyle.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: trailing).font(.caption).foregroundStyle(color).accessibilityHidden(true)
        }
    }

    private func subject(_ title: String, subtitle: String, image: String, color: Color) -> some View {
        HStack(alignment: .center, spacing: 11) {
            icon(image, size: 52)
                .frame(width: 59, height: 59)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.3)).allowsHitTesting(false) }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(color)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.footnote).foregroundStyle(IskraStyle.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func icon(_ name: String, size: CGFloat) -> some View {
        Image(name).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }

    private func mk(_ rank: Int) -> String {
        let labels = ["База", "МК-I", "МК-II", "МК-III", "МК-IV", "МК-V"]
        return labels.indices.contains(rank) ? labels[rank] : "МК-\(rank)"
    }

    private func partLabel(_ part: ChassisPart) -> String {
        switch part {
        case .core: "Ядро"
        case .legs: "Ноги"
        case .arms: "Руки"
        case .head: "Голова"
        case .back: "Спина"
        }
    }

    private var location: Location {
        Location(section: section, part: part, branch: branch, weapon: weapon,
                 evolution: focusedEvolution, family: family)
    }

    private func jump(to node: DevelopmentNode) {
        let before = location
        switch node {
        case .part(let item):
            section = .chassis
            part = item
            branch = nil
        case .branch(let item, let choice):
            section = .chassis
            part = item
            branch = choice
            if ProgressionMap.branch(item, choice)?.definition.isActive == false { showsArchivedBranches = true }
        case .weapon(let item):
            section = .weapons
            weapon = item
            focusedEvolution = nil
        case .evolution(let item):
            section = .weapons
            weapon = item.definition.weapon
            focusedEvolution = item
        case .form:
            section = .forms
            family = nil
        case .family(let item):
            section = .forms
            family = item
            if !item.definition.isActive { showsArchivedFamilies = true }
        }
        if before != location { history.append(before) }
    }

    private func restorePrevious() {
        guard let previous = history.popLast() else { return }
        section = previous.section
        part = previous.part
        branch = previous.branch
        weapon = previous.weapon
        focusedEvolution = previous.evolution
        family = previous.family
    }

    private enum Section: CaseIterable {
        case chassis, weapons, forms

        var title: String {
            switch self {
            case .chassis: "Детали"
            case .weapons: "Орудия"
            case .forms: "Формы"
            }
        }
    }

    private struct Location: Equatable {
        let section: Section
        let part: ChassisPart
        let branch: ChassisBranchID?
        let weapon: WeaponID
        let evolution: EvolutionID?
        let family: ChassisFamily?

        var anchor: DevelopmentNode? {
            switch section {
            case .chassis: branch.map { .branch(part, $0) }
            case .weapons: evolution.map { .evolution($0) }
            case .forms: family.map { .family($0) }
            }
        }
    }
}
