import Foundation
import DartScoring
import Calibration

/// Rohe Pfeilspitzen-Kandidatur aus dem KI-Modell (Kamerakoordinaten).
public struct TipCandidate: Sendable, Hashable, Codable {
    public var image: ImagePoint
    /// Modell-Confidence [0, 1]
    public var confidence: Double
    /// Geschätzte Lageunsicherheit der Spitze (1σ, Pixel). Kommt vom Tip-Refiner (Heatmap-Breite).
    public var sigmaPixels: Double

    public init(image: ImagePoint, confidence: Double, sigmaPixels: Double = 2.0) {
        self.image = image
        self.confidence = confidence
        self.sigmaPixels = sigmaPixels
    }
}

/// Erkennungsstatus eines Pfeils.
public enum DetectionStatus: String, Sendable, Hashable, Codable {
    /// Erkannt, noch nicht entschieden.
    case pending
    /// Automatisch bestätigt und gebucht.
    case autoConfirmed
    /// Unsicher – liegt in der Korrekturwarteschlange.
    case needsReview
    /// Vom Nutzer korrigiert/bestätigt.
    case corrected
    /// Verworfen (Fehldetektion).
    case rejected
}

/// Vollständiges Erkennungsergebnis eines Pfeils (Anforderung: Koordinaten, Segment, Punktzahl,
/// Confidence, Status).
public struct DartDetectionResult: Sendable, Hashable, Codable, Identifiable {
    public let id: UUID
    public var imagePoint: ImagePoint
    public var boardPoint: BoardPoint
    public var segment: Segment
    public var points: Int { segment.points }
    /// Gesamt-Confidence = Modell-Confidence × geometrische Sicherheit.
    public var confidence: Double
    public var modelConfidence: Double
    /// Wahrscheinlichkeit, dass die Spitze auf der erkannten Seite des nächsten Drahts liegt.
    public var geometricConfidence: Double
    public var distanceToNearestWireMM: Double
    public var alternativeSegment: Segment
    public var status: DetectionStatus
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        imagePoint: ImagePoint,
        boardPoint: BoardPoint,
        segment: Segment,
        confidence: Double,
        modelConfidence: Double,
        geometricConfidence: Double,
        distanceToNearestWireMM: Double,
        alternativeSegment: Segment,
        status: DetectionStatus = .pending,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.imagePoint = imagePoint
        self.boardPoint = boardPoint
        self.segment = segment
        self.confidence = confidence
        self.modelConfidence = modelConfidence
        self.geometricConfidence = geometricConfidence
        self.distanceToNearestWireMM = distanceToNearestWireMM
        self.alternativeSegment = alternativeSegment
        self.status = status
        self.timestamp = timestamp
    }
}

/// Überführt Kamerakoordinaten über die Kalibrierung in ein bewertetes Erkennungsergebnis.
public struct DetectionScorer: Sendable {
    public let calibration: BoardCalibration
    public let calibrationErrorMM: Double
    private let calculator: ScoreCalculator

    public init(calibration: BoardCalibration, calibrationErrorMM: Double) {
        self.calibration = calibration
        self.calibrationErrorMM = calibrationErrorMM
        self.calculator = ScoreCalculator(geometry: calibration.geometry)
    }

    public func evaluate(_ tip: TipCandidate) -> DartDetectionResult? {
        guard let bp = calibration.boardPoint(for: tip.image) else { return nil }
        let scored = calculator.score(bp)
        let mmPerPx = calibration.millimetersPerPixel(at: tip.image) ?? 1
        // Gesamtunsicherheit in mm: Spitzenlokalisierung + Kalibrierfehler (unabhängig angenommen)
        let sigmaMM = max(0.3, ((tip.sigmaPixels * mmPerPx) * (tip.sigmaPixels * mmPerPx) + calibrationErrorMM * calibrationErrorMM).squareRoot())
        let geometric = Self.normalCDF(scored.distanceToNearestWire / sigmaMM)
        return DartDetectionResult(
            imagePoint: tip.image,
            boardPoint: bp,
            segment: scored.segment,
            confidence: tip.confidence * geometric,
            modelConfidence: tip.confidence,
            geometricConfidence: geometric,
            distanceToNearestWireMM: scored.distanceToNearestWire,
            alternativeSegment: scored.alternativeSegment
        )
    }

    static func normalCDF(_ z: Double) -> Double {
        0.5 * (1 + erf(z / 2.0.squareRoot()))
    }
}
