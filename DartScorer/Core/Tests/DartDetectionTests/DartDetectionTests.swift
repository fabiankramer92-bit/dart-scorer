import XCTest
@testable import DartDetection
import Calibration
import DartScoring

final class DartDetectionTests: XCTestCase {

    let frontal = Matrix3([2.5, 0, 540, 0, -2.5, 540, 0, 0, 1])

    func makeCalibration() throws -> BoardCalibration {
        let pts = (0..<20).map { i -> DetectedReferencePoint in
            let id = ReferencePointID(i)!
            let r = frontal.apply(x: id.boardPoint().x, y: id.boardPoint().y)!
            return DetectedReferencePoint(id: id, image: ImagePoint(x: r.x, y: r.y), confidence: 0.95)
        }
        return try Calibrator.calibrate(points: pts, imageSize: ImagePoint(x: 1080, y: 1080))
    }

    func imagePoint(_ b: BoardPoint) -> ImagePoint {
        let r = frontal.apply(x: b.x, y: b.y)!
        return ImagePoint(x: r.x, y: r.y)
    }

    func testClearHitIsAutoConfirmed() throws {
        let scorer = DetectionScorer(calibration: try makeCalibration(), calibrationErrorMM: 0.3)
        let det = scorer.evaluate(TipCandidate(image: imagePoint(.polar(radius: 103, clockwiseAngleFromTop: 0)), confidence: 0.97, sigmaPixels: 1.5))!
        XCTAssertEqual(det.segment, .triple(20))
        XCTAssertGreaterThan(det.geometricConfidence, 0.99)

        let decision = BookingGate().decide(det, calibration: .good)
        guard case .autoConfirm(let t, let d) = decision else { return XCTFail("erwartet Auto-Buchung") }
        XCTAssertEqual(t.segment, .triple(20))
        XCTAssertEqual(d.status, .autoConfirmed)
    }

    func testBoundaryHitGoesToReview() throws {
        let scorer = DetectionScorer(calibration: try makeCalibration(), calibrationErrorMM: 0.3)
        // 0,3 mm neben dem Triple-Draht
        let det = scorer.evaluate(TipCandidate(image: imagePoint(.polar(radius: 106.7, clockwiseAngleFromTop: 0)), confidence: 0.97, sigmaPixels: 2))!
        XCTAssertLessThan(det.geometricConfidence, 0.9)
        guard case .review(let d) = BookingGate().decide(det, calibration: .good) else { return XCTFail("erwartet Review") }
        XCTAssertEqual(d.status, .needsReview)
        XCTAssertEqual(d.alternativeSegment, .single(20))
    }

    func testInsufficientCalibrationNeverAutoBooks() throws {
        let scorer = DetectionScorer(calibration: try makeCalibration(), calibrationErrorMM: 0.3)
        let det = scorer.evaluate(TipCandidate(image: imagePoint(BoardPoint(x: 0, y: 60)), confidence: 0.99))!
        guard case .review = BookingGate().decide(det, calibration: .insufficient) else { return XCTFail() }
    }

    func testNewDartResolver() throws {
        let scorer = DetectionScorer(calibration: try makeCalibration(), calibrationErrorMM: 0.3)
        func det(_ b: BoardPoint) -> DartDetectionResult { scorer.evaluate(TipCandidate(image: imagePoint(b), confidence: 0.95))! }
        var r = NewDartResolver()
        let a = BoardPoint(x: 0, y: 103), b = BoardPoint(x: 5, y: 100), c = BoardPoint(x: -50, y: -50)

        guard case .newDarts(let first) = r.process([det(a)]) else { return XCTFail() }
        XCTAssertEqual(first.count, 1)
        // Dart A leicht versetzt erkannt + neuer Dart B
        guard case .newDarts(let second) = r.process([det(BoardPoint(x: 0.8, y: 102.5)), det(b)]) else { return XCTFail() }
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second[0].boardPoint.distance(to: b), 0, accuracy: 0.01)
        // Dart C verdeckt A: A fehlt, trotzdem kein „Board leer“
        guard case .newDarts(let third) = r.process([det(b), det(c)]) else { return XCTFail() }
        XCTAssertEqual(third.count, 1)
        // Vierter Pfeil wird ignoriert (max. 3 pro Aufnahme)
        XCTAssertEqual(r.process([det(a), det(b), det(c), det(BoardPoint(x: 80, y: 0))]), .noChange)
        // Pfeile gezogen
        XCTAssertEqual(r.process([]), .noChange)
        XCTAssertEqual(r.process([]), .noChange)
        XCTAssertEqual(r.process([]), .boardCleared)
        XCTAssertTrue(r.knownDarts.isEmpty)
    }

    func testReviewQueuePreservesThrowOrder() throws {
        let scorer = DetectionScorer(calibration: try makeCalibration(), calibrationErrorMM: 0.3)
        let gate = BookingGate()
        var q = ReviewQueue()

        let unsure = scorer.evaluate(TipCandidate(image: imagePoint(.polar(radius: 106.8, clockwiseAngleFromTop: 0)), confidence: 0.95))!
        let sure = scorer.evaluate(TipCandidate(image: imagePoint(.polar(radius: 60, clockwiseAngleFromTop: 90)), confidence: 0.98))!

        XCTAssertEqual(q.submit(gate.decide(unsure, calibration: .good)), [])
        XCTAssertEqual(q.submit(gate.decide(sure, calibration: .good)), [])   // zurückgehalten
        XCTAssertTrue(q.isBlocking)

        let released = q.resolve(id: unsure.id, segment: .triple(20))
        XCTAssertEqual(released.map(\.segment), [.triple(20), .single(6)])
        XCTAssertTrue(q.entries.isEmpty)
    }

    func testAdaptiveRateController() {
        var c = AdaptiveRateController()
        c.didCalibrate(at: 0)
        var t = 0.0
        XCTAssertEqual(c.didMeasureMotion(0.0, at: t), .none)
        t += 0.1; XCTAssertEqual(c.didMeasureMotion(0.05, at: t), .none)
        XCTAssertEqual(c.phase, .motion)
        t += 0.1; XCTAssertEqual(c.didMeasureMotion(0.0, at: t), .none)
        XCTAssertEqual(c.phase, .settling)
        t += 0.1; XCTAssertEqual(c.didMeasureMotion(0.0, at: t), .none)
        t += 0.1; XCTAssertEqual(c.didMeasureMotion(0.0, at: t), .runInference)
        XCTAssertEqual(c.phase, .idle)

        // Thermisch kritisch: keine Inferenz mehr
        c.updateThermal(.critical)
        XCTAssertEqual(c.didMeasureMotion(0.5, at: t + 1), .none)
    }

    func testFrameThrottling() {
        var c = AdaptiveRateController()
        XCTAssertTrue(c.shouldExamineFrame(at: 0))
        XCTAssertFalse(c.shouldExamineFrame(at: 0.05))   // 5 Hz im Leerlauf
        XCTAssertTrue(c.shouldExamineFrame(at: 0.21))
    }
}
