import IskraCore
import SwiftUI

@MainActor
final class GameSettingsStore: ObservableObject {
    @Published private(set) var value: GameSettings
    private let storage: GameSettingsStorage

    init(storage: GameSettingsStorage = .init()) {
        self.storage = storage
        value = storage.load()
    }

    func setMusicVolume(_ volume: Double) {
        var next = value
        next.setMusicVolume(volume)
        update(next)
    }

    func setEffectsVolume(_ volume: Double) {
        var next = value
        next.setEffectsVolume(volume)
        update(next)
    }

    func setMotion(_ motion: GameMotionPreference) {
        var next = value
        next.motion = motion
        update(next)
    }

    private func update(_ next: GameSettings) {
        guard next != value else { return }
        storage.save(next)
        value = next
    }
}

@MainActor
struct SettingsView: View {
    @ObservedObject var settings: GameSettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(IskraStyle.line)
            ScrollView {
                VStack(spacing: 12) {
                    VStack(spacing: 12) {
                        volumeControl("Музыка", id: "musicVolume", value: Binding(
                            get: { settings.value.musicVolume }, set: { settings.setMusicVolume($0) }
                        ))
                        Divider().overlay(IskraStyle.line)
                        volumeControl("Эффекты", id: "effectsVolume", value: Binding(
                            get: { settings.value.effectsVolume }, set: { settings.setEffectsVolume($0) }
                        ))
                    }
                    .padding(14)
                    .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))

                    motionPicker
                        .padding(14)
                        .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 10))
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
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Настройки")
                .font(.title2.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings")
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(IconAction())
                .accessibilityLabel("Закрыть")
        }
        .padding(.horizontal, 18)
        .padding(.top, 23)
        .padding(.bottom, 12)
    }

    private func volumeControl(_ label: String, id: String, value: Binding<Double>) -> some View {
        let percent = value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))
        return VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                Text(percent)
                    .monospacedDigit()
                    .foregroundStyle(IskraStyle.secondary)
            } label: {
                Text(label.gameLocalized).font(.subheadline.weight(.semibold))
            }
            .accessibilityHidden(true)
            Slider(value: value, in: 0...1, step: 0.05) { Text(label.gameLocalized) }
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityLabel(label.gameLocalized)
                .accessibilityValue(percent)
                .accessibilityIdentifier(id)
        }
    }

    private var motionPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Движение и вспышки")
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            Picker("Движение и вспышки", selection: Binding(
                get: { settings.value.motion }, set: { settings.setMotion($0) }
            )) {
                ForEach(GameMotionPreference.allCases, id: \.self) { motion in
                    Text(motion.title.gameLocalized).tag(motion)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(minHeight: 44)
            .accessibilityLabel("Движение и вспышки")
            .accessibilityValue(settings.value.motion.title.gameLocalized)
            .accessibilityIdentifier("gameMotion")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension GameMotionPreference {
    var title: String {
        switch self {
        case .system: "Как в системе"
        case .reduce: "Меньше"
        case .full: "Обычные"
        }
    }
}
