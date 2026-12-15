import Foundation
import IskraCore
import SpriteKit
import UIKit

/// Shared sampling of the web model's staggered assembly and radial phase change.
struct LiveMeshPieceAnimation {
    typealias Point = SIMD3<Double>

    enum Kind: Equatable, Sendable { case arrival, reconfigure }

    struct Transform: Equatable, Sendable {
        let center: Point
        let offset: Point
        let axis: Point
        let sine: Double
        let cosine: Double

        init(center: Point, offset: Point, axis: Point, angle: Double) {
            self.center = center
            self.offset = offset
            self.axis = axis / sqrt(axis.x * axis.x + axis.y * axis.y + axis.z * axis.z)
            sine = sin(angle)
            cosine = cos(angle)
        }

        func apply(_ point: Point) -> Point {
            let p = point - center
            let cross = Point(axis.y * p.z - axis.z * p.y, axis.z * p.x - axis.x * p.z, axis.x * p.y - axis.y * p.x)
            let parallel = (axis.x * p.x + axis.y * p.y + axis.z * p.z) * (1 - cosine)
            let turned: Point = p * cosine + cross * sine
            return center + offset + turned + axis * parallel
        }
    }

    struct Sample {
        let transform: Transform?
        let opacity: Double
        let mutesDecals: Bool

        static let resting = Sample(transform: nil, opacity: 1, mutesDecals: false)
        static let hidden = Sample(transform: nil, opacity: 0, mutesDecals: true)
    }

    private let kind: Kind
    private let progress: Double
    private let seed: Int
    private let visualScale: Double
    private let extent: Double
    var isAtRest: Bool { kind == .reconfigure && extent <= 0.002 }

    init(kind: Kind, progress: Double, seed: Int, visualScale: Double) {
        self.kind = kind
        self.progress = max(0, min(1, progress))
        self.seed = seed
        self.visualScale = visualScale
        extent = 0.45 * sin(.pi * self.progress)
    }

    func sample(index: Int, count: Int, center: Point, reconfigureHash: Double) -> Sample {
        switch kind {
        case .arrival:
            let p = max(0, min(1, (progress - Double(index) / Double(count) * 0.55) / 0.42))
            guard p > 0 else { return .hidden }
            guard p < 1 else { return .resting }
            let h1 = Self.hash(index + 1, seed: Double(seed))
            let h2 = Self.hash(index + 5, seed: Double(seed) + 2)
            let t = p - 1
            let rebound = -(2.70158 * t + 1.70158) * t * t
            let offset = Point((h1 - 0.5) * 40, (h2 - 0.5) * 40, 170) * (rebound / visualScale)
            let motion = Transform(center: center, offset: offset, axis: Point(h2 - 0.5, h1 - 0.5, 0.4),
                                   angle: (1 - p) * (2 + h1 * 3))
            return Sample(transform: motion, opacity: min(1, p * 3), mutesDecals: true)
        case .reconfigure:
            guard !isAtRest else { return .resting }
            let h = reconfigureHash - 0.5
            let motion = Transform(center: center, offset: explodeOffset(center),
                                   axis: Point(h, -h, 1), angle: extent * 0.3 * h)
            return Sample(transform: motion, opacity: 1, mutesDecals: false)
        }
    }

    func freeDecal(at point: Point) -> Point? {
        switch kind {
        case .arrival: progress < 0.97 ? nil : point
        case .reconfigure: isAtRest ? point : point + explodeOffset(point)
        }
    }

    private static func hash(_ number: Int, seed: Double) -> Double {
        let value = sin(Double(number) * 127.1 + seed * 311.7) * 43758.5453
        return value - floor(value)
    }

    private func explodeOffset(_ center: Point) -> Point {
        // The web burst is measured in world points around the model axis at z=21.
        let p = center * visualScale
        let direction = Point(p.x, p.y, (p.z - 21) * 0.9)
        let distance = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
        guard distance > 0 else { return .zero }
        return direction * (extent * (4 + distance * 0.6) / (distance * visualScale))
    }
}

/// Projects the same authored mesh used by the web renderer into the battle's drawing plane.
@MainActor
final class LiveHeroMeshPresentation: SKNode {
    enum AssetFamily: String {
        case hero = "Hero"
        case mixedHero = "MixedHero"
        case enemy = "Enemy"
        case hammer = "Hammer"
        case serpent = "Serpent"
        case warden = "Warden"
        case sluice = "Sluice"
        case dockkeeper = "Dockkeeper"
        case hive = "Hive"
        case reaper = "Reaper"

        var spriteName: String {
            switch self {
            case .hero: "hero-live-mesh"
            case .mixedHero: "mixed-hero-live-mesh"
            case .enemy: "enemy-live-mesh"
            case .hammer: "hammer-live-mesh"
            case .serpent: "serpent-live-mesh"
            case .warden: "warden-live-mesh"
            case .sluice: "sluice-live-mesh"
            case .dockkeeper: "dockkeeper-live-mesh"
            case .hive: "hive-live-mesh"
            case .reaper: "reaper-live-mesh"
            }
        }
    }

    struct Pose: Equatable, Sendable {
        let torsoHeading: Double
        let legsHeading: Double
        let headHeading: Double
        let stridePhase: Double
        let strideWeight: Double
        let recoil: Double
        var repeatsCycle = true
        var pieceAnimation: PieceAnimation? = nil
        var secondaryPhase: Double? = nil
        var reactorOpacity: Double? = nil
        var turretRadius: Double? = nil
        var worldGlowScale: Double? = nil
        var lensCharge: Double? = nil
        var dockHoist: DockHoist? = nil
        var hiveMotion: HiveMotion? = nil
        var reaperMotion: ReaperMotion? = nil
        var hammerWindEntry: SIMD2<Double>? = nil
        var weaponRecoil: [String: Double] = [:]
        var hiddenMountParts: Set<MountPart> = []
        var mixedTailJoints: [SIMD2<Double>] = []
        var mixedTreadPhase: Double? = nil
        var mixedHeadLift = 0.0
        var blueprint = false
        var mixedSawAngle = 0.0
        // Displacements use scene x/y/depth. Rotations use a world-space
        // axis and radians. The receiver and payload move as one assembly.
        var attachmentOffsets: [String: SIMD3<Double>] = [:]
        var attachmentRotations: [String: SIMD4<Double>] = [:]
        var moduleFlight: ModuleFlight?
        var beltFitting: BeltFitting?
        var beltLanding: BeltLanding?
        var phaseConductance: HeroAttachmentMotion.PhaseConductance?
        var attachmentMargin = 0.0
        var dashLean = 0.0
        var driveBoost = 0.0
        var upperLean = SIMD2<Double>.zero
        var upperBreath = 0.0
        var heroRadiance = 0.0
        var spiderFold = 0.0
    }

    struct ModuleFlight: Equatable, Sendable {
        let groups: Set<String>
        let progress: Double
        let compact: Bool
        let keepsCarrier: Bool
    }

    struct BeltFitting: Equatable, Sendable {
        let slot: String
        let requestedAt: Double
        let sampledAt: Double
    }

    struct BeltLanding: Equatable, Sendable {
        static let duration = 0.40
        let key: String
        let progress: Double
    }

    enum MountPart: Hashable, Sendable {
        case saw(slot: String)
        case rocket(slot: String, port: Int)
        case triangle(slot: String, port: Int)
    }

    struct HiveMotion: Equatable, Sendable {
        let fire: Double
        let exposure: Double
        let time: Double
        let launching: Bool
    }

    struct ReaperMotion: Equatable, Sendable {
        let shoulder: Double
        let elbow: Double
        let pitch: Double
        let time: Double
        let scytheMask: UInt8
    }

    struct DockHoist: Equatable, Sendable {
        let side: Int
        let closed: Bool
    }

    struct PieceAnimation: Equatable, Sendable {
        let kind: LiveMeshPieceAnimation.Kind
        let progress: Double
        let seed: Int
        let actorScale: Double
    }

    private let sprite = SKSpriteNode()
    private let family: AssetFamily
    private var mesh: Mesh?
    private var surface: Surface?
    private var displayedSurface: Surface?
    private var immediateFrame: PaintedFrame?
    private var beltLandingClock: (requestedAt: Double, startedAt: Double)?
    private var currentKey: String?
    private var currentPose: Pose?

    override init() {
        family = .hero
        super.init()
        prepareSprite()
    }

    init(family: AssetFamily) {
        self.family = family
        super.init()
        prepareSprite()
    }

    private func prepareSprite() {
        sprite.name = family.spriteName
        addChild(sprite)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    static func prepareMixedHero(_ fit: LiveMixedHeroFit) {
        if fit.replacements.isEmpty {
            MeshCatalog.prepareModels([fit.baseModel], family: .mixedHero)
        } else {
            MeshCatalog.prepareMixedHero(fit)
        }
    }

    static func mixedHeroMotionKeys(for key: String) -> Set<String> {
        MeshCatalog.mesh(for: key, family: .mixedHero)?.motionKeys ?? []
    }

    static func enemyReferenceRadius(for key: String) -> Double? {
        MeshCatalog.mesh(for: key, family: .enemy)?.referenceRadius
    }

    static func enemyCyclePeriod(for key: String) -> Double? {
        MeshCatalog.mesh(for: key, family: .enemy)?.framePeriod
    }

    static func hammerReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .hammer),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareHammerModels(_ models: [String]) {
        MeshCatalog.prepareModels(models, family: .hammer)
    }

    static func serpentReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .serpent),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareSerpentModels(_ models: [String]) {
        MeshCatalog.prepareModels(models, family: .serpent)
    }

    static func wardenReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .warden),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareWardenModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .warden)
    }

    static func sluiceReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .sluice),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareSluiceModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .sluice)
    }

    static func dockkeeperReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .dockkeeper),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareDockkeeperModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .dockkeeper)
    }

    static func hiveReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .hive),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareHiveModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .hive)
    }

    static func reaperReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .reaper),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareReaperModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .reaper)
    }

    func setHitFlash(_ intensity: CGFloat) {
        if sprite.colorBlendFactor != intensity {
            sprite.color = .white
            sprite.colorBlendFactor = intensity
        }
    }

    func render(model key: String, pose: Pose, at origin: CGPoint, depth: CGFloat, scale: CGFloat = 1,
                requiredSockets: Set<String> = []) -> Bool {
        render(model: key, pose: pose, at: origin, depth: depth, scale: scale, requiredSockets: requiredSockets, preview: false)
    }

    func renderPreview(model key: String, pose: Pose, at origin: CGPoint, depth: CGFloat, scale: CGFloat = 1,
                       requiredSockets: Set<String> = []) -> Bool {
        render(model: key, pose: pose, at: origin, depth: depth, scale: scale, requiredSockets: requiredSockets, preview: true)
    }

    func render(fit: LiveMixedHeroFit, pose: Pose, at origin: CGPoint, depth: CGFloat, scale: CGFloat = 1,
                requiredSockets: Set<String> = []) -> Bool {
        render(model: fit.baseModel, pose: pose, at: origin, depth: depth, scale: scale,
               requiredSockets: requiredSockets, preview: false, fit: fit)
    }

    func renderPreview(fit: LiveMixedHeroFit, pose: Pose, at origin: CGPoint, depth: CGFloat, scale: CGFloat = 1,
                       requiredSockets: Set<String> = []) -> Bool {
        render(model: fit.baseModel, pose: pose, at: origin, depth: depth, scale: scale,
               requiredSockets: requiredSockets, preview: true, fit: fit)
    }

    /// Frame the turntable from the same three-dimensional geometry as battle.
    /// No intermediate images or texture uploads are needed for measurement.
    func previewTurntableBounds(including extra: ((Double, [String: CGPoint]) -> CGRect)? = nil) -> CGRect? {
        guard let mesh else { return nil }
        var bounds = CGRect.null
        for step in 0..<8 {
            let angle = Double(step) * .pi / 4
            var pose = Pose(torsoHeading: angle, legsHeading: angle, headHeading: angle,
                            stridePhase: 0, strideWeight: 0, recoil: 0)
            pose.blueprint = true
            let frame = mesh.project(pose)
            if let body = frame.geometryBounds { bounds = bounds.union(body) }
            if let extra { bounds = bounds.union(extra(angle, frame.sockets)) }
        }
        return bounds.isNull ? nil : bounds
    }

    private func render(model key: String, pose requestedPose: Pose, at origin: CGPoint, depth: CGFloat, scale: CGFloat,
                        requiredSockets: Set<String>, preview: Bool, fit: LiveMixedHeroFit? = nil) -> Bool {
        var pose = requestedPose
        pose.blueprint = family == .mixedHero || family == .hero
        let composed = fit.flatMap { $0.replacements.isEmpty ? nil : $0 }
        let fittedKey = composed?.renderKey ?? key
        guard pose.torsoHeading.isFinite, pose.legsHeading.isFinite, pose.headHeading.isFinite,
              pose.stridePhase.isFinite, pose.strideWeight.isFinite, pose.recoil.isFinite,
              pose.secondaryPhase?.isFinite != false, pose.reactorOpacity?.isFinite != false,
              pose.turretRadius?.isFinite != false, pose.worldGlowScale?.isFinite != false,
              pose.lensCharge?.isFinite != false else {
            hide()
            return false
        }
        if fittedKey != currentKey || mesh == nil {
            let next: Mesh?
            if let composed {
                next = MeshCatalog.mixedHero(for: composed, immediate: preview || mesh == nil)
            } else {
                next = MeshCatalog.mesh(for: key, family: family, allowPending: preview || (family == .mixedHero && mesh == nil))
            }
            // Prewarming an upgrade can span a display frame. Keep the last
            // complete 3D pose (including sockets) until its successor is ready.
            if family == .mixedHero, next == nil, !preview, mesh != nil, paintedFrame != nil {
                position = origin
                zPosition = depth
                setScale(scale)
                isHidden = false
                return true
            }
            mesh = next
            currentKey = fittedKey
            currentPose = nil
            if family != .hammer {
                surface = nil
                present(nil)
            }
        }
        guard let mesh else {
            hide()
            surface = nil
            present(nil)
            return false
        }
        if family == .mixedHero, !pose.weaponRecoil.isEmpty {
            // Some mounts have a fixed receiver with a painted muzzle socket.
            let authored = mesh.motionKeys
            pose.weaponRecoil = pose.weaponRecoil.filter { authored.contains($0.key) }
        }
        guard mesh.supports(requiredSockets, pose: pose) else {
            hide()
            return false
        }
        if !preview, let fitting = pose.beltFitting {
            let key = "tool_" + fitting.slot
            if mesh.hasBeltCastings(key) {
                // Starting on the first frame with the composed mesh keeps
                // disk/cache readiness from swallowing the seating motion.
                if beltLandingClock?.requestedAt != fitting.requestedAt {
                    let start = fitting.sampledAt - fitting.requestedAt <= 0.20 ? fitting.sampledAt : -.infinity
                    beltLandingClock = (fitting.requestedAt, start)
                }
                let age = fitting.sampledAt - (beltLandingClock?.startedAt ?? -.infinity)
                if age >= 0, age < BeltLanding.duration {
                    pose.beltLanding = BeltLanding(key: key, progress: age / BeltLanding.duration)
                    pose.attachmentMargin = max(pose.attachmentMargin, ceil(mesh.scale * 14))
                }
            }
        } else {
            beltLandingClock = nil
        }
        pose.beltFitting = nil
        let settlingBelt = currentPose?.beltLanding != nil && pose.beltLanding == nil
        let previousModuleProgress = currentPose?.moduleFlight?.progress ?? 0
        let settlesModule = pose.moduleFlight == nil
            && previousModuleProgress > 0 && previousModuleProgress < 1
        let margin = CGFloat(min(256, max(0, pose.attachmentMargin)))
        let bounds = mesh.canvas(for: pose.pieceAnimation).insetBy(dx: -margin, dy: -margin)
        if surface?.bounds != bounds {
            surface = Surface(bounds: bounds, family: family, animation: pose.pieceAnimation?.kind,
                              isSerpentHead: family == .serpent && key.hasSuffix("-head"),
                              detailedHero: preview || margin > 0)
            currentPose = nil
        }
        guard let surface else { return false }
        position = origin
        zPosition = depth
        if xScale != scale || yScale != scale { setScale(scale) }
        let visibility: MountVisibility? = if let reaper = pose.reaperMotion { .reaper(reaper.scytheMask) }
            else if family == .mixedHero { .mixedHero(pose.hiddenMountParts) }
            else { nil }
        if preview {
            if currentPose != pose || immediateFrame == nil {
                guard let (texture, frame) = surface.paintNow(mesh, pose: pose, visibility: visibility, measureBounds: true) else {
                    hide()
                    return false
                }
                takeImmediate(texture, frame: frame, bounds: surface.bounds)
                currentPose = pose
            }
            isHidden = false
            return true
        }
        if currentPose != pose {
            if settlingBelt || settlesModule, family == .mixedHero,
               let (texture, frame) = surface.paintNow(mesh, pose: pose, visibility: visibility) {
                // A pause/settings redraw may be the last displayed frame for
                // a while. Publish the refitted geometry and its sockets together.
                takeImmediate(texture, frame: frame, bounds: surface.bounds)
                surface.submit(mesh, pose: pose, visibility: visibility)
                currentPose = pose
                isHidden = false
                return true
            }
            if family == .mixedHero, paintedFrame == nil,
               let (texture, frame) = surface.paintNow(mesh, pose: pose, visibility: visibility) {
                takeImmediate(texture, frame: frame, bounds: surface.bounds)
            }
            surface.submit(mesh, pose: pose, visibility: visibility)
            currentPose = pose
        }
        // Hold the last painted facing while a taller arrival canvas is exchanged.
        if let visibility {
            if surface.paintedFrame?.visibility == visibility {
                if displayedSurface !== surface || immediateFrame != nil { present(surface) }
            } else if (paintedFrame?.visibility ?? visibility.withAllParts) != visibility,
                      let (texture, frame) = surface.paintNow(mesh, pose: pose, visibility: visibility) {
                // A launch or catch needs the new silhouette in this frame, even when SpriteKit defers the update.
                takeImmediate(texture, frame: frame, bounds: surface.bounds)
            }
        } else if surface.hasPaintedFrame && displayedSurface !== surface {
            present(surface)
        }
        let isReady = paintedFrame.map { $0.visibility == visibility } ?? false
        isHidden = !isReady
        return isReady
    }

    private func takeImmediate(_ texture: SKTexture, frame: PaintedFrame, bounds: CGRect) {
        sprite.texture = texture
        fitSprite(to: bounds)
        immediateFrame = frame
    }

    private func present(_ surface: Surface?) {
        displayedSurface = surface
        immediateFrame = nil
        sprite.texture = surface?.texture
        if let surface {
            fitSprite(to: surface.bounds)
        }
    }

    private func fitSprite(to bounds: CGRect) {
        sprite.size = bounds.size
        sprite.anchorPoint = CGPoint(x: -bounds.minX / bounds.width, y: -bounds.minY / bounds.height)
    }

    private var paintedFrame: PaintedFrame? { immediateFrame ?? displayedSurface?.paintedFrame }

    var previewBounds: CGRect? {
        guard !isHidden, let bounds = immediateFrame?.geometryBounds else { return nil }
        return CGRect(origin: sceneSocket(bounds.origin), size: CGSize(width: bounds.width * xScale, height: bounds.height * yScale))
    }

    func hide() {
        isHidden = true
        currentPose = nil
    }

    func recycle() {
        hide()
        currentKey = nil
        mesh = nil
        surface = nil
        present(nil)
        removeFromParent()
    }

    func socket(named name: String, matchingHeadHeading: Double? = nil) -> CGPoint? {
        guard !isHidden, let frame = paintedFrame, let point = frame.sockets[name] else { return nil }
        if let matchingHeadHeading {
            let delta = matchingHeadHeading - frame.headHeading
            guard abs(atan2(sin(delta), cos(delta))) < 0.00001 else { return nil }
        }
        return sceneSocket(point)
    }

    func sockets() -> [String: CGPoint] {
        guard !isHidden, let frame = paintedFrame else { return [:] }
        return frame.sockets.mapValues(sceneSocket)
    }

    func wreckPieces(limit: Int) -> [BossWreckPiece] {
        guard !isHidden, limit > 0, let pose = paintedFrame?.wreckPose else { return [] }
        let frame = pose.mesh.project(pose.pose)
        return frame.wreckFragments(limit: limit).compactMap { fragment in
            guard let texture = Surface.paintWreck(frame, fragment: fragment) else { return nil }
            let bounds = fragment.bounds
            return BossWreckPiece(texture: texture, position: sceneSocket(CGPoint(x: bounds.midX, y: bounds.midY)),
                                  size: CGSize(width: bounds.width * xScale, height: bounds.height * yScale),
                                  depth: zPosition + CGFloat(fragment.depth) * 0.0001)
        }
    }

    func hiveBaySocket(matchingHeading heading: Double) -> CGPoint? {
        guard heading.isFinite, !isHidden, let frame = displayedSurface?.paintedFrame, frame.hiveCanLaunch else { return nil }
        let firstBay = frame.headHeading - .pi / 2
        let delta = heading - firstBay
        let step = Double.pi / 3
        let normalized = atan2(sin(delta), cos(delta))
        let nearest = (normalized / step).rounded()
        guard abs(normalized - nearest * step) < 0.00001 else { return nil }
        let index = (Int(nearest) + 6) % 6
        return frame.sockets["hiveBay\(index)"].map(sceneSocket)
    }

    private func sceneSocket(_ point: CGPoint) -> CGPoint {
        CGPoint(x: position.x + point.x * xScale, y: position.y + point.y * yScale)
    }
}

