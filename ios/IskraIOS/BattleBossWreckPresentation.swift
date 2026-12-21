import IskraCore
import SpriteKit
import UIKit

/// A physical component in the last displayed projection. Its texture is centered at `position`.
struct BossWreckPiece {
    let texture: SKTexture
    let position: CGPoint
    let size: CGSize
    let depth: CGFloat
    var launchOrigin: CGPoint? = nil
    var scatterRadius: CGFloat? = nil

    struct Face {
        let fillPath: CGPath
        var fill: CGColor? = nil
        var strokePath: CGPath? = nil
        var stroke: CGColor? = nil
        var lineWidth: CGFloat = 0
        var alpha: CGFloat = 1
    }

    /// Captures the already projected paths in their supplied depth order, only on defeat.
    @MainActor static func rasterized(faces: [Face], depth: CGFloat, origin: CGPoint = .zero) -> BossWreckPiece? {
        var bounds = CGRect.null
        for face in faces where face.alpha > 0 {
            if face.fill != nil { bounds = bounds.union(face.fillPath.boundingBoxOfPath) }
            if face.stroke != nil, face.lineWidth > 0 {
                let edge = (face.strokePath ?? face.fillPath).boundingBoxOfPath
                bounds = bounds.union(edge.insetBy(dx: -face.lineWidth / 2, dy: -face.lineWidth / 2))
            }
        }
        guard !bounds.isEmpty, !bounds.isInfinite,
              [bounds.minX, bounds.minY, bounds.width, bounds.height].allSatisfy(\.isFinite) else { return nil }
        bounds = bounds.insetBy(dx: -0.75, dy: -0.75)
        let texels = min(2, 128 / max(bounds.width, bounds.height))
        let width = max(1, Int(ceil(bounds.width * texels)))
        let height = max(1, Int(ceil(bounds.height * texels)))
        var pixels = Data(count: width * height * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                              | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: CGFloat(width) / bounds.width, y: -CGFloat(height) / bounds.height)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            context.setLineJoin(.round)
            context.setLineCap(.round)
            for face in faces where face.alpha > 0 {
                context.setAlpha(min(1, face.alpha))
                if let fill = face.fill {
                    context.setFillColor(fill)
                    context.addPath(face.fillPath)
                    context.fillPath()
                }
                if let stroke = face.stroke, face.lineWidth > 0 {
                    context.setStrokeColor(stroke)
                    context.setLineWidth(face.lineWidth)
                    context.addPath(face.strokePath ?? face.fillPath)
                    context.strokePath()
                }
            }
            return true
        }
        guard isDrawn else { return nil }
        let texture = SKTexture(data: pixels, size: CGSize(width: width, height: height))
        texture.filteringMode = .linear
        return BossWreckPiece(texture: texture, position: CGPoint(x: origin.x + bounds.midX, y: origin.y + bounds.midY),
                             size: bounds.size, depth: depth)
    }
}

/// Runs on the scene's visual clock so fragments pause with the rest of the fight.
@MainActor
final class BattleBossWreckPresentation: SKNode {
    static let duration = 1.9
    static let endingHold = ReactorBreak.hold
    static let maximumPieces = 32
    private static let maximumActivePieces = 64
    private static let maximumActiveWrecks = 18

    private struct Fragment {
        let sprite: SKSpriteNode
        let position: CGPoint
        let depth: CGFloat
        let travel: CGPoint
        let gravity: CGFloat
        let delay: CGFloat
        let turn: CGFloat
        let reach: CGFloat
    }

    private struct Blast {
        let plan: ReactorBreak
        let art: ReactorBreakArt
        let ground: CGPoint
        let center: CGPoint
        let depth: CGFloat
        let contacts: [Int]
    }

    private struct Wreck {
        let blast: Blast?
        let id: Int
        var start: Double
        let duration: Double
        let fragments: [Fragment]
    }

    private var active: [Wreck] = []
    private var idleSprites: [SKSpriteNode] = []
    private var idleBursts: [ReactorBreakArt] = []

    override init() {
        super.init()
        name = "boss-wreck-layer"
    }

    required init?(coder: NSCoder) { nil }

    var isActive: Bool { !active.isEmpty }
    var activeEventIDs: Set<Int> { Set(active.map(\.id)) }

