import Foundation
import DartScoring
import DartDetection

/// Vergleich einer KI-Erkennung mit der tatsächlichen (manuell markierten) Pfeilposition.
public struct DetectionComparison: Sendable, Hashable, Codable {
    public var predicted: DartDetectionResult?
    public var truthPoint: BoardPoint?
    public var truthSegment: Segment
    public var errorNote: String?

    public init(predicted: DartDetectionResult?, truthPoint: BoardPoint?, truthSegment: Segment, errorNote: String? = nil) {
        self.predicted = predicted
        self.truthPoint = truthPoint
        self.truthSegment = truthSegment
        self.errorNote = errorNote
    }

    public var segmentCorrect: Bool { predicted?.segment == truthSegment }
    public var scoreCorrect: Bool { predicted?.points == truthSegment.points }
    public var positionErrorMM: Double? {
        guard let p = predicted?.boardPoint, let t = truthPoint else { return nil }
        return p.distance(to: t)
    }
}

/// Genauigkeitsstatistik für den Entwicklungsmodus.
public struct DetectionAccuracyReport: Sendable, Hashable, Codable {
    public var samples = 0
    public var missedDarts = 0          // Pfeil vorhanden, keine Erkennung
    public var falsePositives = 0       // Erkennung ohne echten Pfeil
    public var segmentCorrect = 0
    public var scoreCorrect = 0
    public var meanErrorMM = 0.0
    public var p95ErrorMM = 0.0
    /// Anteil der Auto-Buchungen, die falsch waren (entscheidend für Nutzervertrauen).
    public var autoConfirmedWrongRate = 0.0
    public var autoConfirmRate = 0.0
    /// Anteil korrekter Gesamtpunktzahl je Bild (PCS, vergleichbar mit DeepDarts).
    public var percentCorrectScore = 0.0

    public var segmentAccuracy: Double { samples > 0 ? Double(segmentCorrect) / Double(samples) : 0 }
}

public enum DetectionAccuracyCalculator {

    /// - Parameters:
    ///   - images: pro Bild die Vergleiche; `falsePositives` = Erkennungen ohne Gegenstück.
    public static func report(images: [(comparisons: [DetectionComparison], falsePositives: Int)]) -> DetectionAccuracyReport {
        var r = DetectionAccuracyReport()
        var errors: [Double] = []
        var autoTotal = 0, autoWrong = 0
        var imagesCorrect = 0

        for img in images {
            var predictedTotal = 0, truthTotal = 0
            r.falsePositives += img.falsePositives
            for c in img.comparisons {
                r.samples += 1
                truthTotal += c.truthSegment.points
                guard let p = c.predicted else { r.missedDarts += 1; continue }
                predictedTotal += p.points
                if c.segmentCorrect { r.segmentCorrect += 1 }
                if c.scoreCorrect { r.scoreCorrect += 1 }
                if let e = c.positionErrorMM { errors.append(e) }
                if p.status == .autoConfirmed {
                    autoTotal += 1
                    if !c.segmentCorrect { autoWrong += 1 }
                }
            }
            if predictedTotal == truthTotal && img.falsePositives == 0 && !img.comparisons.contains(where: { $0.predicted == nil }) {
                imagesCorrect += 1
            }
        }
        if !errors.isEmpty {
            errors.sort()
            r.meanErrorMM = errors.reduce(0, +) / Double(errors.count)
            r.p95ErrorMM = errors[min(errors.count - 1, Int((Double(errors.count) * 0.95).rounded(.up)) - 1)]
        }
        let detected = r.samples - r.missedDarts
        r.autoConfirmRate = detected > 0 ? Double(autoTotal) / Double(detected) : 0
        r.autoConfirmedWrongRate = autoTotal > 0 ? Double(autoWrong) / Double(autoTotal) : 0
        r.percentCorrectScore = images.isEmpty ? 0 : Double(imagesCorrect) / Double(images.count)
        return r
    }
}
