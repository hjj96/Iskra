import Foundation
import IskraCore
import SpriteKit
import SwiftUI
import UIKit

struct ArmoryFrame {
    let width: CGFloat
    let height: CGFloat
    let anchorX: CGFloat
    let anchorY: CGFloat

    var bounds: CGRect {
        CGRect(x: -width * anchorX, y: -height * anchorY, width: width, height: height)
    }
}

@MainActor
enum FormAppearanceArt {
    private static let frames = load("FormFrames")
    private static let depths = load("FormDepths")

    static func key(robot: RobotID, build: ChassisBuild, heading: Int, loadout: RobotLoadout? = nil,
                    displayForm: ChassisForm? = nil) -> String? {
        let form = displayForm ?? build.form
        guard form.rawValue >= ChassisForm.assault.rawValue else { return nil }
        let appearance = build.resolvedFormAppearance
        let family = appearance.family?.rawValue ?? "base"
        let profile: ChassisFormPath = form.rawValue >= ChassisForm.colossus.rawValue ? appearance.profile : .a
        let key = "form-trim-\(robot.rawValue)-\(family)-\(form.rawValue)-\(profile.rawValue)-\(heading)"
        if appearance.family == .mirror, profile == .a, form == .omega,
           loadout?[.back]?.weapon == .rail, loadout?[.shL] != nil, loadout?[.shR] != nil,
           frames[key + "-center-rail"] != nil { return key + "-center-rail" }
        return frames[key] == nil ? nil : key
    }

    static func frame(named key: String) -> ArmoryFrame? {
        guard let values = frames[key], values.count == 4, values[0] > 0, values[1] > 0 else { return nil }
        return ArmoryFrame(width: values[0], height: values[1], anchorX: values[2], anchorY: values[3])
    }

    static func depth(of key: String) -> CGFloat { (depths[key]?.first ?? 0) * 0.002 }

    private static func load(_ name: String) -> [String: [CGFloat]] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [CGFloat]].self, from: data)) ?? [:]
    }
}

@MainActor
enum ArmoryArt {
    private static let frames = load("ArmoryFrames")
    private static let sockets = load("ArmorySockets")
    private static let depths = load("ArmoryDepths")

    static func bodyKey(robot: RobotID, heading: Int) -> String {
        "armory-body-\(robot.rawValue)-\(heading)"
    }

    static func freeArmKey(robot: RobotID, slot: MountSlot, heading: Int) -> String {
        "armory-free-\(robot.rawValue)-\(slot.rawValue)-\(heading)"
    }

    static func iconKey(for weapon: EquippedWeapon) -> String { weapon.iconName }

    static func mountKey(robot: RobotID, weapon: EquippedWeapon, heading: Int) -> String {
        let branch = weapon.evolution.flatMap { evolution in
            evolution != weapon.weapon.evolutions.first ? "-\(evolution.rawValue)" : nil
        } ?? ""
        return "armory-mount-\(robot.rawValue)-\(weapon.weapon.rawValue)-\(weapon.slot.rawValue)-\(weapon.stage)\(branch)-\(heading)"
    }

    static func frame(named name: String) -> ArmoryFrame? {
        guard let values = frames[name], values.count == 4, values[0] > 0, values[1] > 0 else { return nil }
        return ArmoryFrame(width: values[0], height: values[1], anchorX: values[2], anchorY: values[3])
    }

    static func socket(in image: String, slot: MountSlot) -> CGPoint? {
        guard let values = sockets["\(image)#\(slot.rawValue)"], values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    static func depth(of name: String) -> Double { Double(depths[name]?.first ?? 0) }

    private static func load(_ name: String) -> [String: [CGFloat]] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [CGFloat]].self, from: data)) ?? [:]
    }
}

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

struct WorkshopModuleSample: Equatable {
    enum Subject: Equatable {
        case tactical, radar(pulses: Bool), visor, hacker, rocket(EquippedWeapon)
        case arms(ChassisModule), drive, helmet, reactor
    }

    let subject: Subject
    let time: Double
    let reduceMotion: Bool
    static let onset = 0.18
    var fullRack: RobotLoadout? = nil

    static func deployedArms(_ module: ChassisModule) -> Self {
        Self(subject: .arms(module), time: onset, reduceMotion: true)
    }

    // Give the shoulder pair a clear path above the helmet. Return to inspection
    // framing once the last latch catches. A static view never changes size.
    var rackFraming: Double {
        guard fullRack != nil, !reduceMotion else { return 1 }
        let t = min(1, max(0, (time - 1.22) / 0.64))
        return 0.76 + 0.24 * t * t * (3 - 2 * t)
    }

