import Foundation
import IskraCore
import SwiftUI
import UIKit

// Stored in the workshop view so changing the visible panel never mutates a draft.
enum ChassisWorkshopPage: Hashable {
    case parts
    case part(ChassisPart)
    case forms(ChassisForm)
}

@MainActor
enum ChassisArt {
    static func portraitFrame(donor: String, heading: Int,
                            sample: WorkshopModuleSample? = nil, rank: Int = 0, stride: Double? = nil) -> LiveHeroMeshPresentation.PartPortrait? {
        typealias Hero = LiveHeroMeshPresentation
        // The default three-quarter view exposes the right shoulder.
        // Look from the other side for a left-arm portrait.
        let view = donor.hasPrefix("run-armL-") ? 4 - heading : heading
        let angle = Double(view) * .pi / 4
        var pose = Hero.Pose(torsoHeading: angle, legsHeading: angle,
                             headHeading: angle + (sample?.scanAngle(rank: rank) ?? 0),
                             stridePhase: stride ?? 0, strideWeight: stride == nil ? 0 : 1, recoil: 0, blueprint: true)
        if donor.hasPrefix("run-legs-G-"),let stride {
            pose.mixedTailJoints=SerpentineTail.rest(heading:angle,scale:1,time:stride*0.6).map {
                SIMD2($0.x,$0.y*Double(SpatialAxes.ground))
            }
        }
        if donor.hasPrefix("run-legs-A-"),let stride {pose.mixedTreadPhase=stride}
        sample?.apply(to: &pose)
        return Hero.partPortrait(donor, pose: pose)
    }

    // Cache only the envelope for each finite donor/view pair. Do not retain
    // textures or recompute the deployed pose on every animation frame.
    private static var portraitEnvelopes: [String: CGRect] = [:]

    static func portraitEnvelope(donor: String, heading: Int, module: ChassisModule, rest: CGRect?) -> CGRect? {
        let key = "\(donor)-\(heading)"
        if let bounds = portraitEnvelopes[key] { return bounds }
        guard let rest = rest ?? portraitFrame(donor: donor, heading: heading)?.bounds else { return nil }
        let sample: WorkshopModuleSample
        switch module.part {
        case .legs: sample = .init(subject: .drive, time: WorkshopModuleSample.onset, reduceMotion: true)
        case .head, .core:
            sample = .init(subject: module.part == .head ? .helmet : .reactor, time: 1.1, reduceMotion: false)
        default: sample = .deployedArms(module)
        }
        guard let open = portraitFrame(donor: donor, heading: heading, sample: sample, rank: module.rank) else { return rest }
        var bounds = rest.union(open.bounds)
        if module.part == .legs {
            for index in 0..<12 {
                if let step = portraitFrame(donor: donor, heading: heading, stride: Double(index)/12) {
                    bounds = bounds.union(step.bounds)
                }
            }
        }
        portraitEnvelopes[key] = bounds
        return bounds
    }


    static func portraitImage(robot: RobotID, module: ChassisModule, heading: Int) -> UIImage? {
        guard let donor=LiveMixedHeroFit.portrait(robot:robot,module:module) else {return nil}
        return ModelPicture.shared.part(donor,heading:heading)
    }
    static func partImage(_ module: ChassisModule, heading: Int = 7) -> UIImage? {
        portraitImage(robot:.iskra,module:module,heading:heading)
    }
    static func partImage(robot:RobotID,module:ChassisModule,heading:Int=7) -> UIImage? {
        portraitImage(robot:robot,module:module,heading:heading)
    }
    static func canPreview(robot: RobotID, module: ChassisModule) -> Bool {
        guard let donor=LiveMixedHeroFit.portrait(robot:robot,module:module) else {return false}
        return LiveHeroMeshPresentation.hasPortrait(donor)
    }
}

