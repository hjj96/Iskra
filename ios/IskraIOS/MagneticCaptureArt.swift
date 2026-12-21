import Foundation
import SpriteKit
import UIKit
import IskraCore

/// One group of batched paths for both hands and both shoulders. Target
/// points come from the already interpolated hulls, not the last damage tick.
@MainActor
final class MagneticCaptureArt: SKNode {
    private struct Sample {
        let captured: MagneticCapture
        let ground: CGPoint
        let hull: CGPoint
        let radius: CGFloat
    }

    private let corona = SKShapeNode()
    private let wake = SKShapeNode()
    private let positive = SKShapeNode()
    private let negative = SKShapeNode()
    private let filament = SKShapeNode()
    private let glints = SKShapeNode()
    private var samples = [Sample]()
    private var pilot = CGPoint.zero

    override init() {
        super.init()
        name = "magnetic-capture"
        for (index, node) in [corona, wake, positive, negative, filament, glints].enumerated() {
            node.lineCap = .round
            node.lineJoin = .round
            node.blendMode = .add
            node.zPosition = 0.001 * CGFloat(index)
            node.strokeColor = .clear
            node.fillColor = .clear
            addChild(node)
        }
        corona.strokeColor = UIColor.iskra(0x596CFF).withAlphaComponent(0.33)
        wake.fillColor = UIColor.iskra(0x5F80FF).withAlphaComponent(0.39)
        positive.strokeColor = UIColor.iskra(0x68D8FF).withAlphaComponent(0.88)
        negative.strokeColor = UIColor.iskra(0xB692FF).withAlphaComponent(0.85)
        filament.strokeColor = UIColor.iskra(0xDEF6FF)
        glints.fillColor = UIColor.iskra(0xB6F1FF)
    }

    required init?(coder: NSCoder) { nil }

    func begin(at center: CGPoint) {
        pilot = center
        samples.removeAll(keepingCapacity: true)
    }

    func include(_ mark: MagneticCapture, ground: CGPoint, hull: CGPoint, radius: CGFloat) {
        samples.append(Sample(captured: mark, ground: ground, hull: hull, radius: radius))
    }

