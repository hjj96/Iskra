import Foundation
import IskraCore
import SwiftUI
import UIKit
@MainActor
struct ArmoryRigModel: View {
    let robot: RobotID
    let chassis: ChassisBuild
    let loadout: RobotLoadout
    let selected: MountSlot?
    var showsMounts = true
    var fixedHeading: Int?
    var motion: GameMotionPreference = .system
    var previewBase: RobotLoadout? = nil
    let select: (MountSlot) -> Void
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var sampleTime: Double?
    @State private var playback: Task<Void, Never>?
    @State private var activeInstallation: WeaponFitting?

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var installation: WeaponFitting? {
        guard let selected, let previewBase, scenePhase == .active, !reduceMotion, !voiceOver else { return nil }
        return .preview(before: previewBase, after: loadout, at: selected)
    }

    private func playInstallation(_ stage: WeaponFitting?) async {
        guard var current = stage else { activeInstallation = nil; return }
        // This local clock never advances the run. A new selection cancels
        // this task, so no frame can seat an earlier selection afterwards.
        var last = ProcessInfo.processInfo.systemUptime
        activeInstallation = current
        while !current.isComplete {
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard !Task.isCancelled else { return }
            let now = ProcessInfo.processInfo.systemUptime
            current.advance(seconds: min(1.0 / 24, now - last))
            last = now
            activeInstallation = current
        }
    }

    private var heading: Int {
        fixedHeading ?? Self.defaultHeading(for: selected)
    }

    static func defaultHeading(for slot: MountSlot?) -> Int {
        switch slot {
        case .back: return 3
        case .shR, .armR: return 1
        case .chest: return 0
        default: return 7
        }
    }

    private var rocket: EquippedWeapon? {
        guard showsMounts, let selected, let mount = loadout[selected], mount.weapon == .missiles else { return nil }
        return mount
    }

    private var reduceMotion: Bool { motion.reducesMotion(system: systemReducesMotion) }

