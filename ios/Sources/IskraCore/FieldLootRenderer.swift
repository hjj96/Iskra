import Foundation

/// A tiny orthographic 3D renderer for field items. One shared strip per solid
/// lets a magnet pull a full field without allocating a render target per item.
/// Pixels are premultiplied RGBA8, top row first, ready for the battle compositor.
public struct FieldLootRenderer: Sendable {
    public static let scale = 3
    public let figure: FieldLootFigure
    public var size: Int { figure.side * Self.scale }

    public init(_ figure: FieldLootFigure) { self.figure = figure }

    public func pixels(frame: Int) -> [UInt8] {
        render(FieldLootMesh(figure), frame: frame, scale: Self.scale)
    }

    /// Horizontal layout keeps each pose on one texture page even for the trophy.
    public func strip() -> [UInt8] {
        let mesh = FieldLootMesh(figure)
        let row = size * 4
        var result = [UInt8](repeating: 0, count: row * size * figure.poseCount)
        for frame in 0..<figure.poseCount {
            let rgba = render(mesh, frame: frame, scale: Self.scale)
            for y in 0..<size {
                let target = (y * figure.poseCount + frame) * row
                result[target..<(target + row)] = rgba[(y * row)..<((y + 1) * row)]
            }
        }
        return result
    }

    private typealias P = SIMD3<Double>

