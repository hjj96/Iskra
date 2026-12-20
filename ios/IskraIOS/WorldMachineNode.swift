import Foundation
import SpriteKit
import UIKit

/// A fixed orthographic camera makes a translated, lit solid reusable.
/// Rasterise each rigid part once. The scene clock only moves joints or
/// chooses a different three-dimensional orientation for a small spindle.
@MainActor final class WorldMachineNode: SKNode {
    @MainActor private struct Plate {
        let texture: SKTexture
        let box: CGRect
        let bytes: Int

        init(_ part: WorldMachine.Piece) {
            let contours = part.facets.map(\.points)
            let glow = part.lamp || part.facets.contains { $0.tone == 18 }
            let pad: CGFloat = glow ? 3 : 0
            let rect = WorldMachine.bounds(contours).insetBy(dx:-pad,dy:-pad)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3
            format.opaque = false
            format.preferredRange = .standard
            let image = UIGraphicsImageRenderer(size:rect.size, format:format).image { page in
                let c = page.cgContext
                c.translateBy(x:-rect.minX, y:rect.maxY)
                c.scaleBy(x:1, y:-1)
                c.setLineJoin(.round)
                c.setLineCap(.round)
                for (i, face) in part.facets.enumerated() {
                    let emissive = glow && face.tone == 18
                    if emissive {
                        c.saveGState()
                        c.setShadow(offset:.zero,blur:2.5,
                                    color:UIColor.iskra(0xBDE2FF).withAlphaComponent(0.65).cgColor)
                    }
                    c.beginPath()
                    c.addLines(between:contours[i])
                    c.closePath()
                    c.setFillColor(UIColor.iskra(WorldMachine.palette[face.tone]).cgColor)
                    if face.width > 0 {
                        c.setLineWidth(face.width)
                        c.setStrokeColor(UIColor.iskra(WorldMachine.palette[face.rim]).cgColor)
                        c.drawPath(using:.fillStroke)
                    } else {
                        c.fillPath()
                    }
                    if emissive { c.restoreGState() }
                }
            }
            texture = SKTexture(image:image)
            texture.filteringMode = .linear
            box = rect
            bytes = Int(rect.width*rect.height*format.scale*format.scale)*4
        }
    }

    @MainActor private struct Assembly {
        let rig: WorldMachine.Rig
        let plates: [Plate]
        let bearings: [Plate]
        let bounds: CGRect
        let cost: Int

        init(_ model: WorldMachine) {
            let shape = model.makeRig()
            let samples = shape.bearings.map { Plate($0) }
            let layers = shape.pieces.enumerated().map { index, piece in
                if index == shape.spindle { return samples[0] }
                return Plate(piece)
            }
            rig = shape
            plates = layers
            bearings = samples
            bounds = shape.envelope
            cost = (layers + samples.dropFirst()).reduce(0) { $0 + $1.bytes }
        }
    }

    // Generated expeditions can have hundreds of slightly different wall
    // lengths. Keep a bounded cache of recently visible machines per process.
    private static let budget = 9 * 1_024 * 1_024
    private static var retained = 0
    private static var cache = [WorldMachine: Assembly]()
    private static var order = [WorldMachine]()

    private static func assembly(for model: WorldMachine) -> Assembly {
        if let hit = cache[model] {
            if order.last != model {
                order.removeAll { $0 == model }
                order.append(model)
            }
            return hit
        }
        let assembly = Assembly(model)
        while retained + assembly.cost > budget, !order.isEmpty {
            retained -= cache.removeValue(forKey:order.removeFirst())?.cost ?? 0
        }
        if assembly.cost <= budget {
            order.append(model)
            cache[model] = assembly
            retained += assembly.cost
        }
        return assembly
    }

    private(set) var current: WorldMachine?
    private var assembly: Assembly?
    private var nodes = [SKSpriteNode]()
    private var last: WorldMachine.Motion?
    private var orientation = -1
    var silhouette: CGRect { assembly?.bounds ?? .null }

    init(_ model: WorldMachine? = nil) {
        super.init()
        if let model { display(model, .init()) }
    }

    required init?(coder: NSCoder) { nil }

    func display(_ model: WorldMachine, _ state: WorldMachine.Motion) {
        install(model)
        animate(state)
    }

    func install(_ model: WorldMachine) {
        guard current != model else { return }
        firstLinkedAt = nil
        current = model
        let kit = Self.assembly(for:model)
        assembly = kit
        last = nil
        orientation = -1
        nodes.forEach { $0.removeFromParent() }
        nodes.removeAll(keepingCapacity:true)
        for (i,plate) in kit.plates.enumerated() {
            let piece = SKSpriteNode(texture:plate.texture)
            piece.size = plate.box.size
            // Keep all the parts inside one fraction of the actor
            // depth interval. A prize glyph can live on the fascia.
            piece.zPosition = 0.000006 * CGFloat(i)
            addChild(piece)
            nodes.append(piece)
        }
    }

    private var firstLinkedAt: Double?

    func beacon(time: Double, linked: Bool, activatedAt: Double? = nil, reduced: Bool) {
        if linked {
            if firstLinkedAt == nil { firstLinkedAt = activatedAt ?? time }
        } else {
            firstLinkedAt = nil
        }
        let t = firstLinkedAt.map { (time-$0)/0.82 } ?? 0
        animate(.station(time:time,progress:t,linked:linked,reduced:reduced))
    }

    /// Keep a pilot passing behind a tall fixture legible. This function
    /// leaves the warning on the floor, independent of the model's alpha.
    func revealPilot(_ origin: CGPoint, front: CGFloat, opacity: CGFloat = 1) {
        let y = origin.y + 23 - position.y
        let box = silhouette
        let xDistance = box.width*0.5 + 13 - abs(origin.x-position.x-box.midX)
        let yDistance = min(y-box.minY+10,box.maxY+12-y)
        let edge = min(1,max(0,min(xDistance,yDistance)/16))
        let behind = min(1,max(0,(origin.y-front+2)/12))
        alpha = opacity * (1 - 0.64*edge*behind)
    }

    func supply(near hero: CGPoint, time: Double, reduced: Bool) {
        let distance = hypot(position.x-hero.x,(position.y-hero.y)/0.74)
        animate(.supply(time:time,distance:distance,reduced:reduced))
    }

    func updateFixture(time: Double, reduced: Bool) {
        guard (assembly?.plates.count ?? 0) > 1 else { return }
        let t = 1.5*time + 0.04*position.x + 0.01*position.y
        animate(.init(stroke:reduced ? 0 : 0.5-0.5*cos(t)))
    }

    func animate(_ state: WorldMachine.Motion) {
        guard last != state, let kit = assembly else { return }
        last = state
        let step = kit.rig.bearingIndex(state.turn)
        for (i,p) in kit.rig.pieces.enumerated() {
            let sprite = nodes[i]
            let rotating = i == kit.rig.spindle
            let plate = rotating ? kit.bearings[step] : kit.plates[i]
            if rotating && step != orientation {
                sprite.texture = plate.texture
                sprite.size = plate.box.size
                orientation = step
            }
            let delta = p.position(state)
            let point = CGPoint(x:plate.box.midX+delta.x,y:plate.box.midY+delta.y)
            if sprite.position != point { sprite.position = point }
            let alpha = p.opacity(state)
            if sprite.alpha != alpha { sprite.alpha = alpha }
        }
    }
}
