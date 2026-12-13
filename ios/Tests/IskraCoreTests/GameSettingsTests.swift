import Foundation
import XCTest
@testable import IskraCore

final class GameSettingsTests: XCTestCase {
    func testSettingsPersistIndependentlyAndLeaveLegacyProfileUntouched() throws {
        let suite = "iskra.tests.settings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profileData = Data(#"{"scrap":125}"#.utf8)
        let profileKey = "iskra.ios.profile.v1"
        defaults.set(profileData, forKey: profileKey)
        let storage = GameSettingsStorage(defaults: defaults)

        var settings = storage.load()
        XCTAssertEqual(settings.musicVolume, 0.55)
        XCTAssertEqual(settings.effectsVolume, 0.75)
        XCTAssertEqual(settings.motion, .system)

        settings.setMusicVolume(0)
        storage.save(settings)
        XCTAssertEqual(storage.load().effectsVolume, 0.75)
        settings.setEffectsVolume(0.35)
        settings.motion = .reduce
        storage.save(settings)

        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(GameSettingsStorage(defaults: reopened).load(), settings)
        XCTAssertEqual(reopened.data(forKey: profileKey), profileData)
    }

    func testDecodingPartialSettingsUsesDefaultsAndKeepsValidFields() throws {
        let data = Data(#"{"musicVolume":0.20,"effectsVolume":"invalid","motion":"future"}"#.utf8)
        let settings = try JSONDecoder().decode(GameSettings.self, from: data)

        XCTAssertEqual(settings.musicVolume, 0.20)
        XCTAssertEqual(settings.effectsVolume, 0.75)
        XCTAssertEqual(settings.motion, .system)
    }

    func testVolumesClampAndIgnoreNonfiniteUpdates() {
        var settings = GameSettings(musicVolume: -0.5, effectsVolume: 1.5)
        XCTAssertEqual(settings.musicVolume, 0)
        XCTAssertEqual(settings.effectsVolume, 1)

        settings.setMusicVolume(.infinity)
        settings.setEffectsVolume(.nan)
        XCTAssertEqual(settings.musicVolume, 0)
        XCTAssertEqual(settings.effectsVolume, 1)
    }

    func testMotionCanFollowOrOverrideSystemPreference() {
        XCTAssertTrue(GameMotionPreference.system.reducesMotion(system: true))
        XCTAssertFalse(GameMotionPreference.system.reducesMotion(system: false))
        XCTAssertTrue(GameMotionPreference.reduce.reducesMotion(system: false))
        XCTAssertFalse(GameMotionPreference.full.reducesMotion(system: true))
    }
}
