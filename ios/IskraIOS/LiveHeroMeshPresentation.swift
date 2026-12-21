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

/// The wrist and the flying saw share phase at release and catch. A bank
/// about the attack vector changes the visible profile without ever turning
/// a broad face towards the target. Positive Y in the asset is forward.
struct FlyingSawPose {
    static let dockDuration = 0.13

    /// A returning disc can cross both a half-turn boundary and the ±π
    /// bearing seam during its very last frames. Keep one target for the
    /// entire catch, even when the pilot is turning underneath it.
    struct Catch {
        fileprivate var revolution: Double?
        fileprivate var arc: Double?
    }

    let heading: Double
    let spin: Double
    let bank: Double
    let wing: SIMD2<Double>

    init(heading flight: Double, dock: Double?, returning: Bool, left: Bool,
         age: Double, time: Double, span: Double, heavy: Bool, quiet: Bool, floor: Double,
         docking: inout Catch) {
        let u = max(0, min(1, span))
        let gain = u*u*(3 - 2*u)
        let travel = flight + (returning ? .pi : 0)
        let wrist = dock ?? travel
        let speed = heavy ? 13.2 : 19.2
        let extra = speed * max(0, age)
        if !returning || u >= 1 { docking = Catch() }
        let previous = docking.arc ?? 0
        let delta = travel - wrist - previous
        let arc = previous + atan2(sin(delta),cos(delta))
        heading = wrist + arc * gain
        if returning && u < 1 {
            docking.arc = arc
            if docking.revolution == nil {
                let predicted = extra + speed * Self.dockDuration * u
                docking.revolution = (predicted / (2 * .pi)).rounded(.up) * 2 * .pi
            }
        }
        let end = docking.revolution ?? 0
        spin = quiet ? 0 : time * 2.8 + end + (extra - end) * gain
        let sign = left ? 1.0 : -1.0
        // The rotor stays parallel to its flight. Bank a little when
        // coming straight at the camera. On a side pass let both mirrored
        // forks roll upright so the tooth profile stays visible.
        let across = cos(heading)
        let front = 1 - across * across
        let travelTilt = sign * (heavy ? 0.46 : 0.54) * front * front * front - 0.18 * across
        bank = quiet ? 0 : gain * (travelTilt - sign * 0.22)
        let tilt = sign * 0.22 + bank
        let up = sqrt(max(0,1 - floor*floor))
        wing = SIMD2(sin(tilt)*sin(heading), cos(tilt)*up - sin(tilt)*cos(heading)*floor)
    }
}

/// Size a frozen projection by its visible facets. The drawing surface
/// includes unused space for weapon recoil and can be quite asymmetric.
struct DecoyLayout {
    let scale: CGFloat
    let offset: CGFloat
    let bar: CGFloat

    init?(bounds: CGRect, radius: CGFloat) {
        let span = max(abs(bounds.minX), abs(bounds.maxX))
        guard radius.isFinite, radius > 0, !bounds.isEmpty, !bounds.isInfinite,
              span.isFinite, span > 0, bounds.height.isFinite else { return nil }
        scale = min(3.12 * radius / bounds.height, 2.52 * radius / span)
        let bottom = bounds.minY * scale
        offset = min(0.06 * radius, max(-0.52 * radius, bottom)) - bottom
        // Measured from the moving origin, so the bar follows the landing too.
        bar = max(1.75 * radius + 7, bounds.maxY * scale + 4)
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
        var recoil: Double
        var repeatsCycle = true
        var isFitting = false
        var pieceAnimation: PieceAnimation? = nil
        var secondaryPhase: Double? = nil
        var reactorOpacity: Double? = nil
        var turretRadius: Double? = nil
        var worldGlowScale: Double? = nil
        var lensCharge: Double? = nil
        var dockHoist: DockHoist? = nil
        var hiveMotion: HiveMotion? = nil
        var reaperMotion: ReaperMotion? = nil
        var weaponRecoil: [String: Double] = [:]
        var hiddenMountParts: Set<MountPart> = []
        var mixedTailJoints: [SIMD2<Double>] = []
        var mixedTreadPhase: Double? = nil
        var mixedHeadLift = 0.0
        var radarSweep = 0.0
        var helmetSignal = 0.0
        var reactor = ReactorMotion.rest
        var reactorBrace: Double? = nil

        func hullResponse(_ branch: ChassisBranchID?, effects: [ChassisEffectState], at time: Double) -> Double {
            guard let branch, !effects.isEmpty else { return 0 }
            var pulse = 0.0
            for effect in effects {
                switch (branch, effect.mechanic) {
                case (.a, .bastion), (.b, .phoenix), (.e, .stabilizer): break
                default: continue
                }
                let age = time - effect.time
                guard effect.duration > 0, age > 0, age < effect.duration else { continue }
                pulse = max(pulse, sin(.pi * age / effect.duration))
            }
            return pulse
        }

        // Visual time is the same clock used for the emitted rays. In particular,
        // firing by an already hacked ally must not operate our own receivers.
        mutating func sampleHelmet(_ branch: ChassisBranchID?, effects: [ChassisEffectState], at time: Double) {
            radarSweep = branch == .b ? sin(time * 2.85) : 0
            helmetSignal = 0
            guard let branch else { return }
            for effect in effects.reversed() {
                switch (branch, effect.mechanic, effect.kind) {
                case (.a, .tacticalAI, .impact), (.b, .radarPulse, .blast), (.c, .visor, .beam): break
                case (.e, .hacker, .beam) where effect.emitter == "hackEmitter": break
                default: continue
                }
                let age = time - effect.time
                guard age >= 0, age < effect.duration else { continue }
                let progress = age / effect.duration
                let envelope = min(1, progress * 5, (1 - progress) * 2.5)
                helmetSignal = max(helmetSignal, envelope * envelope * (3 - 2 * envelope))
                if helmetSignal == 1 { return }
            }
        }

        var blueprint = false
        var armorLight = ArmorLight.unlit
        var assemblyStroke: AssemblyStroke? = nil
        var exchange: ChassisExchange? = nil
        var rig: RigAssembly? = nil
        var fieldMove: EvolutionMove? = nil
        var fieldStrength = 0.0
        var auxiliaryGuns: [ChassisGunPose] = []
        var receivingArmPitch: Double? = nil
        var fittingPart: String? = nil
        var fittingMaterial = 1.0
        // Several payloads can lock at different instants in the workshop.
        // The common brace belongs to the chassis and must be applied only once.
        var portStrokes: [String: AssemblyStroke] = [:]
        var portMaterials: [String: Double] = [:]
        var mixedSawAngle = 0.0
        var sawBank = 0.0
        var feedAngle = 0.0
        var shoveTravel = 0.0

        mutating func sampleArms(_ module: ChassisModule, effects: [ChassisEffectState], at time: Double) {
            feedAngle = module.branch == .b ? time * 2.45 : 0
            shoveTravel = 0
            guard module.branch == .e else { return }
            for effect in effects.reversed() where effect.mechanic == .shove && effect.kind == .swing {
                let age = time - effect.time
                guard age >= 0, age < effect.duration else { continue }
                extendPad(rank: module.rank, phase: age / effect.duration)
                break
            }
        }

        mutating func extendPad(rank: Int, phase: Double) {
            let travel = max(0, min(1, phase / 0.24, (1-phase) / 0.56))
            let reach = rank == 5 ? 1.77 : rank == 4 ? 1.30 : 0.95
            shoveTravel = reach * travel * travel * (3 - 2*travel)
        }

        var drumAngles: [String: Double] = [:]
        var mountSwivels: [String: Double] = [:]
        // Displacements use scene x/y/depth. Rotations use a world-space
        // axis and radians. The receiver and payload move as one assembly.
        var attachmentOffsets: [String: SIMD3<Double>] = [:]
        var attachmentRotations: [String: SIMD4<Double>] = [:]
        var attachmentMargin = 0.0
        var dashLean = 0.0
        var articulation = ChassisDynamics.Articulation()
        var driveBoost = 0.0
        var jetTravel = 0.0
        var sleeveLock = 1.0
        var sleeveLoad = 0.0
        var sleeveSweep = 0.0
        var spiderFold = 0.0
    }

    enum MountPart: Hashable, Sendable {
        case saw(slot: String)
        case rotary(slot: String)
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
    private var rim: SKSpriteNode?
    private var rimStep: SKUniform?

    /// One local pass behind the already occluded combat texture. A
    /// separate sprite keeps the sharp mesh independent of the light pass.
    /// No world render target, per-frame image copies or per-face shadows.
    func enableCombatRim() {
        guard family == .mixedHero, rim == nil else { return }
        let light = SKSpriteNode()
        let step = SKUniform(name: "u_rimStep", vectorFloat2: SIMD2<Float>(repeating: 0.01))
        light.shader = SKShader(source: """
            void main() {
                vec2 uv = v_tex_coord;
                vec2 dx = vec2(u_rimStep.x, 0.0);
                vec2 dy = vec2(0.0, u_rimStep.y);
                vec4 a = texture2D(u_texture, uv + dx);
                vec4 b = texture2D(u_texture, uv - dx);
                vec4 c = texture2D(u_texture, uv + dy);
                vec4 d = texture2D(u_texture, uv - dy);
                vec2 u = 1.65 * (dx + dy);
                vec2 v = 1.65 * (dx - dy);
                vec3 farLight = texture2D(u_texture, uv + u).rgb + texture2D(u_texture, uv - u).rgb
                              + texture2D(u_texture, uv + v).rgb + texture2D(u_texture, uv - v).rgb;
                // Mask the hand or helmet against a dense pack with a dark
                // half-tone just outside its silhouette. Reuse the four rim
                // taps for coverage. The mesh itself is always drawn on top.
                float cover = max(max(a.a,b.a), max(c.a,d.a));
                float separation = 0.79 * smoothstep(0.10, 0.91, cover);
                vec3 glow = (a.rgb*a.rgb + b.rgb*b.rgb + c.rgb*c.rgb + d.rgb*d.rgb) * 0.086;
                glow += farLight * farLight * 0.017;
                glow *= vec3(0.50, 0.82, 1.0) * (1.0 - 0.46*separation);
                vec3 color = glow + vec3(0.015,0.038,0.079)*separation;
                float alpha = max(separation, max(color.b, max(color.r,color.g)));
                gl_FragColor = vec4(color, alpha) * v_color_mix.a;
            }
            """, uniforms: [step])
        light.blendMode = .alpha
        light.zPosition = -0.001
        light.texture = sprite.texture
        light.size = sprite.size
        light.anchorPoint = sprite.anchorPoint
        light.isHidden = sprite.texture == nil
        addChild(light)
        rim = light
        rimStep = step
    }
    private let family: AssetFamily
    private var mesh: Mesh?
    private var surface: Surface?
    private var displayedSurface: Surface?
    private var immediateFrame: PaintedFrame?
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
        let blades = fit.replacements.values.compactMap { key -> String? in
            guard key.hasPrefix("tool-arm"), key.contains("-saw-") else { return nil }
            return "flight-" + key
        }
        if !blades.isEmpty { MeshCatalog.prepareModels(blades, family: .mixedHero) }
        if fit.isStock {
            MeshCatalog.prepareModels([fit.baseModel], family: .mixedHero)
        } else {
            MeshCatalog.prepareMixedHero(fit)
        }
    }

    static func mixedHeroMotionKeys(for key: String) -> Set<String> {
        MeshCatalog.mesh(for: key, family: .mixedHero)?.motionKeys ?? []
    }

    static func warmEnemyModels(_ models: [String]) {
        MeshCatalog.prepareModels(models, family: .enemy)
    }

    static func enemyReferenceRadius(for key: String) -> Double? {
        MeshCatalog.mesh(for: key, family: .enemy, allowPending: true)?.referenceRadius
    }

    static func enemyCyclePeriod(for key: String) -> Double? {
        MeshCatalog.mesh(for: key, family: .enemy)?.framePeriod
    }

    static func hammerReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .hammer, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareHammerModels(_ models: [String]) {
        MeshCatalog.prepareModels(models, family: .hammer)
    }

    static func serpentReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .serpent, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareSerpentModels(_ models: [String]) {
        MeshCatalog.prepareModels(models, family: .serpent)
    }

