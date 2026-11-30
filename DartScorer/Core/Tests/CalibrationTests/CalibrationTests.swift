import XCTest
@testable import Calibration
import DartScoring

final class CalibrationTests: XCTestCase {

    /// Simulierte Kamera: Scheibe (mm) → Bild (px) mit Perspektive.
    let truth = Matrix3([2.1, 0.35, 960, -0.2, -1.8, 540, 0.0004, 0.0002, 1])

    func project(_ p: BoardPoint, _ h: Matrix3) -> ImagePoint {
        let r = h.apply(x: p.x, y: p.y)!
        return ImagePoint(x: r.x, y: r.y)
    }

    func referencePoints(ids: [Int], noise: Double = 0) -> [DetectedReferencePoint] {
        var rng = SplitMix64(seed: 42)
        return ids.map { i in
            let id = ReferencePointID(i)!
            var ip = project(id.boardPoint(), truth)
            if noise > 0 {
                ip.x += (Double(rng.next() % 2001) / 1000 - 1) * noise
                ip.y += (Double(rng.next() % 2001) / 1000 - 1) * noise
            }
            return DetectedReferencePoint(id: id, image: ip, confidence: 0.9)
        }
    }

    func testExactHomographyFromFourDeepDartsPoints() throws {
        let cal = try Calibrator.calibrate(points: referencePoints(ids: [0, 5, 10, 15]), imageSize: ImagePoint(x: 1920, y: 1080))
        for probe in [BoardPoint(x: 0, y: 0), BoardPoint(x: 50, y: -80), .polar(radius: 103, clockwiseAngleFromTop: 0)] {
            let img = project(probe, truth)
            let back = cal.boardPoint(for: img)!
            XCTAssertEqual(back.distance(to: probe), 0, accuracy: 1e-6)
        }
    }

    func testRansacRejectsOutlier() throws {
        var pts = referencePoints(ids: Array(0..<20), noise: 0.5)
        // Grobe Fehldetektion
        pts[3].image.x += 80
        let cal = try Calibrator.calibrate(points: pts, imageSize: ImagePoint(x: 1920, y: 1080))
        XCTAssertFalse(cal.usedPoints.contains { $0.id.rawValue == 3 })
        let probe = BoardPoint(x: 20, y: 30)
        XCTAssertLessThan(cal.boardPoint(for: project(probe, truth))!.distance(to: probe), 1.0)
    }

    func testTooFewPoints() {
        XCTAssertThrowsError(try Calibrator.calibrate(points: referencePoints(ids: [0, 5, 10]), imageSize: ImagePoint(x: 1920, y: 1080)))
    }

    func testLowConfidencePointsIgnored() {
        var pts = referencePoints(ids: [0, 5, 10, 15])
        pts[0].confidence = 0.1
        XCTAssertThrowsError(try Calibrator.calibrate(points: pts, imageSize: ImagePoint(x: 1920, y: 1080)))
    }

    func testDeepDartsReferenceAngles() {
        let angles = ReferencePointID.deepDartsSet.map { BoardGeometry.wireAngles[$0.rawValue] }
        XCTAssertEqual(angles, [-9, 81, 171, 261])
        // zwischen 20 und 5, 13 und 6, 17 und 3, 8 und 11
        let calc = ScoreCalculator()
        XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: -8)), .single(20))
        XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: -10)), .single(5))
        XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: 80)), .single(13))
        XCTAssertEqual(calc.segment(at: .polar(radius: 60, clockwiseAngleFromTop: 82)), .single(6))
    }

    func testQualityGoodForFrontalLargeBoard() throws {
        // Frontal: 2,5 px/mm, zentriert in 1080×1080
        let frontal = Matrix3([2.5, 0, 540, 0, -2.5, 540, 0, 0, 1])
        let pts = (0..<20).map { i -> DetectedReferencePoint in
            let id = ReferencePointID(i)!
            return DetectedReferencePoint(id: id, image: project(id.boardPoint(), frontal), confidence: 0.95)
        }
        let cal = try Calibrator.calibrate(points: pts, imageSize: ImagePoint(x: 1080, y: 1080))
        let q = CalibrationQualityAssessor.assess(cal)
        XCTAssertEqual(q.verdict, .good, "\(q)")
        XCTAssertEqual(q.axisRatio, 1, accuracy: 0.01)
    }

    func testQualitySuggestsMovingCloserForTinyBoard() throws {
        let tiny = Matrix3([0.5, 0, 540, 0, -0.5, 540, 0, 0, 1])
        let pts = (0..<20).map { i -> DetectedReferencePoint in
            let id = ReferencePointID(i)!
            return DetectedReferencePoint(id: id, image: project(id.boardPoint(), tiny), confidence: 0.95)
        }
        let cal = try Calibrator.calibrate(points: pts, imageSize: ImagePoint(x: 1080, y: 1080))
        let q = CalibrationQualityAssessor.assess(cal)
        XCTAssertEqual(q.verdict, .insufficient)
        XCTAssertTrue(q.hints.contains(.moveCloser))
    }

    func testQualityDetectsObliqueAngle() throws {
        // starke Stauchung in x → flacher Winkel
        let oblique = Matrix3([0.9, 0, 540, 0, -2.5, 540, 0, 0, 1])
        let pts = (0..<20).map { i -> DetectedReferencePoint in
            let id = ReferencePointID(i)!
            return DetectedReferencePoint(id: id, image: project(id.boardPoint(), oblique), confidence: 0.95)
        }
        let cal = try Calibrator.calibrate(points: pts, imageSize: ImagePoint(x: 1080, y: 1080))
        let q = CalibrationQualityAssessor.assess(cal)
        XCTAssertEqual(q.verdict, .insufficient)
        XCTAssertTrue(q.hints.contains(.reduceViewingAngle))
    }

    func testStabilizer() throws {
        let cal = try Calibrator.calibrate(points: referencePoints(ids: [0, 5, 10, 15]), imageSize: ImagePoint(x: 1920, y: 1080))
        var s = CalibrationStabilizer(window: 3)
        XCTAssertFalse(s.add(cal))
        XCTAssertFalse(s.add(cal))
        XCTAssertTrue(s.add(cal))
        XCTAssertFalse(s.add(cal))   // unverändert → kein neues Ereignis
        XCTAssertFalse(s.cameraMoved(cal))
    }
}