@MainActor
struct ChassisWorkshopModel: View {
    let robot: RobotID
    let build: ChassisBuild
    let loadout: RobotLoadout
    let page: ChassisWorkshopPage
    var motion: GameMotionPreference = .system
    var previewsReplacement = false
    let selectPart: (ChassisPart) -> Void
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var reverse = false
    @State private var showsIsolatedPart = false
    @State private var previewTime: Double?
    @State private var playingModule = false
    @State private var playback: Task<Void, Never>?

    private var reduceMotion: Bool { motion.reducesMotion(system: systemReducesMotion) }

    private var motionPose: ChassisGait.Pose? {
        guard !playingModule, let previewTime else { return nil }
        return reduceMotion ? ChassisGait.previewStep(build: build, frame: 3)
            : ChassisGait.preview(build: build, time: previewTime, reduceMotion: false)
    }

    private var spiderMotion: SpiderGaitPose? {
        guard !playingModule, let previewTime, usesSpider else { return nil }
        if reduceMotion {
            return SpiderGaitPose(travel: 15, weight: 1, lateral: 0, forward: 1, bodyBob: 0)
        }
        return SpiderGaitPose(travel: previewTime * 57, weight: 1, lateral: 0, forward: 1,
                              bodyBob: 0.8 * abs(sin(previewTime * 7)))
    }

    private var usesSpider: Bool { build.hasBranch(.legs, .c) }

    private var moduleDemo: WorkshopModuleSample.Subject? {
        if page == .part(.core) { return .reactor }
        if page == .part(.arms) { return .arms(build[.arms]) }
        if page == .part(.legs), !build.hasBranch(.legs, .g) { return .drive }
        guard page == .parts || page == .part(.head) else { return nil }
        if build.hasBranch(.head, .a) { return .tactical }
        if build.hasBranch(.head, .c) { return .visor }
        if build.hasBranch(.head, .b) { return .radar(pulses: build.parameters(for: .radarPulse) != nil) }
        if build.hasBranch(.head, .e) { return .hacker }
        return page == .part(.head) ? .helmet : nil
    }

    private var moduleSample: WorkshopModuleSample? {
        guard playingModule, let previewTime, let moduleDemo else { return nil }
        return WorkshopModuleSample(subject: moduleDemo, time: previewTime, reduceMotion: reduceMotion)
    }

    private var heading: Int {
        let rear = if case .part(.back) = page { true } else { false }
        return rear == reverse ? 7 : 3
    }

    private var label: String {
        switch page {
        case .parts: return "\(robot.data.name) · \(build.form.displayName)"
        case .part(let part):
            let title = part.displayName.gameLocalized
            let name = build[part].chassisBranch.map { "\(title) · \($0.name.gameLocalized)" } ?? title
            return "\(name) · \("ранг".gameLocalized) \(build[part].rank)"
        case .forms:
            if let family = build.resolvedFormAppearance.family {
                let suffix = build.form.rawValue >= ChassisForm.colossus.rawValue
                    ? family.definition.displayName(for: build.resolvedFormAppearance.profile)
                    : build.form.displayName
                return "\(family.displayName) · \(suffix)"
            }
            return build.form.displayName
        }
    }


    private var imageID: String {
        if case .part(let part)=page {
            return (LiveMixedHeroFit.portrait(robot:robot,module:build[part]) ?? part.rawValue)+"-\(heading)"
        }
        return "\(robot.rawValue)-\(heading)-\(build.form.rawValue)"
    }
    private var fittingPart: ChassisPart? {
        guard case .part(let part) = page, part == .core || part == .arms || part == .head || part == .legs else { return nil }
        return part
    }

