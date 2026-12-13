import IskraCore
import XCTest

final class CampaignFieldGuideTests: XCTestCase {
    func testNextCampaignMapUsesAuthoredOrderAndStopsAtTheFinale() {
        XCTAssertEqual(MapID.campaignCases.compactMap(\.nextCampaignMap), [.cryo, .neon, .orbit, .hive])
        XCTAssertNil(MapID.hive.nextCampaignMap)
        XCTAssertNil(MapID.spillway.nextCampaignMap)
    }

    func testEveryScheduledEncounterHasItsOwnBriefing() throws {
        var briefings = [CampaignBossBriefing]()
        for map in MapID.campaignCases {
            for encounter in map.data.encounters {
                let notes = try XCTUnwrap(CampaignBossBriefing.forEncounter(encounter.id, on: map),
                                          "Missing \(map.rawValue)/\(encounter.id.rawValue)")
                XCTAssertFalse(notes.phaseChange.isEmpty)
                XCTAssertFalse(notes.counterplay.isEmpty)
                briefings.append(notes)
            }
        }
        XCTAssertEqual(briefings.count, 25)
        XCTAssertEqual(Set(briefings.map(\.phaseChange)).count, briefings.count)
        XCTAssertEqual(Set(briefings.map(\.counterplay)).count, briefings.count)
    }

    func testBriefingDoesNotPresentFightsOutsideTheCampaign() {
        for map in MapID.allCases {
            for boss in BossID.allCases {
                XCTAssertEqual(CampaignBossBriefing.forEncounter(boss, on: map) != nil,
                               map.data.bosses.contains(boss), "\(map.rawValue)/\(boss.rawValue)")
            }
        }
    }
}
