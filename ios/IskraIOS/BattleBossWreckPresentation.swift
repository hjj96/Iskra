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
    static let endingHold = 0.85
    static let maximumPieces = 32
    private static let maximumActivePieces = 64
    private static let maximumActiveWrecks = 18

    private struct Fragment {
        let sprite: SKSpriteNode
        let position: CGPoint
        let travel: CGPoint
        let gravity: CGFloat
        let delay: CGFloat
        let turn: CGFloat
        let reach: CGFloat
    }

    private struct Wreck {
        let id: Int
        let start: Double
        let duration: Double
        let fragments: [Fragment]
    }

    private var active: [Wreck] = []
    private var idleSprites: [SKSpriteNode] = []

    override init() {
        super.init()
        name = "boss-wreck-layer"
    }

    required init?(coder: NSCoder) { nil }

    var isActive: Bool { !active.isEmpty }
    var activeEventIDs: Set<Int> { Set(active.map(\.id)) }

    @discardableResult
    func begin(id: Int, pieces: [BossWreckPiece], origin: CGPoint, radius: CGFloat, time: Double,
               duration: Double? = nil) -> Bool {
        let lifespan = duration ?? Self.duration
        guard time.isFinite, lifespan.isFinite, lifespan > 0, radius.isFinite, radius > 0,
              origin.x.isFinite, origin.y.isFinite else { return false }
        if active.contains(where: { $0.id == id }) { return true }
        let drawable = pieces.prefix(Self.maximumPieces).filter { piece in
            [piece.position.x, piece.position.y, piece.size.width, piece.size.height, piece.depth].allSatisfy(\.isFinite)
                && piece.size.width > 0 && piece.size.height > 0
        }
        guard !drawable.isEmpty else { return false }
        var activePieces = active.reduce(0) { $0 + $1.fragments.count }
        while active.count >= Self.maximumActiveWrecks || activePieces + drawable.count > Self.maximumActivePieces {
            let oldest = active.removeFirst()
            activePieces -= oldest.fragments.count
            recycle(oldest)
        }
        let fragments = drawable.enumerated().map { index, piece in
            makeFragment(piece, id: id, index: index, origin: origin, radius: radius)
        }
        active.append(Wreck(id: id, start: time, duration: lifespan, fragments: fragments))
        return true
    }

    func render(time: Double, viewport: CGRect, reduceMotion: Bool) {
        if reduceMotion {
            clear()
            return
        }
        guard time.isFinite, isActive else { return }
        for wreck in active where time - wreck.start >= wreck.duration { recycle(wreck) }
        active.removeAll { time - $0.start >= $0.duration }
        for wreck in active {
            let age = CGFloat(max(0, time - wreck.start) / wreck.duration)
            for fragment in wreck.fragments {
                let progress = min(1, max(0, (age - fragment.delay) / (1 - fragment.delay)))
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
                sprite.alpha = 1 - progress * progress
                sprite.isHidden = !viewport.insetBy(dx: -fragment.reach, dy: -fragment.reach).contains(sprite.position)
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
        return Fragment(sprite: sprite, position: piece.position, travel: travel, gravity: spread * 1.6,
                        delay: third * 0.22, turn: (4 + first * 6) * (second < 0.5 ? -1 : 1),
                        reach: hypot(piece.size.width, piece.size.height) / 2 + 1)
    }

    private func recycle(_ wreck: Wreck) {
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
