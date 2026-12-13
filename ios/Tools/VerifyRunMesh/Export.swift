// Synthesize encoding only for the data used in a static review. Keep the
// renderer's decoder and all of its value types unchanged.
extension Hero.Group: Encodable {}
extension Geometry.Face: Encodable {}
extension Geometry.Frame: Encodable {}
extension Geometry.Decal: Encodable {}
extension Geometry.Decal.Kind: Encodable {}
extension Geometry.Decal.Role: Encodable {}

private struct Snapshot: Encodable {
    let pitch: Double
    let light: [Double]
    let projectionCenter: Double?
    let canvas: [Double]?
    let lift: Double
    let model: Model
    let projected: Projection

    struct Model: Encodable {
        let scale: Double
        let materials: [[String]]
        let faces: [Geometry.Face]
        let decals: [Geometry.Decal]
        let idle: Geometry.Frame
    }

    struct Projection: Encodable {
        let vertices: [CGPoint]
        let visible: [Int]
        let holes: [Int: [[CGPoint]]]
        let fills: [String]
        let edgeAlpha: [Double]
        let sockets: [String: CGPoint]
        let alpha: [CGFloat]
        let radius: [CGFloat]
    }
}

func exportJSON(_ sample: Sample, base: Asset, fit: LiveMixedHeroFit, geometry: Geometry,
                projected frame: Hero.ProjectedFrame) throws {
    let model = Snapshot.Model(scale: geometry.scale, materials: geometry.materials,
                               faces: geometry.faces, decals: geometry.decals, idle: geometry.idle)
    let mask = frame.occlusion()
    let fills = zip(geometry.faces, frame.faces).map { geometry.materials[$0.material][$1.shade] }
    let view = Snapshot.Projection(vertices: frame.vertices, visible: frame.visible.filter { !mask.hidden.contains($0) },
                                   holes: mask.holes, fills: fills, edgeAlpha: frame.faces.map(\.edgeAlpha),
                                   sockets: frame.sockets, alpha: frame.accents.map(\.alpha), radius: frame.accents.map(\.radius))
    let snapshot = Snapshot(pitch: base.pitch, light: base.light, projectionCenter: base.projectionCenter,
                            canvas: base.canvas, lift: fit.restLift, model: model, projected: view)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let output = URL(fileURLWithPath: exportPath).appendingPathComponent(sample.name + ".json")
    try encoder.encode(snapshot).write(to: output, options: .atomic)
}