private extension LiveHeroMeshPresentation {
    typealias Point3 = SIMD3<Double>

    enum Group: String, Decodable {
        case legs, head, upper
        case reaperShoulderLeft, reaperShoulderRight, reaperElbowLeft, reaperElbowRight, reaperScytheLeft, reaperScytheRight

        var scytheBit: UInt8 {
            switch self {
            case .reaperScytheLeft: 1
            case .reaperScytheRight: 2
            default: 0
            }
        }

        static func socket(_ name: String) -> Group {
            let isLower = name == "fitting_legs" || name == "legs" || name == "part_legs" || name == "pelvis" || name == "gimbal"
                || name.hasPrefix("hip") || name.hasPrefix("knee") || name.hasPrefix("ankle")
                || name.hasPrefix("snake") || name.hasPrefix("track") || name.hasPrefix("jet") || name.hasPrefix("interrupt")
            if isLower { return .legs }
            if name.hasPrefix("hiveBay") { return .head }
            return switch name {
            case "head", "headOptic", "part_head", "eyeL", "eyeR", "hackEmitter", "cascadeEmitter",
                 "visorShutterTop", "visorShutterBottom", "wardenPort", "wardenDoorL", "wardenDoorR": .head
            case "reaperScytheLeft": .reaperScytheLeft
            case "reaperScytheRight": .reaperScytheRight
            default: .upper
            }
        }
    }

    struct ReaperRig {
        private struct Arm {
            let shoulder: LiveMeshPieceAnimation.Transform
            let elbow: LiveMeshPieceAnimation.Transform

            init(side: Double, motion: ReaperMotion) {
                let angle = side * 0.35
                let axis = Point3(cos(angle), sin(angle), 0)
                let mount = Point3(side * 10, 0, 43)
                let forearm = mount + Point3(-sin(angle) * sin(0.9), cos(angle) * sin(0.9), -cos(0.9)) * 11
                shoulder = .init(center: mount, offset: .zero, axis: axis, angle: motion.shoulder - 0.9)
                elbow = .init(center: forearm, offset: .zero, axis: axis, angle: motion.elbow - 0.3)
            }
        }

        private let left: Arm
        private let right: Arm
        private let pitch: LiveMeshPieceAnimation.Transform

        init(_ motion: ReaperMotion) {
            left = Arm(side: -1, motion: motion)
            right = Arm(side: 1, motion: motion)
            pitch = .init(center: Point3(0, 0, 14), offset: .zero, axis: Point3(1, 0, 0), angle: motion.pitch)
        }

        func turn(_ point: Point3, in group: Group) -> Point3 {
            let articulated = switch group {
            case .reaperShoulderLeft: left.shoulder.apply(point)
            case .reaperShoulderRight: right.shoulder.apply(point)
            case .reaperElbowLeft, .reaperScytheLeft: left.shoulder.apply(left.elbow.apply(point))
            case .reaperElbowRight, .reaperScytheRight: right.shoulder.apply(right.elbow.apply(point))
            default: point
            }
            return pitch.apply(articulated)
        }
    }

    struct Geometry: Decodable {
        struct Frame: Decodable {
            let vertices: [[Double]]
            let sockets: [String: [Double]]
            let decalAlpha: [Double]?
            let decalRadius: [Double]?
        }

        struct Face: Decodable {
            let indices: [Int]
            let group: Group
            let material: Int
            let contour: String
            let crease: String
            let edges: [Int]
            let beltCover: Bool?
        }

        struct Decal: Decodable {
            enum Kind: String, Decodable { case line, glow, ring, inlay, armorPanel, flame }
            enum Role: String, Decodable {
                case shellLight, reactor, turret, wardenLensLine, wardenLensGlow, wardenCoreGlow, sluiceOutletLine, sluiceDriveGlow
                case dockDriveLine
                case hiveEngine, hiveCoreGlow, hiveRing, hiveBayBar, hiveLidInner
            }
            let kind: Kind
            let face: Int
            let group: Group
            let color: String
            let points: [Int]
            let alpha: Double
            let width: Double
            let radius: Double
            let material: Int?
            let automaticDepth: Bool?
            let role: Role?
            let phase: Double?
            let depthPoint: Int?
        }

        struct Primitive: Decodable {
            let vertices: [Int]
            let faces: [Int]
            let decals: [Int]
            let center: [Double]
            let reconfigureHash: Double
            let group: Group?
        }

        struct SecondaryCycle: Decodable {
            let vertices: [Int]
            let frames: [[[Double]]]
        }

        struct Linkage: Decodable {
            let vertices: [Int]
            let points: [[Double]]
            let start: [Double]
            let end: [Double]
            let pressDelta: [Double]
            let exposureDelta: [Double]
        }

        struct Hinge: Decodable {
            let vertices: [Int]
            let pivot: [Double]
            let axis: [Double]
            let radians: Double
        }

        struct HiveBayFaces: Decodable {
            let socket: Int
            let lidInner: Int
        }

        struct WeaponRecoil: Decodable {
            let slot: String
            let frame: Frame
        }

        struct SnakeLink: Decodable {
            let vertices: [Int]
            let sockets: [String]
            let pivot: [Double]
            let heading: Double
            let length: Double
        }

        struct VisibilityGroup: Decodable {
            enum Kind: String, Decodable { case saw, rocket, triangle }
            let kind: Kind
            let slot: String
            let port: Int
            let faces: [Int]
            let decals: [Int]
            let vertices: [Int]?
            let pivotSocket: String?
            let axisSocket: String?

            var part: MountPart {
                switch kind {
                case .saw: .saw(slot: slot)
                case .rocket: .rocket(slot: slot, port: port)
                case .triangle: .triangle(slot: slot, port: port)
                }
            }
        }

        let scale: Double
        var materials: [[String]]
        var faces: [Face]
        let decals: [Decal]
        var idle: Frame
        var walk: [Frame]
        var fire: Frame
        let primitives: [Primitive]?
        let secondaryCycle: SecondaryCycle?
        let ventFaces: [Int]?
        let lensFace: Int?
        let driveFace: Int?
        let driveOpenColor: String?
        let hoistFaces: [Int]?
        let linkages: [Linkage]?
        let hinges: [Hinge]?
        let hiveSpokes: [Hinge]?
        let hiveBayFaces: [HiveBayFaces]?
        let reaperCloaks: [Hinge]?
        var weaponRecoil: [WeaponRecoil]?
        let snakeLinks: [SnakeLink]?
        struct Component: Decodable {
            let vertices: [Int]?
            let faces: [Int]
            let decals: [Int]
            let sockets: [String]
            let anchor: String
        }

        let visibilityGroups: [VisibilityGroup]?
        var components: [String: Component]?
        var mountPalette: [String: String]? = nil
    }

    @MainActor enum MeshCatalog {
        struct Asset: Decodable {
            let pitch: Double
            let light: [Double]
            let referenceRadius: Double?
            let framePeriod: Double?
            let projectionCenter: Double?
            let canvas: [Double]?
            let lift: Double?
            let model: Geometry
        }

        private static var fittedMeshes: [LiveMixedHeroFit: Mesh] = [:]
        private static var fittedOrder: [LiveMixedHeroFit] = []
        private static var fittedPending: Set<LiveMixedHeroFit> = []
        private static var unsupportedFits: [LiveMixedHeroFit] = []

        static func prepareMixedHero(_ fit: LiveMixedHeroFit) {
            guard fittedMeshes[fit] == nil, !fittedPending.contains(fit), !unsupportedFits.contains(fit) else { return }
            let sources = fittedSources(fit)
            fittedPending.insert(fit)
            Task {
                let mesh = await Task.detached(priority: .userInitiated) { fitMesh(fit, sources: sources) }.value
                fittedPending.remove(fit)
                storeFit(fit, mesh: mesh)
            }
        }

        static func mixedHero(for fit: LiveMixedHeroFit, immediate: Bool) -> Mesh? {
            if let cached = fittedMeshes[fit] { return cached }
            guard !unsupportedFits.contains(fit) else { return nil }
            if immediate {
                let mesh = fitMesh(fit, sources: fittedSources(fit))
                storeFit(fit, mesh: mesh)
                return mesh
            }
            prepareMixedHero(fit)
            return nil
        }

        private static func fittedSources(_ fit: LiveMixedHeroFit) -> [String: Data] {
            let keys = Set(fit.replacements.values.filter { !$0.isEmpty } + [fit.baseModel])
            return Dictionary(uniqueKeysWithValues: keys.compactMap { id in
                NSDataAsset(name: "LiveMixedHeroMesh-\(id)").map { (id, $0.data) }
            })
        }

        private static func storeFit(_ fit: LiveMixedHeroFit, mesh: Mesh?) {
            if let mesh {
                if fittedMeshes.updateValue(mesh, forKey: fit) == nil {
                    fittedOrder.append(fit)
                    if fittedOrder.count > 8 { fittedMeshes.removeValue(forKey: fittedOrder.removeFirst()) }
                }
            } else if !unsupportedFits.contains(fit) {
                unsupportedFits.append(fit)
                if unsupportedFits.count > 32 { unsupportedFits.removeFirst() }
            }
        }

        private nonisolated static func fitMesh(_ fit: LiveMixedHeroFit, sources: [String: Data]) -> Mesh? {
            let assets = sources.compactMapValues { try? JSONDecoder().decode(Asset.self, from: $0) }
            guard let base = assets[fit.baseModel], let light = Mesh.point(base.light),
                  let geometry = Geometry.compose(fit: fit, assets: assets) else { return nil }
            return Mesh(geometry, pitch: base.pitch, light: light, family: .mixedHero,
                        referenceRadius: nil, framePeriod: nil, projectionCenter: base.projectionCenter,
                        canvas: base.canvas)
        }

        private static var prepared: [String: Mesh] = [:]
        private static var preparedEnemies: [String] = []
        private static var preparedHammers: [String] = []
        private static var preparedSerpents: [String] = []
        private static var missing: Set<String> = []
        private static var pending: Set<String> = []
        private static var preparationQueue: [(key: String, family: AssetFamily)] = []
        private static var preparing = false
        private static let enemyCacheLimit = 32

        static func mesh(for model: String, family: AssetFamily, allowPending: Bool = false) -> Mesh? {
            let key = "Live\(family.rawValue)Mesh-\(model)"
            if let mesh = prepared[key] { return mesh }
            guard !missing.contains(key), allowPending || !pending.contains(key) else { return nil }
            guard let data = NSDataAsset(name: key)?.data,
                  let mesh = decode(data, family: family) else {
                missing.insert(key)
                return nil
            }
            remember(mesh, for: key, family: family)
            return mesh
        }

        static func prepareModels(_ models: [String], family: AssetFamily) {
            for model in models {
                let key = "Live\(family.rawValue)Mesh-\(model)"
                guard prepared[key] == nil, !missing.contains(key), pending.insert(key).inserted else { continue }
                preparationQueue.append((key, family))
            }
            guard !preparationQueue.isEmpty, !preparing else { return }
            preparing = true
            Task { await runPreparationQueue() }
        }

        private static func runPreparationQueue() async {
            while !preparationQueue.isEmpty {
                let (key, family) = preparationQueue.removeFirst()
                guard prepared[key] == nil else {
                    pending.remove(key)
                    continue
                }
                if let data = NSDataAsset(name: key)?.data,
                   let mesh = await Task.detached(priority: .utility, operation: { decode(data, family: family) }).value {
                    if prepared[key] == nil { remember(mesh, for: key, family: family) }
                } else {
                    missing.insert(key)
                }
                pending.remove(key)
            }
            preparing = false
        }

        private nonisolated static func decode(_ data: Data, family: AssetFamily) -> Mesh? {
            guard let asset = try? JSONDecoder().decode(Asset.self, from: data),
                  let light = Mesh.point(asset.light) else { return nil }
            return Mesh(asset.model, pitch: asset.pitch, light: light, family: family,
                        referenceRadius: asset.referenceRadius, framePeriod: asset.framePeriod,
                        projectionCenter: asset.projectionCenter, canvas: asset.canvas)
        }

        private static func remember(_ mesh: Mesh, for key: String, family: AssetFamily) {
            if family == .enemy {
                if preparedEnemies.count == enemyCacheLimit {
                    prepared.removeValue(forKey: preparedEnemies.removeFirst())
                }
                preparedEnemies.append(key)
            }
            if family == .hammer {
                if preparedHammers.count == 10 { prepared.removeValue(forKey: preparedHammers.removeFirst()) }
                preparedHammers.append(key)
            }
            if family == .serpent {
                if preparedSerpents.count == 12 { prepared.removeValue(forKey: preparedSerpents.removeFirst()) }
                preparedSerpents.append(key)
            }
            prepared[key] = mesh
        }
    }

    // Prepared geometry and CG resources are immutable after loading. SpriteKit reads them from
    // its texture-update callback, while the scene prepares the next pose on its own thread.
    final class Mesh: @unchecked Sendable {
        struct Frame {
            let vertices: [Point3]
            let sockets: [String: Point3]
            let alpha: [Double]?
            let radius: [Double]?
        }

        struct Edge {
            let start: Int
            let end: Int
            let neighbor: Int
            let contourOnly: Bool
        }

        struct Face {
            let indices: [Int]
            let group: Group
            let material: Int
            let contour: CGColor
            let crease: CGColor
            let edges: [Edge]
            let coolSilhouette: CGColor?
            let beltCover: Bool
            // Zero on every other mesh. This byte sits beside the existing Bool.
            var ribbonTag: UInt8 = 0
        }

        struct RibbonMark {
            let origin: Int, across: Int, along: Int
            let firstLight: Int, lastLight: Int
            let spine: Bool
        }

        struct Decal {
            let data: Geometry.Decal
            let color: CGColor
            let glow: CGGradient?
            let flame: CGGradient?
            let silverKeyline: Bool
        }

        private struct Primitive {
            let data: Geometry.Primitive
            let center: Point3
        }

        private struct PieceEnvelope {
            var reach = 0.0
            var low = 0.0
            var high = 0.0
        }

        private struct SecondaryCycle {
            let vertices: [Int]
            let frames: [[Point3]]
        }

        private struct Linkage {
            let vertices: [Int]
            let points: [Point3]
            let start: Point3
            let end: Point3
            let pressDelta: Point3
            let exposureDelta: Point3
        }

        private struct Hinge {
            let vertices: [Int]
            let pivot: Point3
            let axis: Point3
            let radians: Double
        }

        private struct TailLink {
            let vertices: [Int]
            let sockets: [String]
            let pivot: Point3
            let heading: Double
            let length: Double
        }

        let bounds: CGRect
        let scale: Double
        let screenSine: Double
        let screenCosine: Double
        let light: Point3
        let materials: [[CGColor]]
        let driveMaterials: [[[CGColor]]]
        let faces: [Face]
        let ribbonMarks: [RibbonMark]
        let decals: [Decal]
        let overdriveEmitter: Int?
        let faceDecals: [[Int]]
        let floorDecals: [Int]
        let foregroundDecals: [Int]
        let automaticDecals: [Int]
        let lineWidth: CGFloat
        let referenceRadius: Double?
        let framePeriod: Double?
        let lensFace: Int?
        let driveFace: Int?
        private let driveOpenColor: Point3?
        private let hoistFaces: [Int]?
        private let softensEdges: Bool
        private let decalSeparator: Double
        private let primitives: [Primitive]
        private let pieceEnvelope: PieceEnvelope
        private let secondaryCycle: SecondaryCycle?
        private let ventFaces: Set<Int>
        private let linkages: [Linkage]
        private let hinges: [Hinge]
        private let hiveSpokes: [Hinge]
        private let hiveBayFaces: [Geometry.HiveBayFaces]
        private let hiveEngines: [Int]
        private let reaperCloaks: [Hinge]
        private let hammerWind: HammerWind?

        /// The authored wind clip braces the legs but fixes the right arm behind
        /// the chassis. Pivot both links in 3D before culling and depth sorting.
        private struct HammerWind {
            let first: Int
            let end: Int
            let rim: Range<Int>
            let reach: Double

            init?(_ asset: Geometry) {
                guard asset.walk.count == 20, let socket = asset.idle.sockets["hammerStrike"],
                      socket.count >= 3, abs(socket[1] + 23.2377) < 0.01 else { return nil }
                // Rust has a square head with two emissive inlays. Cryo has
                // a wider bevel and a deeper crouch. Unknown revisions opt out.
                switch (asset.idle.vertices.count, asset.faces.count) {
                case (467, 305):
                    guard asset.faces[217].indices == [310, 312, 313, 311],
                          asset.faces[237].indices == [342, 344, 345, 343],
                          asset.faces[262].indices == [378, 379, 380, 381],
                          asset.decals.count == 11, asset.decals[8].points == [462, 463],
                          asset.decals[9].points == [464, 465] else { return nil }
                    first = 310; end = 382; rim = 462..<466; reach = 2.30
                case (443, 289):
                    guard asset.faces[193].indices == [278, 280, 281, 279],
                          asset.faces[213].indices == [310, 312, 313, 311],
                          asset.faces[246].indices == [360, 354, 355, 361] else { return nil }
                    first = 278; end = 362; rim = 0..<0; reach = 2.16
                default: return nil
                }
            }

            func apply(to world: inout [Point3], yaw: Rotation, entry: SIMD2<Double>,
                       progress: Double) -> LiveMeshPieceAnimation.Transform {
                func ease(_ t: Double) -> Double {
                    let p = min(1, max(0, t))
                    return p * p * (3 - 2 * p)
                }
                // Gather from the entering pose, hold the authored silhouette,
                // tuck the elbow for floor clearance, then lock it on release.
                let release = ease((progress - 0.68) / 0.32)
                let tuck = 0.72 * 4 * release * (1 - release)
                let arm = entry.x * (1 - ease(progress / 0.38)) + reach * release - 0.64 * tuck
                let bend = entry.y * (1 - ease(progress / 0.32)) + tuck - 0.50 * ease((progress - 0.81) / 0.19)
                let axis = Point3(yaw.sine, -yaw.cosine, 0)
                let joint = (world[first - 16] + world[first - 7]) * 0.5
                let hinge = (world[first] + world[first + 8]) * 0.5
                let shoulder = LiveMeshPieceAnimation.Transform(center: joint, offset: .zero, axis: axis, angle: arm)
                let forearm = LiveMeshPieceAnimation.Transform(center: hinge, offset: shoulder.apply(hinge) - hinge,
                                                              axis: axis, angle: arm + bend)
                for i in first..<(first + 32) { world[i] = shoulder.apply(world[i]) }
                for i in (first + 32)..<end { world[i] = forearm.apply(world[i]) }
                for i in rim { world[i] = forearm.apply(world[i]) }
                return forearm
            }
        }
        let isMixedHero: Bool
        private let weaponTracks: [String: Frame]
        private let tailLinks: [TailLink]
        private let mountParts: [MountPart: Geometry.VisibilityGroup]
        private let sawPart: Geometry.VisibilityGroup?
        private let socketNames: Set<String>
        var canAnimatePieces: Bool { !primitives.isEmpty }
        let canCaptureWreck: Bool
        private let vertexGroups: [Group]
        private struct Attachment {
            var vertices: [Int] = []
            var sockets: [String] = []
        }
        private let attachments: [String: Attachment]
        private struct Casting {
            let vertices: [Int]
            var faces: [Int]
            let geometryCount: Int
            var mountedVertices: [Int] = []
        }
        private let moduleCastings: [String: [Casting]]
        func hasBeltCastings(_ key: String) -> Bool { (moduleCastings[key]?.count ?? 0) >= 2 }
        private let phaseFaceGroups: [Int8]
        private let idle: Frame
        private let walk: [Frame]
        private let fire: Frame

        var motionKeys: Set<String> { Set(weaponTracks.keys) }

