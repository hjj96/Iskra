import XCTest
@testable import IskraCore

final class CombatReadoutTests: XCTestCase {
    func testSortieUsesItsOwnScheduleAndOneRestorableCountdown() {
        for (elapsed, remaining) in [(0.0, 420.0), (0.25, 420), (120.25, 300), (419.99, 1), (421, 0)] {
            let display = CombatReadout(elapsed: elapsed, quickSortie: true, operationRemaining: nil,
                                        practiceDuration: nil, scheduledBosses: 5)
            XCTAssertEqual(display.seconds, remaining)
            XCTAssertEqual(display.clock, .evacuation)
            XCTAssertEqual(display.bossCount, 3)
        }
    }

    func testCampaignMeasuresElapsedAndTimedActivitiesShowRemainingTime() {
        let campaign = CombatReadout(elapsed: 60.9, quickSortie: false, operationRemaining: nil,
                                     practiceDuration: nil, scheduledBosses: 5)
        XCTAssertEqual(campaign.clock, .elapsed)
        XCTAssertEqual(campaign.seconds, 60)
        XCTAssertEqual(campaign.bossCount, 5)
        let mission = CombatReadout(elapsed: 60.9, quickSortie: false, operationRemaining: 3.2,
                                    practiceDuration: nil, scheduledBosses: 0)
        XCTAssertEqual(mission.clock, .remaining)
        XCTAssertEqual(mission.seconds, 4)
        let practice = CombatReadout(elapsed: 60.9, quickSortie: false, operationRemaining: nil,
                                     practiceDuration: 65, scheduledBosses: 0)
        XCTAssertEqual(practice.clock, .remaining)
        XCTAssertEqual(practice.seconds, 5)
    }

    func testOnlyOnePrimaryPanelWinsEvenIfBossIsPresentDuringUpgrade() {
        for boss: BossID? in [nil, .hammer, .serpent] {
            for assembling in [false, true] {
                for fitting in [false, true] {
                    let display = CombatReadout.focus(assembling: assembling, fitting: fitting, boss: boss)
                    if assembling || fitting { XCTAssertEqual(display, .installation) }
                    else if boss != nil { XCTAssertEqual(display, .boss) }
                    else { XCTAssertEqual(display, .field) }
                }
            }
        }
    }
}
