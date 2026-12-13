import AVFoundation
import AVKit
import IskraCore
import SwiftUI
import UIKit

struct RunBuildShareOptions: View {
    let share: RunBuildShare
    @Environment(\.dismiss) private var dismiss
    @State private var showsCard = false
    @State private var wantsClip = false
    @State private var clip: URL?
    @State private var player: AVPlayer?
    @State private var exportFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let player {
                        VideoPlayer(player: player)
                            .aspectRatio(9 / 16.0, contentMode: .fit)
                            .frame(maxHeight: 420)
                    } else if let image = share.image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 420)
                            .accessibilityLabel("Карточка сборки")
                    }

                    Button("Поделиться карточкой") { showsCard = true }
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("shareBuildCard")
                    if let clip {
                        ShareLink(item: clip, subject: Text("Мой робот в «Искре»")) {
                            Label("Поделиться роликом", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryAction())
                        .accessibilityIdentifier("shareBuildShowcase")
                    } else if wantsClip {
                        ProgressView("Сборка ролика…")
                            .accessibilityIdentifier("buildShowcaseProgress")
                        Button("Отменить") { wantsClip = false }.buttonStyle(PanelAction())
                    } else if share.frames.count > 1 {
                        Button("Создать ролик · 9 с") { wantsClip = true }
                            .buttonStyle(PrimaryAction())
                            .accessibilityIdentifier("createBuildShowcase")
                    }
                    if exportFailed {
                        Text("Ролик не удалось сохранить. Можно повторить или отправить карточку.")
                            .font(.footnote)
                            .foregroundStyle(IskraStyle.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: 450)
                .frame(maxWidth: .infinity)
            }
            .background(IskraStyle.background.ignoresSafeArea())
            .navigationTitle("Поделиться роботом")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } }
            }
            .sheet(isPresented: $showsCard) { RunBuildShareActivity(share: share) }
            .task(id: wantsClip) {
                guard wantsClip else { return }
                exportFailed = false
                do {
                    let url = try await RunBuildVideo.export(frames: share.frames, location: share.location)
                    try Task.checkCancellation()
                    clip = url
                    player = AVPlayer(url: url)
                } catch is CancellationError {
                    return
                } catch {
                    exportFailed = true
                }
                wantsClip = false
            }
            .onDisappear { player?.pause() }
        }
    }
}

private struct RunBuildShowcaseCard: View {
    let frame: BuildShowcaseHistory.Frame
    let location: String
    let caption: String
    let step: Int
    let count: Int
    let portrait: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ПРОТОКОЛ «ИСКРА»")
                .font(.caption.monospaced().weight(.bold))
                .tracking(2.4)
                .foregroundStyle(IskraStyle.cyan)
            Text(frame.robot.data.name.gameLocalized)
                .font(.system(size: 38, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(location.gameLocalized)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .lineLimit(2)
            ZStack {
                BlueprintGrid()
                if let portrait {
                    Image(uiImage: portrait)
                        .resizable()
                        .scaledToFit()
                        .padding(18)
                } else {
                    VStack(spacing: 12) {
                        Image("robot-\(frame.robot.rawValue)")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 128, height: 128)
                        HStack(spacing: 4) {
                            ForEach(frame.loadout.weapons, id: \.slot) { mount in
                                WeaponThumbnail(name: mount.workshopIconName, size: 36, rarity: mount.variantDefinition?.rarity)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(IskraStyle.line) }
            Text(caption.gameLocalized)
                .font(.title2.weight(.bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(height: 58, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(0..<count, id: \.self) { position in
                    Capsule().fill(position <= step ? IskraStyle.cyan : IskraStyle.line)
                        .frame(height: 3)
                }
            }
            Text(IskraStyle.elapsed(frame.elapsed))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(IskraStyle.secondary)
        }
        .padding(25)
        .frame(width: 360, height: 640)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
    }
}

enum RunBuildVideo {
    @MainActor
    static func export(frames: [BuildShowcaseHistory.Frame], location: String) async throws -> URL {
        guard (2...6).contains(frames.count) else { throw ExportError.unavailable }
        var images: [CGImage] = []
        for (index, frame) in frames.enumerated() {
            try Task.checkCancellation()
            let portrait = WorkshopAssemblySurface<EmptyView>.portrait(robot: frame.robot, chassis: frame.chassis,
                                                                       loadout: frame.loadout)
            let card = RunBuildShowcaseCard(frame: frame, location: location, caption: caption(at: index, frames: frames),
                                           step: index, count: frames.count, portrait: portrait)
                .environment(\.dynamicTypeSize, .medium)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: card)
            renderer.scale = 2
            guard let image = renderer.cgImage else { throw ExportError.unavailable }
            images.append(image)
            await Task.yield()
        }
        let output = try outputURL()
        let cards = images
        let task = Task.detached(priority: .userInitiated) { try await BuildShowcaseMovie.write(cards, to: output) }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        return output
    }

    private static func caption(at index: Int, frames: [BuildShowcaseHistory.Frame]) -> String {
        if index == 0 { return "Стартовая сборка" }
        if index == frames.count - 1 { return "Итог вылазки" }
        let previous = frames[index - 1], current = frames[index]
        if let drive = current.chassis.hammerDrive, drive != previous.chassis.hammerDrive {
            return String(localized: "Привод Молота · \(drive.title.gameLocalized)")
        }
        if let drive = current.chassis.snakeDrive, drive != previous.chassis.snakeDrive {
            return String(localized: "Хвост Змея · \(drive.title.gameLocalized)")
        }
        if let drive = current.chassis.spiderDrive, drive != previous.chassis.spiderDrive {
            return String(localized: "Паутина Арахны · \(drive.title.gameLocalized)")
        }
        if let mount = current.loadout.weapons.first(where: { weapon in
            let old = previous.loadout[weapon.slot]
            return old?.weapon != weapon.weapon || old?.stage != weapon.stage ||
                   old?.evolution != weapon.evolution || old?.variant != weapon.variant
        }) {
            return mount.displayName
        }
        if let part = ChassisPart.allCases.first(where: { previous.chassis[$0] != current.chassis[$0] }) {
            return part.displayName
        }
        return "Новая конфигурация"
    }

    private static func outputURL() throws -> URL {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("IskraBuildShowcases", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let oldest = Date().addingTimeInterval(-86_400)
        let cached = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in cached where file.pathExtension == "mp4" {
            if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < oldest {
                try? manager.removeItem(at: file)
            }
        }
        return directory.appendingPathComponent("Iskra-\(UUID().uuidString).mp4")
    }

    private enum ExportError: Error { case unavailable }
}