    // Keep projection and lighting independent of UIKit for deterministic pixel tests.
    func render(_ mesh: FieldLootMesh, frame: Int, scale: Int) -> [UInt8] {
        let heading = figure.heading(frame: frame)
        let cs = cos(heading), sn = sin(heading)
        let pitch = FieldLootFigure.cameraPitch
        let up = cos(pitch), forward = sin(pitch)
        let side = figure.side * scale
        let center = Double(side - 1) * 0.5
        let origin = P(center, center, 0)
        func project(_ p: P) -> P {
            let x = cs * p.x - sn * p.y, y = sn * p.x + cs * p.y
            return P(x, y * forward + p.z * up, p.z * forward - y * up) * Double(scale) + origin
        }

        var target = Target(side: side)
        var strokes = [([P], UInt32, Double, Int)]()
        for (id, face) in mesh.faces.enumerated() {
            let points = face.vertices.map(project)
            let a = points[0], u = points[1] - a, v = points[2] - a
            let n = P(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
            guard n.z > 0.00001 else { continue }
            let normal = n / sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            let light = max(0, -0.46 * normal.x + 0.72 * normal.y + 0.52 * normal.z)
            // The dark side of a mark must still carry its signal colour.
            let intensity = max(0.54 + 0.62 * light, 0.52 + 0.57 * normal.z)
            let fill = Target.channels(face.surface) * intensity
            // Grazing light picks out the top-left shoulder of each bevel.
            let specular = max(0, -0.27 * normal.x + 0.41 * normal.y + 0.87 * normal.z)
            let shine = pow(specular, 18) * 66
            // A second reflection just below the horizon moves over the minted
            // front of the coin, which faces slightly down in the combat camera.
            let metal = figure == .scrap && face.surface == FieldLootMesh.coinGold
                ? max(0, -0.46 * normal.x - 0.35 * normal.y + 0.81 * normal.z) : 0
            let color = fill + P(repeating: shine + 52 * pow(metal, 26))
            for i in 2..<points.count {
                target.triangle(a, points[i-1], points[i], color, face: id)
            }
            if face.width > 0 {
                strokes.append((points, face.rim, face.width, id))
            }
        }
        for (points, color, width) in mesh.outlines {
            strokes.append((points.map(project), color, width, -2))
        }
        // Draw visible edges against the completed depth buffer. This also handles
        // the concave magnet and the separate prongs around the large trophy.
        for (points, color, width, id) in strokes {
            let tint = Target.channels(color)
            var previous = points.last!
            for p in points {
                target.edge(previous, p, tint, radius: width * Double(scale) * 0.5, face: id)
                previous = p
            }
        }
        target.addRadiance(figure)
        return target.pixels
    }

    private struct Target {
        let side: Int
        var pixels: [UInt8]
        var depth: [Double]
        var owner: [Int]

        init(side: Int) {
            self.side = side
            pixels = .init(repeating: 0, count: side * side * 4)
            depth = .init(repeating: -.infinity, count: side * side)
            owner = .init(repeating: -1, count: side * side)
        }

        static func channels(_ rgb: UInt32) -> P {
            P(Double(rgb >> 16), Double((rgb >> 8) & 255), Double(rgb & 255))
        }

        private func index(_ x: Int, _ y: Int) -> Int { (side - 1 - y) * side + x }

        private mutating func write(_ i: Int, _ c: P, _ alpha: Double) {
            pixels[i] = UInt8(min(255, c.x))
            pixels[i+1] = UInt8(min(255, c.y))
            pixels[i+2] = UInt8(min(255, c.z))
            pixels[i+3] = UInt8(min(255, alpha))
        }

        mutating func triangle(_ a: P, _ b: P, _ c: P, _ color: P, face: Int) {
            let u = b - a, v = c - a
            let det = u.x * v.y - u.y * v.x
            guard det > 0.00001 else { return }
            let left = max(0, Int(min(a.x, b.x, c.x))), right = min(side - 1, Int(max(a.x, b.x, c.x)))
            let bottom = max(0, Int(min(a.y, b.y, c.y))), top = min(side - 1, Int(max(a.y, b.y, c.y)))
            guard left <= right && bottom <= top else { return }
            for y in bottom...top {
                let dy = Double(y) - a.y
                for x in left...right {
                    let dx = Double(x) - a.x
                    let s = dx * v.y - dy * v.x, t = u.x * dy - u.y * dx
                    guard s >= -1e-7 && t >= -1e-7 && s + t <= det + 1e-7 else { continue }
                    let z = a.z + (s * u.z + t * v.z) / det
                    let k = index(x, y)
                    if z > depth[k] {
                        depth[k] = z
                        owner[k] = face
                        write(k * 4, color, 255)
                    }
                }
            }
        }

        mutating func edge(_ a: P, _ b: P, _ color: P, radius: Double, face: Int) {
            let u = b - a, length2 = u.x * u.x + u.y * u.y
            guard length2 > 0.0001 else { return }
            let r = radius + 0.5
            let left = max(0, Int(min(a.x, b.x) - r)), right = min(side - 1, Int(max(a.x, b.x) + r))
            let bottom = max(0, Int(min(a.y, b.y) - r)), top = min(side - 1, Int(max(a.y, b.y) + r))
            guard left <= right && bottom <= top else { return }
            for y in bottom...top {
                for x in left...right {
                    let dx = Double(x) - a.x, dy = Double(y) - a.y
                    let t = min(1, max(0, (dx * u.x + dy * u.y) / length2))
                    let ex = dx - t * u.x, ey = dy - t * u.y
                    let d2 = ex * ex + ey * ey
                    guard d2 < r * r else { continue }
                    let k = index(x, y)
                    // A steep face can pass in front of its own rim by several pixels.
                    guard owner[k] == face || a.z + t * u.z + r >= depth[k] else { continue }
                    let i = k * 4, coverage = min(1, r - sqrt(d2))
                    let old = P(Double(pixels[i]), Double(pixels[i+1]), Double(pixels[i+2]))
                    write(i, old * (1 - coverage) + color * coverage,
                          Double(pixels[i+3]) * (1 - coverage) + 255 * coverage)
                }
            }
        }

        // Local falloff only in the transparent area. It cannot wash out dark faces.
        mutating func addRadiance(_ figure: FieldLootFigure) {
            let light = Self.channels(figure.light)
            let power: Double
            switch figure {
            case .cache: power = 0.12
            case .experience: power = 0.74
            case .scrap, .repair: power = 0.56
            default: power = 0.58
            }
            let radius = Double(side) * 0.5
            for y in 0..<side {
                let dy = (Double(y) + 0.5) / radius - 1
                for x in 0..<side {
                    let i = (side * y + x) * 4
                    guard pixels[i+3] < 255 else { continue }
                    let dx = (Double(x) + 0.5) / radius - 1
                    let f = 1 - dx * dx - dy * dy
                    guard f > 0 else { continue }
                    let alpha = Double(pixels[i+3])
                    let glow = power * f * f * f * (1 - alpha / 255)
                    let base = P(Double(pixels[i]), Double(pixels[i+1]), Double(pixels[i+2]))
                    write(i, base + light * glow, alpha + 255 * glow)
                }
            }
        }
    }
}
