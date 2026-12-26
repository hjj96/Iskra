// Developer-only diagnostics for the actual spatial projection.
extension LiveHeroMeshPresentation.ProjectedFrame {
    var depths: [Double]? {
        guard !world.isEmpty else { return nil }
        return world.map { Double(SpatialAxes.depth($0)) }
    }
}

extension SIMD4 where Scalar == Float {
    var css: String {
        func channel(_ v: Float) -> Int { Int((Swift.max(0, Swift.min(1, v)) * 255).rounded()) }
        return "rgba(\(channel(x)),\(channel(y)),\(channel(z)),\(w))"
    }
}
