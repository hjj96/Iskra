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
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var quiet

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
                        ProgressView("Сборка ролика…", value: progress)
                            .accessibilityIdentifier("buildShowcaseProgress")
                        Button("Отменить") { wantsClip = false }.buttonStyle(PanelAction())
                    } else if share.sequence != nil {
                        Button("Создать ролик · 9 с") { wantsClip = true }
                            .buttonStyle(PrimaryAction())
                            .accessibilityIdentifier("createBuildShowcase")
                    }
                    if let invite = share.invitation {
                        ShareLink(item: invite.url, subject: Text("Вызов в «Искре»")) {
                            Label("Поделиться стартом", systemImage: "link")
                        }
                        .buttonStyle(PanelAction())
                        .accessibilityIdentifier("shareSortieStart")
                        Text("Друг начнёт с тем же роботом и набором волн без бонусов профиля.")
                            .font(.footnote).foregroundStyle(IskraStyle.secondary)
                            .multilineTextAlignment(.center)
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
                guard wantsClip, let sequence = share.sequence else { return }
                exportFailed = false
                progress = 0
                do {
                    let url = try await RunBuildVideo.export(sequence: sequence, location: share.location,
                                                              quiet: quiet) { progress = $0 }
                    try Task.checkCancellation()
                    clip = url
                    player = AVPlayer(url: url)
                    if !quiet { player?.play() }
                } catch is CancellationError {
                    return
                } catch {
                    exportFailed = true
                }
                wantsClip = false
            }
            .onDisappear { wantsClip = false; player?.pause() }
        }
    }
}

/// Static type and grid are rasterized once per shot. The middle of this
/// canvas is reserved for actual mesh projections, including during recoil.
private struct RunBuildShowcaseCard: View {
    let frame: BuildShowcaseHistory.Frame
    let location: String
    let caption: String
    let detail: String
    let step: Int
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("ПРОТОКОЛ «ИСКРА»").tracking(1.7)
                Spacer()
                Text(IskraStyle.elapsed(frame.elapsed))
            }
            .font(.caption.monospaced().weight(.bold))
            .foregroundStyle(IskraStyle.cyan)
            .frame(height: 27)
            Text(frame.robot.data.name.gameLocalized)
                .font(.system(size: 34, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(height: 45)
            Text(location.gameLocalized)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(height: 24)
            Spacer().frame(height: 10)
            BlueprintGrid()
                .frame(maxWidth: .infinity).frame(height: 356)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(IskraStyle.line) }
            Spacer().frame(height: 12)
            Text(caption.gameLocalized)
                .font(.title2.weight(.bold)).lineLimit(2).minimumScaleFactor(0.68)
                .frame(height: 51, alignment: .leading)
            Text(detail.gameLocalized)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(IskraStyle.secondary)
                .lineLimit(3).minimumScaleFactor(0.78)
                .frame(height: 55, alignment: .topLeading)
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule().fill(i <= step ? IskraStyle.cyan : IskraStyle.line).frame(height: 3)
                }
            }
        }
        .padding(20)
        .frame(width: 360, height: 640)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
    }
}

@MainActor
enum RunBuildVideo {
    static func export(sequence: AssemblySequence, location: String, quiet: Bool,
                       progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let painter = Painter(sequence: sequence, location: location, quiet: quiet)
        defer { painter.close() }
        let output = try outputURL()
        try await BuildShowcaseMovie.render(to: output) { frame in
            try Task.checkCancellation()
            let image = try autoreleasepool { try painter.render(frame) }
            if frame.isMultiple(of: 6) { progress(Double(frame) / Double(AssemblySequence.frameCount)) }
            return image
        }
        return output
    }

    @MainActor
    private final class Painter {
        typealias Hero = LiveHeroMeshPresentation
        let sequence: AssemblySequence
        let location: String
        let quiet: Bool
        private var plate: CGImage?
        private var step = -1
        private var envelope = CGRect.null
        private var trophy: WorkshopMovieTrophy?
        private var activeModel: BuildShowcaseHistory.Frame?
        private var activeMesh: Hero.Mesh?
        private let colorSpace = CGColorSpaceCreateDeviceRGB()

        init(sequence: AssemblySequence, location: String, quiet: Bool) {
            self.sequence = sequence
            self.location = location
            self.quiet = quiet
        }
        func close() { trophy?.close() }

        private func mesh(_ model: BuildShowcaseHistory.Frame) throws -> Hero.Mesh {
            if let activeMesh, activeModel == model { return activeMesh }
            guard let fit = LiveMixedHeroFit.match(robot: model.robot, chassis: model.chassis, loadout: model.loadout),
                  let mesh = Hero.MeshCatalog.mixedHero(for: fit, immediate: true) else { throw ExportError.unavailable }
            activeModel = model
            activeMesh = mesh
            return mesh
        }