    var body: some View {
        let sample = sampleTime.flatMap { time in
            rocket.map { WorkshopModuleSample(subject: .rocket($0), time: time, reduceMotion: reduceMotion) }
        }
        let change = installation
        let live = change.flatMap { first -> WeaponFitting? in
            guard let stage = activeInstallation, stage.after == first.after,
                  stage.before == first.before, stage.mount.slot == first.mount.slot else { return first }
            return stage.isComplete ? nil : stage
        }
        WorkshopAssemblySurface(robot: robot, chassis: chassis, loadout: live?.loadout ?? loadout, heading: heading,
                                moduleSample: sample, installation: live) { size, projection in
            if showsMounts && !dynamicTypeSize.isAccessibilitySize {
                let markers = mountMarkers(in: size, projection: projection)
                Canvas { context, _ in
                    for marker in markers where marker.center != marker.socket {
                        var line = Path()
                        line.move(to: marker.socket)
                        line.addLine(to: marker.center)
                        let color = marker.slot == selected ? IskraStyle.cyan : IskraStyle.ink.opacity(0.7)
                        context.stroke(line, with: .color(color), lineWidth: 1)
                        let dot = CGRect(x: marker.socket.x - 2, y: marker.socket.y - 2, width: 4, height: 4)
                        context.fill(Path(ellipseIn: dot), with: .color(color))
                    }
                }
                .opacity(1 - 0.93 * (live?.focus ?? 0))
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                ForEach(markers, id: \.slot) { marker in
                    pin(marker.slot, weapon: loadout[marker.slot])
                        .opacity(1 - 0.86 * (live?.focus ?? 0))
                        .position(marker.center)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if rocket != nil && live == nil {
                WorkshopModuleDemoButton(action: play)
                    .padding(7)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Модель робота \(robot.data.name)")
        .task(id: change) { await playInstallation(change) }
        .onChange(of: rocket) { _, _ in stop() }
        .onChange(of: heading) { _, _ in stop() }
        .onChange(of: robot) { _, _ in stop() }
        .onChange(of: chassis) { _, _ in stop() }
        .onChange(of: reduceMotion) { _, _ in stop() }
        .onChange(of: scenePhase) { _, value in if value != .active { stop() } }
        .onDisappear(perform: stop)
    }

    private func play() {
        if reduceMotion {
            sampleTime = sampleTime == nil ? 0.30 : nil
            return
        }
        stop()
        playback = Task { @MainActor in
            for frame in 0..<26 {
                guard !Task.isCancelled else { return }
                sampleTime = Double(frame) / 30
                try? await Task.sleep(for: .milliseconds(33))
            }
            if !Task.isCancelled { sampleTime = nil }
        }
    }

    private func stop() {
        playback?.cancel()
        playback = nil
        sampleTime = nil
    }

    private func mountMarkers(in size: CGSize, projection: WorkshopAssemblyProjection) -> [Marker] {
        var result: [Marker] = []
        // Half-step candidates also cover gaps between already placed targets.
        // Each candidate must still clear the full 44 pt hit area.
        func candidates(_ dimension: CGFloat) -> [CGFloat] {
            let end = max(22, dimension - 22)
            return Array(stride(from: CGFloat(22), to: end, by: 22)) + [end]
        }
        let rows = candidates(size.height)
        let stagePositions = candidates(size.width).flatMap { x in
            rows.map { CGPoint(x: x, y: $0) }
        }
        let anchors = MountSlot.allCases.compactMap { slot in
            projection.weaponSocket(slot).map { (slot, $0) }
        }
        for (slot, socket) in anchors {
            // Leave the physical fitting visible. Fan out using the *projected*
            // side so left and right also work when looking at the back.
            let dx: CGFloat = socket.x < size.width / 2 ? -46 : 46
            let dy: CGFloat = (slot == .armL || slot == .armR || slot == .chest) ? 46 : -46
            let vertical = slot == .chest || slot == .back
            let across = CGPoint(x: dx, y: 0), along = CGPoint(x: 0, y: dy)
            let offsets: [CGPoint] = [vertical ? along : across, .init(x: dx, y: dy),
                                      vertical ? across : along, .init(x: -dx, y: dy), .init(x: dx, y: -dy)]
            let positions = offsets.map { offset in
                CGPoint(x: min(size.width - 22, max(22, socket.x + offset.x)),
                        y: min(size.height - 22, max(22, socket.y + offset.y)))
            }
            let available: (CGPoint) -> Bool = { position in
                if rocket != nil, position.x > size.width - 188, position.y > size.height - 73 { return false }
                return result.allSatisfy { abs(position.x - $0.center.x) >= 44 || abs(position.y - $0.center.y) >= 44 }
            }
            func clearOfHardware(_ point: CGPoint) -> Bool {
                available(point) && anchors.allSatisfy { _, anchor in
                    hypot(point.x - anchor.x, point.y - anchor.y) >= 26
                }
            }
            let center = positions.first(where: clearOfHardware) ?? stagePositions.filter(clearOfHardware).min { first, second in
                hypot(first.x - socket.x, first.y - socket.y) < hypot(second.x - socket.x, second.y - socket.y)
            } ?? positions.first(where: available) ?? stagePositions.first(where: available) ?? positions[0]
            result.append(Marker(slot: slot, socket: socket, center: center))
        }
        return result
    }

    private func pin(_ slot: MountSlot, weapon: EquippedWeapon?) -> some View {
        let isSelected = selected == slot
        let color = isSelected ? IskraStyle.cyan : IskraStyle.ink
        return Button {
            select(slot)
        } label: {
            Image(systemName: weapon == nil ? "plus" : "circle.hexagongrid.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(IskraStyle.background.opacity(0.9), in: Circle())
                .overlay(Circle().strokeBorder(color.opacity(isSelected ? 1 : 0.62), lineWidth: isSelected ? 2 : 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.displayName.gameLocalized)
        .accessibilityValue(mountValue(weapon))
        .accessibilityHint("Открывает список совместимых орудий")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("model-slot-\(slot.rawValue)")
    }

    private func mountValue(_ weapon: EquippedWeapon?) -> String {
        guard let weapon else { return "Свободно".gameLocalized }
        guard let variant = weapon.variantDefinition else { return weapon.displayName.gameLocalized }
        return "\(weapon.displayName.gameLocalized), \(variant.name.gameLocalized)"
    }

    private struct Marker {
        let slot: MountSlot
        let socket: CGPoint
        let center: CGPoint
    }
}

struct WorkshopModuleDemoButton: View {
    var identifier = "workshopModuleDemo"
    var title = "Показать работу узла"
    var compact = false
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "play.fill")
                if !compact && !dynamicTypeSize.isAccessibilitySize {
                    Text(title.gameLocalized)
                }
            }
                .font(.caption.weight(.semibold))
                .foregroundStyle(IskraStyle.ink)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .background(IskraStyle.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(IskraStyle.line))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title.gameLocalized)
        .accessibilityIdentifier(identifier)
    }
}

@MainActor
struct WorkshopAssemblySurface<Overlay: View>: View {
    let robot: RobotID
    let chassis: ChassisBuild
    let loadout: RobotLoadout
    let heading: Int
    var locomotion: ChassisGait.Pose? = nil
    var spiderMotion: SpiderGaitPose? = nil
    var serpentinePreviewTime: Double? = nil
    var fitsAllHeadings = false
    var moduleSample: WorkshopModuleSample? = nil
    var inspectingArms = false
    var stage: HangarStagePose? = nil
    var installation: WeaponFitting? = nil
    @ViewBuilder let overlay: (CGSize, WorkshopAssemblyProjection) -> Overlay

    @StateObject private var sceneOwner = AssemblySceneOwner()
    private var scene: WorkshopAssemblyScene { sceneOwner.scene }
    @State private var projection: WorkshopAssemblyProjection?
    @State private var unavailable = false


    @State private var revision:UInt64=0

    static func portrait(robot: RobotID, chassis: ChassisBuild, loadout: RobotLoadout) -> UIImage? {
        let size = CGSize(width: 480, height: 420)
        let scene = WorkshopAssemblyScene()
        let input = WorkshopAssemblyScene.Input(robot: robot, chassis: chassis, loadout: loadout, heading: 7,
                                               locomotion: nil, spiderMotion: nil)
        guard scene.show(input, size: size) != nil else { return nil }

        guard let gpu=IskraMetal.shared else {return nil}
        return MetalStage(gpu).portrait(scene.frame,size:size)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let input = WorkshopAssemblyScene.Input(robot: robot, chassis: chassis, loadout: loadout, heading: heading,
                                                    locomotion: locomotion, spiderMotion: spiderMotion,
                                                    serpentinePreviewTime: serpentinePreviewTime,
                                                    fitsAllHeadings: fitsAllHeadings, moduleSample: moduleSample,
                                                    inspectingArms: inspectingArms, stage: stage, installation: installation)
            ZStack {
                BlueprintGrid()

                MetalPortraitView(frame:scene.frame,revision:revision)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                if let projection {
                    overlay(size, projection)
                } else if unavailable {
                    Text("Вид модели недоступен")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                }
            }
            .onChange(of: input, initial: true) { _, value in show(value, size: size) }
            .onChange(of: size) { _, value in show(input, size: value) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .circular))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .circular)
                .strokeBorder(IskraStyle.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func show(_ input: WorkshopAssemblyScene.Input, size: CGSize) {
        projection = scene.show(input, size: size)

        revision &+= 1
        unavailable = projection == nil && size.width > 24 && size.height > 32
    }
}

@MainActor
private final class AssemblySceneOwner: ObservableObject {
    let scene = WorkshopAssemblyScene()
}
