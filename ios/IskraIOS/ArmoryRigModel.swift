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
    let select: (MountSlot) -> Void
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var sampleTime: Double?
    @State private var playback: Task<Void, Never>?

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
        WorkshopAssemblySurface(robot: robot, chassis: chassis, loadout: loadout, heading: heading,
                                moduleSample: sample) { size, projection in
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
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                ForEach(markers, id: \.slot) { marker in
                    pin(marker.slot, weapon: loadout[marker.slot])
                        .position(marker.center)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if rocket != nil {
                WorkshopModuleDemoButton(action: play)
                    .padding(7)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Модель робота \(robot.data.name)")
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
        .accessibilityLabel(slot.displayName)
        .accessibilityValue(mountValue(weapon))
        .accessibilityHint("Открывает список совместимых орудий")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("model-slot-\(slot.rawValue)")
    }

    private func mountValue(_ weapon: EquippedWeapon?) -> String {
        guard let weapon else { return "Свободно" }
        guard let variant = weapon.variantDefinition else { return weapon.displayName }
        return "\(weapon.displayName), \(variant.name)"
    }

    private struct Marker {
        let slot: MountSlot
        let socket: CGPoint
        let center: CGPoint
    }
}

struct WorkshopModuleDemoButton: View {
    var identifier = "workshopModuleDemo"
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "play.fill")
                if !dynamicTypeSize.isAccessibilitySize {
                    Text("Показать работу узла")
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
        .accessibilityLabel("Показать работу узла")
        .accessibilityIdentifier(identifier)
    }
}

struct WorkshopModuleSample: Equatable {
    enum Subject: Equatable { case radar(pulses: Bool), hacker, rocket(EquippedWeapon) }

    let subject: Subject
    let time: Double
    let reduceMotion: Bool
    static let onset = 0.18

    var headActivation: Double? {
        if case .rocket = subject { return nil }
        return time >= Self.onset ? time - Self.onset : nil
    }