    @discardableResult
    func begin(id: Int, pieces: [BossWreckPiece], origin: CGPoint, radius: CGFloat, time: Double,
               duration: Double? = nil, reactor: ReactorBreak? = nil) -> Bool {
        let lifespan = duration ?? (reactor == nil ? Self.duration : ReactorBreak.lifetime)
        guard time.isFinite, lifespan.isFinite, lifespan > 0, radius.isFinite, radius > 0,
              origin.x.isFinite, origin.y.isFinite else { return false }
        if active.contains(where: { $0.id == id }) { return true }
        let drawable = pieces.prefix(Self.maximumPieces).filter { piece in
            [piece.position.x, piece.position.y, piece.size.width, piece.size.height, piece.depth].allSatisfy(\.isFinite)
                && piece.size.width > 0 && piece.size.height > 0
        }
        guard reactor != nil || !drawable.isEmpty else { return false }
        var activePieces = active.reduce(0) { $0 + $1.fragments.count }
        while active.count >= Self.maximumActiveWrecks || activePieces + drawable.count > Self.maximumActivePieces {
            let oldest = active.removeFirst()
            activePieces -= oldest.fragments.count
            recycle(oldest)
        }
        let fragments = drawable.enumerated().map { index, piece in
            makeFragment(piece, id: id, index: index, origin: origin, radius: radius)
        }
        let blast: Blast?
        if let plan = reactor {
            // Derive the height from the last visible chest, ignoring detached
            // tools and low track plates. Off-screen deaths may have no mesh.
            let r = plan.radius
            let local = fragments.filter { abs($0.position.x-origin.x) < r * 1.15 && abs($0.position.y-origin.y) < r * 2.2 }
            let heights = local.map { $0.position.y - origin.y }.sorted()
            let lift = heights.isEmpty ? r*0.72 : min(r*1.35, max(r*0.35, heights[heights.count/2]))
            let center = CGPoint(x: origin.x, y: origin.y + lift)
            let depth = (local.map(\.depth).max() ?? 12) + 0.025
            var sides = [Int?](repeating: nil, count: 4)
            var scores = [CGFloat](repeating: 0, count: 4)
            for (i,piece) in fragments.enumerated() {
                let x = piece.position.x - center.x, y = piece.position.y - center.y
                let score = hypot(x,y)
                let sector = abs(x) > abs(y) ? (x < 0 ? 0 : 1) : (y > 0 ? 2 : 3)
                if score > scores[sector], score < 1.82*r {
                    sides[sector] = i
                    scores[sector] = score
                }
            }
            let art = idleBursts.popLast() ?? ReactorBreakArt()
            addChild(art)
            addChild(art.pressure)
            blast = Blast(plan: plan, art: art, ground: origin, center: center,
                          depth: depth, contacts: sides.compactMap { $0 })
        } else {
            blast = nil
        }
        active.append(Wreck(blast: blast, id: id, start: time, duration: lifespan, fragments: fragments))
        return true
    }

    /// A weapon reveal can freeze combat time. Age existing debris, and
    /// leave later kills on their own untouched simulation timestamps.
    func advanceHeldClock(by seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        for i in active.indices { active[i].start -= seconds }
    }

