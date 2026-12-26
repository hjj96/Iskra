import Foundation
import IskraCore
import SwiftUI

@MainActor
struct WorkshopArenaPickerView: View {
    let launch: (SupplementalSectorID) -> Void

    @State private var selected = SupplementalSectorID.foundry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        let arena = selected.definition
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if dynamicTypeSize.isAccessibilitySize { arenaPicker.pickerStyle(.menu) }
                    else { arenaPicker.pickerStyle(.segmented) }
                    Text(arena.name)
                        .font(.headline.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("workshopArenaTitle")
                    Text("Заберите груз и активируйте маяк.")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                    WorkshopArenaPreview(sector: selected, animated: true)
                        .frame(height: 212)
                    VStack(alignment: .leading, spacing: 7) {
                        Label(arena.route.beaconName, systemImage: "diamond.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(IskraStyle.secondary)
                        Label("Груз", systemImage: "square.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(IskraStyle.gold)
                    }
                    Text(guidance)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("workshopArenaGuidance")
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)

            Button("В бой", action: { launch(selected) })
                .buttonStyle(PrimaryAction())
                .accessibilityHint(arena.name)
                .accessibilityIdentifier("launchWorkshopArena-\(selected.rawValue)")
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { headingFocused = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Арены полигона")
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("workshopArenaPicker")
                .accessibilityFocused($headingFocused)
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(IconAction())
                .accessibilityLabel("Закрыть")
                .accessibilityIdentifier("closeWorkshopArenas")
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
        .padding(.top, 21)
    }

    private var arenaPicker: some View {
        Picker("Арена", selection: $selected) {
            ForEach(SupplementalSectorID.allCases) { arena in
                Text(arena == .foundry ? "Литейная" : "Док").tag(arena)
            }
        }
        .accessibilityIdentifier("workshopArenaChoices")
    }

    private var guidance: String {
        switch selected {
        case .foundry: "Заштрихованная половина плиты скоро ударит. Перейдите за шов или выйдите за обод."
        case .dock: "Створки перекрывают проходы по очереди. Выберите открытый проход или обойдите створки сбоку."
        }
    }
}

@MainActor
struct WorkshopArenaPreview: View {
    let sector: SupplementalSectorID
    let animated: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @State private var room: SpatialRouteBriefing?
    @State private var start = Date()

    var body: some View {
        let quiet = !animated || reduceMotion || voiceOver || scenePhase != .active
        GeometryReader { proxy in
            if let room, room.sector == sector {
                TimelineView(.animation(minimumInterval: 1.0 / 24, paused: quiet)) { clock in
                    let frame = room.pose(size: proxy.size, elapsed: clock.date.timeIntervalSince(start), quiet: quiet)
                    MetalPortraitView(frame: frame, revision: frame.revision)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .background(Color(hex: sector.definition.palette.groundHex))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(hex: sector.definition.palette.gridMajorHex), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .task(id: sector) {
            let briefing = SpatialRouteBriefing(sector)
            await briefing.prepare()
            guard !Task.isCancelled else { return }
            start = Date()
            room = briefing
        }
    }
}
