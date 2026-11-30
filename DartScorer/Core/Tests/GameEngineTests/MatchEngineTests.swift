import XCTest
@testable import GameEngine
import DartScoring

final class MatchEngineTests: XCTestCase {

    let alice = Player(name: "A")
    let bob = Player(name: "B")

    func x01(_ start: Int = 501, in inRule: InRule = .straight, out: OutRule = .double, legs: Int = 1, sets: Int = 1) -> MatchEngine {
        MatchEngine(players: [alice, bob], settings: MatchSettings(mode: .x01(X01Settings(startScore: start, inRule: inRule, outRule: out)), legsToWinSet: legs, setsToWinMatch: sets))
    }

    func throwDarts(_ e: inout MatchEngine, _ segs: [Segment]) {
        for s in segs { e.record(.manual(s)) }
    }

    func testVisitAndPlayerRotation() {
        var e = x01()
        throwDarts(&e, [.triple(20), .triple(20), .triple(20)])
        XCTAssertEqual(e.state.legStates[0].remaining, 321)
        XCTAssertEqual(e.state.currentPlayer, 1)
        XCTAssertEqual(e.state.completedVisits.last?.scored, 180)
    }

    func testBustRevertsVisit() {
        var e = x01(101)
        throwDarts(&e, [.single(1), .single(1), .single(1)])   // A: 98
        throwDarts(&e, [.single(1), .single(1), .single(1)])   // B: 98
        XCTAssertEqual(e.record(.manual(.triple(20))), .accepted)   // A: 38
        XCTAssertEqual(e.record(.manual(.triple(20))), .bust)       // < 0
        XCTAssertEqual(e.state.legStates[0].remaining, 98)
        XCTAssertEqual(e.state.currentPlayer, 1)
    }

    func testBustOnOneRemainingAndNonDoubleFinish() {
        var e = x01(41)
        XCTAssertEqual(e.record(.manual(.single(21))), .rejectedInvalidSegment)
        XCTAssertEqual(e.record(.manual(.double(20))), .bust)   // Rest 1
        XCTAssertEqual(e.state.legStates[0].remaining, 41)
        throwDarts(&e, [.miss, .miss, .miss])                    // B
        XCTAssertEqual(e.record(.manual(.single(1))), .accepted) // 40
        XCTAssertEqual(e.record(.manual(.triple(10))), .accepted)// 10
        XCTAssertEqual(e.record(.manual(.single(10))), .bust)    // 0 ohne Double
        XCTAssertEqual(e.state.legStates[0].remaining, 41)
    }

    func testDoubleOutCheckoutWinsLegAndMatch() {
        var e = x01(40)
        XCTAssertEqual(e.record(.manual(.double(20))), .matchWon(player: 0))
        XCTAssertTrue(e.state.isFinished)
        XCTAssertEqual(e.record(.manual(.single(1))), .rejectedMatchFinished)
        XCTAssertEqual(e.state.completedVisits.last?.dartsUsed, 1)
    }

    func testBullCountsAsDoubleFinish() {
        var e = x01(50)
        XCTAssertEqual(e.record(.manual(.bull)), .matchWon(player: 0))
    }

    func testDoubleIn() {
        var e = x01(501, in: .double)
        throwDarts(&e, [.triple(20), .single(5), .double(10)])  // nur D10 zählt
        XCTAssertEqual(e.state.legStates[0].remaining, 481)
        XCTAssertTrue(e.state.legStates[0].hasOpened)
    }

    func testLegsSetsAndStarterRotation() {
        var e = x01(40, legs: 2, sets: 2)
        XCTAssertEqual(e.record(.manual(.double(20))), .legWon(player: 0))
        XCTAssertEqual(e.state.currentPlayer, 1)      // B beginnt Leg 2
        XCTAssertEqual(e.record(.manual(.miss)), .accepted)
        e.endVisit()
        XCTAssertEqual(e.record(.manual(.double(20))), .setWon(player: 0))
        XCTAssertEqual(e.state.setsWon, [1, 0])
        XCTAssertEqual(e.state.legsWonInSet, [0, 0])
        XCTAssertEqual(e.state.currentPlayer, 1)      // B beginnt Set 2
    }

    func testUndoAndCorrection() {
        var e = x01()
        throwDarts(&e, [.triple(20), .single(20)])
        e.undo()
        XCTAssertEqual(e.state.legStates[0].remaining, 441)
        XCTAssertEqual(e.state.currentVisitDarts.count, 1)

        let id = e.state.currentVisitDarts[0].id
        e.correct(throwID: id, to: .single(20))
        XCTAssertEqual(e.state.legStates[0].remaining, 481)
    }

    func testEndVisitEarly() {
        var e = x01()
        e.record(.manual(.single(20)))
        XCTAssertEqual(e.endVisit(), .visitComplete)
        XCTAssertEqual(e.state.currentPlayer, 1)
        XCTAssertEqual(e.state.completedVisits.last?.dartsUsed, 3)
    }

    func testCricket() {
        var e = MatchEngine(players: [alice, bob], settings: MatchSettings(mode: .cricket, legsToWinSet: 1))
        throwDarts(&e, [.triple(20), .triple(20), .single(1)])  // A schließt 20, +60
        XCTAssertEqual(e.state.legStates[0].marks[20], 3)
        XCTAssertEqual(e.state.legStates[0].cricketPoints, 60)
        XCTAssertEqual(e.state.completedVisits.last?.marks, 6)
        throwDarts(&e, [.triple(20), .single(20), .miss])       // B schließt 20, keine Punkte (A hat zu)
        XCTAssertEqual(e.state.legStates[1].cricketPoints, 0)
        throwDarts(&e, [.single(20), .miss, .miss])              // 20 von allen geschlossen → keine Punkte
        XCTAssertEqual(e.state.legStates[0].cricketPoints, 60)
    }

    func testCheckoutSuggestions() {
        XCTAssertEqual(CheckoutCalculator.suggestion(remaining: 170), [.triple(20), .triple(20), .bull])
        XCTAssertEqual(CheckoutCalculator.suggestion(remaining: 40), [.double(20)])
        XCTAssertEqual(CheckoutCalculator.suggestion(remaining: 100), [.triple(20), .double(20)])
        XCTAssertNil(CheckoutCalculator.suggestion(remaining: 169))
        XCTAssertNil(CheckoutCalculator.suggestion(remaining: 1))
        XCTAssertNil(CheckoutCalculator.suggestion(remaining: 100, dartsLeft: 1))
    }

    func testEventsRoundTripThroughCodable() throws {
        var e = x01()
        throwDarts(&e, [.triple(20), .single(19), .double(3)])
        let data = try JSONEncoder().encode(e.events)
        let events = try JSONDecoder().decode([MatchEvent].self, from: data)
        let restored = MatchEngine(players: [alice, bob], settings: e.state.settings, events: events)
        XCTAssertEqual(restored.state.legStates, e.state.legStates)
        XCTAssertEqual(restored.state.currentPlayer, e.state.currentPlayer)
        XCTAssertEqual(restored.state.completedVisits.map(\.scored), e.state.completedVisits.map(\.scored))
    }
}