        func wreckFaceGroups() -> [[Int]] {
            // Some battle poses omit assembly metadata. Their source primitives still have separate vertex ranges.
            var assigned = Set<Int>()
            var groups = primitives.compactMap { primitive -> [Int]? in
                let selected = primitive.data.faces.filter { assigned.insert($0).inserted }
                return selected.isEmpty ? nil : selected
            }
            var parents = Array(faces.indices)
            var faceAtVertex: [Int: Int] = [:]
            func root(_ start: Int) -> Int {
                var index = start
                while parents[index] != index {
                    parents[index] = parents[parents[index]]
                    index = parents[index]
                }
                return index
            }
            for index in faces.indices where !assigned.contains(index) {
                for vertex in faces[index].indices {
                    if let other = faceAtVertex[vertex] {
                        let first = root(index), second = root(other)
                        parents[max(first, second)] = min(first, second)
                    } else {
                        faceAtVertex[vertex] = index
                    }
                }
            }
            var connected: [Int: [Int]] = [:]
            for index in faces.indices where !assigned.contains(index) {
                connected[root(index), default: []].append(index)
            }
            groups += connected.keys.sorted().compactMap { connected[$0] }
            return groups
        }

        func supports(_ requiredSockets: Set<String>, pose: Pose) -> Bool {
            guard requiredSockets.isEmpty || pose.pieceAnimation == nil && requiredSockets.isSubset(of: socketNames) else { return false }
            guard isMixedHero else { return true }
            return pose.weaponRecoil.allSatisfy { weaponTracks[$0.key] != nil && $0.value.isFinite }
                && pose.hiddenMountParts.allSatisfy { mountParts[$0] != nil }
                && pose.attachmentMargin.isFinite && pose.dashLean.isFinite && pose.spiderFold.isFinite && pose.driveBoost.isFinite
                && pose.upperLean.x.isFinite && pose.upperLean.y.isFinite
                && pose.upperBreath.isFinite && pose.heroRadiance.isFinite
                && pose.attachmentOffsets.values.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }
                && pose.attachmentRotations.values.allSatisfy {
                    $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite
                        && ($0.w == 0 || hypot(hypot($0.x, $0.y), $0.z) > 1e-6)
                }
                && pose.mixedTreadPhase?.isFinite != false && pose.mixedHeadLift.isFinite && pose.mixedSawAngle.isFinite
                && (pose.mixedTailJoints.isEmpty || (!tailLinks.isEmpty && pose.mixedTailJoints.count == tailLinks.count + 1
                    && pose.mixedTailJoints.allSatisfy { $0.x.isFinite && $0.y.isFinite }))
        }

        static func point(_ values: [Double]) -> Point3? {
            guard values.count >= 3, values[0].isFinite, values[1].isFinite, values[2].isFinite else { return nil }
            return Point3(values[0], values[1], values[2])
        }

        // Old castings face across the arm like a shield. Re-seat the visible
        // disc in the forward/up plane of the *sampled wrist*, once per source
        // frame. This covers stock bodies as well as fitted tools, and keeps
        // the full split/upgrade mesh in the same plane as the battle relief.
        // Leave the fork, pivot and actual emitter points completely untouched.
        private static func seatSawLengthwise(_ part: Geometry.VisibilityGroup,
                                               vertices: inout [Point3], sockets: inout [String: Point3]) {
            guard let indices = part.vertices, indices.allSatisfy(vertices.indices.contains),
                  let pivotKey = part.pivotSocket, let axisKey = part.axisSocket,
                  let pivot = sockets[pivotKey], let end = sockets[axisKey],
                  let wrist = sockets["socket_" + part.slot],
                  let marker = sockets["wristAcross" + String(part.slot.suffix(1))] else { return }
            let original = end - pivot
            let across = marker - wrist
            let magnitude = sqrt(across.x * across.x + across.y * across.y + across.z * across.z)
            guard magnitude > 0.001 else { return }
            let unit = across / magnitude
            let axis = Point3(original.y * unit.z - original.z * unit.y,
                              original.z * unit.x - original.x * unit.z,
                              original.x * unit.y - original.y * unit.x)
            let sine = sqrt(axis.x * axis.x + axis.y * axis.y + axis.z * axis.z)
            let cosine = original.x * unit.x + original.y * unit.y + original.z * unit.z
            // A reversed normal still describes the same disc plane.
            if sine > 0.00001 {
                let align = LiveMeshPieceAnimation.Transform(center: pivot, offset: .zero,
                                                             axis: axis, angle: atan2(sine, cosine))
                for i in indices { vertices[i] = align.apply(vertices[i]) }
            }
            sockets[axisKey] = pivot + unit
        }

        init?(_ source: Geometry, pitch: Double, light: Point3, family: AssetFamily,
              referenceRadius: Double?, framePeriod: Double?, projectionCenter: Double?, canvas: [Double]?) {
            let geometry = family == .mixedHero ? source.withForwardSawGuard() : source
            canCaptureWreck = switch family {
            case .hammer, .serpent, .warden, .sluice, .dockkeeper, .hive, .reaper: true
            case .hero, .mixedHero, .enemy: false
            }
            let vertexCount = geometry.idle.vertices.count
            let moveFrames = [geometry.idle] + geometry.walk + [geometry.fire]
            let tracks = geometry.weaponRecoil ?? []
            let allFrames = moveFrames + tracks.map(\.frame)
            guard pitch.isFinite, (0...Double.pi / 2).contains(pitch),
                  geometry.scale.isFinite, (0.25...4).contains(geometry.scale),
                  (1...8_192).contains(vertexCount), !geometry.walk.isEmpty,
                  !geometry.faces.isEmpty, geometry.faces.count <= 5_000,
                  tracks.count <= 12, Set(tracks.map(\.slot)).count == tracks.count,
                  geometry.materials.allSatisfy({ $0.count == 16 }) else { return nil }
            func vertexIndex(_ index: Int) -> Bool { (0..<vertexCount).contains(index) }
            let saws = family == .mixedHero ? (geometry.visibilityGroups ?? []).filter { $0.kind == .saw } : []
            let builtFrames = allFrames.compactMap { source -> Frame? in
                guard source.vertices.count == vertexCount else { return nil }
                var vertices = source.vertices.compactMap(Self.point)
                guard vertices.count == vertexCount else { return nil }
                var sockets = source.sockets.compactMapValues(Self.point)
                for part in saws {
                    Self.seatSawLengthwise(part, vertices: &vertices, sockets: &sockets)
                }
                return Frame(vertices: vertices, sockets: sockets,
                             alpha: source.decalAlpha, radius: source.decalRadius)
            }
            guard builtFrames.count == allFrames.count else { return nil }
            idle = builtFrames[0]
            fire = builtFrames[moveFrames.count - 1]
            walk = Array(builtFrames[1..<(moveFrames.count - 1)])
            socketNames = Set(builtFrames[0].sockets.keys)
            isMixedHero = family == .mixedHero
            hammerWind = family == .hammer ? HammerWind(geometry) : nil
            weaponTracks = Dictionary(uniqueKeysWithValues: zip(tracks.map(\.slot), builtFrames.dropFirst(moveFrames.count)))
            scale = geometry.scale
            screenSine = sin(pitch)
            screenCosine = cos(pitch)
            self.light = light
            self.referenceRadius = referenceRadius.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            self.framePeriod = framePeriod.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            softensEdges = family == .hero || family == .mixedHero
            decalSeparator = (projectionCenter ?? 0) * sin(pitch)
            lineWidth = CGFloat(max(0.75, min(1.4, 0.5 + geometry.scale * 0.2)))
            let inks = geometry.materials.map { ramp in
                let authored = ramp.map(Ink.init)
                return family == .mixedHero ? Ink.heroShellRamp(authored) : authored
            }
            let baseMaterials = inks.map { $0.map(\.color) }
            materials = baseMaterials
            // 1...3: the existing cold fitting and phase cues. 4...9: six
            // reactor steps, using the web Overdrive accent (#ff4f9a at 65%).
            // Cache at mesh build time, never per visible panel or frame.
            if family == .mixedHero {
                // A composed suit concatenates whole donor palettes, including
                // unused ramps. Intern each resolved pigment once per mesh;
                // identical source RGB can belong to distinct material roles.
                var used = Set(geometry.faces.map(\.material))
                used.formUnion(geometry.decals.compactMap(\.material))
                var ids: [Ink: Int] = [:]
                var unique: [Ink] = []
                var ramps = [[Int]](repeating: [], count: inks.count)
                for index in inks.indices where used.contains(index) {
                    for ink in inks[index] {
                        if let id = ids[ink] {
                            ramps[index].append(id)
                        } else {
                            ids[ink] = unique.count
                            ramps[index].append(unique.count)
                            unique.append(ink)
                        }
                    }
                }
                driveMaterials = (1...9).map { level -> [[CGColor]] in
                    let warmth: CGFloat = level > 3 ? 0.65 : 0
                    let weight: CGFloat = level > 3 ? CGFloat(level - 3) * 0.0525 : CGFloat(level) * 0.105
                    let red: CGFloat = 0.50 + 0.50 * warmth
                    let green: CGFloat = 0.79 + (79.0 / 255.0 - 0.79) * warmth
                    let blue: CGFloat = 1 - (1 - 154.0 / 255.0) * warmth
                    let colors = unique.map { ink in
                        CGColor(red: ink.red + (red - ink.red) * weight,
                                green: ink.green + (green - ink.green) * weight,
                                blue: ink.blue + (blue - ink.blue) * weight, alpha: ink.alpha)
                    }
                    return ramps.indices.map { index in
                        let ramp = ramps[index]
                        return ramp.isEmpty ? baseMaterials[index] : ramp.map { colors[$0] }
                    }
                }
            } else {
                driveMaterials = []
            }
            var groups = [Group](repeating: .upper, count: vertexCount)
            var builtFaces: [Face] = []
            var coolSilhouettes: [Ink: CGColor] = [:]
            for source in geometry.faces {
                guard (3...32).contains(source.indices.count), source.indices.allSatisfy(vertexIndex),
                      geometry.materials.indices.contains(source.material), source.edges.count.isMultiple(of: 3) else { return nil }
                for index in source.indices { groups[index] = source.group }
                var edges: [Edge] = []
                for index in stride(from: 0, to: source.edges.count, by: 3) {
                    let start = source.edges[index], end = source.edges[index + 1], marking = source.edges[index + 2]
                    guard vertexIndex(start), vertexIndex(end), marking != Int.min else { return nil }
                    let neighbor = marking <= -3 ? -marking - 3 : marking
                    guard neighbor < geometry.faces.count else { return nil }
                    edges.append(Edge(start: start, end: end, neighbor: neighbor, contourOnly: marking <= -3))
                }
                let contour = Ink(source.contour)
                let coolSilhouette: CGColor?
                if family == .mixedHero, let visibleContour = contour.coolHeroSilhouette {
                    if let cached = coolSilhouettes[visibleContour] {
                        coolSilhouette = cached
                    } else {
                        let color = visibleContour.color
                        coolSilhouettes[visibleContour] = color
                        coolSilhouette = color
                    }
                } else {
                    coolSilhouette = nil
                }
                builtFaces.append(Face(indices: source.indices, group: source.group, material: source.material,
                                       contour: contour.color, crease: Ink(source.crease).color, edges: edges,
                                       coolSilhouette: coolSilhouette, beltCover: source.beltCover == true))
            }
            var byFace = [[Int]](repeating: [], count: builtFaces.count)
            var under: [Int] = []
            var foreground: [Int] = []
            var automatic: [Int] = []
            var builtDecals: [Decal] = []
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            var glowOverhang = 0.0
            for source in geometry.decals {
                let minimum = switch source.kind {
                case .glow: 1
                case .line, .ring, .flame: 2
                case .inlay, .armorPanel: 3
                }
                guard source.points.count >= minimum, source.points.allSatisfy(vertexIndex),
                      source.face >= -2, source.face < builtFaces.count,
                      source.depthPoint.map(vertexIndex) ?? true,
                      source.phase?.isFinite != false,
                      source.material.map({ source.face >= 0 && geometry.materials.indices.contains($0) }) ?? true else { return nil }
                for index in source.points { groups[index] = source.group }
                if let depthPoint = source.depthPoint { groups[depthPoint] = source.group }
                let authoredInk = Ink(source.color)
                // These unlit metallized inlays bypass the chassis palette.
                // Keep their wheel silhouette but lose the flat silver disk.
                let silverKeyline = family == .mixedHero && source.kind == .inlay
                    && source.material == nil && authoredInk.isSilverInlay
                let ink = silverKeyline ? authoredInk.blueprintMetal : authoredInk
                let glow: CGGradient?
                if source.kind == .glow || source.kind == .flame {
                    // Match the web sprite's shoulder only on mounted glow
                    // points. No extra reach, flame change or screen-space veil.
                    let webGlow = family == .hive || (family == .mixedHero && source.kind == .glow && source.face >= 0)
                    let stops: [CGFloat] = webGlow ? [0, 0.25, 0.6, 1] : [0, 0.38, 1]
                    let alphas: [CGFloat] = webGlow ? [1, 0.55, 0.15, 0] : [1, 0.26, 0]
                    let components = alphas.flatMap { [ink.red, ink.green, ink.blue, $0] }
                    glow = CGGradient(colorSpace: colorSpace, colorComponents: components,
                                      locations: stops, count: stops.count)
                    glowOverhang = max(glowOverhang, source.kind == .flame ? source.width * 2.2 : source.radius)
                } else {
                    glow = nil
                }
                let flame: CGGradient? = source.kind == .flame ? CGGradient(
                    colorSpace: colorSpace, colorComponents: [1, 1, 1, 0.95, ink.red, ink.green, ink.blue, 0.85,
                                                             ink.red, ink.green, ink.blue, 0],
                    locations: [0, 0.3, 1], count: 3
                ) : nil
                let index = builtDecals.count
                builtDecals.append(Decal(data: source, color: ink.color, glow: glow, flame: flame,
                                         silverKeyline: silverKeyline))
                if source.face < 0, source.automaticDepth == true { automatic.append(index) }
                else if source.face == -2 { under.append(index) }
                else if source.face == -1 { foreground.append(index) }
                else { byFace[source.face].append(index) }
            }
            ribbonMarks = family == .mixedHero ? Self.bindRibbon(geometry, faces: &builtFaces) : []
            faces = builtFaces
            decals = builtDecals
            if family == .mixedHero, let core = builtFrames[0].sockets["core"] {
                // Pick one authored emitter near the core. Mounted guns are
                // never used as a fallback if the reactor has no shell light.
                var pick: Int?
                var strength = 0.0
                for (index, item) in builtDecals.enumerated() {
                    let source = item.data
                    guard source.kind == .glow, source.role == .shellLight, source.face >= 0 else { continue }
                    let offset = builtFrames[0].vertices[source.points[0]] - core
                    let distance2 = offset.x * offset.x + offset.y * offset.y + offset.z * offset.z
                    guard distance2 <= 64 else { continue }
                    let score = source.radius * source.alpha / (1 + distance2 * 0.015)
                    if score > strength {
                        pick = index
                        strength = score
                    }
                }
                overdriveEmitter = pick
            } else {
                overdriveEmitter = nil
            }
            faceDecals = byFace
            floorDecals = under
            foregroundDecals = foreground
            automaticDecals = automatic
            vertexGroups = groups
            var movable: [String: Attachment] = [:]
            for (key, part) in geometry.components ?? [:] {
                let name = key.hasPrefix("tool_") ? "slot_" + String(key.dropFirst(5)) : key == "part_trim" ? "part_core" : key
                guard let vertices = part.vertices, vertices.allSatisfy(vertexIndex) else { continue }
                movable[name, default: Attachment()].vertices += vertices
                movable[name, default: Attachment()].sockets += part.sockets
            }
            attachments = movable
            moduleCastings = family == .mixedHero
                ? Self.connectedCastings(geometry, faces: builtFaces)
                : [:]
            phaseFaceGroups = family == .mixedHero ? Self.buildPhaseFaceGroups(geometry, faceCount: builtFaces.count) : []

            var parts: [Primitive] = []
            var envelope = PieceEnvelope()
            for primitive in geometry.primitives ?? [] {
                guard let center = Self.point(primitive.center), primitive.reconfigureHash.isFinite,
                      primitive.vertices.allSatisfy(vertexIndex), primitive.faces.allSatisfy(builtFaces.indices.contains),
                      primitive.decals.allSatisfy(builtDecals.indices.contains) else { return nil }
                let points = primitive.vertices + primitive.decals.flatMap { geometry.decals[$0].points }
                let radius = points.map { index -> Double in
                    let vector = builtFrames[0].vertices[index] - center
                    return sqrt(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z)
                }.max() ?? 0
                envelope.reach = max(envelope.reach, hypot(center.x, center.y) + radius)
                envelope.low = min(envelope.low, center.z - radius)
                envelope.high = max(envelope.high, center.z + radius)
                parts.append(Primitive(data: primitive, center: center))
            }
            primitives = parts
            pieceEnvelope = envelope
            let vents = Set(geometry.ventFaces ?? [])
            guard vents.allSatisfy(builtFaces.indices.contains) else { return nil }
            ventFaces = vents
            guard geometry.lensFace.map(builtFaces.indices.contains) ?? true else { return nil }
            lensFace = geometry.lensFace
            guard geometry.driveFace.map(builtFaces.indices.contains) ?? true else { return nil }
            driveFace = geometry.driveFace
            driveOpenColor = geometry.driveOpenColor.map { css in
                let ink = Ink(css)
                return Point3(Double(ink.red), Double(ink.green), Double(ink.blue)) * 255
            }
            if let faces = geometry.hoistFaces {
                guard faces.count == 2, faces.allSatisfy(builtFaces.indices.contains) else { return nil }
            }
            hoistFaces = geometry.hoistFaces
            var rods: [Linkage] = []
            for source in geometry.linkages ?? [] {
                let points = source.points.compactMap(Self.point)
                guard source.vertices.allSatisfy(vertexIndex), points.count == source.vertices.count,
                      let start = Self.point(source.start), let end = Self.point(source.end),
                      let pressDelta = Self.point(source.pressDelta), let exposureDelta = Self.point(source.exposureDelta) else {
                    return nil
                }
                rods.append(Linkage(vertices: source.vertices, points: points, start: start, end: end,
                                    pressDelta: pressDelta, exposureDelta: exposureDelta))
            }
            linkages = rods
            func prepareHinges(_ definitions: [Geometry.Hinge]?) -> [Hinge]? {
                var result: [Hinge] = []
                for source in definitions ?? [] {
                    guard source.vertices.allSatisfy(vertexIndex),
                          let pivot = Self.point(source.pivot), let axis = Self.point(source.axis), axis != .zero,
                          source.radians.isFinite else { return nil }
                    result.append(Hinge(vertices: source.vertices, pivot: pivot, axis: axis, radians: source.radians))
                }
                return result
            }
            guard let lids = prepareHinges(geometry.hinges), let spokes = prepareHinges(geometry.hiveSpokes),
                  let cloaks = prepareHinges(geometry.reaperCloaks) else { return nil }
            hinges = lids
            hiveSpokes = spokes
            reaperCloaks = cloaks
            var links: [TailLink] = []
            for link in geometry.snakeLinks ?? [] {
                guard link.vertices.allSatisfy(vertexIndex), link.sockets.allSatisfy(socketNames.contains),
                      let pivot = Self.point(link.pivot), link.heading.isFinite,
                      link.length.isFinite, link.length > 0 else { return nil }
                links.append(TailLink(vertices: link.vertices, sockets: link.sockets, pivot: pivot,
                                      heading: link.heading, length: link.length))
            }
            guard links.isEmpty || (links.count == 5 && pitch > 0) else { return nil }
            tailLinks = links
            let partsByKey = geometry.visibilityGroups ?? []
            guard Set(partsByKey.map(\.part)).count == partsByKey.count else { return nil }
            for part in partsByKey {
                guard part.faces.allSatisfy(builtFaces.indices.contains), part.decals.allSatisfy(builtDecals.indices.contains),
                      part.vertices?.allSatisfy(vertexIndex) != false,
                      part.pivotSocket.map(socketNames.contains) != false, part.axisSocket.map(socketNames.contains) != false
                else { return nil }
            }
            mountParts = Dictionary(uniqueKeysWithValues: partsByKey.map { ($0.part, $0) })
            sawPart = partsByKey.first { $0.kind == .saw && $0.vertices != nil && $0.pivotSocket != nil && $0.axisSocket != nil }
            let bays = geometry.hiveBayFaces ?? []
            guard bays.allSatisfy({ builtFaces.indices.contains($0.socket) && builtFaces.indices.contains($0.lidInner) }) else {
                return nil
            }
            hiveBayFaces = bays
            hiveEngines = builtDecals.indices.filter { builtDecals[$0].data.role == .hiveEngine }
            if let motion = geometry.secondaryCycle {
                let frames = motion.frames.map { $0.compactMap(Self.point) }
                guard !motion.vertices.isEmpty, motion.vertices.allSatisfy(vertexIndex), !frames.isEmpty,
                      frames.allSatisfy({ $0.count == motion.vertices.count }) else { return nil }
                secondaryCycle = SecondaryCycle(vertices: motion.vertices, frames: frames)
            } else {
                secondaryCycle = nil
            }

            var reach = 0.0, low = 0.0, high = 0.0
            for frame in builtFrames {
                for p in frame.vertices {
                    reach = max(reach, hypot(p.x, p.y))
                    low = min(low, p.z)
                    high = max(high, p.z)
                }
                if let maximumRadius = frame.radius?.max() {
                    if maximumRadius.isFinite { glowOverhang = max(glowOverhang, maximumRadius) }
                }
            }
            if let secondaryCycle {
                for frame in secondaryCycle.frames {
                    for p in frame {
                        reach = max(reach, hypot(p.x, p.y))
                        low = min(low, p.z)
                        high = max(high, p.z)
                    }
                }
            }
            if let pin = tailLinks.first?.pivot {
                let chain = tailLinks.reduce(0) { $0 + $1.length }
                reach = max(reach, hypot(pin.x, pin.y) + chain + 5)
            }
            let padding = min(16, 5 + glowOverhang * geometry.scale)
            let across = ceil(reach * geometry.scale + padding)
            let bottom = floor((low * cos(pitch) - reach * sin(pitch)) * geometry.scale - padding)
            let top = ceil((high * cos(pitch) + reach * sin(pitch)) * geometry.scale + padding)
            guard across <= 256, top - bottom <= 512 else { return nil }
            let occupiedBounds = CGRect(x: -across, y: bottom, width: 2 * across, height: top - bottom)
            if let canvas, canvas.count == 4, canvas.allSatisfy(\.isFinite) {
                let shared = CGRect(x: canvas[0], y: canvas[1], width: canvas[2], height: canvas[3])
                bounds = (0...512).contains(shared.size.width) && (0...512).contains(shared.size.height)
                    && shared.contains(occupiedBounds) ? shared : occupiedBounds
            } else {
                bounds = occupiedBounds
            }
        }

