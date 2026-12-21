import XCTest
@testable import IskraCore

final class ChassisExchangeTests: XCTestCase {
    func testEveryBranchExchangesInOrderAtThirtySixtyAndOneTwentyHz() {
        for rate in [30,60,120] {
            for part in ChassisPart.allCases {
                for compact in [true,false] {
                    var earlier = [Double](repeating:1,count:5)
                    for step in 0...rate {
                        let t = Double(step)/Double(rate)
                        let cue = ChassisExchange(part:part,change:true,oldTracks:false,newTracks:true,
                                                  phase:t,compact:compact)
                        let levels = (0..<5).map(cue.reveal)
                        XCTAssertEqual(cue.incoming,t>=0.5)
                        XCTAssertEqual(cue.changesDrive,part == .legs)
                        if t==0.5 {
                            XCTAssertTrue(levels.allSatisfy{$0==0})
                            XCTAssertEqual(cue.carriage,0.5,accuracy:0.00001)
                            if part == .legs { XCTAssertEqual(cue.ignition,0) }
                        }
                        if t==0 || t==1 {
                            XCTAssertEqual(levels,[1,1,1,1,1])
                            XCTAssertEqual(cue.ignition,1)
                        }
                        for (i,value) in levels.enumerated() {
                            if i>0 { XCTAssertLessThanOrEqual(value,levels[i-1]) }
                            if t<=0.5 { XCTAssertLessThanOrEqual(value,earlier[i]) }
                            else { XCTAssertGreaterThanOrEqual(value,earlier[i]) }
                        }
                        if part == .legs {
                            if cue.ignition>0.1 { XCTAssertGreaterThan(cue.reveal(4),0.72) }
                            if t>=0.5 { XCTAssertEqual(cue.tracks,1) }
                        }
                        earlier=levels
                    }
                }
            }
        }
    }

    func testARepeatKeepsItsReceiverAndTravelsLessThanABranchChange() {
        let rank = ChassisExchange(part:.legs,change:false,oldTracks:false,newTracks:false,
                                   phase:0.5,compact:false)
        let branch = ChassisExchange(part:.legs,change:true,oldTracks:false,newTracks:false,
                                     phase:0.5,compact:false)
        XCTAssertGreaterThan(rank.reveal(0),0.2)
        XCTAssertEqual(rank.ignition,0)
        XCTAssertLessThan(rank.travel,branch.travel)
        XCTAssertEqual(branch.reveal(0),0)
    }
}