    static func wardenReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .warden, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareWardenModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .warden)
    }

    static func sluiceReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .sluice, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareSluiceModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .sluice)
    }

    static func dockkeeperReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .dockkeeper, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareDockkeeperModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .dockkeeper)
    }

    static func hiveReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .hive, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareHiveModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .hive)
    }

    static func reaperReferenceRadius(for key: String, requiresParts: Bool = false) -> Double? {
        guard let mesh = MeshCatalog.mesh(for: key, family: .reaper, allowPending: true),
              !requiresParts || mesh.canAnimatePieces else { return nil }
        return mesh.referenceRadius
    }

    static func prepareReaperModel(_ key: String) {
        MeshCatalog.prepareModels([key], family: .reaper)
    }

    func setFrostCast(_ active: Bool) {
        let opacity: CGFloat = active ? 0.225 : 0
        guard sprite.colorBlendFactor != opacity else { return }
        sprite.color = active ? .iskra(0x7FE7FF) : .white
        sprite.colorBlendFactor = opacity
    }

    func setHitFlash(_ intensity: CGFloat) {
        if sprite.colorBlendFactor != intensity {
            sprite.color = .white
            sprite.colorBlendFactor = intensity
        }
    }

    // Expose an immutable portrait to SwiftUI without leaking the private
    // mesh catalog, geometry types or SpriteKit texture lifecycle to views.
    struct PartPortrait: Sendable {
        let bounds: CGRect
        let unit: CGFloat
        let draw: @Sendable (CGContext) -> Void
    }

    static func hasPortrait(_ donor: String) -> Bool {
        MeshCatalog.mesh(for: donor, family: .mixedHero, allowPending: true) != nil
    }

    static func partPortrait(_ donor: String, pose: Pose) -> PartPortrait? {
        guard let mesh = MeshCatalog.mesh(for: donor, family: .mixedHero, allowPending: true) else { return nil }
        let frame = mesh.project(pose)
        guard let bounds = frame.geometryBounds, !bounds.isEmpty else { return nil }
        return PartPortrait(bounds: bounds, unit: CGFloat(mesh.scale)) { context in frame.draw(in: context) }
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
        let composed = fit.flatMap { $0.isStock ? nil : $0 }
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
        // Keep one surface while a dash or an attachment changes its extent.
        let margin = CGFloat(min(256, max(0, ceil(pose.attachmentMargin / 4) * 4)))
        let bounds = mesh.canvas(for: pose.pieceAnimation).insetBy(dx: -margin, dy: -margin)
        let closeUp = preview || pose.isFitting
        if surface?.bounds != bounds || surface?.detailedHero != closeUp {
            surface = Surface(bounds: bounds, family: family, animation: pose.pieceAnimation?.kind,
                              isSerpentHead: family == .serpent && key.hasSuffix("-head"),
                              detailedHero: closeUp, movingParts: margin > 0)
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
            // SpriteKit may not call modifyPixelData until the following
            // render pass. Give every new actor one complete 3D pose now,
            // including the boss as it enters and all of the serpent links.
            // Submit only the next *different* pose to the mutable surface.
            if paintedFrame == nil,
               let (texture, frame) = surface.paintNow(mesh, pose: pose, visibility: visibility) {
                takeImmediate(texture, frame: frame, bounds: surface.bounds)
            } else {
                surface.submit(mesh, pose: pose, visibility: visibility)
            }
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
        if surface == nil {
            rim?.isHidden = true
            rim?.texture = nil
        }
        if let surface {
            fitSprite(to: surface.bounds)
        }
    }

    private func fitSprite(to bounds: CGRect) {
        sprite.size = bounds.size
        sprite.anchorPoint = CGPoint(x: -bounds.minX / bounds.width, y: -bounds.minY / bounds.height)
        if let rim {
            rim.texture = sprite.texture
            rim.size = bounds.size
            rim.anchorPoint = sprite.anchorPoint
            rimStep?.vectorFloat2Value = SIMD2<Float>(1.25 / Float(bounds.width), 1.25 / Float(bounds.height))
            rim.isHidden = false
        }
    }

    private var paintedFrame: PaintedFrame? { immediateFrame ?? displayedSurface?.paintedFrame }

    /// Measure a second pose without touching the displayed texture.
    func projectedBounds(for requestedPose: Pose) -> CGRect? {
        var pose = requestedPose
        pose.blueprint = family == .mixedHero || family == .hero
        guard let bounds = mesh?.project(pose).geometryBounds else { return nil }
        return CGRect(origin: sceneSocket(bounds.origin), size: CGSize(width: bounds.width * xScale, height: bounds.height * yScale))
    }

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
        guard heading.isFinite, !isHidden, let frame = paintedFrame, frame.hiveCanLaunch else { return nil }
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
            let isLower = name == "legs" || name == "part_legs" || name == "pelvis" || name == "gimbal"
                || name.hasPrefix("hip") || name.hasPrefix("knee") || name.hasPrefix("ankle")
                || name.hasPrefix("toe") || name.hasPrefix("heel") || name.hasPrefix("sole") || name.hasPrefix("reverse")
                || name.hasPrefix("snake") || name.hasPrefix("track") || name.hasPrefix("jet") || name.hasPrefix("interrupt")
            if isLower { return .legs }
            if name.hasPrefix("hiveBay") || name.hasPrefix("helmet") { return .head }
            return switch name {
            case "head", "headOptic", "part_head", "eyeL", "eyeR", "hackEmitter", "cascadeEmitter",
                 "radarLimitL", "radarLimitR", "hackerHingeLAxis", "hackerHingeRAxis",
                 "hackerShoe", "hackerHingeL", "hackerHingeR", "hackerWingL", "hackerWingR",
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
                case radarCursor, visorFlash, visorLight, visorShutter, hackerBlade
                case reactorGlass, reactorGlow, reactorLip, reactorMetal, reactorEdge, reactorPlenum, reactorCorona
                case dockDriveLine, turbinePlume, trackSeam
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
            enum Kind: String, Decodable { case saw, rotary, rocket, triangle }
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
                case .rotary: .rotary(slot: slot)
                case .rocket: .rocket(slot: slot, port: port)
                case .triangle: .triangle(slot: slot, port: port)
                }
            }
        }

        let scale: Double
        let materials: [[String]]
        let faces: [Face]
        let decals: [Decal]
        let idle: Frame
        let walk: [Frame]
        let fire: Frame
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
        let weaponRecoil: [WeaponRecoil]?
        let snakeLinks: [SnakeLink]?
        struct Component: Decodable {
            let vertices: [Int]?
            let faces: [Int]
            let decals: [Int]
            let sockets: [String]
            let anchor: String
            // Each entry identifies whole solids by the offset of their first
            // face in this component. Joint indices survive donor remapping.
            let armJoints: [String: [Int]]?
            let actuators: [String: [Int]]?

            /// An unused saddle has a flush key below the shoulder axle.
            /// Any weapon has a bearing or receiver at or above its axis.
            func flushKey(side: String, on frame: Geometry.Frame) -> Bool {
                guard let height = frame.sockets["bearing_sh"+side]?.last,
                      let vertices, !vertices.isEmpty else { return false }
                return vertices.allSatisfy { frame.vertices[$0][2] < height - 0.62 }
            }
        }

        let visibilityGroups: [VisibilityGroup]?
        let components: [String: Component]?
        struct Sleeve: Decodable {
            let vertices: Range<Int>
            let faces: Range<Int>
            let marks: Range<Int>
            let stage: Int
            let anchor: String
            let axis: SIMD3<Double>
            let stroke: Double
            let lower: Bool

            func lock(_ fraction:Double) -> Double {
                let t = max(0,min(1,(fraction-0.22*Double(stage))/0.56))
                return t*t*(3-2*t)
            }
        }
        var sleeves: [Sleeve]?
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

        private enum ComponentSource: Sendable {
            case decoded(Asset)
            case catalog(Data)
        }

        // Common to a run, the fitting preview, and the next selection.
        // NSCache is thread-safe. Only immutable geometry crosses the task
        // boundary, never nodes, SpriteKit textures or a shared JSONDecoder.
        // The cost is measured in asset bytes. The OS may evict on pressure.
        private final class ComponentShelf: @unchecked Sendable {
            private final class Entry {
                let asset: Asset
                init(_ asset: Asset) { self.asset = asset }
            }
            private let items = NSCache<NSString,Entry>()

            init() {
                items.countLimit = 28
                items.totalCostLimit = 6 * 1024 * 1024
            }

            func find(_ name: String) -> Asset? {
                items.object(forKey:name as NSString)?.asset
            }

            func read(_ source:ComponentSource, for name:String) -> Asset? {
                switch source {
                case let .decoded(asset): return asset
                case let .catalog(data):
                    if let existing = find(name) { return existing }
                    guard let asset = try? JSONDecoder().decode(Asset.self,from:data) else { return nil }
                    items.setObject(Entry(asset),forKey:name as NSString,cost:data.count)
                    return asset
                }
            }
        }
        private nonisolated static let components = ComponentShelf()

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

        private static func fittedSources(_ fit: LiveMixedHeroFit) -> [String: ComponentSource] {
            let keys = Set(fit.replacements.values.filter { !$0.isEmpty } + [fit.baseModel])
            var inputs = [String: ComponentSource]()
            for id in keys {
                if let ready = components.find(id) {
                    inputs[id] = .decoded(ready)
                } else if let file = NSDataAsset(name:"LiveMixedHeroMesh-\(id)") {
                    inputs[id] = .catalog(file.data)
                }
            }
            return inputs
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

        private nonisolated static func fitMesh(_ fit: LiveMixedHeroFit, sources: [String: ComponentSource]) -> Mesh? {
            var assets = [String:Asset]()
            for (id,source) in sources { assets[id] = components.read(source, for:id) }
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
        private static let enemyCacheLimit = 44

        // Officer fittings are shared by all sectors. A malformed kit may
        // lose its decoration, but the actor always keeps the original hull.
        private static func sourceData(_ name: String, family: AssetFamily) -> (hull: Data, kit: Data?)? {
            if family == .enemy, let split = name.firstIndex(of: "+") {
                let base = String(name[..<split]), kind = name[name.index(after: split)...]
                guard let hull = NSDataAsset(name: base)?.data else { return nil }
                let kit = NSDataAsset(name: "LiveEnemyMesh-kit-" + kind)?.data
                return (hull, kit)
            }
            guard let data = NSDataAsset(name: name)?.data else { return nil }
            return (data, nil)
        }

        static func mesh(for model: String, family: AssetFamily, allowPending: Bool = false) -> Mesh? {
            let key = "Live\(family.rawValue)Mesh-\(model)"
            if let mesh = prepared[key] { return mesh }
            guard !missing.contains(key), allowPending || !pending.contains(key) else { return nil }
            let blade = family == .mixedHero && model.hasPrefix("flight-tool-arm")
            let source = blade ? key.replacingOccurrences(of: "-flight-tool-", with: "-tool-") : key
            guard let data = sourceData(source, family: family),
                  let mesh = decode(data.hull, family: family, blade: blade, kit: data.kit) else {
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
                let blade = family == .mixedHero && key.contains("-flight-tool-arm")
                let source = blade ? key.replacingOccurrences(of: "-flight-tool-", with: "-tool-") : key
                if let data = sourceData(source, family: family),
                   let mesh = await Task.detached(priority: .utility, operation: {
                       decode(data.hull, family: family, blade: blade, kit: data.kit)
                   }).value {
                    if prepared[key] == nil { remember(mesh, for: key, family: family) }
                } else {
                    missing.insert(key)
                }
                pending.remove(key)
            }
            preparing = false
        }

        private nonisolated static func decode(_ data: Data, family: AssetFamily, blade: Bool, kit: Data?) -> Mesh? {
            guard let asset = try? JSONDecoder().decode(Asset.self, from: data),
                  let light = Mesh.point(asset.light) else { return nil }
            if blade {
                guard let rotor = asset.model.detachedSaw() else { return nil }
                return Mesh(rotor, pitch: asset.pitch, light: light, family: family,
                            referenceRadius: nil, framePeriod: nil, projectionCenter: 0, canvas: [-15,-15,30,30])
            }
            if let kit, let rig = try? JSONDecoder().decode(Asset.self, from: kit),
               let radius = rig.referenceRadius, let fitted = asset.model.fittingOfficer(rig.model, reference: radius),
               let result = Mesh(fitted, pitch: asset.pitch, light: light, family: family,
                                 referenceRadius: asset.referenceRadius, framePeriod: asset.framePeriod,
                                 projectionCenter: asset.projectionCenter, canvas: asset.canvas) { return result }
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
            // A joint between independent castings has no static neighbour.
            // Retain a single fold rather than two full-width silhouettes.
            var fixedFold: Bool { neighbor == -2 }
        }

        struct Face {
            let indices: [Int]
            let group: Group
            let material: Int
            let contour: CGColor
            let crease: CGColor
            let edges: [Edge]
            let beltCover: Bool
            let impeller: Bool
            let intakeRim: Bool
            let castingRim: Bool
        }

        struct Decal {
            let data: Geometry.Decal
            let color: CGColor
            let glow: CGGradient?
            let flame: CGGradient?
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
        // Keep the byte-scale shader palette immutable with its geometry.
        // CGColor.components otherwise bridges an array for every visible fold.
        let rampInk: [[SIMD4<Float>]]
        let rimInk: [SIMD4<Float>]
        let foldInk: [SIMD4<Float>]
        let decalInk: [SIMD4<Float>]
        let faces: [Face]
        let decals: [Decal]
        let faceDecals: [[Int]]
        let floorDecals: [Int]
        let foregroundDecals: [Int]
        fileprivate let fanJets: [Int]
        private let beltRuns: [Geometry.Decal]
        private let sleeves: [Geometry.Sleeve]
        let automaticDecals: [Int]
        let lineWidth: CGFloat
        let referenceRadius: Double?
        let framePeriod: Double?
        let lensFace: Int?
        let driveFace: Int?
        private let driveOpenColor: Point3?
        private let hoistFaces: [Int]?
        fileprivate let usesGraphite: Bool
        private let decalSeparator: Double
        private let primitives: [Primitive]
        private let pieceEnvelope: PieceEnvelope
        private let secondaryCycle: SecondaryCycle?
        private let ventFaces: Set<Int>
        private let linkages: [Linkage]
        // The small list is prepared after donor composition, once per mesh.
        // Indices include the face-bound artwork, so nothing trails a moving panel.
        private enum HelmetPart {
            case cursor([Int])
            case shutter([Int], socket: String)
            case receiver([Int], pivot: String, tip: String, angle: Double)
        }
        private let helmetParts: [HelmetPart]

        /// Rigid castings. Donors store local face numbers so the mechanism
        /// survives every supported combination of helmet, core and arm.
        private struct Actuator {
            enum Kind: String {
                case reactorVaneUpper, reactorVaneLower, reactorFlankL, reactorFlankR, reactorPosts
                case crown, jaw, aerial, reactorDuct, reactorWheel, reactorCell, reactorPlateL, reactorPlateR
                case deckL, deckR, skirtL, skirtR
                case packWell, packWheel, packCap, packCellL, packCellR
                case reactorClampL, reactorClampR, reactorSupportL, reactorSupportR, reactorBallastL, reactorBallastR
            }
            let kind: Kind
            let vertices: [Int]
            let sockets: [String]

            static func prepare(_ geometry: Geometry) -> [Self] {
                guard let parts = geometry.components else { return [] }
                var result: [Self] = []
                for key in ["part_head","part_core","part_back"] {
                    guard let part = parts[key], let groups = part.actuators else { continue }
                    for (name, members) in groups {
                        guard let kind = Kind(rawValue:name.hasPrefix("reactorSeat") ? "reactorDuct" : name)
                            else { continue }
                        let faces = Set(members.compactMap { part.faces.indices.contains($0) ? part.faces[$0] : nil })
                        var indices = Set(faces.flatMap { geometry.faces[$0].indices })
                        for i in part.decals where faces.contains(geometry.decals[i].face) {
                            indices.formUnion(geometry.decals[i].points)
                        }
                        if kind == .deckL || kind == .deckR {
                            let side = kind == .deckL ? "L":"R"
                            if let cover = parts["slot_sh"+side], cover.flushKey(side:side, on:geometry.idle) {
                                indices.formUnion(cover.vertices ?? [])
                            }
                        }
                        let ports: [String] = switch kind {
                        case .crown: ["helmetBrow"]
                        case .jaw: ["helmetChin"]
                        case .aerial: ["helmetSweep"]
                        case .reactorWheel: ["reactorRim","reactorBearing"]
                        case .reactorDuct: ["reactorDuct"]
                        case .packWell: []
                        case .packWheel: ["coolerPivot","coolerAxis","coolerTip"]
                        case .packCap: ["part_back"]
                        case .packCellL: ["packCellL"]
                        case .packCellR: ["packCellR"]
                        case .reactorVaneUpper, .reactorVaneLower: []
                        case .deckL, .deckR, .skirtL, .skirtR: []
                        case .reactorCell: ["reactor","core"]
                        case .reactorFlankL, .reactorFlankR, .reactorPosts: []
                        case .reactorPlateL: ["reactorSlideL"]
                        case .reactorPlateR: ["reactorSlideR"]
                        case .reactorClampL: ["mountRailL"]
                        case .reactorClampR: ["mountRailR"]
                        case .reactorSupportL: ["stabilizerPadL"]
                        case .reactorSupportR: ["stabilizerPadR"]
                        case .reactorBallastL: ["counterweightL"]
                        case .reactorBallastR: ["counterweightR"]
                        }
                        result.append(Self(kind:kind, vertices:indices.sorted(), sockets:ports.filter(part.sockets.contains)))
                    }
                }
                return result
            }
        }

        private let actuators: [Actuator]

        private func driveMechanisms(pose: Pose, optical: Double,
                                     vertex: (Int) -> Point3, port:(String,Point3) -> Point3,
                                     rotate: (Point3,Group) -> Point3,
                                     world: inout [Point3], moving: inout [String:Point3]) {
            guard !actuators.isEmpty else { return }
            typealias Turn = LiveMeshPieceAnimation.Transform
            let stroke = pose.assemblyStroke
            let coreOpens = stroke?.opens("part_core") == true
            let chinOpens = stroke?.opens("part_head") == true
            let slide = coreOpens ? stroke?.extensionAmount ?? 0 : 0
            let lock = coreOpens ? stroke?.latch ?? 0 : 0
            let open = max(pose.reactor.open,coreOpens ? stroke?.panels ?? 0 : 0)
            // Unseat the shell before the two guides separate. The bearing
            // can only advance once the aperture has cleared the spinner.
            // Charge alone never breaks the silhouette of a resting hull.
            func travel(_ a: Double, _ b: Double) -> Double {
                let t = min(1, max(0, (open-a)/(b-a)))
                return t*t*(3-2*t)
            }
            let unseat = travel(0.21, 0.41)
            let shutter = travel(0.29, 0.88)
            let carriage = 1.86 * slide + 0.64 * travel(0.56, 1)
            let signal = max(optical,pose.reactor.visor,chinOpens ? stroke?.panels ?? 0 : 0)
            // A small counter-travel keeps the glass stationary between
            // the two plates. Both ends remain supported on the inner bench.
            let grip = min(1,max(0,signal))
            let lid = Point3(0,-0.22*grip,0.68*grip)
            let up = Point3(0,0,1)
            func point(_ key: String) -> Point3? {
                guard let p = idle.sockets[key] else { return nil }
                return port(key,p)
            }
            for motor in actuators {
                let group: Group
                let turn: Turn
                switch motor.kind {
                case .crown, .jaw:
                    guard grip > 0 else { continue }
                    group = .head
                    let shift = motor.kind == .jaw ? Point3(0,0.46*grip,-0.29*grip) : lid
                    turn = Turn(center:.zero,offset:shift,axis:up,angle:0)
                case .aerial:
                    guard let pivot = point("helmetSweep") else { continue }
                    group = .head
                    let sweep = pose.radarSweep == 0 ? pose.reactor.antenna : pose.radarSweep
                    turn = Turn(center:pivot,offset:lid,axis:up,angle:sweep*0.57)
                case .deckL, .deckR, .skirtL, .skirtR:
                    // The payload remains on its axle as the upper fairing
                    // and the outboard skirt unlock in two separate steps.
                    guard let change = pose.rig?.chassis ?? pose.exchange, change.part == .core,
                          change.presence < 1 else { continue }
                    let side = motor.kind.rawValue.hasSuffix("L") ? "L":"R"
                    let flange = motor.kind == .skirtL || motor.kind == .skirtR
                    guard let anchor = point("bearing_sh" + side) ?? point("armSeat" + side) else { continue }
                    let s: Double = anchor.x < 0 ? -1:1
                    let lift = 1 - change.reveal(flange ? 3:1)
                    let lateral = lift * (flange ? 6.35 : 4.81)
                    let offset = Point3(s*lateral,0,lift*(flange ? 1.22 : 0.85))
                    group = .upper
                    turn = Turn(center:anchor, offset:offset, axis:Point3(0,1,0),
                                angle:-s*lift*(flange ? 0.58:0.19))
                case .reactorPosts:
                    // The rear electrodes rise vertically inside their sleeves.
                    // Independent shoulder payloads stay on the standard axis.
                    guard shutter > 0 else { continue }
                    group = .upper
                    turn = Turn(center: .zero, offset: up * (1.72 * shutter), axis: up, angle: 0)
                case .reactorVaneUpper, .reactorVaneLower:
                    let upper = motor.kind == .reactorVaneUpper
                    let arc = upper ? travel(0.21, 0.66) : travel(0.27, 0.74)
                    guard arc != 0 || unseat != 0 || carriage != 0,
                          let pivot = point(upper ? "reactorPivotUpper" : "reactorPivotLower"),
                          let axis = point("reactorAxis"), let hub = point("reactor") else { continue }
                    // Both vanes ride on the duct. The leading edges tilt
                    // forward clear of the impeller before the lift begins.
                    group = .upper
                    // A radial slide precedes the rotation. A pure roll
                    // cancels out in projection at the two axial views.
                    let slide = 0.61 * unseat + 0.15 * arc - 0.12 * carriage
                    let radial = Point3(0,0,upper ? slide : -slide)
                    turn = Turn(center:pivot, offset:(axis-hub) * (carriage + 0.17*unseat) + radial,
                                axis:Point3(1,0,0), angle:(upper ? 1.31 : -1.19)*arc)
                case .packWell, .packWheel, .packCap, .packCellL, .packCellR:
                    // The rear shoe carries a separate shaft. It turns in the
                    // opposite direction and stays independent of the rear gun.
                    guard let hub = point("coolerPivot"), let end = point("coolerAxis"), hub != end else { continue }
                    let opening = stroke?.opens("part_back") == true
                    let split = opening ? stroke?.extensionAmount ?? 0 : 0
                    // A completed stroke still names the rear carrier. Leave
                    // its seated parts on their exact rest vertices, just as
                    // on the next (ordinary gait) frame.
                    guard split > 0 || motor.kind == .packWheel else { continue }
                    let shaft = end - hub
                    let turnAngle = motor.kind == .packWheel ? -pose.reactor.wheel : 0
                    var offset: Point3
                    switch motor.kind {
                    case .packWell: offset = shaft * (1.72 * split)
                    case .packWheel: offset = shaft * (4.38 * split)
                    case .packCap: offset = shaft * (7.31 * split)
                    default:
                        let side = motor.kind == .packCellL ? "L":"R"
                        guard let anchor = point("packCell"+side) else { continue }
                        // Pull the two capacitors away from the aperture
                        // before the wheel clears the mounting flange.
                        offset = shaft * (1.9 * split) + (anchor-hub) * (0.86 * split)
                    }
                    group = .upper
                    turn = Turn(center:hub,offset:offset,axis:shaft,angle:turnAngle)
                case .reactorWheel, .reactorDuct:
                    if motor.kind == .reactorDuct && carriage == 0 { continue }
                    guard let hub = point("reactor"), let end = point("reactorAxis"), hub != end else { continue }
                    group = .upper
                    let phase = motor.kind == .reactorWheel ? pose.reactor.wheel : 0
                    // The disk, spindle and well share a single tilted axis.
                    // Root-to-tip order is preserved even during a quick refit.
                    turn = Turn(center:hub,offset:(end-hub)*carriage,axis:end-hub,angle:phase)
                case .reactorCell:
                    guard let hub = point("reactor"), let end = point("reactorAxis") else { continue }
                    group = .upper
                    let lift = carriage + 0.33 * lock + 0.10 * shutter
                    guard lift != 0 else { continue }
                    turn = Turn(center:hub,offset:(end-hub)*lift,axis:up,angle:0)
                case .reactorPlateL, .reactorPlateR, .reactorFlankL, .reactorFlankR,
                     .reactorClampL, .reactorClampR,
                     .reactorSupportL, .reactorSupportR, .reactorBallastL, .reactorBallastR:
                    let left = motor.kind.rawValue.hasSuffix("L")
                    let side = left ? "L" : "R"
                    guard let start = point("reactorSlide"+side), let end = point("reactorGuide"+side) else { continue }
                    let rail = coreOpens ? (left ? stroke?.nearRail : stroke?.farRail) ?? 0 : 0
                    let along = end-start
                    let shell = motor.kind == .reactorPlateL || motor.kind == .reactorPlateR
                    let flare = travel(0.25, 0.84)
                    let spread = shell ? 0.91 * shutter + 0.36 * rail : 1.01 * flare + 0.42 * rail
                    let hinge = shell
                        ? (left ? 1.0 : -1.0) * (0.056 * shutter + 0.047 * rail)
                        : 0.112 * flare + 0.057 * rail
                    let lift = shell ? 0.45 * unseat + 0.27 * rail : 0.31 * flare + 0.16 * rail
                    var opening = along * spread + Point3(0,lift,0)
                    switch motor.kind {
                    case .reactorSupportL, .reactorSupportR:
                        let brace = min(1,max(0,pose.reactorBrace ?? open))
                        opening += along * (1.09 * brace) + Point3(0,0,-0.82 * brace)
                    case .reactorClampL, .reactorClampR:
                        opening.z += 3.94 * shutter
                    case .reactorBallastL, .reactorBallastR:
                        opening.z -= 1.25 * shutter
                    default: break
                    }
                    guard opening != .zero || hinge != 0 else { continue }
                    group = .upper
                    let pivot = shell ? start : point("reactorPin"+side) ?? start
                    turn = Turn(center:pivot,offset:opening,axis:shell ? up : Point3(1,0,0),angle:hinge)
                }
                for i in motor.vertices { world[i] = rotate(turn.apply(vertex(i)),group) }
                for name in motor.sockets {
                    if let p = point(name) { moving[name] = rotate(turn.apply(p),group) }
                }
            }
        }

        private let hinges: [Hinge]
        private let hiveSpokes: [Hinge]
        private let hiveBayFaces: [Geometry.HiveBayFaces]
        private let hiveEngines: [Int]
        private let reaperCloaks: [Hinge]
        private let isMixedHero: Bool
        private let weaponTracks: [String: Frame]
        private let tailLinks: [TailLink]
        private let mountParts: [MountPart: Geometry.VisibilityGroup]
        private let rotors: [Geometry.VisibilityGroup]
        private let socketNames: Set<String>
        var canAnimatePieces: Bool { !primitives.isEmpty }
        let canCaptureWreck: Bool
        let isBoss: Bool
        private let vertexGroups: [Group]
        private struct Attachment {
            var vertices: [Int] = []
            var sockets: [String] = []
        }
        /// Cached once with the decoded rig. Classify whole connected solids,
        /// including their inlays, rather than stretching one side of a face.
        private struct MechanicalGroups {
            struct Panels {
                var left = [Int]()
                var right = [Int]()
                var top = [Int]()
                var bottom = [Int]()
                var tip = [Int]()
                var shoe = [Int]()
                var latch = [Int]()
                var casts = [(face: Int, delay: Double)]()
                var decals = [Int]()
            }
            struct Arm {
                var upper = [Int]()
                var lower = [Int]()
                var feed = [Int]()
                var piston = [Int]()
                var upperSockets = [String]()
                var lowerSockets = [String]()
            }
            struct Auxiliary {
                let id: Int
                let pivot: String
                let vertices: [Int]
                let forearm: [Int]
                let receiver: [Int]
                let sockets: [String]
                let sleeve: [(index:Int, delta:Point3)]
                let shift: Point3
                let besideRack: Bool

                // Read the child pivot after applying its parent. A marker
                // belongs to the same turn as the faces around it.
                func turn(_ group: [Int], at depth: Int, by angle: Double, recoil: Double = 0,
                          world: inout [Point3], ports: inout [String:Point3]) {
                    guard !group.isEmpty, abs(angle) + recoil > 0.00001 else { return }
                    let joint = depth == 0 ? pivot : sockets[depth-1]
                    guard let pin = ports[joint] else { return }
                    let rotation = LiveMeshPieceAnimation.Transform(center: pin, offset: .zero,
                                                                   axis: Point3(0,0,1), angle: angle)
                    var retreat = Point3.zero
                    if recoil > 0, let tip = ports[sockets[2]] {
                        let other = sockets.count > 3 ? ports[sockets[3]] ?? tip : tip
                        let axis = rotation.apply((tip+other)*0.5) - pin
                        retreat = axis * (recoil / max(1, sqrt(axis.x*axis.x + axis.y*axis.y + axis.z*axis.z)))
                    }
                    for i in group { world[i] = rotation.apply(world[i]) - retreat }
                    for key in sockets.dropFirst(depth) {
                        if let point = ports[key] { ports[key] = rotation.apply(point) - retreat }
                    }
                }
            }
            /// A drive is split once, while loading the rig. All vertices of
            /// a connected casting, its lights and its mounting pins receive
            /// one rigid transform. No per-frame search or geometry slicing.
            private struct Link {
                enum Section: Int { case axle, bearing, piston, shoe, cap }
                let section: Section
                let radial: Point3
                var vertices = [Int]()
                var sockets = [String]()
            }
            private var drive: [Link] = []

            /// One list per assembly depth. The mask is built with the rig,
            /// before animation. A plate and its reverse always arrive at
            /// the same moment, including when a component has many faces.
            private var sections = [ChassisPart:[[Int]]]()
            private var fitted = [String:Geometry.Component]()
            private var intake = [Int]()
            private mutating func indexExchange(_ key:String, component:Geometry.Component, geometry:Geometry,
                                               parent:[Int], centers:[Point3], rest:Frame) {
                let part:ChassisPart
                switch key {
                case "part_legs": part = .legs
                case "part_head": part = .head
                case "slot_armL","slot_armR": part = .arms
                case "part_back": part = .back
                case "part_core": part = .core
                default: return
                }
                var groups = sections[part] ?? Array(repeating:[Int](),count:5)
                var layers = [Int:Int]()
                func register(_ list:[Int], at layer:Int) {
                    for i in list where component.faces.indices.contains(i) {
                        guard let j = geometry.faces[component.faces[i]].indices.first else { continue }
                        layers[parent[j]]=layer
                    }
                }
                switch part {
                case .legs:
                    for link in drive {
                        for i in link.vertices { layers[parent[i]] = link.section.rawValue }
                    }
                case .arms:
                    for (motor,list) in component.armJoints ?? [:] {
                        // The normal arm carries the existing gun while the
                        // auxiliary arms unfold from the lower side rails.
                        if motor.hasPrefix("auxShoulder") { register(list,at:1) }
                        else if motor.hasPrefix("auxElbow") { register(list,at:2) }
                        else if motor.hasPrefix("aux") { register(list,at:4) }
                        else if motor.hasPrefix("feed") || motor.hasPrefix("shovePad") { register(list,at:3) }
                    }
                case .core:
                    for side in ["L","R"] {
                        if component.actuators?["deck"+side] != nil,
                           let cover = geometry.components?["slot_sh"+side],
                           cover.flushKey(side:side, on:geometry.idle) {
                            groups[1].append(contentsOf:cover.faces)
                        }
                    }
                    for (motor,list) in component.actuators ?? [:] {
                        // The backbone and its two main connections stay put.
                        switch motor {
                        case "deckL", "deckR": register(list,at:1)
                        case "skirtL", "skirtR": register(list,at:3)
                        case "reactorWheel": register(list,at:1)
                        case "reactorCell": register(list,at:2)
                        case "reactorPlateL","reactorPlateR": register(list,at:3)
                        case "reactorVaneUpper","reactorVaneLower": register(list,at:4)
                        default:
                            if motor.hasPrefix("reactorFlank") || motor.hasPrefix("reactorSupport")
                                || motor.hasPrefix("reactorClamp") || motor.hasPrefix("reactorBallast") {
                                register(list,at:3)
                            }
                        }
                    }
                case .back where component.actuators?["packWheel"] != nil:
                    for (motor,list) in component.actuators ?? [:] {
                        switch motor {
                        case "packSeat": register(list,at:0)
                        case "packCase": register(list,at:1)
                        case "packWell": register(list,at:2)
                        case "packWheel","packCellL","packCellR": register(list,at:3)
                        case "packCap": register(list,at:4)
                        default: break
                        }
                    }
                case .head, .back:
                    let bounds = component.vertices ?? []
                    var low = Double.infinity, high = -Double.infinity
                    for i in bounds {
                        let p = rest.vertices[i]
                        let depth = part == .head ? p.z : -p.y
                        low = min(depth,low); high = max(depth,high)
                    }
                    for i in bounds {
                        let center=centers[parent[i]]
                        let depth = part == .head ? center.z : -center.y
                        layers[parent[i]] = min(4,max(0,Int(5*(depth-low)/max(0.1,high-low))))
                    }
                }
                for face in component.faces {
                    guard let i = geometry.faces[face].indices.first else { continue }
                    if let lane = layers[parent[i]] { groups[lane].append(face) }
                    else if part == .legs { groups[0].append(face) }
                }
                sections[part] = groups
            }

            func sequence(_ cue:ChassisExchange, faces:inout [Double], light:inout [Double]) {
                guard let stages = sections[cue.part] else { return }
                for (i, section) in stages.enumerated() {
                    let k = cue.reveal(i)
                    let flash = 4*k*(1-k)
                    for f in section {
                        faces[f] = k
                        light[f] = flash
                    }
                }
            }

            /// A hand-off keeps the fan on screen. Assemble each casting on
            /// its own bearing. Reuse the precomputed tool and limb groups.
            func assemble(_ rig: RigAssembly, faces: inout [Double], light: inout [Double],
                          hidden: inout Set<Int>) {
                guard !intake.isEmpty else { return }
                for (key, part) in fitted {
                    let amount = rig.material(key)
                    guard amount < 1 else { continue }
                    if amount < 0.53, key != "part_core" { hidden.formUnion(part.decals) }
                    if let lanes = halves[key], !lanes.casts.isEmpty {
                        for (face, offset) in lanes.casts {
                            let t = min(1, max(0, (amount-offset)/0.49))
                            let deposit = t*t*(3-2*t)
                            faces[face] = min(faces[face], deposit)
                            light[face] = 4*deposit*(1-deposit)
                        }
                    } else {
                        for face in part.faces {
                            faces[face] = min(faces[face], amount)
                            light[face] = 4*amount*(1-amount)
                        }
                    }
                }
                sequence(rig.drive, faces: &faces, light: &light)
                for face in intake {
                    faces[face] = 1
                    light[face] = 0.76*rig.focus
                }
            }

            private mutating func indexDrive(_ indices: [Int], parent: [Int], centers: [Point3],
                                             sockets: [String:Point3]) {
                let leftRight = ["L","R"]
                let hips = sockets.keys.filter { $0.hasPrefix("hip") }.sorted()
                let serpentine = sockets.keys.filter { $0.hasPrefix("snakeJoint") }.sorted()
                let single = sockets["jet"] != nil
                let tracked = sockets["trackL"] != nil
                func direction(_ v: Point3) -> Point3 {
                    let distance = max(0.001, hypot(v.x,v.y))
                    return Point3(v.x / distance, v.y / distance, 0)
                }
                func distance(_ a: Point3, _ b: Point3) -> Double {
                    let d = a - b
                    return d.x*d.x + d.y*d.y + d.z*d.z
                }
                typealias Section = Link.Section
                typealias Piece = (number: Int, section: Section, axis: Point3)
                func assign(_ p: Point3, _ marker: String = "") -> Piece? {
                    let side = p.x < 0 ? 0 : 1
                    let out = Point3(side == 0 ? -1 : 1,0,0)
                    if single {
                        // The casing petals hinge out. The concentric hub,
                        // nozzle and aperture separate along the thrust axis.
                        let radius = hypot(p.x,p.y)
                        if radius > 1.4 {
                            let wedge = Int(round(atan2(p.y,p.x) * 4 / .pi)) + 4
                            return (wedge+1, .piston, direction(p))
                        }
                        if p.z > (sockets["gimbal"]?.z ?? 13.7) + 0.6 { return nil }
                        let lip = sockets["jet"]?.z ?? 9
                        return (0, p.z <= lip+0.19 ? .cap : p.z <= lip+1.6 ? .shoe : .bearing, .zero)
                    }
                    if tracked {
                        guard let axle = sockets["track"+leftRight[side]], abs(p.x) > 3 else { return nil }
                        if abs(p.x) > abs(axle.x) + 2.5 {
                            return (side*2+(p.y<0 ? 0:1), .piston, out)
                        }
                        if abs(p.y)>12 { return (side*2+(p.y<0 ? 0:1),.shoe,out) }
                        return (side, p.z > axle.z + 4 ? .cap : .bearing, out)
                    }
                    if !serpentine.isEmpty {
                        guard p.z < (sockets["snakeSocket"]?.z ?? 12.3) else { return nil }
                        var j = 0, nearest = Double.greatestFiniteMagnitude
                        for (i,key) in serpentine.enumerated() {
                            if let spot = sockets[key], distance(p,spot)<nearest {
                                nearest = distance(p,spot)
                                j = i
                            }
                        }
                        let ratio = 5 * j / max(1,serpentine.count)
                        let segment = Section(rawValue: min(4, ratio)) ?? .cap
                        return (j,segment,Point3(0,-1,0))
                    }
                    if hips.count > 2 {
                        // Each spider femur has its own radial rail. A rear
                        // leg never opens along the front leg's diagonal.
                        guard hypot(p.x,p.y) > 3.6 else { return nil }
                        var best: Piece?, nearest = Double.greatestFiniteMagnitude
                        for (n,key) in hips.enumerated() {
                            let end = String(key.dropFirst(3))
                            guard let h = sockets[key], let k = sockets["knee"+end],
                                  let a = sockets["ankle"+end] else { continue }
                            for (center,section) in [(h,Section.axle),((h+k)*0.5,.bearing),(k,.piston),
                                                     ((k+a)*0.44 + a*0.12,.shoe),(a,.cap)] {
                                let d = distance(p,center)
                                if d < nearest {
                                    nearest = d
                                    best = (n,section,direction(a-h))
                                }
                            }
                        }
                        return best
                    }
                    guard let hip = sockets["hip"+leftRight[side]], abs(p.x) > 1.95 else { return nil }
                    if let k = sockets["knee"+leftRight[side]], let a = sockets["ankle"+leftRight[side]] {
                        let slice: Section
                        if marker.hasPrefix("toe") || marker.hasPrefix("reverseToe") || marker.hasPrefix("sole")
                            || marker.hasPrefix("heel") || marker.hasPrefix("interrupt") || p.z < a.z+0.03 {
                            slice = .cap
                        } else if p.z < k.z-1.42 { slice = .shoe }
                        else if p.z < k.z+1.32 { slice = .piston }
                        else if p.z < hip.z-1.3 { slice = .bearing }
                        else { slice = .axle }
                        return (side,slice,out)
                    }
                    let nozzle = sockets["jet"+leftRight[side]]?.z ?? 5
                    let f = (p.z-nozzle) / max(1,hip.z-nozzle)
                    return (side, f < 0.08 ? .cap : f < 0.3 ? .shoe : f < 0.61 ? .piston : f < 0.90 ? .bearing : .axle, out)
                }
                func label(_ piece: Piece) -> Int { piece.number * 8 + piece.section.rawValue }
                var perSolid = [Int:Int]()
                var slots = [Int:Int]()
                for index in indices {
                    let id = parent[index]
                    if perSolid[id] == nil {
                        guard let piece = assign(centers[id]) else { perSolid[id] = -1; continue }
                        let k = label(piece)
                        if slots[k] == nil {
                            slots[k] = drive.count
                            drive.append(Link(section: piece.section, radial: piece.axis))
                        }
                        perSolid[id] = slots[k]
                    }
                    if let j = perSolid[id], j >= 0 { drive[j].vertices.append(index) }
                }
                for (key,p) in sockets where Group.socket(key) == .legs {
                    guard key != "part_legs", key != "legs", key != "gimbal", key != "pelvis",
                          let piece = assign(p,key) else { continue }
                    // Feet and nozzles can end at an empty marker just
                    // beyond the nearest solid. Follow that solid's stop.
                    if let j = slots[label(piece)] ?? slots[piece.number*8+Section.shoe.rawValue] {
                        drive[j].sockets.append(key)
                    }
                }
            }

            private func unfoldDrive(_ stroke: AssemblyStroke, lateral: Point3, exchange: ChassisExchange?,
                                     world: inout [Point3], ports: inout [String:Point3]) {
                let ahead = Point3(-lateral.y,lateral.x,0)
                let up = Point3(0,0,1)
                let a = stroke.shoe
                let b = stroke.extensionAmount
                let c = stroke.nearRail
                let d = stroke.farRail
                let e = stroke.latch
                for piece in drive {
                    let radial = lateral * piece.radial.x + ahead * piece.radial.y
                    let shift: Point3
                    let turn: Double
                    switch piece.section {
                    case .axle: shift = radial * (1.36*a) - up*(0.6*a); turn = 0
                    case .bearing: shift = radial*(2.64*b) - up*(1.71*a); turn = -0.19*b
                    case .piston: shift = radial*(4.88*c) - up*(2.61*b); turn = 0.37*c
                    case .shoe: shift = radial*(4.53*d) - up*(2.92*b+1.89*c); turn = -0.43*d
                    case .cap:
                        shift = radial*(4.76*d) - up*(2.6*b+2.32*c+2.42*e) + ahead*(1.17*e*abs(piece.radial.x))
                        turn = 0.34*e
                    }
                    guard !piece.vertices.isEmpty else { continue }
                    var center = Point3.zero
                    for i in piece.vertices { center += world[i] }
                    center /= Double(piece.vertices.count)
                    let axis = abs(piece.radial.x) + abs(piece.radial.y) < 0.01 ? up : Point3(-radial.y,radial.x,0)
                    var withdrawal = Point3.zero, fold = 0.0
                    if let cue = exchange, cue.part == .legs, cue.travel > 0 {
                        // Retract on a real link, then fold the next section
                        // into its socket. On the way out the order reverses.
                        let layer = piece.section.rawValue
                        let opened = cue.reveal(layer)
                        let t = (1-opened)*(cue.changesDrive ? 1:0.55)
                        let sign = layer.isMultiple(of:2) ? -1.0:1.0
                        let stow = min(1,0.12*cue.travel+0.88*t)
                        withdrawal = up*((1.5+Double(layer)*1.12)*stow) - radial*((1.1+0.63*Double(layer))*stow)
                        fold = sign*(0.30+0.17*Double(layer))*stow
                    }
                    let move = LiveMeshPieceAnimation.Transform(center:center, offset:shift+withdrawal, axis:axis, angle:turn+fold)
                    for i in piece.vertices { world[i] = move.apply(world[i]) }
                    for key in piece.sockets {
                        if let p = ports[key] { ports[key] = move.apply(p) }
                    }
                }
            }
            var halves = [String: Panels]()
            var arms = [String: Arm]()
            var auxiliaries = [String: [Auxiliary]]()
            var extendedReach = 0.0
            var extendedHeight = 0.0

            /// Bound the complete horizontal swivel of a shoulder weapon.
            /// The .31 radian stop applies on both sides. A conservatively
            /// measured clearance is computed once per fitting.
            static func outsideRack(side: String, in parts: [String:Geometry.Component],
                                    rest: Frame) -> (edge: Double, top: Double)? {
                let key = "sh" + side
                // An empty platform still has a co-located destination marker.
                // Leave the wrist free until there is an actual weapon there.
                guard let tip = rest.sockets[key], let pin = rest.sockets["socket_" + key],
                      tip != pin, let vertices = parts["slot_" + key]?.vertices,
                      !vertices.isEmpty else { return nil }
                let sign = side == "L" ? -1.0 : 1.0
                var edge = 0.0, top = pin.z
                let bound = sin(0.31)
                for i in vertices where rest.vertices.indices.contains(i) {
                    let p = rest.vertices[i]
                    let dx = (p.x - pin.x) * sign
                    let dy = abs(p.y - pin.y)
                    if p.y - abs(dx)*bound - dy*0.048 > pin.y + 16 { continue }
                    // Maximum of dx*cos(a) ± dy*sin(a) on the swivel arc.
                    let reach = atan2(dy,dx) < 0.31 ? hypot(dx,dy) : dx*cos(0.31) + dy*bound
                    edge = max(edge, pin.x*sign + reach)
                    top = max(top, p.z)
                }
                return (edge, top)
            }

            /// Re-seat the telescoping strut once when a loadout changes.
            /// Both end rings keep their radius perpendicular to the new axis.
            /// Only the outer hub translates. The inner hub stays bolted to the backplate.
            static func sleeve(indices: [Int], shoulder: Point3, shift: Point3,
                               rest: Frame) -> [(index:Int, delta:Point3)] {
                guard shift != .zero else { return [] }
                let run = indices.reduce(0.0) { max($0, abs(rest.vertices[$1].x - shoulder.x)) }
                guard run > 0 else { return [] }
                let sign = shoulder.x < 0 ? -1.0 : 1.0
                let angle = -sign * atan2(shift.z, run + abs(shift.x))
                let turn = LiveMeshPieceAnimation.Transform(center: .zero, offset: .zero,
                                                            axis: Point3(0,1,0), angle: angle)
                return indices.map { i in
                    let p = rest.vertices[i]
                    let normal = Point3(0, p.y-shoulder.y, p.z-shoulder.z)
                    let end = abs(p.x-shoulder.x) < run * 0.5
                    return (i, turn.apply(normal) - normal + (end ? shift : .zero))
                }
            }

            init(_ geometry: Geometry, rest: Frame) {
                guard let parts = geometry.components, !parts.isEmpty else { return }
                fitted = parts
                let points = rest.vertices
                var parent = Array(points.indices)
                func root(_ index: Int) -> Int {
                    var r = index
                    while r != parent[r] { r = parent[r] }
                    return r
                }
                func join(_ group: [Int], to first: Int?) {
                    guard let first else { return }
                    let lead = root(first)
                    for index in group {
                        let origin = root(index)
                        if origin != lead { parent[origin] = lead }
                    }
                }
                for face in geometry.faces { join(face.indices, to: face.indices.first) }
                for detail in geometry.decals {
                    let owner = detail.face >= 0 ? geometry.faces[detail.face].indices.first : nil
                    join(detail.points, to: owner ?? detail.points.first)
                }
                // Keep a rocket's tip and body, the rotary cluster and each
                // saw as complete mechanisms when their casing opens.
                for part in geometry.visibilityGroups ?? [] {
                    guard let first = part.faces.first, geometry.faces.indices.contains(first) else { continue }
                    let anchor = geometry.faces[first].indices.first
                    for face in part.faces where geometry.faces.indices.contains(face) {
                        join(geometry.faces[face].indices, to: anchor)
                    }
                }
                var totals = Array(repeating: Point3.zero, count: points.count)
                var amounts = Array(repeating: 0, count: points.count)
                for i in points.indices {
                    let key = root(i)
                    parent[i] = key
                    totals[key] += points[i]
                    amounts[key] += 1
                }
                for i in amounts.indices where amounts[i] > 0 { totals[i] /= Double(amounts[i]) }
                for (key, part) in parts {
                    guard let vertices = part.vertices, !vertices.isEmpty else { continue }
                    if key == "part_legs" {
                        indexDrive(vertices, parent: parent, centers: totals, sockets: rest.sockets)
                    }
                    indexExchange(key,component:part,geometry:geometry,parent:parent,centers:totals,rest:rest)
                    // Hardware with authored joints already moved on its own
                    // axes. The generic left/right split would cut a rotating
                    // impeller apart as blades cross the centre line.
                    if let motors = part.actuators,
                       (key == "part_core" && motors["reactorCell"] != nil)
                        || (key == "part_back" && motors["packWheel"] != nil) {
                        var linked = Panels()
                        var delays = [Int:Double]()
                        for (name, members) in motors {
                            if name.hasPrefix("reactorSeat") || name == "reactorWheel" || name == "reactorCell" {
                                for i in members where part.faces.indices.contains(i) { intake.append(part.faces[i]) }
                            }
                            let delay: Double = switch name {
                            case "deckL", "deckR": 0.22
                            case "skirtL", "skirtR": 0.39
                            case "reactorWheel", "packWheel": 0.25
                            case "reactorCell", "packCap": 0.49
                            case "packCellL", "packCellR": 0.38
                            case "reactorPlateL", "reactorPlateR": 0.35
                            case "reactorFlankL", "reactorFlankR": 0.47
                            default: 0.12
                            }
                            for i in members where part.faces.indices.contains(i) { delays[part.faces[i]] = delay }
                        }
                        linked.casts = part.faces.map { ($0,delays[$0] ?? 0) }
                        linked.decals = part.decals
                        halves[key] = linked
                        continue
                    }
                    let isArm = key.hasPrefix("slot_arm")
                    let isHand = key.hasPrefix("tool_arm")
                    let side = String(key.suffix(1))
                    if isArm || isHand {
                        guard let elbow = rest.sockets["e" + side], let cuff = rest.sockets["wr" + side] else { continue }
                        var arm = arms[side] ?? Arm()
                        if let joints = part.armJoints, isArm {
                            // The fixed axles are deliberately absent. A hand
                            // swivel must never drag a second elbow or its ports.
                            var solidJoint = [Int: String]()
                            for (name, offsets) in joints {
                                for offset in offsets where part.faces.indices.contains(offset) {
                                    let index = part.faces[offset]
                                    guard geometry.faces.indices.contains(index),
                                          let first = geometry.faces[index].indices.first else { continue }
                                    solidJoint[parent[first]] = name
                                }
                            }
                            var extra = [String: [Int]]()
                            for i in vertices {
                                guard let name = solidJoint[parent[i]] else { continue }
                                if name == "j" + side { arm.upper.append(i) }
                                else if name == "e" + side { arm.lower.append(i) }
                                else if name == "feed" + side {
                                    arm.lower.append(i)
                                    arm.feed.append(i)
                                } else if name == "shovePad" + side {
                                    arm.lower.append(i)
                                    arm.piston.append(i)
                                } else { extra[name, default: []].append(i) }
                            }
                            for (name, group) in extra where name.hasPrefix("auxShoulder") {
                                guard let id = Int(name.dropFirst("auxShoulder".count)) else { continue }
                                var sockets = ["auxElbow\(id)", "auxWrist\(id)", "mg\(id)"]
                                if id < 2 { sockets.append("mg\(id+4)") }
                                let receiver = extra[sockets[1]] ?? []
                                let forearm = (extra[sockets[0]] ?? []) + receiver
                                guard let shoulder = rest.sockets[name], let wrist = rest.sockets[sockets[1]] else { continue }
                                let rail = extra["auxRail" + String(id)] ?? []
                                let extent = id < 2 ? Self.outsideRack(side: side, in: parts, rest: rest) : nil
                                let halfWidth = rest.sockets["mg" + String(id + 4)] == nil ? 3.95 : 4.77
                                // Separate the upper guns from the shoulder silhouettes
                                // in the fixed field projection. Lower arms never move a rail.
                                let clearance = extent.map { max(0, $0.edge + halfWidth - abs(wrist.x)) } ?? 0
                                let lift = extent.map { min(11.5, max(3.25, 3.8 + ($0.top-wrist.z)*0.65)) } ?? 3.25
                                let gap = extent == nil ? 0 : min(3.0, (lift-2.4)*0.36)
                                let span = clearance + gap
                                let shift = rail.isEmpty ? Point3.zero : Point3(side == "L" ? -span : span, 0, lift)
                                let sleeve = Self.sleeve(indices: rail, shoulder: shoulder, shift: shift, rest: rest)
                                let affected = group + forearm
                                extendedReach = max(extendedReach,hypot(wrist.x + shift.x, wrist.y) + 17)
                                extendedHeight = max(extendedHeight,wrist.z + shift.z + 4.1)
                                auxiliaries[side, default: []].append(
                                    Auxiliary(id: id, pivot: name, vertices: affected,
                                              forearm: forearm, receiver: receiver, sockets: sockets,
                                              sleeve: sleeve, shift: shift, besideRack: extent != nil))
                            }
                        } else if isHand {
                            arm.lower += vertices
                        } else {
                            // Older unpartitioned workshop assets.
                            let direction = (cuff-elbow) / 9
                            for i in vertices {
                                let delta = totals[parent[i]] - elbow
                                let axial = delta.x * direction.x + delta.y * direction.y + delta.z * direction.z
                                if axial > 0.6 { arm.lower.append(i) } else { arm.upper.append(i) }
                            }
                        }
                        for port in part.sockets {
                            if port.hasPrefix("aux") || port.hasPrefix("mg") { continue }
                            if port == "j" + side || port == "e" + side || port == "armSeat" + side {
                                arm.upperSockets.append(port)
                            } else { arm.lowerSockets.append(port) }
                        }
                        arms[side] = arm
                        // A casting swings as a link. Splitting it down its
                        // bounding-box centre would separate fitted knuckles.
                        if part.armJoints != nil {
                            // Jointed links have their own hinges. Only the seam
                            // light travels along them, never a second transform.
                            var linked = Panels()
                            let shoulder = rest.sockets["j" + side] ?? elbow
                            linked.casts = part.faces.compactMap { face in
                                guard let i = geometry.faces[face].indices.first else { return nil }
                                let v = totals[parent[i]] - shoulder
                                let distance = sqrt(v.x*v.x + v.y*v.y + v.z*v.z)
                                return (face, 0.51 * min(1, distance / 17))
                            }
                            halves[key] = linked
                            continue
                        }
                    }
                    var lo = points[vertices[0]], hi = lo
                    for i in vertices {
                        let p = points[i]
                        lo = Point3(min(lo.x,p.x), min(lo.y,p.y), min(lo.z,p.z))
                        hi = Point3(max(hi.x,p.x), max(hi.y,p.y), max(hi.z,p.z))
                    }
                    let mid = (lo + hi) * 0.5
                    let forward = isHand || isArm || key == "slot_chest"
                    let threshold = max(0.65, (hi.x - lo.x) * (isHand ? 0.145 : 0.19))
                    var lanes = Panels()
                    let axialSize = max(0.01, forward ? hi.y - lo.y : hi.z - lo.z)
                    // Classify wrist solids in the authored tool frame. A
                    // bounding box is off-centre for a belt feed, and would
                    // merge a cryo gun's opposed jaws into a single piece.
                    let seat = isHand ? rest.sockets["socket_arm" + side] : nil
                    let across = rest.sockets["wristAcross" + side]
                    let normal = rest.sockets["wristUp" + side]
                    func distance(_ v: Point3, on axis: Point3) -> Double {
                        let length = sqrt(axis.x*axis.x + axis.y*axis.y + axis.z*axis.z)
                        return (v.x*axis.x + v.y*axis.y + v.z*axis.z) / max(0.001, length)
                    }
                    for i in vertices {
                        // One trajectory per connected solid. Inlays share the
                        // motion of their owner, even across a centre line.
                        let offset = totals[parent[i]] - mid
                        let along = (forward ? offset.y : offset.z) / axialSize
                        if let seat, let across, let normal {
                            let local = totals[parent[i]] - seat
                            let u = distance(local, on: across-seat)
                            let v = distance(local, on: normal-seat)
                            if u < -1.02 { lanes.left.append(i); continue }
                            if u > 1.02 { lanes.right.append(i); continue }
                            if v < -0.62 { lanes.bottom.append(i); continue }
                            if v > 0.62 { lanes.top.append(i); continue }
                        } else {
                            if offset.x < -threshold { lanes.left.append(i); continue }
                            if offset.x > threshold { lanes.right.append(i); continue }
                        }
                        if along > 0.27 { lanes.latch.append(i) }
                        else if along > 0.008 { lanes.tip.append(i) }
                        else if along < -0.07 { lanes.shoe.append(i) }
                    }
                    if !isArm {
                        // Each solid gets one onset, including its rear and
                        // side faces. A moving panel should never tear open.
                        lanes.decals = part.decals
                        lanes.casts = part.faces.compactMap { face in
                            guard let i = geometry.faces[face].indices.first else { return nil }
                            let center = totals[parent[i]]
                            let along = forward ? center.y - lo.y : center.z - lo.z
                            let length = forward ? hi.y - lo.y : hi.z - lo.z
                            // The outline must lead the fill even if a wide
                            // disc and its hub share almost the same centre.
                            let delay = 0.085 + 0.425 * max(0, min(1, along / max(0.1, length)))
                            return (face, delay)
                        }
                    }
                    halves[key] = lanes
                }
            }

            /// A tread occupies the space where a hanging hand or the
            /// lower pair on the carousel normally travels. Set the guard
            /// pose once on each authored keyframe, before interpolation.
            /// Keep both arms rigid and move all their socket bases with them.
            func guardTreads(_ frame: Frame) -> Frame {
                var world = frame.vertices
                var ports = frame.sockets
                raiseGuards(weight: 1, lateral: Point3(1,0,0), forward: Point3(0,1,0),
                            world: &world, ports: &ports)
                return Frame(vertices: world, sockets: ports, alpha: frame.alpha, radius: frame.radius)
            }

            /// Take the weight on the shoulder before the bogies unfold.
            /// Both poses use the same local axes even during a camera turn.
            private func raiseGuards(weight: Double, lateral: Point3, forward: Point3,
                                     world: inout [Point3], ports: inout [String: Point3]) {
                typealias Turn = LiveMeshPieceAnimation.Transform
                func move(_ indices: [Int], _ sockets: [String], with turn: Turn) {
                    for i in indices { world[i] = turn.apply(world[i]) }
                    for key in sockets {
                        if let p = ports[key] { ports[key] = turn.apply(p) }
                    }
                }
                func pitch(_ v: Point3) -> Double {
                    let along = v.x * forward.x + v.y * forward.y + v.z * forward.z
                    return atan2(along, -v.z)
                }
                for (side, arm) in arms {
                    // A weapon already has its horizontal firing stance.
                    guard let wrist = ports["wr" + side], wrist == ports["dock" + side],
                          let shoulder = ports["j" + side], let elbow = ports["e" + side] else { continue }
                    let a = pitch(elbow - shoulder)
                    let b = pitch(wrist - elbow)
                    let raised = Turn(center: shoulder, offset: .zero, axis: lateral,
                                      angle: (0.68 + 0.25 * (a-0.13) - a) * weight)
                    let bend = Turn(center: elbow, offset: raised.apply(elbow)-elbow, axis: lateral,
                                    angle: (1.65 + 0.07 * (b-0.86) - b) * weight)
                    move(arm.upper, arm.upperSockets.filter { $0 != "armSeat"+side }, with: raised)
                    move(arm.lower, arm.lowerSockets, with: bend)
                }
                // Rotate around the barrel direction. The muzzle remains
                // parallel to the sights even on the opposite firing bank.
                for links in auxiliaries.values {
                    for link in links where link.sleeve.isEmpty {
                        guard let joint = ports[link.pivot], let wrist = ports[link.sockets[1]],
                              let tip = ports[link.sockets[2]], abs(tip.y - wrist.y) > 1 else { continue }
                        let roll = (wrist.x < joint.x ? 1.0 : -1.0) * (link.id < 2 ? 0.76 : 0.66)
                        move(link.vertices, link.sockets,
                             with: Turn(center: joint, offset: .zero, axis: tip-wrist, angle: roll * weight))
                    }
                }
            }

            /// Raise a previously empty wrist to the same pose as the
            /// incoming armed mesh. Turn each casting as a rigid link around
            /// its real joint. Derive rest pitches from this carrier (spider
            /// and walking arms have different neutral angles).
            private func receive(_ arm: Arm, side: String, shoulder: Point3, elbow: Point3, wrist: Point3,
                                 lateral: Point3, forward: Point3, pitch: Double, amount: Double,
                                 world: inout [Point3], ports: inout [String: Point3]) {
                typealias Turn = LiveMeshPieceAnimation.Transform
                func angle(_ vector: Point3) -> Double {
                    let along = vector.x * forward.x + vector.y * forward.y + vector.z * forward.z
                    return atan2(along, -vector.z)
                }
                let up = Point3(0,0,1)
                let yaw = Turn(center: shoulder, offset: .zero, axis: up,
                               angle: (side == "L" ? 0.05 : -0.05) * amount)
                let shoulderTurn = Turn(center: shoulder, offset: .zero, axis: lateral,
                                        angle: (pitch - angle(elbow - shoulder)) * amount)
                let shift = shoulderTurn.apply(elbow) - elbow
                let elbowTurn = Turn(center: elbow, offset: shift, axis: lateral,
                                     angle: (.pi / 2 - angle(wrist - elbow)) * amount)
                func upper(_ p: Point3) -> Point3 { yaw.apply(shoulderTurn.apply(p)) }
                func lower(_ p: Point3) -> Point3 { yaw.apply(elbowTurn.apply(p)) }
                for i in arm.upper { world[i] = upper(world[i]) }
                for i in arm.lower { world[i] = lower(world[i]) }
                for key in arm.upperSockets where key != "armSeat" + side {
                    if let p = ports[key] { ports[key] = upper(p) }
                }
                // Follow the centre of the collar as it extends from the hand.
                // The wrist joint itself stays exactly nine model units from the elbow.
                let reach = (lower(wrist) - upper(elbow)) * (1.85 / 9 * amount)
                for key in arm.lowerSockets {
                    if let p = ports[key] { ports[key] = lower(p) + (key == "wr" + side ? .zero : reach) }
                }
                if let p = ports["docking_arm" + side] { ports["docking_arm" + side] = lower(p) + reach }
            }

            /// Use the same joint groups as assembly. The weapon, shoulder
            /// pivots and projected muzzle must never drift apart in a volley.
            func deploy(_ move: EvolutionMove, strength: Double, lateral: Point3, forward: Point3,
                        world: inout [Point3], ports: inout [String: Point3]) {
                typealias Turn = LiveMeshPieceAnimation.Transform
                let t = max(0, min(1, strength))
                let up = Point3(0,0,1)
                func swing(_ group: [Int], _ sockets: [String], _ turn: Turn) {
                    for i in group { world[i] = turn.apply(world[i]) }
                    for key in sockets {
                        if let point = ports[key] { ports[key] = turn.apply(point) }
                    }
                }
                switch move {
                case .carousel:
                    for (side, pairs) in auxiliaries {
                        for link in pairs {
                            let sideSign = side == "L" ? 1.0 : -1.0
                            let roll = sideSign * (link.id < 2 ? 0.24 : 0.39) * t
                            link.turn(link.vertices, at: 0, by: roll, world: &world, ports: &ports)
                            link.turn(link.forearm, at: 1, by: roll * 0.61, world: &world, ports: &ports)
                            link.turn(link.receiver, at: 2, by: -roll * 0.23, world: &world, ports: &ports)
                        }
                    }
                case .lancet, .fort:
                    for (side, arm) in arms {
                        guard let elbow = ports["e" + side] else { continue }
                        // A pair of heavy arms converges into a rail. A tracked
                        // shield instead braces the forearms across its chest.
                        let axis = move == .fort ? lateral : up
                        let angle = move == .fort ? 0.31 : (side == "L" ? -0.105 : 0.105)
                        swing(arm.lower, arm.lowerSockets,
                              Turn(center: elbow, offset: .zero, axis: axis, angle: angle * t))
                    }
                case .trapper, .interceptor, .serpent, .lighthouse: break
                }
                // Independent shroud plates travel on the stationary bracket.
                guard let trim = halves["part_trim"] else { return }
                let span = move == .fort ? 1.55 : 0.76
                for index in trim.left { world[index] -= lateral * (span*t) }
                for index in trim.right { world[index] += lateral * (span*t) }
                let lift = move == .interceptor ? -forward : up
                for index in trim.tip { world[index] += lift * (1.1*t) }
                for index in trim.latch { world[index] += lift * (1.1*t) }
            }

            /// Upper arm and forearm are separate rigid links. A muzzle and
            /// its effects always go through exactly the same two turns.
            func swing(_ body: ChassisDynamics.Articulation, lateral: Point3,
                       world: inout [Point3], ports: inout [String:Point3]) {
                typealias Turn = LiveMeshPieceAnimation.Transform
                for (side, arm) in arms {
                    let bend = side == "L" ? body.left : body.right
                    guard abs(bend.shoulder)+abs(bend.elbow)>0.00001,
                          let shoulder = ports["j"+side], let elbow = ports["e"+side] else { continue }
                    let upper = Turn(center: shoulder, offset: .zero, axis:lateral, angle:bend.shoulder)
                    let lower = Turn(center: elbow, offset: .zero, axis:lateral, angle:bend.elbow)
                    for i in arm.upper { world[i] = upper.apply(world[i]) }
                    for i in arm.lower { world[i] = upper.apply(lower.apply(world[i])) }
                    for key in arm.upperSockets where key != "armSeat"+side {
                        if let point = ports[key] { ports[key] = upper.apply(point) }
                    }
                    for key in arm.lowerSockets {
                        if let point = ports[key] { ports[key] = upper.apply(lower.apply(point)) }
                    }
                }
            }

            func apply(_ motion: AssemblyStroke, lateral: Point3, forward: Point3,
                       lower: Point3, helmet: Point3, receivingPitch: Double?, exchange: ChassisExchange?,
                       portStrokes: [String: AssemblyStroke],
                       world: inout [Point3], ports: inout [String: Point3]) {
                typealias Turn = LiveMeshPieceAnimation.Transform
                let up = Point3(0,0,1)
                if let exchange, exchange.tracks > 0, ports["trackL"] == nil {
                    raiseGuards(weight: exchange.tracks, lateral: lateral, forward: forward,
                                world: &world, ports: &ports)
                }
                if !portStrokes.isEmpty || motion.latch > 0 || motion.panels > 0 || motion.extensionAmount > 0 {
                    for (key, lanes) in halves where portStrokes[key] != nil || motion.opens(key) {
                        let motion = portStrokes[key] ?? motion
                        if key == "part_legs", !drive.isEmpty {
                            unfoldDrive(motion, lateral: lower, exchange:exchange, world: &world, ports: &ports)
                            continue
                        }
                        let tool = key.hasPrefix("tool_") || (key.hasPrefix("slot_") && !key.hasPrefix("slot_arm"))
                        let along = key.hasPrefix("tool_") || key.hasPrefix("slot_arm") || key == "slot_chest"
                        let across = key == "part_legs" ? lower : key == "part_head" ? helmet : lateral
                        let axis = along ? forward : up
                        let distance = tool ? 3.65 : 2.11
                        func open(_ indices: [Int], sign: Double) {
                            guard !indices.isEmpty else { return }
                            var center = Point3.zero
                            for vertex in indices { center += world[vertex] }
                            center /= Double(indices.count)
                            let wing = sign * (sign < 0 ? motion.nearRail : motion.farRail)
                            let hinge = center - across * (sign * 1.02)
                            let turn = Turn(center: hinge, offset: across * (distance * wing),
                                            axis: axis, angle: -wing * (tool ? 0.64 : 0.39))
                            for vertex in indices { world[vertex] = turn.apply(world[vertex]) }
                        }
                        open(lanes.left, sign: -1)
                        open(lanes.right, sign: 1)
                        // Unfold the jacket above the shaft, a counter-jaw
                        // below it. The lower jaw seats one beat sooner. The
                        // muzzle and the wafer inset in it travel together.
                        func jaw(_ indices: [Int], rise: Double, power: Double) {
                            guard power > 0, !indices.isEmpty else { return }
                            var center = Point3.zero
                            for vertex in indices { center += world[vertex] }
                            center /= Double(indices.count)
                            let shift = up * (rise*power*3.65) + axis * (2.12 * power)
                            let turn = Turn(center: center, offset: shift, axis: across, angle: rise*power*0.43)
                            for vertex in indices { world[vertex] = turn.apply(world[vertex]) }
                        }
                        jaw(lanes.top, rise: 1, power: motion.farRail)
                        jaw(lanes.bottom, rise: -1, power: motion.nearRail)
                        let travel = axis * ((tool ? 4.55 : 2.65) * motion.extensionAmount)
                        let front = travel + axis * ((tool ? 3.75 : 1.4) * motion.latch)
                        let dock = axis * (-(tool ? 3.82 : 1.02) * motion.shoe)
                        for vertex in lanes.tip { world[vertex] += travel }
                        for vertex in lanes.latch { world[vertex] += front }
                        for vertex in lanes.shoe { world[vertex] += dock }
                        // Fitting guides retain the root socket. Only the
                        // projected tip follows the extending central section.
                        if tool && (!lanes.tip.isEmpty || !lanes.latch.isEmpty) {
                            let key = String(key.dropFirst(5))
                            if let muzzle = ports[key] { ports[key] = muzzle + (lanes.latch.isEmpty ? travel : front) }
                        }
                    }
                }
                for (side, arm) in arms {
                    guard let joint = ports["j" + side], let original = ports["e" + side] else { continue }
                    let left = side == "L"
                    if motion.panels > 0, motion.opens("slot_arm" + side), let pairs = auxiliaries[side] {
                        // Fold each pair back on its own axle. The strut and
                        // shoulder centre stay on the chassis during deployment.
                        for link in pairs {
                            let fold = (left ? 1.0 : -1.0) * motion.panels
                            link.turn(link.vertices, at: 0, by: fold * 0.87, world: &world, ports: &ports)
                            link.turn(link.forearm, at: 1, by: fold * 0.68, world: &world, ports: &ports)
                            link.turn(link.receiver, at: 2, by: -fold * 0.80, world: &world, ports: &ports)
                        }
                    }
                    if let pitch = receivingPitch, let wrist = ports["wr" + side],
                       case .tool(let slot) = motion.target, slot == (left ? .armL : .armR) {
                        receive(arm, side: side, shoulder: joint, elbow: original, wrist: wrist,
                                lateral: lateral, forward: forward, pitch: pitch, amount: motion.brace,
                                world: &world, ports: &ports)
                    }
                    let elbow = ports["e" + side] ?? original
                    let swivel = Turn(center: joint, offset: .zero, axis: up, angle: motion.armSplay(left: left))
                    let hinge = Turn(center: elbow, offset: .zero, axis: lateral, angle: motion.armLift(left: left))
                    for i in arm.upper { world[i] = swivel.apply(world[i]) }
                    for i in arm.lower { world[i] = swivel.apply(hinge.apply(world[i])) }
                    for key in arm.upperSockets where key != "armSeat" + side {
                        if let p = ports[key] { ports[key] = swivel.apply(p) }
                    }
                    for key in arm.lowerSockets {
                        if let p = ports[key] { ports[key] = swivel.apply(hinge.apply(p)) }
                    }
                    if let p = ports["docking_arm" + side] {
                        ports["docking_arm" + side] = swivel.apply(hinge.apply(p))
                    }
                }
            }
        }
        private let mechanics: MechanicalGroups?

        private let attachments: [String: Attachment]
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
                && pose.attachmentOffsets.values.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }
                && pose.attachmentRotations.values.allSatisfy {
                    $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite
                        && ($0.w == 0 || hypot(hypot($0.x, $0.y), $0.z) > 1e-6)
                }
                && pose.mixedTreadPhase?.isFinite != false && pose.mixedHeadLift.isFinite && pose.mixedSawAngle.isFinite && pose.sawBank.isFinite
                && pose.feedAngle.isFinite && pose.shoveTravel.isFinite
                && pose.jetTravel.isFinite && pose.sleeveLock.isFinite && pose.sleeveLoad.isFinite && pose.sleeveSweep.isFinite
                && pose.drumAngles.values.allSatisfy(\.isFinite)
                && pose.mountSwivels.values.allSatisfy { $0.isFinite && abs($0) <= 0.41 }
                && (pose.mixedTailJoints.isEmpty || (!tailLinks.isEmpty && pose.mixedTailJoints.count == tailLinks.count + 1
                    && pose.mixedTailJoints.allSatisfy { $0.x.isFinite && $0.y.isFinite }))
        }

        static func point(_ values: [Double]) -> Point3? {
            guard values.count >= 3, values[0].isFinite, values[1].isFinite, values[2].isFinite else { return nil }
            return Point3(values[0], values[1], values[2])
        }

        init?(_ geometry: Geometry, pitch: Double, light: Point3, family: AssetFamily,
              referenceRadius: Double?, framePeriod: Double?, projectionCenter: Double?, canvas: [Double]?) {
            canCaptureWreck = switch family {
            case .hammer, .serpent, .warden, .sluice, .dockkeeper, .hive, .reaper: true
            case .hero, .mixedHero, .enemy: false
            }
            isBoss = family != .hero && family != .mixedHero && family != .enemy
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
            var builtFrames = allFrames.compactMap { source -> Frame? in
                guard source.vertices.count == vertexCount else { return nil }
                let vertices = source.vertices.compactMap(Self.point)
                guard vertices.count == vertexCount else { return nil }
                return Frame(vertices: vertices, sockets: source.sockets.compactMapValues(Self.point),
                             alpha: source.decalAlpha, radius: source.decalRadius)
            }
            guard builtFrames.count == allFrames.count else { return nil }
            socketNames = Set(builtFrames[0].sockets.keys)
            fanJets = geometry.decals.indices
                .filter { geometry.decals[$0].role == .turbinePlume && geometry.decals[$0].kind == .flame }
                .sorted { geometry.decals[$0].width > geometry.decals[$1].width }
            sleeves = geometry.sleeves ?? []
            for part in sleeves {
                guard part.vertices.lowerBound >= 0,part.vertices.upperBound <= vertexCount,
                      part.faces.lowerBound >= 0,part.faces.upperBound <= geometry.faces.count,
                      part.marks.lowerBound >= 0,part.marks.upperBound <= geometry.decals.count else { return nil }
            }
            isMixedHero = family == .mixedHero
            scale = geometry.scale
            screenSine = sin(pitch)
            screenCosine = cos(pitch)
            self.light = light
            self.referenceRadius = referenceRadius.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            self.framePeriod = framePeriod.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            usesGraphite = family == .hero || family == .mixedHero
            decalSeparator = (projectionCenter ?? 0) * sin(pitch)
            lineWidth = CGFloat(max(0.75, min(1.4, 0.5 + geometry.scale * 0.2)))
            let graphite = usesGraphite ? Graphite(geometry.materials) : nil
            materials = graphite?.ramps ?? geometry.materials.map { $0.map(Ink.init).map(\.color) }
            var groups = [Group](repeating: .upper, count: vertexCount)
            var builtFaces: [Face] = []
            let housing = geometry.components?["part_core"]
            var castings = Set<Int>()
            if let housing, let motors = housing.actuators {
                for (name, indices) in motors where name.hasPrefix("reactorFlank") || name.hasPrefix("reactorClamp")
                    || name.hasPrefix("reactorBallast") || name.hasPrefix("reactorSupport") {
                    for i in indices where housing.faces.indices.contains(i) { castings.insert(housing.faces[i]) }
                }
            }
            let impeller = Set((housing?.actuators?["reactorWheel"] ?? []).compactMap { index -> Int? in
                guard let housing, housing.faces.indices.contains(index) else { return nil }
                return housing.faces[index]
            })
            let lip = Set((housing?.actuators?.first { $0.key.hasPrefix("reactorSeat") }?.value ?? []).compactMap { index -> Int? in
                guard let housing, housing.faces.indices.contains(index) else { return nil }
                return housing.faces[index]
            })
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
                builtFaces.append(Face(indices: source.indices, group: source.group, material: source.material,
                                       contour: graphite?.contour(source.material) ?? Ink(source.contour).perimeter(boss: isBoss),
                                       crease: graphite?.fold ?? Ink(source.crease).color, edges: edges,
                                       beltCover: source.beltCover == true, impeller: impeller.contains(builtFaces.count),
                                       intakeRim: lip.contains(builtFaces.count) && edges.contains { $0.neighbor == -1 },
                                       castingRim: castings.contains(builtFaces.count)))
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
                let ink = graphite?.accent(source) ?? Ink(source.color)
                let glow: CGGradient?
                if source.kind == .glow || source.kind == .flame {
                    let stops: [CGFloat], alphas: [CGFloat]
                    if source.role == .reactorPlenum || source.role == .reactorCorona {
                        // These use a pair of projected radius vectors in the
                        // intake plane. A screen-space circle would shine
                        // straight through the armour on a side turn.
                        guard source.face >= 0, source.points.count == 3 else { return nil }
                        if source.role == .reactorPlenum {
                            stops = [0, 0.28, 0.45, 0.70, 0.90, 1]
                            alphas = [0.20, 0.96, 0.72, 0.30, 0.55, 1]
                        } else {
                            stops = [0, 0.18, 0.36, 0.54, 0.61, 0.69, 0.81, 1]
                            alphas = [0.18, 0.33, 0.14, 0.36, 0.64, 0.28, 0.07, 0]
                        }
                    } else {
                        stops = family == .hive ? [0, 0.25, 0.6, 1] : [0, 0.38, 1]
                        alphas = family == .hive ? [1, 0.55, 0.15, 0] : [1, 0.26, 0]
                    }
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
                builtDecals.append(Decal(data: source, color: ink.color, glow: glow, flame: flame))
                if source.face < 0, source.automaticDepth == true { automatic.append(index) }
                else if source.face == -2 { under.append(index) }
                else if source.face == -1 { foreground.append(index) }
                else { byFace[source.face].append(index) }
            }
            var helmet: [HelmetPart] = []
            if usesGraphite {
                let ports = builtFrames[0].sockets
                for item in geometry.decals where item.group == .head {
                    switch item.role {
                    case .radarCursor:
                        guard ports["radarLimitL"] != nil, ports["radarLimitR"] != nil else { return nil }
                        let lights = geometry.decals.filter { $0.face == item.face && $0.role == .shellLight }
                        helmet.append(.cursor(item.points + lights.flatMap(\.points)))
                    case .visorShutter:
                        let key = (item.phase ?? 0) > 0 ? "visorShutterTop" : "visorShutterBottom"
                        guard ports["headOptic"] != nil, ports[key] != nil else { return nil }
                        helmet.append(.shutter(item.points, socket: key))
                    case .hackerBlade:
                        guard let angle = item.phase, item.face >= 0 else { return nil }
                        let side = angle > 0 ? "R" : "L"
                        guard ports["hackerHinge" + side] != nil, ports["hackerWing" + side] != nil,
                              ports["hackerHinge" + side + "Axis"] != nil else { return nil }
                        // A receiver is a single prism. Its outside inlay names
                        // the cap. The adjacent sides give both rings of vertices.
                        let cap = Set(geometry.faces[item.face].indices)
                        var indices = Set(item.points)
                        for face in geometry.faces where face.group == .head && !cap.isDisjoint(with: face.indices) {
                            indices.formUnion(face.indices)
                        }
                        helmet.append(.receiver(indices.sorted(), pivot: "hackerHinge" + side,
                                                tip: "hackerWing" + side, angle: angle))
                    default: break
                    }
                }
            }
            helmetParts = helmet
            actuators = Actuator.prepare(geometry)
            faces = builtFaces
            decals = builtDecals
            rampInk = materials.map { $0.map(LiveDepthCanvas.rgba) }
            rimInk = builtFaces.map { LiveDepthCanvas.rgba($0.contour) }
            foldInk = builtFaces.map { LiveDepthCanvas.rgba($0.crease) }
            decalInk = builtDecals.map { LiveDepthCanvas.rgba($0.color) }
            beltRuns = builtDecals.compactMap { record in
                let strip = record.data
                return strip.role == .trackSeam && strip.points.count == 4 &&
                    strip.width > 0.001 && strip.phase != nil ? strip : nil
            }
            faceDecals = byFace
            floorDecals = under
            foregroundDecals = foreground
            automaticDecals = automatic
            vertexGroups = groups
            var movable: [String: Attachment] = [:]
            for (key, part) in geometry.components ?? [:] {
                let name = key.hasPrefix("tool_") ? "slot_" + String(key.dropFirst(5)) : key == "part_trim" ? "part_core" : key
                guard let vertices = part.vertices else { continue }
                guard vertices.allSatisfy(vertexIndex) else { return nil }
                // Keep an independent handle for the payload as well as
                // the complete arm used by the chassis/split animations.
                if key.hasPrefix("tool_") {
                    movable[key] = Attachment(vertices: vertices, sockets: part.sockets)
                }
                movable[name, default: Attachment()].vertices += vertices
                movable[name, default: Attachment()].sockets += part.sockets
            }
            attachments = movable
            mechanics = family == .mixedHero ? MechanicalGroups(geometry, rest: builtFrames[0]) : nil
            if let mechanics, socketNames.contains("trackL") {
                builtFrames = builtFrames.map(mechanics.guardTreads)
            }
            idle = builtFrames[0]
            fire = builtFrames[moveFrames.count - 1]
            walk = Array(builtFrames[1..<(moveFrames.count - 1)])
            weaponTracks = Dictionary(uniqueKeysWithValues: zip(tracks.map(\.slot), builtFrames.dropFirst(moveFrames.count)))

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
            rotors = partsByKey.filter { ($0.kind == .saw || $0.kind == .rotary) && $0.vertices != nil && $0.pivotSocket != nil && $0.axisSocket != nil }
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

            var reach = mechanics?.extendedReach ?? 0.0, low = 0.0, high = mechanics?.extendedHeight ?? 0.0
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
            let lean = min(1, max(0, pose.dashLean)) * 0.20 + pose.articulation.pitch
            let leanSine = sin(lean), leanCosine = cos(lean)
            let bank = pose.articulation.bank
            let bankSine = sin(bank), bankCosine = cos(bank)
            let articulated = pose.articulation != ChassisDynamics.Articulation()
            func upper(_ point: Point3) -> Point3 {
                if pose.armorLight.pitch != 0 { return pose.armorLight.recoil(torso.apply(point)) }
                guard lean != 0 || bank != 0 else { return torso.apply(point) }
                let d = point - waist
                let h = d.z * leanCosine - d.y * leanSine
                let leveled = Point3(d.x * bankCosine + h * bankSine,
                                     d.y * leanCosine + d.z * leanSine,
                                     h * bankCosine - d.x * bankSine)
                return torso.apply(waist + leveled)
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

            var movingSockets: [String: Point3] = [:]
            if !sleeves.isEmpty && (pose.sleeveLock < 1 || pose.sleeveLoad > 0) {
                for arm in sleeves {
                    let lock = arm.lock(pose.sleeveLock)
                    let scale = (1-lock)*3.2 + arm.stroke * pose.sleeveLoad
                    let yaw = arm.stroke > 0 ? pose.sleeveSweep * 0.5 * Double(arm.stage) : 0
                    guard scale != 0 || yaw != 0, let rest = idle.sockets[arm.anchor] else { continue }
                    let about = animatedSocket(arm.anchor,rest) + Point3(0,-4,0)
                    let s = sin(yaw), c = cos(yaw)
                    for i in arm.vertices {
                        var v = animatedVertex(i) + arm.axis * scale
                        if yaw != 0 {
                            let p = v - about
                            v = about + Point3(p.x*c-p.y*s,p.x*s+p.y*c,p.z)
                        }
                        world[i] = rotate(v,arm.lower ? .legs:.upper)
                    }
                }
            }
            let opticalPulse = max(0, min(1, pose.helmetSignal))
            driveMechanisms(pose: pose, optical: opticalPulse, vertex: animatedVertex, port: animatedSocket,
                            rotate: rotate, world: &world, moving: &movingSockets)
            for part in helmetParts {
                switch part {
                case .cursor(let indices):
                    guard pose.radarSweep != 0, let l = idle.sockets["radarLimitL"],
                          let r = idle.sockets["radarLimitR"] else { continue }
                    // Measure the rail again after stride interpolation. On a
                    // pitched head a fixed world-space vector leaves the glass.
                    let rail = animatedSocket("radarLimitR", r) - animatedSocket("radarLimitL", l)
                    let delta = rail * (0.5 * max(-1, min(1, pose.radarSweep)))
                    for i in indices { world[i] = rotate(animatedVertex(i) + delta, .head) }
                case .shutter(let indices, let key):
                    guard opticalPulse > 0, let rest = idle.sockets[key],
                          let center = idle.sockets["headOptic"] else { continue }
                    let guide = animatedSocket(key, rest) - animatedSocket("headOptic", center)
                    let delta = guide * (0.29 * opticalPulse)
                    for i in indices { world[i] = rotate(animatedVertex(i) + delta, .head) }
                    movingSockets[key] = rotate(animatedSocket(key, rest) + delta, .head)
                case .receiver(let indices, let pin, let tip, let angle):
                    guard opticalPulse > 0, let hinge = idle.sockets[pin], let rest = idle.sockets[tip] else { continue }
                    let pivot = animatedSocket(pin, hinge)
                    guard let end = idle.sockets[pin + "Axis"] else { continue }
                    let axis = animatedSocket(pin + "Axis", end) - pivot
                    guard axis != .zero else { continue }
                    let turn = LiveMeshPieceAnimation.Transform(center: pivot, offset: .zero, axis: axis,
                                                                angle: angle * opticalPulse)
                    for i in indices { world[i] = rotate(turn.apply(animatedVertex(i)), .head) }
                    movingSockets[tip] = rotate(turn.apply(animatedSocket(tip, rest)), .head)
                }
            }

            // Orient the solid links toward the projected trail. Rebuild the chain from the first
            // pin so the stretched ground projection cannot pull any hinge out of its socket.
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
                        if let rest = idle.sockets[key] { movingSockets[key] = transform.apply(animatedSocket(key, rest)) }
                    }
                    cursor += SIMD2(cos(direction), sin(direction)) * link.length
                }
            }
            // Work in the articulated forearm frame before aim and fitting.
            // Neither the magazine nor the tool on the wrist spins with it.
            if let mechanics, pose.feedAngle != 0 || pose.shoveTravel > 0 {
                for (side, arm) in mechanics.arms where !arm.feed.isEmpty || !arm.piston.isEmpty {
                    let elbow = "e" + side, wrist = "wr" + side
                    guard let a = idle.sockets[elbow], let b = idle.sockets[wrist] else { continue }
                    let pin = animatedSocket(elbow, a)
                    let axis = animatedSocket(wrist, b) - pin
                    if !arm.feed.isEmpty, pose.feedAngle != 0 {
                        let turn = LiveMeshPieceAnimation.Transform(center: pin, offset: .zero, axis: axis,
                                                                   angle: side == "R" ? pose.feedAngle : -pose.feedAngle)
                        for i in arm.feed {
                            world[i] = rotate(turn.apply(animatedVertex(i)), vertexGroups[i])
                        }
                    }
                    let pad = "shovePad" + side
                    if pose.shoveTravel > 0, !arm.piston.isEmpty, let tip = idle.sockets[pad] {
                        let slide = axis * (pose.shoveTravel / 9)
                        for i in arm.piston { world[i] = rotate(animatedVertex(i) + slide, vertexGroups[i]) }
                        movingSockets[pad] = rotate(animatedSocket(pad, tip) + slide, .upper)
                    }
                }
            }
            // Spin every independent axle, including a pair of discs. Muzzle
            // sockets and their attached lights follow the very same transform.
            for rotor in rotors where !pose.hiddenMountParts.contains(rotor.part) {
                let angle = (rotor.kind == .saw ? pose.mixedSawAngle : 0) + (pose.drumAngles[rotor.slot] ?? 0)
                guard angle != 0 || (rotor.kind == .saw && pose.sawBank != 0), let vertices = rotor.vertices, let pivotKey = rotor.pivotSocket, let axisKey = rotor.axisSocket,
                      let base = idle.sockets[pivotKey], let end = idle.sockets[axisKey] else { continue }
                let pivot = animatedSocket(pivotKey, base)
                let rotorAxis = animatedSocket(axisKey, end) - pivot
                guard rotorAxis != .zero else { continue }
                let spin = LiveMeshPieceAnimation.Transform(center: pivot, offset: .zero, axis: rotorAxis, angle: angle)
                if rotor.kind == .saw, pose.sawBank != 0 {
                    let bank = LiveMeshPieceAnimation.Transform(center: pivot, offset: .zero,
                                                                axis: Point3(0,1,0), angle: pose.sawBank)
                    for vertex in vertices {
                        world[vertex] = rotate(bank.apply(spin.apply(animatedVertex(vertex))), vertexGroups[vertex])
                    }
                    movingSockets[axisKey] = rotate(bank.apply(pivot + rotorAxis), .upper)
                    if let tip = idle.sockets["flightTooth"] {
                        movingSockets["flightTooth"] = rotate(bank.apply(spin.apply(tip)), .upper)
                    }
                } else {
                    for vertex in vertices { world[vertex] = rotate(spin.apply(animatedVertex(vertex)), vertexGroups[vertex]) }
                    if rotor.kind == .saw, let tip = idle.sockets["flightTooth"] {
                        movingSockets["flightTooth"] = rotate(spin.apply(tip), .upper)
                    }
                }
                if rotor.kind == .rotary {
                    let outlets = idle.sockets[rotor.slot + "Jet1"] == nil
                        ? [rotor.slot, rotor.slot + "Belt0", rotor.slot + "Belt1"]
                        : [rotor.slot, rotor.slot + "Jet1", rotor.slot + "Jet2"]
                    for key in outlets {
                        guard let rest = idle.sockets[key] else { continue }
                        movingSockets[key] = rotate(spin.apply(animatedSocket(key, rest)), Group.socket(key))
                    }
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
            } else if !fanJets.isEmpty {
                // In the monofan rig the intake, arms and every socket rise as
                // one object. Keep the two thrust cells tied to the floor while
                // the whole vehicle bobs above it, including a reverse dash.
                // A tool firing up may brighten the exhaust. Only a change
                // of thrust can lift the chassis or displace its shoulder pins.
                let thrust = min(1,max(0,pose.driveBoost,pose.dashLean))
                let load = min(1,max(thrust,pose.reactor.open*0.52))
                let ignition = pose.rig?.drive.ignition ?? pose.exchange?.ignition ?? 1
                bob = (3.24 + 0.72*thrust)*ignition
                for index in fanJets {
                    let points = decals[index].data.points
                    let lip = world[points[0]]
                    let ray = world[points[1]] - lip
                    guard ray.z < -0.5 else { continue }
                    let beat = 0.5 + 0.5*sin(pose.reactor.wheel*7+0.91)
                    let lift = lip.z+bob+pose.jetTravel
                    let pressure = (0.92+0.05*beat+0.03*load)*ignition
                    let core = index == fanJets.first ? 1 : 0.76+0.09*load+0.045*beat
                    let extent = max(0.1,lift-0.16)*pressure*core
                    world[points[1]] = lip+ray*min(2.44,extent/(-ray.z*0.65))
                }
            } else {
                bob = pose.hiveMotion.map { 2 * sin($0.time * 1.4) } ?? 0
            }
            if let hive = pose.hiveMotion {
                for index in hiveEngines {
                    let source = decals[index].data
                    world[source.points[1]].z -= 2 * sin(hive.time * 25 + (source.phase ?? 0))
                }
            }
            if let mechanics, !mechanics.auxiliaries.isEmpty {
                for links in mechanics.auxiliaries.values {
                    for link in links where link.shift != .zero {
                        let shift = torso.apply(link.shift)
                        for i in link.vertices { world[i] += shift }
                        for end in link.sleeve { world[end.index] += torso.apply(end.delta) }
                        for key in link.sockets + [link.pivot] {
                            if let rest = idle.sockets[key] {
                                movingSockets[key] = rotate(animatedSocket(key, rest),.upper) + shift
                            }
                        }
                    }
                }
            }
            if bob != 0 { for index in world.indices { world[index].z += bob } }
            let pieces = pose.pieceAnimation.map { animatePieces($0, bob: bob, rotate: rotate, world: &world) }
            // Apply after articulated motion, before depth sorting. The
            // inverse projection preserves the authored assembly path for
            // every heading, including the moving muzzle and rotating saw.
            var portTransforms: [String: LiveMeshPieceAnimation.Transform] = [:]
            // The elbow and shoulder shoe stay planted. Rotate just the
            // forearm/tool or the shoulder payload, including every port and
            // the already-spinning drum. Apply the same turn to all lights.
            if !pose.mountSwivels.isEmpty, let mechanics, !pose.isFitting, pieces == nil,
               pose.attachmentOffsets.isEmpty, pose.attachmentRotations.isEmpty {
                for (slot, angle) in pose.mountSwivels where abs(angle) > 0.001 {
                    let wrist = slot == "armL" || slot == "armR"
                    let side = String(slot.suffix(1))
                    let socket = wrist ? "e" + side : "socket_" + slot
                    guard let rest = idle.sockets[socket] else { continue }
                    let joint = rotate(animatedSocket(socket, rest), Group.socket(socket))
                    let turn = LiveMeshPieceAnimation.Transform(center: joint, offset: .zero, axis: Point3(0,0,1), angle: angle)
                    if wrist, let limb = mechanics.arms[side] {
                        for i in limb.lower { world[i] = turn.apply(world[i]) }
                        for key in limb.lowerSockets { portTransforms[key] = turn }
                    } else if !wrist, let payload = attachments["slot_" + slot] {
                        for i in payload.vertices { world[i] = turn.apply(world[i]) }
                        for key in payload.sockets where key != socket { portTransforms[key] = turn }
                    }
                }
            }
            if !pose.attachmentOffsets.isEmpty || !pose.attachmentRotations.isEmpty {
                // A bolted-on rack shares the parent pivot during a phase
                // split, but uses its own pivot when it is being fitted.
                var moving = attachments
                // The gun follows the full phase split but stays bolted to
                // its bracket while the neighbouring service pack changes.
                if pose.assemblyStroke?.target == .module(.back) { moving.removeValue(forKey:"slot_back") }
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
            func port(_ name: String, _ rest: Point3) -> Point3 {
                let anchor = movingSockets[name] ?? rotate(animatedSocket(name, rest), Group.socket(name))
                return (portTransforms[name]?.apply(anchor) ?? anchor) + Point3(0, 0, bob)
            }
            let sockets: [String: CGPoint]
            if pieces != nil { sockets = [:] }
            else if let mechanics, pose.assemblyStroke?.isMoving == true || !pose.portStrokes.isEmpty {
                let stroke = pose.assemblyStroke ?? .showcase(0)
                var ports = Dictionary(uniqueKeysWithValues: idle.sockets.map { ($0.key, port($0.key, $0.value)) })
                if case .tool(let slot) = stroke.target {
                    let name = slot.rawValue
                    let seat = "socket_" + name
                    if let mount = idle.sockets[seat] {
                        let fixed = rotate(animatedSocket(seat, mount), Group.socket(seat))
                        // Wrists leave their collars on the hand. A shoulder
                        // saddle carries its own shoe. Provide both true ends.
                        ports["docking_" + name] = portTransforms[name]?.apply(fixed) ?? fixed
                        if slot != .armL && slot != .armR { ports["fixed_" + name] = fixed }
                    }
                }
                let zero = upper(.zero)
                mechanics.apply(stroke, lateral: upper(Point3(1,0,0)) - zero, forward: upper(Point3(0,1,0)) - zero,
                                lower: legs.apply(Point3(1,0,0)),
                                helmet: Rotation(pose.headHeading).apply(Point3(1,0,0)),
                                receivingPitch: pose.receivingArmPitch, exchange: pose.rig?.drive ?? pose.exchange,
                                portStrokes: pose.portStrokes,
                                world: &world, ports: &ports)
                if let move = pose.fieldMove, pose.fieldStrength > 0 {
                    mechanics.deploy(move, strength: pose.fieldStrength, lateral: upper(Point3(1,0,0)) - zero,
                                     forward: upper(Point3(0,1,0)) - zero, world: &world, ports: &ports)
                }
                sockets = ports.mapValues(screen)
            } else if let mechanics, articulated || (pose.fieldMove != nil && pose.fieldStrength > 0) || !pose.auxiliaryGuns.isEmpty {
                var ports = Dictionary(uniqueKeysWithValues: idle.sockets.map { ($0.key, port($0.key, $0.value)) })
                let zero = upper(.zero)
                if articulated {
                    mechanics.swing(pose.articulation, lateral: upper(Point3(1,0,0)) - zero, world: &world, ports: &ports)
                }
                if let move = pose.fieldMove, pose.fieldStrength > 0 {
                    mechanics.deploy(move, strength: pose.fieldStrength, lateral: upper(Point3(1,0,0)) - zero,
                                     forward: upper(Point3(0,1,0)) - zero, world: &world, ports: &ports)
                }
                if !pose.auxiliaryGuns.isEmpty {
                    for links in mechanics.auxiliaries.values {
                        for link in links {
                            guard let gun = pose.auxiliaryGuns.first(where: { $0.index == link.id }) else { continue }
                            // The twin on MK-V shares a slide with its neighbour.
                            let secondary = link.id < 2 ? pose.auxiliaryGuns.first { $0.index == link.id + 4 }?.fire : nil
                            let kick = max(gun.fire, secondary ?? 0)
                            let fan = pose.fieldMove == .carousel ? pose.fieldStrength : 0
                            let aim = gun.heading
                            let outward = link.id.isMultiple(of: 2) ? -1.0 : 1.0
                            let stop = link.besideRack ? -0.035 : -0.52
                            let yaw = outward * min(0.52, max(stop, outward * aim)) * (1 - 0.72 * fan)
                            link.turn(link.forearm, at: 1, by: yaw * 0.34, world: &world, ports: &ports)
                            link.turn(link.receiver, at: 2, by: yaw * 0.66,
                                      recoil: 0.73 * kick * kick, world: &world, ports: &ports)
                        }
                    }
                }
                sockets = ports.mapValues(screen)
            } else {
                sockets = Dictionary(uniqueKeysWithValues: idle.sockets.map { ($0.key, screen(port($0.key, $0.value))) })
            }
            if !beltRuns.isEmpty {
                // Both edge pairs live on the same carrier as the track.
                // Sample after articulation so the seams stay on the belt
                // throughout a drive change, landing or assembly spread.
                let turns = pose.mixedTreadPhase ?? pose.stridePhase * stride
                let phase = turns - floor(turns)
                for section in beltRuns {
                    let at = (section.phase ?? 0) - phase
                    let lo = max(0, min(1, (at - 0.087) / section.width))
                    let hi = max(0, min(1, (at + 0.087) / section.width))
                    let v = section.points
                    let a = world[v[0]], b = world[v[1]]
                    let da = world[v[3]] - a, db = world[v[2]] - b
                    world[v[0]] = a + da * lo
                    world[v[1]] = b + db * lo
                    world[v[2]] = b + db * hi
                    world[v[3]] = a + da * hi
                }
            }
            let drawing = world.map(screen)

            var hiddenFaces = Set<Int>(), hiddenDecals = Set<Int>()
            for key in pose.hiddenMountParts {
                guard let part = mountParts[key] else { continue }
                hiddenFaces.formUnion(part.faces)
                hiddenDecals.formUnion(part.decals)
            }
            // Only allocate the casting mask during the short mesh handoff.
            // Edges lead the graphite fill. Use physical components so a
            // duplicate on the other shoulder never dims with this mount.
            var casting: [Double]?
            if pose.fittingMaterial < 1, let key = pose.fittingPart, let lanes = mechanics?.halves[key] {
                var values = Array(repeating: 1.0, count: faces.count)
                for (face, delay) in lanes.casts {
                    values[face] = max(0, min(1, (pose.fittingMaterial - delay) / 0.49))
                }
                casting = values
                if pose.fittingMaterial < 0.45 { hiddenDecals.formUnion(lanes.decals) }
            }
            if !pose.portMaterials.isEmpty, let mechanics {
                var values = casting ?? Array(repeating: 1.0, count: faces.count)
                for (key, amount) in pose.portMaterials {
                    guard let lanes = mechanics.halves[key] else { continue }
                    for (face, delay) in lanes.casts {
                        values[face] = max(0, min(1, (amount - delay) / 0.49))
                    }
                    if amount < 0.45 { hiddenDecals.formUnion(lanes.decals) }
                }
                casting = values
            }
            var contact: [Double]?
            if let rig = pose.rig, let mechanics {
                var deposit = casting ?? Array(repeating:1.0,count:faces.count)
                var flash = Array(repeating:0.0,count:faces.count)
                mechanics.assemble(rig, faces:&deposit, light:&flash, hidden:&hiddenDecals)
                casting=deposit
                contact=flash
            } else if let exchange = pose.exchange, exchange.presence < 1, let mechanics {
                var deposit = casting ?? Array(repeating:1.0,count:faces.count)
                var flash = Array(repeating:0.0,count:faces.count)
                mechanics.sequence(exchange,faces:&deposit,light:&flash)
                casting=deposit
                contact=flash
            }
            if !sleeves.isEmpty && (pose.sleeveLock < 1 || pose.sleeveLoad > 0) {
                var deposit = casting ?? Array(repeating:1.0,count:faces.count)
                var flash = contact ?? Array(repeating:0.0,count:faces.count)
                for arm in sleeves {
                    let lock = arm.lock(pose.sleeveLock)
                    let shine = arm.stage == 0 ? 0 : 0.82 * pose.sleeveLoad
                    for i in arm.faces {
                        deposit[i] = min(deposit[i],lock)
                        flash[i] = max(flash[i],shine,1-abs(lock-0.8)*5)
                    }
                    if lock < 0.62 { hiddenDecals.formUnion(arm.marks) }
                }
                casting = deposit
                contact = flash
            }
            let primaryPulse = pose.assemblyStroke?.lightFront ?? 0
            if let mechanics, (primaryPulse > 0 && primaryPulse < 1) || !pose.portStrokes.isEmpty {
                var pulses = contact ?? Array(repeating: 0.0, count: faces.count)
                for (key, group) in mechanics.halves {
                    guard let stroke = pose.portStrokes[key] ?? pose.assemblyStroke,
                          stroke.opens(key), stroke.lightFront > 0, stroke.lightFront < 1 else { continue }
                    for (face, delay) in group.casts {
                        let distance = abs(stroke.lightFront * 0.86 - 0.175 - delay)
                        pulses[face] = max(pulses[face], 1-distance / 0.175)
                    }
                }
                contact = pulses
            }
            var visible: [Int] = []
            visible.reserveCapacity(faces.count / 2)
            // The broad chest face sorts by its midpoint, 5–6 units above
            // the flush receiver. Correct that height difference only while
            // looking at the front. The actual projection stays at the belt.
            let beltDepth = screenSine * 6 * min(1, max(0, -sin(pose.torsoHeading) * 2))
            let projected = faces.enumerated().map { index, face -> ProjectedFrame.Face in
                var nx = 0.0, ny = 0.0, nz = 0.0, depth = 0.0
                for (offset, start) in face.indices.enumerated() {
                    let end = face.indices[(offset + 1) % face.indices.count]
                    let v = world[start], w = world[end]
                    nx += (v.y - w.y) * (v.z + w.z)
                    ny += (v.z - w.z) * (v.x + w.x)
                    nz += (v.x - w.x) * (v.y + w.y)
                    depth += -v.y * screenCosine + v.z * screenSine
                }
                let magnitude = sqrt(nx * nx + ny * ny + nz * nz)
                let normal = magnitude > 1e-6 ? Point3(nx, ny, nz) / magnitude : Point3.zero
                let facing = -normal.y * screenCosine + normal.z * screenSine
                let deposit = casting?[index] ?? 1
                let opacity = pieces?.faceOpacity[index] ?? (deposit * deposit)
                let scytheIsVisible = scytheMask == 0 || (face.group.scytheBit & scytheMask) == 0
                let visibleFace = facing > 0.0005 && opacity >= 0.004 && scytheIsVisible && !hiddenFaces.contains(index)
                    && (recoil > 0.05 || !ventFaces.contains(index))
                if visibleFace { visible.append(index) }
                let lit = normal.x * light.x + normal.y * light.y + normal.z * light.z
                // A soft skylight separates upper bevels as the rig turns.
                let sky = usesGraphite ? max(0, normal.z) * 0.15 : 0
                // A red deck has to remain distinct from the darker side of
                // the same plate even when both face the key light.
                // A narrow reflection travels over the chamfers as they
                // turn. Horizontal plates keep the darker graphite finish.
                let daylight: Double
                if usesGraphite {
                    let reflection = max(0,-0.36*normal.x-0.64*normal.y+0.677*normal.z)
                    let fourth = reflection*reflection*reflection*reflection
                    let glint = fourth*fourth
                    daylight = lit*0.89 + sky + 0.19*glint*glint
                } else {
                    daylight = isBoss ? lit : 0.63*lit + 0.53*max(0,normal.z)
                }
                let shade = Int((max(0, min(1, daylight)) * 15).rounded())
                let area = magnitude * 0.5 * facing * scale * scale
                let sortDepth = depth / Double(face.indices.count) + (face.beltCover ? beltDepth : 0)
                // Fade the finest bevels first. A continuous weight avoids a
                // flickering cutoff as a circular end cap turns edge-on.
                let pixels = max(0, area)
                let edge = usesGraphite
                    ? 0.11 + 0.29 * min(1, pixels / 1.8) + 0.60 * min(1, pixels / 16)
                    : (isBoss ? 0.50 + 0.50 * min(1, pixels / 12) : 0.75 + 0.25 * min(1, pixels / 3))
                // Temporarily lift the fine bevels while casting. Ease
                // back to the area-based line weight before metal locks.
                let outline = deposit < 1 ? max(edge, 0.81 * min(1, (1-deposit)*5)) : edge
                let ink = deposit < 1 ? min(1, deposit * 2.3) : 1
                return ProjectedFrame.Face(normal: normal, visible: visibleFace, depth: sortDepth,
                                           shade: shade, edgeAlpha: outline * ink, opacity: opacity,
                                           casting: deposit < 1, contact: contact?[index] ?? 0)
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
                case .reactorGlass:
                    alpha *= 0.78 + 0.22 * pose.reactor.output
                case .reactorLip:
                    alpha *= 0.64 + 0.36 * pose.reactor.output
                case .reactorMetal, .trackSeam: break
                case .turbinePlume:
                    alpha *= pose.rig?.drive.ignition ?? pose.exchange?.ignition ?? 1
                    // The nozzle has a pressure wave, synchronised with
                    // the physical impeller rather than a random flicker.
                    let wave = 0.5+0.5*sin(pose.reactor.wheel*7+0.91)
                    let thrust = min(1,max(0,pose.driveBoost,pose.dashLean,pose.reactor.open*0.52))
                    alpha *= 0.82+0.10*wave+0.08*thrust
                    radius *= 0.91+0.07*wave+0.16*thrust
                case .reactorEdge:
                    // The bevel on each blade catches a fixed key light.
                    guard decal.data.points.count >= 2 else { alpha = 0; break }
                    let a = world[decal.data.points[0]], b = world[decal.data.points[1]]
                    let ray = b - a
                    let glint = min(1, max(0, 0.5 + 0.27 * ray.z - 0.14 * ray.x))
                    alpha *= 0.28 + 0.57 * glint + 0.14 * pose.reactor.output
                case .reactorPlenum, .reactorCorona:
                    let face = projected[decal.data.face]
                    let facing = -face.normal.y * screenCosine + face.normal.z * screenSine
                    let t = min(1, max(0, (facing - 0.05) / 0.49))
                    let intensity = decal.data.role == .reactorPlenum
                        ? 0.17 + 0.19 * pose.reactor.output : 0.08 + 0.22 * pose.reactor.output
                    alpha *= face.visible ? intensity * t * t * (3 - 2 * t) : 0
                case .shellLight, .visorLight, .reactorGlow:
                    if decal.data.role == .reactorGlow {
                        alpha = 0.71 + 0.28 * pose.reactor.output
                        radius *= 0.92 + 0.32 * pose.reactor.output
                    }
                    if decal.data.role == .visorLight { alpha = 0.79 * opticalPulse }
                    // The emitting strip is flush with the shell. At grazing
                    // angles a full-width additive stroke bleeds over its edge.
                    guard projected.indices.contains(decal.data.face) else {
                        return ProjectedFrame.Accent(alpha: 0, radius: 0)
                    }
                    let n = projected[decal.data.face].normal
                    let facing = max(0, min(1, (-n.y * screenCosine + n.z * screenSine) / 0.62))
                    alpha *= facing * facing * (3 - 2 * facing)
                    radius *= 0.68 + 0.32 * facing
                    let boost = decal.data.role == .reactorGlow ? 0 : max(0, min(1, pose.driveBoost))
                    alpha = min(1, alpha * (1 + boost * 0.6))
                    radius *= 1 + boost * 0.25
                    if decal.data.group == .head && decal.data.role == .shellLight && opticalPulse > 0 {
                        // Give the red lens its own light during the beam.
                        alpha *= idle.sockets["eyeL"] == nil ? 1 + 1.1 * opticalPulse : 1 - 0.87 * opticalPulse
                        radius *= 1 + 0.38 * opticalPulse
                    }
                case .visorFlash: alpha = opticalPulse
                case .radarCursor, .visorShutter, .hackerBlade: break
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
                if let casting, decal.data.face >= 0 {
                    alpha *= casting[decal.data.face]
                } else if let rig = pose.rig {
                    if decal.data.group == .legs { alpha *= rig.drive.reveal(4) }
                    if decal.data.group == .head { alpha *= rig.material("part_head") }
                } else if let exchange = pose.exchange {
                    if exchange.part == .legs && decal.data.group == .legs { alpha *= exchange.reveal(4) }
                    if exchange.part == .head && decal.data.group == .head { alpha *= exchange.reveal(3) }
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
            // Fitted brackets and the original hull intersect at a real
            // socket. Preserve the visibility of both sides of that joint.
            let masked = pose.blueprint || socketNames.contains("officerStem")
            let depths = masked ? world.map { (-$0.y * screenCosine + $0.z * screenSine) * scale } : nil
            return ProjectedFrame(mesh: self, vertices: drawing, depths: depths, faces: projected, visible: visible,
                                  accents: accents, automaticUnder: under, automaticOver: over,
                                  signal: signal, hoistSignal: hoistSignal, baySignals: baySignals, barTint: barTint,
                                  sockets: sockets, armorLight: pose.armorLight)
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

    /// One finish for the whole fitted rig. Keep the artist's shadow mask
    /// (bearings and recesses), never a donor part's hue. Resolve it once
    /// when a mesh is built, before walking, aiming or swapping attachments.
    private struct Graphite {
        private let plate = Ink("#f4f9ff").color
        private let joint = Ink("#92acc5").color
        let fold = Ink("#b9cddd").color
        let ramps: [[CGColor]]
        private let shadow: [Bool]

        init(_ source: [[String]]) {
            let paint = [
                "#07101d", "#0a1422", "#101a29", "#142030",
                "#1a2636", "#202c3e", "#263447", "#2a394d",
                "#303e51", "#344457", "#3a485a", "#404f62",
                "#475569", "#4e5e72", "#58677d", "#65768c"
            ].map { Ink($0).color }
            // All surfaces index the same paint. A lowered exposure keeps a
            // socket legible even when the adjoining module faces the light.
            let bearing = paint.indices.map { paint[max(0, $0 - 4)] }
            let cavity = paint.indices.map { paint[max(0, $0 - 8)] }
            let trim = paint.indices.map { paint[min(15, $0 + 1)] }
            let optic = Array(repeating: Ink("#b8f4ff").color, count: 16)
            var shaded = [Bool]()
            ramps = source.map { ramp in
                let tone = Ink(ramp[7])
                let light = tone.red * 0.21 + tone.green * 0.72 + tone.blue * 0.07
                shaded.append(light < 0.17)
                if ramp[0] == ramp[15], max(tone.red, tone.green, tone.blue) > 0.85 { return optic }
                if light < 0.09 { return cavity }
                if light < 0.17 { return bearing }
                return light > 0.40 ? trim : paint
            }
            shadow = shaded
        }

        func contour(_ material: Int) -> CGColor {
            shadow[material] ? joint : plate
        }

        func accent(_ item: Geometry.Decal) -> Ink {
            switch item.kind {
            case .armorPanel, .flame:
                return Ink(item.color)
            case .inlay:
                // The aperture and the lit lens are polygons on the same
                // moving face. Keep their authored dark / cold-white contrast.
                switch item.role {
                case .reactorGlass, .reactorLip, .reactorMetal, .reactorEdge: return Ink(item.color)
                default: if item.group == .head { return Ink(item.color) }
                }
                return Ink(Ink(item.color).green < 0.45 ? "#141e29" : "#64778a")
            case .line, .ring, .glow:
                // Preserve ignition flashes and jets. The visor and reactor
                // remain the two brightest landmarks in a resting pose.
                if item.alpha == 0 || item.role == .reactorPlenum || item.role == .reactorCorona { return Ink(item.color) }
                if item.group == .head { return Ink("#9beaff") }
                if item.role == .reactorGlow { return Ink(item.color) }
                if item.role == .shellLight { return Ink("#88e2ff") }
                return Ink("#5e92ab")
            }
        }
    }

    struct Ink {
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

        var color: CGColor { CGColor(red: red, green: green, blue: blue, alpha: alpha) }

        /// Preserve the sector hue. Only lift the darker outer ink. The horde
        /// can change from an atlas to a live pose, so keep its lift small.
        func perimeter(boss: Bool) -> CGColor {
            let light = red * 0.21 + green * 0.72 + blue * 0.07
            let exposure = max(0, min(1, (0.77 - light) / 0.45))
            let lift = exposure * (boss ? 0.39 : 0.10)
            func edge(_ channel: CGFloat) -> CGFloat { channel + (1 - channel) * lift }
            return CGColor(red: edge(red), green: edge(green), blue: edge(blue), alpha: alpha)
        }
    }

    struct ProjectedFrame: Sendable {
        struct Face: Sendable {
            let normal: Point3
            let visible: Bool
            let depth: Double
            let shade: Int
            let edgeAlpha: Double
            let opacity: Double
            let casting: Bool
            var contact: Double = 0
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
        let armorLight: ArmorLight

        struct BlueprintLine {
            let outer: CGFloat
            let crease: CGFloat
            let opacity: CGFloat
            let creaseOpacity: CGFloat
        }

        // Thin high-contrast folds survive downsampling better than two
        // broad semi-transparent rims meeting over a dark socket. Assembly
        // highlights change the silhouette for the instant of contact only.
        func lineStyle(at index: Int) -> BlueprintLine {
            let face = faces[index]
            let weight = CGFloat(face.edgeAlpha * (face.casting ? 1 : face.opacity))
            if !mesh.usesGraphite {
                // A quiet internal fold, one clean silhouette. Keep outlines
                // crisp on moving bosses without a blur pass over the scene.
                let rim: CGFloat = mesh.isBoss ? 1.13 : 0.90
                let fold: CGFloat = mesh.isBoss ? 0.58 : 0.55
                return BlueprintLine(outer: mesh.lineWidth * (0.60 + (rim - 0.60) * weight),
                                     crease: mesh.lineWidth * fold,
                                     opacity: weight, creaseOpacity: weight * (mesh.isBoss ? 0.72 : 0.85))
            }
            let graphite = depths != nil && mesh.usesGraphite
            let helmet = graphite && mesh.faces[index].group == .head
            if graphite && mesh.faces[index].impeller {
                // One fine leading bevel reads at speed. Highlighting each
                // short trailing edge equally makes the swept blades merge.
                return BlueprintLine(outer: mesh.lineWidth * 0.30, crease: mesh.lineWidth * 0.21,
                                     opacity: weight * 0.43, creaseOpacity: weight * 0.19)
            }
            if graphite && mesh.faces[index].castingRim {
                // Bevels can face directly away from the key light. Preserve
                // the perimeter but keep internal creases finer than the shell.
                return BlueprintLine(outer:mesh.lineWidth * 0.82, crease:mesh.lineWidth * 0.38,
                                     opacity:max(weight * 0.89, CGFloat(face.opacity) * 0.79),
                                     creaseOpacity:0.66 * weight)
            }
            if graphite && mesh.faces[index].intakeRim {
                // Keep a single continuous lip inside the dark aperture.
                // Keep its outside readable when an individual bevel is subpixel.
                let rimOpacity = max(weight, CGFloat(face.opacity) * 0.88)
                return BlueprintLine(outer: mesh.lineWidth * (0.85 + 0.15 * weight), crease: mesh.lineWidth * 0.32,
                                     opacity: rimOpacity, creaseOpacity: 0.35 * weight)
            }
            let opacity = helmet && !face.casting ? max(weight, 0.66 * CGFloat(face.opacity)) : weight
            // Keep a structural edge on the smallest playable carriers,
            // without thickening the internal folds or the turbine blades.
            let outer = graphite ? 0.56 + (helmet ? 0.41 : 0.51) * weight : 1.01 + 0.34 * weight
            let crease = graphite ? 0.29 + (helmet ? 0.14 : 0.17) * weight : 0.86
            let pulse = CGFloat(face.contact) * (graphite ? 0.34 : 0.58)
            return BlueprintLine(outer: mesh.lineWidth * (depths == nil ? 1 : outer + pulse),
                                 crease: mesh.lineWidth * (depths == nil ? 1 : crease),
                                 opacity: opacity,
                                 creaseOpacity: weight * (graphite ? 0.80 : 0.68))
        }

        // A 45-degree bevel is a structural crease on a helmet, but usually
        // just one side of a wheel or bearing on the rest of the model.
        static func drawsCrease(lengthSquared: Double, cosine: Double, helmet: Bool) -> Bool {
            if lengthSquared >= 64 { return cosine <= 0.988 }
            if helmet { return lengthSquared >= 4 && cosine <= 0.935 }
            return lengthSquared >= 5 && cosine <= 0.62
        }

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

        /// Pointwise visibility replaces polygon subtraction in the live
        /// renderer. The reference path remains available for individual
        /// detached boss shards and for comparing model samples.
        func paintFacets(_ bytes: UnsafeMutableRawPointer, width: Int, height: Int, bounds: CGRect) -> Bool {
            typealias Canvas = LiveDepthCanvas
            typealias P = Canvas.Point
            guard width > 0, height > 0, width <= 2048, height <= 2048,
                  bounds.width > 0, bounds.height > 0 else { return false }
            let count = width*height
            let row = Float(width)/Float(bounds.width)
            let column = Float(height)/Float(bounds.height)
            let density = min(row,column)
            var screen = [P]()
            screen.reserveCapacity(vertices.count)
            for i in vertices.indices {
                let x = Float(vertices[i].x-bounds.minX)*row - 0.5
                let y = Float(vertices[i].y-bounds.minY)*column - 0.5
                let z = Float(depths?[i] ?? 0)
                guard abs(x)<1.0e6, abs(y)<1.0e6, abs(z)<1.0e6 else { return false }
                screen.append(P(x,y,z))
            }
            let pixel = UnsafeMutableBufferPointer(start:bytes.bindMemory(to:Canvas.Pixel.self,capacity:count),
                                                   count:count)
            pixel.initialize(repeating:.zero)
            // The compact enemy rigs carry a painter-sorted face list, with no
            // per-vertex depth. They never need an ownership plane.
            let owners = depths == nil ? 0 : count
            withUnsafeTemporaryAllocation(of:Canvas.Sample.self,capacity:owners) { plane in
                plane.initialize(repeating:Canvas.Sample())
                let canvas = Canvas(pixels:pixel,plane:plane,width:width,height:height,
                                    density:density,points:screen,sortedOnly:depths == nil)
                renderFacets(on:canvas)
            }
            return true
        }

        private func renderFacets(on canvas: LiveDepthCanvas) {
            typealias Canvas = LiveDepthCanvas
            typealias RGBA = Canvas.RGBA
            typealias P = Canvas.Point
            let palette = colors
            let illuminated = armorLight.power > 0.001
            let rgb = armorLight.tint
            let bounce = RGBA(Float(rgb.x),Float(rgb.y),Float(rgb.z),0)
            let white = RGBA(255,255,255,0)
            let graphite = depths != nil && mesh.usesGraphite
            let points = canvas.points
            func decal(_ id: Int) {
                let marker = mesh.decals[id], d = marker.data
                let light = accents[id]
                let amount = Float(light.alpha)
                guard amount > 0.001 else { return }
                let p = points[d.points[0]]
                let ink = mesh.decalInk[id]
                let size = Float(light.radius) * canvas.density
                switch d.kind {
                case .inlay,.armorPanel:
                    if d.kind == .armorPanel && d.group == .head { return }
                    let color = d.material.map { mesh.rampInk[$0][faces[d.face].shade] } ?? ink
                    canvas.fill(d.points, face:d.face, ink:color, opacity:amount, overlay:true)
                case .line,.ring:
                    let tint = d.role == .hiveBayBar ? palette.bar.map(Canvas.rgba) ?? ink : ink
                    let weight = Float(d.width) * (d.role == .shellLight ? 0.92 : 1.3)
                    for i in 1..<d.points.count {
                        canvas.line(points[d.points[i-1]],points[d.points[i]],face:d.face,ink:tint,
                                    diameter:weight,opacity:amount,add:true)
                    }
                case .glow:
                    guard size > 0 else { return }
                    if d.role == .reactorPlenum || d.role == .reactorCorona {
                        canvas.glow(p,x:points[d.points[1]]-p,y:points[d.points[2]]-p,face:d.face,
                                    ink:ink,opacity:amount,kind:d.role == .reactorPlenum ? .plenum : .corona,
                                    clip:d.role == .reactorPlenum)
                    } else {
                        let masked = graphite && (d.role == .shellLight || d.role == .visorLight)
                        canvas.glow(p,x:P(size,0,0),y:P(0,size,0),face:d.face,ink:ink,opacity:amount,
                                    kind:mesh.isBoss ? .hull : .bulb,clip:masked)
                    }
                case .flame:
                    let mono = d.role == .turbinePlume
                    let phase = mono ? Float(max(-0.09,min(0.09,(light.radius/d.width-0.96)*0.66))) : 0
                    canvas.exhaust(p,points[d.points[1]],radius:size,color:ink,opacity:amount,tapered:mono,
                                   jacket:mono && id == mesh.fanJets.first,phase:phase)
                }
            }
            for i in mesh.floorDecals { decal(i) }
            for i in automaticUnder { decal(i) }
            for index in visible {
                let part = mesh.faces[index], face = faces[index]
                let override: CGColor?
                if index == signal?.face { override = palette.signal }
                else if index == hoistSignal?.face { override = palette.hoist }
                else { override = palette.bays[index] }
                var color = override.map(Canvas.rgba) ?? mesh.rampInk[part.material][face.shade]
                let amount = illuminated ? Float(armorLight.exposure(on:face.normal)) : 0
                // Reflect a local source on the facets facing it, preserving
                // the premultiplied alpha, dark outline and emissive inlays.
                if illuminated { color += (white-color)*bounce*amount }
                canvas.fill(part.indices,face:index,ink:color,opacity:Float(face.opacity))
                for i in mesh.faceDecals[index] where mesh.decals[i].data.kind == .armorPanel { decal(i) }
                let style = lineStyle(at:index)
                let highlight = face.contact > 0.2 ? RGBA(209,250,255,1) : override.map(Canvas.rgba)
                var rim = highlight ?? mesh.rimInk[index]
                var seam = highlight ?? (depths != nil && !graphite ? mesh.rimInk[index] : mesh.foldInk[index])
                if illuminated {
                    rim += (white-rim)*bounce*amount
                    seam += (white-seam)*bounce*(amount*0.68)
                }
                if part.edges.isEmpty {
                    var previous = part.indices[part.indices.count-1]
                    for current in part.indices {
                        canvas.line(points[previous],points[current],face:index,ink:rim,
                                    diameter:Float(style.outer),opacity:Float(style.opacity))
                        previous=current
                    }
                } else {
                    for edge in part.edges {
                        if !edge.fixedFold && (edge.neighbor < 0 || !faces[edge.neighbor].visible) {
                            canvas.line(points[edge.start],points[edge.end],face:index,ink:rim,
                                        diameter:Float(style.outer),opacity:Float(style.opacity))
                            continue
                        }
                        if edge.contourOnly { continue }
                        if !edge.fixedFold {
                            guard edge.neighbor>=0 else { continue }
                            let next = faces[edge.neighbor]
                            guard next.visible,face.depth > next.depth || (face.depth == next.depth && index >= edge.neighbor) else { continue }
                            let a=face.normal,b=next.normal
                            let cosine = a.x*b.x+a.y*b.y+a.z*b.z
                            if let depths {
                                let p=vertices[edge.start],q=vertices[edge.end]
                                let dx=p.x-q.x,dy=p.y-q.y,dz=depths[edge.start]-depths[edge.end]
                                let diagonal = dx*dx+dy*dy+dz*dz
                                guard Self.drawsCrease(lengthSquared:diagonal,cosine:cosine,helmet:graphite && part.group == .head) else { continue }
                            } else if cosine > 0.58 { continue }
                        }
                        canvas.line(points[edge.start],points[edge.end],face:index,adjacent:edge.neighbor,
                                    ink:seam,diameter:Float(style.crease),opacity:Float(style.creaseOpacity))
                    }
                }
                for i in mesh.faceDecals[index] where mesh.decals[i].data.kind != .armorPanel { decal(i) }
            }
            for i in mesh.foregroundDecals { decal(i) }
            for i in automaticOver { decal(i) }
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

        private func drawFace(_ index: Int, colors: PaintColors, in context: CGContext) {
            let part = mesh.faces[index], face = faces[index]
            let override: CGColor?
            if index == signal?.face { override = colors.signal }
            else if index == hoistSignal?.face { override = colors.hoist }
            else { override = colors.bays[index] }
            if face.opacity < 1 { context.setAlpha(CGFloat(face.opacity)) }
            context.setFillColor(override ?? mesh.materials[part.material][face.shade])
            path(part.indices, closed: true, in: context)
            context.fillPath()
            if face.opacity < 1 { context.setAlpha(1) }
            for decal in mesh.faceDecals[index] where mesh.decals[decal].data.kind == .armorPanel {
                drawDecal(decal, in: context, barColor: colors.bar)
            }
            strokeEdges(part, projected: face, index: index, signal: override, in: context)
            for decal in mesh.faceDecals[index] where mesh.decals[decal].data.kind != .armorPanel {
                drawDecal(decal, in: context, barColor: colors.bar)
            }
        }

        private func path(_ indices: [Int], closed: Bool, in context: CGContext) {
            context.beginPath()
            context.move(to: vertices[indices[0]])
            for index in indices.dropFirst() { context.addLine(to: vertices[index]) }
            if closed { context.closePath() }
        }

        private func strokeEdges(_ part: Mesh.Face, projected face: Face, index: Int, signal: CGColor?, in context: CGContext) {
            let blueprint = depths != nil
            let style = lineStyle(at: index)
            context.setAlpha(style.opacity)
            let graphite = blueprint && mesh.usesGraphite
            let helmet = graphite && part.group == .head
            let pulse = CGFloat(face.contact)
            context.setLineWidth(style.outer)
            let highlight = pulse > 0.2 ? CGColor(red: 0.82, green: 0.98, blue: 1, alpha: 1) : signal
            context.setStrokeColor(highlight ?? part.contour)
            if part.edges.isEmpty {
                path(part.indices, closed: true, in: context)
                context.strokePath()
            } else {
                context.beginPath()
                for edge in part.edges where !edge.fixedFold && (edge.neighbor < 0 || !faces[edge.neighbor].visible) {
                    context.move(to: vertices[edge.start])
                    context.addLine(to: vertices[edge.end])
                }
                context.strokePath()

                context.setLineWidth(style.crease)
                context.setAlpha(style.creaseOpacity)
                context.setStrokeColor(highlight ?? (blueprint && !graphite ? part.contour : part.crease))
                context.beginPath()
                for edge in part.edges where !edge.contourOnly && (edge.neighbor >= 0 || edge.fixedFold) {
                    if edge.fixedFold {
                        context.move(to: vertices[edge.start])
                        context.addLine(to: vertices[edge.end])
                        continue
                    }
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
                        guard Self.drawsCrease(lengthSquared: length2, cosine: cosine, helmet: helmet) else { continue }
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
                let color = placement.material.map { mesh.materials[$0][faces[placement.face].shade] } ?? decal.color
                context.setAlpha(accent.alpha)
                context.setFillColor(color)
                path(placement.points, closed: true, in: context)
                context.fillPath()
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
                if depths != nil, placement.role == .shellLight || placement.role == .visorLight, placement.face >= 0 {
                    path(mesh.faces[placement.face].indices, closed: true, in: context)
                    context.clip()
                }
                context.setBlendMode(.plusLighter)
                context.setAlpha(accent.alpha)
                if placement.role == .reactorPlenum || placement.role == .reactorCorona {
                    let x = vertices[placement.points[1]], z = vertices[placement.points[2]]
                    let plane = CGAffineTransform(a:x.x-center.x, b:x.y-center.y, c:z.x-center.x,
                                                  d:z.y-center.y, tx:center.x, ty:center.y)
                    if abs(plane.a * plane.d - plane.b * plane.c) > 0.001 {
                        if placement.role == .reactorPlenum {
                            path(mesh.faces[placement.face].indices, closed:true, in:context)
                            context.clip()
                        }
                        context.concatenate(plane)
                        context.drawRadialGradient(gradient, startCenter:.zero, startRadius:0,
                                                   endCenter:.zero, endRadius:1, options:[])
                    }
                } else {
                    context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                               endRadius: accent.radius, options: [])
                }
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
            if decal.data.role == .turbinePlume {
                // Both facets follow the gimbal. Keep a crisp point at the
                // same physical reach as the original quadratic plume.
                let shoulder = CGPoint(x: start.x + dx * 0.31, y: start.y + dy * 0.31)
                context.addLine(to: CGPoint(x: shoulder.x + nx * 0.72, y: shoulder.y + ny * 0.72))
                context.addLine(to: CGPoint(x: start.x + dx * 0.65, y: start.y + dy * 0.65))
                context.addLine(to: CGPoint(x: shoulder.x - nx * 0.72, y: shoulder.y - ny * 0.72))
                context.addLine(to: CGPoint(x: start.x - nx, y: start.y - ny))
            } else {
                context.addQuadCurve(to: CGPoint(x: start.x - nx, y: start.y - ny),
                                     control: CGPoint(x: end.x + dx * 0.3, y: end.y + dy * 0.3))
            }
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
        let detailedHero: Bool
        let texture: SKMutableTexture
        private let width: Int
        private let height: Int
        private let mailbox = TextureUpdates()
        var paintedFrame: PaintedFrame? { mailbox.paintedFrame }
        var hasPaintedFrame: Bool { paintedFrame != nil }

        init(bounds: CGRect, family: AssetFamily, animation: LiveMeshPieceAnimation.Kind?,
             isSerpentHead: Bool, detailedHero: Bool = false, movingParts: Bool = false) {
            self.detailedHero = detailedHero
            self.bounds = bounds
            let longestSide = max(bounds.width, bounds.height)
            let texels: CGFloat = switch family {
            case .hero, .mixedHero:
                // Preserve fine shoulder edges on Retina. Bound the total
                // upload even for the wider split and serpentine poses.
                detailedHero ? min(8.5, 976 / longestSide)
                    : movingParts ? min(5, 640 / longestSide) : min(3.5, 448 / longestSide)
            case .enemy: detailedHero ? min(10, 640 / longestSide) : min(2.7, 152 / longestSide)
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
                guard let request = mailbox.take(), let bytes, count >= width * height * 4 else { return }
                guard let frame = Self.paint(request.mesh, pose: request.pose, visibility: request.visibility,
                                       into: bytes, bounds: bounds, width: width, height: height, measureBounds: false) else { return }
                mailbox.didPaint(frame)
            }
        }

        func paintNow(_ mesh: Mesh, pose: Pose, visibility: MountVisibility?, measureBounds: Bool = false) -> (SKTexture, PaintedFrame)? {
            var pixels = Data(count: width * height * 4)
            let frame = pixels.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> PaintedFrame? in
                guard let address = bytes.baseAddress else { return nil }
                return Self.paint(mesh, pose: pose, visibility: visibility, into: address, bounds: bounds,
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
                                             into bytes: UnsafeMutableRawPointer, bounds: CGRect, width: Int, height: Int,
                                             measureBounds: Bool) -> PaintedFrame? {
            let frame = mesh.project(pose)
            if !frame.paintFacets(bytes,width:width,height:height,bounds:bounds) {
                guard let context = makeContext(bytes:bytes,width:width,height:height) else { return nil }
                prepareCanvas(context,bounds:bounds,width:width,height:height)
                frame.draw(in:context)
            }
            return PaintedFrame(headHeading: pose.headHeading, sockets: frame.sockets,
                                hiveCanLaunch: pose.hiveMotion?.launching == true && pose.strideWeight > 0.04,
                                visibility: visibility, geometryBounds: measureBounds ? frame.geometryBounds : nil,
                                wreckPose: mesh.canCaptureWreck ? WreckPose(mesh: mesh, pose: pose) : nil)
        }

        private nonisolated static func prepareCanvas(_ context: CGContext, bounds: CGRect, width: Int, height: Int) {
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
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
        var railShift = 0.0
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
            let rise = SIMD3(railShift, 0.0, lift)
            guard let anchor else { return rise }
            guard let source = source.sockets[anchor].flatMap(LiveHeroMeshPresentation.Mesh.point),
                  let target = target.sockets[anchor].flatMap(LiveHeroMeshPresentation.Mesh.point) else { return nil }
            return target - source + rise
        }
    }

    /// Cut the released object out of the very same local wrist model used
    /// on the robot. No second atlas, handedness conversion or fork in flight.
    func detachedSaw() -> Self? {
        guard let item = visibilityGroups?.first(where: { $0.kind == .saw }),
              let pivot = item.pivotSocket, let axis = item.axisSocket,
              let center = idle.sockets[pivot], center.count == 3,
              let direction = idle.sockets[axis], direction.count == 3,
              !item.faces.isEmpty, item.faces.allSatisfy(faces.indices.contains),
              item.decals.isEmpty else { return nil }
        let piece = Slice(geometry: self, anchor: pivot, faces: item.faces, decals: [],
                          sockets: [pivot,axis], recoil: [:], faceStart: 0, decalStart: 0,
                          vertexStart: 0, materialStart: 0, lift: 0)
        guard piece.vertexIndices.allSatisfy({ idle.vertices.indices.contains($0) && idle.vertices[$0].count == 3 }) else { return nil }
        func local(_ point: [Double]) -> [Double] {
            [point[0]-center[0],point[1]-center[1],point[2]-center[2]]
        }
        var sockets = [pivot:[0.0,0,0], axis:local(direction)]
        if let ring = idle.sockets[item.slot + "SawEdge"], ring.count == 3 {
            sockets["flightTooth"] = local(ring)
        }
        let frame = Frame(vertices: piece.vertexIndices.map { local(idle.vertices[$0]) },
                          sockets: sockets, decalAlpha: [], decalRadius: [])
        return Self(scale: 1, materials: piece.materials, faces: piece.faces, decals: [],
                    idle: frame, walk: [frame], fire: frame, primitives: nil, secondaryCycle: nil,
                    ventFaces: nil, lensFace: nil, driveFace: nil, driveOpenColor: nil,
                    hoistFaces: nil, linkages: nil, hinges: nil, hiveSpokes: nil, hiveBayFaces: nil,
                    reaperCloaks: nil, weaponRecoil: [], snakeLinks: [], visibilityGroups: piece.groups, components: nil)
    }

    /// Seat a campaign modifier once at load time. The two sockets on each
    /// pose are authored on the enemy's upper deck. Their distance gives
    /// the size and their slope gives the pitch in a dive or charge.
    func fittingOfficer(_ kit: Self, reference: Double) -> Self? {
        typealias Rig = LiveHeroMeshPresentation.Mesh
        guard reference.isFinite, reference > 0, !kit.walk.isEmpty, !walk.isEmpty,
              kit.idle.sockets["officerStem"] != nil, idle.sockets["officerStem"] == nil,
              kit.faces.allSatisfy({ $0.edges.count.isMultiple(of: 3) && !$0.edges.contains(Int.min) }) else { return nil }

        let part = Slice(geometry: kit, anchor: nil, faces: Array(kit.faces.indices),
                         decals: Array(kit.decals.indices), sockets: Set(kit.idle.sockets.keys), recoil: [:],
                         faceStart: faces.count, decalStart: decals.count, vertexStart: idle.vertices.count,
                         materialStart: materials.count, lift: 0)

        func mount(_ frame: Frame) -> (origin: SIMD3<Double>, right: Double, forward: Double, rise: Double)? {
            guard let o = frame.sockets["officerBase"].flatMap(Rig.point),
                  let rail = frame.sockets["officerRail"].flatMap(Rig.point) else { return nil }
            let axis = (rail - o) / reference
            let length = hypot(axis.y,axis.z)
            guard abs(axis.x) < 0.0001, (0.05...10).contains(length) else { return nil }
            return (o,length,axis.y,axis.z)
        }
        guard let size = mount(idle)?.right else { return nil }

        func joined(_ body: Frame, _ hardware: Frame) -> Frame? {
            guard let pin = mount(body), abs(pin.right-size) < 0.001,
                  body.vertices.count == idle.vertices.count,
                  let a = body.decalAlpha, let b = hardware.decalAlpha,
                  let r = body.decalRadius, let t = hardware.decalRadius,
                  a.count == decals.count, r.count == decals.count,
                  b.count == kit.decals.count, t.count == kit.decals.count else { return nil }
            func place(_ xyz: [Double]) -> [Double]? {
                guard let p = Rig.point(xyz) else { return nil }
                let y = pin.forward*p.y - pin.rise*p.z
                let z = pin.rise*p.y + pin.forward*p.z
                return [pin.origin.x + p.x*pin.right, pin.origin.y + y, pin.origin.z + z]
            }
            var vertices = body.vertices
            var sockets = body.sockets
            vertices.reserveCapacity(vertices.count + part.vertexIndices.count)
            for i in part.vertexIndices {
                guard hardware.vertices.indices.contains(i), let point = place(hardware.vertices[i]) else { return nil }
                vertices.append(point)
            }
            for name in part.socketNames {
                guard sockets[name] == nil, let point = hardware.sockets[name].flatMap(place) else { return nil }
                sockets[name] = point
            }
            return Frame(vertices: vertices, sockets: sockets, decalAlpha: a + b,
                         decalRadius: r + t.map { $0 * pin.right })
        }
        guard let rest = joined(idle, kit.idle), let burst = joined(fire, kit.fire) else { return nil }
        var steps = [Frame]()
        for (i,frame) in walk.enumerated() {
            let item = kit.walk[i * kit.walk.count / walk.count]
            guard let step = joined(frame, item) else { return nil }
            steps.append(step)
        }
        let marks = part.decals.map { d in
            Decal(kind:d.kind,face:d.face,group:d.group,color:d.color,points:d.points,alpha:d.alpha,
                  width:d.width*size,radius:d.radius*size,material:d.material,automaticDepth:d.automaticDepth,
                  role:d.role,phase:d.phase,depthPoint:d.depthPoint)
        }
        return Self(scale: scale, materials: materials + part.materials, faces: faces + part.faces,
                    decals: decals + marks, idle: rest, walk: steps, fire: burst,
                    primitives: nil, secondaryCycle: nil, ventFaces: nil, lensFace: nil, driveFace: nil,
                    driveOpenColor: nil, hoistFaces: nil, linkages: nil, hinges: nil, hiveSpokes: nil,
                    hiveBayFaces: nil, reaperCloaks: nil, weaponRecoil: nil, snakeLinks: nil,
                    visibilityGroups: nil, components: nil)
    }

    // Boss drives are small, articulated castings on the existing skeleton.
    // Append them before posing so the same light, depth, occlusion, recoil,
    // part exchange and out-of-plane movement apply as for the stock armour.
    private struct CastStock {
        typealias V = SIMD3<Double>
        let v0: Int
        let f0: Int
        let d0: Int
        var vertices = [V]()
        var faces = [Face]()
        var decals = [Decal]()
        var joints = [Int]()
        var sleeves = [Sleeve]()
        let group: LiveHeroMeshPresentation.Group
        let socket: String
        var latch = V.zero

        /// Loft two bevelled rings. The caps and all eight sides share
        /// adjacency, so there is no seam visible through the housing.
        mutating func sleeve(_ center:V, direction:V, reach:Double, width:Double, height:Double,
                             bevel:Double = 0.26, taper:Double = 1, metal:Int,
                             stage:Int, luminous:Bool = false, stroke:Double = 0) {
            let count = vertices.count, base = v0+count
            let firstFace = faces.count
            let start = f0+firstFace
            let firstDecal = decals.count
            let u = direction.z == 0 ? V(-direction.y,direction.x,0) : V(1,0,0)
            let v = direction.z == 0 ? V(0,0,1) : V(0,direction.z,0)
            let x = width/2, y = height/2
            let k = min(width,height)*bevel
            let ring = [(-x+k,-y),(x-k,-y),(x,-y+k),(x,y-k),(x-k,y),(-x+k,y),(-x,y-k),(-x,-y+k)]
            let end = center+direction*(reach/2)
            for i in 0...1 {
                let t = i == 0 ? 1 : taper
                let p = center + direction*(i == 0 ? -reach/2 : reach/2)
                for (a,b) in ring { vertices.append(p + u*(a*t) + v*(b*t)) }
            }
            var loops = [Array((0..<8).reversed()),Array(8..<16)]
            for i in 0..<8 {
                let next = (i+1)%8
                loops.append([i,next,next+8,i+8])
            }
            for (f,indices) in loops.enumerated() {
                var border = [Int]()
                for (a,b) in zip(indices, indices.dropFirst()+[indices[0]]) {
                    let neighbor:Int
                    if f == 0 { neighbor = b+2 }
                    else if f == 1 { neighbor = a-8+2 }
                    else if a < 8 && b < 8 { neighbor = 0 }
                    else if a >= 8 && b >= 8 { neighbor = 1 }
                    else if b >= 8 { neighbor = 2+((f-1)%8) }
                    else { neighbor = 2+((f+5)%8) }
                    border += [base+a,base+b,start+neighbor]
                }
                faces.append(Face(indices:indices.map { base+$0 },group:group,material:metal,contour:"#ddeaf4",
                                  crease:"rgba(221,234,244,0.32)",edges:border,beltCover:nil))
            }
            if luminous {
                let n = v0+vertices.count
                let center = end + direction*0.055
                let span = u * (width*taper*0.31)
                vertices += [center-span,center+span,center]
                let band = Decal(kind:.line,face:start+1,group:group,color:"#dffaff",points:[n,n+1],
                                 alpha:1,width:0.66,radius:0,material:nil,automaticDepth:nil,
                                 role:.shellLight,phase:nil,depthPoint:nil)
                let glow = Decal(kind:.glow,face:start+1,group:group,color:"#78dcff",points:[n+2],
                                 alpha:0.67,width:0,radius:1.75,material:nil,automaticDepth:nil,
                                 role:.shellLight,phase:nil,depthPoint:nil)
                decals.append(band)
                decals.append(glow)
                latch = center
            }
            joints.append(firstFace)
            sleeves.append(Sleeve(vertices:base..<(v0+vertices.count), faces:start..<(f0+faces.count),
                                  marks:(d0+firstDecal)..<(d0+decals.count), stage:stage,
                                  anchor:socket,axis:direction,stroke:stroke,lower:group == .legs))
        }
    }

    private func mounting(_ kind: LiveMixedHeroFit.Retrofit) -> Self? {
        typealias V = SIMD3<Double>
        guard var parts = components, materials.count > 3 else { return nil }
        var plates = faces, marks = decals, rigs = [CastStock]()
        var joints = [Sleeve]()
        var count = idle.vertices.count
        let back = kind == .spiderBack || kind == .snakeBack
        let arms = kind == .hammerArms
        let lower = !back && !arms
        let tail = V(0,-1,0), up = V(0,0,1)
        for side in arms ? ["L","R"] : [""] {
            let key = arms ? "slot_arm"+side : back ? "part_back" : "part_legs"
            let origin = arms ? "e"+side : back ? "part_back" : "pelvis"
            guard let part = parts[key], let points = part.vertices, let bearing = idle.sockets[origin] else { return nil }
            var rig = CastStock(v0:count,f0:plates.count,d0:marks.count,
                                group:lower ? .legs:.upper,socket:origin)
            switch kind {
            case .hammerArms:
                // The two pressure locks share the transverse elbow axle.
                // Measure the real housing: Goliath and the six-arm robot
                // have very different radii even at the same elbow angle.
                let sign = side == "L" ? -1.0:1.0
                let axis = V(sign,0,0)
                let collar = points.compactMap { i -> Double? in
                    let v = idle.vertices[i]
                    let out = (v[0]-bearing[0])*sign
                    guard out < 5.8, hypot(v[1]-bearing[1],v[2]-bearing[2]) < 3.9 else { return nil }
                    return out
                }.max() ?? 2.45
                let rim = min(5.3,max(2.48,collar))
                rig.sleeve(axis*(rim*0.50),direction:axis,reach:rim,width:3.88,height:3.88,metal:1,stage:0)
                rig.sleeve(axis*(rim+0.54),direction:axis,reach:1.33,width:5.25,height:5.25,
                           bevel:0.23,taper:0.88,metal:2,stage:1)
                rig.sleeve(axis*(rim+1.39),direction:axis,reach:0.88,width:3.6,height:2.86,
                           bevel:0.14,metal:3,stage:2,luminous:true,stroke:0.55)
            case .hammerLegs:
                // A short double hydraulic ram along the rear of the axle.
                rig.sleeve(V(0,-3.45,0),direction:tail,reach:3.2,width:9.66,height:3.7,metal:1,stage:0)
                for x in [-3.34,3.34] {
                    rig.sleeve(V(x,-4.95,0.72),direction:up,reach:4.89,width:3.36,height:3.45,
                               bevel:0.20,metal:2,stage:1)
                    rig.sleeve(V(x,-4.95,-2.14),direction:-up,reach:2.79,width:2.30,height:2.42,
                               metal:1,stage:2,stroke:1.5)
                    rig.sleeve(V(x,-6.59,0.72),direction:tail,reach:0.53,width:2.68,height:2.07,
                               bevel:0.12,metal:3,stage:2,luminous:true)
                }
            case .snakeLegs:
                // Three overlapping, progressively narrower tail links.
                rig.sleeve(V(0,-3.9,0.28),direction:tail,reach:4.93,width:6.48,height:4.35,
                           taper:0.77,metal:1,stage:0)
                rig.sleeve(V(0,-7.42,0.07),direction:tail,reach:4.08,width:5.52,height:4.32,
                           taper:0.72,metal:2,stage:1,stroke:0.7)
                rig.sleeve(V(0,-10.65,-0.23),direction:tail,reach:4.63,width:3.58,height:3.68,
                           taper:0.36,metal:0,stage:2,luminous:true,stroke:1.62)
            case .snakeBack:
                // Shielded twin pressure tanks behind the original back rail.
                rig.sleeve(V(0,-1.23,0),direction:tail,reach:4.5,width:6.60,height:4.60,metal:1,stage:0)
                for x in [-1.82,1.82] {
                    rig.sleeve(V(x,-3.21,0.2),direction:up,reach:8.21,width:3.28,height:3.61,metal:0,stage:1)
                    rig.sleeve(V(x,-3.21,4.76),direction:up,reach:2.58,width:2.89,height:3.18,
                               taper:0.58,metal:2,stage:2,luminous:true,stroke:1.22)
                }
            case .spiderBack, .spiderLegs:
                // One drum with two solid guide forks and an inset eye.
                let base = tail*(back ? 2.5:5.1)
                rig.sleeve(base-tail*2.0,direction:tail,reach:4.18,width:8.96,height:3.58,metal:1,stage:0)
                for x in [-3.86,3.86] {
                    rig.sleeve(base+V(x,0,0),direction:tail,reach:4.05,width:2.05,height:4.8,
                               taper:0.75,metal:2,stage:1,stroke:0.93)
                }
                rig.sleeve(base,direction:tail,reach:3.46,width:5.91,height:5.91,metal:0,stage:1)
                rig.sleeve(base+tail*1.93,direction:tail,reach:0.75,width:3.65,height:3.65,
                           metal:3,stage:2,luminous:true,stroke:0.35)
            }
            let port = lower ? "hipDrive" : side == "R" ? "armDriveR" : "armDrive"
            var links = part.armJoints
            if var groups = links, arms {
                groups[origin,default:[]] += rig.joints.map { part.faces.count+$0 }
                links = groups
            }
            count += rig.vertices.count
            plates += rig.faces
            marks += rig.decals
            joints += rig.sleeves
            rigs.append(rig)
            parts[key] = Component(vertices:points+Array(rig.v0..<count),faces:part.faces+Array(rig.f0..<plates.count),
                                   decals:part.decals+Array(rig.d0..<marks.count),sockets:part.sockets+[port],
                                   anchor:part.anchor,armJoints:links,actuators:part.actuators)
        }

        func attach(_ frame: Frame) -> Frame {
            var points = frame.vertices, sockets = frame.sockets
            points.reserveCapacity(count)
            for (index, rig) in rigs.enumerated() {
                let v = sockets[rig.socket] ?? idle.sockets[rig.socket]!
                func point(_ local:V) -> [Double] { [v[0]+local.x, v[1]+local.y, v[2]+local.z] }
                for p in rig.vertices { points.append(point(p)) }
                sockets[lower ? "hipDrive" : index == 0 ? "armDrive" : "armDriveR"] = point(rig.latch)
            }
            let extra = marks.dropFirst(decals.count)
            return Frame(vertices:points,sockets:sockets,decalAlpha:frame.decalAlpha.map { $0 + extra.map(\.alpha) },
                         decalRadius:frame.decalRadius.map { $0 + extra.map(\.radius) })
        }
        let recoil = weaponRecoil?.map { WeaponRecoil(slot:$0.slot,frame:attach($0.frame)) }
        return Self(scale:scale,materials:materials,faces:plates,decals:marks,idle:attach(idle),
                    walk:walk.map(attach),fire:attach(fire),primitives:nil,secondaryCycle:nil,ventFaces:nil,
                    lensFace:nil,driveFace:nil,driveOpenColor:nil,hoistFaces:nil,linkages:nil,hinges:nil,hiveSpokes:nil,
                    hiveBayFaces:nil,reaperCloaks:nil,weaponRecoil:recoil,snakeLinks:snakeLinks,
                    visibilityGroups:visibilityGroups,components:parts,sleeves:joints)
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
        var placements = fit.replacements
        // The back gun and the service pack live on separate rails. Isolated
        // donors are baked without shoulders. Restore their handedness from
        // the actual installed boom, moving the entire casting and its pins.
        var railShift = 0.0
        if let pack = assets[placements["part_back"] ?? fit.baseModel]?.model.idle.sockets["packSocket"]?.first,
           let boom = assets[placements["slot_back"] ?? fit.baseModel]?.model.idle.sockets["socket_back"]?.first,
           pack * boom > 0.0001 {
            railShift = -2 * pack
            placements["part_back"] = placements["part_back"] ?? fit.baseModel
        }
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
            if key == "part_back" { slices[slices.count - 1].railShift = railShift }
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
                                       sockets: part.sockets.filter(slice.socketNames.contains), anchor: part.anchor,
                                       armJoints: part.armJoints, actuators: part.actuators)
        }
        for (key, part) in components where placements[key] == nil { register(key, part, slices[0]) }
        for ((key, _), slice) in zip(replacements.filter({ !$0.value.isEmpty }), slices.dropFirst()) {
            if let part = slice.geometry.components?[key] { register(key, part, slice) }
        }
        let baseFrame = Self(scale: fit.scale, materials: slices.flatMap(\.materials), faces: slices.flatMap(\.faces),
                    decals: slices.flatMap(\.decals), idle: idle, walk: walk, fire: fire,
                    primitives: nil, secondaryCycle: nil, ventFaces: nil, lensFace: nil, driveFace: nil, driveOpenColor: nil,
                    hoistFaces: nil, linkages: nil, hinges: nil, hiveSpokes: nil, hiveBayFaces: nil, reaperCloaks: nil,
                    weaponRecoil: recoil, snakeLinks: snake, visibilityGroups: groups, components: assembled)
        guard let kind = fit.retrofit else { return baseFrame }
        return baseFrame.mounting(kind)
    }
}

// Orthographic depth buffer for the moving steel shells. Pixel centers
// are integers. The first row in a SpriteKit texture is the bottom row.
// The canvas is scoped to one modifyPixelData callback, so concurrent
// surfaces never share scratch state or retain the caller's pixel pointer.
struct LiveDepthCanvas {
    typealias Point = SIMD3<Float>
    typealias RGBA = SIMD4<Float>
    typealias Pixel = SIMD4<UInt8>
    struct Sample {
        var z: Float = -.infinity
        var owner: Int32 = -1
    }
    let pixels: UnsafeMutableBufferPointer<Pixel>
    let plane: UnsafeMutableBufferPointer<Sample>
    let width: Int
    let height: Int
    let density: Float
    let points: [Point]
    let sortedOnly: Bool

    @inline(__always) static func rgba(_ color: CGColor) -> RGBA {
        guard let values = color.components, values.count >= 4 else { return RGBA(117,134,158,1) }
        return RGBA(Float(values[0])*255,Float(values[1])*255,Float(values[2])*255,Float(values[3]))
    }

    /// Keep the vector arithmetic, but narrow each channel directly. The generic
    /// SIMD float-to-integer initializer dispatches a rounding witness per pixel.
    /// Input already includes the half-unit bias used for nearest-byte rounding.
    @inline(__always) private func packed(_ c: RGBA) -> Pixel {
        @inline(__always) func byte(_ f: Float) -> UInt8 { UInt8(clamping: Int32(f)) }
        return Pixel(byte(c.x), byte(c.y), byte(c.z), byte(c.w))
    }

    /// Integer channels are always premultiplied. Keep the additive bloom
    /// inside the same alpha envelope even outside the armour silhouette.
    @inline(__always) private func paint(_ offset: Int, _ ink: RGBA, _ amount: Float, add: Bool) {
        let a = min(1, amount * ink.w)
        guard a > 0.001 else { return }
        var c = ink
        c.w = 255
        let prior = RGBA(pixels[offset])
        let combined = prior * (add ? 1 : (1-a)) + c * a
        pixels[offset] = packed(combined + 0.5)
    }

    @inline(__always) private func span(_ left: SIMD2<Float>, _ right: SIMD2<Float>,
                                       row: Int, face: Int32, color: RGBA, opacity: Float,
                                       fill: Pixel, opaque: Bool) {
        let start = max(0,Int(left.x.rounded(.up)))
        let end = min(width,Int(right.x.rounded(.up)))
        guard start < end else { return }
        let base = row*width
        let offsets = (base+start)..<(base+end)
        if sortedOnly {
            if opaque {
                for offset in offsets { pixels[offset] = fill }
            } else {
                for offset in offsets { paint(offset,color,opacity,add:false) }
            }
            return
        }
        let dz = (right.y-left.y)/max(0.00001,right.x-left.x)
        var z = left.y + (Float(start)-left.x)*dz
        for offset in offsets {
            let item = plane[offset]
            if item.z < z+0.025 {
                if opaque { pixels[offset] = fill }
                else { paint(offset,color,opacity,add:false) }
                if opacity >= 0.999 || item.owner < 0 { plane[offset] = Sample(z:z,owner:face) }
            }
            z += dz
        }
    }

    /// Intersect a half-open scan line with each polygon. The common case
    /// has two hits. Paired intersections also preserve the negative spaces
    /// in concave castings and frames without diagonals across their gaps.
    func fill(_ indices: [Int], face: Int, ink: RGBA, opacity: Float, overlay: Bool = false) {
        guard opacity > 0, indices.count >= 3, let first = indices.first else { return }
        var lo = points[first].y, hi = lo
        for index in indices {
            let y = points[index].y
            lo = min(lo,y)
            hi = max(hi,y)
        }
        if overlay {
            inlay(indices, face: Int32(face), ink: ink, opacity: opacity, bottom: lo, top: hi)
            return
        }
        let y0 = max(0,Int(lo.rounded(.up))), y1 = min(height,Int(hi.rounded(.up)))
        guard y0<y1 else { return }
        let opaque = ink.w * opacity >= 0.999
        let pixel = packed(RGBA(ink.x,ink.y,ink.z,255) + 0.5)
        withUnsafeTemporaryAllocation(of: SIMD2<Float>.self, capacity:indices.count) { hits in
            for y in y0..<y1 {
                var a = points[indices[indices.count-1]], count = 0
                let t = Float(y)
                for k in indices {
                    let b = points[k]
                    if (a.y > t) != (b.y > t) {
                        let u = (t-a.y)/(b.y-a.y)
                        let x = a.x+(b.x-a.x)*u
                        var i = count
                        while i > 0 && hits[i-1].x>x {
                            hits[i] = hits[i-1]
                            i -= 1
                        }
                        hits[i] = SIMD2(x,a.z+(b.z-a.z)*u)
                        count += 1
                    }
                    a = b
                }
                var i = 0
                while i+1 < count {
                    span(hits[i], hits[i+1], row:y, face:Int32(face), color:ink, opacity:opacity,
                         fill:pixel, opaque:opaque)
                    i += 2
                }
            }
        }
    }

    /// The two visor strips and the turbine lens can be thinner than
    /// one texel. Integrate their area instead of snapping both edges
    /// to the same scan line. The four samples share one narrow row.
    private func inlay(_ indices:[Int], face:Int32, ink:RGBA, opacity:Float, bottom:Float, top:Float) {
        let start = max(0, Int((bottom-0.5).rounded(.up)))
        let end = min(height, Int((top+0.5).rounded(.up)))
        guard start < end else { return }
        var x0=width, x1=0
        for index in indices {
            let px=points[index].x
            x0=min(x0,Int((px-0.5).rounded(.up)))
            x1=max(x1,Int((px+0.5).rounded(.up)))
        }
        x0=max(0,x0)
        x1=min(width,x1)
        guard x0 < x1 else { return }
        withUnsafeTemporaryAllocation(of: Float.self, capacity:x1-x0) { coverage in
            withUnsafeTemporaryAllocation(of: SIMD2<Float>.self, capacity:indices.count) { hits in
                for y in start..<end {
                    coverage.initialize(repeating:0)
                    for subrow in 0..<4 {
                        var a=points[indices[indices.count-1]], count=0
                        let t=Float(y) + (Float(subrow)-1.5)*0.25
                        for i in indices {
                            let b=points[i]
                            if (a.y>t) != (b.y>t) {
                                let u=(t-a.y)/(b.y-a.y)
                                let x=a.x+(b.x-a.x)*u
                                var j=count
                                while j>0 && hits[j-1].x>x {
                                    hits[j]=hits[j-1]
                                    j-=1
                                }
                                hits[j]=SIMD2(x,a.z+(b.z-a.z)*u)
                                count+=1
                            }
                            a=b
                        }
                        var j=0
                        while j+1<count {
                            let left=hits[j],right=hits[j+1]
                            j+=2
                            let l=max(x0,Int((left.x-0.5).rounded(.up)))
                            let r=min(x1,Int((right.x+0.5).rounded(.up)))
                            guard l<r else { continue }
                            let slope=(right.y-left.y)/max(0.00001,right.x-left.x)
                            for x in l..<r {
                                let center=Float(x)
                                if !sortedOnly && face>=0 {
                                    let sample=plane[y*width+x]
                                    if sample.owner != face && sample.z >= left.y+(center-left.x)*slope+0.16 { continue }
                                }
                                let w=min(right.x,center+0.5)-max(left.x,center-0.5)
                                coverage[x-x0]+=max(0,w)*0.25
                            }
                        }
                    }
                    for x in x0..<x1 where coverage[x-x0]>0 {
                        paint(y*width+x,ink,opacity*coverage[x-x0],add:false)
                    }
                }
            }
        }
    }

    /// Analytic round-capped line. Visit just the narrow strip on the
    /// major axis. The depth test applies to the physical edge, not the
    /// center of the triangle it borders.
    func line(_ p: Point, _ q: Point, face: Int, adjacent: Int = -1, ink: RGBA,
              diameter: Float, opacity: Float, add: Bool = false) {
        guard diameter>0,opacity>0 else { return }
        let d = q-p
        let inverted = abs(d.y) > abs(d.x)
        let a = inverted ? Point(p.y,p.x,p.z) : p
        let b = inverted ? Point(q.y,q.x,q.z) : q
        let dx=b.x-a.x,dy=b.y-a.y
        let slope = abs(dx)<0.00001 ? 0 : dy/dx
        let recip = 1/max(0.00001,dx*dx+dy*dy)
        let r = max(0.49,diameter*density*0.5)+0.5
        let outer = r*sqrt(1+slope*slope)
        let x0 = max(0,Int((min(a.x,b.x)-r).rounded(.up)))
        let x1 = min(inverted ? height:width,Int((max(a.x,b.x)+r).rounded(.up)))
        let alpha = opacity*min(1,diameter*density)
        guard x0 < x1 else { return }
        let index = Int32(face), neighbor = Int32(adjacent)
        for x in x0..<x1 {
            let u = Float(x)-a.x
            let cy = a.y + min(max(0,dy),max(min(0,dy),u*slope))
            let y0 = max(0, Int((cy-outer).rounded(.up)))
            let y1 = min(inverted ? width:height, Int((cy+outer).rounded(.up)))
            guard y0<y1 else { continue }
            for y in y0..<y1 {
                let v = Float(y)-a.y
                let t = min(1,max(0,(u*dx+v*dy)*recip))
                let da = u-dx*t,db = v-dy*t
                let squared = da*da+db*db
                guard squared<r*r else { continue }
                let offset = inverted ? x*width+y : y*width+x
                if !sortedOnly && index >= 0 {
                    let behind = plane[offset]
                    guard behind.owner == index || behind.owner == neighbor ||
                          behind.z <= a.z+t*(b.z-a.z)+0.18 else { continue }
                }
                paint(offset,ink,alpha*min(1,r-sqrt(squared)),add:add)
            }
        }
    }

    enum Light { case bulb, plenum, corona, blade, hull }
    /// A projected ellipse uses the actual two axes of the moving fan.
    /// Faint light can spill around a lip. A blocked source cannot shine
    /// through a shoulder or the back of a helmet.
    func glow(_ p:Point, x:Point, y:Point, face:Int, ink:RGBA, opacity:Float,
              kind:Light, clip:Bool) {
        let determinant = x.x*y.y - x.y*y.x
        guard abs(determinant)>0.001,opacity>0 else { return }
        let rx = sqrt(x.x*x.x+y.x*y.x), ry = sqrt(x.y*x.y+y.y*y.y)
        let x0 = max(0,Int((p.x-rx).rounded(.up))),x1 = min(width,Int((p.x+rx).rounded(.up)))
        let y0 = max(0,Int((p.y-ry).rounded(.up))),y1 = min(height,Int((p.y+ry).rounded(.up)))
        guard x1>x0,y1>y0 else { return }
        let dx = SIMD2(y.y,-x.y)/determinant,dy = SIMD2(-y.x,x.x)/determinant
        for py in y0..<y1 {
            var xy = dx*(Float(x0)-p.x) + dy*(Float(py)-p.y)
            for px in x0..<x1 {
                let u=xy.x, v=xy.y
                xy += dx
                let r2=u*u+v*v
                guard r2<1 else { continue }
                let offset = py*width+px
                if !sortedOnly && face >= 0 {
                    let item = plane[offset]
                    if item.owner != Int32(face) && (clip || item.z > p.z+u*x.z+v*y.z+0.24) { continue }
                }
                let r = sqrt(r2)
                let light: Float
                switch kind {
                case .bulb: light = r<0.38 ? 1-1.947*r : 0.419*(1-r)
                case .plenum:
                    if r<0.28 { light = 0.20+r*2.715 }
                    else if r<0.70 { light = 0.96-(r-0.28)*1.57 }
                    else { light = 0.30+(r-0.70)*2.1 }
                case .corona:
                    let rim = max(0,1-abs(r-0.60)*4.6)
                    light = (1-r)*(0.28+rim*0.86)+0.095*rim
                case .blade: light = (1-r2)*(1-r)*0.82
                case .hull: light = (1-r)*(1-r)
                }
                paint(offset,ink,opacity*light,add:true)
            }
        }
    }

    func exhaust(_ p: Point, _ q: Point, radius: Float, color: RGBA, opacity: Float, tapered: Bool, jacket:Bool, phase:Float) {
        let d = q-p
        let len = sqrt(d.x*d.x+d.y*d.y)
        guard len > 0.05, radius>0 else { return }
        let dx=d.x/len,dy=d.y/len
        let end = p+d*0.65
        let x0=max(0,Int((min(p.x,end.x)-radius).rounded(.down)))
        let y0=max(0,Int((min(p.y,end.y)-radius).rounded(.down)))
        let x1=min(width,Int((max(p.x,end.x)+radius).rounded(.up)))
        let y1=min(height,Int((max(p.y,end.y)+radius).rounded(.up)))
        guard x1>x0,y1>y0 else { return }
        for y in y0..<y1 {
            for x in x0..<x1 {
                let u=Float(x)-p.x,v=Float(y)-p.y
                let t = (dx*u+dy*v)/(len*0.65)
                guard t>=0,t<1 else { continue }
                let shoulder = max(0,1-abs(t-0.52)*6.25)
                let broad: Float = jacket ? 1.0 : 0.73
                let diameter = tapered ? min(broad-0.52*t+shoulder*0.085,1.58*(1-t)) : sqrt(1-t)
                let edge = abs(dy*u-dx*v)
                let amount = min(1,max(0,diameter*radius+0.5-edge))
                guard amount > 0 else { continue }
                if tapered {
                    // A denser white inner flow and a longer ice-blue cone.
                    // Leave the terminal diamond visible below the vanes.
                    let cross = min(1,edge/max(0.5,diameter*radius))
                    let cell = max(0,1-abs(t-0.67+phase)*7.4-cross)
                    let flare = min(1,max(0,1-t*1.63)+0.87*cell)
                    let tint = jacket ? RGBA(61,163,251,1):RGBA(213,247,255,1)
                    let c = tint+(RGBA(255,255,255,1)-tint)*flare
                    let envelope = jacket ? 0.56-0.19*t+0.32*cell:0.97-0.26*t
                    paint(y*width+x,c,opacity*amount*envelope,add:true)
                } else {
                    let c = color+(RGBA(255,255,255,1)-color)*max(0,1-t*2.1)
                    paint(y*width+x,c,opacity*amount*(1-0.76*t*t),add:true)
                }
            }
        }
        if tapered {
            // Light the jet as far as the second compression cell. This
            // decal is drawn underneath the solid collar and the gimbal.
            let side = Point(-dy,dx,0)*radius
            glow(p+d*0.31,x:side*1.72,y:d*0.40,face:-1,ink:RGBA(138,208,255,1),
                 opacity:opacity*(jacket ? 0.44:0.14),kind:.bulb,clip:false)
        }
        let size = radius*2.2
        glow(p,x:Point(size,0,0),y:Point(0,size,0),face:-1,ink:color,opacity:opacity*(tapered ? 0.37:0.60),kind:.bulb,clip:false)
    }
}