    private func lockTools(on pose: inout LiveHeroMeshPresentation.Pose, scale: Double) {
        guard let fullRack, !reduceMotion, time.isFinite, time >= 0, time < 2 else { return }
        // The workshop already owns the final geometry. Start on its incoming
        // half and seat opposite pairs together, without ticking the battle.
        let empty = RobotLoadout()
        for item in fullRack.weapons {
            let delay: Double = switch item.slot {
            case .chest, .back: 0
            case .armL, .armR: 0.35
            case .shL, .shR: 0.75
            }
            let progress = 0.39 + max(0, time - delay) * 0.37
            guard progress < 0.78,
                  var stage = WeaponFitting(before: empty, after: fullRack, weapon: item.weapon,
                                            slot: item.slot, quiet: false) else { continue }
            stage.advance(seconds: progress * stage.duration)
            let key = stage.attachmentKey
            if stage.materialProgress < 1 { pose.portMaterials[key] = stage.materialProgress }
            guard time > delay else { continue }
            if let stroke = AssemblyStroke.installation(stage) {
                pose.portStrokes[key] = stroke
            }
            pose.attachmentOffsets[key] = HeroAttachmentMotion.project(stage.offset * 0.75, heading: pose.torsoHeading, scale: scale)
            pose.attachmentRotations[key] = stage.alignmentTurn
        }
        if !pose.portStrokes.isEmpty { pose.attachmentMargin = ceil(18 * scale) }
    }

    func apply(to pose: inout LiveHeroMeshPresentation.Pose, scale: Double = 1) {
        if subject == .reactor { lockTools(on: &pose, scale: scale) }
        let age = time - Self.onset
        guard age >= 0 else { return }
        // A reduced-motion demo holds the lit pose until dismissed.
        func flash(_ duration: Double) -> Double {
            if reduceMotion { return 1 }
            return age < duration ? sin(age / duration * .pi) : 0
        }
        switch subject {
        case .helmet, .reactor:
            pose.reactor = .demonstration(at: reduceMotion ? 0.9 : age, reduceMotion: reduceMotion)
            if subject == .reactor { pose.assemblyStroke = ReactorMotion.service(at: age, reduceMotion: reduceMotion) }
        case .radar(let pulses):
            if !reduceMotion && age < 1 { pose.radarSweep = sin(age * 2 * .pi) }
            if pulses { pose.helmetSignal = flash(0.78) }
        case .hacker: pose.helmetSignal = flash(0.59)
        case .tactical: pose.helmetSignal = flash(0.42)
        case .visor: pose.helmetSignal = flash(0.44)
        case .drive:
            let phase = reduceMotion ? 0.43 : min(1, age / 1.40)
            guard phase > 0, phase < 1 else { return }
            pose.assemblyStroke = AssemblyStroke(target: .module(.legs), phase: phase,
                                                 swap: 0.43, lock: 0.74, size: 0.88)
        case .arms(let arm):
            // The same rigid links and pivot points as the combat mesh.
            // End on the original pose, including the feed vanes.
            let phase = reduceMotion ? 0.45 : min(1, age / 1.40)
            guard phase > 0, phase < 1 else { return }
            pose.assemblyStroke = AssemblyStroke(target: .module(.arms), phase: phase,
                                                 swap: 0.43, lock: 0.74, size: arm.branch == .c ? 1 : 0.80)
            if arm.branch == .b {
                let turn = phase * phase * (3 - 2*phase)
                pose.feedAngle = 2 * .pi * turn
            } else if arm.branch == .e {
                pose.extendPad(rank: arm.rank, phase: (phase - 0.31) / 0.44)
            }
        case .rocket: break
        }
    }

    var movesPart: Bool {
        switch subject {
        case .rocket: false
        default: !reduceMotion
        }
    }

    func inspectionHeading(from initial: Double) -> Double {
        guard subject == .reactor else { return initial }
        return ReactorMotion.heading(from: initial, at: time - Self.onset, reduceMotion: reduceMotion)
    }

    func scanAngle(rank: Int) -> Double {
        guard !reduceMotion, case .radar = subject, time >= Self.onset else { return 0 }
        let sweep = rank >= 5 ? 0.40 : rank == 4 ? 0.28 : 0.12
        return sweep * sin(.pi * min(1, time - Self.onset))
    }
}

enum WorkshopArmFraming {
    // A 44 pt hit area, 7 pt outside padding and 8 pt of breathing room.
    static let inset: CGFloat = 59

    static func scale(for bounds: CGRect, unit: CGFloat, canvas: CGSize) -> CGFloat {
        min(max(1, canvas.width - 2 * inset) / max(12 * unit, bounds.width),
            canvas.height * 0.81 / max(27 * unit, bounds.height))
    }
}

struct WorkshopAssemblyProjection: Equatable {
    let origin: CGPoint
    let scale: CGFloat
    let weapons: [MountSlot: CGPoint]
    let parts: [ChassisPart: CGPoint]
    let shoulders: [CGPoint]
    let usesLiveMesh: Bool