        func canvas(for animation: PieceAnimation?) -> CGRect {
            guard let animation, canAnimatePieces else { return bounds }
            let padding = 16.0
            let reach = pieceEnvelope.reach * scale
            let low = (pieceEnvelope.low * screenCosine - pieceEnvelope.reach * screenSine) * scale
            let high = (pieceEnvelope.high * screenCosine + pieceEnvelope.reach * screenSine) * scale
            let expansion: Double
            let drop: Double
            let rise: Double
            switch animation.kind {
            case .arrival:
                expansion = 20 / animation.actorScale
                rise = (170 * screenCosine + 20 * screenSine) / animation.actorScale
                drop = rise * 0.11
            case .reconfigure:
                let worldReach = reach * animation.actorScale
                let worldLow = abs(pieceEnvelope.low * scale * animation.actorScale - 21)
                let worldHigh = abs(pieceEnvelope.high * scale * animation.actorScale - 21)
                let worldExtent = hypot(worldReach, max(worldLow, worldHigh) * 0.9)
                expansion = 0.45 * (4 + worldExtent * 0.6) / animation.actorScale
                drop = expansion
                rise = expansion
            }
            let halfWidth = ceil(reach + expansion + padding)
            let bottom = floor(low - drop - padding)
            let top = ceil(high + rise + padding)
            return CGRect(x: -halfWidth, y: bottom, width: 2 * halfWidth, height: top - bottom)
        }

        // The ten authored «Лента» donors share the same first two castings.
        // Use component-local face order, never absolute offsets into the robot.
        // Unknown layouts keep their original art. Never infer from hero tint.
        private static func bindRibbon(_ geometry: Geometry, faces: inout [Face]) -> [RibbonMark] {
            var marks: [RibbonMark] = []
            for slot in ["armL", "armR"] {
                let left = slot == "armL"
                guard let part = geometry.components?["tool_" + slot],
                      part.sockets.contains("beltCassette" + slot), part.sockets.contains(slot + "Belt0"),
                      [51, 54, 82].contains(part.faces.count), part.faces.allSatisfy({ faces.indices.contains($0) }),
                      (2...3).contains(part.decals.count),
                      part.decals.allSatisfy({ geometry.decals.indices.contains($0) }),
                      let line = part.decals.first, geometry.decals[line].kind == .line,
                      geometry.decals[line].face == part.faces[17],
                      part.decals.dropFirst().allSatisfy({ geometry.decals[$0].kind == .glow }),
                      let last = part.decals.last else { continue }
                let back = part.faces[0], top = part.faces[6], outer = part.faces[left ? 24 : 20]
                guard faces[back].indices.count == 8, faces[top].indices.count == 4,
                      faces[outer].indices.count == 4 else { continue }
                // Parallelogram corners in the authored winding. Keep the rear
                // and top seams continuous, including on the reflected arm.
                func attach(_ index: Int, _ o: Int, _ u: Int, _ v: Int) {
                    let q = faces[index].indices
                    marks.append(RibbonMark(origin: q[o], across: q[u], along: q[v],
                                            firstLight: part.decals[1], lastLight: last, spine: index == top))
                    faces[index].ribbonTag = UInt8(marks.count)
                }
                attach(back, left ? 1 : 0, left ? 0 : 1, left ? 4 : 5)
                attach(top, left ? 3 : 2, left ? 2 : 3, left ? 0 : 1)
                attach(outer, left ? 1 : 0, left ? 0 : 1, left ? 2 : 3)
            }
            return marks
        }

        /// One lookup per panel at paint time; explicitly map bolted-on
        /// payloads to the same parent group used for the rigid motion.
        private static func buildPhaseFaceGroups(_ geometry: Geometry, faceCount: Int) -> [Int8] {
            let ownership = HeroAttachmentMotion.attachments(
                Dictionary(uniqueKeysWithValues: PhaseBlinkGroup.allCases.map { ($0, Int8($0.rawValue)) }))
            var result = [Int8](repeating: -1, count: faceCount)
            for (key, component) in (geometry.components ?? [:]).sorted(by: { $0.key < $1.key }) {
                let name = key.hasPrefix("tool_") ? "slot_" + String(key.dropFirst(5)) : key == "part_trim" ? "part_core" : key
                guard let group = ownership[name] else { continue }
                for face in component.faces where result.indices.contains(face) { result[face] = group }
            }
            return result
        }

        // A mixed hero's exporter preserves component ownership, but doesn't
        // include primitive metadata. Shared vertex indices reconstruct rigid
        // castings without tearing welded surfaces; do this once, at mesh load.
        private static func connectedCastings(_ geometry: Geometry, faces: [Face]) -> [String: [Casting]] {
            let allowed = Set(["part_core", "part_legs", "part_back", "part_head", "slot_armL", "slot_armR",
                               "tool_armL", "tool_armR"])
            let decalsByFace = Dictionary(grouping: geometry.decals.indices, by: { geometry.decals[$0].face })
            var result: [String: [Casting]] = [:]
            let physicalVertices = Set(faces.flatMap(\.indices))
            for (key, component) in geometry.components ?? [:] where allowed.contains(key) {
                let beltCassette: Point3?
                if key.hasPrefix("tool_") {
                    let slot = String(key.dropFirst(5))
                    guard let marker = geometry.idle.sockets["beltCassette" + slot].flatMap(Self.point) else { continue }
                    beltCassette = marker
                } else {
                    beltCassette = nil
                }
                let ids = component.faces.filter { faces.indices.contains($0) }.sorted()
                var parent = Array(ids.indices)
                var owner: [Int: Int] = [:]
                func root(_ start: Int) -> Int {
                    var i = start
                    while parent[i] != i { i = parent[i] }
                    return i
                }
                for (index, face) in ids.enumerated() {
                    for vertex in faces[face].indices {
                        if let other = owner[vertex] {
                            let a = root(index), b = root(other)
                            if a != b { parent[max(a, b)] = min(a, b) }
                        } else { owner[vertex] = index }
                    }
                }
                var byRoot: [Int: [Int]] = [:]
                for (index, face) in ids.enumerated() { byRoot[root(index), default: []].append(face) }
                var castings = byRoot.values.map { group in
                    let core = Set(group.flatMap { faces[$0].indices })
                    let decals = group.flatMap { decalsByFace[$0] ?? [] }
                    let detail = decals.flatMap { geometry.decals[$0].points }.filter { !physicalVertices.contains($0) }
                    return Casting(vertices: core.union(detail).sorted(), faces: group,
                                   geometryCount: core.count)
                }.sorted {
                    $0.geometryCount == $1.geometryCount
                        ? ($0.faces.first ?? 0) < ($1.faces.first ?? 0)
                        : $0.geometryCount > $1.geometryCount
                }
                // A wrist-coordinate tool has separate indices by design.
                // Keep it bolted to the casting closest to its authored
                // wrist origin; don't let its mass reorder the lanes or
                // shift the casting's center of rotation.
                if key.hasPrefix("slot_arm"),
                   let tool = geometry.components?["tool_" + String(key.dropFirst(5))],
                   let wrist = geometry.idle.sockets[tool.anchor].flatMap(Self.point) {
                    var nearest: (index: Int, distance: Double)?
                    for (index, casting) in castings.enumerated() {
                        for vertex in casting.faces.flatMap({ faces[$0].indices }) {
                            guard let point = Self.point(geometry.idle.vertices[vertex]) else { continue }
                            let delta = point - wrist
                            let d = delta.x * delta.x + delta.y * delta.y + delta.z * delta.z
                            if d < (nearest?.distance ?? .infinity) { nearest = (index, d) }
                        }
                    }
                    if let index = nearest?.index {
                        let fittingFaces = Set(ids)
                        let toolFaces = Set(tool.faces.filter { faces.indices.contains($0) }).subtracting(fittingFaces)
                        let own = Set(toolFaces.flatMap { faces[$0].indices })
                        let marks = toolFaces.flatMap { decalsByFace[$0] ?? [] }
                        let detail = marks.flatMap { geometry.decals[$0].points }.filter { !physicalVertices.contains($0) }
                        let armVertices = Set(castings.flatMap(\.vertices))
                        castings[index].mountedVertices = own.union(detail).subtracting(armVertices).sorted()
                        castings[index].faces.append(contentsOf: toolFaces.sorted())
                    }
                }
                if let cassette = beltCassette {
                    // Only the cassette and short feed throat move. Barrel,
                    // muzzle collars, receiver and the arm stay bolted even
                    // if the upgraded weapon fires on the first playing tick.
                    func distance(_ casting: Casting) -> Double {
                        let vertices = Set(casting.faces.flatMap { faces[$0].indices }).sorted()
                        let center = vertices.reduce(Point3.zero) { $0 + (Self.point(geometry.idle.vertices[$1]) ?? .zero) }
                            / Double(max(1, vertices.count))
                        let d = center - cassette
                        return d.x * d.x + d.y * d.y + d.z * d.z
                    }
                    let safe = castings.map { (casting: $0, distance: distance($0)) }
                        .filter { $0.distance < 2.48 * 2.48 }
                        .sorted { $0.distance == $1.distance ? ($0.casting.faces.first ?? 0) < ($1.casting.faces.first ?? 0)
                                                             : $0.distance < $1.distance }
                    // Older or incompatible assets get the untouched pose.
                    if safe.count == 2 { result[key] = safe.map(\.casting) }
                } else {
                    result[key] = castings
                }
            }
            return result
        }

        private struct FittingPanel {
            var opacity = 1.0
            var lockShade: UInt8 = 0
        }

        // Define the rail in projected model units. Previously a negative Y
        // travel and positive Z lift almost cancelled at the hero camera pitch.
        // Shoulder rails follow the current rig, not a fixed left/right guess.
        private func fittingRail(_ key: String, heading: Double, removing: Bool) -> SIMD2<Double> {
            switch key {
            case "part_head": return SIMD2(0, 1)
            case "part_legs": return SIMD2(0, -1)
            case "part_core": return SIMD2(removing ? -1 : 1, 0)
            case "part_back":
                let x = -11 * cos(heading)
                let y = 7 * screenCosine - 11 * sin(heading) * screenSine
                let length = hypot(x, y)
                return length > 0.001 ? SIMD2(x, y) / length : SIMD2(0, 1)
            default:
                let x = sin(heading), y = -cos(heading) * screenSine
                let length = hypot(x, y)
                let side = key == "slot_armL" ? -1.0 : 1.0
                return length > 0.001 ? SIMD2(x, y) * (side / length) : SIMD2(side, 0)
            }
        }

        private func animateModule(_ flight: ModuleFlight, heading: Double, world: inout [Point3]) -> [FittingPanel] {
            var result = [FittingPanel](repeating: FittingPanel(), count: faces.count)
            let q = min(1, max(0, flight.progress))
            guard q > 0, q < 1 else { return result }
            let removing = q < 0.50
            let clock = removing ? q * 2 : (q - 0.50) * 2
            let side = removing ? -1.0 : 1.0
            let size = flight.compact ? 0.5 : 1.0
            for key in flight.groups.sorted() {
                guard let castings = moduleCastings[key] else { continue }
                let rail = fittingRail(key, heading: heading, removing: removing)
                let tangent = SIMD2(-rail.y, rail.x)
                for (index, casting) in castings.enumerated() {
                    if flight.keepsCarrier && index == 0 { continue }
                    // Match AssemblyArt's four staggered lock indicators.
                    let lane = Double(index % 4)
                    let delay = lane * 0.065
                    let span = 1 - 0.195
                    let t = min(1, max(0, (clock - delay) / span))
                    let smooth = t * t * (3 - 2 * t)
                    let reach = removing ? smooth : 1 - smooth
                    if reach <= 0 { continue }

                    // Separate removal and insertion arcs. Rigid panels turn
                    // square before the final straight slide along the rail.
                    let along = size * (18 + 1.6 * lane) * reach
                    let fold = reach * reach
                    let across = size * ((lane - 1.5) * 5 + side * 8) * fold
                    let plane = rail * along + tangent * across
                    let depth = side * size * (5 + lane) * reach
                    let offset = Point3(plane.x, plane.y * screenSine - depth * screenCosine,
                                        plane.y * screenCosine + depth * screenSine)
                    let center = casting.vertices.reduce(Point3.zero) { $0 + world[$1] }
                        / Double(max(1, casting.vertices.count))
                    let transform = LiveMeshPieceAnimation.Transform(center: center, offset: offset,
                        axis: Point3(tangent.x, tangent.y, 0.72), angle: side * size * fold * 0.78)
                    for v in casting.vertices { world[v] = transform.apply(world[v]) }
                    for v in casting.mountedVertices { world[v] = transform.apply(world[v]) }

                    // Fade the last 5% of travel completely before changing
                    // hardware. Only the approaching contact receives a short
                    // pulse from the existing three-step reactor palette.
                    let fade = min(1, max(0, (reach - 0.18) / 0.77))
                    let opacity = 1 - fade * fade * (3 - 2 * fade)
                    let pulse = removing ? 0.0 : max(0, 1 - abs(reach - 0.14) / 0.14)
                    let shade = UInt8((pulse * (flight.compact ? 1 : 2)).rounded())
                    let panel = FittingPanel(opacity: opacity, lockShade: shade)
                    for face in casting.faces { result[face] = panel }
                }
            }
            return result
        }

        /// Existing solid panels and their edge decals stay in the same
        /// depth-sorted hero mesh. No panel owns or moves a muzzle socket.
        private func seatBelt(_ landing: BeltLanding, heading: Double, world: inout [Point3]) -> [FittingPanel]? {
            guard let castings = moduleCastings[landing.key], castings.count == 2,
                  landing.progress >= 0, landing.progress < 1 else { return nil }
            let slot = "slot_" + String(landing.key.dropFirst(5))
            let rail = fittingRail(slot, heading: heading, removing: false)
            let tangent = SIMD2(-rail.y, rail.x)
            var result = [FittingPanel](repeating: FittingPanel(), count: faces.count)
            for (index, casting) in castings.enumerated() {
                let start = index == 0 ? 0.20 : 0.0
                let seat = index == 0 ? 0.88 : 0.58
                let t = min(1, max(0, (landing.progress - start) / (seat - start)))
                let reach = 1 - t * t * (3 - 2 * t)
                let fold = reach * reach
                let plane = rail * ((index == 0 ? 9.0 : 6.0) * reach)
                    + tangent * ((index == 0 ? 2.3 : -1.6) * fold)
                let lift = (index == 0 ? 3.2 : 1.8) * fold
                let offset = Point3(plane.x, plane.y * screenSine - lift * screenCosine,
                                    plane.y * screenCosine + lift * screenSine)
                let center = casting.vertices.reduce(Point3.zero) { $0 + world[$1] }
                    / Double(max(1, casting.vertices.count))
                let turn = (index == 0 ? 0.32 : -0.22) * fold
                let motion = LiveMeshPieceAnimation.Transform(center: center, offset: offset,
                                                               axis: Point3(tangent.x, tangent.y, 0.72), angle: turn)
                for v in casting.vertices { world[v] = motion.apply(world[v]) }
                let fade = min(1, max(0, t / 0.28))
                let opacity = fade * fade * (3 - 2 * fade)
                let pulse = max(0, 1 - abs(landing.progress - seat) / 0.11) * opacity
                let panel = FittingPanel(opacity: opacity, lockShade: UInt8((2 * pulse).rounded()))
                for face in casting.faces { result[face] = panel }
            }
            return result
        }

        private struct AnimatedPieces {
            var faceOpacity: [Double]
            var mutedDecals: [Bool]
        }

        private func animatePieces(_ animation: PieceAnimation, bob: Double,
                                   rotate: (Point3, Group) -> Point3, world: inout [Point3]) -> AnimatedPieces {
            let sampler = LiveMeshPieceAnimation(kind: animation.kind, progress: animation.progress, seed: animation.seed,
                                                 visualScale: scale * animation.actorScale)
            var result = AnimatedPieces(faceOpacity: [Double](repeating: 1, count: faces.count),
                                        mutedDecals: [Bool](repeating: false, count: decals.count))
            if sampler.isAtRest { return result }

            for (index, part) in primitives.enumerated() {
                let center = rotate(part.center, part.data.group ?? .upper) + Point3(0, 0, bob)
                let sample = sampler.sample(index: index, count: primitives.count, center: center,
                                            reconfigureHash: part.data.reconfigureHash)
                if sample.opacity < 1 {
                    for id in part.data.faces { result.faceOpacity[id] = sample.opacity }
                }
                if sample.mutesDecals {
                    for id in part.data.decals { result.mutedDecals[id] = true }
                }
                guard let motion = sample.transform else { continue }
                for index in part.data.vertices { world[index] = motion.apply(world[index]) }
                for id in part.data.decals where !result.mutedDecals[id] {
                    for point in decals[id].data.points { world[point] = motion.apply(world[point]) }
                }
            }
            for id in decals.indices where decals[id].data.face < 0 {
                let placement = decals[id].data
                let reference = placement.depthPoint ?? placement.points[0]
                let origin = world[reference]
                if let point = sampler.freeDecal(at: origin) {
                    let offset = point - origin
                    for index in placement.points { world[index] += offset }
                    if !placement.points.contains(reference) { world[reference] = point }
                } else {
                    result.mutedDecals[id] = true
                }
            }
            return result
        }