        private func stage(_ shot: AssemblySequence.Sample, index: Int) throws {
            let frame: BuildShowcaseHistory.Frame
            let title: String, detail: String
            let next: Int
            switch shot.beat {
            case .entry:
                next = 0
                frame = sequence.start
                title = "Стартовая сборка"
                detail = frame.loadout.weapons.first?.displayName ?? frame.robot.data.name
            case .assemble(let i):
                next = 1 + i
                let cut = sequence.cuts[i]
                frame = cut.after
                title = RunBuildVideo.caption(previous: cut.before, current: cut.after)
                detail = cut.target == .form ? frame.chassis.evolutionMove?.instruction ?? frame.chassis.form.displayName
                    : frame.chassis.form.displayName
            case .action:
                next = sequence.cuts.count + 1
                frame = sequence.final
                title = frame.chassis.evolutionMove?.title ?? "Боевой режим"
                detail = frame.chassis.evolutionMove?.instruction ?? frame.loadout.weapons.first?.displayName ?? ""
            case .finish:
                next = sequence.cuts.count + 2
                frame = sequence.final
                title = "Итог вылазки"
                detail = frame.chassis.evolutionMove?.title ?? frame.chassis.form.displayName
            }
            guard next != step else { return }
            step = next
            let card = RunBuildShowcaseCard(frame: frame, location: location, caption: title, detail: detail,
                                            step: step, count: sequence.cuts.count + 3)
                .environment(\.dynamicTypeSize, .medium).environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: card)
            renderer.scale = 2
            guard let image = renderer.cgImage else { throw ExportError.unavailable }
            plate = image
            // Use one camera per cut. A moving arm must not change the
            // whole robot's scale from one video frame to the next.
            envelope = .null
            for i in stride(from: index, to: AssemblySequence.frameCount, by: 5) {
                let key = sequence.sample(index: i, quiet: quiet)
                if key.beat != shot.beat { break }
                let hero = try mesh(key.model)
                let pose = HeroAttachmentMotion.movie(key, scale: hero.scale)
                if let b = hero.project(pose).geometryBounds { envelope = envelope.union(b) }
            }
            guard !envelope.isEmpty else { throw ExportError.unavailable }
        }

        func render(_ index: Int) throws -> CGImage {
            let shot = sequence.sample(index: index, quiet: quiet)
            try stage(shot, index: index)
            let hero = try mesh(shot.model)
            let pose = HeroAttachmentMotion.movie(shot, scale: hero.scale)
            let projected = hero.project(pose)
            guard let plate, let context = CGContext(data: nil, width: 720, height: 1280, bitsPerComponent: 8,
                bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw ExportError.unavailable }
            context.draw(plate, in: CGRect(x: 0,y: 0,width: 720,height: 1280))
            let area = CGRect(x: 40,y: 316,width: 640,height: 712)
            context.addPath(CGPath(roundedRect: area, cornerWidth: 32, cornerHeight: 32, transform: nil))
            context.clip()
            let build = shot.model.chassis
            let hasDrive = build.hammerDrive != nil || build.spiderDrive != nil || build.snakeDrive != nil
            let scale = min(area.width/envelope.width, area.height/envelope.height) * (hasDrive ? 0.75 : 0.87)
            context.translateBy(x: area.midX, y: area.midY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -envelope.midX, y: -envelope.midY)
            if hasDrive, trophy == nil { trophy = WorkshopMovieTrophy() }
            let item = hasDrive ? trophy?.sample(shot, sockets: projected.sockets) : nil
            if hasDrive && item == nil { throw ExportError.unavailable }
            if let item, item.2 { context.draw(item.0, in: item.1) }
            context.saveGState()
            projected.draw(in: context)
            context.restoreGState()
            if let item, !item.2 { context.draw(item.0, in: item.1) }
            if shot.beat == .action, !quiet {
                // A short proof-of-fire tracks the real muzzles. The camera
                // always crops the rays to the blueprint window.
                context.setLineCap(.round)
                for mark in HeroAttachmentMotion.emissions(shot, sockets: projected.sockets, scale: hero.scale) {
                    context.beginPath()
                    context.move(to: mark.start)
                    context.addLine(to: mark.end)
                    context.setShadow(offset: .zero, blur: 7, color: UIColor.cyan.cgColor)
                    context.setStrokeColor(UIColor(red: 0.78, green: 0.99, blue: 1, alpha: CGFloat(mark.strength)).cgColor)
                    context.setLineWidth(1.35)
                    context.strokePath()
                }
            }
            guard let image = context.makeImage() else { throw ExportError.unavailable }
            return image
        }
    }

    private static func caption(previous: BuildShowcaseHistory.Frame, current: BuildShowcaseHistory.Frame) -> String {
        if let move = current.chassis.evolutionMove, move != previous.chassis.evolutionMove { return move.title }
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