    func weaponSocket(_ slot: MountSlot) -> CGPoint? { weapons[slot].map(project) }
    func partSocket(_ part: ChassisPart) -> CGPoint? { parts[part].map(project) }

    func fittingAnchors(for part: ChassisPart) -> [CGPoint] {
        if part == .arms { return shoulders.map(project) }
        return partSocket(part).map { [$0] } ?? []
    }

    private func project(_ point: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + point.x * scale, y: origin.y - point.y * scale)
    }
}

/// Only the hangar supplies a continuous pose. Workshop inspection and its
/// socket projections keep their exact heading indices.
struct HangarStagePose: Equatable {
    let frame: HangarShowcase.Frame
    let heading: Double
    let moving: Bool
    var demonstration: EvolutionPose? = nil
    var mechanics: ReactorMotion = .rest
    var service: AssemblyStroke? = nil

    func apply(to pose: inout LiveHeroMeshPresentation.Pose, scale: Double) {
        pose.isFitting = true
        pose.reactor = mechanics
        pose.assemblyStroke = service
        guard frame.spread > 0 else { return }
        pose.assemblyStroke = AssemblyStroke.showcase(frame.transition)
        var offsets = HeroAttachmentMotion.Groups()
        var rotations = [PhaseBlinkGroup: SIMD4<Double>]()
        for group in PhaseBlinkGroup.allCases {
            let amount = frame.spread(for: group)
            let direction = HeroAttachmentMotion.direction(group)
            let distance = group == .core ? 0.15 : 0.75
            offsets[group] = HeroAttachmentMotion.project(direction * (amount * distance), heading: heading, scale: scale)
            let turn: Double = switch group {
            case .leftArm: -0.29
            case .rightArm: 0.29
            case .head: 0.39
            default: 0
            }
            if turn != 0 { rotations[group] = SIMD4(0.25, 0, 1, turn * amount) }
        }
        pose.attachmentOffsets = HeroAttachmentMotion.attachments(offsets)
        pose.attachmentRotations = HeroAttachmentMotion.attachments(rotations)
        pose.attachmentMargin = ceil(20 * scale)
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
    var onlySerpentine = false
    var fitsAllHeadings = false
    var moduleSample: WorkshopModuleSample? = nil
    var inspectingArms = false
    var stage: HangarStagePose? = nil
    var installation: WeaponFitting? = nil
    @ViewBuilder let overlay: (CGSize, WorkshopAssemblyProjection) -> Overlay

    // StateObject lazily creates the heavy SKScene once per mounted view,
    // even when TimelineView evaluates this surface for every moving pose.
    @StateObject private var sceneOwner = AssemblySceneOwner()
    private var scene: WorkshopAssemblyScene { sceneOwner.scene }
    @State private var projection: WorkshopAssemblyProjection?
    @State private var unavailable = false

    static func portrait(robot: RobotID, chassis: ChassisBuild, loadout: RobotLoadout) -> UIImage? {
        let size = CGSize(width: 480, height: 420)
        let scene = WorkshopAssemblyScene()
        let input = WorkshopAssemblyScene.Input(robot: robot, chassis: chassis, loadout: loadout, heading: 7,
                                               locomotion: nil, spiderMotion: nil)
        guard scene.show(input, size: size) != nil else { return nil }
        return scene.portrait(size: size)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let input = WorkshopAssemblyScene.Input(robot: robot, chassis: chassis, loadout: loadout, heading: heading,
                                                    locomotion: locomotion, spiderMotion: spiderMotion,
                                                    serpentinePreviewTime: serpentinePreviewTime, onlySerpentine: onlySerpentine,
                                                    fitsAllHeadings: fitsAllHeadings, moduleSample: moduleSample,
                                                    inspectingArms: inspectingArms, stage: stage, installation: installation)
            ZStack {
                BlueprintGrid()
                if let projection {
                    platform(at: projection.origin)
                }
                let isMoving = stage?.moving ?? (locomotion != nil || spiderMotion != nil
                    || serpentinePreviewTime != nil || moduleSample?.reduceMotion == false || installation != nil)
                SpriteView(scene: scene, preferredFramesPerSecond: isMoving ? 60 : 15,
                           options: [.allowsTransparency, .ignoresSiblingOrder])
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
        unavailable = projection == nil && size.width > 24 && size.height > 32
    }

    private func platform(at origin: CGPoint) -> some View {
        Canvas { context, size in
            let radius = min(size.width * 0.36, size.height * 0.37)
            let depth = radius * 0.18
            if let stage {
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let pulse = stage.frame.glow
                let field = Gradient(colors: [IskraStyle.cyan.opacity(0.08 + pulse * 0.26), .clear])
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                    field, center: center, startRadius: 0, endRadius: radius * 1.65))
                if pulse > 0 {
                    let wide = radius * (1.25 - 0.26 * pulse)
                    let arc = Path(ellipseIn: CGRect(x: origin.x - wide, y: origin.y - wide * 0.18,
                                                     width: wide * 2, height: wide * 0.36))
                    context.stroke(arc, with: .color(IskraStyle.cyan.opacity(pulse * 0.58)), lineWidth: 1.1)
                }
            }
            let ring = Path(ellipseIn: CGRect(x: origin.x - radius, y: origin.y - depth,
                                              width: radius * 2, height: depth * 2))
            context.fill(ring, with: .color(IskraStyle.cyan.opacity(0.06)))
            context.stroke(ring, with: .color(IskraStyle.cyan.opacity(0.33)), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
private final class AssemblySceneOwner: ObservableObject {
    let scene = WorkshopAssemblyScene()
}

@MainActor
private final class WorkshopAssemblyScene: SKScene {
    struct Input: Equatable {
        let robot: RobotID
        let chassis: ChassisBuild
        let loadout: RobotLoadout
        var heading: Int
        let locomotion: ChassisGait.Pose?
        let spiderMotion: SpiderGaitPose?
        var serpentinePreviewTime: Double? = nil
        var onlySerpentine = false
        var fitsAllHeadings = false
        var moduleSample: WorkshopModuleSample? = nil
        var inspectingArms = false
        var stage: HangarStagePose? = nil
        var installation: WeaponFitting? = nil

        var fitting: Input {
            Input(robot: robot, chassis: chassis, loadout: loadout, heading: 0,
                  locomotion: nil, spiderMotion: nil, onlySerpentine: onlySerpentine)
        }
    }

    private struct FittingBounds {
        let fitting: Input
        let bounds: CGRect
    }

    private static let liveMountKeys = MountSlot.allCases.map { ($0, "socket_\($0.rawValue)") }
    private static let livePartKeys: [(ChassisPart, String)] = [(.core, "core"), (.head, "head"), (.legs, "part_legs"), (.back, "part_back")]
    private static let liveRequiredSockets = Set(liveMountKeys.map(\.1) + livePartKeys.map(\.1))
        .union(["jL", "jR", "bearing_shL", "bearing_shR"])

    private let assembly = SKNode()
    private lazy var isolatedTail = SerpentineChassisArt()
    private let mixedRenderer = LiveHeroMeshPresentation(family: .mixedHero)
    private var fit: LiveMixedHeroFit?
    private let hammerDriveArt = HammerDriveArt()
    private let snakeDriveArt = SnakeDriveArt()
    private let spiderDriveArt = SpiderDriveArt()
    private var effectRenderer: BattleArmoryPresentation?
    private var installationArt: AssemblyArt?
    private var sourceFraming: (scale: CGFloat, originY: CGFloat)?
    private let rocketBody = SKShapeNode()
    private let rocketWake = SKShapeNode()
    private var rendered: Input?
    private var artworkBounds: CGRect?
    private var turntableBounds: [FittingBounds] = []
    private var weaponPoints: [MountSlot: CGPoint] = [:]
    private var partPoints: [ChassisPart: CGPoint] = [:]
    private var shoulderPoints: [CGPoint] = []

    init() {
        super.init(size: CGSize(width: 320, height: 290))
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(assembly)
    }

    required init?(coder: NSCoder) { nil }

    func portrait(size: CGSize) -> UIImage? {
        let view = SKView(frame: CGRect(origin: .zero, size: size))
        view.presentScene(self)
        defer { view.presentScene(nil) }
        guard let texture = view.texture(from: assembly) else { return nil }
        return UIImage(cgImage: texture.cgImage())
    }

    func show(_ input: Input, size: CGSize) -> WorkshopAssemblyProjection? {
        guard size.width > 24, size.height > 32 else { return nil }
        if rendered != input || artworkBounds == nil { assemble(input) }
        assembly.isHidden = artworkBounds == nil
        guard let bounds = artworkBounds else { return nil }
        self.size = size
        let centerX = size.width / 2
        // The arm inspector reserves a column for the controls on each side.
        let inset = input.inspectingArms ? WorkshopArmFraming.inset : 12
        let horizontal = max(1, centerX - inset) / max(1, -bounds.minX, bounds.maxX)
        var scale: CGFloat
        var originY: CGFloat
        if input.fitsAllHeadings {
            let lower = min(0, bounds.minY)
            let upper = max(0, bounds.maxY)
            let framing = input.stage.map { CGFloat(0.95 - 0.31 * $0.frame.spread) }
                ?? CGFloat(input.moduleSample?.rackFraming ?? 1)
            scale = min(horizontal, (size.height - 30) / max(1, upper - lower)) * framing
            originY = (size.height - (upper + lower) * scale) / 2
        } else {
            let floor = size.height * 0.13
            let overhead = (size.height - floor - 15) / max(1, bounds.maxY)
            // Raise the platform for a long tail or forward spider feet.
            let available = (size.height - 20) / max(1, bounds.maxY - min(0, bounds.minY))
            scale = min(horizontal, overhead, available)
            originY = max(floor, 5 - bounds.minY * scale)
        }
        if let stage = input.installation {
            if stage.progress < 0.39 {
                sourceFraming = (scale, originY)
            } else if let start = sourceFraming {
                // Ease between the two assembled silhouettes. Measuring the
                // extended payload here would leave a large jump on release.
                let t = min(1, max(0, CGFloat((stage.progress - 0.39) / 0.28)))
                let blend = t*t*(3 - 2*t)
                scale = min(scale * 1.10, start.scale + (scale - start.scale) * blend)
                originY = start.originY + (originY - start.originY) * blend
            }
            let clearance = CGFloat(stage.previewFraming)
            scale *= clearance
            originY += (size.height * 0.5 - originY) * (1 - clearance)
        } else {
            sourceFraming = nil
        }
        let sceneOrigin = CGPoint(x: centerX, y: originY)
        assembly.setScale(scale)
        assembly.position = sceneOrigin
        let live = mixedRenderer.parent === assembly && !mixedRenderer.isHidden
        return WorkshopAssemblyProjection(origin: CGPoint(x: sceneOrigin.x, y: size.height - sceneOrigin.y),
                                          scale: scale, weapons: weaponPoints, parts: partPoints,
                                          shoulders: shoulderPoints, usesLiveMesh: live)
    }

    private func measureAllHeadings(for input: Input) -> CGRect? {
        guard input.fitsAllHeadings else { return nil }
        let fitting = input.fitting
        if let cached = turntableBounds.first(where: { $0.fitting == fitting }) { return cached.bounds }

        // Measure the actual fitted geometry without painting seven unused textures.
        // Restore the visible drive attachments after measuring their other angles.
        let bounds: CGRect
        if input.onlySerpentine {
            var tailBounds = CGRect.null
            for index in 0..<8 {
                tailBounds = tailBounds.union(renderTail(fitting, heading: Double(index) * .pi / 4))
            }
            bounds = tailBounds
        } else if let projected = mixedRenderer.previewTurntableBounds(including: { angle, sockets in
            self.renderDrives(fitting, heading: angle, sockets: sockets)
        }) {
            bounds = projected
        } else {
            return nil
        }
        guard !bounds.isEmpty else { return nil }
        turntableBounds.append(FittingBounds(fitting: fitting, bounds: bounds))
        if turntableBounds.count > 2 { turntableBounds.removeFirst() }
        return bounds
    }

    private func assemble(_ input: Input) {
        let sameFitting = rendered?.fitting == input.fitting
        if !sameFitting || rendered?.heading != input.heading || rendered?.fitsAllHeadings != input.fitsAllHeadings
            || rendered?.inspectingArms != input.inspectingArms {
            artworkBounds = nil
        }
        if !sameFitting {
            fit = input.onlySerpentine ? nil : LiveMixedHeroFit.match(robot: input.robot, chassis: input.chassis, loadout: input.loadout)
        }
        if rendered?.robot != input.robot || rendered?.onlySerpentine != input.onlySerpentine {
            assembly.removeAllChildren()
            installationArt = nil
            if input.onlySerpentine {
                assembly.addChild(isolatedTail)
            } else {
                let effects = BattleArmoryPresentation(robot: input.robot, groundScale: 0.52)
                effectRenderer = effects
                assembly.addChild(mixedRenderer)
                assembly.addChild(effects)
                assembly.addChild(effects.groundCueLayer)
                effects.groundCueLayer.zPosition = -0.5
                assembly.addChild(rocketWake)
                assembly.addChild(rocketBody)
                assembly.addChild(hammerDriveArt)
                assembly.addChild(snakeDriveArt)
                assembly.addChild(spiderDriveArt)
                rocketWake.zPosition = 0.9
                rocketBody.zPosition = 1
            }
        }
        let hadSample = rendered?.moduleSample != nil
        rendered = input
        assembly.setScale(1)
        assembly.position = .zero
        let selectedAngle = Double(input.heading) * .pi / 4
        let inspection = input.fitsAllHeadings ? input.moduleSample?.inspectionHeading(from: selectedAngle) : nil
        let heading = input.stage?.heading ?? inspection ?? selectedAngle
        if input.onlySerpentine {
            weaponPoints = [:]
            partPoints = [:]
            shoulderPoints = []
            let turntable = measureAllHeadings(for: input)
            let current = renderTail(input, heading: heading)
            if artworkBounds == nil { artworkBounds = turntable?.union(current) ?? current }
            return
        }

        guard let fit else { return }
        let pose = previewPose(input, heading: heading)
        let hover = input.locomotion?.hoverHeight.map { height in
            CGFloat(ChassisGait.projectedHeight(height - fit.restLift, robot: input.robot, formScale: input.chassis.form.scale))
        } ?? 0
        var requiredSockets = Self.liveRequiredSockets
        if let sample = input.moduleSample {
            switch sample.subject {
            case .rocket(let mount): requiredSockets.insert(mount.slot.rawValue)
            case .hacker: requiredSockets.insert("hackEmitter")
            case .visor: requiredSockets.formUnion(["eyeL", "eyeR"])
            case .radar, .tactical, .arms, .drive, .reactor, .helmet: break
            }
        }
        // Measure the first frame of a fitting once. As the hangar moves,
        // stream into the same mutable 3D surface used in battle instead of
        // allocating a full-resolution preview texture for each rotation.
        let origin = CGPoint(x: 0, y: hover)
        if input.installation != nil, artworkBounds == nil {
            var rest = input
            rest.installation = nil
            let neutral = previewPose(rest, heading: heading)
            if mixedRenderer.renderPreview(fit: fit, pose: neutral, at: origin, depth: 0, requiredSockets: requiredSockets),
               let bounds = mixedRenderer.previewBounds, !bounds.isEmpty {
                artworkBounds = bounds.union(renderDrives(rest, heading: heading, sockets: mixedRenderer.sockets()))
            }
        }
        let movingPart = input.moduleSample?.movesPart == true
        let stream = (input.stage?.moving == true && sameFitting || input.installation != nil || movingPart)
            && artworkBounds != nil
        let ready = stream
            ? mixedRenderer.render(fit: fit, pose: pose, at: origin, depth: 0, requiredSockets: requiredSockets)
            : mixedRenderer.renderPreview(fit: fit, pose: pose, at: origin, depth: 0, requiredSockets: requiredSockets)
        guard ready else {
            artworkBounds = nil
            return
        }
        let turntable = measureAllHeadings(for: input)
        let sockets = mixedRenderer.sockets()
        let drives = renderDrives(input, heading: heading, sockets: sockets)
        if input.installation != nil, installationArt == nil {
            let overlay = AssemblyArt(robot: input.robot)
            overlay.zPosition = 3
            installationArt = overlay
            assembly.addChild(overlay)
        }
        installationArt?.render(nil, elapsed: nil, heroAt: origin, motion: nil, sockets: sockets, weapon: input.installation)
        if input.stage != nil, let turntable {
            // Frame against the assembled model. Measuring a spread pose
            // would leave the next robot permanently zoomed out.
            artworkBounds = turntable
        } else if artworkBounds == nil {
            guard let bounds = mixedRenderer.previewBounds, !bounds.isEmpty else { return }
            var current = bounds.union(drives)
            if input.inspectingArms {
                var open = input.fitting
                open.moduleSample = .deployedArms(input.chassis[.arms])
                if let reach = mixedRenderer.projectedBounds(for: previewPose(open, heading: heading)) {
                    current = current.union(reach)
                }
            }
            artworkBounds = turntable?.union(current) ?? current
        }
        weaponPoints = Dictionary(uniqueKeysWithValues: Self.liveMountKeys.compactMap { slot, key in
            // Point to the shoulder axle, including when its cradle is empty.
            let bearing = slot == .shL || slot == .shR ? sockets["bearing_" + slot.rawValue] : nil
            return (bearing ?? sockets[key]).map { (slot, $0) }
        })
        partPoints = Dictionary(uniqueKeysWithValues: Self.livePartKeys.compactMap { part, key in sockets[key].map { (part, $0) } })
        partPoints[.arms] = weaponPoints[.armL]
        shoulderPoints = ["jL", "jR"].compactMap { sockets[$0] }
        if hadSample || input.moduleSample != nil {
            renderSample(input.moduleSample, heading: heading, sockets: sockets)
        } else {
            rocketBody.isHidden = true
            rocketWake.isHidden = true
        }
    }

    private func renderTail(_ input: Input, heading: Double) -> CGRect {
        let scale = SerpentineChassisArt.scale(robot: input.robot, formScale: 1)
        isolatedTail.apply(module: input.chassis[.legs],
                           joints: SerpentineTail.rest(heading: heading, scale: scale, time: input.serpentinePreviewTime),
                           modelScale: scale, groundScale: 0.58, lift: 0)
        return isolatedTail.calculateAccumulatedFrame().insetBy(dx: -2, dy: -2)
    }

    private func previewPose(_ input: Input, heading: Double) -> LiveHeroMeshPresentation.Pose {
        let stride = input.locomotion?.walkFrame
        let frameCount = Double(ChassisGait.frameCount)
        let spider = input.chassis.hovers ? nil : input.spiderMotion
        let phase = spider.map { $0.travel / SpiderGaitPose.stepLength } ?? Double(stride ?? 0) / frameCount
        let weight = spider?.weight ?? (stride == nil ? 0 : 1)
        let scan = input.moduleSample?.scanAngle(rank: input.chassis[.head].rank) ?? 0
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading + scan,
                                                 stridePhase: phase, strideWeight: weight, recoil: 0)
        if let stage = input.stage {
            stage.apply(to: &pose, scale: ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale))
        }
        input.moduleSample?.apply(to: &pose, scale: ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale))
        if input.moduleSample?.movesPart == true || input.inspectingArms && input.moduleSample != nil
              || input.moduleSample?.subject == .drive { pose.isFitting = true }
        if input.robot == .goliath { pose.mixedHeadLift = 0.65 * min(2 * abs(scan), 1) }
        if let installation = input.installation {
            HeroAttachmentMotion.install(installation, on: &pose,
                                         scale: ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale), heavyArms: input.chassis.hasBranch(.arms, .a))
        }
        if input.chassis.hasBranch(.legs, .a), let tread = input.locomotion?.legFrame {
            pose.mixedTreadPhase = Double(tread) / frameCount
        }
        if input.chassis.hasBranch(.legs, .g), let time = input.serpentinePreviewTime {
            let scale = ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale)
            pose.mixedTailJoints = SerpentineTail.rest(heading: heading, scale: scale, time: time).map {
                SIMD2($0.x, $0.y * Double(BattleScene.groundScale))
            }
        }
        if let demo = input.stage?.demonstration {
            HeroAttachmentMotion.demonstrate(demo, on: &pose)
        }
        if let sample = input.moduleSample, case .rocket(let mount) = sample.subject {
            let port = mount.slot.rawValue
            let flightTime = sample.time - WorkshopModuleSample.onset
            if (0..<0.25).contains(flightTime) {
                pose.hiddenMountParts.insert(.rocket(slot: port, port: 0))
            }
            if !sample.reduceMotion, (0..<0.30).contains(flightTime) {
                pose.weaponRecoil[port] = sin(.pi * flightTime / 0.30)
            }
        }
        return pose
    }

    private func renderDrives(_ input: Input, heading: Double, sockets: [String: CGPoint]) -> CGRect {
        hammerDriveArt.isHidden = true
        snakeDriveArt.isHidden = true
        spiderDriveArt.isHidden = true
        let scale = CGFloat(ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale))
        if let drive = input.chassis.hammerDrive,
           let anchor = sockets[drive == .arms ? "socket_armL" : "part_legs"] {
            hammerDriveArt.position = CGPoint(x: anchor.x, y: anchor.y + 4 * scale)
            hammerDriveArt.zPosition = 0.8
            hammerDriveArt.isHidden = false
            hammerDriveArt.render(heading: heading, scale: scale * 0.88)
            return hammerDriveArt.calculateAccumulatedFrame()
        }
        if let mount = input.chassis.snakeDrive,
           let anchor = sockets[mount == .back ? "part_back" : "part_legs"] {
            snakeDriveArt.position = SnakeDriveArt.attachment(at: anchor, heading: heading, scale: scale, dorsal: mount == .back)
            snakeDriveArt.zPosition = sin(heading + .pi) > 0.24 ? -0.001 : 0.8
            snakeDriveArt.isHidden = false
            snakeDriveArt.render(rearHeading: heading + .pi, scale: scale, dorsal: mount == .back, phase: 0)
            return snakeDriveArt.calculateAccumulatedFrame()
        }
        if let mount = input.chassis.spiderDrive,
           let anchor = sockets[mount == .back ? "part_back" : "part_legs"] {
            spiderDriveArt.position = SpiderDriveArt.attachment(at: anchor, heading: heading, scale: scale, mount: mount)
            spiderDriveArt.zPosition = sin(heading) < -0.24 ? -0.001 : 0.8
            spiderDriveArt.isHidden = false
            spiderDriveArt.render(heading: heading, scale: scale, mount: mount)
            return spiderDriveArt.calculateAccumulatedFrame()
        }
        return .null
    }

    private func renderSample(_ sample: WorkshopModuleSample?, heading: Double, sockets: [String: CGPoint]) {
        let time = sample?.time ?? 0
        let onset = WorkshopModuleSample.onset
        var effects: [ChassisEffectState] = []
        rocketBody.isHidden = true
        rocketWake.isHidden = true
        if let sample, time >= onset {
            let tint = "#5dff9b"
            switch sample.subject {
            case .radar(let pulses):
                if pulses {
                    effects = [ChassisEffectState(id: 1, mechanic: .radarPulse, kind: .blast, emitter: nil,
                                                 position: .zero, target: .zero, heading: heading, radius: 49,
                                                 time: onset, duration: 0.78, colorHex: tint)]
                }
            case .hacker:
                if let emitter = sockets["hackEmitter"] {
                    let target = Vector2(x: Double(emitter.x) + 32 * cos(heading),
                                         y: Double(emitter.y) / 0.52 + 22 * sin(heading))
                    effects = [ChassisEffectState(id: 2, mechanic: .hacker, kind: .beam, emitter: "hackEmitter",
                                                 position: .zero, target: target, heading: heading, radius: 2,
                                                 time: onset, duration: sample.reduceMotion ? 0.5 : 0.23, colorHex: tint)]
                }
            case .tactical, .arms, .drive, .reactor, .helmet: break
            case .visor:
                for (id, name) in ["eyeL", "eyeR"].enumerated() {
                    guard let emitter = sockets[name] else { continue }
                    let target = Vector2(x: Double(emitter.x) + 35 * cos(heading),
                                         y: Double(emitter.y) / 0.52 + 35 * sin(heading))
                    effects.append(ChassisEffectState(id: 3 + id, mechanic: .visor, kind: .beam, emitter: name,
                                                      position: .zero, target: target, heading: heading, radius: 2,
                                                      time: onset, duration: 0.44, colorHex: "#ff3f58"))
                }
            case .rocket(let mount):
                if let emitter = sockets[mount.slot.rawValue], time - onset < 0.44 {
                    renderRocket(from: emitter, heading: heading, age: time - onset)
                }
            }
        }
        effectRenderer?.renderEffects([], chassis: effects, editions: [], time: time, reducedMotion: sample?.reduceMotion ?? true,
                                      zoom: 1, chassisEmitter: { sockets[$0] })
    }

    private func renderRocket(from emitter: CGPoint, heading: Double, age: Double) {
        let angle = CGFloat(atan2(sin(heading) * 0.52 + 0.65, cos(heading)))
        let distance = CGFloat(6 + age * 75)
        let position = CGPoint(x: emitter.x + cos(angle) * distance, y: emitter.y + sin(angle) * distance)
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -4, y: -2))
        body.addLines(between: [CGPoint(x: 2, y: -2), CGPoint(x: 5, y: 0),
                                CGPoint(x: 2, y: 2), CGPoint(x: -4, y: 2)])
        body.closeSubpath()
        rocketBody.path = body
        rocketBody.lineWidth = 0.8
        rocketBody.fillColor = .iskra(0x263346)
        rocketBody.strokeColor = .iskra(0xFFE0A6)
        let wake = CGMutablePath()
        wake.move(to: CGPoint(x: -14, y: 0))
        wake.addLine(to: CGPoint(x: -4.5, y: 0))
        rocketWake.path = wake
        rocketWake.strokeColor = .iskra(0xFF9858)
        rocketWake.lineWidth = 1.6
        for node in [rocketWake, rocketBody] {
            node.position = position
            node.zRotation = angle
            node.isHidden = false
        }
    }
}

