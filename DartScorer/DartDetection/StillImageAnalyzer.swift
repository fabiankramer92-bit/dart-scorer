import CoreGraphics
import Foundation
import Vision
import Calibration
import DartDetection

/// Analysiert ein einzelnes Standbild (Testmodus / Fotobibliothek) mit derselben Kette wie live.
struct StillImageAnalysis: Sendable {
    var imageSize: CGSize
    var referencePoints: [DetectedReferencePoint]
    var calibration: BoardCalibration?
    var quality: CalibrationQuality?
    var detections: [DartDetectionResult]
    var calibrationError: String?
    var durationMilliseconds: Double
}

struct StillImageAnalyzer: Sendable {
    let engine: InferenceEngine
    var gate = BookingGate()

    func analyze(_ image: CGImage) throws -> StillImageAnalysis {
        let start = CFAbsoluteTimeGetCurrent()
        let size = CGSize(width: image.width, height: image.height)
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])

        let points = try engine.detectReferencePoints(handler: handler, imageSize: size)
        var result = StillImageAnalysis(imageSize: size, referencePoints: points, detections: [], durationMilliseconds: 0)
        do {
            let cal = try Calibrator.calibrate(points: points, imageSize: ImagePoint(x: size.width, y: size.height))
            let q = CalibrationQualityAssessor.assess(cal)
            result.calibration = cal
            result.quality = q
            let scorer = DetectionScorer(calibration: cal, calibrationErrorMM: max(0.3, q.reprojectionErrorMM))
            let tips = try engine.detectTips(handler: handler, imageSize: size)
            result.detections = tips.compactMap(scorer.evaluate).map { det in
                switch gate.decide(det, calibration: q.verdict) {
                case .autoConfirm(_, let d): d
                case .review(let d): d
                }
            }
        } catch {
            result.calibrationError = String(describing: error)
        }
        result.durationMilliseconds = (CFAbsoluteTimeGetCurrent() - start) * 1000
        return result
    }
}
