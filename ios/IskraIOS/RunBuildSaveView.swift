import IskraCore
import SwiftUI
import UIKit

@MainActor
struct RunBuildShare: Identifiable {
    let id: UUID
    let code: String
    private let build: WorkshopRunBuild
    private let result: BattleResult
    private let model: ModelPreview?
    let sequence: AssemblySequence?
    let invitation: SharedSortie?
    let location: String

    init?(build: WorkshopRunBuild, result: BattleResult, history: BuildShowcaseHistory, invitation: SharedSortie? = nil) {
        guard let code = try? WorkshopBlueprintExchange.code(robot: build.robot, loadout: build.loadout,
                                                              chassis: build.chassis) else { return nil }
        id = build.id
        self.code = code
        location = result.lastCombatBuild?.location.displayName ?? result.map.data.name
        let final = BuildShowcaseHistory.Frame(robot: build.robot, chassis: build.chassis, loadout: build.loadout,
                                               elapsed: result.elapsed)
        sequence = history.sequence(endingWith: final)
        self.invitation = invitation

        self.build = build
        self.result = result
        model = ModelLibrary.shared.assembly("share_" + code, robot: build.robot,
                                            build: build.chassis, gear: build.loadout)
    }

    var preview: some View {
        GeometryReader { proxy in
            let factor = min(proxy.size.width / 360, proxy.size.height / 640)
            RunBuildShareCard(build: build, result: result, portrait: model?.unveiling())
                .environment(\.dynamicTypeSize, .medium)
                .environment(\.colorScheme, .dark)
                .scaleEffect(factor)
                .position(x: proxy.size.width * 0.5, y: proxy.size.height * 0.5)
        }
        .aspectRatio(9 / 16.0, contentMode: .fit)
        .frame(maxHeight: 420)
        .accessibilityLabel("Карточка сборки")
    }

    /// The system share sheet needs an image file. Only this explicit export
    /// reads back from the GPU. The in-app card above retains a live volume.
    func exportCard() -> UIImage? {
        guard let model, let gpu = IskraMetal.shared else { return nil }
        let size = CGSize(width: 876, height: 876)
        let frame = SpatialFrame()
        model.volume.pose(in: frame, size: size)
        guard let snapshot = MetalStage(gpu).portrait(frame, size: size) else { return nil }
        let portrait = Image(uiImage: snapshot).resizable().scaledToFit()
        let renderer = ImageRenderer(content: RunBuildShareCard(build: build, result: result, portrait: portrait)
            .environment(\.dynamicTypeSize, .medium)
            .environment(\.colorScheme, .dark))
        renderer.scale = 3
        return renderer.uiImage
    }
}

@MainActor
struct RunBuildShareActivity: UIViewControllerRepresentable {
    let share: RunBuildShare

    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = [share.code]
        if let image = share.exportCard() { items.insert(image, at: 0) }
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct RunBuildShareCard<Portrait: View>: View {
    let build: WorkshopRunBuild
    let result: BattleResult
    let portrait: Portrait

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("ПРОТОКОЛ «ИСКРА»")
                .font(.caption.weight(.bold).monospaced())
                .tracking(2)
                .foregroundStyle(IskraStyle.cyan)
            Text(build.localizedNameSuggestion)
                .font(.system(size: 31, weight: .heavy))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
            Text((result.isQuickSortie ? "Быстрая вылазка" : result.map.data.name).gameLocalized)
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)

            ZStack {
                BlueprintGrid()
                portrait
                    .aspectRatio(1, contentMode: .fit)
                    .padding(12)
            }
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(IskraStyle.line) }

            HStack(spacing: 20) {
                Label(IskraStyle.elapsed(result.elapsed), systemImage: "timer")
                Label("Боссы \(result.bossesDefeated)", systemImage: "trophy")
            }
            .font(.subheadline.weight(.semibold).monospacedDigit())
            if let drive = build.chassis.hammerDrive {
                Text("Привод Молота · \(drive.title.gameLocalized)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
            } else if let drive = build.chassis.snakeDrive {
                Text("Хвост Змея · \(drive.title.gameLocalized)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.snakeDrive)
            } else if let drive = build.chassis.spiderDrive {
                Text("Паучий привод · \(drive.title.gameLocalized)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.spiderDrive)
            }
            Text("Код открывается в библиотеке сборок")
                .font(.caption)
                .foregroundStyle(IskraStyle.secondary)
        }
        .padding(22)
        .frame(width: 360, height: 640)
        .foregroundStyle(IskraStyle.ink)
        .background(IskraStyle.background)
    }
}

struct RunBuildSaveView: View {
    let build: WorkshopRunBuild
    let isSavingAvailable: Bool
    let save: (WorkshopBlueprint) -> Bool

    var body: some View {
        WorkshopBuildNameSheet(title: "Сохранить сборку вылазки", initial: build.localizedNameSuggestion,
                               isSavingAvailable: isSavingAvailable) { name in
            guard let blueprint = build.named(name) else { return false }
            return save(blueprint)
        }
    }
}

private extension WorkshopRunBuild {
    var localizedNameSuggestion: String {
        let form = (chassis.formAppearance.family?.displayName ?? "сборка").gameLocalized
        return "\(robot.data.name.gameLocalized) · \(form)"
    }
}
