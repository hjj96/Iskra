/// Controls only the cost of repainting ordinary enemy mesh textures. The scene
/// still interpolates position, depth and gameplay on every frame.
public struct EnemyPoseCadence: Sendable {
    private var lastTime: Double?
    private var misses = 0
    public private(set) var isConstrained = false

    public init() {}

    public mutating func recordFrame(at time: Double) {
        guard time.isFinite, abs(time) < 1.0e12 else {
            lastTime = nil
            misses = 0
            isConstrained = false
            return
        }
        defer { lastTime = time }
        guard let lastTime, time > lastTime, time - lastTime < 0.25 else {
            // Foregrounding or returning from menus starts a new sample.
            isConstrained = false
            misses = 0
            return
        }
        let missed = time - lastTime > 0.020
        misses = min(45, max(0, misses + (missed ? 5 : -1)))
        if misses >= 15 { isConstrained = true }
        if misses == 0 { isConstrained = false }
    }

    /// Stagger stride repaints so a pack doesn't submit every texture together.
    /// On ProMotion devices the simulation still only produces 60 distinct ticks.
    public func strideSample(for actor: Int) -> Int? {
        guard let lastTime else { return nil }
        return Int((lastTime * (isConstrained ? 24 : 60) + Double(actor % 6) / 6 + 1e-8).rounded(.down))
    }

    /// The frame rate of a distant actor's *joints*. Travel, impact flashes,
    /// heading changes during an attack and the collision hull stay full-rate.
    /// This keeps the same mesh on both sides of the distance boundary.
    public func crowdSample(for actor: Int, foreground: Bool, visibleCount: Int) -> Int? {
        guard let lastTime else { return nil }
        if visibleCount <= 6 { return strideSample(for: actor) }
        let rate: Double
        if foreground {
            rate = isConstrained ? 24 : visibleCount <= 14 ? 60 : 30
        } else if visibleCount <= 16 {
            rate = isConstrained ? 15 : 30
        } else if visibleCount <= 32 {
            rate = isConstrained ? 10 : 20
        } else {
            rate = isConstrained ? 8 : visibleCount <= 48 ? 15 : 10
        }
        let slot = (actor &* 37) & 127
        return Int((lastTime * rate + Double(slot) / 128 + 1e-8).rounded(.down))
    }
}
