import IskraCore
import SwiftUI

@MainActor
struct BuildGoalPicker: View {
    let selected: BuildGoal?
    let achievements: Set<String>
    let robot: RobotID
    let chassis: ChassisBuild?
    let loadout: RobotLoadout?
    let progress: ((BuildGoal) -> BuildGoalProgress?)?
    let select: (BuildGoal?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var headingFocused: Bool
    @State private var showFamilies = false
    @State private var family: ChassisFamily = .fort

    var body: some View {
        let goals = BuildGoal.catalog(achievements: achievements)
        let groups = ChassisPart.allCases.map(\.displayName) + ["Орудия"]
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Цель сборки")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("buildGoalPicker")
                    .accessibilityFocused($headingFocused)
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .padding(.top, 23)
            Divider().overlay(IskraStyle.line)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let selected {
                        if let current = progress?(selected) {
                            BuildGoalProgressLine(progress: current)
                        } else {
                            Label("Цель · \(selected.name.gameLocalized)", systemImage: "scope")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(IskraStyle.cyan)
                        }
                    }
                    Text(showFamilies
                        ? "Выберите облик. Сначала найдите две нужные ветки, затем наберите 9 рангов шасси в сумме. Вы сами решаете, какие детали ставить.".gameLocalized
                        : "После трёх повышений без нужной карточки она появится на следующем. С 7-го уровня орудия цель подскажет катализатор. Готовое орудие получает приоритет в золотом трофее.".gameLocalized)
                        .font(.footnote)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    row(nil, detail: nil, available: true)
                    Picker("Цель сборки", selection: $showFamilies) {
                        Text("Деталь").tag(false)
                        Text("Весь робот").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("goalType")
                    if showFamilies {
                        familyChooser
                    } else {
                        ForEach(groups, id: \.self) { groupName in
                            group(groupName, goals: goals.filter { $0.group == groupName })
                        }
                    }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear {
            if case .family(let id) = selected {
                family = id
                showFamilies = true
            }
            headingFocused = true
        }
    }

    private var familyChooser: some View {
        let chassis = self.chassis ?? ChassisBuild(robot: robot)
        let goal = BuildGoal.family(family)
        let route = progress?(goal)?.familyRoute ??
            FamilyGoalRoute(family: family, chassis: chassis, achievements: achievements)
        return VStack(alignment: .leading, spacing: 12) {
            Menu {
                ForEach(BuildGoal.families) { id in
                    Button { family = id } label: {
                        if id == family { Label(id.displayName.gameLocalized, systemImage: "checkmark") }
                        else { Text(id.displayName.gameLocalized) }
                    }
                }
            } label: {
                HStack {
                    Text(family.displayName.gameLocalized).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityIdentifier("goalFamilyPicker")
            FamilyGoalPreview(route: route, robot: robot, chassis: chassis, loadout: loadout ?? RobotLoadout())
            ForEach(route.steps) { step in
                HStack {
                    Image(systemName: step.isMet ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(step.isMet ? IskraStyle.cyan : IskraStyle.secondary)
                    Text(step.name.gameLocalized)
                    Spacer()
                    Text(step.isMet ? displayRank(step.current.rank) :
                            displayRank(step.current.rank) + " → " + displayRank(step.requirement.rank))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(IskraStyle.secondary)
                }
                .font(.subheadline)
            }
            if route.status == .active {
                Button { if select(goal) { dismiss() } } label: {
                    Label((selected == goal ? "Цель выбрана" : "Сделать целью сборки").gameLocalized, systemImage: "scope")
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("buildGoal-\(goal.id)")
            }
        }
    }

    private func group(_ title: String, goals: [BuildGoal]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.gameLocalized)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(goals) { goal in
                let info = progress?(goal)
                let available = goal.isAvailable(achievements: achievements)
                    && info?.status != .unavailable && info?.status != .locked
                let baseDetail = if case .weapon = goal {
                    String(localized: "До уровня \(goal.targetRank)")
                } else {
                    goal.detail(achievements: achievements).gameLocalized
                }
                row(goal, detail: info?.displayStatus ?? baseDetail, available: available)
            }
        }
    }

    private func row(_ goal: BuildGoal?, detail: String?, available: Bool) -> some View {
        let isSelected = selected == goal
        return Button {
            if select(goal) { dismiss() }
        } label: {
            HStack(spacing: 11) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((goal?.name ?? "Без цели").gameLocalized)
                        .font(.subheadline.weight(.semibold))
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(IskraStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isSelected || !available {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "lock.fill")
                        .foregroundStyle(isSelected ? IskraStyle.cyan : IskraStyle.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(PanelAction())
        .disabled(!available)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("buildGoal-\(goal?.id ?? "none")")
    }
}

struct BuildGoalProgressLine: View {
    let progress: BuildGoalProgress

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: progress.trophyReady ? "trophy.fill" : "scope")
                .foregroundStyle(progress.trophyReady ? IskraStyle.gold : IskraStyle.cyan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Цель · \(progress.goal.name.gameLocalized)")
                    .font(.subheadline.weight(.semibold))
                Text(progress.displayStatus)
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("buildGoalProgress")
    }
}

private extension BuildGoalProgress {
    var displayStatus: String {
        switch status {
        case .complete:
            return (trophyReady ? "Рецепт готов · ищите золотой трофей" : "Цель достигнута").gameLocalized
        case .locked, .unavailable:
            return (reason ?? "Цель недоступна в этой вылазке").gameLocalized
        case .active:
            let current: String
            if let route = familyRoute {
                current = route.guidance
            } else if let catalyst, let catalystRank {
                current = String(localized: "\(catalyst.displayName.gameLocalized) · \(displayRank(catalystRank)) → МК-III")
            } else if case .part = goal {
                current = String(localized: "\(displayRank(rank)) → МК-\(rankCode(targetRank))")
            } else {
                current = String(localized: "Уровень \(rank) → \(targetRank)")
            }
            if isGuaranteed { return String(localized: "\(current) · Карточка гарантирована") }
            if misses >= 3 { return String(localized: "\(current) · Гарантия на следующем уровне") }
            if misses > 0 { return String(localized: "\(current) · Уровней без карточки \(misses) из 3") }
            return current
        }
    }
}

private func displayRank(_ rank: Int) -> String { rank > 0 ? String(localized: "МК-\(rankCode(rank))") : "База".gameLocalized }

private func rankCode(_ rank: Int) -> String {
    [1: "I", 2: "II", 3: "III", 4: "IV", 5: "V"][rank] ?? String(rank)
}

private extension FamilyGoalRoute {
    var guidance: String {
        if let reason { return reason.gameLocalized }
        if status == .complete { return (isEquipped ? "Текущий облик" : "Облик доступен").gameLocalized }
        if let next {
            let item = next.id.displayName.gameLocalized
            let name = next.name.gameLocalized
            return String(localized: "\(item) → \(name) · \(displayRank(next.current.rank)) → МК-III")
        }
        return String(localized: "Обе ветки готовы. Улучшайте шасси до формы III.")
    }
}

@MainActor
struct FamilyGoalPreview: View {
    let route: FamilyGoalRoute
    let robot: RobotID
    let chassis: ChassisBuild
    let loadout: RobotLoadout
    @State private var heading = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let preview = route.preview(on: chassis) {
                WorkshopAssemblySurface(robot: robot, chassis: preview, loadout: loadout, heading: heading,
                                        fitsAllHeadings: true) { _, _ in EmptyView() }
                    .frame(height: 194)
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                        let movement = drag.translation
                        guard abs(movement.width) > abs(movement.height) * 1.5 else { return }
                        heading = (heading + (movement.width < 0 ? 1 : 7)) % 8
                    })
                    .onChange(of: route.family, initial: true) { _, _ in
                        heading = route.steps.contains { $0.id == .back } ? 3 : 7
                    }
                    .overlay(alignment: .bottomLeading) {
                        Button { heading = (heading + 4) % 8 } label: {
                            Text(verbatim: "180°").font(.caption.weight(.bold))
                        }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Развернуть на 180 градусов")
                        .accessibilityIdentifier("goalPreviewReverse")
                        .padding(6)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Button { heading = (heading + 1) % 8 } label: {
                            Image(systemName: "rotate.right")
                        }
                        .buttonStyle(IconAction())
                        .accessibilityLabel("Повернуть вправо")
                        .accessibilityIdentifier("goalPreviewRotate")
                        .padding(6)
                    }
                    .overlay(alignment: .topLeading) {
                        Text(route.isEquipped ? "Текущий облик".gameLocalized : "Примерка".gameLocalized)
                            .font(.caption.weight(.bold)).padding(8)
                            .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 8))
                            .padding(6)
                    }
            }
            HStack {
                Text("Сумма рангов шасси").font(.subheadline)
                Spacer()
                Text("\(route.totalRanks) · нужно \(route.requiredRanks)")
                    .font(.headline.monospacedDigit()).foregroundStyle(IskraStyle.cyan)
            }
            InterfaceMeter(progress: min(1, Double(route.totalRanks) / Double(route.requiredRanks)), color: IskraStyle.cyan)
            Label(route.guidance, systemImage: route.status == .active ? "arrow.right.circle" :
                    route.status == .complete ? "checkmark.circle.fill" : "lock.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(route.status == .active || route.status == .complete ? IskraStyle.cyan : IskraStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("runBlueprintNextStep")
        }
    }
}
