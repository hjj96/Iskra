import Foundation

/// A display-only tour of the workshop catalogue. The nil slot is the pilot's
/// actual starting rig. No battle random numbers or progression are consumed.
public struct HangarShowcase: Sendable {
    private let slots: [ChassisFinish?]
    public static let hold = 3.43
    public static let change = 1.87
    public static let interval = hold + change
    private static let commit = RigAssembly.swap

    public init() {
        var order = [ChassisFinish?]()
        for (index, build) in WorkshopReadyBuild.catalog.shuffled().enumerated() {
            if index.isMultiple(of: 2) { order.append(nil) }
            order.append(build.id)
        }
        slots = order
    }

    public struct Frame: Equatable, Sendable {
        public let finish: ChassisFinish?
        public let next: ChassisFinish?
        public let yaw: Double
        public let transition: Double

        /// Pull the camera back while the grouped mount points open up.
        public var spread: Double { max(separation(delay: 0), separation(delay: 0.15)) }

        /// Arms and their mounted weapons travel as one. Everything is fully
        /// separated at the model exchange. The core and feet seat first.
        public func spread(for group: PhaseBlinkGroup) -> Double {
            switch group {
            case .core, .legs: separation(delay: 0)
            case .back: separation(delay: 0.05)
            case .leftArm, .rightArm: separation(delay: 0.10)
            case .head: separation(delay: 0.15)
            }
        }

        private func separation(delay: Double) -> Double {
            let from = delay * 0.6
            let to = 0.82 + delay
            let q = transition < 0.40
                ? (transition - from) / (0.40 - from)
                : (to - transition) / (to - 0.48 - delay)
            let t = min(1, max(0, q))
            return t * t * (3 - 2 * t)
        }

        /// A short, localised light pulse at exchange and on the final latch.
        public var glow: Double {
            let exchange = max(0, 1 - abs(transition - HangarShowcase.commit) / 0.16)
            let latch = max(0, 1 - abs(transition - 0.91) / 0.09)
            return max(exchange, latch * 0.48)
        }
    }

    public func frame(at elapsed: Double) -> Frame {
        let duration = Double(slots.count) * Self.interval
        let t = (elapsed.isFinite ? max(0, elapsed) : 0).truncatingRemainder(dividingBy: duration)
        let step = Int(t / Self.interval)
        let local = t - Double(step) * Self.interval
        let q = min(1, max(0, (local - Self.hold) / Self.change))
        let index = (step + (q >= Self.commit ? 1 : 0)) % slots.count
        // Stay near three-quarter view. The sockets and visor remain in sight.
        let yaw = 0.38 * sin(2 * .pi * local / Self.interval)
        return Frame(finish: slots[index], next: slots[(index + 1) % slots.count], yaw: yaw, transition: q)
    }

    /// Manual skips run the same assembly. Reduced motion skips straight to
    /// the complete next model. Never freeze a half-disassembled robot.
    public static func seek(from elapsed: Double, next: Bool, animate: Bool) -> Double {
        let t = elapsed.isFinite ? max(0, elapsed) : 0
        let step = floor(t / interval)
        let committed = t - step * interval >= hold + commit * change
        let start = (step + (committed ? 1 : 0)) * interval
        if !next { return start }
        return start + (animate ? hold : interval)
    }
}