    func weaponSignals(heading: Double) -> [WeaponMountSignal] {
        guard case .rocket(let mount) = subject else { return [] }
        return [WeaponMountSignal(slot: mount.slot, weapon: mount.weapon, evolution: mount.evolution,
                                  action: .reloadTube(0), heading: heading, startedAt: Self.onset, duration: 0.46)]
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
    @ViewBuilder let overlay: (CGSize, WorkshopAssemblyProjection) -> Overlay

    @State private var scene = WorkshopAssemblyScene()
    @State private var projection: WorkshopAssemblyProjection?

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
                                                    fitsAllHeadings: fitsAllHeadings, moduleSample: moduleSample)
            ZStack {
                BlueprintGrid()
                if let projection {
                    platform(at: projection.origin)
                }
                let isMoving = locomotion != nil || serpentinePreviewTime != nil || moduleSample?.reduceMotion == false
                SpriteView(scene: scene, preferredFramesPerSecond: isMoving ? 60 : 15,
                           options: [.allowsTransparency, .ignoresSiblingOrder])
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                if let projection {
                    overlay(size, projection)
                } else {
                    Image("robot-\(robot.rawValue)")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: size.width * 0.78, maxHeight: size.height * 0.85)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: input, initial: true) { _, value in projection = scene.show(value, size: size) }
            .onChange(of: size) { _, value in projection = scene.show(input, size: value) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(IskraStyle.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func platform(at origin: CGPoint) -> some View {
        Canvas { context, size in
            let radius = min(size.width * 0.36, size.height * 0.37)
            let depth = radius * 0.18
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
    }

    private struct FittingBounds {
        let fitting: Input
        let bounds: CGRect
    }

    private static let liveMountKeys = MountSlot.allCases.map { ($0, "socket_\($0.rawValue)") }
    private static let livePartKeys: [(ChassisPart, String)] = [(.core, "core"), (.head, "head"), (.legs, "part_legs"), (.back, "part_back")]
    private static let liveRequiredSockets = Set(liveMountKeys.map(\.1) + livePartKeys.map(\.1))

    private let assembly = SKNode()
    private lazy var isolatedTail = SerpentineChassisArt()
    private var mixedRenderer: LiveHeroMeshPresentation?
    private let hammerDriveArt = HammerDriveArt()
    private let snakeDriveArt = SnakeDriveArt()
    private let spiderDriveArt = SpiderDriveArt()
    private var chassisRenderer: BattleChassisPresentation?
    private var armoryRenderer: BattleArmoryPresentation?
    private var effectRenderer: BattleArmoryPresentation?
    private let rocketBody = SKShapeNode()
    private let rocketWake = SKShapeNode()
    private var rendered: Input?
    private var artworkBounds: CGRect?
    private var turntableBounds: [FittingBounds] = []
    private var weaponPoints: [MountSlot: CGPoint] = [:]
    private var partPoints: [ChassisPart: CGPoint] = [:]
    private var shoulderPoints: [CGPoint] = []
    private let textures = NSCache<NSString, SKTexture>()
    private lazy var rosterSockets = load("RosterSockets")
    private lazy var rosterScales = load("RosterScales")

    init() {
        super.init(size: CGSize(width: 320, height: 290))
        backgroundColor = .clear
        scaleMode = .resizeFill
        textures.countLimit = 72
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
        let allHeadings = input.fitsAllHeadings ? measureAllHeadings(for: input) : nil
        if rendered != input { assemble(input) }
        guard let artworkBounds else { return nil }
        let bounds = allHeadings?.union(artworkBounds) ?? artworkBounds
        self.size = size
        let centerX = size.width / 2
        let horizontal = (centerX - 12) / max(1, -bounds.minX, bounds.maxX)
        let scale: CGFloat
        let originY: CGFloat
        if input.fitsAllHeadings {
            let lower = min(0, bounds.minY)
            let upper = max(0, bounds.maxY)
            scale = min(horizontal, (size.height - 30) / max(1, upper - lower))
            originY = (size.height - (upper + lower) * scale) / 2
        } else {
            let floor = size.height * 0.13
            let overhead = (size.height - floor - 15) / max(1, bounds.maxY)
            let below = (floor - 5) / max(1, -bounds.minY)
            scale = min(horizontal, overhead, below)
            originY = floor
        }
        let sceneOrigin = CGPoint(x: centerX, y: originY)
        assembly.setScale(scale)
        assembly.position = sceneOrigin
        return WorkshopAssemblyProjection(origin: CGPoint(x: sceneOrigin.x, y: size.height - sceneOrigin.y),
                                          scale: scale, weapons: weaponPoints, parts: partPoints,
                                          shoulders: shoulderPoints, usesLiveMesh: mixedRenderer?.isHidden == false)
    }

    private func measureAllHeadings(for input: Input) -> CGRect? {
        var sample = input
        sample.heading = 0
        sample.serpentinePreviewTime = nil
        sample.moduleSample = nil
        let fitting = sample
        if let cached = turntableBounds.first(where: { $0.fitting == fitting }) { return cached.bounds }

        // Measure the installed parts at each heading without rasterizing hidden views.
        var bounds = CGRect.null
        for heading in 0..<8 where heading != input.heading {
            sample.heading = heading
            assemble(sample, showsLivePreview: false)
            if let artworkBounds { bounds = bounds.union(artworkBounds) }
        }
        assemble(input)
        if let artworkBounds { bounds = bounds.union(artworkBounds) }
        guard !bounds.isNull else { return nil }
        turntableBounds.append(FittingBounds(fitting: fitting, bounds: bounds))
        if turntableBounds.count > 2 { turntableBounds.removeFirst() }
        return bounds
    }

    private func assemble(_ input: Input, showsLivePreview: Bool = true) {
        let keepsFit = rendered?.robot == input.robot && rendered?.chassis == input.chassis
            && rendered?.loadout == input.loadout && rendered?.heading == input.heading
            && rendered?.onlySerpentine == input.onlySerpentine
        if rendered?.robot != input.robot || rendered?.onlySerpentine != input.onlySerpentine {
            let chassis = BattleChassisPresentation(robot: input.robot, groundScale: 1)
            let armory = BattleArmoryPresentation(robot: input.robot, groundScale: 1)
            let effects = BattleArmoryPresentation(robot: input.robot, groundScale: 0.52)
            assembly.removeAllChildren()
            assembly.addChild(chassis)
            assembly.addChild(armory)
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
            chassisRenderer = chassis
            armoryRenderer = armory
            effectRenderer = effects
        }
        rendered = input
        assembly.setScale(1)
        assembly.position = .zero
        if !keepsFit { artworkBounds = nil }
        weaponPoints = [:]
        partPoints = [:]
        shoulderPoints = []
        mixedRenderer?.isHidden = true
        hammerDriveArt.isHidden = true
        snakeDriveArt.isHidden = true
        spiderDriveArt.isHidden = true
        if input.onlySerpentine {
            if isolatedTail.parent == nil {
                assembly.removeAllChildren()
                assembly.addChild(isolatedTail)
            }
            let scale = SerpentineChassisArt.scale(robot: input.robot, formScale: 1)
            let heading = Double(input.heading) * .pi / 4
            isolatedTail.apply(module: input.chassis[.legs],
                               joints: SerpentineTail.rest(heading: heading, scale: scale, time: input.serpentinePreviewTime),
                               modelScale: scale, groundScale: 0.58, lift: 0)
            if artworkBounds == nil { artworkBounds = isolatedTail.calculateAccumulatedFrame().insetBy(dx: -2, dy: -2) }
            return
        }
        guard let chassisRenderer, let armoryRenderer else { return }
        let sample = input.moduleSample
        let time = sample?.time ?? 0
        let angle = Double(input.heading) * .pi / 4
        if showsLivePreview, assembleLivePreview(input, heading: angle, reusesBounds: chassisRenderer.isHidden) {
            chassisRenderer.isHidden = true
            armoryRenderer.isHidden = true
            renderSample(sample, heading: angle, chassis: chassisRenderer, armory: armoryRenderer) { slot in
                self.mixedRenderer?.socket(named: slot.rawValue)
            }
            renderHammerDrive(input, heading: angle)
            renderSnakeDrive(input, heading: angle)
            renderSpiderDrive(input, heading: angle)
            return
        }
        if chassisRenderer.isHidden { artworkBounds = nil }
        chassisRenderer.isHidden = false
        armoryRenderer.isHidden = false
        let headActivation = sample?.headActivation
        let suffixes = input.locomotion?.walkFrame.map { ["-walk-\($0)"] } ?? []
        guard let layout = chassisRenderer.renderRig(input.chassis, loadout: input.loadout, at: .zero,
                                                      heading: input.heading, poseSuffixes: suffixes, time: 0,
                                                      airborne: 0, depth: 0, reduceMotion: headActivation == nil,
                                                      locomotion: input.locomotion, spiderMotion: input.spiderMotion,
                                                      serpentinePreviewTime: input.serpentinePreviewTime,
                                                      headTime: headActivation == nil ? nil : time, headPulseAge: headActivation,
                                                      tracksArmAxles: true, texture: texture) else {
            armoryRenderer.renderLoadout(nil, heroAt: .zero, bodyPose: nil, heading: input.heading,
                                        time: 0, depth: 0, reduceMotion: true, texture: texture)
            renderSample(nil, heading: angle, chassis: chassisRenderer, armory: armoryRenderer)
            return
        }
        let body = ArmoryArt.bodyKey(robot: input.robot, heading: input.heading)
        armoryRenderer.renderLoadout(input.loadout, heroAt: layout.upperOrigin, bodyPose: body,
                                    heading: input.heading, time: time, depth: 0, reduceMotion: sample?.reduceMotion ?? true,
                                    modelScale: layout.scale, seatOffsets: layout.offsets,
                                    customArms: layout.customArms, customWeapons: layout.weapons,
                                    signals: sample?.weaponSignals(heading: angle) ?? [], texture: texture)
        if artworkBounds == nil {
            let bounds = chassisRenderer.calculateAccumulatedFrame().union(armoryRenderer.calculateAccumulatedFrame())
            guard !bounds.isEmpty else { return }
            artworkBounds = input.chassis.hovers || input.chassis.hasBranch(.legs, .b) || input.chassis.hasBranch(.legs, .e)
                ? bounds.insetBy(dx: 0, dy: -4) : bounds
        }
        weaponPoints = mountPoints(input, layout: layout)
        partPoints = chassisPoints(input, layout: layout)
        shoulderPoints = [MountSlot.armL, .armR].compactMap { layout.armAxles[$0] }
        renderHammerDrive(input, heading: angle)
        renderSnakeDrive(input, heading: angle)
        renderSpiderDrive(input, heading: angle)
        renderSample(sample, heading: angle, chassis: chassisRenderer, armory: armoryRenderer)
    }

    private func assembleLivePreview(_ input: Input, heading: Double, reusesBounds: Bool) -> Bool {
        let demoRocket: EquippedWeapon?
        if let sample = input.moduleSample, case .rocket(let mount) = sample.subject {
            demoRocket = mount
        } else {
            demoRocket = nil
        }
        guard (input.moduleSample == nil || demoRocket != nil), input.spiderMotion == nil,
              let fit = LiveMixedHeroFit.match(robot: input.robot, chassis: input.chassis, loadout: input.loadout) else { return false }
        let renderer = mixedRenderer ?? LiveHeroMeshPresentation(family: .mixedHero)
        mixedRenderer = renderer
        let stride = input.locomotion?.walkFrame
        let frameCount = Double(ChassisGait.frameCount)
        var pose = LiveHeroMeshPresentation.Pose(torsoHeading: heading, legsHeading: heading, headHeading: heading,
                                                 stridePhase: Double(stride ?? 0) / frameCount,
                                                 strideWeight: stride == nil ? 0 : 1, recoil: 0)
        if input.chassis.hasBranch(.legs, .a), let tread = input.locomotion?.legFrame {
            pose.mixedTreadPhase = Double(tread) / frameCount
        }
        if input.chassis.hasBranch(.legs, .g), let time = input.serpentinePreviewTime {
            let scale = ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale)
            pose.mixedTailJoints = SerpentineTail.rest(heading: heading, scale: scale, time: time).map {
                SIMD2($0.x, $0.y * Double(BattleScene.groundScale))
            }
        }
        var requiredSockets = Self.liveRequiredSockets
        if let mount = demoRocket, let sample = input.moduleSample {
            let port = mount.slot.rawValue
            requiredSockets.insert(port)
            let flightTime = sample.time - WorkshopModuleSample.onset
            if (0..<0.25).contains(flightTime) {
                pose.hiddenMountParts.insert(.rocket(slot: port, port: 0))
            }
            if !sample.reduceMotion, (0..<0.30).contains(flightTime) {
                let phase = flightTime / 0.30
                pose.weaponRecoil[port] = sin(.pi * phase)
            }
        }
        let hover = input.locomotion?.hoverHeight.flatMap { height in
            ChassisGait.hoverHeight(build: input.chassis, time: nil).map { rest in
                CGFloat(ChassisGait.projectedHeight(height - rest, robot: input.robot, formScale: input.chassis.form.scale))
            }
        } ?? 0
        let origin = CGPoint(x: 0, y: hover)
        guard renderer.renderPreview(fit: fit, pose: pose, at: origin, depth: 0, requiredSockets: requiredSockets),
              let bounds = renderer.previewBounds, !bounds.isEmpty else {
            renderer.hide()
            return false
        }
        if renderer.parent !== assembly { assembly.addChild(renderer) }
        let sockets = renderer.sockets()
        weaponPoints = Dictionary(uniqueKeysWithValues: Self.liveMountKeys.compactMap { slot, key in
            // The payload origin sits above the cradle. Point to the actual
            // axle on the shoulder, including when the cradle is empty.
            let bearing = slot == .shL || slot == .shR ? sockets["bearing_" + slot.rawValue] : nil
            return (bearing ?? sockets[key]).map { (slot, $0) }
        })
        partPoints = Dictionary(uniqueKeysWithValues: Self.livePartKeys.compactMap { part, key in sockets[key].map { (part, $0) } })
        partPoints[.arms] = weaponPoints[.armL]
        shoulderPoints = ["jL", "jR"].compactMap { sockets[$0] }
        if artworkBounds == nil || !reusesBounds { artworkBounds = bounds }
        return true
    }

    private func renderHammerDrive(_ input: Input, heading: Double) {
        guard let drive = input.chassis.hammerDrive,
              let anchor = drive == .arms ? weaponPoints[.armL] : partPoints[.legs] else { return }
        let scale = CGFloat(ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale))
        hammerDriveArt.position = CGPoint(x: anchor.x, y: anchor.y + 4 * scale)
        hammerDriveArt.zPosition = 0.8
        hammerDriveArt.isHidden = false
        hammerDriveArt.render(heading: heading, scale: scale * 0.88)
    }

    private func renderSnakeDrive(_ input: Input, heading: Double) {
        guard let mount = input.chassis.snakeDrive,
              let anchor = partPoints[mount == .back ? .back : .legs] else { return }
        let scale = CGFloat(ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale))
        snakeDriveArt.position = SnakeDriveArt.attachment(at: anchor, heading: heading, scale: scale, dorsal: mount == .back)
        snakeDriveArt.zPosition = sin(heading + .pi) > 0.24 ? -0.001 : 0.8
        snakeDriveArt.isHidden = false
        snakeDriveArt.render(rearHeading: heading + .pi, scale: scale, dorsal: mount == .back, phase: 0)
    }

