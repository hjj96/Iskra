import IskraCore
import SwiftUI
import UIKit

@MainActor
struct AbilityIndexView: View {
    let openTrials: () -> Void
    let openDevelopment: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var section: AbilityIndexSection?

    var body: some View {
        let matches = matchingEntries
        let groups = Dictionary(grouping: matches, by: \.section)
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                if matches.isEmpty {
                    ContentUnavailableView("Ничего не найдено", systemImage: "magnifyingglass")
                        .accessibilityIdentifier("abilitySearchEmpty")
                } else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(AbilityIndexSection.allCases) { group in
                            if let entries = groups[group] {
                                sectionContent(group, entries: entries)
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
    }

    private static let localizedSearchIndex = AbilityIndexCatalog.entries.map { entry in
        let details = entry.details.flatMap { [$0.title, $0.text] }
        let text = ([entry.title, entry.summary, entry.context ?? ""] + details)
            .map(\.gameLocalized)
            .joined(separator: " ")
            .replacingOccurrences(of: "-", with: " ")
        return (entry, text)
    }

    private var matchingEntries: [AbilityIndexEntry] {
        let sourceMatches = AbilityIndexCatalog.search(query, in: section)
        let terms = query.replacingOccurrences(of: "-", with: " ").split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty, Bundle.main.preferredLocalizations.first == "en" else { return sourceMatches }
        let sourceIDs = Set(sourceMatches.map(\.id))
        return Self.localizedSearchIndex.compactMap { entry, text in
            guard section == nil || entry.section == section else { return nil }
            return sourceIDs.contains(entry.id) || terms.allSatisfy { text.localizedStandardContains(String($0)) }
                ? entry : nil
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Text("Модули и способности")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("abilityIndex")
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconAction())
                    .accessibilityLabel("Закрыть")
            }

            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                searchField
                sectionMenu
            }
            let tools = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                : AnyLayout(HStackLayout(spacing: 8))
            tools {
                Button {
                    searchFocused = false
                    openDevelopment()
                } label: {
                    Label("Дерево развития", systemImage: "arrow.triangle.branch")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("openAbilityDevelopment")
                Button(action: openTrials) {
                    Label("Быстрые испытания", systemImage: "bolt.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("abilityIndexQuickTrials")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 23)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityHidden(true)
            TextField("Найти способность", text: $query)
                .font(.subheadline)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
                .accessibilityLabel("Поиск по способностям")
                .accessibilityIdentifier("abilitySearch")
            if !query.isEmpty {
                Button {
                    query = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(IskraStyle.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 44)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
    }

    private var sectionMenu: some View {
        Menu {
            Picker("Раздел", selection: $section) {
                Text("Все разделы").tag(nil as AbilityIndexSection?)
                ForEach(AbilityIndexSection.allCases) { choice in
                    Label(choice.title.gameLocalized, systemImage: choice.symbol).tag(Optional(choice))
                }
            }
        } label: {
            Label("Разделы", systemImage: "line.3.horizontal.decrease")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(section == nil ? IskraStyle.ink : IskraStyle.cyan)
                .padding(.horizontal, 11)
                .frame(minHeight: 44)
                .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        }
        .accessibilityLabel("Раздел способностей")
        .accessibilityValue((section?.title ?? "Все разделы").gameLocalized)
        .accessibilityIdentifier("abilitySectionFilter")
    }

    private func sectionContent(_ group: AbilityIndexSection, entries: [AbilityIndexEntry]) -> some View {
        Section {
            ForEach(entries) { entry in
                entryCard(entry)
            }
        } header: {
            Text(group.title.gameLocalized)
                .font(.headline)
                .foregroundStyle(IskraStyle.cyan)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func entryCard(_ entry: AbilityIndexEntry) -> some View {
        Group {
            if entry.details.isEmpty {
                entryLabel(entry)
            } else {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(entry.details.indices, id: \.self) { index in
                            let detail = entry.details[index]
                            VStack(alignment: .leading, spacing: 3) {
                                Text(detail.title.gameLocalized).font(.footnote.weight(.semibold))
                                Text(detail.text.gameLocalized).font(.footnote).foregroundStyle(IskraStyle.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
                } label: {
                    entryLabel(entry)
                }
                .tint(IskraStyle.cyan)
            }
        }
        .padding(11)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityIdentifier("ability-\(entry.id)")
    }

    private func entryLabel(_ entry: AbilityIndexEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            thumbnail(entry)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title.gameLocalized)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(IskraStyle.ink)
                if let context = entry.context {
                    Text(context.gameLocalized)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(entry.rarity.map { Color(hex: $0.colorHex) } ?? IskraStyle.cyan)
                }
                Text(entry.summary.gameLocalized)
                    .font(.footnote)
                    .foregroundStyle(IskraStyle.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func thumbnail(_ entry: AbilityIndexEntry) -> some View {
        let tint = entry.colorHex.map { Color(hex: $0) } ?? IskraStyle.cyan
        let marks = switch entry.rarity {
        case .rare: 1
        case .epic: 2
        case .legendary: 3
        case .standard, nil: 0
        }
        return VStack(spacing: 2) {
            Group {
                if let icon = AbilityIndexPortrait.image(for: entry) {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: entry.section.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if marks > 0 {
                HStack(spacing: 2) {
                    ForEach(0..<marks, id: \.self) { _ in
                        Capsule().fill(tint).frame(width: 4, height: 3)
                    }
                }
            }
        }
        .padding(4)
        .frame(width: 48, height: 48)
        .background(IskraStyle.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(tint.opacity(marks > 0 ? 0.62 : 0.2), lineWidth: 1)
        }
    }
}

@MainActor
private enum AbilityIndexPortrait {
    static func image(for entry: AbilityIndexEntry) -> UIImage? {
        switch entry.artwork {
        case .branch(let part, let branch, let rank):
            let heading = part == .back ? 3 : 7
            let key = "chassis-part-iskra-\(part.rawValue)-\(rank)\(branch.rawValue)-\(heading)"
            if part == .head || part == .arms || part == .core || part == .legs {
                let variant = entry.rarity.flatMap { rarity in
                    part.chassisDefinition.branch(branch)?.variants.first { $0.rarity == rarity }?.id
                }
                if let module = ChassisModule(part: part, rank: rank, branch: branch, variant: variant),
                   let portrait = ChassisArt.portraitImage(robot: .iskra, module: module, heading: heading) {
                    return portrait
                }
                if part == .head {
                    let edition = entry.rarity.flatMap { HeadRigArt.image(named: key + "~\($0.rawValue)") }
                    if let portrait = edition ?? HeadRigArt.image(named: key) { return portrait }
                }
            }
            return BattleChassisPresentation.editionImage(for: key, rarity: entry.rarity)
                ?? UIImage(named: key)
                ?? UIImage(named: "ability-archive-\(part.rawValue)-\(branch.rawValue)")
        case .weaponEdition(let weapon, let variant):
            let stage = Armory.stage(at: weapon.definition.variantMinimumLevel ?? 1)
            return UIImage(named: weapon.editionIconName(variant))
                ?? UIImage(named: weapon.iconName(stage: stage))
        case nil:
            return entry.iconName.flatMap { UIImage(named: $0) }
        }
    }
}
