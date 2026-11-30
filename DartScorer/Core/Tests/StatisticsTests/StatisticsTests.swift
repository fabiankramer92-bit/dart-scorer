import XCTest
@testable import Statistics
import GameEngine
import DartScoring
import DartDetection
import Calibration

final class StatisticsTests: XCTestCase {

    func testAveragesAndCheckout() {
        let a = Player(name: "A"), b = Player(name: "B")
        var e = MatchEngine(players: [a, b], settings: MatchSettings(mode: .x01(X01Settings(startScore: 101)), legsToWinSet: 1))
        for s: Segment in [.triple(20), .single(1), .miss] { e.record(.manual(s)) }   // A: 61 → 40
        for s: Segment in [.miss, .miss, .miss] { e.record(.manual(s)) }              // B: 0
        for s: Segment in [.double(10), .double(10)] { e.record(.manual(s)) }         // A: 40 → 20 → 0 ✔

        let stats = StatisticsCalculator.compute(e.state)
        XCTAssertEqual(stats[0].dartsThrown, 5)
        XCTAssertEqual(stats[0].pointsScored, 101)
        XCTAssertEqual(stats[0].threeDartAverage, 60.6, accuracy: 0.01)
        XCTAssertEqual(stats[0].checkoutsHit, 1)
        // Pfeile bei checkbarem Rest: Miss bei 40, D10 bei 40, D10 bei 20
        XCTAssertEqual(stats[0].checkoutAttempts, 3)
        XCTAssertEqual(stats[0].checkoutPercentage, 100.0 / 3, accuracy: 0.01)
        XCTAssertEqual(stats[0].highestCheckout, 40)
        XCTAssertEqual(stats[0].legsWon, 1)
        XCTAssertEqual(stats[1].threeDartAverage, 0)
    }

    func testDetectionAccuracyReport() {
        func det(_ seg: Segment, at p: BoardPoint, status: DetectionStatus) -> DartDetectionResult {
            DartDetectionResult(imagePoint: ImagePoint(x: 0, y: 0), boardPoint: p, segment: seg, confidence: 0.9,
                                modelConfidence: 0.9, geometricConfidence: 1, distanceToNearestWireMM: 3,
                                alternativeSegment: seg, status: status)
        }
        let img1: [DetectionComparison] = [
            DetectionComparison(predicted: det(.triple(20), at: BoardPoint(x: 0, y: 103), status: .autoConfirmed),
                                truthPoint: BoardPoint(x: 0, y: 104), truthSegment: .triple(20)),
            DetectionComparison(predicted: det(.single(20), at: BoardPoint(x: 0, y: 108), status: .autoConfirmed),
                                truthPoint: BoardPoint(x: 0, y: 106), truthSegment: .triple(20)),
        ]
        let img2: [DetectionComparison] = [
            DetectionComparison(predicted: nil, truthPoint: BoardPoint(x: 10, y: 10), truthSegment: .outerBull),
        ]
        let r = DetectionAccuracyCalculator.report(images: [(img1, 0), (img2, 1)])
        XCTAssertEqual(r.samples, 3)
        XCTAssertEqual(r.missedDarts, 1)
        XCTAssertEqual(r.falsePositives, 1)
        XCTAssertEqual(r.segmentCorrect, 1)
        XCTAssertEqual(r.meanErrorMM, 1.5, accuracy: 1e-9)
        XCTAssertEqual(r.autoConfirmedWrongRate, 0.5, accuracy: 1e-9)
        XCTAssertEqual(r.percentCorrectScore, 0)
    }
}
