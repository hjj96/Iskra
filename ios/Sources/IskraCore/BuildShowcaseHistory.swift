import Foundation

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

extension BuildShowcaseHistory {
    /// Preserve the source of each cut, even when it didn't make the six-card summary.
    public func sequence(endingWith final: Frame) -> AssemblySequence? {
        var timeline = frames.filter { $0.elapsed <= final.elapsed && $0.robot == final.robot }
        if let latest = timeline.last, final.hasSameAppearance(as: latest) {
            timeline[timeline.count-1] = final
        } else { timeline.append(final) }
        return AssemblySequence(timeline)
    }
}

/// Shot selection and animation timing shared by the native movie and the
/// portable mesh verifier. No game simulation is advanced during export.
public struct AssemblySequence: Equatable, Sendable {
    public typealias Frame = BuildShowcaseHistory.Frame
    public static let fps = 24
    public static let frameCount = 9 * fps
    public struct Cut: Equatable, Sendable {
        public let before: Frame
        public let after: Frame
        public let target: AssemblyStroke.Target
        let priority: Int

        init(_ a: Frame, _ b: Frame) {
            before = a
            after = b
            let drive = a.chassis.hammerDrive != b.chassis.hammerDrive ||
                a.chassis.spiderDrive != b.chassis.spiderDrive || a.chassis.snakeDrive != b.chassis.snakeDrive
            let family = b.chassis.evolutionMove != nil && b.chassis.evolutionMove != a.chassis.evolutionMove
            let parts = ChassisPart.allCases.filter { a.chassis[$0] != b.chassis[$0] }
            let mounts = MountSlot.allCases.filter { a.loadout[$0] != b.loadout[$0] }
            if family { target = .form; priority = 120 }
            else if drive { target = .form; priority = 101 }
            else if a.chassis.form != b.chassis.form { target = .form; priority = 72 }
            else if parts.isEmpty, mounts.count == 1, let slot = mounts.first,
                    let item = b.loadout[slot], WeaponFitting.preview(before: a.loadout, after: b.loadout, at: slot) != nil {
                target = .tool(slot)
                let copies = b.loadout.weapons.filter { $0.weapon == item.weapon }.count
                priority = item.evolution != nil ? 108 : (copies > 1 ? 84 : (a.loadout[slot] == nil ? 67 : 49))
            } else if parts.count == 1, let part = parts.first, mounts.isEmpty {
                target = .module(part)
                priority = b.chassis[part].branch != a.chassis[part].branch ? 78 : 35
            } else { target = .form; priority = 26 }
        }
    }

    public struct Sample: Equatable, Sendable {
        public enum Beat: Equatable, Sendable { case entry, assemble(Int), action, finish }
        public let beat: Beat
        public let time: Double
        public let model: Frame
        public let heading: Double
        public let phase: Double
        public let strength: Double
        public let stroke: AssemblyStroke?
        public let installation: WeaponFitting?
        public let quiet: Bool
    }

    public let start: Frame
    public let cuts: [Cut]
    public let final: Frame

    public init?(_ frames: [Frame]) {
        guard let first = frames.first, let last = frames.last,
              frames.allSatisfy({ $0.robot == first.robot && $0.elapsed >= 0 && $0.elapsed.isFinite }),
              zip(frames, frames.dropFirst()).allSatisfy({ $0.elapsed <= $1.elapsed }) else { return nil }
        start = first
        final = last
        let options: [Cut] = zip(frames, frames.dropFirst()).compactMap { a, b in
            a.hasSameAppearance(as: b) ? nil : Cut(a,b)
        }
        guard !options.isEmpty else { return nil }
        if options.count <= 2 { cuts = options; return }
        var best = Int.min
        var selected: [Cut] = []
        for i in 0..<(options.count - 1) {
            for j in (i+1)..<options.count {
                let left = options[i], right = options[j]
                let variety = left.target != right.target ? 16 : 0
                let score = left.priority + right.priority + variety + min(8,j-i)
                if score > best { selected = [left,right]; best = score }
            }
        }
        cuts = selected
    }

    public func sample(index: Int, quiet: Bool = false) -> Sample {
        let t = Double(min(max(index, 0), Self.frameCount-1)) / Double(Self.fps)
        let facing = -1.02
        func smooth(_ value: Double) -> Double {
            let f = max(0,min(1,value))
            return f*f*(3-2*f)
        }
        func shot(_ beat: Sample.Beat, _ frame: Frame, _ phase: Double, yaw: Double = 0,
                  strength: Double = 0, stroke: AssemblyStroke? = nil, fit: WeaponFitting? = nil) -> Sample {
            .init(beat: beat, time: t, model: frame, heading: facing + (quiet ? 0 : yaw), phase: phase,
                  strength: quiet ? 0 : strength, stroke: quiet ? nil : stroke,
                  installation: quiet ? nil : fit, quiet: quiet)
        }
        if t < 1 { return shot(.entry, start, t, yaw: -0.82 * (1-smooth(t))) }
        if t < 5.5 {
            let position = (t-1)/4.5 * Double(cuts.count)
            let i = min(Int(position),cuts.count - 1)
            let phase = position - Double(i)
            let cut = cuts[i]
            var fitting: WeaponFitting?
            if case .tool(let slot) = cut.target {
                fitting = WeaponFitting.preview(before: cut.before.loadout, after: cut.after.loadout, at: slot)
                if let length = fitting?.duration { fitting?.advance(seconds: phase * length) }
            }
            let swap = fitting == nil ? 0.43 : 0.39
            let change = phase < swap ? cut.before : cut.after
            let yaw: Double
            switch cut.target {
            case .tool(.back), .module(.back): yaw = 2.26
            case .tool(.armR), .tool(.shR): yaw = -1.02
            default: yaw = 0
            }
            let angle = yaw + 0.12 * sin(phase * 2 * .pi)
            let stroke = fitting == nil ? AssemblyStroke(target: cut.target, phase: phase, swap: swap, lock: 0.75) : nil
            return shot(.assemble(i), change, phase, yaw: angle,
                        strength: sin(.pi * phase), stroke: stroke, fit: fitting)
        }
        if t < 7.75 {
            let phase = (t-5.5)/2.25
            let pulse = smooth(phase/0.23) * smooth((1-phase)/0.31)
            return shot(.action, final, phase, yaw: -0.31 * sin(.pi*phase), strength: pulse)
        }
        let phase = (t-7.75)/1.25
        return shot(.finish, final, phase, yaw: -0.21 * smooth(phase*1.35))
    }
}
