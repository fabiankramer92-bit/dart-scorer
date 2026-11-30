import XCTest
@testable import DartScoring

final class ScoreCalculatorTests: XCTestCase {
    let calc = ScoreCalculator()

    func testBullAndOuterBull() {
        XCTAssertEqual(calc.segment(at: BoardPoint(x: 0, y: 0)), .bull)
        XCTAssertEqual(calc.segment(at: BoardPoint(x: 5, y: 0)), .bull)
        XCTAssertEqual(calc.segment(at: BoardPoint(x: 10, y: 0)), .outerBull)
        XCTAssertEqual(calc.segment(at: BoardPoint(x: 0, y: -15)), .outerBull)
    }

    func testAllNumbersAtSegmentCenters() {
        for number in BoardGeometry.segmentOrder {
            let angle = BoardGeometry.centerAngle(of: number)!
            XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: angle)), .single(number), "S\(number)")
            XCTAssertEqual(calc.segment(at: .polar(radius: 103, clockwiseAngleFromTop: angle)), .triple(number), "T\(number)")
            XCTAssertEqual(calc.segment(at: .polar(radius: 166, clockwiseAngleFromTop: angle)), .double(number), "D\(number)")
            XCTAssertEqual(calc.segment(at: .polar(radius: 130, clockwiseAngleFromTop: angle)), .single(number), "outer S\(number)")
        }
    }

    func testMissOutsideDoubleRing() {
        XCTAssertEqual(calc.segment(at: .polar(radius: 171, clockwiseAngleFromTop: 0)), .miss)
    }

    func testOrientation() {
        // rechts = 6, links = 11, unten = 3
        XCTAssertEqual(calc.segment(at: BoardPoint(x: 60, y: 0)), .single(6))
        XCTAssertEqual(calc.segment(at: BoardPoint(x: -60, y: 0)), .single(11))
        XCTAssertEqual(calc.segment(at: BoardPoint(x: 0, y: -60)), .single(3))
    }

    func testSegmentBoundaryNearWrapAround() {
        // knapp links von der 20 liegt die 5
        XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: 351)), .single(20))
        XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: 350.9)), .single(5))
    }

    func testDistanceToWireAndAlternative() {
        // 0,5 mm innerhalb der Triple-Außenkante, Mitte der 20
        let s = calc.score(.polar(radius: 106.5, clockwiseAngleFromTop: 0))
        XCTAssertEqual(s.segment, .triple(20))
        XCTAssertEqual(s.distanceToNearestWire, 0.5, accuracy: 1e-9)
        XCTAssertEqual(s.alternativeSegment, .single(20))

        // knapp rechts neben dem Draht 20|1 (bei 9°)
        let t = calc.score(.polar(radius: 60, clockwiseAngleFromTop: 9.2))
        XCTAssertEqual(t.segment, .single(1))
        XCTAssertEqual(t.alternativeSegment, .single(20))
        XCTAssertLessThan(t.distanceToNearestWire, 0.3)
    }

    func testSegmentPoints() {
        XCTAssertEqual(Segment.triple(20).points, 60)
        XCTAssertEqual(Segment.double(16).points, 32)
        XCTAssertEqual(Segment.bull.points, 50)
        XCTAssertTrue(Segment.bull.isDouble)
        XCTAssertEqual(Segment.all.count, 63)
        XCTAssertFalse(Segment.single(21).isValid)
    }
}
