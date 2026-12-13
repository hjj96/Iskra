import IskraCore
import SpriteKit

@MainActor
final class PhaseBlinkEffects: SKNode {
    private static let framesPerSecond = 30.0
    private static let frameCount = 32
    private static let frameSize = CGSize(width: 224, height: 180)
    private static let originAnchor = CGPoint(x: 0.5, y: 84.0 / 180)
    private static let endpointLimit = 8
    private static let markerDuration = 0.32

    private struct Endpoint {
        let startedAt: Double
        let point: CGPoint
        let mirrored: Bool
    }

    private struct Clip {
        let normal: [SKTexture]
        let additive: [SKTexture]
        let light: SKTexture
    }

    @MainActor private struct Layers {
        let normal: SKSpriteNode
        let additive: SKSpriteNode
        let light: SKSpriteNode

        func hide() {
            normal.isHidden = true
            additive.isHidden = true
            light.isHidden = true
        }
    }

    private let groundScale: CGFloat
    private var clip: Clip?
    private var endpoints: [Endpoint] = []
    private var layers: [Layers] = []
    private var markers: [SKShapeNode] = []
    private var lastBlink: Double?
    let speedLines = SKShapeNode()

    init(groundScale: CGFloat) {
        self.groundScale = groundScale
        super.init()
        speedLines.isHidden = true
        speedLines.strokeColor = UIColor.iskra(0xBFF6FF)
        speedLines.lineWidth = 1.2
        speedLines.zPosition = 90
    }

    required init?(coder: NSCoder) { nil }

    func prepare(texture: (String) -> SKTexture?) {
        guard clip == nil, let normal = texture("phase-blink-normal"),
              let additive = texture("phase-blink-additive"), let light = texture("phase-blink-light") else { return }
        func frames(_ sheet: SKTexture) -> [SKTexture] {
            (0..<Self.frameCount).map { index in
                let side = 1.0 / 6
                let tile = CGRect(x: CGFloat(index % 6) * side, y: CGFloat(5 - index / 6) * side,
                                  width: side, height: side)
                let image = SKTexture(rect: tile, in: sheet)
                image.filteringMode = .linear
                return image
            }
        }
        clip = Clip(normal: frames(normal), additive: frames(additive), light: light)
        SKTexture.preload([normal, additive, light]) { }
    }

    @discardableResult
    func render(split: PhaseBlinkSplit?, time: Double, viewport: CGRect, size: CGSize, motion: Bool,
                reduceMotion: Bool = false, cameraScale: CGFloat = 1) -> Bool {
        renderSpeedLines(motion && !reduceMotion ? split : nil, time: time, size: size)
        if let split, split.startedAt != lastBlink {
            lastBlink = split.startedAt
            endpoints.append(Endpoint(startedAt: split.startedAt, point: project(split.origin), mirrored: false))
            endpoints.append(Endpoint(startedAt: split.startedAt, point: project(split.destination), mirrored: true))
            if endpoints.count > Self.endpointLimit { endpoints.removeFirst(endpoints.count - Self.endpointLimit) }
        }
        let duration = reduceMotion ? Self.markerDuration : Double(Self.frameCount) / Self.framesPerSecond
        endpoints.removeAll { time - $0.startedAt >= duration }
        if reduceMotion {
            for layer in layers { layer.hide() }
            renderMarkers(time: time, viewport: viewport, cameraScale: cameraScale)
            return true
        }
        for marker in markers { marker.isHidden = true }
        guard let clip else { return false }
        let visible = viewport.insetBy(dx: -Self.frameSize.width / 2, dy: -96)
        var occupied = 0
        for endpoint in endpoints where visible.contains(endpoint.point) {
            let age = time - endpoint.startedAt
            guard age >= 0 else { continue }
            let frame = min(Self.frameCount - 1, Int(age * Self.framesPerSecond))
            if occupied == layers.count { layers.append(makeLayers()) }
            let layer = layers[occupied]
            occupied += 1
            layer.normal.texture = clip.normal[frame]
            layer.additive.texture = clip.additive[frame]
            layer.light.texture = clip.light
            for sprite in [layer.normal, layer.additive, layer.light] {
                sprite.position = endpoint.point
                sprite.xScale = endpoint.mirrored ? -1 : 1
                sprite.isHidden = false
            }
            layer.light.alpha = CGFloat(max(0, 1 - (age + 1.0 / 60) / 0.28))
        }
        for layer in layers.dropFirst(occupied) { layer.hide() }
        return true
    }