    func render(time: Double, viewport: CGRect, floor: CGFloat, heroDepth: CGFloat, reduceMotion: Bool) {
        if reduceMotion {
            clear()
            return
        }
        guard time.isFinite, isActive else { return }
        for wreck in active where time - wreck.start >= wreck.duration { recycle(wreck) }
        active.removeAll { time - $0.start >= $0.duration }
        for wreck in active {
            let state = wreck.blast?.plan.sample(at: time - wreck.start)
            let age = state?.ejection ?? CGFloat(max(0, time - wreck.start) / wreck.duration)
            for fragment in wreck.fragments {
                let delay = fragment.delay * (state == nil ? 1 : 0.37)
                let progress = min(1, max(0, (age - delay) / (1 - delay)))
                let ease = 1 - pow(1 - progress, 3)
                let x = fragment.position.x + fragment.travel.x * ease
                let y = fragment.position.y + fragment.travel.y * ease - fragment.gravity * progress * progress
                let sprite = fragment.sprite
                let size = 1 - 0.28 * progress
                let rotation = fragment.turn * progress
                sprite.position = CGPoint(x: x, y: y)
                sprite.zRotation = rotation
                sprite.xScale = size * (0.62 + 0.38 * abs(cos(rotation * 0.65)))
                sprite.yScale = size
                sprite.zPosition = min(fragment.depth, heroDepth - 0.08)
                sprite.alpha = (1 - progress * progress) * (state?.fade ?? 1)
                sprite.colorBlendFactor = (state?.charge ?? 0) * 0.33
                sprite.isHidden = !viewport.insetBy(dx: -fragment.reach, dy: -fragment.reach).contains(sprite.position)
            }
            if let blast = wreck.blast, let state {
                let margin = blast.plan.radius * 3.2
                let art = blast.art
                guard viewport.insetBy(dx: -margin, dy: -margin).contains(blast.center) else {
                    art.isHidden = true
                    art.pressure.isHidden = true
                    continue
                }
                art.zPosition = min(blast.depth, heroDepth - 0.055)
                art.render(plan: blast.plan, frame: state, seed: wreck.id, at: blast.center, ground: blast.ground,
                           floor: floor, contacts: blast.contacts.map { wreck.fragments[$0].sprite.position })
            }
        }
    }

    func clear() {
        for wreck in active { recycle(wreck) }
        active.removeAll(keepingCapacity: true)
    }

    private func makeFragment(_ piece: BossWreckPiece, id: Int, index: Int, origin: CGPoint, radius: CGFloat) -> Fragment {
        let first = Self.sample(id: id, index: index, salt: 0)
        let second = Self.sample(id: id, index: index, salt: 1)
        let third = Self.sample(id: id, index: index, salt: 2)
        let source = piece.launchOrigin ?? origin
        let spread = max(1, piece.scatterRadius ?? radius) * 1.5
        let dx = piece.position.x - source.x
        let dy = piece.position.y - source.y - spread * 0.35
        let length = max(spread * 0.10, hypot(dx, dy))
        let distance = spread * (0.6 + first * 0.9)
        let travel = CGPoint(x: dx / length * distance + (first - 0.5) * spread * 0.3,
                             y: dy / length * distance * 0.62 + spread * 0.5)
        let sprite = idleSprites.popLast() ?? SKSpriteNode()
        sprite.name = "boss-wreck-piece-\(id)-\(index)"
        sprite.texture = piece.texture
        sprite.color = .white
        sprite.colorBlendFactor = 0
        sprite.size = piece.size
        sprite.position = piece.position
        sprite.zPosition = piece.depth
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        sprite.zRotation = 0
        sprite.setScale(1)
        sprite.alpha = 1
        sprite.isHidden = false
        addChild(sprite)
        // Keep the starting pose intact, then stagger the rotation and drop like the web model.
        return Fragment(sprite: sprite, position: piece.position, depth: piece.depth, travel: travel, gravity: spread * 1.6,
                        delay: third * 0.22, turn: (4 + first * 6) * (second < 0.5 ? -1 : 1),
                        reach: hypot(piece.size.width, piece.size.height) / 2 + 1)
    }

    private func recycle(_ wreck: Wreck) {
        if let art = wreck.blast?.art {
            art.pressure.removeFromParent()
            art.removeFromParent()
            if idleBursts.count < 2 { idleBursts.append(art) }
        }
        for fragment in wreck.fragments {
            fragment.sprite.removeFromParent()
            fragment.sprite.texture = nil
            idleSprites.append(fragment.sprite)
        }
    }

    private static func sample(id: Int, index: Int, salt: UInt64) -> CGFloat {
        var code = UInt64(truncatingIfNeeded: id) &+ UInt64(index) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        code = (code ^ (code >> 30)) &* 0xBF58476D1CE4E5B9
        code = (code ^ (code >> 27)) &* 0x94D049BB133111EB
        return CGFloat((code ^ (code >> 31)) & 0xFFFF) / 65535
    }
}

/// A discharge follows actual departing plates. Pressure stays on the floor,
/// while the ignition, sparks and cooling shards stay at reactor height.
@MainActor
private final class ReactorBreakArt: SKNode {
    private let core = DetonationArt()
    private let echo = DetonationArt()
    private let charge = SKSpriteNode(texture: DetonationArt.bloom)
    private let wire = SKShapeNode()
    private let sheath = SKShapeNode()
    let pressure = SKShapeNode()