        func project(_ pose: Pose) -> ProjectedFrame {
            typealias CycleSample = (first: Frame, second: Frame, blend: Double, weight: Double)
            func cycle(_ phase: Double, weight: Double, repeats: Bool) -> CycleSample {
                let progress = repeats ? phase - floor(phase) : max(0, min(1, phase))
                let step = progress * Double(repeats ? walk.count : walk.count - 1)
                let index = min(walk.count - 1, Int(step))
                let next = repeats ? (index + 1) % walk.count : min(index + 1, walk.count - 1)
                return (walk[index], walk[next], step - Double(index), weight)
            }
            let stride = max(0, min(1, pose.strideWeight))
            let recoil = max(0, min(1, pose.recoil))
            let movement = cycle(pose.stridePhase, weight: stride, repeats: pose.repeatsCycle)
            let tread = pose.mixedTreadPhase.map { cycle($0, weight: 1, repeats: true) }
            // Tread position follows travel, but the collar and both tracks share the body's lift.
            let treadLiftOffset = tread.map { tread in
                let rest = idle.sockets["pelvis"]?.z ?? 0
                func lift(_ sample: CycleSample) -> Double {
                    let first = sample.first.sockets["pelvis"]?.z ?? rest
                    let second = sample.second.sockets["pelvis"]?.z ?? rest
                    return (first + (second - first) * sample.blend - rest) * sample.weight
                }
                return lift(movement) - lift(tread)
            } ?? 0
            let weaponMotion = pose.weaponRecoil.keys.sorted().compactMap { name -> (frame: Frame, strength: Double)? in
                guard let frame = weaponTracks[name], let amount = pose.weaponRecoil[name], amount > 0 else { return nil }
                return (frame, min(1, amount))
            }
            func samples(for group: Group) -> CycleSample {
                group == .legs ? tread ?? movement : movement
            }
            func animated(_ rest: Point3, _ first: Point3, _ second: Point3, _ fired: Point3,
                          blend: Double, weight: Double) -> Point3 {
                let walkStep: Point3 = (second - first) * blend
                let walkOffset: Point3 = (first + walkStep - rest) * weight
                let fireOffset: Point3 = (fired - rest) * recoil
                return (rest + walkOffset) + fireOffset
            }

            let legs = Rotation(pose.legsHeading), torso = Rotation(pose.torsoHeading)
            func animatedSocket(_ name: String, _ rest: Point3) -> Point3 {
                let group = Group.socket(name)
                let sample = samples(for: group)
                var point = animated(rest, sample.first.sockets[name] ?? rest, sample.second.sockets[name] ?? rest,
                                     fire.sockets[name] ?? rest, blend: sample.blend, weight: sample.weight)
                for track in weaponMotion {
                    if let anchor = track.frame.sockets[name] { point += (anchor - rest) * track.strength }
                }
                if group == .legs { point.z += treadLiftOffset }
                return point
            }
            func animatedVertex(_ index: Int) -> Point3 {
                let rest = idle.vertices[index]
                let group = vertexGroups[index]
                let sample = samples(for: group)
                var point = animated(rest, sample.first.vertices[index], sample.second.vertices[index], fire.vertices[index],
                                     blend: sample.blend, weight: sample.weight)
                for track in weaponMotion { point += (track.frame.vertices[index] - rest) * track.strength }
                if group == .legs { point.z += treadLiftOffset }
                return point
            }
            // Both web joints lie on the torso's local vertical. Their animated positions give
            // the tilted rotation axis, including its displacement during the walk cycle.
            let neck = animatedSocket("neck", idle.sockets["neck"] ?? Point3(0, 0, 33))
            let waist = animatedSocket("waist", idle.sockets["waist"] ?? Point3(0, 0, 15.15))
            let shaft = neck - waist
            let shaftLength = sqrt(shaft.x * shaft.x + shaft.y * shaft.y + shaft.z * shaft.z)
            let axis = shaftLength > 1e-6 ? shaft / shaftLength : Point3(0, 0, 1)
            let headLift = axis * pose.mixedHeadLift
            let relative = pose.headHeading - pose.torsoHeading
            let headSine = sin(relative), headCosine = cos(relative)
            let reaper = pose.reaperMotion
            let reaperRig = reaper.map(ReaperRig.init)
            let scytheMask = reaper?.scytheMask ?? 0
            let tilt = pose.upperLean + SIMD2(0, min(1, max(0, pose.dashLean)) * 0.20)
            let angle = hypot(tilt.x, tilt.y)
            let upperMotion = angle > 1e-5 ? LiveMeshPieceAnimation.Transform(
                center: waist, offset: .zero, axis: Point3(-tilt.y, tilt.x, 0), angle: min(0.22, angle)
            ) : nil
            let breath = Point3(0, 0, pose.upperBreath)
            func upper(_ point: Point3) -> Point3 {
                torso.apply((upperMotion?.apply(point) ?? point) + breath)
            }
            let fold = min(1, max(0, pose.spiderFold))
            let pelvis = idle.sockets["pelvis"] ?? waist
            func rotate(_ point: Point3, _ group: Group) -> Point3 {
                if let reaperRig { return torso.apply(reaperRig.turn(point, in: group)) }
                switch group {
                case .legs:
                    guard fold > 0 else { return legs.apply(point) }
                    let d = point - pelvis
                    let tuck = fold * min(1, hypot(d.x, d.y) / 22)
                    return legs.apply(pelvis + Point3(d.x * (1 - 0.32 * tuck), d.y * (1 - 0.32 * tuck),
                                                      d.z * (1 - 0.48 * tuck)))
                case .head:
                    let offset = point - neck
                    let turn = Point3(axis.y * offset.z - axis.z * offset.y,
                                      axis.z * offset.x - axis.x * offset.z,
                                      axis.x * offset.y - axis.y * offset.x)
                    let parallel = (axis.x * offset.x + axis.y * offset.y + axis.z * offset.z) * (1 - headCosine)
                    let sweep: Point3 = offset * headCosine + turn * headSine
                    let rotated: Point3 = sweep + axis * parallel
                    return upper(neck + rotated + headLift)
                default: return upper(point)
                }
            }
            func screen(_ point: Point3) -> CGPoint {
                CGPoint(x: point.x * scale, y: (point.y * screenSine + point.z * screenCosine) * scale)
            }
            var world = idle.vertices.indices.map { index in
                rotate(animatedVertex(index), vertexGroups[index])
            }

            // Orient the solid links toward the projected trail. Rebuild the chain from the first
            // pin so the stretched ground projection cannot pull any hinge out of its socket.
            var tailSockets: [String: Point3] = [:]
            if let first = tailLinks.first, !pose.mixedTailJoints.isEmpty {
                let pin = legs.apply(first.pivot)
                var cursor = SIMD2(pin.x, pin.y)
                for (index, link) in tailLinks.enumerated() {
                    let delta = pose.mixedTailJoints[index + 1] - pose.mixedTailJoints[index]
                    let direction = (delta.x == 0 && delta.y == 0) ? pose.legsHeading + .pi : atan2(delta.y / screenSine, delta.x)
                    let offset = Point3(cursor.x - link.pivot.x, cursor.y - link.pivot.y, 0)
                    let transform = LiveMeshPieceAnimation.Transform(center: link.pivot, offset: offset,
                                                                     axis: Point3(0, 0, 1), angle: direction - link.heading)
                    for vertex in link.vertices { world[vertex] = transform.apply(animatedVertex(vertex)) }
                    for key in link.sockets {
                        if let rest = idle.sockets[key] { tailSockets[key] = transform.apply(animatedSocket(key, rest)) }
                    }
                    cursor += SIMD2(cos(direction), sin(direction)) * link.length
                }
            }
            if pose.mixedSawAngle != 0, let saw = sawPart, !pose.hiddenMountParts.contains(saw.part),
               let vertices = saw.vertices, let pivotKey = saw.pivotSocket, let axisKey = saw.axisSocket,
               let base = idle.sockets[pivotKey], let end = idle.sockets[axisKey] {
                let pivot = animatedSocket(pivotKey, base)
                let rotorAxis = animatedSocket(axisKey, end) - pivot
                if rotorAxis != .zero {
                    let spin = LiveMeshPieceAnimation.Transform(center: pivot, offset: .zero, axis: rotorAxis, angle: pose.mixedSawAngle)
                    for vertex in vertices { world[vertex] = rotate(spin.apply(animatedVertex(vertex)), vertexGroups[vertex]) }
                }
            }
            if stride > 0 || recoil > 0 {
                for rod in linkages {
                    // Orient each piston from its fixed pivot to the displaced gate hinge.
                    let pivot = rod.end + rod.pressDelta * stride + rod.exposureDelta * recoil
                    let basis = ArticulatedLinkBasis.strut(from: rod.start, to: pivot)
                    for (vertex, point) in zip(rod.vertices, rod.points) {
                        world[vertex] = rotate(basis.move(point), vertexGroups[vertex])
                    }
                }
            }
            func articulate(_ parts: [Hinge], phase: Double) {
                guard phase != 0 else { return }
                for part in parts {
                    let hinge = LiveMeshPieceAnimation.Transform(center: part.pivot, offset: .zero, axis: part.axis,
                                                                angle: part.radians * phase)
                    for vertex in part.vertices {
                        world[vertex] = rotate(hinge.apply(idle.vertices[vertex]), vertexGroups[vertex])
                    }
                }
            }
            articulate(hinges, phase: stride)
            articulate(hiveSpokes, phase: pose.headHeading - pose.torsoHeading)
            if let reaper, reaper.time != 0 {
                for (index, cloak) in reaperCloaks.enumerated() {
                    let bend = 0.32 + sin(reaper.time * 4 + Double(index)) * 0.1 - cloak.radians
                    let hinge = LiveMeshPieceAnimation.Transform(center: cloak.pivot, offset: .zero,
                                                                axis: cloak.axis, angle: bend)
                    for vertex in cloak.vertices {
                        world[vertex] = rotate(hinge.apply(idle.vertices[vertex]), vertexGroups[vertex])
                    }
                }
            }
            if let secondaryCycle, let phase = pose.secondaryPhase {
                let step = (phase - floor(phase)) * Double(secondaryCycle.frames.count)
                let index = min(secondaryCycle.frames.count - 1, Int(step))
                let blend = step - Double(index)
                let a = secondaryCycle.frames[index], b = secondaryCycle.frames[(index + 1) % secondaryCycle.frames.count]
                for (sample, vertex) in secondaryCycle.vertices.enumerated() {
                    let point = a[sample] + (b[sample] - a[sample]) * blend
                    world[vertex] = rotate(point, vertexGroups[vertex])
                }
            }
            let bob: Double
            if let reaper {
                bob = 2 * sin(reaper.time * 2) - 7.5 * recoil
            } else {
                bob = pose.hiveMotion.map { 2 * sin($0.time * 1.4) } ?? 0
            }
            if let hive = pose.hiveMotion {
                for index in hiveEngines {
                    let source = decals[index].data
                    world[source.points[1]].z -= 2 * sin(hive.time * 25 + (source.phase ?? 0))
                }
            }
            if bob != 0 { for index in world.indices { world[index].z += bob } }
            let pieces = pose.pieceAnimation.map { animatePieces($0, bob: bob, rotate: rotate, world: &world) }
            let fittingPieces = pose.moduleFlight.map { flight -> [FittingPanel]? in
                guard flight.progress > 0, flight.progress < 1 else { return nil }
                return animateModule(flight, heading: pose.torsoHeading, world: &world)
            } ?? pose.beltLanding.flatMap { seatBelt($0, heading: pose.torsoHeading, world: &world) }
            // Apply after articulated motion, before depth sorting. The
            // inverse projection preserves the authored assembly path for
            // every heading, including the moving muzzle and rotating saw.
            var portTransforms: [String: LiveMeshPieceAnimation.Transform] = [:]
            if let hammerWind, let entry = pose.hammerWindEntry, pose.pieceAnimation == nil {
                portTransforms["hammerStrike"] = hammerWind.apply(to: &world, yaw: torso, entry: entry,
                                                                   progress: pose.stridePhase)
            }
            if !pose.attachmentOffsets.isEmpty || !pose.attachmentRotations.isEmpty {
                // A bolted-on rack shares the parent pivot during a phase
                // split, but uses its own pivot when it is being fitted.
                var moving = attachments
                for (child, parent) in [("slot_shL", "part_core"), ("slot_shR", "part_core"),
                                        ("slot_chest", "part_core"), ("slot_back", "part_back")] {
                    if let turn = pose.attachmentRotations[child], turn.w != 0,
                       turn == pose.attachmentRotations[parent],
                       pose.attachmentOffsets[child] == pose.attachmentOffsets[parent],
                       let payload = moving.removeValue(forKey: child) {
                        moving[parent, default: Attachment()].vertices += payload.vertices
                        moving[parent, default: Attachment()].sockets += payload.sockets
                    }
                }
                for (key, part) in moving {
                    let delta = pose.attachmentOffsets[key] ?? .zero
                    let turn = part.vertices.isEmpty ? SIMD4<Double>.zero : pose.attachmentRotations[key] ?? .zero
                    guard delta != .zero || turn.w != 0 else { continue }
                    let movement = Point3(delta.x, delta.y * screenSine - delta.z * screenCosine,
                                          delta.y * screenCosine + delta.z * screenSine) / scale
                    let center = turn.w == 0 ? Point3.zero :
                        part.vertices.reduce(Point3.zero) { $0 + world[$1] } / Double(part.vertices.count)
                    let axis = turn.w == 0 ? Point3(0, 0, 1) : Point3(turn.x, turn.y, turn.z)
                    let transform = LiveMeshPieceAnimation.Transform(center: center, offset: movement, axis: axis, angle: turn.w)
                    for index in part.vertices { world[index] = transform.apply(world[index]) }
                    for port in part.sockets { portTransforms[port] = transform }
                }
            }
            let drawing = world.map(screen)
            let sockets: [String: CGPoint] = pieces == nil ? Dictionary(uniqueKeysWithValues: idle.sockets.map { name, rest in
                let anchor = tailSockets[name] ?? rotate(animatedSocket(name, rest), Group.socket(name))
                let point = (portTransforms[name]?.apply(anchor) ?? anchor) + Point3(0, 0, bob)
                return (name, screen(point))
            }) : [:]

            var hiddenFaces = Set<Int>(), hiddenDecals = Set<Int>()
            for key in pose.hiddenMountParts {
                guard let part = mountParts[key] else { continue }
                hiddenFaces.formUnion(part.faces)
                hiddenDecals.formUnion(part.decals)
            }
            var visible: [Int] = []
            visible.reserveCapacity(faces.count / 2)
            // The broad chest face sorts by its midpoint, 5–6 units above
            // the flush receiver. Correct that height difference only while
            // looking at the front. The actual projection stays at the belt.
            let beltDepth = screenSine * 6 * min(1, max(0, -sin(pose.torsoHeading) * 2))
            // The light follows the transformed chassis, including yaw and
            // separated modules. A face pointing away retains its base color.
            let drive = driveMaterials.isEmpty ? 0 : max(0, min(1, pose.driveBoost))
            let reactorRest = rotate(animatedSocket("core", idle.sockets["core"] ?? Point3(0, 0, 24.5)), .upper) + Point3(0, 0, bob)
            let reactor = portTransforms["core"]?.apply(reactorRest) ?? reactorRest
            let phaseLevels = phaseFaceGroups.isEmpty ? nil : pose.phaseConductance?.levels
            let projected = faces.enumerated().map { index, face -> ProjectedFrame.Face in
                var nx = 0.0, ny = 0.0, nz = 0.0, depth = 0.0
                var center = Point3.zero
                for (offset, start) in face.indices.enumerated() {
                    let end = face.indices[(offset + 1) % face.indices.count]
                    let v = world[start], w = world[end]
                    nx += (v.y - w.y) * (v.z + w.z)
                    ny += (v.z - w.z) * (v.x + w.x)
                    nz += (v.x - w.x) * (v.y + w.y)
                    depth += -v.y * screenCosine + v.z * screenSine
                    if drive > 0 { center += v }
                }
                let magnitude = sqrt(nx * nx + ny * ny + nz * nz)
                let normal = magnitude > 1e-6 ? Point3(nx, ny, nz) / magnitude : Point3.zero
                let facing = -normal.y * screenCosine + normal.z * screenSine
                let opacity = (pieces?.faceOpacity[index] ?? 1) * (fittingPieces?[index].opacity ?? 1)
                let scytheIsVisible = scytheMask == 0 || (face.group.scytheBit & scytheMask) == 0
                let visibleFace = facing > 0.0005 && opacity >= 0.004 && scytheIsVisible && !hiddenFaces.contains(index)
                    && (recoil > 0.05 || !ventFaces.contains(index))
                if visibleFace { visible.append(index) }
                let lit = normal.x * light.x + normal.y * light.y + normal.z * light.z
                let shade = Int((max(0, min(1, lit)) * 15).rounded())
                var driveShade = 0
                var reactorStep = 0
                if drive > 0 && visibleFace {
                    let delta = reactor - center / Double(face.indices.count)
                    let lengthSquared = delta.x * delta.x + delta.y * delta.y + delta.z * delta.z
                    let toward = max(0, (normal.x * delta.x + normal.y * delta.y + normal.z * delta.z)
                                     / sqrt(max(1, lengthSquared)))
                    let falloff = 1 / (1 + lengthSquared / 400)
                    let grazing = 1 - max(0, min(1, facing))
                    let intensity = drive * (0.88 * toward * falloff + 0.32 * grazing * grazing)
                    reactorStep = min(6, Int((intensity * 8).rounded()))
                }
                if visibleFace, let fittingPieces, !driveMaterials.isEmpty {
                    driveShade = max(driveShade, Int(fittingPieces[index].lockShade))
                }
                var phaseLight = 0.0
                if visibleFace, let phaseLevels {
                    let group = Int(phaseFaceGroups[index])
                    if phaseLevels.indices.contains(group) {
                        phaseLight = phaseLevels[group]
                        // Share the existing depth-sorted bounce-light palette.
                        // Don't fill a projected shadow or paint across the cut.
                        driveShade = max(driveShade, Int((phaseLight * 2).rounded()))
                    }
                }
                // Compare energy before mapping to separate palettes. A tied
                // lock or phase contact keeps its cold, recognisable cue.
                if reactorStep > driveShade * 2 { driveShade = 3 + reactorStep }
                let area = magnitude * 0.5 * facing * scale * scale
                let sortDepth = depth / Double(face.indices.count) + (face.beltCover ? beltDepth : 0)
                return ProjectedFrame.Face(normal: normal, visible: visibleFace, depth: sortDepth,
                                           shade: shade, driveShade: driveShade, edgeAlpha: softensEdges ? 0.39 + 0.61 * max(0, min(1, area / 19)) : 1,
                                           opacity: opacity, phaseLight: phaseLight)
            }
            visible.sort {
                let a = projected[$0].depth, b = projected[$1].depth
                return a == b ? $0 < $1 : a < b
            }

            func intensity(_ id: Int, _ fallback: Double, group: Group, _ value: (Frame) -> [Double]?) -> Double {
                func sample(_ frame: Frame) -> Double {
                    guard let values = value(frame), values.indices.contains(id) else { return fallback }
                    return values[id]
                }
                let motion = samples(for: group)
                let rest = sample(idle), first = sample(motion.first), second = sample(motion.second)
                var result = rest + (first + (second - first) * motion.blend - rest) * motion.weight + (sample(fire) - rest) * recoil
                for track in weaponMotion { result += (sample(track.frame) - rest) * track.strength }
                return result
            }
            let charge = min(max(pose.lensCharge ?? 0, 0), 1)
            let hiveFire = pose.hiveMotion?.fire ?? 0
            let accents = decals.enumerated().map { index, decal in
                var alpha = intensity(index, decal.data.alpha, group: decal.data.group, \.alpha)
                var radius = intensity(index, decal.data.radius, group: decal.data.group, \.radius)
                switch decal.data.role {
                case .shellLight:
                    // The emitting strip is flush with the shell. At grazing
                    // angles a full-width additive stroke bleeds over its edge.
                    guard projected.indices.contains(decal.data.face) else {
                        return ProjectedFrame.Accent(alpha: 0, radius: 0)
                    }
                    let n = projected[decal.data.face].normal
                    let facing = max(0, min(1, (-n.y * screenCosine + n.z * screenSine) / 0.62))
                    alpha *= facing * facing * (3 - 2 * facing)
                    radius *= 0.68 + 0.32 * facing
                    let boost = max(0, min(1, pose.driveBoost))
                    alpha = min(1, alpha * (1 + boost * 0.6))
                    radius *= 1 + boost * 0.25
                case .reactor: alpha = pose.reactorOpacity ?? alpha
                case .turret: radius = pose.turretRadius ?? radius
                case .wardenLensLine: alpha = 0.5 + charge * 0.45
                case .wardenLensGlow:
                    alpha = charge > 0.05 ? charge * 0.86 : 0
                    radius = 1.5 + charge * 5
                case .wardenCoreGlow:
                    alpha = recoil > 0.05 ? recoil * 0.52 : 0
                    radius = 5 + recoil * 5
                case .sluiceOutletLine: alpha = 0.45 + stride * 0.54
                case .sluiceDriveGlow:
                    alpha = recoil > 0.03 ? recoil * 0.7 : 0
                    radius = decal.data.radius
                case .dockDriveLine: alpha = recoil > 0.05 ? decal.data.alpha : 0
                case .hiveEngine: radius = decal.data.width
                case .hiveCoreGlow: radius = 11 + hiveFire * 6
                case .hiveRing: alpha = 0.3 + hiveFire * 0.6
                case .hiveBayBar: alpha = stride > 0.04 ? decal.data.alpha : 0
                case .hiveLidInner: alpha = pose.hiveMotion?.launching == true ? decal.data.alpha : 0
                case nil: break
                }
                // A light strip or an armor inlay must fade with its own face;
                // do not switch it off abruptly midway through detachment.
                if let fittingPieces, fittingPieces.indices.contains(decal.data.face) {
                    alpha *= fittingPieces[decal.data.face].opacity
                }
                if pieces?.mutedDecals[index] == true || hiddenDecals.contains(index)
                    || (scytheMask != 0 && (decal.data.group.scytheBit & scytheMask) != 0) {
                    alpha = 0
                }
                let glowScale = pose.worldGlowScale ?? scale
                return ProjectedFrame.Accent(alpha: CGFloat(max(0, min(1, alpha))), radius: CGFloat(max(0, radius) * glowScale))
            }
            var under: [Int] = [], over: [Int] = []
            for index in automaticDecals {
                let placement = decals[index].data
                let center = world[placement.depthPoint ?? placement.points[0]]
                if -center.y * screenCosine + center.z * screenSine < decalSeparator { under.append(index) }
                else { over.append(index) }
            }
            let signal: ProjectedFrame.Signal?
            if let lensFace {
                let off = Point3(0x65, 0x3a, 0x25), on = Point3(0xff, 0xeb, 0xa8)
                signal = ProjectedFrame.Signal(face: lensFace, tint: off + (on - off) * (charge * 0.8))
            } else if let driveFace {
                if let driveOpenColor {
                    signal = recoil > 0.05 ? ProjectedFrame.Signal(face: driveFace, tint: driveOpenColor) : nil
                } else {
                    let off = Point3(0x36, 0x53, 0x5c), on = Point3(0xca, 0xff, 0xf5)
                    signal = ProjectedFrame.Signal(face: driveFace, tint: off + (on - off) * recoil)
                }
            } else {
                signal = nil
            }
            let hoistSignal = pose.dockHoist.flatMap { hoist in
                hoistFaces.map { indices in
                    let off = Point3(0x3b, 0x32, 0x4e)
                    let on = hoist.closed ? Point3(0xff, 0xae, 0x98) : Point3(0xff, 0xd0, 0x8a)
                    return ProjectedFrame.Signal(face: indices[hoist.side < 0 ? 0 : 1], tint: off + (on - off) * 0.85)
                }
            }
            var baySignals: [ProjectedFrame.Signal] = []
            var barTint: Point3?
            if let hive = pose.hiveMotion {
                let venting = hive.exposure > 0.04
                let socket: Point3
                if venting {
                    let off = Point3(0x3b, 0x56, 0x4f), on = Point3(0xa6, 0xff, 0xbf)
                    socket = off + (on - off) * (hive.exposure * 0.65)
                } else {
                    socket = hive.launching ? Point3(0xac, 0x66, 0x2e) : Point3(0x67, 0x41, 0x33)
                }
                barTint = venting ? Point3(0xd5, 0xff, 0xe2) : Point3(0xff, 0xe1, 0x94)
                for bay in hiveBayFaces {
                    if stride > 0.04 { baySignals.append(ProjectedFrame.Signal(face: bay.socket, tint: socket)) }
                    if hive.launching {
                        baySignals.append(ProjectedFrame.Signal(face: bay.lidInner, tint: Point3(0x75, 0x41, 0x25)))
                    }
                }
            }
            let depths = pose.blueprint ? world.map { (-$0.y * screenCosine + $0.z * screenSine) * scale } : nil
            return ProjectedFrame(mesh: self, vertices: drawing, depths: depths, faces: projected, visible: visible,
                                  accents: accents, automaticUnder: under, automaticOver: over,
                                  signal: signal, hoistSignal: hoistSignal, baySignals: baySignals, barTint: barTint,
                                  sockets: sockets, radiance: CGFloat(max(0, min(1, pose.heroRadiance))),
                                  driveAccent: CGFloat(drive))
        }
    }

    struct Rotation {
        let sine: Double
        let cosine: Double

        init(_ heading: Double) { sine = sin(heading); cosine = cos(heading) }

        func apply(_ p: Point3) -> Point3 {
            // The web rig's local y axis points forward. Battle headings point up on screen.
            Point3(sine * p.x + cosine * p.y, -cosine * p.x + sine * p.y, p.z)
        }
    }

    struct Ink: Hashable {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let alpha: CGFloat

        init(_ css: String) {
            if css.first == "#", let value = UInt32(css.dropFirst(), radix: 16) {
                red = CGFloat((value >> 16) & 255) / 255
                green = CGFloat((value >> 8) & 255) / 255
                blue = CGFloat(value & 255) / 255
                alpha = 1
            } else {
                let raw = css.drop(while: { $0 != "(" }).dropFirst().dropLast()
                let channels = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                red = channels.count >= 3 ? channels[0] / 255 : 0.27
                green = channels.count >= 3 ? channels[1] / 255 : 0.32
                blue = channels.count >= 3 ? channels[2] / 255 : 0.38
                alpha = channels.count == 4 ? channels[3] : 1
            }
        }

        private init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        private var luminance: CGFloat { red * 0.2126 + green * 0.7152 + blue * 0.0722 }
        private var chroma: CGFloat { max(red, max(green, blue)) - min(red, min(green, blue)) }

        var isSilverInlay: Bool { luminance >= 0.40 && chroma <= 0.14 }

        var coolHeroSilhouette: Ink? {
            // The authored cyan strut keyline is opaque in the web palette,
            // but imported at .57. Give that hue its legibility back only on
            // exposed outside edges; leave internal folds at the source alpha.
            guard alpha >= 0.45, alpha < 0.92, blue - red >= 0.18,
                  green - red >= 0.18 else { return nil }
            return Ink(red: red, green: green, blue: blue, alpha: 0.92)
        }

        var blueprintMetal: Ink {
            let shade = min(1, luminance / 0.55)
            // Auxiliary native hardware belongs to the low web glass range.
            // Keep the source shading on the surface instead of one flat tint.
            return Ink(red: (3 + 13 * shade) / 255,
                       green: (9 + 26 * shade) / 255,
                       blue: (20 + 41 * shade) / 255, alpha: 1)
        }

        static func heroShellRamp(_ ramp: [Ink]) -> [Ink] {
            guard ramp.count == 16, let first = ramp.first, let last = ramp.last else {
                return ramp.map(\.blueprintGlass)
            }
            // The procedural-web m/l/d/r ramps are already baked into these
            // assets. Keep that pigment and its 16 shade steps, but keep the
            // chassis opaque in the native depth painter.
            let webBlue = (0.95...0.98).contains(first.alpha) && last.luminance <= 0.47
                && last.blue >= last.green + 0.025 && last.blue >= last.red + 0.055
                && last.luminance - first.luminance >= 0.035
                && ramp.allSatisfy { abs($0.alpha - first.alpha) < 0.0001 }
            if webBlue {
                return ramp.map { Ink(red: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
            }
            let nativeSteel = first.alpha >= 0.98 && last.chroma <= 0.14
                && last.luminance >= 0.18 && last.luminance - first.luminance >= 0.035
                && ramp.allSatisfy { $0.chroma <= 0.14 }
            if nativeSteel { return ramp.map(\.blueprintMetal) }
            // Lamps, lens faces, coils and other identity trims keep their
            // separate saturation instead of being recast as hull glass.
            return ramp.map(\.blueprintGlass)
        }

        // Match the web's dark glass, not a wireframe with see-through rear edges.
        // Preserve the ramp's light/dark ordering and keep saturated trim distinct.
        var blueprintGlass: Ink {
            let shade = red * 0.2126 + green * 0.7152 + blue * 0.0722
            let chroma = max(red, max(green, blue)) - min(red, min(green, blue))
            let trim = min(0.82, max(0, (chroma - 0.18) * 2.8))
            let shell = 1 - trim
            return Ink(red: shell * (0.026 + 0.14 * shade) + trim * red,
                       green: shell * (0.05 + 0.26 * shade) + trim * green,
                       blue: shell * (0.096 + 0.49 * shade) + trim * blue,
                       alpha: min(alpha, 0.96))
        }

        var color: CGColor { CGColor(red: red, green: green, blue: blue, alpha: alpha) }
    }

    struct ProjectedFrame: Sendable {
        struct Face: Sendable {
            let normal: Point3
            let visible: Bool
            let depth: Double
            let shade: Int
            let driveShade: Int
            let edgeAlpha: Double
            let opacity: Double
            let phaseLight: Double
        }

        struct Accent: Sendable {
            let alpha: CGFloat
            let radius: CGFloat
        }

        struct Signal: Sendable {
            let face: Int
            let tint: Point3

            var color: CGColor {
                CGColor(red: CGFloat(tint.x.rounded() / 255), green: CGFloat(tint.y.rounded() / 255),
                        blue: CGFloat(tint.z.rounded() / 255), alpha: 1)
            }
        }

        struct WreckFragment {
            var faces: Set<Int>
            var bounds: CGRect
            var depth: Double
            var paintOrder: [Int] = []

            var area: CGFloat { bounds.width * bounds.height }

            func distance(to other: Self) -> Double {
                let dx = Double(bounds.midX - other.bounds.midX), dy = Double(bounds.midY - other.bounds.midY)
                let dz = depth - other.depth
                return dx * dx + dy * dy + dz * dz
            }
        }

        private struct PaintColors {
            let signal: CGColor?
            let hoist: CGColor?
            let bays: [Int: CGColor]
            let bar: CGColor?
        }

        let mesh: Mesh
        let vertices: [CGPoint]
        let depths: [Double]?
        let faces: [Face]
        let visible: [Int]
        let accents: [Accent]
        let automaticUnder: [Int]
        let automaticOver: [Int]
        let signal: Signal?
        let hoistSignal: Signal?
        let baySignals: [Signal]
        let barTint: Point3?
        let sockets: [String: CGPoint]
        let radiance: CGFloat
        let driveAccent: CGFloat

        private static let energizedEdge = CGColor(red: 0.74, green: 0.94, blue: 1.0, alpha: 1)
        private static let edgeHalo = CGColor(red: 0.17, green: 0.62, blue: 1.0, alpha: 1)
        private static let wheelKeyline = CGColor(red: 0.40, green: 0.77, blue: 0.97, alpha: 1)
        private static let reactorAccent = CGGradient(
            colorSpace: CGColorSpaceCreateDeviceRGB(),
            colorComponents: [1, 0.31, 0.60, 1, 1, 0.22, 0.54, 0.56, 1, 0.23, 0.52, 0],
            locations: [0, 0.46, 1], count: 3
        )

        var geometryBounds: CGRect? {
            bounds(for: visible)?.insetBy(dx: -2, dy: -2)
        }

        private func bounds(for indices: [Int]) -> CGRect? {
            guard !indices.isEmpty else { return nil }
            var x0 = CGFloat.infinity, y0 = CGFloat.infinity, x1 = -CGFloat.infinity, y1 = -CGFloat.infinity
            for index in indices {
                for vertex in mesh.faces[index].indices {
                    let point = vertices[vertex]
                    x0 = min(x0, point.x)
                    y0 = min(y0, point.y)
                    x1 = max(x1, point.x)
                    y1 = max(y1, point.y)
                }
            }
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }

        func wreckFragments(limit: Int) -> [WreckFragment] {
            let visibleFaces = Set(visible)
            let parts = mesh.wreckFaceGroups().compactMap { group -> WreckFragment? in
                let selected = group.filter(visibleFaces.contains)
                guard let bounds = bounds(for: selected) else { return nil }
                let depth = selected.reduce(0.0) { $0 + faces[$1].depth } / Double(selected.count)
                return WreckFragment(faces: Set(selected), bounds: bounds, depth: depth)
            }.sorted {
                if $0.area == $1.area { return ($0.faces.min() ?? 0) < ($1.faces.min() ?? 0) }
                return $0.area > $1.area
            }
            var fragments = Array(parts.prefix(limit))
            // Keep the entire silhouette within the piece budget by joining small trim to nearby armor.
            for part in parts.dropFirst(limit) {
                guard let closest = fragments.indices.min(by: { fragments[$0].distance(to: part) < fragments[$1].distance(to: part) }) else { continue }
                fragments[closest].faces.formUnion(part.faces)
                fragments[closest].bounds = fragments[closest].bounds.union(part.bounds)
            }
            let extents = Dictionary(uniqueKeysWithValues: visible.compactMap { index in
                bounds(for: [index]).map { (index, $0.insetBy(dx: -mesh.lineWidth, dy: -mesh.lineWidth)) }
            })
            return fragments.map { fragment in
                var result = fragment
                let padding = max(1.5, mesh.lineWidth * 1.5)
                result.bounds = result.bounds.insetBy(dx: -padding, dy: -padding).integral
                // Later front-facing plates still occlude their neighbors at the moment of defeat.
                result.paintOrder = visible.drop(while: { !fragment.faces.contains($0) }).filter { face in
                    fragment.faces.contains(face) || extents[face]?.intersects(result.bounds) == true
                }
                return result
            }
        }

        private var colors: PaintColors {
            PaintColors(signal: signal?.color, hoist: hoistSignal?.color,
                        bays: baySignals.reduce(into: [:]) { $0[$1.face] = $1.color },
                        bar: barTint.map { CGColor(red: $0.x / 255, green: $0.y / 255, blue: $0.z / 255, alpha: 1) })
        }

        // Most faces are already in the right order. A long plate can sort
        // after a protruding part even where that part is in front of it.
        // Cut out only the portion on the camera side of the plate's plane.
        struct Occlusion {
            var holes: [Int: [[CGPoint]]] = [:]
            var hidden: Set<Int> = []
        }

        private struct ProjectedPlate {
            let face: Int
            let order: Int
            let points: [CGPoint]
            let bounds: CGRect
            let near: Double
            let far: Double
            // Camera depth at a screen point is ax + by + c.
            let a: Double
            let b: Double
            let c: Double

            func portionInFront(of other: ProjectedPlate, tolerance: Double) -> [CGPoint]? {
                let dx = a - other.a, dy = b - other.b, offset = c - other.c
                func gap(_ p: CGPoint) -> Double { dx * p.x + dy * p.y + offset }
                guard points.contains(where: { gap($0) > tolerance }),
                      other.points.contains(where: { gap($0) > tolerance }) else { return nil }
                if points.allSatisfy({ gap($0) >= 0 }) { return points }

                var cut = [CGPoint]()
                cut.reserveCapacity(points.count + 1)
                var p = points.last!, previous = gap(p)
                for q in points {
                    let d = gap(q)
                    if (previous > 0) != (d > 0) {
                        let t = previous / (previous - d)
                        cut.append(CGPoint(x: p.x + t * (q.x - p.x), y: p.y + t * (q.y - p.y)))
                    }
                    if d > 0 { cut.append(q) }
                    p = q
                    previous = d
                }
                return cut.count >= 3 ? cut : nil
            }
        }

        // Visible convex polygons wind counterclockwise in the y-up projection.
        // A separating edge on either polygon rules out an overlap.
        private enum Coverage { case separate, partial, full }
        private func coverage(of subject: [CGPoint], by polygon: [CGPoint]) -> Coverage {
            var full = true
            var p = polygon.last!
            for q in polygon {
                let dx = q.x - p.x, dy = q.y - p.y
                if abs(dx) + abs(dy) > 0.0001 {
                    var inside = false
                    for v in subject {
                        let d = dx * (v.y - p.y) - dy * (v.x - p.x)
                        if d < 0 { full = false }
                        if d > 0.0001 { inside = true }
                    }
                    if !inside { return .separate }
                }
                p = q
            }
            return full ? .full : .partial
        }

        func occlusion() -> Occlusion {
            var result = Occlusion()
            guard let depths else { return result }
            let sine = mesh.screenSine, cosine = mesh.screenCosine
            var surfaces = [ProjectedPlate]()
            surfaces.reserveCapacity(visible.count)
            for (order, index) in visible.enumerated() {
                let indices = mesh.faces[index].indices
                let points = indices.map { vertices[$0] }
                let n = faces[index].normal
                // Backface culling has already removed edge-on planes.
                let facing = -n.y * cosine + n.z * sine
                let a = -n.x / facing, b = -(n.y * sine + n.z * cosine) / facing
                let c = depths[indices[0]] - a * points[0].x - b * points[0].y
                var left = CGFloat.infinity, bottom = CGFloat.infinity, far = Double.infinity
                var right = -left, top = -bottom, near = -far
                for i in indices {
                    let p = vertices[i]
                    left = min(left, p.x)
                    right = max(right, p.x)
                    bottom = min(bottom, p.y)
                    top = max(top, p.y)
                    // Chamfered quads can twist slightly. Bound their real
                    // vertices so a grazing plane cannot reach a distant part.
                    far = min(far, depths[i])
                    near = max(near, depths[i])
                }
                surfaces.append(ProjectedPlate(face: index, order: order, points: points,
                    bounds: CGRect(x: left, y: bottom, width: right - left, height: top - bottom),
                    near: near, far: far, a: a, b: b, c: c))
            }
            surfaces.sort { $0.bounds.minX < $1.bounds.minX }
            // Ignore nearly flush seams, well below one texel at battle size.
            let tolerance = 0.06 * mesh.scale
            // Sweep across screen X. Only compare faces that overlap in the
            // projection and could have reversed depth within that overlap.
            for i in surfaces.indices {
                let a = surfaces[i]
                for j in (i + 1)..<surfaces.count {
                    let b = surfaces[j]
                    if b.bounds.minX >= a.bounds.maxX { break }
                    guard b.bounds.minY < a.bounds.maxY, a.bounds.minY < b.bounds.maxY else { continue }
                    let (front, plate) = a.order < b.order ? (a, b) : (b, a)
                    guard front.near > plate.far + tolerance, faces[front.face].opacity >= 0.999,
                          !result.hidden.contains(plate.face) else { continue }
                    guard let hole = front.portionInFront(of: plate, tolerance: tolerance) else { continue }
                    switch coverage(of: plate.points, by: hole) {
                    case .separate: continue
                    case .full:
                        result.hidden.insert(plate.face)
                        result.holes[plate.face] = nil
                    case .partial:
                        if coverage(of: hole, by: plate.points) != .separate {
                            result.holes[plate.face, default: []].append(hole)
                        }
                    }
                }
            }
            return result
        }

        private func exclude(_ holes: [[CGPoint]], from index: Int, in context: CGContext) {
            // Opposite winding subtracts the foreground polygon. Clip them
            // successively so two overlapping holes never expose the plate.
            let region = mesh.faceDecals[index].isEmpty ? bounds(for: [index]) : nil
            let r = (region ?? mesh.bounds).insetBy(dx: -2, dy: -2)
            for hole in holes {
                context.beginPath()
                context.move(to: CGPoint(x: r.minX, y: r.minY))
                context.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                context.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                context.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                context.closePath()
                context.move(to: hole[0])
                for p in hole.dropFirst() { context.addLine(to: p) }
                context.closePath()
                context.clip()
            }
        }

        func draw(in context: CGContext) {
            context.setLineCap(.round)
            context.setLineJoin(.round)
            let colors = self.colors
            for index in mesh.floorDecals { drawDecal(index, in: context, barColor: colors.bar) }
            for index in automaticUnder { drawDecal(index, in: context, barColor: colors.bar) }
            if depths != nil {
                let mask = occlusion()
                for index in visible where !mask.hidden.contains(index) {
                    if let holes = mask.holes[index] {
                        context.saveGState()
                        exclude(holes, from: index, in: context)
                        drawFace(index, colors: colors, in: context)
                        context.restoreGState()
                    } else {
                        drawFace(index, colors: colors, in: context)
                    }
                }
            } else {
                for index in visible { drawFace(index, colors: colors, in: context) }
            }
            for index in mesh.foregroundDecals { drawDecal(index, in: context, barColor: colors.bar) }
            for index in automaticOver { drawDecal(index, in: context, barColor: colors.bar) }
        }

        func drawWreck(_ fragment: WreckFragment, in context: CGContext) {
            context.setLineCap(.round)
            context.setLineJoin(.round)
            let colors = self.colors
            for index in fragment.paintOrder {
                if fragment.faces.contains(index) {
                    drawFace(index, colors: colors, in: context)
                } else {
                    context.saveGState()
                    context.setBlendMode(.destinationOut)
                    context.setFillColor(mesh.materials[mesh.faces[index].material][faces[index].shade])
                    context.setAlpha(CGFloat(faces[index].opacity))
                    path(mesh.faces[index].indices, closed: true, in: context)
                    context.fillPath()
                    context.restoreGState()
                }
            }
        }

        private static let ribbonGlass = CGColor(red: 0.075, green: 0.26, blue: 0.62, alpha: 1)
        private static let ribbonIce = CGColor(red: 0.29, green: 0.87, blue: 1, alpha: 1)
        private static let ribbonGold = CGColor(red: 1, green: 0.69, blue: 0.20, alpha: 1)
        private static let ribbonGlint = CGColor(red: 1, green: 0.95, blue: 0.74, alpha: 1)

        // Painted in the surface's own depth pass, before its crease. The
        // projected vertices already include lean, swap, dash and reassembly.
        private func drawRibbon(_ mark: Mesh.RibbonMark, opacity: CGFloat, in context: CGContext) {
            let a = vertices[mark.origin], b = vertices[mark.across], d = vertices[mark.along]
            let ux = b.x - a.x, uy = b.y - a.y, vx = d.x - a.x, vy = d.y - a.y
            let area = abs(ux * vy - uy * vx)
            guard area > 2 else { return }
            let t = min(1, (area - 2) / 8)
            let weight = opacity * t * t * (3 - 2 * t)
            let pulse = max(accents[mark.firstLight].alpha, accents[mark.lastLight].alpha)
            func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                CGPoint(x: a.x + u * ux + v * vx, y: a.y + u * uy + v * vy)
            }
            func stripe(_ x: CGFloat, _ width: CGFloat, _ y: CGFloat, _ end: CGFloat, _ shift: CGFloat) {
                context.move(to: point(x, y))
                context.addLine(to: point(x + width, y))
                context.addLine(to: point(x + width + shift, end))
                context.addLine(to: point(x + shift, end))
                context.closePath()
            }
            context.beginPath()
            context.setFillColor(Self.ribbonGlass)
            context.setAlpha(weight * 0.76)
            stripe(0.055, 0.89, mark.spine ? 0 : 0.11, mark.spine ? 0.88 : 1, 0)
            context.fillPath()
            if mark.spine {
                context.setFillColor(Self.ribbonIce)
                context.setAlpha(weight * (0.77 + 0.23 * pulse))
                stripe(0.24, 0.52, 0.06, 0.42, 0)
                stripe(0.35, 0.30, 0.55, 0.77, 0)
                context.fillPath()
            } else {
                context.setFillColor(Self.ribbonGold)
                context.setAlpha(weight * (0.86 + 0.14 * pulse))
                for i in 0..<3 { stripe(0.105 + CGFloat(i) * 0.265, 0.155, 0.23, 0.78, 0.105) }
                context.fillPath()
                if pulse > 0.01 {
                    context.setAlpha(weight * pulse)
                    context.setFillColor(Self.ribbonGlint)
                    stripe(0.635, 0.155, 0.23, 0.78, 0.105)
                    context.fillPath()
                }
            }
            context.setAlpha(1)
        }

        private func drawFace(_ index: Int, colors: PaintColors, in context: CGContext) {
            let part = mesh.faces[index], face = faces[index]
            let override: CGColor?
            if index == signal?.face { override = colors.signal }
            else if index == hoistSignal?.face { override = colors.hoist }
            else { override = colors.bays[index] }
            if face.opacity < 1 { context.setAlpha(CGFloat(face.opacity)) }
            context.setFillColor(override ?? panelColor(material: part.material, face: face))
            path(part.indices, closed: true, in: context)
            context.fillPath()
            if face.opacity < 1 { context.setAlpha(1) }
            for decal in mesh.faceDecals[index] where mesh.decals[decal].data.kind == .armorPanel {
                drawDecal(decal, in: context, barColor: colors.bar)
            }
            if part.ribbonTag != 0 {
                drawRibbon(mesh.ribbonMarks[Int(part.ribbonTag) - 1], opacity: CGFloat(face.opacity), in: context)
            }
            strokeEdges(part, projected: face, index: index, signal: override, in: context)
            for decal in mesh.faceDecals[index] where mesh.decals[decal].data.kind != .armorPanel {
                drawDecal(decal, in: context, barColor: colors.bar)
            }
        }

        private func panelColor(material: Int, face: Face) -> CGColor {
            guard face.driveShade > 0 else { return mesh.materials[material][face.shade] }
            return mesh.driveMaterials[face.driveShade - 1][material][face.shade]
        }

        private func path(_ indices: [Int], closed: Bool, in context: CGContext) {
            context.beginPath()
            context.move(to: vertices[indices[0]])
            for index in indices.dropFirst() { context.addLine(to: vertices[index]) }
            if closed { context.closePath() }
        }

        private func strokeEdges(_ part: Mesh.Face, projected face: Face, index: Int, signal: CGColor?, in context: CGContext) {
            let blueprint = depths != nil
            let glass = mesh.isMixedHero && signal == nil
            let idleRim = glass ? max(0.38, self.radiance) : self.radiance
            let radiance = min(1, idleRim + CGFloat(face.phaseLight * 0.28))
            let weight = CGFloat(face.edgeAlpha * face.opacity)
            context.setAlpha(weight)
            context.setLineWidth(blueprint ? mesh.lineWidth * (0.89 + 0.32 * weight) : mesh.lineWidth)
            context.setStrokeColor(signal ?? part.contour)
            if radiance > 0.01, signal == nil {
                // Many visible panels only contribute interior folds.
                // Keep the rim paths, but never allocate one with no contour.
                var outline: CGMutablePath?
                if part.edges.isEmpty {
                    let path = CGMutablePath()
                    path.addLines(between: part.indices.map { vertices[$0] })
                    path.closeSubpath()
                    outline = path
                } else {
                    for edge in part.edges where edge.neighbor < 0 || !faces[edge.neighbor].visible {
                        if outline == nil { outline = CGMutablePath() }
                        outline?.move(to: vertices[edge.start])
                        outline?.addLine(to: vertices[edge.end])
                    }
                }
                if let silhouette = outline {
                    // Local bloom on the actual silhouette. Keep it bounded
                    // to the robot texture instead of washing out the HUD.
                    context.setAlpha(weight * radiance * (glass ? 0.16 : 0.31))
                    context.setLineWidth(mesh.lineWidth * (glass ? 1.75 + 0.35 * radiance : 2.65 + radiance))
                    context.setStrokeColor(Self.edgeHalo)
                    context.addPath(silhouette)
                    context.strokePath()
                    context.setAlpha(weight * (glass ? 0.78 + 0.17 * radiance : 0.58 + radiance * 0.40))
                    context.setLineWidth(mesh.lineWidth * (glass ? 0.96 + 0.12 * radiance : 0.85 + radiance * 0.35))
                    // The web uses separate contours for hull, darker struts
                    // and accent hardware. Don't bleach them into the same rim.
                    context.setStrokeColor(glass ? (part.coolSilhouette ?? part.contour) : Self.energizedEdge)
                    context.addPath(silhouette)
                    context.strokePath()
                }
            } else if part.edges.isEmpty {
                path(part.indices, closed: true, in: context)
                context.strokePath()
            } else {
                context.beginPath()
                for edge in part.edges where edge.neighbor < 0 || !faces[edge.neighbor].visible {
                    context.move(to: vertices[edge.start])
                    context.addLine(to: vertices[edge.end])
                }
                context.strokePath()
            }

            if !part.edges.isEmpty {
                // Heavy outer stroke, finer folds. Suppress the individual
                // sides of round joints and tiny bevels at battle scale.
                if blueprint {
                    context.setLineWidth(mesh.lineWidth * 0.83)
                    context.setAlpha(weight * 0.60)
                }
                let energized = radiance > 0.01 && signal == nil
                if energized {
                    context.setAlpha(weight * (glass ? 0.35 + radiance * 0.18 : 0.43 + radiance * 0.26))
                    context.setLineWidth(mesh.lineWidth * (glass ? 0.74 : 0.80))
                }
                context.setStrokeColor(signal ?? (energized ? (glass ? part.contour : Self.energizedEdge)
                                                           : blueprint ? part.contour : part.crease))
                context.beginPath()
                for edge in part.edges where !edge.contourOnly && edge.neighbor >= 0 {
                    let neighbor = faces[edge.neighbor]
                    guard neighbor.visible, face.depth > neighbor.depth || face.depth == neighbor.depth && index >= edge.neighbor else { continue }
                    let n = face.normal, p = neighbor.normal
                    let cosine = n.x * p.x + n.y * p.y + n.z * p.z
                    if let depths {
                        let a = vertices[edge.start], b = vertices[edge.end]
                        // Use the physical edge length so a long crease does
                        // not switch off when it turns towards the camera.
                        let dx = a.x - b.x, dy = a.y - b.y, dz = depths[edge.start] - depths[edge.end]
                        let length2 = dx * dx + dy * dy + dz * dz
                        let major = length2 >= 64
                        guard length2 >= 5, cosine <= (major ? 0.988 : 0.62) else { continue }
                    } else if cosine > 0.58 { continue }
                    context.move(to: vertices[edge.start])
                    context.addLine(to: vertices[edge.end])
                }
                context.strokePath()
            }
            context.setAlpha(1)
        }

        private func drawDecal(_ index: Int, in context: CGContext, barColor: CGColor?) {
            let decal = mesh.decals[index], placement = decal.data, accent = accents[index]
            guard accent.alpha > 0 else { return }
            switch placement.kind {
            case .armorPanel, .inlay:
                // Preserve the original helmet facets when exchanging heads.
                if placement.kind == .armorPanel && placement.group == .head { return }
                let color = placement.material.map { panelColor(material: $0, face: faces[placement.face]) } ?? decal.color
                context.setAlpha(accent.alpha)
                context.setFillColor(color)
                path(placement.points, closed: true, in: context)
                context.fillPath()
                if decal.silverKeyline {
                    context.setAlpha(accent.alpha * 0.65)
                    context.setLineWidth(mesh.lineWidth * 0.68)
                    context.setStrokeColor(Self.wheelKeyline)
                    path(placement.points, closed: true, in: context)
                    context.strokePath()
                }
                context.setAlpha(1)
            case .line, .ring:
                context.saveGState()
                context.setBlendMode(.plusLighter)
                context.setAlpha(accent.alpha)
                context.setLineWidth(CGFloat(placement.width) * (placement.role == .shellLight ? 0.92 : 1.3))
                context.setStrokeColor(placement.role == .hiveBayBar ? barColor ?? decal.color : decal.color)
                path(placement.points, closed: false, in: context)
                context.strokePath()
                context.restoreGState()
            case .glow:
                guard let gradient = decal.glow, accent.radius > 0 else { return }
                let center = vertices[placement.points[0]]
                context.saveGState()
                if depths != nil, placement.role == .shellLight, placement.face >= 0 {
                    path(mesh.faces[placement.face].indices, closed: true, in: context)
                    context.clip()
                }
                context.setBlendMode(.plusLighter)
                // Same clip and depth as the visible socket; no lighting
                // outside its facet and no overlay for a hidden emitter.
                if index == mesh.overdriveEmitter, driveAccent > 0, let reactor = Self.reactorAccent {
                    let reach = min(5.5 * CGFloat(mesh.scale), 1.35 * accent.radius)
                    context.setAlpha(min(0.52, accent.alpha * 0.62) * driveAccent)
                    context.drawRadialGradient(reactor, startCenter: center, startRadius: 0,
                                               endCenter: center, endRadius: reach, options: [])
                }
                context.setAlpha(accent.alpha)
                context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                           endRadius: accent.radius, options: [])
                context.restoreGState()
            case .flame:
                drawFlame(decal, accent: accent, in: context)
            }
        }

        private func drawFlame(_ decal: Mesh.Decal, accent: Accent, in context: CGContext) {
            guard let gradient = decal.flame, let glow = decal.glow, accent.radius > 0 else { return }
            let start = vertices[decal.data.points[0]], end = vertices[decal.data.points[1]]
            let dx = end.x - start.x, dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length > 0 else { return }
            let nx = -dy / length * accent.radius, ny = dx / length * accent.radius
            context.saveGState()
            context.setBlendMode(.plusLighter)
            context.setAlpha(accent.alpha)
            context.beginPath()
            context.move(to: CGPoint(x: start.x + nx, y: start.y + ny))
            context.addQuadCurve(to: CGPoint(x: start.x - nx, y: start.y - ny),
                                 control: CGPoint(x: end.x + dx * 0.3, y: end.y + dy * 0.3))
            context.closePath()
            context.clip()
            context.drawLinearGradient(gradient, start: start, end: end,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()

            context.saveGState()
            context.setBlendMode(.plusLighter)
            context.setAlpha(accent.alpha * 0.6)
            context.drawRadialGradient(glow, startCenter: start, startRadius: 0, endCenter: start,
                                       endRadius: accent.radius * 2.2, options: [])
            context.restoreGState()
        }
    }

    enum MountVisibility: Equatable, Sendable {
        case reaper(UInt8)
        case mixedHero(Set<MountPart>)

        var withAllParts: MountVisibility {
            switch self {
            case .reaper: .reaper(0)
            case .mixedHero: .mixedHero([])
            }
        }
    }

    struct PaintedFrame: Sendable {
        let headHeading: Double
        let sockets: [String: CGPoint]
        let hiveCanLaunch: Bool
        let visibility: MountVisibility?
        let geometryBounds: CGRect?
        let wreckPose: WreckPose?
    }

    struct WreckPose: Sendable {
        let mesh: Mesh
        let pose: Pose
    }

    @MainActor final class Surface {
        let bounds: CGRect
        let texture: SKMutableTexture
        private let width: Int
        private let height: Int
        private let mailbox = TextureUpdates()
        var paintedFrame: PaintedFrame? { mailbox.paintedFrame }
        var hasPaintedFrame: Bool { paintedFrame != nil }

        init(bounds: CGRect, family: AssetFamily, animation: LiveMeshPieceAnimation.Kind?,
             isSerpentHead: Bool, detailedHero: Bool = false) {
            self.bounds = bounds
            let longestSide = max(bounds.width, bounds.height)
            let texels: CGFloat = switch family {
            case .hero, .mixedHero: detailedHero ? min(5, 640 / longestSide) : min(3, 384 / longestSide)
            case .enemy: min(2, 128 / longestSide)
            case .hammer: min(2.5, (animation == .arrival ? 672 : 448) / longestSide)
            case .serpent: Self.serpentDensity(longestSide: longestSide, head: isSerpentHead, animation: animation)
            case .warden, .sluice, .dockkeeper, .reaper: Self.bossDensity(longestSide: longestSide, animation: animation)
            case .hive: min(2.5, (animation == .arrival ? 512 : 448) / longestSide)
            }
            width = Int(ceil(bounds.width * texels))
            height = Int(ceil(bounds.height * texels))
            texture = SKMutableTexture(size: CGSize(width: width, height: height))
            texture.filteringMode = .linear
        }

        private static func serpentDensity(longestSide: CGFloat, head: Bool, animation: LiveMeshPieceAnimation.Kind?) -> CGFloat {
            guard head else { return min(2, 112 / longestSide) }
            let limit: CGFloat = switch animation {
            case .arrival: 512
            case .reconfigure: 384
            case nil: 256
            }
            return min(2.5, limit / longestSide)
        }

        private static func bossDensity(longestSide: CGFloat, animation: LiveMeshPieceAnimation.Kind?) -> CGFloat {
            let limit: CGFloat = switch animation {
            case .arrival: 512
            case .reconfigure: 448
            case nil: 384
            }
            return min(2.5, limit / longestSide)
        }

        func submit(_ mesh: Mesh, pose: Pose, visibility: MountVisibility?) {
            guard mailbox.replace(with: TextureUpdates.Request(mesh: mesh, pose: pose, visibility: visibility)) else { return }
            texture.modifyPixelData { [mailbox, bounds, width, height] bytes, count in
                guard let request = mailbox.take(), let bytes, count >= width * height * 4,
                      let context = Self.makeContext(bytes: bytes, width: width, height: height) else { return }
                let frame = Self.paint(request.mesh, pose: request.pose, visibility: request.visibility,
                                       in: context, bounds: bounds, width: width, height: height, measureBounds: false)
                mailbox.didPaint(frame)
            }
        }

        func paintNow(_ mesh: Mesh, pose: Pose, visibility: MountVisibility?, measureBounds: Bool = false) -> (SKTexture, PaintedFrame)? {
            var pixels = Data(count: width * height * 4)
            let frame = pixels.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> PaintedFrame? in
                guard let address = bytes.baseAddress,
                      let context = Self.makeContext(bytes: address, width: width, height: height) else { return nil }
                return Self.paint(mesh, pose: pose, visibility: visibility, in: context, bounds: bounds,
                                  width: width, height: height, measureBounds: measureBounds)
            }
            guard let frame else { return nil }
            let texture = SKTexture(data: pixels, size: CGSize(width: width, height: height))
            texture.filteringMode = .linear
            return (texture, frame)
        }

        static func paintWreck(_ frame: ProjectedFrame, fragment: ProjectedFrame.WreckFragment) -> SKTexture? {
            let bounds = fragment.bounds
            let density = min(2.5, 192 / max(bounds.width, bounds.height))
            let width = Int(ceil(bounds.width * density)), height = Int(ceil(bounds.height * density))
            var pixels = Data(count: width * height * 4)
            let rendered = pixels.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> Bool in
                guard let address = bytes.baseAddress,
                      let context = makeContext(bytes: address, width: width, height: height) else { return false }
                prepareCanvas(context, bounds: bounds, width: width, height: height)
                frame.drawWreck(fragment, in: context)
                return true
            }
            guard rendered else { return nil }
            let texture = SKTexture(data: pixels, size: CGSize(width: width, height: height))
            texture.filteringMode = .linear
            return texture
        }

        private nonisolated static func makeContext(bytes: UnsafeMutableRawPointer?, width: Int, height: Int) -> CGContext? {
            CGContext(data: bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        }

        private nonisolated static func paint(_ mesh: Mesh, pose: Pose, visibility: MountVisibility?,
                                             in context: CGContext, bounds: CGRect, width: Int, height: Int,
                                             measureBounds: Bool) -> PaintedFrame {
            let frame = mesh.project(pose)
            prepareCanvas(context, bounds: bounds, width: width, height: height)
            frame.draw(in: context)
            return PaintedFrame(headHeading: pose.headHeading, sockets: frame.sockets,
                                hiveCanLaunch: pose.hiveMotion?.launching == true && pose.strideWeight > 0.04,
                                visibility: visibility, geometryBounds: measureBounds ? frame.geometryBounds : nil,
                                wreckPose: mesh.canCaptureWreck ? WreckPose(mesh: mesh, pose: pose) : nil)
        }

        private nonisolated static func prepareCanvas(_ context: CGContext, bounds: CGRect, width: Int, height: Int) {
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            // Mutable texture rows begin at the sprite's lower edge.
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: CGFloat(width) / bounds.width, y: -CGFloat(height) / bounds.height)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
        }
    }

    /// Keep the latest requested pose when several simulation frames share a texture update.
    final class TextureUpdates: @unchecked Sendable {
        struct Request: Sendable {
            let mesh: Mesh
            let pose: Pose
            let visibility: MountVisibility?
        }

        private let lock = NSLock()
        private var pending: Request?
        private var painted: PaintedFrame?

        var paintedFrame: PaintedFrame? {
            lock.lock()
            defer { lock.unlock() }
            return painted
        }

        func replace(with request: Request) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            let queued = pending != nil
            pending = request
            return !queued
        }

        func take() -> Request? {
            lock.lock()
            defer { lock.unlock() }
            let request = pending
            pending = nil
            return request
        }

        func didPaint(_ frame: PaintedFrame) {
            lock.lock()
            defer { lock.unlock() }
            painted = frame
        }
    }
}

