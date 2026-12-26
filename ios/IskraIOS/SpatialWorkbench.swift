import Foundation
import IskraCore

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
    var assembling = false

    var rig: RigAssembly? {
        assembling ? .arrival(at: time, quiet: reduceMotion) : nil
    }
    private var serviceAge: Double { time - Self.onset - (assembling && !reduceMotion ? RigAssembly.unveiling : 0) }
    private var rackAge: Double { max(0, time - (assembling ? 0.38 : 0)) }

    static func deployedArms(_ module: ChassisModule) -> Self {
        Self(subject: .arms(module), time: onset, reduceMotion: true)
    }

    // Give the shoulder pair a clear path above the helmet. Return to inspection
    // framing once the last latch catches. A static view never changes size.
    var rackFraming: Double {
        guard fullRack != nil, !reduceMotion else { return 1 }
        let t = min(1, max(0, (rackAge - 1.22) / 0.64))
        return 0.76 + 0.24 * t * t * (3 - 2 * t)
    }

    private func lockTools(on pose: inout LiveHeroMeshPresentation.Pose, scale: Double) {
        let time = rackAge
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
        if subject == .reactor {
            if let rig {
                pose.rig = rig
                pose.assemblyStroke = .showcase(rig.phase)
                // Wind down onto the service clock, which starts at zero.
                // Neither the blade angle nor the shutters snap shut when
                // the last item locks, even on a 30 Hz display.
                let remaining = 1 - time / RigAssembly.unveiling
                let turn = -RigAssembly.unveiling * remaining * remaining
                pose.reactor = .active(time: turn, charge: 0.36*min(1,remaining*3.0),
                                       impact: rig.focus, boost: 0)
                pose.attachmentMargin = ceil(20*scale)
            } else if assembling && !reduceMotion && serviceAge < 0 {
                pose.reactor = .active(time: 0, charge: 0, impact: 0, boost: 0)
            }
            lockTools(on: &pose, scale: scale)
        }
        let age = serviceAge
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
        return ReactorMotion.heading(from: initial, at: serviceAge, reduceMotion: reduceMotion)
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
        pose.rig = RigAssembly(phase: frame.transition)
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
final class WorkshopAssemblyScene {
    struct Input: Equatable {
        let robot: RobotID
        let chassis: ChassisBuild
        let loadout: RobotLoadout
        var heading: Int
        let locomotion: ChassisGait.Pose?
        let spiderMotion: SpiderGaitPose?
        var serpentinePreviewTime: Double? = nil
        var fitsAllHeadings = false
        var moduleSample: WorkshopModuleSample? = nil
        var inspectingArms = false
        var stage: HangarStagePose? = nil
        var installation: WeaponFitting? = nil

        var fitting: Input {
            Input(robot: robot, chassis: chassis, loadout: loadout, heading: 0,
                  locomotion: nil, spiderMotion: nil)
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

    private let mixedRenderer = LiveHeroMeshPresentation(family: .mixedHero)
    private var fit: LiveMixedHeroFit?
    private var sourceFraming: (scale: CGFloat, originY: CGFloat)?
    private var rendered: Input?
    private var artworkBounds: CGRect?
    private var turntableBounds: [FittingBounds] = []
    private var weaponPoints: [MountSlot: CGPoint] = [:]
    private var partPoints: [ChassisPart: CGPoint] = [:]
    private var shoulderPoints: [CGPoint] = []


    private let ordnance=SpatialOrdnance()
    let frame=SpatialFrame()
    private var displayPose:LiveHeroMeshPresentation.Pose?

    func show(_ input: Input, size: CGSize) -> WorkshopAssemblyProjection? {
        guard size.width > 24, size.height > 32 else { return nil }
        if rendered != input || artworkBounds == nil { assemble(input) }
        guard let bounds = artworkBounds else { return nil }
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
        var sceneOrigin = CGPoint(x: centerX, y: originY)
        if let rig = input.stage.flatMap({ RigAssembly(phase:$0.frame.transition) }) ?? input.moduleSample?.rig,
           rig.focus > 0 {
            let ports = mixedRenderer.sockets()
            if let hub = ports["reactor"], let rim = ports["reactorRim"] {
                (sceneOrigin,scale) = rig.framing(canvas:size, origin:sceneOrigin, scale:scale, hub:hub, rim:rim)
            }
        }

        guard scale.isFinite, scale>0, !mixedRenderer.isHidden else {return nil}
        let lens = CGPoint(x:(size.width/2-sceneOrigin.x)/scale,y:(size.height/2-sceneOrigin.y)/scale)
        let span = CGSize(width:size.width/scale,height:size.height/scale)
        frame.begin(focus:lens,span:span,transparent:true)
        frame.glow=0.56
        let target=frame.mesh
        let radius=Float(min(span.width*0.36,span.height*0.37))
        let pulse=Float(input.stage?.frame.glow ?? 0)
        let pedestal=XYZ(0,0,-0.65)
        target.disc(pedestal,radius,radius*0.61,ink(0x3493BE,0.07),sides:54)
        target.ring(pedestal,radius,ink(0x6CE1FF,0.36),width:0.44,squash:0.61,sides:64)
        if pulse>0 {
            target.ring(pedestal,radius*(1.25-0.26*pulse),ink(0x74E8FF,0.54*pulse,1.22),
                        width:0.58,squash:0.61,sides:64)
        }
        target.shadow(.zero,radius:min(radius*0.59,25))
        mixedRenderer.emit(to:target)
        let fx=CombatLight(mesh:target,time:input.moduleSample?.time ?? input.installation?.playhead ?? 0,
                           quiet:input.moduleSample?.reduceMotion == true,crowded:false,viewport:.infinite)
        if let stage=input.installation {ordnance.startup(stage,hero:mixedRenderer,fx:fx)}
        if let rig=displayPose?.rig { Self.ignite(rig,on:mixedRenderer,fx:fx) }
        if let sample=input.moduleSample { renderSample(sample,heading:Double(input.heading)*Double.pi/4,fx:fx) }
        let live=true
        return WorkshopAssemblyProjection(origin: CGPoint(x: sceneOrigin.x, y: size.height - sceneOrigin.y),
                                          scale: scale, weapons: weaponPoints, parts: partPoints,
                                          shoulders: shoulderPoints, usesLiveMesh: live)
    }

    private func measureAllHeadings(for input: Input) -> CGRect? {
        guard input.fitsAllHeadings else { return nil }
        let fitting = input.fitting
        if let cached = turntableBounds.first(where: { $0.fitting == fitting }) { return cached.bounds }

        guard let bounds=mixedRenderer.previewTurntableBounds() else { return nil }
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
            fit = LiveMixedHeroFit.match(robot: input.robot, chassis: input.chassis, loadout: input.loadout)
        }
        rendered = input
        let selectedAngle = Double(input.heading) * .pi / 4
        let inspection = input.fitsAllHeadings ? input.moduleSample?.inspectionHeading(from: selectedAngle) : nil
        let heading = input.stage?.heading ?? inspection ?? selectedAngle
        guard let fit else { return }
        var pose = previewPose(input, heading: heading)
        if let height = input.locomotion?.hoverHeight { pose.jetTravel = height-fit.restLift }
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
        let origin = CGPoint(x: 0, y: hover)
        mixedRenderer.lift=Float(hover)/SpatialAxes.c
        if input.installation != nil, artworkBounds == nil {
            var rest = input
            rest.installation = nil
            let neutral = previewPose(rest, heading: heading)

            if mixedRenderer.renderPreview(fit:fit,pose:neutral,at:origin,depth:0),
               !mixedRenderer.geometryBounds.isEmpty { artworkBounds=mixedRenderer.geometryBounds }
        }
        let ready = mixedRenderer.renderPreview(fit:fit,pose:pose,at:origin,depth:0,requiredSockets:requiredSockets)
            || mixedRenderer.renderPreview(fit:fit,pose:pose,at:origin,depth:0)
        displayPose=pose
        guard ready else {
            artworkBounds = nil
            return
        }
        let turntable = measureAllHeadings(for: input)
        let sockets = mixedRenderer.sockets()
        if input.stage != nil || input.moduleSample?.assembling == true, let turntable {
            // Frame against the assembled model. Measuring a spread pose
            // would leave the next robot permanently zoomed out.
            artworkBounds = turntable
        } else if artworkBounds == nil {

            let bounds=mixedRenderer.geometryBounds
            guard !bounds.isEmpty else {return}
            var current = bounds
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

    static func ignite(_ rig:RigAssembly,on hero:LiveHeroMeshPresentation,fx:CombatLight) {
        guard rig.extent<0.79,let center=hero.socket3("reactor"),
              let rim=hero.socket3("reactorRim") else {return}
        let v=rim-center
        let radius=v.magnitude
        guard radius>0.01 else {return}
        let t=Float(rig.extent/0.79)
        let intensity=sin(t * .pi)
        let tint=ink(0x8BECFF,intensity,1.43)
        let normal=v.unit.cross3(XYZ(0,0,1))
        let axis=normal.magnitude>0.03 ? normal.unit:SpatialAxes.eye
        let plane=center+axis*0.27
        fx.mesh.beacon(plane,radius:radius*0.32,color:tint)
        for i in 0..<3 {
            fx.mesh.ring(plane,radius*(0.89+0.36*t),tint,width:0.47,
                         start:Float(i)*2.0944+(rig.incoming ? -t:t)*2.4,
                         span:1.15,sides:9,normal:axis)
        }
    }

    private func renderSample(_ sample:WorkshopModuleSample,heading:Double,fx:CombatLight) {
        let age=Float(sample.time-WorkshopModuleSample.onset)
        guard age>=0 else {return}
        let d=SpatialAxes.north(Float(heading))
        let tint=ink(0x60F7BF)
        switch sample.subject {
        case .radar(let active):
            if active && age<0.78 {
                let t=sample.reduceMotion ? Float(0.82):age/0.78
                fx.deck.arc(.zero,49*t,color:tint.alpha(1.0-0.74*t),thickness:0.86)
            }
        case .hacker:
            if let port=mixedRenderer.socket3("hackEmitter"),age<(sample.reduceMotion ? 0.5:0.23) {
                fx.lightning(port,port+d*32,color:tint,strength:0.89,seed:1,thickness:0.67)
            }
        case .visor:
            guard age<0.44 else {return}
            for key in ["eyeL","eyeR"] {
                if let p=mixedRenderer.socket3(key) {
                    fx.impulse(p,p+d*35,radius:0.89,color:ink(0xFF3B5E),opacity:1-age*1.52)
                }
            }
        case .rocket(let mount):
            let key=mount.slot.rawValue
            guard age<0.44,let p=mixedRenderer.socket3(key+"Nose0") ?? mixedRenderer.socket3(key) else {return}
            let t=sample.reduceMotion ? Float(0.29):age/0.44
            let up=XYZ(0,0,1)
            let tip=p+up*(28*t-9*t*t)+d*(36*t*t)
            let axis=(up*(28-18*t)+d*(72*t)).unit
            let tail=tip-axis*6.92
            fx.mesh.tube(tail,tip,1.91,ink(0x3D5067),sides:6,edge:ink(0xE2F8FF))
            fx.mesh.tube(tip,tip+axis*3.71,1.94,ink(0xFFAE56),end:0.12,sides:6,edge:ink(0xFFEACD))
            fx.mesh.tube(tail,tail-axis*10,1.59,ink(0xFF9A4F,0.86,1.3),end:0.04,sides:5,pass:.light)
        case .tactical,.arms,.drive,.reactor,.helmet:break
        }
    }
}