    private func renderMarkers(time: Double, viewport: CGRect, cameraScale: CGFloat) {
        let visible = viewport.insetBy(dx: -12 * cameraScale, dy: -12 * cameraScale)
        var occupied = 0
        for endpoint in endpoints where time >= endpoint.startedAt && visible.contains(endpoint.point) {
            if occupied == markers.count {
                let marker = SKShapeNode()
                marker.lineWidth = 1.4
                marker.lineCap = .round
                marker.lineJoin = .round
                marker.zPosition = 12
                markers.append(marker)
                addChild(marker)
            }
            let marker = markers[occupied]
            occupied += 1
            marker.path = endpoint.mirrored ? Self.arrivalMark : Self.departureMark
            marker.strokeColor = UIColor.iskra(endpoint.mirrored ? 0xC2F3F4 : 0x839CCC)
            marker.fillColor = endpoint.mirrored ? UIColor.iskra(0x60869F).withAlphaComponent(0.39) : .clear
            marker.alpha = CGFloat(min(0.78, (Self.markerDuration - (time - endpoint.startedAt)) / 0.11))
            marker.position = endpoint.point
            marker.setScale(cameraScale)
            marker.isHidden = false
        }
        for marker in markers.dropFirst(occupied) { marker.isHidden = true }
    }

    private static let departureMark: CGPath = {
        let path = CGMutablePath()
        for side: CGFloat in [-1, 1] {
            path.move(to: CGPoint(x: 3 * side, y: 4.5))
            path.addLine(to: CGPoint(x: 7 * side, y: 0))
            path.addLine(to: CGPoint(x: 3 * side, y: -4.5))
        }
        return path
    }()

    private static let arrivalMark: CGPath = {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 0, y: 6), CGPoint(x: 7, y: 0),
                                CGPoint(x: 0, y: -6), CGPoint(x: -7, y: 0)])
        path.closeSubpath()
        return path
    }()

    private func renderSpeedLines(_ split: PhaseBlinkSplit?, time: Double, size: CGSize) {
        guard let split, time >= split.startedAt, split.origin != split.destination else {
            speedLines.isHidden = true
            return
        }
        let authoredTime = time + 1.0 / 60
        let age = max(0, authoredTime - split.startedAt)
        let intensity = min(1, max(0, (0.24 - age) * 6))
        let direction = atan2(split.destination.y - split.origin.y, split.destination.x - split.origin.x)
        let x = cos(direction), y = sin(direction), diagonal = hypot(size.width, size.height)
        let tick = Int32(truncatingIfNeeded: Int(authoredTime * 40))
        let path = CGMutablePath()
        for line in Int32(0)..<26 {
            let offset = (Self.hash(line: line, tick: tick, salt: 11) - 0.5) * diagonal
            let along = (Self.hash(line: line, tick: tick, salt: 13) - 0.5) * size.width
            let length = 40 + Self.hash(line: line, tick: tick, salt: 17) * 120
            let head = CGPoint(x: x * along + y * offset, y: y * along - x * offset)
            path.move(to: head)
            path.addLine(to: CGPoint(x: head.x - x * length, y: head.y - y * length))
        }
        speedLines.path = path
        speedLines.alpha = CGFloat(0.35 * intensity)
        speedLines.isHidden = false
    }

    private static func hash(line: Int32, tick: Int32, salt: Int32) -> CGFloat {
        var value = UInt32(bitPattern: line &* 374_761_393 ^ tick &* 668_265_263 ^ (salt &+ 1013) &* 1_442_695_041)
        value = (value ^ value >> 13) &* 1_274_126_177
        value ^= value >> 16
        return CGFloat(Double(value) / 4_294_967_296)
    }

    private func makeLayers() -> Layers {
        func sprite(depth: CGFloat, blend: SKBlendMode) -> SKSpriteNode {
            let sprite = SKSpriteNode()
            sprite.size = Self.frameSize
            sprite.anchorPoint = Self.originAnchor
            sprite.zPosition = depth
            sprite.blendMode = blend
            addChild(sprite)
            return sprite
        }
        return Layers(normal: sprite(depth: 31, blend: .alpha), additive: sprite(depth: 32, blend: .add),
                      light: sprite(depth: 0, blend: .add))
    }

    private func project(_ point: Vector2) -> CGPoint {
        CGPoint(x: point.x, y: CGFloat(point.y) * groundScale)
    }
}