private extension LiveHeroMeshPresentation.Geometry {
    // Modules are authored once in wrist coordinates. Rebuild an orthonormal
    // basis from the current arm's markers at fit time, before interpolation.
    struct WristFrame {
        typealias Vector = SIMD3<Double>
        let origin: Vector
        let across: Vector
        let forward: Vector
        let up: Vector

        init?(slot: String, sockets: [String: [Double]]) {
            let side = String(slot.suffix(1))
            func point(_ name: String) -> Vector? {
                sockets[name].flatMap(LiveHeroMeshPresentation.Mesh.point)
            }
            func cross(_ a: Vector, _ b: Vector) -> Vector {
                Vector(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
            }
            func unit(_ v: Vector) -> Vector? {
                let length = sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
                return length > 0.001 ? v / length : nil
            }
            guard let o = point("socket_" + slot), let a = point("wristAcross" + side),
                  let b = point("wristUp" + side), let x = unit(a - o),
                  let y = unit(cross(b - o, x)) else { return nil }
            origin = o
            across = x
            forward = y
            up = cross(x, y)
        }

        func place(_ p: [Double]) -> [Double] {
            let v = origin + across * p[0] + forward * p[1] + up * p[2]
            return [v.x, v.y, v.z]
        }
    }

    // A compact stationary hood makes this a forward cutter, not a shield
    // hung from a wrist. It belongs to the tool, not the detachable disc.
    // The same loft is added to every real gait/recoil sample before sorting.
    func withForwardSawGuard() -> Self {
        guard primitives?.isEmpty != false, var owners = components else { return self }
        var model = self
        for rotor in visibilityGroups ?? [] where rotor.kind == .saw {
            let slot = rotor.slot
            let ownerKey = ["tool_" + slot, "slot_" + slot].first { key in
                guard let part = owners[key], part.vertices != nil else { return false }
                return !rotor.faces.isEmpty && Set(rotor.faces).isSubset(of: Set(part.faces))
            }
            guard let ownerKey, let owner = owners[ownerKey], let ownerVertices = owner.vertices,
                  rotor.faces.allSatisfy(model.faces.indices.contains),
                  model.faces.count + 26 <= 5_000,
                  model.idle.vertices.count + 32 <= 8_192 else { continue }
            let recoil = model.weaponRecoil ?? []
            let samples = [model.idle] + model.walk + [model.fire] + recoil.map(\.frame)
            let expanded = samples.compactMap { frame -> Frame? in
                guard frame.vertices.count == model.idle.vertices.count,
                      let points = Self.sawHoodPoints(frame, rotor: rotor) else { return nil }
                return Frame(vertices: frame.vertices + points, sockets: frame.sockets,
                             decalAlpha: frame.decalAlpha, decalRadius: frame.decalRadius)
            }
            // Do not fit half a hood if one donor frame is incomplete.
            guard expanded.count == samples.count else { continue }
            let vertexStart = model.idle.vertices.count
            let mesh = Self.sawHoodFaces(vertexStart: vertexStart, faceStart: model.faces.count,
                                         materialStart: model.materials.count)
            let frameEnd = model.walk.count + 1
            model.idle = expanded[0]
            model.walk = Array(expanded[1..<frameEnd])
            model.fire = expanded[frameEnd]
            if model.weaponRecoil != nil {
                model.weaponRecoil = zip(recoil, expanded.dropFirst(frameEnd + 1)).map { item, frame in
                    WeaponRecoil(slot: item.slot, frame: frame)
                }
            }
            owners[ownerKey] = Component(vertices: ownerVertices + Array(vertexStart..<model.idle.vertices.count),
                                         faces: owner.faces + Array(model.faces.count..<(model.faces.count + mesh.count)),
                                         decals: owner.decals, sockets: owner.sockets, anchor: owner.anchor)
            model.faces += mesh
            model.materials += Self.sawHoodInks
        }
        model.components = owners
        return model
    }

