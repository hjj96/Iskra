import Foundation

public enum GameMotionPreference: String, CaseIterable, Codable, Hashable, Sendable {
    case system, reduce, full

    public func reducesMotion(system: Bool) -> Bool {
        switch self {
        case .system: system
        case .reduce: true
        case .full: false
        }
    }
}

public struct GameSettings: Codable, Equatable, Sendable {
    public static let defaultMusicVolume = 0.55
    public static let defaultEffectsVolume = 0.75

    public private(set) var musicVolume: Double
    public private(set) var effectsVolume: Double
    public var motion: GameMotionPreference

    public init(musicVolume: Double = defaultMusicVolume, effectsVolume: Double = defaultEffectsVolume,
                motion: GameMotionPreference = .system) {
        self.musicVolume = Self.clamp(musicVolume, fallback: Self.defaultMusicVolume)
        self.effectsVolume = Self.clamp(effectsVolume, fallback: Self.defaultEffectsVolume)
        self.motion = motion
    }

    public mutating func setMusicVolume(_ volume: Double) {
        musicVolume = Self.clamp(volume, fallback: musicVolume)
    }

    public mutating func setEffectsVolume(_ volume: Double) {
        effectsVolume = Self.clamp(volume, fallback: effectsVolume)
    }

    private static func clamp(_ volume: Double, fallback: Double) -> Double {
        volume.isFinite ? min(1, max(0, volume)) : fallback
    }

    private enum CodingKeys: String, CodingKey {
        case musicVolume, effectsVolume, motion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            musicVolume: (try? container.decode(Double.self, forKey: .musicVolume)) ?? Self.defaultMusicVolume,
            effectsVolume: (try? container.decode(Double.self, forKey: .effectsVolume)) ?? Self.defaultEffectsVolume,
            motion: (try? container.decode(GameMotionPreference.self, forKey: .motion)) ?? .system
        )
    }
}

public struct GameSettingsStorage {
    private static let key = "iskra.gameSettings.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> GameSettings {
        guard let data = defaults.data(forKey: Self.key) else { return GameSettings() }
        return (try? JSONDecoder().decode(GameSettings.self, from: data)) ?? GameSettings()
    }

    public func save(_ settings: GameSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
