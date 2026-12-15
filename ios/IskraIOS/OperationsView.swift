import Foundation
import IskraCore
import SwiftUI

@MainActor
struct OperationsView: View {
    @ObservedObject var profile: PilotProfile
    let returningTo: OperationID?
    let close: () -> Void
    let launch: (OperationID) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var cardFocus: OperationID?

    var body: some View {
        let experience = OperationID.experienceMultiplier.formatted(.number.locale(Locale(identifier: "ru_RU")))
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Button(action: close) { Image(systemName: "chevron.left") }
                    .buttonStyle(IconAction())
                    .keyboardShortcut(.escape, modifiers: [])
                    .accessibilityLabel("В ангар")
                    .accessibilityIdentifier("operationsBack")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Операции")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("operationsTitle")
                    Text("Стандартная ИСКРА-7 · опыт ×\(experience)")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                }
            }
            if !profile.isSavingAvailable { TemporaryProgressNotice() }

            ScrollViewReader { reader in
                ScrollView {
                    let columns = dynamicTypeSize.isAccessibilitySize
                        ? [GridItem(.flexible())]
                        : [GridItem(.adaptive(minimum: 281), spacing: 10)]
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(OperationID.allCases) { id in
                            card(id)
                                .id(id)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear {
                    guard let returningTo else { return }
                    reader.scrollTo(returningTo, anchor: .center)
                    cardFocus = returningTo
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
        .frame(maxWidth: 1050)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IskraStyle.ink)
        .accessibilityAction(.escape, close)
    }

    private func card(_ id: OperationID) -> some View {
        let definition = id.data
        let gate = profile.progress.operationUnlockNote(for: id)
        let record = profile.progress.operationRecord(for: id)
        let sideBySide = !dynamicTypeSize.isAccessibilitySize
        let cardHeader = sideBySide
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        return VStack(alignment: .leading, spacing: 8) {
            cardHeader {
                Text(definition.map.data.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: definition.map.data.accentHex))
                if sideBySide { Spacer(minLength: 3) }
                Text("\(Int(definition.duration) / 60) мин")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(IskraStyle.secondary)
            }
            Text(definition.name)
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($cardFocus, equals: id)
            Text(definition.summary)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if record.attempts > 0 {
                OperationPersonalRecord(id: id, record: record)
            }
            Label {
                if record.clears > 0 {
                    Text("Награда получена")
                } else {
                    Text("\(OperationID.firstClearReward) лома за первое выполнение")
                }
            } icon: { FieldLootIcon(.scrap) }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(IskraStyle.gold)

            if let gate {
                Label(gate, systemImage: "lock.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(IskraStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("operationGate-\(id.rawValue)")
            } else {
                Button("Запустить") { launch(id) }
                    .buttonStyle(PrimaryAction())
                    .accessibilityLabel("Запустить «\(definition.name)»")
                    .accessibilityIdentifier("launchOperation-\(id.rawValue)")
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(IskraStyle.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("operationCard-\(id.rawValue)")
    }
}

struct OperationPersonalRecord: View {
    let id: OperationID
    let record: OperationRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Личный рекорд")
                .font(.caption.weight(.semibold))
                .foregroundStyle(IskraStyle.ink)
            Text("\(IskraStyle.elapsed(min(record.bestTime, id.data.duration))) · \(progress)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(IskraStyle.secondary)
            if record.clears > 0 {
                Text("Прочность при эвакуации \(record.bestHp.formatted(.number.precision(.fractionLength(0))))")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("operationRecord-\(id.rawValue)")
    }

    private var progress: String {
        let target = id.data.progressTarget
        let best = min(target, max(0, record.bestProgress))
        let score = "\(Int(best))/\(Int(target))"
        switch id {
        case .beacon: return "цели \(score)"
        case .intercept: return "тарелки \(score)"
        case .distributor: return "удержание \(score) с"
        }
    }
}