    // Counter-clockwise profile in forward / up. The blunt rear overlaps the
    // old fork; the tip covers the top quadrant but stops before the front teeth.
    private static var sawHoodProfile: [SIMD2<Double>] {
        [SIMD2(-1.02, 0.15), SIMD2(-0.80, 0.20), SIMD2(-0.55, 0.51), SIMD2(-0.17, 0.74),
         SIMD2(0.48, 0.83), SIMD2(0.22, 1.07), SIMD2(-0.39, 1.08), SIMD2(-0.76, 0.62)]
    }

    private static func sawHoodPoints(_ frame: Frame, rotor: VisibilityGroup) -> [[Double]]? {
        typealias V = SIMD3<Double>
        func point(_ key: String?) -> V? {
            key.flatMap { frame.sockets[$0] }.flatMap(LiveHeroMeshPresentation.Mesh.point)
        }
        func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
        guard let wrist = WristFrame(slot: rotor.slot, sockets: frame.sockets),
              let hub = point(rotor.pivotSocket), let normalEnd = point(rotor.axisSocket),
              let vertices = rotor.vertices, !vertices.isEmpty, vertices.allSatisfy(frame.vertices.indices.contains),
              dot(hub - wrist.origin, wrist.forward) > 2 else { return nil }
        let direction = normalEnd - hub
        let length = sqrt(dot(direction, direction))
        guard length.isFinite, length > 0.001 else { return nil }
        let oldAxis = direction / length
        var radius = 0.0
        for index in vertices {
            guard let vertex = LiveHeroMeshPresentation.Mesh.point(frame.vertices[index]) else { return nil }
            let offset = vertex - hub
            let planar = offset - oldAxis * dot(offset, oldAxis)
            radius = max(radius, sqrt(dot(planar, planar)))
        }
        guard (5...13).contains(radius) else { return nil }
        // Tame higher ranks without changing the actual blade, dock or collision.
        let size = min(10.6, radius * 0.94)
        let bevelCenter = SIMD2<Double>(-0.34, 0.66)
        let rings = [(-0.145, 0.86), (-0.105, 1.0), (0.105, 1.0), (0.145, 0.86)]
        return rings.flatMap { across, inset in
            Self.sawHoodProfile.map { corner in
                let plane = bevelCenter + (corner - bevelCenter) * inset
                let v = hub + size * (wrist.forward * plane.x + wrist.up * plane.y + wrist.across * across)
                return [v.x, v.y, v.z]
            }
        }
    }

