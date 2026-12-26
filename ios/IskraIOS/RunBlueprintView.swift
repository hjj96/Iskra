import IskraCore
import SwiftUI

/// A snapshot of the suspended run. The pilot may change goals, plans and an unlocked appearance.
@MainActor
struct RunBlueprintView: View {
    let robot: RobotID
    let chassis: ChassisBuild
    let loadout: RobotLoadout
    let hud: BattleHUD
    let map: RunBlueprint
    let returnTitle: String
    let choosingPart: ChassisPart?
    let reactorBonusEnabled: Bool
    let selectGoal: (BuildGoal) -> Bool
    let selectPlan: (EvolutionID, MountSlot) -> Bool
    let clearGoal: () -> Bool
    let equipFamily: (ChassisFamily) -> Bool
    let close: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleFocused: Bool
    @AccessibilityFocusState private var nodeFocused: Bool
    @State private var heading = 7
    @State private var path: [Node] = []
    @State private var rejected = false

    private enum Node: Hashable {
        case slot(MountSlot), weapon(WeaponID), module(ChassisPart), forms, family(ChassisFamily)

        var title: String {
            switch self {
            case .slot(let slot): slot.displayName
            case .weapon(let weapon): weapon.displayName
            case .module(let part): part.displayName
            case .forms: "Формы шасси"
            case .family(let family): family.displayName
            }
        }
    }

    private var startingNode: Node {
        if let choosingPart { return .module(choosingPart) }
        if let ready = map.weapons.first(where: { $0.canEvolve }) { return .weapon(ready.id) }
        if let goal = map.goal { return node(for: goal.goal) }
        if let first = loadout.weapons.first(where: { $0.evolution == nil }) ?? loadout.weapons.first {
            return .weapon(first.weapon)
        }
        return .module(.core)
    }