    private func renderSpiderDrive(_ input: Input, heading: Double) {
        guard let mount = input.chassis.spiderDrive,
              let anchor = partPoints[mount == .back ? .back : .legs] else { return }
        let scale = CGFloat(ChassisGait.modelScale(robot: input.robot, formScale: input.chassis.form.scale))
        spiderDriveArt.position = SpiderDriveArt.attachment(at: anchor, heading: heading, scale: scale, mount: mount)
        spiderDriveArt.zPosition = sin(heading) < -0.24 ? -0.001 : 0.8
        spiderDriveArt.isHidden = false
        spiderDriveArt.render(heading: heading, scale: scale, mount: mount)
    }

    private func renderSample(_ sample: WorkshopModuleSample?, heading: Double,
                              chassis: BattleChassisPresentation, armory: BattleArmoryPresentation,
                              liveSocket: ((MountSlot) -> CGPoint?)? = nil) {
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
                if let emitter = chassis.emitter(named: "hackEmitter") {
                    let target = Vector2(x: Double(emitter.x) + 32 * cos(heading),
                                         y: Double(emitter.y) / 0.52 + 22 * sin(heading))
                    effects = [ChassisEffectState(id: 2, mechanic: .hacker, kind: .beam, emitter: "hackEmitter",
                                                 position: .zero, target: target, heading: heading, radius: 2,
                                                 time: onset, duration: sample.reduceMotion ? 0.5 : 0.23, colorHex: tint)]
                }
            case .rocket(let mount):
                if let emitter = liveSocket?(mount.slot) ?? armory.emitter(at: mount.slot, port: .rocket(0)),
                   time - onset < 0.44 {
                    renderRocket(from: emitter, heading: heading, age: time - onset)
                }
            }
        }
        effectRenderer?.renderEffects([], chassis: effects, editions: [], time: time, reducedMotion: sample?.reduceMotion ?? true,
                                      zoom: 1, chassisEmitter: { chassis.emitter(named: $0) })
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

    private func texture(_ key: String) -> SKTexture? {
        if let existing = textures.object(forKey: key as NSString) { return existing }
        guard let image = UIImage(named: key) else { return nil }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        textures.setObject(texture, forKey: key as NSString)
        return texture
    }

    private func mountPoints(_ input: Input, layout: BattleChassisPresentation.Layout) -> [MountSlot: CGPoint] {
        var points: [MountSlot: CGPoint] = [:]
        let body = ArmoryArt.bodyKey(robot: input.robot, heading: input.heading)
        let donor = ChassisArt.donorRobot(for: input.robot)
        let nativeScale = nativeScale(for: input.robot)
        for slot in MountSlot.allCases {
            if let socket = layout.armSockets[slot] ?? layout.weapons[slot]?.shoulderSocket ?? layout.coreSockets[slot] {
                points[slot] = position(socket, at: layout.upperOrigin, scale: layout.scale)
                continue
            }
            let tag = "#" + slot.rawValue
            let correction = layout.weapons[slot]?.offset ?? layout.offsets[slot] ?? .zero
            let source: CGPoint?
            if let seat = layout.weapons[slot] {
                source = ChassisArt.mountSocket(in: seat.textureKey, slot: slot) ?? point(rosterSockets, seat.textureKey + tag)
            } else if let fitted = input.loadout[slot] {
                let mount = ArmoryArt.mountKey(robot: input.robot, weapon: fitted, heading: input.heading)
                source = ArmoryArt.socket(in: mount, slot: slot) ?? ArmoryArt.socket(in: body, slot: slot)
            } else if slot == .armL || slot == .armR {
                let arm = input.chassis[.arms]
                let token = "\(arm.rank)\(arm.branch?.rawValue ?? "")"
                let plain = "chassis-arm-\(donor.rawValue)-\(token)-\(slot.rawValue)-\(input.heading)"
                let chosen = input.chassis.hasBranch(.legs, .c) ? plain + "-spider" : plain
                source = ChassisArt.mountSocket(in: chosen, slot: slot) ?? ChassisArt.mountSocket(in: plain, slot: slot)
                    ?? ArmoryArt.socket(in: body, slot: slot)
            } else {
                let part: ChassisPart = slot == .back ? .back : .core
                let module = input.chassis[part]
                let key = ChassisArt.previewPartKey(robot: input.robot, module: module, heading: input.heading)
                if let value = point(rosterSockets, key + tag) {
                    let local = CGPoint(x: value.x / nativeScale, y: value.y / nativeScale)
                    points[slot] = position(local, at: layout.upperOrigin, scale: layout.scale)
                    continue
                }
                if let active = ChassisArt.mountSocket(in: key, slot: slot) {
                    points[slot] = position(active, at: layout.upperOrigin, scale: layout.scale)
                    continue
                }
                source = ArmoryArt.socket(in: body, slot: slot)
            }
            guard let source else { continue }
            points[slot] = position(CGPoint(x: source.x + correction.x, y: source.y + correction.y),
                                    at: layout.upperOrigin, scale: layout.scale)
        }
        return points
    }

    private func chassisPoints(_ input: Input, layout: BattleChassisPresentation.Layout) -> [ChassisPart: CGPoint] {
        var points: [ChassisPart: CGPoint] = [:]
        for part in ChassisPart.allCases {
            if part == .arms, let joint = weaponPoints[.armL] ?? weaponPoints[.armR] {
                points[part] = joint
                continue
            }
            let module = input.chassis[part]
            if part == .legs, input.chassis.hasBranch(.legs, .g) {
                let height = ChassisGait.projectedHeight(SerpentineChassisArt.waistHeight - 2,
                                                          robot: input.robot, formScale: input.chassis.form.scale)
                points[part] = CGPoint(x: layout.upperOrigin.x, y: layout.upperOrigin.y + height)
                continue
            }
            let key = ChassisArt.previewPartKey(robot: input.robot, module: module, heading: input.heading,
                                               repulsor: part == .legs && input.chassis.hovers, useStock: part != .legs)
            guard let bounds = BattleChassisPresentation.frame(named: key)?.bounds else { continue }
            let point = CGPoint(x: bounds.midX, y: bounds.midY)
            let scale = key.hasPrefix("roster-part-") ? CGFloat(input.chassis.form.scale) : layout.scale
            points[part] = position(point, at: part == .legs ? .zero : layout.upperOrigin, scale: scale)
        }
        return points
    }

    private func nativeScale(for robot: RobotID) -> CGFloat {
        (rosterScales[robot.rawValue]?.first ?? 1) / CGFloat(ChassisBuild(robot: robot).form.scale)
    }

    private func point(_ metrics: [String: [CGFloat]], _ name: String) -> CGPoint? {
        guard let values = metrics[name], values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    private func position(_ point: CGPoint, at origin: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
    }

    private func load(_ name: String) -> [String: [CGFloat]] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [CGFloat]].self, from: data)) ?? [:]
    }
}
