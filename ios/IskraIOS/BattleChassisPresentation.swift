import Foundation
import IskraCore
import SpriteKit
import UIKit
#if canImport(os)
import os
#endif

private struct ChassisAtlasFrame: Decodable {
    let sheet: String
    let rect: [CGFloat]
    let frame: [CGFloat]
    let depth: CGFloat
    let ports: [String: [CGFloat]]?
    let offset: [CGFloat]?

    @MainActor static func load(_ name: String) -> [String: Self] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: Self].self, from: data)) ?? [:]
    }

    var pose: ArmoryFrame? {
        guard frame.count == 4 else { return nil }
        return ArmoryFrame(width: frame[0], height: frame[1], anchorX: frame[2], anchorY: frame[3])
    }

    @MainActor func image() -> UIImage? {
        guard rect.count == 4, let atlas = UIImage(named: sheet)?.cgImage,
              let crop = atlas.cropping(to: CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3]))
        else { return nil }
        // Copy the crop so an individual cached frame does not retain the sheet.
        let size = CGSize(width: rect[2], height: rect[3])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: crop).draw(in: bounds)
        }
    }
}

@MainActor
enum HeadRigArt {
    private static let entries = ChassisAtlasFrame.load("HeadRigFrames")
    private static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 72
        cache.totalCostLimit = 3 * 1024 * 1024
        return cache
    }()
    private static let textures: NSCache<NSString, SKTexture> = {
        let cache = NSCache<NSString, SKTexture>()
        cache.countLimit = 96
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    static func key(_ base: String, module: ChassisModule, time: Double?, pulseAge: Double?) -> String? {
        guard entries[base] != nil else { return nil }
        var key = base
        if let rarity = module.edition?.rarity,
           entries[base + "~" + rarity.rawValue] != nil {
            key += "~" + rarity.rawValue
        }
        let phase: Int
        if module.branch == .b {
            if module.rank >= 4, let pulseAge, (0..<0.45).contains(pulseAge) {
                let pulse = key + (pulseAge < 0.18 ? "~pulse0" : "~pulse1")
                if entries[pulse] != nil { return pulse }
            }
            phase = time.map { Int((max(0, $0) * 1.45 * (12 / (2 * .pi))).rounded()) % 12 + 1 } ?? 0
        } else if let pulseAge, (0..<0.44).contains(pulseAge) {
            phase = pulseAge < 0.18 ? 1 : 2
        } else {
            phase = 0
        }
        let active = key + "~\(phase)"
        return phase > 0 && entries[active] != nil ? active : key
    }

    static func frame(named key: String) -> ArmoryFrame? {
        entries[key]?.pose
    }

    static func depth(named key: String) -> CGFloat? { entries[key]?.depth }

    static func originalKey(robot: RobotID, module: ChassisModule, heading: Int) -> String? {
        guard module.part == .head else { return nil }
        let token = "\(module.rank)" + (module.branch?.rawValue ?? "")
        let prefix = robot == .iskra || robot == .osa ? "chassis" : "roster"
        let key = "\(prefix)-part-\(robot.rawValue)-head-\(token)-\(heading)"
        return entries[key] == nil ? nil : key
    }

    static func fittingBounds(for key: String) -> CGRect? {
        guard let rest = frame(named: key) else { return nil }
        let samples = (1...12).map { String($0) } + ["pulse0", "pulse1"]
        return samples.compactMap { frame(named: key + "~" + $0) }.reduce(rest.bounds) { $0.union($1.bounds) }
    }

    static func image(named key: String, finish: ChassisFinish? = nil) -> UIImage? {
        let appearance = key as NSString
        if let image = images.object(forKey: appearance) { return image }
        #if canImport(os)
        let operation: StaticString = "Decode head frame"
        let interval = BattleRenderTiming.signposter.beginInterval(operation)
        defer { BattleRenderTiming.signposter.endInterval(operation, interval) }
        #endif
        guard let image = entries[key]?.image(), let pixels = image.cgImage else { return nil }
        images.setObject(image, forKey: appearance, cost: pixels.width * pixels.height * 4)
        return image
    }

    static func texture(named key: String, finish: ChassisFinish? = nil) -> SKTexture? {
        let appearance = key as NSString
        if let existing = textures.object(forKey: appearance) { return existing }
        guard let image = image(named: key, finish: finish), let pixels = image.cgImage else { return nil }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        textures.setObject(texture, forKey: appearance, cost: pixels.width * pixels.height * 4)
        return texture
    }

    static func port(_ port: String, in key: String) -> CGPoint? {
        guard let values = entries[key]?.ports?[port], values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    static func powerOffset(for key: String, port: String) -> CGPoint? {
        let powered = key + "-overdrive"
        if port == "center" {
            guard let values = entries[powered]?.offset, values.count == 2 else { return nil }
            return CGPoint(x: values[0], y: values[1])
        }
        guard let before = self.port(port, in: key), let after = self.port(port, in: powered) else { return nil }
        return CGPoint(x: after.x - before.x, y: after.y - before.y)
    }
}

@MainActor
final class BattleChassisPresentation: SKNode {
    private enum RearRailFit {
        case centered, rightShoulder
    }

    struct MountedArm {
        let textureKey: String
        let origin: CGPoint
        let scale: CGFloat
        let depth: CGFloat
        let rarity: WeaponRarity?
        var finish: ChassisFinish? = nil
    }

    struct WeaponSeat {
        let textureKey: String
        let offset: CGPoint
        let muzzle: CGPoint?
        let depth: CGFloat
        var arm: MountedArm? = nil
        var shoulderSocket: CGPoint? = nil
    }

    struct Layout {
        let upperOrigin: CGPoint
        let scale: CGFloat
        let offsets: [MountSlot: CGPoint]
        let customArms: Set<MountSlot>
        let weapons: [MountSlot: WeaponSeat]
        var usesNeutralMountPose = false
        var armSockets: [MountSlot: CGPoint] = [:]
        var coreSockets: [MountSlot: CGPoint] = [:]
        var armAxles: [MountSlot: CGPoint] = [:]
    }

    struct HeadFacing {
        let angle: Double
        let torsoAngle: Double?
        private let frame: Int

        init(angle: Double, torsoAngle: Double? = nil) {
            self.angle = angle
            self.torsoAngle = torsoAngle
            let frames = 16
            let index = Int((angle * Double(frames) / (2 * .pi)).rounded())
            frame = (index % frames + frames) % frames
        }

        var baseHeading: Int { frame / 2 }
        var usesHalfStep: Bool { !frame.isMultiple(of: 2) }
    }

    private struct Layer {
        let key: String
        var shift: CGPoint
        let order: CGFloat
        let edition: WeaponRarity?
        var finish: ChassisFinish? = nil
        var relativeScale: CGFloat = 1
        var widthScale: CGFloat = 1

        @MainActor var appearance: String {
            BattleChassisPresentation.editionAppearanceKey(for: key, rarity: edition, finish: finish)
        }
    }

    @MainActor private final class MountCouplerArt: SKNode {
        private let housing = SKShapeNode()
        private let face = SKShapeNode()

        override init() {
            super.init()
            housing.fillColor = .iskra(0x314352)
            housing.strokeColor = .iskra(0x172533)
            housing.lineJoin = .round
            face.fillColor = .iskra(0x91ABB9)
            face.strokeColor = .clear
            face.zPosition = 0.001
            addChild(housing)
            addChild(face)
        }

        required init?(coder: NSCoder) { nil }

        func seat(from root: CGPoint, to latch: CGPoint, scale: CGFloat, halfWidth: CGFloat = 2.5) {
            let dx = latch.x - root.x, dy = latch.y - root.y
            let span = hypot(dx, dy)
            guard span > scale else { isHidden = true; return }
            position = CGPoint(x: (root.x + latch.x) / 2, y: (root.y + latch.y) / 2)
            let x = dx / span, y = dy / span
            let top: CGFloat = x >= 0 ? 1 : -1
            let width = halfWidth * scale
            func point(_ amount: CGFloat, _ side: CGFloat) -> CGPoint {
                let along = amount - span / 2
                return CGPoint(x: along * x - side * y * top, y: along * y + side * x * top)
            }
            func facet(_ points: [CGPoint]) -> CGPath {
                let path = CGMutablePath()
                path.addLines(between: points)
                path.closeSubpath()
                return path
            }
            let shoulder = min(2 * scale, span * 0.26)
            housing.path = facet([
                point(-shoulder, width * 0.7), point(0, width), point(span - shoulder, width * 0.79),
                point(span + shoulder, width * 0.54), point(span + shoulder, -width * 0.54),
                point(span - shoulder, -width * 0.79), point(0, -width), point(-shoulder, -width * 0.7)
            ])
            housing.lineWidth = 0.75 * scale
            face.path = facet([
                point(span * 0.22, width * 0.89), point(span * 0.72, width * 0.75),
                point(span * 0.79, width * 0.43), point(span * 0.30, width * 0.54)
            ])
            isHidden = false
        }
    }

    @MainActor private final class PhoenixRadiatorArt: SKNode {
        private let returnPlate = SKShapeNode()
        private let vent = SKShapeNode()
        private let ribs = SKShapeNode()

        override init() {
            super.init()
            returnPlate.fillColor = .iskra(0x46525C)
            vent.fillColor = .iskra(0x27323B)
            for plate in [returnPlate, vent] {
                plate.strokeColor = .iskra(0x81949F)
                plate.lineJoin = .round
                addChild(plate)
            }
            vent.zPosition = 0.0001
            ribs.zPosition = 0.0002
            ribs.lineCap = .round
            addChild(ribs)
        }

        required init?(coder: NSCoder) { nil }

        func pose(at seat: CGPoint, heading: Int, rank: Int, scale: CGFloat, widthScale: CGFloat) {
            let angle = CGFloat(heading) * .pi / 4
            let front = sin(angle)
            // The radiator is below the front heat cell and the graphite shell masks it from the back.
            guard front <= 0.05 else { isHidden = true; return }
            position = seat
            let lateral = cos(angle)
            let halfWidth = 3.9 + CGFloat(rank - 3) * 0.85
            let halfHeight: CGFloat = 1.33
            let tip: CGFloat = 1.46
            let nearSide: CGFloat = lateral >= 0 ? 1 : -1
            func point(_ sideways: CGFloat, _ forward: CGFloat, _ height: CGFloat) -> CGPoint {
                let x = sideways * front + forward * lateral
                let y = (-sideways * lateral + forward * front) * sin(0.42) + height * cos(0.42)
                return CGPoint(x: x * scale * widthScale, y: y * scale)
            }
            func face(_ vertices: [CGPoint]) -> CGPath {
                let path = CGMutablePath()
                path.addLines(between: vertices)
                path.closeSubpath()
                return path
            }
            let side = nearSide * halfWidth
            returnPlate.path = face([point(side, -0.75, -halfHeight), point(side, tip, -halfHeight),
                                     point(side, tip, halfHeight), point(side, -0.75, halfHeight)])
            returnPlate.lineWidth = 0.42 * scale
            vent.path = face([point(-halfWidth, tip, -halfHeight), point(halfWidth, tip, -halfHeight),
                              point(halfWidth, tip, halfHeight), point(-halfWidth, tip, halfHeight)])
            vent.lineWidth = 0.42 * scale
            vent.isHidden = abs(front) < 0.05
            let slots = CGMutablePath()
            for index in 0..<(rank - 2) {
                let x = (CGFloat(index) - CGFloat(rank - 3) / 2) * 2.55
                slots.move(to: point(x - 0.66, tip, 0))
                slots.addLine(to: point(x + 0.66, tip, 0))
            }
            ribs.strokeColor = .iskra(0xB8D5E5)
            ribs.lineWidth = 0.79 * scale
            ribs.path = slots
            ribs.isHidden = vent.isHidden
            isHidden = false
        }
    }

    private final class EditionArt {
        let image: UIImage
        var texture: SKTexture?

        init(_ image: UIImage) { self.image = image }
    }

    private struct RocketShoulderFit: Decodable {
        let clear: String
        let socket: [CGFloat]
        let depth: CGFloat
        let interceptorSocket: [CGFloat]
        let interceptorDepth: CGFloat
        let saddles: [String: String]
    }

    @MainActor private final class AllyNodes: SKNode {
        let body = SKSpriteNode()
        let marker = SKShapeNode()
        let health = SKShapeNode()
        let maximum = SKShapeNode()
        var badge: HackerBadge?
        var replica: DecoyLayout?

        override init() {
            super.init()
            addChild(marker)
            addChild(body)
            addChild(maximum)
            addChild(health)
            body.zPosition = 0.02
            maximum.zPosition = 0.03
            health.zPosition = 0.04
        }

        required init?(coder: NSCoder) { nil }
    }

    @MainActor private final class HackerBadge: SKNode {
        private let health = SKShapeNode()
        private let timer = SKShapeNode()
        private let friendly = UIColor.iskra(0x85FBD8)

        override init() {
            super.init()
            let plate = CGMutablePath()
            plate.addLines(between: [
                CGPoint(x: -15, y: -5), CGPoint(x: -3.5, y: -5), CGPoint(x: 0, y: -8.5), CGPoint(x: 3.5, y: -5),
                CGPoint(x: 15, y: -5), CGPoint(x: 17, y: -3), CGPoint(x: 17, y: 4), CGPoint(x: 15, y: 6),
                CGPoint(x: -15, y: 6), CGPoint(x: -17, y: 4), CGPoint(x: -17, y: -3)
            ])
            plate.closeSubpath()
            let outline = SKShapeNode(path: plate)
            outline.fillColor = .iskra(0x0A181F)
            outline.strokeColor = .iskra(0x46736D)
            outline.lineWidth = 1
            addChild(outline)

            let check = CGMutablePath()
            check.addLines(between: [
                CGPoint(x: -13, y: 0), CGPoint(x: -10.7, y: -2.4), CGPoint(x: -7.1, y: 2.0)
            ])
            let symbol = SKShapeNode(path: check)
            symbol.strokeColor = friendly
            symbol.lineWidth = 1.9
            symbol.lineCap = .round
            symbol.lineJoin = .round
            symbol.zPosition = 0.01
            addChild(symbol)

            let tracks = CGMutablePath()
            tracks.addPath(Self.bar(1, height: 2))
            tracks.addPath(Self.bar(1, height: -2.5))
            let background = SKShapeNode(path: tracks)
            background.strokeColor = .iskra(0x36534D)
            background.lineWidth = 2
            background.zPosition = 0.01
            addChild(background)
            health.strokeColor = friendly
            health.lineWidth = 2.2
            health.zPosition = 0.02
            timer.lineWidth = 1.5
            timer.zPosition = 0.02
            addChild(health)
            addChild(timer)
        }

        required init?(coder: NSCoder) { nil }

        func update(health fraction: CGFloat, remaining: CGFloat, expiring: Bool) {
            health.path = fraction > 0 ? Self.bar(fraction, height: 2) : nil
            timer.path = remaining > 0 ? Self.bar(remaining, height: -2.5) : nil
            timer.strokeColor = expiring ? .iskra(0xFFCC92) : .iskra(0x69BDAA)
        }

        private static func bar(_ fraction: CGFloat, height: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -3.5, y: height))
            path.addLine(to: CGPoint(x: -3.5 + fraction * 16.5, y: height))
            return path
        }
    }

    private let robot: RobotID
    private let groundScale: CGFloat
    private var layers: [String: SKSpriteNode] = [:]
    private var layerKeys: [String: String] = [:]
    private var phaseBlinkPivots: [PhaseBlinkGroup: CGPoint] = [:]
    private var phaseBlinkLayers: [PhaseBlinkGroup: PhaseBlinkArt.Layer] = [:]
    private var phaseBlinkApplied = false
    private var rearMountArt: MountCouplerArt?
    private var shoulderCouplers: [MountSlot: MountCouplerArt] = [:]
    private var phoenixRadiator: PhoenixRadiatorArt?
    private lazy var spiderArt = SpiderChassisArt.make()
    private var spiderMounted = false
    private var tailArt: SerpentineChassisArt?
    var supportsLiveSpiderLeap: Bool { spiderArt != nil }
    private var fieldAllies: [Int: AllyNodes] = [:]
    private var emitters: [String: CGPoint] = [:]
    private lazy var depths = load("ChassisDepths")
    private lazy var lifts = load("ChassisLifts")
    private lazy var sockets = load("ChassisSockets")
    private lazy var pivots = load("ChassisPivots")
    private lazy var shoulderRoots = load("ChassisShoulderRoots")
    private lazy var ports = load("ChassisEmitters")
    private lazy var rosterPivots = load("RosterPivots")
    private lazy var rosterSockets = load("RosterSockets")
    private lazy var rosterDepths = load("RosterDepths")
    private lazy var rosterFits = load("RosterFits")
    private lazy var rosterScales = load("RosterScales")
    private lazy var rosterPorts = load("RosterEmitters")
    private lazy var rearMountSeats = load("RearMountSeats")
    private lazy var rightRailSeats = load("RightRailSeats")
    private lazy var rightRailMuzzles = load("RightRailMuzzles")
    private lazy var rocketShoulderDepths = load("RocketShoulderDepths")
    private lazy var motion = load("RosterPartMotion")
    private static let rosterFrames = load("RosterFrames")
    private static let rearMountFrames = load("RearMountFrames")
    private static let rightRailFrames = load("RightRailFrames")
    private static let rightRailPatches = load("RightRailPatches")
    private static let rocketShoulderFrames = load("RocketShoulderFrames")
    private static let overdriveFrames = load("OverdrivePartFrames")
    private static let overdriveOffsets = load("OverdrivePartOffsets")
    private static let halfHeadFrames = load("HeadFacingFrames")
    private static let halfHeadDepths = load("HeadFacingDepths")
    private static let halfHeadEmitters = load("HeadFacingEmitters")
    private static let halfHeadOverdriveFrames = load("HeadFacingOverdriveFrames")
    private static let halfHeadOverdriveOffsets = load("HeadFacingOverdriveOffsets")
    private static let goliathNeckFrames = load("GoliathNeckFrames")
    private static let coreFrames = ChassisAtlasFrame.load("CoreRigFrames")
    private static let editionCache: NSCache<NSString, EditionArt> = {
        let cache = NSCache<NSString, EditionArt>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()
    private static let restExpansion: CGFloat = 0.11
    // RosterPartMotion's last authored reveal frame uses the web's opening at 0.85 s.
    private static let revealEndExpansion = activeOverdriveExpansion(at: 0.85, reduceMotion: false)
    private static let rocketShoulderFits: [String: RocketShoulderFit] = {
        guard let data = NSDataAsset(name: "RocketShoulderFits")?.data else { return [:] }
        return (try? JSONDecoder().decode([String: RocketShoulderFit].self, from: data)) ?? [:]
    }()
    private let repairedBodies: NSCache<NSString, SKTexture> = {
        let cache = NSCache<NSString, SKTexture>()
        cache.totalCostLimit = 6 * 1024 * 1024
        return cache
    }()
    private var scaleFrom: CGFloat = 1
    private var targetScale: CGFloat = 1
    private var scaledAt: Double?

    init(robot: RobotID, groundScale: CGFloat) {
        self.robot = robot
        self.groundScale = groundScale
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    func emitter(named key: String) -> CGPoint? { emitters[key] }

    static func activeOverdriveExpansion(at time: Double, reduceMotion: Bool) -> CGFloat {
        restExpansion + (reduceMotion ? 0 : CGFloat(0.025 * sin(time * 9)))
    }

    static func editionAppearanceKey(for key: String, rarity: WeaponRarity?, finish: ChassisFinish? = nil) -> String {
        let edition = rarity.map { "\(key)#\($0.rawValue)" } ?? key
        return finish.map { "\(edition)#finish-\($0.rawValue)" } ?? edition
    }

    static func editionImage(for key: String, rarity: WeaponRarity?,
                             finish: ChassisFinish? = nil) -> UIImage? {
        editionArt(for: key, rarity: rarity, finish: finish)?.image
    }

    static func editionTexture(for key: String, rarity: WeaponRarity?,
                               finish: ChassisFinish? = nil) -> SKTexture? {
        guard let art = editionArt(for: key, rarity: rarity, finish: finish) else { return nil }
        if let texture = art.texture { return texture }
        let texture = SKTexture(image: art.image)
        texture.filteringMode = .linear
        art.texture = texture
        return texture
    }

    private static func editionArt(for key: String, rarity: WeaponRarity?, finish: ChassisFinish?) -> EditionArt? {
        // Only a different shell changes the pose. All layers share the Iskra
        // material, and color-only patches from earlier silhouettes no longer fit.
        guard let finish, key.contains("-core-") else { return nil }
        let fitted = editionAppearanceKey(for: key, rarity: rarity, finish: finish)
        let cacheKey = fitted as NSString
        if let cached = editionCache.object(forKey: cacheKey) { return cached }
        guard let image = coreFrames[fitted]?.image(), let pixels = image.cgImage else { return nil }
        let art = EditionArt(image)
        editionCache.setObject(art, forKey: cacheKey, cost: pixels.width * pixels.height * 8)
        return art
    }

    static func frame(named key: String) -> ArmoryFrame? {
        if let head = HeadRigArt.frame(named: key) { return head }
        if key.hasPrefix("form-trim-") { return FormAppearanceArt.frame(named: key) }
        let values: [CGFloat]?
        if key.hasPrefix("chassis-neck-goliath-") {
            values = goliathNeckFrames[key]
        } else if key.hasSuffix("-half") {
            values = halfHeadFrames[key]
        } else if key.hasSuffix("-half-overdrive") {
            values = halfHeadOverdriveFrames[key]
        } else {
            if let frame = ChassisArt.frame(named: key) { return frame }
            values = rosterFrames[key] ?? rearMountFrames[key] ?? rightRailFrames[key] ?? rocketShoulderFrames[key] ?? overdriveFrames[key]
        }
        guard let values,
              values.count == 4,
              values[0] > 0, values[1] > 0 else { return nil }
        return ArmoryFrame(width: values[0], height: values[1], anchorX: values[2], anchorY: values[3])
    }

    func renderRig(_ build: ChassisBuild?, loadout: RobotLoadout?, at ground: CGPoint, heading: Int,
                   poseSuffixes: [String], time: Double, airborne: CGFloat, depth: CGFloat, reduceMotion: Bool,
                   locomotion: ChassisGait.Pose? = nil, legsHeading: Int? = nil, headFacing: HeadFacing? = nil,
                   overdriveExpansion: CGFloat? = nil, spiderMotion: SpiderGaitPose? = nil, spiderHeading: Double? = nil,
                   serpentineMotion: SerpentineTail? = nil, serpentinePreviewTime: Double? = nil,
                   spiderFold: Double? = nil, phaseBlinkActive: Bool = false, assemblyForm: ChassisForm? = nil,
                   headTime: Double? = nil, headPulseAge: Double? = nil, tracksArmAxles: Bool = false,
                   texture: (String) -> SKTexture?) -> Layout? {
        emitters.removeAll(keepingCapacity: true)
        phaseBlinkPivots.removeAll(keepingCapacity: true)
        if phaseBlinkApplied {
            for layer in phaseBlinkLayers.values { layer.reset() }
            phaseBlinkApplied = false
        }
        if spiderMounted { spiderArt?.isHidden = true }
        tailArt?.isHidden = true
        rearMountArt?.isHidden = true
        for coupler in shoulderCouplers.values { coupler.isHidden = true }
        phoenixRadiator?.isHidden = true
        let initial = ChassisBuild(robot: robot)
        let body = "roster-body-\(robot.rawValue)-\(heading)"
        let usesRoster = Self.rosterFrames[body] != nil
        let usesIndependentFacing = legsHeading != nil || headFacing != nil
        let rearFit = rearRailFit(loadout)
        let launcher = loadout?[.missiles].flatMap { weapon in
            weapon.slot == .shL || weapon.slot == .shR ? weapon : nil
        }
        if !usesIndependentFacing, build == nil, launcher == nil, !usesRoster, rearFit == .rightShoulder,
           let layout = renderArmoryRightRail(loadout, at: ground, heading: heading, poseSuffixes: poseSuffixes,
                                              depth: depth, texture: texture) { return layout }
        let needsModularRig = usesIndependentFacing || launcher != nil || rearFit == .centered && !usesRoster
        guard let build = build ?? (needsModularRig ? initial : nil) else {
            return renderRoster(loadout, at: ground, heading: heading, poseSuffixes: poseSuffixes, depth: depth, texture: texture)
        }
        let sourceRobot: RobotID = usesRoster ? .iskra : robot
        let nativeScale = usesRoster ? (rosterScales[robot.rawValue]?.first ?? 1) / CGFloat(initial.form.scale) : 1
        let repulsor = build.hovers
        let legs = build[.legs]
        let isSerpentine = build.hasBranch(.legs, .g)
        let atlasLegs = isSerpentine ? ChassisBuild()[.legs] : legs
        let legFacing = legsHeading ?? heading
        let legRoot = ChassisArt.partKey(robot: sourceRobot, module: atlasLegs, heading: legFacing, repulsor: repulsor)
        let baseLeg = ChassisArt.partKey(robot: sourceRobot, module: atlasLegs, heading: legFacing)
        let legSuffixes: [String]
        if let frame = locomotion?.legFrame { legSuffixes = ["-walk-\(frame)"] }
        else if overdriveExpansion != nil { legSuffixes = [] }
        else if locomotion != nil { legSuffixes = poseSuffixes.filter { !$0.contains("walk-") } }
        else { legSuffixes = poseSuffixes }
        var gaitKeys = legSuffixes.map { legRoot + $0 } + [legRoot] + legSuffixes.map { baseLeg + $0 } + [baseLeg]
        if usesRoster, usesIndependentFacing, legs.withFinish(nil) == initial[.legs], !repulsor {
            let stock = "roster-part-\(robot.rawValue)-legs-\(legs.rank)-\(legFacing)"
            gaitKeys.insert(contentsOf: legSuffixes.map { stock + $0 } + [stock], at: 0)
        }
        guard let legKey = gaitKeys.first(where: { Self.frame(named: $0) != nil }) else {
            return renderRoster(loadout, at: ground, heading: heading, poseSuffixes: poseSuffixes, depth: depth, texture: texture)
        }

        @MainActor func partKey(_ module: ChassisModule, facing: Int? = nil) -> String {
            let facing = facing ?? heading
            let stock = "roster-part-\(robot.rawValue)-\(module.part.rawValue)-\(module.rank)-\(facing)"
            if usesRoster, module.withFinish(nil) == initial[module.part], Self.rosterFrames[stock] != nil { return stock }
            return ChassisArt.partKey(robot: sourceRobot, module: module, heading: facing)
        }
        let backKey = partKey(build[.back])
        let core = partKey(build[.core])
        let torsoHeadKey = partKey(build[.head])
        func headArtKey(facing: Int) -> String {
            let module = build[.head]
            return HeadRigArt.originalKey(robot: robot, module: module, heading: facing)
                ?? partKey(module, facing: facing)
        }
        let neutralHeadKey = headArtKey(facing: heading)
        let neck = robot == .goliath && usesIndependentFacing
            ? goliathNeck(build: build, torsoHeading: heading, head: headFacing) : nil
        let facing = neck?.facing ?? headFacing
        let turnedHeadKey = headArtKey(facing: facing?.baseHeading ?? heading)
        let halfHeadKey = turnedHeadKey + "-half"
        let hasHalfHead = facing?.usesHalfStep == true
            && Self.frame(named: halfHeadKey) != nil
            && (overdriveExpansion == nil || Self.frame(named: halfHeadKey + "-overdrive") != nil)
        let headKey = hasHalfHead ? halfHeadKey : (Self.frame(named: turnedHeadKey) != nil ? turnedHeadKey : neutralHeadKey)
        let headHeading = headKey == neutralHeadKey ? heading : facing?.baseHeading
        let upperParts: [(ChassisPart, String)] = [(.back, backKey), (.core, core), (.head, headKey)]
        guard upperParts.allSatisfy({ Self.frame(named: $0.1) != nil }) else { hideRig(); return nil }
        let visibleForm = assemblyForm ?? build.form
        let scale = frameScale(CGFloat(visibleForm.scale), time: time, reduceMotion: reduceMotion)
        let weaponScale = scale * nativeScale
        let torsoWidth = torsoWidthScale(for: build, heading: heading)
        func fittedTorsoPoint(_ point: CGPoint, centerX: CGFloat = 0) -> CGPoint {
            guard torsoWidth != 1 else { return point }
            return CGPoint(x: centerX + (point.x - centerX) * torsoWidth, y: point.y)
        }
        let isSpiderLeap = build.hasBranch(.legs, .c, minimumRank: 5) && (spiderFold != nil || legKey.contains("-dash-"))
        let spiderPose = (!isSpiderLeap || spiderFold != nil) && build.hasBranch(.legs, .c) ? spiderMotion : nil
        let liveSpider = spiderPose == nil ? nil : spiderArt
        let movement = isSpiderLeap ? "" : poseSuffixes.first(where: { $0.hasPrefix("-dash-") || $0.hasPrefix("-overdrive-") }) ?? ""
        @MainActor func powerArt(_ key: String) -> String {
            guard overdriveExpansion != nil else { return key }
            let powered = key + "-overdrive"
            let frames = key.hasSuffix("-half") ? Self.halfHeadOverdriveFrames : Self.overdriveFrames
            return frames[powered] != nil || HeadRigArt.frame(named: powered) != nil ? powered : key
        }
        @MainActor func powerOffset(_ key: String, _ tag: String = "center") -> CGPoint? {
            guard overdriveExpansion != nil else { return nil }
            let offsets = key.hasSuffix("-half") ? Self.halfHeadOverdriveOffsets : Self.overdriveOffsets
            guard let delta = HeadRigArt.powerOffset(for: key, port: tag) ?? point(offsets, key + "#" + tag) else { return nil }
            return offset(.zero, by: delta, scale: key.contains("roster-part-") ? 1 : nativeScale)
        }
        @MainActor func displacement(_ group: String, at facing: Int? = nil, power: CGPoint? = nil,
                                     baked: Bool = false) -> CGPoint {
            guard let expansion = overdriveExpansion else { return point(motion, body + movement + "#" + group) ?? .zero }
            let residual = expansion - (baked ? Self.restExpansion : 0)
            if let power { return offset(.zero, by: power, scale: residual / Self.restExpansion) }
            let pose = "roster-body-\(robot.rawValue)-\(facing ?? heading)-overdrive-7"
            let shift = point(motion, pose + "#" + group) ?? .zero
            return offset(.zero, by: shift, scale: residual / Self.revealEndExpansion / CGFloat(initial.form.scale))
        }
        let lift = point(lifts, legKey) ?? .zero
        var bodyLift = CGPoint(x: lift.x * weaponScale, y: lift.y * weaponScale)
        let root = CGPoint(x: ground.x, y: ground.y + airborne)
        var legOrigin = overdriveExpansion != nil
            ? offset(root, by: displacement("legs", at: legFacing), scale: scale) : root
        func projectLift(_ height: Double) -> CGFloat {
            CGFloat(ChassisGait.projectedHeight(height, robot: robot, formScale: Double(scale)))
        }
        if isSerpentine {
            let modelLift = repulsor
                ? (locomotion?.hoverHeight ?? ChassisGait.hoverHeight(build: build, time: reduceMotion ? nil : time) ?? 0)
                : 0
            bodyLift = CGPoint(x: 0, y: projectLift(modelLift))
            // The procedural collar shares the upper chassis origin and the authored waist height.
            let attachment = tailArt ?? SerpentineChassisArt()
            if tailArt == nil {
                phaseBlinkLayer(for: .legs).content.addChild(attachment)
                tailArt = attachment
            }
            let heading = Double(legFacing) * .pi / 4
            let modelScale = SerpentineChassisArt.scale(robot: robot, formScale: Double(scale))
            let following = reduceMotion ? nil : serpentineMotion
            let joints = following?.joints(heading: heading, scale: modelScale)
                ?? SerpentineTail.rest(heading: heading, scale: modelScale, time: serpentinePreviewTime)
            attachment.position = root
            attachment.zPosition = depth - 0.07
            attachment.isHidden = false
            attachment.apply(module: legs, joints: joints, modelScale: modelScale,
                             groundScale: following == nil ? 0.58 : groundScale, lift: modelLift)
        } else if let spiderPose, let liveSpider {
            let modelLift = repulsor
                ? (locomotion?.hoverHeight ?? ChassisGait.hoverHeight(build: build, time: time) ?? 0)
                : spiderPose.groundBodyLift
            bodyLift = CGPoint(x: 0, y: projectLift(modelLift))
            if !spiderMounted { phaseBlinkLayer(for: .legs).content.addChild(liveSpider); spiderMounted = true }
            liveSpider.position = legOrigin
            liveSpider.zRotation = 0
            liveSpider.zPosition = depth - 0.07
            liveSpider.isHidden = false
            liveSpider.apply(rank: legs.rank, heading: spiderHeading ?? Double(legFacing) * .pi / 4,
                             modelScale: Double(projectLift(1)) / cos(0.42),
                             coreWidth: SpiderChassisArt.coreWidth(for: build, robot: robot), bodyLift: modelLift,
                             spider: spiderPose, repulsor: repulsor, rarity: legs.edition?.rarity,
                             appearance: sourceRobot, time: time, reduceMotion: false, fold: spiderFold ?? 0, finish: legs.finish)
            for side in ["L", "R"] {
                for index in 1...4 {
                    let name = "ankle\(side)\(index)"
                    if let toe = liveSpider.toe(named: name) { emitters[name] = offset(legOrigin, by: toe) }
                }
            }
        } else if let locomotion {
            let bakedFrame = locomotion.legFrame.flatMap { legKey.hasSuffix("-walk-\($0)") ? $0 : nil }
            if let hover = locomotion.hoverHeight {
                let bakedTime = bakedFrame.map(ChassisGait.renderedWalkTime)
                let baked = ChassisGait.hoverHeight(build: build, time: bakedTime) ?? hover
                legOrigin.y += projectLift(hover - baked)
                bodyLift.y = projectLift(hover)
            } else if let spiderPose {
                bodyLift.y = projectLift(spiderPose.groundBodyLift)
            } else if let bakedFrame {
                // The authored walk crop includes a small torso lift above the planted feet.
                bodyLift.y += projectLift(ChassisGait.stepHeight(frame: bakedFrame))
            }
        }
        let upper = offset(root, by: bodyLift)
        let neckLift = neck?.lift ?? 0
        let headOrigin = CGPoint(x: upper.x, y: upper.y + CGFloat(
            ChassisGait.projectedHeight(neckLift, robot: robot, formScale: Double(scale))
        ))

        var stage: [String: Layer] = [:]
        if liveSpider == nil, !isSerpentine {
            stage["legs"] = Layer(key: legKey, shift: legOrigin, order: -0.07, edition: legs.edition?.rarity,
                                  finish: legs.finish, relativeScale: legKey.hasPrefix("roster-part-") ? 1 : nativeScale)
        }
        for (part, key) in upperParts {
            let powered = powerArt(key)
            let facing = part == .head ? headHeading : nil
            let shift = displacement(part.rawValue, at: facing, power: powerOffset(key), baked: powered != key)
            let origin = part == .head ? headOrigin : upper
            let module = build[part]
            let headArt = part == .head
                ? HeadRigArt.key(powered, module: module, time: reduceMotion ? nil : headTime,
                                 pulseAge: reduceMotion ? nil : headPulseAge)
                : nil
            stage[part.rawValue] = Layer(key: headArt ?? powered, shift: offset(origin, by: shift, scale: scale),
                                         order: depthOffset(key), edition: headArt == nil ? module.edition?.rarity : nil,
                                         finish: module.finish, relativeScale: key.hasPrefix("roster-part-") ? 1 : nativeScale)
        }
        if neckLift > 0, let head = stage[ChassisPart.head.rawValue], let torso = stage[ChassisPart.core.rawValue] {
            // The head crop already carries the upper collar. Fill only the opening below it.
            let sample = min(6, Int(ceil(neckLift / 0.6)))
            let neckFacing = headHeading ?? heading
            let half = hasHalfHead ? "-half" : ""
            let key = "chassis-neck-goliath-\(neckFacing)\(half)-rise-\(sample)"
            if Self.frame(named: key) != nil {
                let order = min(head.order - 0.001, (head.order + torso.order) / 2)
                stage["neck"] = Layer(key: key, shift: upper, order: order, edition: nil)
            }
        }
        if let key = FormAppearanceArt.key(robot: robot, build: build, heading: heading, loadout: loadout,
                                           displayForm: assemblyForm) {
            let shift = displacement("core", power: powerOffset(core))
            stage["form"] = Layer(key: key, shift: offset(upper, by: shift, scale: scale),
                                  order: FormAppearanceArt.depth(of: key), edition: nil)
        }
        @MainActor func mountShift(_ slot: MountSlot, using visibleCore: String? = nil) -> CGPoint {
            let part = slot == .back ? backKey : core
            let group = slot == .back ? "back" : "core"
            let mountOffset = visibleCore.flatMap { powerOffset($0, slot.rawValue) }
                ?? powerOffset(part, slot.rawValue) ?? powerOffset(part)
            return displacement(group, power: mountOffset)
        }
        var rearSocket: CGPoint?
        if let rearFit, let back = stage[ChassisPart.back.rawValue] {
            // The centered carrier's bake is indexed by the head profile, but its hinges turn with the torso.
            let host = rearFit == .centered ? torsoHeadKey : core
            let carrier: String
            switch rearFit {
            case .centered:
                let broad = robot == .osa && build[.core].rank >= 3 ? "-broad" : ""
                carrier = "chassis-rail-carrier-" + host + broad
            case .rightShoulder:
                carrier = "chassis-right-rail-carrier-" + host
            }
            let clear = "chassis-rear-clear-" + backKey
            if Self.rearMountFrames[clear] != nil,
               let socket = point(rearMountSeats, carrier) ?? point(rightRailSeats, carrier) {
                let rosterHost = host.hasPrefix("roster-part-")
                let ratio = rosterHost ? nativeScale : 1
                rearSocket = CGPoint(x: socket.x / ratio, y: socket.y / ratio)
                let powered = powerArt(clear)
                let clearShift = displacement("back", power: powerOffset(clear) ?? powerOffset(backKey), baked: powered != clear)
                stage[ChassisPart.back.rawValue] = Layer(key: powered, shift: offset(upper, by: clearShift, scale: scale), order: back.order,
                                                        edition: back.edition, finish: back.finish, relativeScale: back.relativeScale)
                stage["railCarrier"] = Layer(key: carrier, shift: offset(upper, by: mountShift(.back), scale: scale), order: back.order + 0.012,
                                             edition: nil, relativeScale: rosterHost ? 1 : nativeScale)
            }
        }

        var offsets: [MountSlot: CGPoint] = [:]
        var customArms = Set<MountSlot>()
        var weaponSeats: [MountSlot: WeaponSeat] = [:]
        var coreSockets: [MountSlot: CGPoint] = [:]
        if let launcher, let torso = stage[ChassisPart.core.rawValue],
           let fit = Self.rocketShoulderFits[core + "#" + launcher.slot.rawValue],
           fit.socket.count == 2, fit.interceptorSocket.count == 2,
           let saddle = fit.saddles[launcher.variant ?? "default"] ?? fit.saddles["default"],
           Self.frame(named: saddle) != nil, Self.frame(named: fit.clear) != nil {
            let source = ArmoryArt.mountKey(robot: sourceRobot, weapon: launcher, heading: heading)
            let shift = mountShift(launcher.slot, using: fit.clear)
            let coreScale = core.hasPrefix("roster-part-") ? nativeScale : 1
            let interceptor = launcher.evolution == .skyguard
            let localSocket = interceptor ? fit.interceptorSocket : fit.socket
            let socket = CGPoint(x: localSocket[0] / coreScale + shift.x / nativeScale,
                                 y: localSocket[1] / coreScale + shift.y / nativeScale)
            let powered = powerArt(fit.clear)
            let coreShift = displacement("core", power: powerOffset(fit.clear) ?? powerOffset(core), baked: powered != fit.clear)
            stage[ChassisPart.core.rawValue] = Layer(key: powered, shift: offset(upper, by: coreShift, scale: scale), order: torso.order,
                                                     edition: torso.edition, finish: torso.finish, relativeScale: torso.relativeScale)
            // The standard cradle belongs to the fitted casting. Special
            // launchers keep their own painted mounts and rarity markings.
            let fittedKey = fit.clear + "-saddle"
            let appearance = Self.editionAppearanceKey(for: fittedKey, rarity: nil, finish: torso.finish)
            let cradle = launcher.variant == nil && Self.coreFrames[torso.appearance] != nil
                ? Self.coreFrames[appearance] : nil
            stage["launcherSaddle"] = Layer(key: cradle == nil ? saddle : fittedKey,
                                             shift: offset(upper, by: shift, scale: scale),
                                             order: (cradle?.depth ?? rocketShoulderDepths[saddle]?.first ?? 0) * 0.002,
                                             edition: nil, finish: cradle == nil ? nil : torso.finish,
                                             relativeScale: torso.relativeScale)
            weaponSeats[launcher.slot] = WeaponSeat(textureKey: source, offset: .zero, muzzle: nil,
                                                     depth: (interceptor ? fit.interceptorDepth : fit.depth) * 0.002,
                                                     shoulderSocket: fittedTorsoPoint(socket))
        }
        for slot in [MountSlot.shR, .shL, .chest, .back] {
            if weaponSeats[slot] != nil { continue }
            let part: ChassisPart = slot == .back ? .back : .core
            let equipped = partKey(build[part])
            let stock = partKey(initial[part])
            let shift = mountShift(slot)
            let tag = "#" + slot.rawValue
            if part == .core, loadout?[slot] == nil,
               let socket = coreSocket(on: equipped, tag: tag, nativeScale: nativeScale) {
                coreSockets[slot] = fittedTorsoPoint(offset(socket, by: shift, scale: 1 / nativeScale))
            }
            if slot == .back, let target = rearSocket, let weapon = loadout?[slot] {
                let seat = CGPoint(x: target.x + shift.x / nativeScale, y: target.y + shift.y / nativeScale)
                weaponSeats[slot] = railSeat(weapon, donor: sourceRobot, heading: heading, at: seat)
            } else if usesRoster, let weapon = loadout?[slot] {
                let mount = ArmoryArt.mountKey(robot: .iskra, weapon: weapon, heading: heading)
                let key = "chassis-weapon-" + mount.dropFirst("armory-mount-".count)
                if let source = point(rosterSockets, key + tag), Self.frame(named: key) != nil {
                    let desired = installedRosterSocket(for: weapon, heading: heading, selectedHost: equipped,
                                                        stockHost: stock, initialFormScale: CGFloat(initial.form.scale),
                                                        nativeScale: nativeScale, donorSeat: source)
                    var relocation = CGPoint(x: desired.x - source.x + shift.x / nativeScale,
                                             y: desired.y - source.y + shift.y / nativeScale)
                    if part == .core { relocation.x += (desired.x + shift.x / nativeScale) * (torsoWidth - 1) }
                    weaponSeats[slot] = WeaponSeat(textureKey: key, offset: relocation, muzzle: point(rosterPorts, key), depth: 0.18)
                }
            } else {
                var correction = offset(delta(pivots, to: equipped, from: stock, tag: slot.rawValue), by: shift)
                if torsoWidth != 1, part == .core, let weapon = loadout?[slot] {
                    let mount = ArmoryArt.mountKey(robot: robot, weapon: weapon, heading: heading)
                    if let donor = ArmoryArt.socket(in: mount, slot: slot)
                        ?? coreSocket(on: stock, tag: tag, nativeScale: nativeScale) {
                        let socket = fittedTorsoPoint(offset(donor, by: correction))
                        correction = CGPoint(x: socket.x - donor.x, y: socket.y - donor.y)
                    }
                }
                offsets[slot] = correction
            }
        }
        if let weapon = loadout?[.back], Self.needsRearMountArt(for: weapon),
           let back = stage[ChassisPart.back.rawValue],
           let socket = point(rosterSockets, backKey + "#back") ?? point(sockets, backKey + "#back") {
            let seat = weaponSeats[.back]
            let key = seat?.textureKey ?? ArmoryArt.mountKey(robot: robot, weapon: weapon, heading: heading)
            if let latch = point(sockets, key + "#back") ?? point(rosterSockets, key + "#back")
                ?? ArmoryArt.socket(in: key, slot: .back) {
                let socketOrigin = offset(upper, by: mountShift(.back), scale: scale)
                let root = offset(socketOrigin, by: socket, scale: scale * back.relativeScale)
                let local = offset(latch, by: seat?.offset ?? offsets[.back] ?? .zero)
                let end = offset(upper, by: local, scale: weaponScale)
                seatRearMount(from: root, to: end, scale: weaponScale, depth: depth + back.order)
            }
        }

        // Every removable arm is authored with its donor's original torso.
        // Match the root of its fixed axle, which stays inside the torso for
        // both light and heavy manipulators, instead of matching stock pivots.
        let donorCore = ChassisArt.partKey(robot: sourceRobot, module: ChassisBuild(robot: sourceRobot)[.core], heading: heading)
        let coreScale = core.hasPrefix("roster-part-") ? nativeScale : 1
        let arm = build[.arms]
        let showsShoulderCouplers = overdriveExpansion != nil && !phaseBlinkActive
        let useStockArms = usesRoster && usesIndependentFacing && arm.withFinish(nil) == initial[.arms]
            && build[.core].withFinish(nil) == initial[.core]
            && !build.hasBranch(.legs, .c)
        var armSockets: [MountSlot: CGPoint] = [:]
        var armAxles: [MountSlot: CGPoint] = [:]
        for slot in [MountSlot.armL, .armR] {
            let tag = "#" + slot.rawValue
            let fitted = loadout?[slot]
            let shoulder = point(shoulderRoots, core + tag) ?? point(pivots, core + tag) ?? .zero
            var move = displacement(slot.rawValue, power: powerOffset(core, slot.rawValue))
            // Shift the whole arm and its seat by the change at the fitted axle.
            let axleX = shoulder.x * nativeScale / coreScale + move.x
            move.x += axleX * (torsoWidth - 1)
            if showsShoulderCouplers || tracksArmAxles {
                armAxles[slot] = offset(offset(upper, by: move, scale: scale), by: shoulder,
                                       scale: weaponScale / coreScale)
            }
            if phaseBlinkActive {
                let origin = offset(upper, by: move, scale: scale)
                let drawingScale = scale * (stage["core"]?.relativeScale ?? 1)
                phaseBlinkPivots[PhaseBlinkGroup(mount: slot)] = offset(origin, by: shoulder, scale: drawingScale)
            }
            if useStockArms {
                let root = "roster-arm-\(robot.rawValue)-\(slot.rawValue)-\(heading)"
                let drawingScale = scale / CGFloat(initial.form.scale)
                let seatScale = drawingScale / weaponScale
                let armOrigin = offset(upper, by: move, scale: scale)
                let armShift = CGPoint(x: move.x / nativeScale, y: move.y / nativeScale)
                offsets[slot] = armShift
                if let fitted {
                    let mount = ArmoryArt.mountKey(robot: sourceRobot, weapon: fitted, heading: heading)
                    let weaponKey = "chassis-weapon-" + mount.dropFirst("armory-mount-".count)
                    let key = root + fitted.weapon.wristProfile.armLayerSuffix
                    if Self.frame(named: key) != nil, Self.frame(named: weaponKey) != nil,
                       let hands = point(rosterSockets, key + tag),
                       let seat = point(sockets, weaponKey + tag) ?? point(rosterSockets, weaponKey + tag) {
                        let socket = offset(armShift, by: hands, scale: seatScale)
                        armSockets[slot] = socket
                        let relocation = CGPoint(x: socket.x - seat.x, y: socket.y - seat.y)
                        let order = depthOffset(key)
                        let companion = MountedArm(textureKey: key, origin: armOrigin, scale: drawingScale, depth: order,
                                                   rarity: nil, finish: arm.finish)
                        weaponSeats[slot] = WeaponSeat(textureKey: weaponKey, offset: relocation,
                                                       muzzle: point(ports, weaponKey) ?? point(rosterPorts, weaponKey),
                                                       depth: order + 0.016, arm: companion)
                        continue
                    }
                } else if Self.frame(named: root) != nil {
                    stage[slot.rawValue] = Layer(key: root, shift: armOrigin, order: depthOffset(root), edition: nil,
                                                finish: arm.finish, relativeScale: drawingScale / scale)
                    customArms.insert(slot)
                    if let hands = point(rosterSockets, root + tag) {
                        armSockets[slot] = offset(armShift, by: hands, scale: seatScale)
                    }
                    continue
                }
            }
            let joint: CGPoint
            if let actual = point(shoulderRoots, core + tag), let donor = point(shoulderRoots, donorCore + tag) {
                joint = CGPoint(x: actual.x / coreScale - donor.x, y: actual.y / coreScale - donor.y)
            } else {
                joint = delta(pivots, to: core, from: donorCore, tag: slot.rawValue)
            }
            let armShift = offset(joint, by: CGPoint(x: move.x / nativeScale, y: move.y / nativeScale))
            offsets[slot] = armShift
            let token = "\(arm.rank)\(arm.branch?.rawValue ?? "")"
            let plain = "chassis-arm-\(sourceRobot.rawValue)-\(token)-\(slot.rawValue)-\(heading)"
            let armRoot = build.hasBranch(.legs, .c) ? plain + "-spider" : plain
            let armKey: String
            if let fitted {
                let mount = ArmoryArt.mountKey(robot: sourceRobot, weapon: fitted, heading: heading)
                let weaponKey = "chassis-weapon-" + mount.dropFirst("armory-mount-".count)
                let style = fitted.weapon.wristProfile.armLayerSuffix
                // A missing equipped sleeve must never put the bare hand under a module.
                let armed = [armRoot + style, plain + style]
                guard ChassisArt.frame(named: weaponKey) != nil,
                      let seated = armed.first(where: { ChassisArt.frame(named: $0) != nil }),
                      let hands = point(sockets, seated + "#" + slot.rawValue),
                      let seat = point(sockets, weaponKey + "#" + slot.rawValue) else { continue }
                armKey = seated
                armSockets[slot] = offset(armShift, by: hands)
                let relocation = offset(armShift, by: CGPoint(x: hands.x - seat.x, y: hands.y - seat.y))
                let armDepth = depthOffset(armKey)
                let companion = MountedArm(textureKey: armKey, origin: offset(upper, by: armShift, scale: weaponScale),
                                           scale: weaponScale, depth: armDepth, rarity: arm.edition?.rarity, finish: arm.finish)
                weaponSeats[slot] = WeaponSeat(textureKey: weaponKey, offset: relocation, muzzle: point(ports, weaponKey),
                                               depth: armDepth + 0.016, arm: companion)
                continue
            } else {
                let keys = poseSuffixes.map { armRoot + $0 } + [armRoot, plain]
                guard let empty = keys.first(where: { ChassisArt.frame(named: $0) != nil }) else { continue }
                armKey = empty
                customArms.insert(slot)
                if let socket = point(sockets, armKey + tag) { armSockets[slot] = offset(armShift, by: socket) }
            }
            stage[slot.rawValue] = Layer(key: armKey, shift: offset(upper, by: armShift, scale: weaponScale),
                                        order: depthOffset(armKey), edition: arm.edition?.rarity, finish: arm.finish, relativeScale: nativeScale)
        }

        if torsoWidth != 1 {
            for id in [ChassisPart.core.rawValue, "form", "launcherSaddle"] {
                guard var layer = stage[id] else { continue }
                layer.shift = fittedTorsoPoint(layer.shift, centerX: upper.x)
                layer.widthScale = torsoWidth
                stage[id] = layer
            }
        }
        if build.hasBranch(.core, .b), let torso = stage[ChassisPart.core.rawValue],
           torso.finish == nil || Self.coreFrames[torso.appearance] == nil,
           let front = coreSocket(on: core, tag: "#chest", nativeScale: nativeScale) {
            let radiator = phoenixRadiator ?? PhoenixRadiatorArt()
            if phoenixRadiator == nil {
                phaseBlinkLayer(for: .core).content.addChild(radiator)
                phoenixRadiator = radiator
            }
            let baked = torso.key.hasSuffix("-overdrive")
                ? (powerOffset(core, "chest") ?? powerOffset(core) ?? .zero) : .zero
            let frontAnchor = offset(offset(torso.shift, by: front, scale: weaponScale), by: baked, scale: scale)
            let seat = fittedTorsoPoint(frontAnchor, centerX: torso.shift.x)
            radiator.zPosition = depth + torso.order + 0.001
            radiator.pose(at: seat, heading: heading, rank: build[.core].rank,
                          scale: projectLift(1) / cos(0.42), widthScale: torsoWidth)
        }
        if showsShoulderCouplers, let torso = stage[ChassisPart.core.rawValue] {
            for (slot, armAxle) in armAxles {
                let tag = "#" + slot.rawValue
                guard let socket = point(shoulderRoots, core + tag),
                      let armOrder = weaponSeats[slot]?.arm?.depth ?? stage[slot.rawValue]?.order else { continue }
                let inner = CGPoint(x: torso.shift.x + socket.x * scale * torso.relativeScale * torsoWidth,
                                    y: torso.shift.y + socket.y * scale * torso.relativeScale)
                let coupler = shoulderCouplers[slot] ?? MountCouplerArt()
                if shoulderCouplers[slot] == nil {
                    phaseBlinkLayer(for: .core).content.addChild(coupler)
                    shoulderCouplers[slot] = coupler
                }
                coupler.zPosition = depth + min(torso.order, armOrder) - 0.001
                coupler.seat(from: inner, to: armAxle, scale: weaponScale, halfWidth: arm.branch == .a ? 2.2 : 1.65)
            }
        }
        if phaseBlinkActive {
            // These are the four source model joints. Arm pivots above come
            // from the fitted torso's actual shoulder roots.
            func pivot(forward: Double, height: Double, facing: Int, at origin: CGPoint) -> CGPoint {
                let angle = Double(facing) * .pi / 4
                let forward = projectLift(forward) / CGFloat(cos(0.42))
                return CGPoint(x: origin.x + forward * cos(angle),
                               y: origin.y + forward * sin(angle) * sin(0.42) + projectLift(height))
            }
            phaseBlinkPivots[.legs] = pivot(forward: 2, height: 8, facing: legFacing, at: offset(legOrigin, by: bodyLift))
            phaseBlinkPivots[.back] = pivot(forward: -10, height: 28, facing: heading, at: stage["back"]?.shift ?? upper)
            let coreOrigin = stage["core"]?.shift ?? upper
            let corePivot = pivot(forward: 6, height: 24, facing: heading, at: coreOrigin)
            phaseBlinkPivots[.core] = fittedTorsoPoint(corePivot, centerX: coreOrigin.x)
            phaseBlinkPivots[.head] = pivot(forward: 5, height: 39, facing: headHeading ?? heading, at: stage["head"]?.shift ?? headOrigin)
        }
        display(stage, depth: depth, scale: scale, texture: texture)
        let relevantPorts = ["eyeL", "eyeR", "hackEmitter", "repulsorL", "repulsorR", "cascadeEmitter",
                             "slowFieldEmitter", "cryoFieldPort"]
        let armKey = ChassisArt.partKey(robot: sourceRobot, module: build[.arms], heading: heading)
        let portLayers: [(String, String, Int?)] = [(headKey, "head", headHeading), (armKey, "core", nil),
                                                     (backKey, "back", nil), (core, "core", nil)]
        for key in relevantPorts {
            for (layer, group, facing) in portLayers {
                let source = layer.hasSuffix("-half") ? Self.halfHeadEmitters : ports
                if let relative = HeadRigArt.port(key, in: layer) ?? point(source, layer + "#" + key) {
                    let shift = displacement(group, at: facing, power: powerOffset(layer, key) ?? powerOffset(layer))
                    let portScale = layer.hasPrefix("roster-part-") ? scale : weaponScale
                    let origin = group == "head" ? headOrigin : upper
                    let point = offset(offset(origin, by: relative, scale: portScale), by: shift, scale: scale)
                    emitters[key] = layer == core ? fittedTorsoPoint(point, centerX: upper.x) : point
                    break
                }
            }
            if emitters[key] == nil, !isSerpentine, let relative = point(ports, legKey + "#" + key) {
                emitters[key] = offset(legOrigin, by: relative, scale: weaponScale)
            }
        }
        for index in 0..<6 {
            let key = "mg\(index)"
            let side: MountSlot = index.isMultiple(of: 2) ? .armR : .armL
            if let relative = point(ports, armKey + "#" + key) {
                let anchor = offset(relative, by: offsets[side] ?? .zero)
                emitters[key] = offset(upper, by: anchor, scale: weaponScale)
            }
        }
        if let left = emitters["repulsorL"], let right = emitters["repulsorR"] {
            emitters["repulsorEmitter"] = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
        }
        emitters["cryoFieldEmitter"] = emitters["cryoFieldPort"]
        return Layout(upperOrigin: upper, scale: weaponScale, offsets: offsets, customArms: customArms,
                      weapons: weaponSeats, usesNeutralMountPose: true, armSockets: armSockets,
                      coreSockets: coreSockets, armAxles: armAxles)
    }

    func applyPhaseBlink(_ pose: PhaseBlinkArt.Pose) -> [PhaseBlinkGroup: CGPoint] {
        for (group, layer) in phaseBlinkLayers {
            guard let pivot = phaseBlinkPivots[group], let transform = pose.transforms[group] else { continue }
            layer.apply(transform, around: pivot)
        }
        for (layer, node) in layers {
            guard let group = PhaseBlinkGroup(chassisLayer: layer), let pivot = phaseBlinkPivots[group],
                  let transform = pose.transforms[group] else { continue }
            node.zPosition += transform.depthCorrection(at: node.position, around: pivot)
            if layer == ChassisPart.core.rawValue, let radiator = phoenixRadiator, !radiator.isHidden {
                radiator.zPosition = node.zPosition + 0.001
            }
        }
        if let mount = rearMountArt, !mount.isHidden,
           let pivot = phaseBlinkPivots[.back], let transform = pose.transforms[.back] {
            mount.zPosition += transform.depthCorrection(at: mount.position, around: pivot)
        }
        if let pivot = phaseBlinkPivots[.legs], let transform = pose.transforms[.legs] {
            let articulatedLegs: [SKNode?] = [spiderMounted ? spiderArt : nil, tailArt]
            for node in articulatedLegs.compactMap({ $0 }) where !node.isHidden {
                node.zPosition += transform.depthCorrection(at: node.position, around: pivot)
            }
        }
        phaseBlinkApplied = true
        return phaseBlinkPivots
    }

    var assemblyPivots: [PhaseBlinkGroup: CGPoint] { phaseBlinkPivots }

    var rigDrawingRoots: [SKNode] {
        phaseBlinkLayers.values.map(\.root) + layers.values.filter { $0.parent === self }
    }

    func setRigVisible(_ visible: Bool) {
        for layer in phaseBlinkLayers.values { layer.root.isHidden = !visible }
        for (id, sprite) in layers where PhaseBlinkGroup(chassisLayer: id) == nil { sprite.isHidden = !visible }
    }

    func setAssemblyAppearance(_ opacity: [PhaseBlinkGroup: CGFloat]) {
        for (group, layer) in phaseBlinkLayers {
            let alpha = opacity[group] ?? 0
            layer.root.isHidden = alpha <= 0
            layer.root.alpha = alpha
        }
    }

    private func phaseBlinkLayer(for group: PhaseBlinkGroup) -> PhaseBlinkArt.Layer {
        if let layer = phaseBlinkLayers[group] { return layer }
        let layer = PhaseBlinkArt.Layer()
        addChild(layer.root)
        phaseBlinkLayers[group] = layer
        return layer
    }

    private func goliathNeck(build: ChassisBuild, torsoHeading: Int, head: HeadFacing?) -> (facing: HeadFacing, lift: Double) {
        let core = build[.core]
        var halfWidth: Double
        if core.rank < 3 { halfWidth = [9.5, 10.4, 11.3][core.rank] }
        else if core.branch == .a {
            halfWidth = 13.2 + Double(core.rank - 3) * 1.3
            if build.hasBranch(.legs, .e) { halfWidth *= 0.84 }
        } else { halfWidth = 11.8 + Double(core.rank - 3) * 0.5 }
        halfWidth *= sqrt(robot.prototype.buildScale)

        func unit(_ value: Double) -> Double { max(0, min(1, value)) }
        let visibleTorso = Double(torsoHeading) * .pi / 4
        let torso = head?.torsoAngle ?? visibleTorso
        let delta = (head?.angle ?? torso) - torso
        let yaw = atan2(sin(delta), cos(delta))
        let closeShoulders = unit((15 - halfWidth) / 2)
        let turn = yaw + (0.39 * tanh(yaw / 0.39) - yaw) * closeShoulders
        let angle = abs(turn)
        let idleClearance = unit((11 - halfWidth) / 0.95)
        let turnClearance = unit((12.3 - halfWidth) / 2.3)
        let mountingHeight = 1.15 * (idleClearance + (turnClearance - idleClearance) * unit(angle / 0.22))
        let wideLift = 0.65 * min(2 * abs(yaw), 1)
        let narrowLift = 4.8 * sin(angle)
        let lift = mountingHeight + wideLift + (narrowLift - wideLift) * closeShoulders
        // Tight shoulders follow the visible torso detent. A wider core keeps the
        // independently aimed head even while the eight-frame torso catches up.
        let torsoError = atan2(sin(torso - visibleTorso), cos(torso - visibleTorso))
        return (HeadFacing(angle: visibleTorso + turn + torsoError * (1 - closeShoulders)), lift)
    }

    private func torsoWidthScale(for build: ChassisBuild, heading: Int) -> CGFloat {
        let legs = build[.legs]
        if build.hasBranch(.core, .a) || (robot == .goliath && (legs.rank < 3 || legs.branch == .a)) { return 1 }
        // The width reads most strongly head-on. Keep the depth of the profile in a side view.
        let facing = heading & 3
        let projection: CGFloat = [0.35, 0.82, 1, 0.82][facing]
        let reduction: CGFloat = robot == .osa ? 0.17 : 0.12
        return 1 - reduction * projection
    }

    private func coreSocket(on part: String, tag: String, nativeScale: CGFloat) -> CGPoint? {
        point(rosterSockets, part + tag).map { CGPoint(x: $0.x / nativeScale, y: $0.y / nativeScale) }
            ?? point(sockets, part + tag)
    }

    private func installedRosterSocket(for weapon: EquippedWeapon, heading: Int, selectedHost: String, stockHost: String,
                                       initialFormScale: CGFloat, nativeScale: CGFloat, donorSeat: CGPoint) -> CGPoint {
        let slot = weapon.slot
        let tag = "#" + slot.rawValue
        if selectedHost == stockHost {
            let fit = "roster-body-\(robot.rawValue)-\(heading)" + tag + "#" + (weapon.evolution?.rawValue ?? weapon.weapon.rawValue)
            if let installed = point(rosterFits, fit) {
                let stockScale = nativeScale * initialFormScale
                return CGPoint(x: installed.x / stockScale, y: installed.y / stockScale)
            }
        }
        guard let empty = coreSocket(on: selectedHost, tag: tag, nativeScale: nativeScale) else { return donorSeat }
        // The source chest latch always extends by the same amount when filled.
        // Transfer this authored shift to the selected core, including new cores.
        if slot == .chest {
            let donor = ChassisArt.partKey(robot: .iskra, module: ChassisBuild(robot: .iskra)[.core], heading: heading)
            if let donorEmpty = point(sockets, donor + tag) {
                return CGPoint(x: empty.x + donorSeat.x - donorEmpty.x, y: empty.y + donorSeat.y - donorEmpty.y)
            }
        }
        return empty
    }

    private func rearRailFit(_ loadout: RobotLoadout?) -> RearRailFit? {
        guard loadout?[.back]?.weapon == .rail, loadout?[.shR] != nil else { return nil }
        return loadout?[.shL] == nil ? .rightShoulder : .centered
    }

    private static func needsRearMountArt(for weapon: EquippedWeapon) -> Bool {
        weapon.weapon == .mines || weapon.weapon == .nanites
    }

    private func seatRearMount(from root: CGPoint, to latch: CGPoint, scale: CGFloat, depth: CGFloat) {
        let mount = rearMountArt ?? MountCouplerArt()
        if rearMountArt == nil {
            phaseBlinkLayer(for: .back).content.addChild(mount)
            rearMountArt = mount
        }
        mount.zPosition = depth + 0.006
        mount.seat(from: root, to: latch, scale: scale)
    }

    private func railSeat(_ weapon: EquippedWeapon, donor: RobotID, heading: Int, at target: CGPoint) -> WeaponSeat? {
        let mount = ArmoryArt.mountKey(robot: donor, weapon: weapon, heading: heading)
        let key = "chassis-weapon-" + mount.dropFirst("armory-mount-".count)
        let tag = key + "#back"
        guard Self.frame(named: key) != nil,
              let source = point(rosterSockets, tag) ?? point(rightRailSeats, tag) else { return nil }
        let offset = CGPoint(x: target.x - source.x, y: target.y - source.y)
        let muzzle = point(rosterPorts, key) ?? point(rightRailMuzzles, key)
        return WeaponSeat(textureKey: key, offset: offset, muzzle: muzzle, depth: 0.18)
    }

    private func renderArmoryRightRail(_ loadout: RobotLoadout?, at ground: CGPoint, heading: Int,
                                       poseSuffixes: [String], depth: CGFloat,
                                       texture: (String) -> SKTexture?) -> Layout? {
        let root = ArmoryArt.bodyKey(robot: robot, heading: heading) + "-right-rail"
        guard let weapon = loadout?[.back],
              let key = (poseSuffixes + [""]).map({ root + $0 }).first(where: { Self.rightRailPatches[$0] != nil }),
              let target = point(rightRailSeats, key), let rail = railSeat(weapon, donor: robot, heading: heading, at: target) else { return nil }
        display(["body": Layer(key: key, shift: ground, order: 0, edition: nil)], depth: depth, scale: 1, texture: texture)
        return Layout(upperOrigin: ground, scale: 1, offsets: [:], customArms: [], weapons: [.back: rail])
    }

    private func renderRoster(_ loadout: RobotLoadout?, at ground: CGPoint, heading: Int, poseSuffixes: [String], depth: CGFloat,
                              texture: (String) -> SKTexture?) -> Layout? {
        let root = "roster-body-\(robot.rawValue)-\(heading)"
        guard let loadout, let pose = (poseSuffixes + [""]).first(where: { Self.rosterFrames[root + $0] != nil }) else {
            hideRig()
            return nil
        }
        let body = root + pose
        let mountedBody: String
        switch rearRailFit(loadout) {
        case .centered: mountedBody = root + "-center-rail" + pose
        case .rightShoulder: mountedBody = root + "-right-rail" + pose
        case nil: mountedBody = body
        }
        let installedRail = point(rearMountSeats, mountedBody) ?? point(rightRailSeats, mountedBody)
        let weaponScale = rosterScales[robot.rawValue]?.first ?? 1
        var stage = ["body": Layer(key: installedRail == nil ? body : mountedBody, shift: ground, order: 0, edition: nil)]
        var arms = Set<MountSlot>()
        var seats: [MountSlot: WeaponSeat] = [:]
        for slot in MountSlot.allCases {
            let isArm = slot == .armL || slot == .armR
            var target: CGPoint?
            var weaponDepth: CGFloat = 0.18
            var artShift = CGPoint.zero
            var companion: MountedArm?
            let equipment = loadout[slot]
            if isArm {
                arms.insert(slot)
                let armRoot = "roster-arm-\(robot.rawValue)-\(slot.rawValue)-\(heading)"
                let key: String
                if let equipment {
                    key = armRoot + equipment.weapon.wristProfile.armLayerSuffix
                    artShift = point(motion, body + "#" + slot.rawValue) ?? .zero
                    target = point(rosterSockets, key + "#" + slot.rawValue)
                } else {
                    key = Self.rosterFrames[armRoot + pose] != nil ? armRoot + pose : armRoot
                }
                let order = (rosterDepths[key]?.first ?? 0) * 0.002 + 0.03
                let armOrigin = offset(ground, by: artShift)
                stage[slot.rawValue] = Layer(key: key, shift: armOrigin, order: order, edition: nil)
                if equipment != nil {
                    companion = MountedArm(textureKey: key, origin: armOrigin, scale: 1, depth: order, rarity: nil)
                }
                weaponDepth = order + 0.014
            }
            guard let equipment else { continue }
            let mount = ArmoryArt.mountKey(robot: .iskra, weapon: equipment, heading: heading)
            let key = "chassis-weapon-" + mount.dropFirst("armory-mount-".count)
            let tag = "#" + slot.rawValue
            if slot == .back, let installedRail {
                target = installedRail
            } else if !isArm {
                let fit = root + tag + "#" + (equipment.evolution?.rawValue ?? equipment.weapon.rawValue)
                target = point(rosterFits, fit) ?? point(rosterSockets, root + tag)
                artShift = delta(rosterPivots, to: body, from: root, tag: slot.rawValue)
            }
            guard let target, let source = point(sockets, key + tag) ?? point(rosterSockets, key + tag),
                  Self.frame(named: key) != nil else { continue }
            if companion != nil { stage.removeValue(forKey: slot.rawValue) }
            let shift = offset(target, by: artShift)
            let mountOffset = CGPoint(x: shift.x / weaponScale - source.x, y: shift.y / weaponScale - source.y)
            seats[slot] = WeaponSeat(textureKey: key, offset: mountOffset, muzzle: point(ports, key) ?? point(rosterPorts, key),
                                      depth: weaponDepth, arm: companion)
            if slot == .back, Self.needsRearMountArt(for: equipment),
               let socket = point(rosterSockets, body + tag) ?? point(rosterSockets, root + tag) {
                seatRearMount(from: offset(ground, by: socket), to: offset(ground, by: shift), scale: weaponScale, depth: depth)
            }
        }
        display(stage, depth: depth, scale: 1, texture: texture)
        return Layout(upperOrigin: ground, scale: weaponScale, offsets: [:], customArms: arms, weapons: seats)
    }

    private func display(_ stage: [String: Layer], depth: CGFloat, scale: CGFloat, texture: (String) -> SKTexture?) {
        for (id, layer) in stage {
            let appearance = layer.appearance
            let fitted = layer.finish == nil ? nil : Self.coreFrames[appearance]
            guard let frame = fitted?.pose ?? Self.frame(named: layer.key) else { continue }
            let node = layers[id] ?? SKSpriteNode()
            if layers[id] == nil {
                layers[id] = node
                let parent = PhaseBlinkGroup(chassisLayer: id).map { phaseBlinkLayer(for: $0).content } ?? self
                parent.addChild(node)
            }
            if layerKeys[id] != appearance {
                layerKeys[id] = appearance
                let helmet = id == ChassisPart.head.rawValue ? HeadRigArt.texture(named: layer.key, finish: layer.finish) : nil
                let skin = helmet ?? Self.editionTexture(for: layer.key, rarity: layer.edition, finish: layer.finish)
                node.texture = skin ?? (Self.rightRailPatches[layer.key] == nil
                    ? texture(layer.key) : repairedBody(named: layer.key, frame: frame))
                node.size = CGSize(width: frame.width, height: frame.height)
                node.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                node.color = .white
                node.colorBlendFactor = 0
            }
            let drawingScale = scale * layer.relativeScale
            let widthScale = drawingScale * layer.widthScale
            node.position = CGPoint(x: layer.shift.x + frame.width * (0.5 - frame.anchorX) * widthScale,
                                    y: layer.shift.y + frame.height * (0.5 - frame.anchorY) * drawingScale)
            node.xScale = widthScale
            node.yScale = drawingScale
            node.zRotation = 0
            node.zPosition = depth + layer.order
        }
        for id in layers.keys where stage[id] == nil {
            layers.removeValue(forKey: id)?.removeFromParent()
            layerKeys.removeValue(forKey: id)
        }
    }

    private func repairedBody(named key: String, frame: ArmoryFrame) -> SKTexture? {
        if let cached = repairedBodies.object(forKey: key as NSString) { return cached }
        let donor = key.replacingOccurrences(of: "-right-rail", with: "")
        guard let offsets = Self.rightRailPatches[key], offsets.count == 4,
              let base = UIImage(named: donor), let basePixels = base.cgImage,
              let patch = UIImage(named: key), let patchPixels = patch.cgImage else { return nil }
        // The source exporter records integer positions in the original @3× canvas.
        let width = Int((frame.width * 3).rounded()), height = Int((frame.height * 3).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { drawing in
            let original = CGRect(x: offsets[0], y: offsets[1], width: CGFloat(basePixels.width), height: CGFloat(basePixels.height))
            let replacement = CGRect(x: offsets[2], y: offsets[3], width: CGFloat(patchPixels.width), height: CGFloat(patchPixels.height))
            base.draw(in: original)
            drawing.cgContext.clear(replacement)
            patch.draw(in: replacement)
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        repairedBodies.setObject(texture, forKey: key as NSString, cost: width * height * 4)
        return texture
    }

    func renderAllies(_ allies: [ChassisAllyState], previous: [ChassisAllyState], fraction: CGFloat,
                      viewport: CGRect, reduceMotion: Bool, cameraScale: CGFloat, hacker: WeaponStats?,
                      depth: (CGPoint) -> CGFloat, decoy: (Double) -> HeroProjection?,
                      texture: (String) -> SKTexture?) {
        let prior = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, project($0.position)) })
        let life = hacker?.number("life") ?? 0
        let expiry = life > 0 ? CGFloat((hacker?.number("blastLead") ?? 0) / life) : 0
        var visible = Set<Int>()
        for ally in allies {
            let end = project(ally.position)
            let start = prior[ally.id] ?? end
            let origin = CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            let onscreen = viewport.insetBy(dx: -60, dy: -60).contains(origin)
            // There is at most one decoy. Keep its original projection when
            // the player briefly leaves the viewport and changes equipment.
            guard onscreen || ally.kind == .decoy else { continue }
            visible.insert(ally.id)
            let radius = CGFloat(ally.radius)
            let nodes = fieldAllies[ally.id] ?? AllyNodes()
            let warning = ally.stage == .warning
            let quietDecoy = ally.kind == .decoy && !warning
            let accent = ally.kind == .decoy
                ? UIColor.iskra(warning ? 0xFFD49D : 0x96D8FF)
                : (UIColor.iskraHex(ally.colorHex) ?? .iskraCyan)
            if fieldAllies[ally.id] == nil {
                fieldAllies[ally.id] = nodes
                addChild(nodes)
                nodes.body.anchorPoint = CGPoint(x: 0.5, y: 0.27)
                nodes.body.size = CGSize(width: radius * 3.4, height: radius * 3.4)
                switch ally.kind {
                case .hacked(let kind):
                    nodes.body.texture = texture("enemy-\(kind.rawValue)") ?? texture("enemy-skitter")
                    let badge = HackerBadge()
                    badge.zPosition = 0.05
                    nodes.addChild(badge)
                    nodes.badge = badge
                case .decoy:
                    if let image = decoy(ally.heading),
                       let layout = DecoyLayout(bounds: image.bounds, radius: radius) {
                        nodes.replica = layout
                        nodes.body.texture = image.texture
                        nodes.body.size = CGSize(width: image.size.width * layout.scale,
                                                 height: image.size.height * layout.scale)
                        nodes.body.anchorPoint = image.anchor
                    } else {
                        nodes.body.texture = texture("robot-\(robot.rawValue)")
                    }
                }
                nodes.maximum.strokeColor = UIColor.black.withAlphaComponent(0.88)
                nodes.maximum.lineWidth = 3.2
                nodes.health.lineWidth = 1.7
            }
            nodes.isHidden = !onscreen
            guard onscreen else { continue }
            nodes.position = origin
            nodes.zPosition = depth(origin)
            // Cancel the body's depth so the ally footprint stays below actor shadows.
            nodes.marker.zPosition = -nodes.zPosition
            let lift = ally.stage == .landing && !reduceMotion ? 28 * (1 - CGFloat(ally.phaseProgress)) : 0
            nodes.body.position.y = lift + (nodes.replica?.offset ?? 0)
            nodes.body.xScale = nodes.replica == nil && cos(ally.heading) < 0 ? -1 : 1
            nodes.body.color = warning ? .iskra(0xFFAD75) : accent
            // The marker carries the friendly tint. Preserve the graphite
            // facets until the detonation warning.
            nodes.body.colorBlendFactor = warning ? 0.46 : (ally.kind == .decoy ? 0 : 0.54)
            let reach = radius * (warning ? 1.45 + CGFloat(ally.phaseProgress) * 0.4 : 1.23)
            nodes.marker.path = CGPath(ellipseIn: CGRect(x: -reach, y: -reach * groundScale, width: 2 * reach,
                                                        height: 2 * reach * groundScale), transform: nil)
            nodes.marker.fillColor = accent.withAlphaComponent(warning ? 0.13 : 0.08)
            nodes.marker.strokeColor = warning ? .iskra(0xFFD49D) : accent.withAlphaComponent(quietDecoy ? 0.69 : 1)
            nodes.marker.lineWidth = warning ? 2 : (quietDecoy ? 1.12 : 1.25)
            let health = CGFloat(max(0, min(1, ally.health / max(1, ally.maxHealth))))
            if let badge = nodes.badge {
                let remaining = 1 - CGFloat(max(0, min(1, ally.phaseProgress)))
                let scale = max(0.5, cameraScale)
                badge.setScale(scale)
                badge.position.y = radius * 1.75 + 7 + 5 * scale
                badge.update(health: health, remaining: remaining, expiring: warning || remaining <= expiry)
            } else {
                let above = nodes.replica?.bar ?? (nodes.body.size.height * (1 - nodes.body.anchorPoint.y) + 4)
                let y = nodes.body.position.y + above
                nodes.maximum.path = bar(from: -radius, to: radius, y: y)
                nodes.health.path = bar(from: -radius, to: radius * (2 * health - 1), y: y)
                nodes.health.strokeColor = quietDecoy ? .iskra(0xAEE6FC) : accent
            }
        }
        for id in fieldAllies.keys where !visible.contains(id) { fieldAllies.removeValue(forKey: id)?.removeFromParent() }
    }

    private func bar(from x: CGFloat, to end: CGFloat, y: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: end, y: y))
        return path
    }

    private func hideRig() {
        for node in layers.values { node.removeFromParent() }
        layers.removeAll(keepingCapacity: true)
        layerKeys.removeAll(keepingCapacity: true)
    }

    private func frameScale(_ scale: CGFloat, time: Double, reduceMotion: Bool) -> CGFloat {
        if scaledAt == nil { targetScale = scale; scaleFrom = scale }
        let eased = CGFloat(max(0, min(1, (time - (scaledAt ?? time)) / 0.28)))
        let current = scaleFrom + (targetScale - scaleFrom) * (1 - pow(1 - eased, 3))
        if targetScale != scale { scaledAt = time; targetScale = scale; scaleFrom = current }
        if scaledAt == nil { scaledAt = time }
        return reduceMotion ? scale : current
    }

    private func project(_ vector: Vector2) -> CGPoint {
        CGPoint(x: CGFloat(vector.x), y: CGFloat(vector.y) * groundScale)
    }

    private func depthOffset(_ key: String) -> CGFloat {
        let value = HeadRigArt.depth(named: key)
            ?? (key.hasSuffix("-half") ? Self.halfHeadDepths[key]?.first : depths[key]?.first ?? rosterDepths[key]?.first)
        return (value ?? 0) * 0.002
    }

    private func offset(_ origin: CGPoint, by delta: CGPoint, scale: CGFloat = 1) -> CGPoint {
        CGPoint(x: origin.x + delta.x * scale, y: origin.y + delta.y * scale)
    }

    private func delta(_ metrics: [String: [CGFloat]], to active: String, from stock: String, tag: String) -> CGPoint {
        guard let a = point(metrics, active + "#" + tag), let b = point(metrics, stock + "#" + tag) else { return .zero }
        return CGPoint(x: a.x - b.x, y: a.y - b.y)
    }

    private func point(_ metrics: [String: [CGFloat]], _ key: String) -> CGPoint? {
        guard let values = metrics[key], values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    private func load(_ name: String) -> [String: [CGFloat]] { Self.load(name) }

    private static func load(_ name: String) -> [String: [CGFloat]] {
        guard let data = NSDataAsset(name: name)?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [CGFloat]].self, from: data)) ?? [:]
    }
}