    private func node(for goal: BuildGoal) -> Node {
        switch goal {
        case .weapon(let weapon): .weapon(weapon)
        case .part(let part, _): .module(part)
        case .family(let family): .family(family)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { area in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if typeSize.isAccessibilitySize {
                            identity
                            tabs
                        }
                        if let node = path.last {
                            routePicker(node)
                            route(node)
                        } else {
                            assembly(height: min(350, max(204, area.size.height * 0.39)))
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(path.last)
            }
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            IskraStyle.background.ignoresSafeArea()
            if !path.isEmpty { BlueprintGrid().opacity(0.65) }
        }
        .foregroundStyle(IskraStyle.ink)
        .tint(IskraStyle.cyan)
        .accessibilityAction(.escape) {
            if path.isEmpty { close() } else { _ = path.popLast() }
        }
        .onAppear { titleFocused = true }
        .onChange(of: path) { _, nodes in
            if nodes.isEmpty { titleFocused = true } else { nodeFocused = true }
        }
        .alert("Цель недоступна в этой вылазке", isPresented: $rejected) {
            Button("Закрыть", role: .cancel) {}
        }
    }

    private var header: some View {
        VStack(spacing: 5) {
            HStack(spacing: 10) {
                if !typeSize.isAccessibilitySize {
                    identity
                    Spacer(minLength: 0)
                }
                Button(action: close) {
                    Label(returnTitle.gameLocalized, systemImage: "chevron.backward")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(PanelAction())
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                .accessibilityIdentifier("closeRunBlueprint")
            }
            if !typeSize.isAccessibilitySize { tabs }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .background(IskraStyle.background)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(robot.data.name.gameLocalized)
                .font(.title2.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("runBlueprint")
                .accessibilityFocused($titleFocused)
            Text(chassis.form.displayName.gameLocalized)
                .font(.caption.weight(.semibold))
                .foregroundStyle(IskraStyle.secondary)
        }
    }

    private var tabs: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            tab("Сборка", icon: "cube", active: path.isEmpty, id: "runBlueprintAssembly") {
                path.removeAll()
            }
            tab("Карта развития", icon: "arrow.triangle.branch", active: !path.isEmpty, id: "runBlueprintMap") {
                if path.isEmpty { path = [startingNode] }
            }
        }
    }

    private func tab(_ title: String, icon: String, active: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if !typeSize.isAccessibilitySize { Image(systemName: icon) }
                Text(title.gameLocalized)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? IskraStyle.cyan : IskraStyle.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .bottom) {
                Rectangle().fill(active ? IskraStyle.cyan : IskraStyle.line).frame(height: active ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: - Fitted robot

    @ViewBuilder
    private func assembly(height: CGFloat) -> some View {
        let meters = typeSize > .large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        meters {
            Label { Text("Уровень \(hud.level)") } icon: { FieldLootIcon(.experience) }
            Label("\(Int(hud.health.rounded(.up))) / \(Int(hud.maxHealth))", systemImage: "heart.fill")
                .foregroundStyle(IskraStyle.danger)
                .accessibilityLabel("Прочность")
                .accessibilityValue("\(Int(hud.health.rounded(.up))) из \(Int(hud.maxHealth))")
            Label(IskraStyle.elapsed(hud.elapsed), systemImage: "clock")
                .accessibilityIdentifier("runBlueprintElapsed")
        }
        .font(.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(IskraStyle.secondary)
        .frame(maxWidth: .infinity)
        WorkshopAssemblySurface(robot: robot, chassis: chassis, loadout: loadout, heading: heading,
                                fitsAllHeadings: true) { size, projection in
            if !typeSize.isAccessibilitySize {
                mountLeaders(size: size, projection: projection)
            }
        }
        .frame(height: height)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
            let movement = drag.translation
            guard abs(movement.width) > abs(movement.height) * 1.5 else { return }
            heading = (heading + (movement.width < 0 ? 1 : 7)) % 8
        })
        .overlay(alignment: .bottom) {
            HStack {
                rotationButton(-1)
                Spacer()
                rotationButton(1)
            }
            .padding(7)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Модель робота \(robot.data.name.gameLocalized)")
        .accessibilityIdentifier("runBlueprintModel")
        if let goal = map.goal {
            Button { path.append(node(for: goal.goal)) } label: { BuildGoalProgressLine(progress: goal) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("runBlueprintCurrentGoal")
        }
        section("Орудия", count: "\(loadout.weapons.count) / \(map.slots.count)")
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(map.slots) { slot in
                slotButton(slot)
            }
        }
        section("Детали шасси")
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(map.modules) { item in
                moduleButton(item)
            }
            Button { path.append(.forms) } label: {
                tile(icon: nil, fallback: "square.stack.3d.up", caption: "Форма шасси",
                     title: chassis.form.displayName, mark: chassis.resolvedFormAppearance.family?.displayName,
                     color: IskraStyle.gold,
                     model: ModelLibrary.shared.current(robot: robot, chassis: chassis, gear: loadout))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("runBlueprintForms")
        }
        if let mount = chassis.hammerDrive {
            DriveBadge(title: "Привод Молота · \(mount.title.gameLocalized)", unit: mount == .arms ? .hammerArms : .hammerLegs,
                       robot: robot, chassis: chassis, gear: loadout)
        } else if let mount = chassis.snakeDrive {
            DriveBadge(title: "Хвост Змея · \(mount.title.gameLocalized)", unit: mount == .back ? .snakeBack : .snakeLegs,
                       robot: robot, chassis: chassis, gear: loadout)
        } else if let mount = chassis.spiderDrive {
            DriveBadge(title: "Паучий привод · \(mount.title.gameLocalized)", unit: mount == .back ? .spiderBack : .spiderLegs,
                       robot: robot, chassis: chassis, gear: loadout)
        }
        if !loadout.activeWeaponLinks.isEmpty {
            section("Связки")
            ForEach(loadout.activeWeaponLinks) { link in
                linkView(link, active: true, source: nil)
            }
        }
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : typeSize > .large ? 166 : 139), spacing: 8, alignment: .top)]
    }

    private func rotationButton(_ delta: Int) -> some View {
        Button { heading = (heading + delta + 8) % 8 } label: {
            Image(systemName: delta < 0 ? "rotate.left" : "rotate.right")
        }
        .buttonStyle(IconAction())
        .accessibilityLabel((delta < 0 ? "Повернуть влево" : "Повернуть вправо").gameLocalized)
        .accessibilityIdentifier(delta < 0 ? "runBlueprintRotateLeft" : "runBlueprintRotateRight")
    }

    private struct Callout: Identifiable {
        let mount: EquippedWeapon
        let socket: CGPoint
        let center: CGPoint
        var id: MountSlot { mount.slot }
    }