    var body: some View {
        let isSerpentine = build.hasBranch(.legs, .g)
        let showsSpiderDemo = usesSpider && (page == .parts || page == .part(.legs) || (fittingPart != nil && showsAssembly))

        let canRotate = page != .part(.back) || build[.back].rank > 0
        let sideControls = page == .part(.arms) || page == .part(.legs) || page == .part(.core)

        let canWalk = page == .part(.legs) || showsSpiderDemo || showsAssembly
        let toolLayout = sideControls ? AnyLayout(VStackLayout(spacing: 7)) : AnyLayout(HStackLayout(spacing: 7))
        GeometryReader { proxy in
            ZStack {

                if showsAssembly {
                    WorkshopAssemblySurface(robot: robot, chassis: build, loadout: loadout, heading: heading,
                                            locomotion: motionPose, spiderMotion: spiderMotion,
                                            serpentinePreviewTime: isSerpentine && !reduceMotion && !playingModule ? previewTime : nil,
                                            moduleSample: moduleSample,
                                            inspectingArms: page == .part(.arms)) { size, projection in
                        if page == .parts && !dynamicTypeSize.isAccessibilitySize {
                            modelSockets(in: size, projection: projection)
                        } else if let fittingPart, fittingPart != .head, !playingModule {
                            fittingOverlay(part: fittingPart, projection: projection)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(label)
                } else {
                    BlueprintGrid()

                    renderIsolated(in: proxy.size)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label)
                        .accessibilityIdentifier("isolatedChassisPart")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: imageID)
            .overlay(alignment: .topLeading) {
                if !sideControls {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IskraStyle.secondary)
                        .padding(9)
                        .background(IskraStyle.background.opacity(0.82), in: UnevenRoundedRectangle(bottomTrailingRadius: 9))
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                toolLayout {
                    if moduleDemo != nil {
                        WorkshopModuleDemoButton(title: page == .part(.core) ? "Запустить реактор" : "Показать работу узла",
                                                 compact: sideControls) { playMotion(module: true) }
                    }
                    if showsSpiderDemo && moduleDemo == nil {
                        WorkshopModuleDemoButton(identifier: "chassisCycle") { playMotion() }
                    } else if canWalk && !sideControls {
                        walkButton
                    }
                    if canRotate {
                        Button { reverse.toggle() } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(IconAction())
                            .accessibilityLabel("Повернуть модель")
                            .accessibilityIdentifier("rotateChassisPreview")
                    }
                }
                .padding(7)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(spacing: 7) {
                    if sideControls && canWalk { walkButton }
                    if fittingPart != nil, current != nil {
                        Button {
                            stopMotion()
                            showsIsolatedPart.toggle()
                        } label: {
                            Image(systemName: showsIsolatedPart ? "square.stack.3d.up" : "viewfinder")
                        }
                        .buttonStyle(IconAction())
                        .accessibilityLabel((showsIsolatedPart ? "Показать узел на роботе" : "Показать узел отдельно").gameLocalized)
                        .accessibilityIdentifier("toggleChassisMountView")
                    }
                }
                .padding(7)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(IskraStyle.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onChange(of: page) { _, _ in
            reverse = false
            showsIsolatedPart = false
            stopMotion()
        }
        .onChange(of: imageID) { _, _ in stopMotion() }
        .onChange(of: build) { _, _ in stopMotion() }
        .onChange(of: reduceMotion) { _, _ in stopMotion() }
        .onChange(of: scenePhase) { _, value in if value != .active { stopMotion() } }
        .onDisappear(perform: stopMotion)
    }

    private var walkButton: some View {
        Button { playMotion() } label: { Image(systemName: "figure.walk") }
            .buttonStyle(IconAction())
            .accessibilityLabel((reduceMotion ? "Показать позу движения" : "Показать цикл движения").gameLocalized)
            .accessibilityIdentifier("chassisCycle")
    }

    private var showsAssembly: Bool {
        if fittingPart != nil { return !showsIsolatedPart }
        if page == .part(.back) && build[.back].rank==0 { return true }
        if page == .part(.legs) {
            return previewsReplacement || LiveMixedHeroFit.match(robot: robot, chassis: build, loadout: loadout) != nil
        }
        if case .part = page { return false }
        return true
    }

    private func fittingOverlay(part: ChassisPart, projection: WorkshopAssemblyProjection) -> some View {
        Canvas { context, _ in
            for point in projection.fittingAnchors(for: part) {
                let ring = Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12))
                context.stroke(ring, with: .color(IskraStyle.background.opacity(0.9)), lineWidth: 3)
                context.stroke(ring, with: .color(IskraStyle.cyan.opacity(0.85)), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Посадка узла на роботе")
        .accessibilityValue((projection.usesLiveMesh ? "Объёмная модель" : "Модель сборки").gameLocalized)
        .accessibilityIdentifier("mountedChassisPart")
    }


    @ViewBuilder private func renderIsolated(in size: CGSize) -> some View {
        if case .part(let part) = page,
           let donor = LiveMixedHeroFit.portrait(robot: robot, module: build[part]),
           let frame = ChassisArt.portraitFrame(donor: donor, heading: heading,
                            sample: moduleSample, rank: build[part].rank,
                            stride: part == .legs && !playingModule
                                ? previewTime.map { reduceMotion ? 0.25 : $0 / 0.60 } : nil) {
            let bounds = ChassisArt.portraitEnvelope(donor: donor, heading: heading, module: build[part],
                                              rest: previewTime != nil ? nil : frame.bounds) ?? frame.bounds
            let scale = part == .arms || part == .legs || part == .core
                ? WorkshopArmFraming.scale(for:bounds,unit:frame.unit,canvas:size)
                : min(size.width*0.75/max(0.01,bounds.width),size.height*0.72/max(0.01,bounds.height))
            MetalPortraitView(frame:ModelPicture.frame(frame.volume,bounds:bounds,canvas:size,zoom:scale))
                .allowsHitTesting(false)
                .id(imageID)
        } else {
            Text("Вид модели недоступен").font(.subheadline).foregroundStyle(IskraStyle.secondary)
        }
    }

    private func modelSockets(in size: CGSize, projection: WorkshopAssemblyProjection) -> some View {
        let labelWidth = min(95, size.width * 0.33)
        let top = max(34, min(size.height * 0.28, size.height - 114))
        let stride = max(44, (size.height - top - 26) / 2)
        let labels: [(ChassisPart, Bool, CGFloat)] = [(.head, true, 0), (.core, true, 1), (.legs, true, 2),
                                                          (.back, false, 0), (.arms, false, 1)]
        let sockets = labels.compactMap { part, leading, row -> SocketLabel? in
            guard let socket = projection.partSocket(part) else { return nil }
            let center = CGPoint(x: leading ? labelWidth / 2 + 5 : size.width - labelWidth / 2 - 5,
                                 y: top + row * stride)
            return SocketLabel(part: part, center: center, point: socket)
        }
        return ZStack {
            Canvas { context, _ in
                for socket in sockets {
                    var line = Path()
                    line.move(to: socket.point)
                    line.addLine(to: socket.center)
                    let color = IskraStyle.secondary
                    context.stroke(line, with: .color(color.opacity(0.72)), lineWidth: 1)
                    let dot = CGRect(x: socket.point.x - 2, y: socket.point.y - 2, width: 4, height: 4)
                    context.fill(Path(ellipseIn: dot), with: .color(color))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            ForEach(sockets, id: \.part) { socket in
                Button { selectPart(socket.part) } label: {
                    Text(socket.part.displayName.gameLocalized)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .foregroundStyle(IskraStyle.ink)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                        .background(IskraStyle.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 5))
                        .frame(width: labelWidth)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(socket.part.displayName.gameLocalized)
                .accessibilityIdentifier("model-chassis-slot-\(socket.part.rawValue)")
                .position(socket.center)
            }
        }
    }

    private func playMotion(module: Bool = false) {
        if module, page == .part(.core), !playingModule { reverse = false }
        if reduceMotion {
            let staysActive = previewTime == nil || playingModule != module
            previewTime = staysActive ? (module ? 0.30 : 0) : nil
            playingModule = staysActive && module
            return
        }
        playback?.cancel()
        previewTime = 0
        playingModule = module
        let ignition = module && (moduleDemo == .reactor || moduleDemo == .helmet)
        let count = ignition ? Int(ceil((ReactorMotion.cycle + WorkshopModuleSample.onset) * 30)) + 1
            : module && (page == .part(.arms) || page == .part(.legs)) ? 50 : 36
        playback = Task { @MainActor in
            for index in 0..<count {
                guard !Task.isCancelled else { return }
                previewTime = Double(index) / 30
                try? await Task.sleep(for: .milliseconds(33))
            }
            if !Task.isCancelled {
                stopMotion()
            }
        }
    }

    private func stopMotion() {
        playback?.cancel()
        playback = nil
        previewTime = nil
        playingModule = false
    }

    private struct SocketLabel {
        let part: ChassisPart
        let center: CGPoint
        let point: CGPoint
    }
}

@MainActor
struct ChassisWorkshopInspector: View {
    let robot: RobotID
    let installed: ChassisBuild
    @Binding var page: ChassisWorkshopPage
    @Binding var preview: ChassisModule?
    let launchModulePractice: (WorkshopModulePractice) -> Void
    let updateForm: (ChassisBuild) -> Void
    let fit: (ChassisModule) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch page {
            case .parts: parts
            case .part(let part): ChassisPartEditor(robot: robot, installed: installed[part], preview: $preview,
                                                  back: close, fit: fit, launchModulePractice: launchModulePractice)
                    .id(part)
            case .forms(let form): forms(form)
            }
        }
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAction(.escape) { close() }
    }

    private var parts: some View {
        Group {
            Text("Узлы корпуса")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 290 : 146), spacing: 7)]
            LazyVGrid(columns: columns, spacing: 7) {
                ForEach(installed.modules, id: \.part) { module in
                    Button {
                        preview = nil
                        page = .part(module.part)
                    } label: {
                        HStack(spacing: 7) {
                            PartArtwork(robot: robot, module: module, size: 31)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(module.part.displayName.gameLocalized).font(.subheadline.weight(.semibold))
                                Text("Ранг \(module.rank)")
                                    .font(.caption2)
                                    .foregroundStyle(IskraStyle.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("chassis-slot-\(module.part.rawValue)")
                }
                Button {
                    preview = nil
                    page = .forms(installed.form)
                } label: {
                    HStack(spacing: 7) {
                        Text(installed.form.code)
                            .font(.headline.monospaced().weight(.bold))
                            .foregroundStyle(IskraStyle.cyan)
                            .frame(width: 31)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Формы").font(.subheadline.weight(.semibold))
                            Text(installed.form.displayName)
                                .font(.caption2)
                                .foregroundStyle(IskraStyle.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(PanelAction())
                .accessibilityIdentifier("chassisForms")
            }
        }
    }

    private func forms(_ form: ChassisForm) -> some View {
        let appearance = installed.resolvedFormAppearance
        let listedFamilies = ChassisFamily.allCases.filter { $0.definition.isActive }
            + ChassisFamily.allCases.filter { !$0.definition.isActive }
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                ChassisBackButton(action: close)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Формы корпуса")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                    Text("Сумма рангов узлов: \(installed.totalRanks)")
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                }
            }
            let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 145 : 52), spacing: 6)]
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ChassisForm.allCases) { option in
                    Button {
                        changeForm { $0.setWorkshopForm(option) }
                    } label: {
                        VStack(spacing: 4) {
                            Text(option.code).font(.title3.monospaced().weight(.bold))
                            Text(option.threshold.formatted()).font(.caption2.monospacedDigit())
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(option == form ? IskraStyle.cyan : IskraStyle.secondary)
                        .background(option == form ? IskraStyle.cyan.opacity(0.12) : IskraStyle.panel,
                                    in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.displayName)
                    .accessibilityValue("Сумма рангов \(option.threshold)")
                    .accessibilityAddTraits(option == form ? .isSelected : [])
                    .accessibilityIdentifier("chassis-form-\(option.rawValue)")
                }
            }
            Text(form.displayName)
                .font(.headline)
                .foregroundStyle(form == installed.form ? IskraStyle.cyan : IskraStyle.ink)
            if let summary = form.definition.summary {
                Text(summary).font(.subheadline).foregroundStyle(IskraStyle.secondary)
            }
            Picker("Семейство", selection: Binding(
                get: { installed.formAppearance.family },
                set: { family in changeForm { $0.selectWorkshopFamily(family) } }
            )) {
                Text("Форма основы").tag(ChassisFamily?.none)
                ForEach(listedFamilies) { family in
                    Text(family.definition.isActive ? family.displayName : "\(family.displayName) · архив")
                        .tag(Optional(family))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("workshopFormFamily")
            if let family = appearance.family {
                if installed.form.rawValue >= ChassisForm.colossus.rawValue {
                    Picker("Облик формы", selection: Binding(
                        get: { appearance.profile },
                        set: { profile in changeForm { $0.selectFormProfile(profile) } }
                    )) {
                        ForEach(ChassisFormPath.allCases, id: \.self) { path in
                            Text(family.definition.displayName(for: path)).tag(path)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("workshopFormProfile")
                }
                if let description = family.definition.modelDescription(for: installed.form, path: appearance.profile) {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let parts = family.definition.requirements.compactMap { $0.part.chassisDefinition.branch($0.branch)?.name }
                Text("Сочетание в вылазке · \(parts.joined(separator: " + ")) · МК-III")
                    .font(.caption)
                    .foregroundStyle(IskraStyle.secondary)
            }
        }
        .onAppear { headingFocused = true }
    }

    private func changeForm(_ change: (inout ChassisBuild) -> Bool) {
        var build = installed.forWorkshop()
        if change(&build) {
            preview = nil
            updateForm(build)
            page = .forms(build.form)
        }
    }

    private func close() {
        preview = nil
        page = .parts
    }
}

@MainActor
private struct ChassisPartEditor: View {
    let robot: RobotID
    let installed: ChassisModule
    @Binding var preview: ChassisModule?
    let back: () -> Void
    let fit: (ChassisModule) -> Void
    let launchModulePractice: (WorkshopModulePractice) -> Void

    @State private var showArchive = false
    @State private var showEditions = false
    @State private var showMount = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var headingFocused: Bool

    private var part: ChassisPart { installed.part }
    private var module: ChassisModule { preview ?? installed }
    private var definition: ChassisPartDefinition { part.chassisDefinition }

    private var stageNote: String? {
        if let branch = module.chassisBranch {
            return branch.modelStages.dropFirst(module.rank - ChassisBuild.branchRank).first
        }
        return definition.baseModelStages.dropFirst(module.rank).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                ChassisBackButton(action: back)
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.displayName.gameLocalized)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                    Text(definition.role.gameLocalized)
                        .font(.subheadline)
                        .foregroundStyle(IskraStyle.secondary)
                }
                Spacer(minLength: 0)
            }

            WorkshopModulePracticeButton(practice: WorkshopModulePractice(robot: robot, module: module),
                                         moduleName: module.chassisBranch?.name ?? part.displayName,
                                         launch: launchModulePractice)
                .accessibilityIdentifier("launchChassisModulePractice")

            readyBuildParts
            if module != installed {
                Button("Установить узел") { fit(module) }
                    .buttonStyle(PanelAction())
                    .accessibilityIdentifier("installChassisPart")
            }

            rankPicker
            if part == .core {
                let reactor = ReactorDrive(rank: module.rank)
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reactor.code + " · " + reactor.name.gameLocalized)
                            .font(.subheadline.weight(.semibold))
                        Text(reactor.chargeLabel)
                            .font(.caption.monospacedDigit())
                    }
                } icon: { Image(systemName: "bolt.circle") }
                .foregroundStyle(IskraStyle.cyan)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reactorRank")
            }
            if let rank = module.rankDefinition {
                Text(rank.name.gameLocalized).font(.subheadline.weight(.semibold))
                Text(rank.summary.gameLocalized)
                    .font(.subheadline)
                    .foregroundStyle(IskraStyle.secondary)
            }
            branchPicker

            DisclosureGroup("Посадка узла", isExpanded: $showMount) {
                VStack(alignment: .leading, spacing: 6) {
                    if let stageNote { Text(stageNote.gameLocalized) }
                    if let branch = module.chassisBranch {
                        Text(branch.mountDescription.gameLocalized)
                        if let unlock = branch.unlock { Text(unlock.detail) }
                    }
                }
                .font(.subheadline)
                .foregroundStyle(IskraStyle.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
            .padding(10)
            .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))

            if let branch = module.chassisBranch, !branch.variants.isEmpty {
                DisclosureGroup((module.edition?.name ?? "Исполнения").gameLocalized, isExpanded: $showEditions) {
                    editionChoices(branch)
                }
                .padding(10)
                .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .onAppear { headingFocused = true }
    }

    private var readyBuildParts: some View {
        Menu {
            ForEach(WorkshopReadyBuild.catalog) { build in
                let part = build.blueprint.chassis[installed.part]
                let partName = part.chassisBranch?.name ?? "Базовый узел"
                Button {
                    preview = part
                } label: {
                    Text("\(build.blueprint.name) · \(partName) · ранг \(part.rank)")
                }
                .disabled(part == installed)
                .accessibilityIdentifier("chassis-ready-part-\(build.id.rawValue)")
            }
        } label: {
            HStack(spacing: 8) {
                Label("Узел из сборки", systemImage: "square.grid.2x2")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                if let finish = module.finish,
                   let source = WorkshopReadyBuild.catalog.first(where: { $0.id == finish }) {
                    Text(source.blueprint.name.gameLocalized)
                        .font(.caption)
                        .foregroundStyle(IskraStyle.secondary)
                }
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(PanelAction())
        .accessibilityIdentifier("chassis-ready-parts")
    }

    private var rankPicker: some View {
        let columns = [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 84 : 44), spacing: 4)]
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0 ... ChassisBuild.maxRank, id: \.self) { rank in
                Button { choose(rank: rank) } label: {
                    Text(rank.formatted())
                        .font(.headline.monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(rank == module.rank ? IskraStyle.cyan : IskraStyle.ink)
                        .background(rank == module.rank ? IskraStyle.cyan.opacity(0.12) : IskraStyle.panel,
                                    in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ранг \(rank)")
                .accessibilityAddTraits(rank == module.rank ? .isSelected : [])
                .accessibilityIdentifier("chassis-rank-\(rank)")
            }
        }
    }

    private var branchPicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Ветки")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(IskraStyle.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(definition.activeBranches) { branch in
                branchButton(branch)
            }
            let archived = definition.branches.filter { !$0.isActive }
            if !archived.isEmpty {
                DisclosureGroup("Архивные ветки", isExpanded: $showArchive) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(archived) { branch in
                            if let fitted = module(for: branch.id), ChassisArt.canPreview(robot: robot, module: fitted) {
                                branchButton(branch)
                            } else {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(branch.name.gameLocalized).font(.subheadline.weight(.semibold))
                                    if let rank = branch.ranks.first {
                                        Text(rank.summary.gameLocalized).font(.caption).foregroundStyle(IskraStyle.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 7)
                }
                .padding(10)
                .background(IskraStyle.panel, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func branchButton(_ branch: ChassisBranchDefinition) -> some View {
        let fitted = module(for: branch.id)
        let isSelected = branch.id == module.branch
        return Button {
            if !isSelected, let fitted { preview = fitted }
        } label: {
            HStack(spacing: 8) {
                if let fitted { PartArtwork(robot: robot, module: fitted, size: 34) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(branch.name.gameLocalized).font(.subheadline.weight(.semibold))
                    Text(branch.tag.gameLocalized)
                        .font(.caption2)
                        .foregroundStyle(IskraStyle.secondary)
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(IskraStyle.cyan)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(PanelAction())
        .disabled(fitted == nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("chassis-branch-\(part.rawValue)-\(branch.id.rawValue)")
    }

    private func module(for branch: ChassisBranchID) -> ChassisModule? {
        ChassisModule(part: part, rank: max(module.rank, ChassisBuild.branchRank), branch: branch, finish: module.finish)
    }

    @ViewBuilder
    private func editionChoices(_ branch: ChassisBranchDefinition) -> some View {
        if let minimum = branch.variantMinimumRank, module.rank < minimum {
            Text("Доступны с \(minimum)-го ранга")
                .font(.subheadline)
                .padding(.top, 6)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if module.variant != nil {
                    Button("Штатное исполнение") { chooseEdition(nil) }
                        .buttonStyle(PanelAction())
                }
                ForEach(branch.variants) { edition in
                    Button { chooseEdition(edition.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(edition.name.gameLocalized).font(.subheadline.weight(.semibold))
                                Spacer(minLength: 4)
                                if module.variant == edition.id { Image(systemName: "checkmark") }
                            }
                            Text(edition.rarity.displayName.gameLocalized)
                                .foregroundStyle(Color(hex: edition.rarity.colorHex))
                            Text(edition.gain.gameLocalized)
                            Text(edition.cost.gameLocalized)
                            if let unlock = edition.unlock { Text(unlock.detail) }
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(PanelAction())
                    .accessibilityAddTraits(module.variant == edition.id ? .isSelected : [])
                }
            }
            .padding(.top, 7)
        }
    }

    private func choose(rank: Int) {
        guard module.rank != rank else { return }
        let current = module.chassisBranch.flatMap { branch -> ChassisBranchID? in
            if branch.isActive { return branch.id }
            guard let fitted = ChassisModule(part: part, rank: rank, branch: branch.id),
                  ChassisArt.canPreview(robot: robot, module: fitted) else { return nil }
            return branch.id
        }
        let branch = rank < ChassisBuild.branchRank ? nil : (current ?? definition.activeBranches.first?.id)
        preview = ChassisModule(part: part, rank: rank, branch: branch, variant: module.variant, finish: module.finish)
            ?? ChassisModule(part: part, rank: rank, branch: branch, finish: module.finish)
    }

    private func chooseEdition(_ id: String?) {
        if let fitted = ChassisModule(part: part, rank: module.rank, branch: module.branch, variant: id, finish: module.finish) {
            preview = fitted
        }
    }
}

private struct ChassisBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "chevron.left") }
            .buttonStyle(IconAction())
            .keyboardShortcut(.escape, modifiers: [])
            .accessibilityLabel("Все узлы корпуса")
            .accessibilityIdentifier("showChassisParts")
    }
}

@MainActor
private struct PartArtwork: View {
    let robot: RobotID
    let module: ChassisModule
    let size: CGFloat

    var body: some View {
        Group {
            if let image = ChassisArt.partImage(robot: robot, module: module, heading: module.part == .back ? 3 : 7) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Text(module.part.chassisDefinition.code)
                    .font(.caption.monospaced().weight(.bold))
                    .foregroundStyle(Color(hex: module.part.colorHex))
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            if let rarity = module.edition?.rarity, rarity != .standard {
                EditionMark(rarity: rarity)
            }
        }
        .accessibilityHidden(true)
    }
}