    private static var sawHoodInks: [[String]] {
        func ramp(_ dark: SIMD3<Double>, _ light: SIMD3<Double>) -> [String] {
            (0..<16).map { step in
                let c = dark + (light - dark) * (Double(step) / 15)
                return "rgba(\(Int(c.x)),\(Int(c.y)),\(Int(c.z)),0.96)"
            }
        }
        return [ramp(SIMD3(6, 16, 27), SIMD3(20, 49, 69)),
                ramp(SIMD3(11, 33, 50), SIMD3(30, 70, 94)),
                ramp(SIMD3(15, 40, 56), SIMD3(35, 87, 108))]
    }

    private static func sawHoodFaces(vertexStart: Int, faceStart: Int, materialStart: Int) -> [Face] {
        let n = Self.sawHoodProfile.count
        let indices = { (ring: Int) -> [Int] in (0..<n).map { vertexStart + ring * n + $0 } }
        var surfaces: [([Int], Int)] = [(Array(indices(0).reversed()), 0)]
        for ring in 0..<3 {
            let low = indices(ring), high = indices(ring + 1)
            for i in 0..<n {
                let next = (i + 1) % n
                surfaces.append(([low[i], low[next], high[next], high[i]], ring == 1 ? 1 : 2))
            }
        }
        surfaces.append((indices(3), 0))
        return surfaces.enumerated().map { index, panel in
            let corners = panel.0
            var edges: [Int] = []
            for i in corners.indices {
                let a = corners[i], b = corners[(i + 1) % corners.count]
                let neighbor = surfaces.indices.first { candidate in
                    candidate != index && surfaces[candidate].0.contains(a) && surfaces[candidate].0.contains(b)
                }
                // Bevel materials describe the volume; only the silhouette
                // merits a full neon outline at combat scale.
                edges += [a, b, neighbor.map { -(faceStart + $0) - 3 } ?? -1]
            }
            return Face(indices: corners, group: .upper, material: materialStart + panel.1,
                        contour: "rgba(70,159,189,0.91)", crease: "rgba(37,97,126,0.84)", edges: edges, beltCover: nil)
        }
    }

    /// Index remapping is done once for a fitting. Walking, recoil, and muzzle
    /// placement then use its joint projection and shared depth sort as usual.
    struct Slice {
        let geometry: LiveHeroMeshPresentation.Geometry
        let anchor: String?
        let faceIndices: [Int]
        let decalIndices: [Int]
        let vertexIndices: [Int]
        let socketNames: Set<String>
        let faceMap: [Int: Int]
        let decalMap: [Int: Int]
        let vertexMap: [Int: Int]
        let materialStart: Int
        var mountPalette: [String: String]?
        var wristSlot: String?
        let recoil: [String: Frame]
        let lift: Double

        init(geometry: LiveHeroMeshPresentation.Geometry, anchor: String?,
             faces: [Int], decals: [Int], sockets: Set<String>, recoil: [String: Frame],
             faceStart: Int, decalStart: Int, vertexStart: Int, materialStart: Int, lift: Double) {
            self.geometry = geometry
            self.anchor = anchor
            self.faceIndices = faces
            self.decalIndices = decals
            self.socketNames = sockets
            self.materialStart = materialStart
            self.recoil = recoil
            self.lift = lift
            let polygons = faces.map { geometry.faces[$0] }
            let art = decals.map { geometry.decals[$0] }
            var vertices = Set(polygons.flatMap(\.indices))
            for polygon in polygons {
                for index in stride(from: 0, to: polygon.edges.count, by: 3) {
                    vertices.insert(polygon.edges[index])
                    vertices.insert(polygon.edges[index + 1])
                }
            }
            for item in art {
                vertices.formUnion(item.points)
                if let depth = item.depthPoint { vertices.insert(depth) }
            }
            vertexIndices = vertices.sorted()
            faceMap = Self.indexMap(faces, from: faceStart)
            decalMap = Self.indexMap(decals, from: decalStart)
            vertexMap = Self.indexMap(vertexIndices, from: vertexStart)
        }

        private static func indexMap(_ indices: [Int], from start: Int) -> [Int: Int] {
            Dictionary(uniqueKeysWithValues: indices.enumerated().map { ($0.element, start + $0.offset) })
        }

        // Resolve once when the module is fitted. The painted frames, recoil
        // samples and motion cache all use the same material indices.
        var materials: [[String]] {
            guard let mountPalette else { return geometry.materials }
            return geometry.materials.map { ramp in ramp.map { mountPalette[$0] ?? $0 } }
        }

        var faces: [Face] {
            faceIndices.map { index in
                let old = geometry.faces[index]
                let edges = old.edges.enumerated().map { offset, value in
                    if offset % 3 != 2 { return vertexMap[value] ?? -1 }
                    if value <= -3 {
                        return faceMap[-value - 3].map { -$0 - 3 } ?? -1
                    }
                    return value < 0 ? value : faceMap[value] ?? -1
                }
                return Face(indices: old.indices.compactMap { vertexMap[$0] }, group: old.group,
                            material: old.material + materialStart,
                            contour: mountPalette?[old.contour] ?? old.contour,
                            crease: mountPalette?[old.crease] ?? old.crease, edges: edges,
                            beltCover: old.beltCover)
            }
        }

        var decals: [Decal] {
            decalIndices.map { index in
                let old = geometry.decals[index]
                return Decal(kind: old.kind, face: old.face < 0 ? old.face : faceMap[old.face] ?? -1,
                             group: old.group, color: mountPalette?[old.color] ?? old.color,
                             points: old.points.compactMap { vertexMap[$0] },
                             alpha: old.alpha, width: old.width, radius: old.radius,
                             material: old.material.map { $0 + materialStart }, automaticDepth: old.automaticDepth,
                             role: old.role, phase: old.phase, depthPoint: old.depthPoint.flatMap { vertexMap[$0] })
            }
        }

        var groups: [VisibilityGroup] {
            (geometry.visibilityGroups ?? []).compactMap { item in
                let faces = item.faces.compactMap { faceMap[$0] }
                let decals = item.decals.compactMap { decalMap[$0] }
                guard !faces.isEmpty || !decals.isEmpty else { return nil }
                return VisibilityGroup(kind: item.kind, slot: item.slot, port: item.port, faces: faces, decals: decals,
                                       vertices: item.vertices?.compactMap { vertexMap[$0] },
                                       pivotSocket: item.pivotSocket, axisSocket: item.axisSocket)
            }
        }

        func snakeLinks(offset: SIMD3<Double>) -> [SnakeLink] {
            (geometry.snakeLinks ?? []).compactMap { link in
                let vertices = link.vertices.compactMap { vertexMap[$0] }
                guard !vertices.isEmpty, let pivot = LiveHeroMeshPresentation.Mesh.point(link.pivot) else { return nil }
                let moved = pivot + offset
                return SnakeLink(vertices: vertices, sockets: link.sockets, pivot: [moved.x, moved.y, moved.z],
                                 heading: link.heading, length: link.length)
            }
        }

        func offset(source: Frame, target: Frame) -> SIMD3<Double>? {
            let rise = SIMD3(0.0, 0.0, lift)
            guard let anchor else { return rise }
            guard let source = source.sockets[anchor].flatMap(LiveHeroMeshPresentation.Mesh.point),
                  let target = target.sockets[anchor].flatMap(LiveHeroMeshPresentation.Mesh.point) else { return nil }
            return target - source + rise
        }
    }

    static func compose(fit: LiveMixedHeroFit, assets: [String: LiveHeroMeshPresentation.MeshCatalog.Asset]) -> Self? {
        guard let host = assets[fit.baseModel], let components = host.model.components else { return nil }
        let base = host.model
        let walkCount = base.walk.count
        let lift = fit.restLift - (host.lift ?? fit.restLift)
        // Attach the receiver at the fixed seat. Its visible socket can move
        // during recoil and sits farther forward when the cover is removed.
        // Back, carrier and waist share the structural origin. The rear
        // socket is an output of the installed boom, never its translation.
        let torsoSeats = Set(["armSeatL", "armSeatR", "neck",
                              "bearing_shL", "bearing_shR", "chestSeat",
                              "socket_shL", "socket_shR", "socket_chest"])
        // A fitting marker belongs to the receiver, not the incoming donor.
        // Keep separate names so recoil and existing weapon sockets retain
        // their exact paths and ownership during fitting and phase split.
        let fittingSeats: [(marker: String, receiver: String)] = [
            ("fitting_core", "waist"), ("fitting_legs", "pelvis"), ("fitting_head", "neck"),
            ("fitting_back", base.idle.sockets["packSocket"] == nil ? "back" : "packSocket"),
            ("fitting_armL", "armSeatL"), ("fitting_armR", "armSeatR")
        ]
        var placements = fit.replacements
        if placements["part_core"] != nil {
            // These are still the owner's original parts, but their seating
            // follows the replacement torso during rest, gait and recoil.
            for (key, part) in components where torsoSeats.contains(part.anchor) && placements[key] == nil {
                placements[key] = fit.baseModel
            }
        }
        var hiddenFaces = Set<Int>()
        var hiddenDecals = Set<Int>()
        var replacedSockets = Set<String>()
        let replacements = placements.sorted { $0.key < $1.key }
        for (key, _) in replacements where !key.hasPrefix("tool_") {
            guard let part = components[key] else { return nil }
            hiddenFaces.formUnion(part.faces)
            hiddenDecals.formUnion(part.decals)
            replacedSockets.formUnion(part.sockets)
        }
        // Keep the host's structural markers for an empty mount. An installed
        // donor can supply a different socket together with its receiver.
        replacedSockets = replacedSockets.filter { !$0.hasPrefix("socket_") && !$0.hasPrefix("bearing_") }
        func channelWasReplaced(_ channel: String) -> Bool {
            replacements.contains { key, _ in key.hasPrefix("slot_") && channel.hasPrefix(key.dropFirst(5)) }
        }
        func tracks(_ mesh: Self, where include: (String) -> Bool) -> [String: Frame] {
            Dictionary((mesh.weaponRecoil ?? []).filter { include($0.slot) }.map { ($0.slot, $0.frame) },
                       uniquingKeysWith: { first, _ in first })
        }

        var slices = [
            Slice(geometry: base, anchor: nil, faces: base.faces.indices.filter { !hiddenFaces.contains($0) },
                  decals: base.decals.indices.filter { !hiddenDecals.contains($0) },
                  sockets: Set(base.idle.sockets.keys).subtracting(replacedSockets),
                  recoil: tracks(base) { !channelWasReplaced($0) },
                  faceStart: 0, decalStart: 0, vertexStart: 0, materialStart: 0, lift: lift)
        ]
        var torsoIndex: Int?
        for (key, model) in replacements where !model.isEmpty {
            let isTool = key.hasPrefix("tool_")
            let slot = String(key.dropFirst(5))
            guard let donor = assets[model]?.model, let part = donor.components?[key],
                  donor.walk.isEmpty || donor.walk.count == walkCount,
                  part.faces.allSatisfy(donor.faces.indices.contains),
                  part.decals.allSatisfy(donor.decals.indices.contains),
                  part.anchor == (isTool ? "socket_" + slot : components[key]?.anchor) else { return nil }
            let faceStart = slices.reduce(0) { $0 + $1.faceIndices.count }
            let decalStart = slices.reduce(0) { $0 + $1.decalIndices.count }
            let vertexStart = slices.reduce(0) { $0 + $1.vertexIndices.count }
            let materialStart = slices.reduce(0) { $0 + $1.geometry.materials.count }
            let isSlot = key.hasPrefix("slot_")
            let isTorso = key == "part_core"
            if isTorso { torsoIndex = slices.count }
            var motion = tracks(donor) { isTorso || ((isSlot || isTool) && $0.hasPrefix(slot)) }
            // Both ports of a twin module move the same arm. The charge
            // sample animates the optic alone and must leave the cuff still.
            if isSlot, let tool = placements["tool_" + slot], let arm = motion[slot] {
                for track in assets[tool]?.model.weaponRecoil ?? [] where track.slot.hasPrefix(slot + "Belt") {
                    motion[track.slot] = arm
                }
            }
            slices.append(Slice(geometry: donor, anchor: part.anchor, faces: part.faces, decals: part.decals,
                                sockets: Set(part.sockets), recoil: motion,
                                faceStart: faceStart, decalStart: decalStart, vertexStart: vertexStart,
                                materialStart: materialStart, lift: lift))
            if model.hasPrefix("mount-") { slices[slices.count - 1].mountPalette = base.mountPalette }
            if isTool { slices[slices.count - 1].wristSlot = slot }
        }

        func frame(target original: Frame, sample: (Slice) -> Frame) -> Frame? {
            var target = original
            var vertices: [[Double]] = []
            var sockets: [String: [Double]] = [:]
            var alpha: [Double] = []
            var radius: [Double] = []
            if let torsoIndex {
                let torso = slices[torsoIndex]
                let source = sample(torso)
                guard let offset = torso.offset(source: source, target: original) else { return nil }
                var seats = original.sockets
                for name in torsoSeats {
                    guard let point = source.sockets[name].flatMap(LiveHeroMeshPresentation.Mesh.point) else { return nil }
                    let moved = point + offset
                    seats[name] = [moved.x, moved.y, moved.z - lift]
                }
                target = Frame(vertices: original.vertices, sockets: seats,
                               decalAlpha: original.decalAlpha, decalRadius: original.decalRadius)
            }
            for (index, slice) in slices.enumerated() {
                let source = sample(slice)
                guard source.vertices.count == slice.geometry.idle.vertices.count else { return nil }
                let offset: SIMD3<Double>
                let wrist: WristFrame?
                if let slot = slice.wristSlot {
                    // Sorted tool_* slices follow their slot_* sleeves and
                    // inherit the already-applied torso placement and lift.
                    guard let basis = WristFrame(slot: slot, sockets: sockets) else { return nil }
                    wrist = basis
                    offset = .zero
                } else {
                    guard let delta = slice.offset(source: source, target: target) else { return nil }
                    wrist = nil
                    offset = delta
                }
                func translate(_ point: [Double]) -> [Double] {
                    if let wrist { return wrist.place(point) }
                    return [point[0] + offset.x, point[1] + offset.y, point[2] + offset.z]
                }
                vertices += slice.vertexIndices.map { translate(source.vertices[$0]) }
                for name in slice.socketNames {
                    if let torsoIndex, index == 0 || index == torsoIndex, torsoSeats.contains(name),
                       let point = target.sockets[name] {
                        sockets[name] = [point[0], point[1], point[2] + lift]
                    } else if let point = source.sockets[name] ?? slice.geometry.idle.sockets[name] {
                        sockets[name] = translate(point)
                    }
                }
                alpha += slice.decalIndices.map { source.decalAlpha?[$0] ?? slice.geometry.decals[$0].alpha }
                radius += slice.decalIndices.map { source.decalRadius?[$0] ?? slice.geometry.decals[$0].radius }
            }
            // Sample the host (including its animated torso seats) in the
            // same frame as the drawn mesh. Never register the markers in
            // the outgoing part's sockets; it must not drag its receiver.
            for seat in fittingSeats {
                if let point = target.sockets[seat.receiver] ?? base.idle.sockets[seat.receiver], point.count >= 3 {
                    sockets[seat.marker] = [point[0], point[1], point[2] + lift]
                }
            }
            return Frame(vertices: vertices, sockets: sockets, decalAlpha: alpha, decalRadius: radius)
        }

        guard let idle = frame(target: base.idle, sample: { $0.geometry.idle }),
              let fire = frame(target: base.fire, sample: { $0.geometry.fire }) else { return nil }
        let walk = base.walk.indices.compactMap { index in
            frame(target: base.walk[index]) { $0.geometry.walk.isEmpty ? $0.geometry.idle : $0.geometry.walk[index] }
        }
        guard walk.count == walkCount else { return nil }
        let channels = Set(slices.flatMap { $0.recoil.keys }).sorted()
        let recoil = channels.compactMap { channel -> WeaponRecoil? in
            let target = base.weaponRecoil?.first(where: { $0.slot == channel })?.frame ?? base.idle
            return frame(target: target) { $0.recoil[channel] ?? $0.geometry.idle }
                .map { WeaponRecoil(slot: channel, frame: $0) }
        }
        let snake = slices.flatMap { slice -> [SnakeLink] in
            guard let offset = slice.offset(source: slice.geometry.idle, target: base.idle) else { return [] }
            return slice.snakeLinks(offset: offset)
        }
        let groups = slices.flatMap(\.groups)
        // Retain part ownership through the index remap. A swapped wrist,
        // for example, has a different vertex range from its original tool.
        var assembled: [String: Component] = [:]
        func register(_ key: String, _ part: Component, _ slice: Slice) {
            assembled[key] = Component(vertices: part.vertices?.compactMap { slice.vertexMap[$0] },
                                       faces: part.faces.compactMap { slice.faceMap[$0] },
                                       decals: part.decals.compactMap { slice.decalMap[$0] },
                                       sockets: part.sockets.filter(slice.socketNames.contains), anchor: part.anchor)
        }
        for (key, part) in components where placements[key] == nil { register(key, part, slices[0]) }
        for ((key, _), slice) in zip(replacements.filter({ !$0.value.isEmpty }), slices.dropFirst()) {
            if let part = slice.geometry.components?[key] { register(key, part, slice) }
        }
        return Self(scale: fit.scale, materials: slices.flatMap(\.materials), faces: slices.flatMap(\.faces),
                    decals: slices.flatMap(\.decals), idle: idle, walk: walk, fire: fire,
                    primitives: nil, secondaryCycle: nil, ventFaces: nil, lensFace: nil, driveFace: nil, driveOpenColor: nil,
                    hoistFaces: nil, linkages: nil, hinges: nil, hiveSpokes: nil, hiveBayFaces: nil, reaperCloaks: nil,
                    weaponRecoil: recoil, snakeLinks: snake, visibilityGroups: groups, components: assembled)
    }
}
