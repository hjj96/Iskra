/// Simulation-time angular position. Renderers can sample it repeatedly
/// without changing phase, advancing a paused game or skipping a short burst.
struct RotaryMotion: Equatable {
    private(set) var angle = 0.0
    private(set) var speed = 0.0

    mutating func step(_ dt: Double, firing: Bool) {
        guard dt > 0 else { return }
        let previous = speed
        speed = firing ? min(16, speed + dt * 48) : max(0, speed - dt * 29)
        angle += dt * (previous + speed) * 0.5
    }
}