    override init() {
        super.init()
        name = "reactor-rupture"
        pressure.name = "reactor-ground-wave"
        pressure.zPosition = -9.32
        charge.blendMode = .add
        charge.colorBlendFactor = 1
        for (i, node) in [charge, core, echo, sheath, wire].enumerated() {
            node.zPosition = CGFloat(i) * 0.003
            addChild(node)
        }
        for node in [wire, sheath, pressure] {
            node.blendMode = .add
            node.fillColor = .clear
            node.lineCap = .round
            node.lineJoin = .round
        }
        wire.strokeColor = .white
        wire.lineWidth = 0.96
        sheath.lineWidth = 3.65
    }

    required init?(coder: NSCoder) { nil }

    func render(plan: ReactorBreak, frame: ReactorBreak.Frame, seed: Int, at center: CGPoint,
                ground: CGPoint, floor: CGFloat, contacts: [CGPoint]) {
        let r = plan.radius
        let cool = plan.fuel != .combustion
        let hue: UIColor = switch plan.fuel {
        case .frost: .iskra(0x38CFFF)
        case .combustion: .iskra(0xFF9441)
        case .induction: .iskra(0xAD78FF)
        }
        charge.isHidden = frame.charge <= 0
        if !charge.isHidden {
            charge.position = center
            charge.color = hue
            charge.alpha = 0.68 * frame.charge
            let flare = r * (0.32 + 2.45 * frame.charge)
            charge.size = CGSize(width: flare, height: flare * 0.88)
        }
        let current = frame.arc
        let connected = current > 0 && current < 1 && !contacts.isEmpty
        wire.isHidden = !connected
        sheath.isHidden = !connected
        if connected {
            let path = CGMutablePath()
            for (index, point) in contacts.enumerated() {
                let arc = DischargeArt(start: center, end: point, seed: seed &+ index &* 7, progress: current,
                                       strength: cool ? 1.04 : 0.73, quiet: false, crowded: true)
                guard arc.conductor.count >= 2 else { continue }
                path.addLines(between: arc.conductor)
                if plan.fuel == .induction {
                    for side in arc.forks where side.count > 1 { path.addLines(between: side) }
                }
            }
            wire.path = path
            sheath.path = path
            sheath.strokeColor = hue
            wire.alpha = min(1, current*13) * min(1, (1-current)*2.1)
            sheath.alpha = wire.alpha * 0.56
        }
        let bearing = Double(seed % 347) * 0.123
        pressure.isHidden = frame.shock <= 0 || frame.shock >= 0.999
        if !pressure.isHidden {
            let edge = CGMutablePath()
            let a = frame.shock
            let radius = r * (0.28 + 2.12*a)
            let base = CGFloat(bearing)
            for segment in 0..<6 {
                for step in 0...8 {
                    let axis = base + CGFloat(segment) * .pi / 3 + CGFloat(step) * (0.125-0.059*a)
                    let p = CGPoint(x: ground.x + radius * cos(axis), y: ground.y + floor * radius * sin(axis))
                    if step == 0 { edge.move(to: p) } else { edge.addLine(to: p) }
                }
            }
            pressure.path = edge
            pressure.lineWidth = 0.7 + (1-a) * 1.67
            pressure.strokeColor = hue
            pressure.alpha = 0.73 * sqrt(1-a)
        }
        core.isHidden = frame.burn <= 0 || frame.burn >= 1
        if !core.isHidden {
            core.sample(.reactor, at: center, radius: r*1.59, floor: floor, life: frame.burn,
                        seed: seed, angle: bearing, quiet: false, crowded: false,
                        exposure: 0.96, cool: cool, wave: false)
        }
        echo.isHidden = frame.echo <= 0 || frame.echo >= 1
        if !echo.isHidden {
            let foot = contacts.first ?? center
            let point = CGPoint(x: center.x + (foot.x-center.x)*0.63, y: center.y + (foot.y-center.y)*0.63)
            echo.sample(cool ? .plasma : .rocket, at: point, radius: r*0.83, floor: floor, life: frame.echo,
                        seed: seed &+ 31, angle: bearing + 1.2, quiet: false, crowded: true,
                        exposure: 0.78, cool: cool, wave: false)
        }
        isHidden = frame.echo >= 1
    }
}