/// Only the three detachable trophies use SpriteKit. The main character is
/// projected directly into the movie at output resolution. Reuse a single
/// offscreen view for the small salvage layer and its exact workshop anchors.
@MainActor
final class WorkshopMovieTrophy {
    private let scene = WorkshopAssemblyScene()
    private let view = SKView(frame: CGRect(x: 0, y: 0, width: 256, height: 256))

    init() {
        view.allowsTransparency = true
        view.contentScaleFactor = 2
        scene.attachMovieTrophies()
        view.presentScene(scene)
    }

    func close() { view.presentScene(nil) }

    func sample(_ shot: AssemblySequence.Sample, sockets: [String: CGPoint]) -> (CGImage, CGRect, Bool)? {
        scene.movieTrophy(shot, sockets: sockets, view: view)
    }
}

private extension WorkshopAssemblyScene {
    func attachMovieTrophies() {
        assembly.addChild(hammerDriveArt)
        assembly.addChild(snakeDriveArt)
        assembly.addChild(spiderDriveArt)
    }

    func movieTrophy(_ shot: AssemblySequence.Sample, sockets: [String: CGPoint], view: SKView) -> (CGImage, CGRect, Bool)? {
        let input = Input(robot: shot.model.robot, chassis: shot.model.chassis, loadout: shot.model.loadout,
                          heading: 0, locomotion: nil, spiderMotion: nil)
        let bounds = renderDrives(input, heading: shot.heading, sockets: sockets).insetBy(dx: -1, dy: -1)
        guard !bounds.isEmpty, let node = assembly.children.first(where: { !$0.isHidden }) else { return nil }
        // Render at full export resolution even when the phone uses 2x scaling.
        let original = node.position
        let scale = node.xScale
        node.setScale(scale * 4)
        node.position = CGPoint(x: original.x * 4, y: original.y * 4)
        defer { node.setScale(scale); node.position = original }
        let crop = CGRect(x: bounds.minX * 4, y: bounds.minY * 4, width: bounds.width * 4, height: bounds.height * 4)
        guard let texture = view.texture(from: assembly, crop: crop) else { return nil }
        return (texture.cgImage(),bounds,node.zPosition < 0)
    }
}
