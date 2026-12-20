import IskraCore
import SwiftUI
import UIKit

@MainActor
struct RunBuildShare: Identifiable {
    let id: UUID
    let code: String
    let image: UIImage?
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

        let portrait = WorkshopAssemblySurface<EmptyView>.portrait(robot: build.robot, chassis: build.chassis,
                                                                   loadout: build.loadout)
        let renderer = ImageRenderer(content: RunBuildShareCard(build: build, result: result, portrait: portrait)
            .environment(\.dynamicTypeSize, .medium)
            .environment(\.colorScheme, .dark))
        renderer.scale = 3
        image = renderer.uiImage
    }
}

@MainActor
struct RunBuildShareActivity: UIViewControllerRepresentable {
    let share: RunBuildShare

    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = [share.code]
        if let image = share.image { items.insert(image, at: 0) }
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct RunBuildShareCard: View {
    let build: WorkshopRunBuild
    let result: BattleResult
    let portrait: UIImage?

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
                if let portrait {
                    Image(uiImage: portrait)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                } else {
                    HStack {
                        ForEach(build.loadout.weapons, id: \.slot) { mount in
                            WeaponThumbnail(name: mount.workshopIconName, size: 36, rarity: mount.variantDefinition?.rarity)
                        }
                    }
                }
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
                Label("Привод Молота · \(drive.title.gameLocalized)", systemImage: "gearshape")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IskraStyle.gold)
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
