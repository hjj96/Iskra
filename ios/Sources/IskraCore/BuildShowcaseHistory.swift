/// Retains the visible changes of one run for the result screen. No images are captured in battle.
public struct BuildShowcaseHistory: Codable, Sendable {
    public struct Frame: Codable, Equatable, Sendable {
        public let robot: RobotID
        public let chassis: ChassisBuild
        public let loadout: RobotLoadout
        public let elapsed: Double

        public init(robot: RobotID, chassis: ChassisBuild, loadout: RobotLoadout, elapsed: Double) {
            self.robot = robot
            self.chassis = chassis
            self.loadout = loadout
            self.elapsed = elapsed
        }

        fileprivate func hasSameAppearance(as other: Self) -> Bool {
            guard robot == other.robot, chassis == other.chassis else { return false }
            return MountSlot.allCases.allSatisfy { slot in
                let old = loadout[slot], new = other.loadout[slot]
                return old?.weapon == new?.weapon && old?.stage == new?.stage &&
                       old?.evolution == new?.evolution && old?.variant == new?.variant
            }
        }
    }

    private static let capacity = 18
    private var frames = [Frame]()

    public init() {}

    public init(from decoder: Decoder) throws {
        let stored = try decoder.singleValueContainer().decode([Frame].self)
        for frame in stored.suffix(Self.capacity) { record(frame) }
    }

    public func encode(to encoder: Encoder) throws {
        var stored = encoder.singleValueContainer()
        try stored.encode(frames)
    }

    public mutating func record(_ frame: Frame) {
        guard frame.elapsed.isFinite, frame.elapsed >= 0 else { return }
        if let latest = frames.last {
            guard frame.elapsed >= latest.elapsed, !frame.hasSameAppearance(as: latest) else { return }
        }
        frames.append(frame)
        if frames.count > Self.capacity {
            // Thin the densest group of changes, preserving the opening and final fit.
            let candidates = 1..<(frames.count - 1)
            let ordinary = candidates.filter { !Self.showsNewTrophy(in: frames, at: $0) }
            if let index = (ordinary.isEmpty ? Array(candidates) : ordinary).min(by: { gap(around: $0) < gap(around: $1) }) {
                frames.remove(at: index)
            }
        }
    }

    /// Reward animations share the victory timestamp. Exclude them from a combat-only export.
    public func before(_ elapsed: Double) -> Self {
        var copy = self
        copy.frames.removeAll { $0.elapsed >= elapsed }
        return copy
    }

    public func montage(endingWith final: Frame) -> [Frame] {
        guard let latest = frames.last else { return [final] }
        var timeline = frames
        if final.hasSameAppearance(as: latest) { timeline[timeline.count - 1] = final }
        else { timeline.append(final) }
        guard timeline.count > 6 else { return timeline }
        let last = timeline.count - 1
        let trophies = (1..<last).filter { Self.showsNewTrophy(in: timeline, at: $0) }
        var selected = [0] + trophies.suffix(2) + [last]
        while selected.count < 6 {
            let intervals = Array(zip(selected, selected.dropFirst()))
            guard let interval = intervals.max(by: { $0.1 - $0.0 < $1.1 - $1.0 }) else { break }
            selected.append((interval.0 + interval.1) / 2)
            selected.sort()
        }
        return selected.map { timeline[$0] }
    }

    private func gap(around index: Int) -> Double {
        frames[index + 1].elapsed - frames[index - 1].elapsed
    }

    private static func showsNewTrophy(in frames: [Frame], at index: Int) -> Bool {
        let previous = frames[index - 1].chassis, current = frames[index].chassis
        return (current.hammerDrive != nil && previous.hammerDrive == nil) ||
               (current.snakeDrive != nil && previous.snakeDrive == nil) ||
               (current.spiderDrive != nil && previous.spiderDrive == nil)
    }
}