    func render(at time: Double, floor: CGFloat, pixel: CGFloat, quiet: Bool, warnings: GroundWarningCoverage,
                emitter: (MountSlot) -> CGPoint?) {
        isHidden = samples.isEmpty
        guard !isHidden else { return }
        let px = max(0.55, pixel)
        let clock: CGFloat = quiet ? 0 : CGFloat(time)
        let stroke = CGMutablePath(), north = CGMutablePath(), south = CGMutablePath()
        let core = CGMutablePath(), after = CGMutablePath(), sparks = CGMutablePath()
        let sparse = samples.count > 6
        var sources = Set<MountSlot>()
        func segment(_ path: CGMutablePath, _ a: CGPoint, _ b: CGPoint) {
            path.move(to: a)
            path.addLine(to: b)
        }
        func star(_ c: CGPoint, _ r: CGFloat) {
            sparks.move(to: CGPoint(x: c.x - r, y: c.y))
            sparks.addLine(to: CGPoint(x: c.x, y: c.y + r * 1.18))
            sparks.addLine(to: CGPoint(x: c.x + r, y: c.y))
            sparks.addLine(to: CGPoint(x: c.x, y: c.y - r * 1.18))
            sparks.closeSubpath()
        }
        for item in samples {
            let signal = item.captured
            let tip = item.hull
            let orbit = signal.phase == .orbit
            let thrown = signal.phase == .launched
            let rail = signal.phase == .rail
            let r = max(10 * px, min(item.radius * 1.25, 30) + 3.2 * px)
            let phase = CGFloat(signal.progress)
            let h = CGFloat(signal.axis)
            let guarded = warnings.opacity(at: item.ground, radius: r) < 0.64
            func local(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: tip.x + cos(h) * x - sin(h) * y, y: tip.y + (sin(h) * x + cos(h) * y) * floor)
            }
            if thrown {
                // A captured machine is the projectile. Both ribbons stay
                // behind it and leave the body and red hostile shots clear.
                let flight = quiet ? 0.4 : min(1, phase * 7) * min(1, 4.7 * (1 - phase))
                let tail = r + min(r * 3.2, 39 * px) * flight
                for sign: CGFloat in [-1, 1] {
                    let lead = local(-r * 0.42, r * 0.61 * sign)
                    let end = local(-tail, r * 0.24 * sign)
                    if !guarded {
                        after.move(to: lead)
                        after.addLine(to: local(-r * 0.39, r * 0.20 * sign))
                        after.addLine(to: end)
                        after.closeSubpath()
                    }
                    segment(sign < 0 ? north : south, lead, end)
                    if !quiet { segment(core, lead, local(-tail * 0.59, r * 0.43 * sign)) }
                }
                continue
            }
            let turn = rail ? h : (orbit ? h * 0.4 : clock * 3.4) + CGFloat(signal.slot == .armR ? 1 : 0)
            for sign: CGFloat in [-1, 1] {
                let edge = sign < 0 ? north : south
                let base = turn + (sign < 0 ? 0 : .pi)
                let span: CGFloat = orbit || guarded ? 0.93 : 1.45
                var last = tip
                for step in 0...6 {
                    let angle = base + (CGFloat(step) / 6 - 0.5) * span
                    let point = CGPoint(x: tip.x + cos(angle) * r, y: tip.y + sin(angle) * r * 0.81)
                    if step > 0 {
                        segment(edge, last, point)
                        if !guarded { segment(stroke, last, point) }
                    }
                    if step == 6 { star(point, 1.45 * px) }
                    last = point
                }
            }
            if orbit {
                // No web of ten crossing tethers. Indicate the tangent of
                // each body with a short tail flowing around its own orbit.
                if !quiet && !guarded {
                    let dx = item.ground.x - pilot.x, dy = (item.ground.y - pilot.y) / floor
                    let angle = atan2(dy, dx)
                    let radius = hypot(dx, dy)
                    let falloff = min(0.39, r * 2.4 / max(1, radius))
                    var previous = tip
                    for i in 1...4 {
                        let turn = angle - falloff * CGFloat(i) / 4
                        let q = CGPoint(x: pilot.x + radius * cos(turn), y: tip.y - floor * (dy - radius * sin(turn)))
                        segment(i < 3 ? north : south, previous, q)
                        previous = q
                    }
                }
                continue
            }
            if rail && !guarded {
                let charge: CGFloat = quiet ? 0.68 : phase
                for sign: CGFloat in [-1, 1] {
                    let lane = r * 0.75 * sign
                    segment(sign < 0 ? north : south, local(0.84 * r, lane), local(r + 76 * px * charge, lane))
                    let mark = r + 45 * px * charge
                    segment(core, local(mark - 6, lane), local(mark + 2, lane * 0.61))
                }
            }
            guard let origin = emitter(signal.slot) else { continue }
            let dx = tip.x - origin.x, dy = tip.y - origin.y
            let distance = hypot(dx, dy)
            guard distance > r * 0.5 else { continue }
            if sources.insert(signal.slot).inserted { star(origin, 3.1 * px) }
            let strong = !guarded && warnings.opacity(from: origin, to: tip, radius: r * 0.41) > 0.65
            let bend = min(19 * px, distance * 0.16) * (sparse ? 0.37 : rail ? 0.54 : 1)
            for sign: CGFloat in [-1, 1] {
                if sign > 0 && (sparse || !strong) { continue }
                func point(_ amount: CGFloat) -> CGPoint {
                    let sweep = 4 * amount * (1 - amount) * bend * sign
                    return CGPoint(x: origin.x + amount * dx - sweep * dy / distance,
                                   y: origin.y + amount * dy + sweep * dx / distance)
                }
                let beam = sign < 0 ? north : south
                beam.move(to: origin)
                for i in 1...8 { beam.addLine(to: point(CGFloat(i) * 0.125)) }
                if strong && !quiet {
                    let phase = (clock * 2.5 + sign * 0.25).truncatingRemainder(dividingBy: 1)
                    let t = 0.93 - abs(phase) * 0.84
                    segment(core, point(t), point(t - 0.095))
                    star(point(t), 1.52 * px)
                }
            }
        }
        corona.path = stroke
        corona.lineWidth = 5 * px
        wake.path = after
        let width = (sparse ? 1.12 : 1.54) * px
        positive.lineWidth = width
        positive.path = north
        negative.lineWidth = width
        negative.path = south
        filament.lineWidth = 1.08 * px
        filament.path = core
        glints.path = sparks
        alpha = quiet ? 0.69 : 1
    }
}