    /// The order follows the projection, including the reversed sides from
    /// behind. Reserve the bottom corners for the turntable controls.
    private func callouts(size: CGSize, projection: WorkshopAssemblyProjection) -> [Callout] {
        guard size.width >= 310 else { return [] }
        let mounts = loadout.weapons.compactMap { mount -> (CGPoint, EquippedWeapon)? in
            guard let point = projection.weaponSocket(mount.slot) else { return nil }
            return (point, mount)
        }.sorted { $0.0.y < $1.0.y }
        var result: [Callout] = []
        for left in [true, false] {
            let x = left ? 25 : size.width - 25
            var previous: CGFloat = -16
            for (socket, mount) in mounts where (socket.x < size.width / 2) == left {
                let y = max(socket.y - 14, previous + 44)
                guard abs(socket.x - x) > 64, y < size.height - 74, abs(y - socket.y) < 34 else { continue }
                result.append(Callout(mount: mount, socket: socket, center: CGPoint(x: x, y: y)))
                previous = y
            }
        }
        return result
    }

    private func mountLeaders(size: CGSize, projection: WorkshopAssemblyProjection) -> some View {
        let labels = callouts(size: size, projection: projection)
        return ZStack {
            Canvas { context, _ in
                for item in labels {
                    let p = item.socket, end = item.center
                    let shift = abs(p.y - end.y) * (end.x > p.x ? 1 : -1)
                    var line = Path()
                    line.move(to: p)
                    line.addLine(to: CGPoint(x: p.x + shift, y: end.y))
                    line.addLine(to: end)
                    context.stroke(line, with: .color(IskraStyle.cyan.opacity(0.75)), lineWidth: 1)
                    let dot = CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)
                    context.fill(Path(ellipseIn: dot), with: .color(IskraStyle.cyan))
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            ForEach(labels) { item in
                Button { path.append(.slot(item.mount.slot)) } label: {
                    ModelPreview.mark(item.mount.workshopModel)
                        .frame(width: 28, height: 28)
                        .padding(3)
                        .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 7, style: .circular))
                        .overlay { RoundedRectangle(cornerRadius: 7, style: .circular).strokeBorder(IskraStyle.cyan.opacity(0.70)) }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.mount.slot.displayName.gameLocalized + " · " + item.mount.displayName.gameLocalized)
                .accessibilityValue(item.id.displayName.gameLocalized)
                .accessibilityIdentifier("runBlueprintCallout-\(item.id.rawValue)")
                .position(item.center)
            }
        }
    }

    private func slotButton(_ slot: RunBlueprint.Slot) -> some View {
        let mount = slot.mount
        let rarity = mount?.variantDefinition?.rarity ?? .standard
        let mark = mount.map { fitted in
            (fitted.evolution == nil ? String(localized: "Ур. \(fitted.level)") : "Эволюция".gameLocalized)
                + " · " + rarity.displayName.gameLocalized
        }
        return Button {
            path.append(.slot(slot.id))
        } label: {
            tile(icon: mount?.workshopModel, fallback: "circle.dashed", caption: slot.id.displayName,
                 title: mount?.displayName ?? "Свободно", mark: mark, color: Color(hex: rarity.colorHex))
        }
        .buttonStyle(BlueprintTileAction())
        .accessibilityIdentifier("runBlueprintSlot-\(slot.id.rawValue)")
    }

    private func moduleButton(_ item: RunBlueprint.Module) -> some View {
        let module = item.module
        let rarity = module.edition?.rarity
        let mark = [mk(module.rank), rarity?.displayName.gameLocalized].compactMap { $0 }.joined(separator: " · ")
        return Button { path.append(.module(item.id)) } label: {
            tile(icon: moduleIcon(item.id), fallback: "cpu", caption: item.id.displayName,
                 title: module.chassisBranch?.name ?? module.rankDefinition?.name ?? "База", mark: module.rank > 0 ? mark : nil,
                 color: rarity.map { Color(hex: $0.colorHex) } ?? IskraStyle.cyan)
        }
        .buttonStyle(BlueprintTileAction())
        .accessibilityIdentifier("runBlueprintModule-\(item.id.rawValue)")
    }

    private func tile(icon: String?, fallback: String, caption: String, title: String,
                      mark: String?, color: Color, model: ModelPreview? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let model {
                    model.frame(width: 31, height: 31).accessibilityHidden(true)
                } else if let icon {
                    artwork(icon, size: 31)
                } else {
                    Image(systemName: fallback).frame(width: 31, height: 31).foregroundStyle(color)
                }
                Text(caption.gameLocalized).font(.caption).foregroundStyle(IskraStyle.secondary)
            }
            Text(title.gameLocalized).font(.subheadline.weight(.semibold))
            if let mark {
                Text(mark.gameLocalized).font(.caption.weight(.medium)).foregroundStyle(color)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 69, alignment: .topLeading)
        .padding(9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Development map

    private func routePicker(_ node: Node) -> some View {
        HStack(spacing: 8) {
            Button { _ = path.popLast() } label: { Image(systemName: "chevron.backward") }
                .buttonStyle(IconAction())
                .accessibilityLabel("Назад по дереву")
                .accessibilityIdentifier("runBlueprintBack")
            Menu {
                if let goal = map.goal {
                    Button { path = [self.node(for: goal.goal)] } label: {
                        Label(goal.goal.name.gameLocalized, systemImage: "scope")
                    }
                }
                Menu("Орудия") {
                    ForEach(map.weapons) { item in
                        Button { path = [.weapon(item.id)] } label: {
                            if item.mount != nil { Label(item.id.displayName.gameLocalized, systemImage: "checkmark") }
                            else { Text(item.id.displayName.gameLocalized) }
                        }
                    }
                }
                Menu("Детали шасси") {
                    ForEach(map.modules) { item in
                        Button(item.id.displayName.gameLocalized) { path = [.module(item.id)] }
                    }
                }
                Menu("Облики") {
                    ForEach(map.families) { item in
                        Button(item.id.displayName.gameLocalized) { path = [.family(item.id)] }
                    }
                }
                Button("Формы шасси") { path = [.forms] }
            } label: {
                HStack(spacing: 8) {
                    Text(node.title.gameLocalized)
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(IskraStyle.cyan)
                }
            }
            .buttonStyle(PanelAction())
            .accessibilityHint("Выбрать другой узел")
            .accessibilityIdentifier("runBlueprintPicker")
            .accessibilityFocused($nodeFocused)
        }
    }

    @ViewBuilder
    private func route(_ node: Node) -> some View {
        switch node {
        case .weapon(let id):
            if let item = map.weapons.first(where: { $0.id == id }) {
                weaponRoute(item)
            }
        case .slot(let id):
            if let installed = map.slots.first(where: { $0.id == id })?.installed {
                weaponRoute(installed, inSlot: true)
            } else if let slot = map.slots.first(where: { $0.id == id }) {
                section("Совместимые орудия")
                ForEach(slot.weapons) { item in
                    routeButton(.weapon(item.id), icon: item.id.iconName(stage: 1),
                                detail: item.mount?.slot.displayName ?? item.nextStep,
                                blocked: locked(item.progress.status))
                }
            }
        case .module(let id):
            if let item = map.modules.first(where: { $0.id == id }) {
                moduleRoute(item)
            }
        case .forms:
            formsRoute
        case .family(let id):
            if let family = map.families.first(where: { $0.id == id }) {
                familyRoute(family)
            }
        }
    }

    @ViewBuilder
    private func weaponRoute(_ item: RunBlueprint.Weapon, inSlot: Bool = false) -> some View {
        let fitted = item.mount
        let blocked = locked(item.progress.status)
        subject(icon: fitted?.workshopModel ?? item.id.iconName(stage: 1),
                title: inSlot ? item.id.displayName : (fitted?.slot.displayName ?? "Не установлено"),
                detail: fitted?.variantDefinition?.name, next: nextWeaponStep(item),
                rank: item.progress.rank, limit: item.recipe.weaponLevel, blocked: blocked)
        goalButton(item.progress)
        let alternatives = item.catalystProgress
        section(alternatives.count > 1 ? "Один из катализаторов" : "Катализатор",
                count: mk(item.recipe.catalystRank))
        VStack(spacing: 0) {
            ForEach(alternatives) { catalyst in
                junction(active: catalyst.isMet, last: alternatives.last?.id == catalyst.id) {
                    routeButton(.module(catalyst.part), icon: moduleIcon(catalyst.part),
                                detail: mk(catalyst.currentRank ?? 0), blocked: !catalyst.isViable,
                                complete: catalyst.isMet)
                        .accessibilityIdentifier("runBlueprintCatalyst-\(catalyst.part.rawValue)")
                }
            }
        }
        if map.mode != .practice, fitted?.evolution == nil {
            HStack(spacing: 8) {
                ModelLibrary.shared.pickup(map.mode == .operation ? .trophy : .largeTrophy)
                    .frame(width: 28, height: 28).accessibilityHidden(true)
                Text((map.mode == .operation ? "Контейнер элиты" : "Золотой трофей").gameLocalized)
                if map.mode == .campaign { Text("×\(map.goldTrophies)").monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(IskraStyle.gold)
            .accessibilityElement(children: .combine)
        }
        section("Эволюции")
        VStack(spacing: 0) {
            ForEach(item.evolutions) { evolution in
                let selected = fitted?.evolution == evolution || item.plan == evolution
                junction(active: selected, last: item.evolutions.last == evolution) {
                    evolutionCard(evolution, item: item)
                }
            }
        }
        if let link = item.link, link.weapons.allSatisfy(map.progression.permits) {
            section("Связки")
            linkView(link, active: item.linkActive, source: item.id)
        }
    }

    private func nextWeaponStep(_ item: RunBlueprint.Weapon) -> String {
        guard let next = item.nextLevel,
              let step = item.id.definition.levels.first(where: { $0.level == next })
        else { return item.nextStep }
        return String(localized: "Ур. \(step.level)") + " · " + step.summary.gameLocalized
    }

    private func evolutionCard(_ evolution: EvolutionID, item: RunBlueprint.Weapon) -> some View {
        let installed = item.mount?.evolution == evolution
        let planned = item.plan == evolution
        let alternate = item.mount?.evolution != nil && !installed
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                artwork(item.id.iconName(stage: 4, evolution: evolution))
                Text(evolution.displayName.gameLocalized).font(.headline)
            }
            Text(evolution.definition.summary.gameLocalized).font(.footnote).foregroundStyle(IskraStyle.secondary)
            if installed || planned || alternate {
                Label((installed ? "Установлено" : planned ? "В плане" : "Выбрана другая ветка").gameLocalized,
                      systemImage: alternate ? "lock" : "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(alternate ? IskraStyle.secondary : IskraStyle.cyan)
            } else if item.canPlan, let fitted = item.mount {
                Button { rejected = !selectPlan(evolution, fitted.slot) } label: {
                    Label("Запланировать", systemImage: "arrow.triangle.branch")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("runBlueprintPlan-\(evolution.rawValue)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(installed || planned ? IskraStyle.cyan : IskraStyle.line)
        }
    }

    @ViewBuilder
    private func moduleRoute(_ item: RunBlueprint.Module) -> some View {
        let module = item.module
        let blocked = !item.branches.isEmpty && item.branches.allSatisfy { locked($0.status) }
        subject(icon: moduleIcon(item.id), title: module.chassisBranch?.name ?? module.rankDefinition?.name ?? "База",
                detail: module.edition?.name, next: item.nextStep, rank: module.rank,
                limit: ChassisBuild.maxRank, blocked: blocked)
        if item.id == .core {
            let reactor = chassis.reactor
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(reactor.code + " · " + reactor.name.gameLocalized)
                        .font(.subheadline.weight(.semibold))
                    if reactorBonusEnabled {
                        Text(reactor.chargeLabel)
                            .font(.caption.monospacedDigit()).foregroundStyle(IskraStyle.secondary)
                    }
                }
            } icon: { artwork(moduleIcon(.core), size: 32) }
            .foregroundStyle(IskraStyle.cyan)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("runReactorRank")
        }
        section("Ветки", count: mk(ChassisBuild.branchRank))
        VStack(spacing: 0) {
            ForEach(item.branches, id: \.goal) { progress in
                let active = progress.status == .complete || map.goal?.goal == progress.goal
                junction(active: active, last: item.branches.last?.goal == progress.goal) {
                    VStack(alignment: .leading, spacing: 7) {
                        statusLine(progress.goal.name, status: progress.status)
                        if let reason = progress.reason {
                            secondary(reason)
                        } else if case let .part(part, branch) = progress.goal,
                                  let definition = part.chassisDefinition.branch(branch) {
                            secondary(definition.tag)
                        }
                        goalButton(progress)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
                }
            }
        }
        let related = map.weapons.filter { $0.recipe.catalysts.contains(item.id) }
        if !related.isEmpty {
            section("Эволюции")
            ForEach(related) { weapon in
                routeButton(.weapon(weapon.id), icon: weapon.mount?.workshopModel ?? weapon.id.iconName(stage: 1),
                            detail: weapon.nextStep, blocked: locked(weapon.progress.status))
            }
        }
    }

    private var formsRoute: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("Форма шасси", count: chassis.form.code)
            VStack(spacing: 0) {
                ForEach(ChassisForm.allCases) { form in
                    let reached = chassis.totalRanks >= form.threshold
                    junction(active: reached, last: form == ChassisForm.allCases.last) {
                        HStack(spacing: 8) {
                            Text(form.displayName.gameLocalized)
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if reached {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(IskraStyle.cyan)
                                    .accessibilityLabel("Достигнуто")
                            } else {
                                Text("\(chassis.totalRanks) / \(form.threshold)")
                                    .font(.caption.monospacedDigit()).foregroundStyle(IskraStyle.secondary)
                            }
                        }
                        .frame(minHeight: 34)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            section("Облики")
            ForEach(map.families) { family in
                routeButton(.family(family.id), icon: "form-tree-\(family.id.rawValue)-A",
                            detail: family.nextStep, blocked: locked(family.status), complete: family.status == .complete)
                    .accessibilityIdentifier("runBlueprintFamily-\(family.id.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func familyRoute(_ family: RunBlueprint.Family) -> some View {
        let progress = family.goalProgress
        if let plan = progress.familyRoute {
            FamilyGoalPreview(route: plan, robot: robot, chassis: chassis, loadout: loadout)
        }
        if map.canSetGoal {
            if map.canEquipFamily && progress.status == .complete && !family.isSelected {
                Button { rejected = !equipFamily(family.id) } label: {
                    Label("Применить облик", systemImage: "checkmark.circle")
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("runBlueprintEquipFamily")
            }
            if map.goal?.goal == progress.goal {
                Button { rejected = !clearGoal() } label: {
                    Label("Снять цель", systemImage: "scope")
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("runBlueprintClearGoal")
            } else {
                goalButton(progress)
            }
        }
        section("Нужные ветки")
        ForEach(family.requirements, id: \.goal) { step in
            if case let .part(part, _) = step.goal {
                junction(active: step.status == .complete, last: family.requirements.last?.goal == step.goal) {
                    routeButton(.module(part), icon: moduleIcon(part),
                                detail: step.reason ?? step.goal.name, blocked: locked(step.status),
                                complete: step.status == .complete)
                }
            }
        }
    }

    private func linkView(_ link: WeaponLink, active: Bool, source: WeaponID?) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label {
                Text(link.displayName.gameLocalized)
            } icon: {
                ModelLibrary.shared.ability(id: "link/" + link.rawValue)
                    .frame(width: 32, height: 32).accessibilityHidden(true)
            }
            .font(.headline)
            .foregroundStyle(active ? IskraStyle.cyan : IskraStyle.secondary)
            secondary(link.summary)
            ForEach(link.weapons.filter { $0 != source }) { partner in
                if let item = map.weapons.first(where: { $0.id == partner }) {
                    routeButton(.weapon(partner), icon: item.mount?.workshopModel ?? partner.iconName(stage: 1),
                                detail: item.mount?.slot.displayName ?? item.nextStep, blocked: locked(item.progress.status))
                }
            }
        }
    }

    // MARK: - Diagram components

    private func subject(icon: String, title: String, detail: String?, next: String, rank: Int,
                         limit: Int, blocked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                artwork(icon, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.gameLocalized).font(.subheadline.weight(.semibold))
                    if let detail { secondary(detail) }
                    Text("\(rank) / \(limit)").font(.headline.monospacedDigit()).foregroundStyle(IskraStyle.cyan)
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<limit, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(index < rank ? IskraStyle.cyan : IskraStyle.line)
                        .frame(height: 7)
                }
            }
            .accessibilityHidden(true)
            Label(next.gameLocalized, systemImage: blocked ? "lock.fill" : "arrow.right.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(blocked ? IskraStyle.gold : IskraStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("runBlueprintNextStep")
    }

    private func junction<Content: View>(active: Bool, last: Bool, @ViewBuilder content: () -> Content) -> some View {
        let color = active ? IskraStyle.cyan : IskraStyle.secondary
        return content()
            .padding(.vertical, 4)
            .padding(.leading, 25)
            .background(alignment: .leading) {
                Canvas { context, size in
                    let middle = size.height / 2
                    var rail = Path()
                    rail.move(to: CGPoint(x: 6, y: 0))
                    rail.addLine(to: CGPoint(x: 6, y: last ? middle : size.height))
                    rail.move(to: CGPoint(x: 6, y: middle))
                    rail.addLine(to: CGPoint(x: size.width, y: middle))
                    context.stroke(rail, with: .color(color.opacity(0.7)), lineWidth: 1.5)
                    let dot = Path(ellipseIn: CGRect(x: 1, y: middle - 5, width: 10, height: 10))
                    context.fill(dot, with: .color(active ? color : IskraStyle.background))
                    context.stroke(dot, with: .color(color), lineWidth: 1.5)
                }
                .frame(width: 25)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    private func routeButton(_ node: Node, icon: String, detail: String,
                             blocked: Bool, complete: Bool = false) -> some View {
        Button {
            if let existing = path.firstIndex(of: node) { path = Array(path.prefix(through: existing)) }
            else { path.append(node) }
        } label: {
            HStack(spacing: 8) {
                artwork(icon, size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(node.title.gameLocalized).font(.subheadline.weight(.semibold))
                    secondary(detail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if blocked || complete {
                    Image(systemName: blocked ? "lock.fill" : "checkmark.circle.fill")
                        .foregroundStyle(blocked ? IskraStyle.gold : IskraStyle.cyan)
                        .accessibilityLabel((blocked ? "Закрыто" : "Достигнуто").gameLocalized)
                }
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func goalButton(_ progress: BuildGoalProgress) -> some View {
        if map.canSetGoal, progress.status == .active {
            let selected = map.goal?.goal == progress.goal
            Button { rejected = !selectGoal(progress.goal) } label: {
                Label((selected ? "Цель выбрана" : "Сделать целью сборки").gameLocalized,
                      systemImage: selected ? "checkmark.circle.fill" : "scope")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(PanelAction())
            .disabled(selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("runBlueprintGoal-\(progress.goal.id)")
        }
    }

    private func section(_ title: String, count: String? = nil) -> some View {
        HStack(spacing: 9) {
            Text(title.gameLocalized).font(.headline)
            Rectangle().fill(IskraStyle.line).frame(height: 1)
            if let count { Text(count).font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(IskraStyle.cyan) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func statusLine(_ title: String, status: BuildGoalProgress.Status) -> some View {
        HStack(spacing: 8) {
            Text(title.gameLocalized).font(.subheadline.weight(.semibold))
            if status == .complete {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(IskraStyle.cyan).accessibilityLabel("Достигнуто")
            } else if locked(status) {
                Image(systemName: "lock.fill").foregroundStyle(IskraStyle.gold).accessibilityLabel("Закрыто")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func locked(_ status: BuildGoalProgress.Status) -> Bool { status == .locked || status == .unavailable }

    private func secondary(_ text: String) -> some View {
        Text(text.gameLocalized)
            .font(.footnote)
            .foregroundStyle(IskraStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func artwork(_ name: String, size: CGFloat = 40) -> some View {
        let prefix = "module-icon-"
        let part = name.hasPrefix(prefix) ? ChassisPart(rawValue: String(name.dropFirst(prefix.count))) : nil
        let image = part.flatMap { ChassisArt.portraitModel(robot: robot, module: chassis[$0], heading: $0 == .back ? 3 : 7) }
        return (image ?? ModelPreview.mark(name)).frame(width: size, height: size).accessibilityHidden(true)
    }

    private func moduleIcon(_ id: ChassisPart) -> String { "module-icon-\(id.rawValue)" }

    private func mk(_ rank: Int) -> String {
        guard rank > 0 else { return "База".gameLocalized }
        let code = [1: "I", 2: "II", 3: "III", 4: "IV", 5: "V"][rank] ?? String(rank)
        return String(localized: "МК-\(code)")
    }
}

/// An installed drive can replace either half of a build. Keep its silhouette
/// consistent on the HUD, in the diagram and on the selected result.
@MainActor
struct DriveBadge: View {
    let title: LocalizedStringKey
    let unit: LiveMixedHeroFit.Retrofit
    let robot: RobotID
    let chassis: ChassisBuild?
    let gear: RobotLoadout?

    var body: some View {
        Label {
            Text(title)
        } icon: {
            ModelLibrary.shared.drive(unit, robot: robot, chassis: chassis, gear: gear)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
    }
}
