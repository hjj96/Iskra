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
    @State private var expandedID: String?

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
        .onChange(of: query) { _, _ in expandedID = nil }
        .onChange(of: section) { _, _ in expandedID = nil }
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
        let expanded = Binding<Bool>(
            get: { expandedID == entry.id },
            set: { open in
                if open {
                    searchFocused = false
                    expandedID = entry.id
                } else if expandedID == entry.id {
                    expandedID = nil
                }
            }
        )
        return DisclosureGroup(isExpanded: expanded) {
            if expandedID == entry.id {
                VStack(alignment: .leading, spacing: 10) {
                    AbilityInspection(item: ModelLibrary.shared.ability(entry))
                        .id(entry.id)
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
            }
        } label: {
            entryLabel(entry)
        }
        .tint(IskraStyle.cyan)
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
            ModelLibrary.shared.ability(entry)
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
private struct AbilityInspection: View {
    let item: ModelPreview
    @State private var bearing: Double = 0
    @GestureState private var offset: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            turnButton(-1)
            item.unveiling().rotated(bearing + Double(offset) * 0.015)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
                .contentShape(Rectangle())
                .simultaneousGesture(turn)
            turnButton(1)
        }
        .padding(.horizontal, 3)
        .frame(height: 156)
        .background { BlueprintGrid().allowsHitTesting(false) }
        .background(IskraStyle.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func turnButton(_ direction: Int) -> some View {
        Button {
            rotate(by: Double(direction) * .pi / 4)
        } label: {
            Image(systemName: direction < 0 ? "rotate.left" : "rotate.right")
        }
        .buttonStyle(IconAction())
        .accessibilityLabel((direction < 0 ? "Повернуть влево" : "Повернуть вправо").gameLocalized)
        .accessibilityIdentifier(direction < 0 ? "abilityRotateLeft" : "abilityRotateRight")
    }

    private func rotate(by amount: Double) {
        bearing = (bearing + amount).truncatingRemainder(dividingBy: 2 * .pi)
    }

    // Let the parent scroll through long descriptions on a vertical swipe.
    private var turn: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($offset) { drag, value, _ in
                let t = drag.translation
                value = abs(t.width) > abs(t.height) ? t.width : 0
            }
            .onEnded { drag in
                let t = drag.translation
                guard abs(t.width) > abs(t.height) else { return }
                rotate(by: Double(t.width) * 0.015)
            }
    }
}
