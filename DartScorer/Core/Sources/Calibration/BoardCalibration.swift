import Foundation
import DartScoring

/// Referenzpunkte: Schnittpunkte der 20 Segmentdrähte mit der Außenkante des Double-Rings.
///
/// `id` i liegt auf dem Draht zwischen `BoardGeometry.segmentOrder[i-1]` und `segmentOrder[i]`,
/// also bei Winkel `i·18° − 9°` (im Uhrzeigersinn ab oben).
/// Die vier DeepDarts-Kalibrierpunkte (5|20, 13|6, 17|3, 8|11) entsprechen den IDs 0, 5, 10, 15.
public struct ReferencePointID: Sendable, Hashable, Codable, Comparable {
    public let rawValue: Int
    public init?(_ rawValue: Int) {
        guard (0..<20).contains(rawValue) else { return nil }
        self.rawValue = rawValue
    }
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public static let deepDartsSet: [ReferencePointID] = [0, 5, 10, 15].compactMap(ReferencePointID.init)

    public func boardPoint(geometry: BoardGeometry = .standard) -> BoardPoint {
        .polar(radius: geometry.doubleOuterRadius, clockwiseAngleFromTop: BoardGeometry.wireAngles[rawValue])
    }
}

/// Ein vom Keypoint-Modell erkannter Referenzpunkt.
public struct DetectedReferencePoint: Sendable, Hashable, Codable {
    public var id: ReferencePointID
    public var image: ImagePoint
    public var confidence: Double

    public init(id: ReferencePointID, image: ImagePoint, confidence: Double) {
        self.id = id
        self.image = image
        self.confidence = confidence
    }
}

/// Ergebnis der Kalibrierung: Abbildung Kamera ↔ Scheibe.
public struct BoardCalibration: Sendable, Hashable, Codable {
    /// Kamera (Pixel) → Scheibe (mm)
    public let imageToBoard: Matrix3
    /// Scheibe (mm) → Kamera (Pixel)
    public let boardToImage: Matrix3
    public let imageSize: ImagePoint   // Breite/Höhe in Pixel
    public let usedPoints: [DetectedReferencePoint]
    public let geometry: BoardGeometry

    public func boardPoint(for p: ImagePoint) -> BoardPoint? {
        imageToBoard.apply(x: p.x, y: p.y).map { BoardPoint(x: $0.x, y: $0.y) }
    }

    public func imagePoint(for p: BoardPoint) -> ImagePoint? {
        boardToImage.apply(x: p.x, y: p.y).map { ImagePoint(x: $0.x, y: $0.y) }
    }

    /// Lokaler Maßstab: wie viele mm auf der Scheibe entspricht 1 Pixel an diesem Bildpunkt?
    /// Wird verwendet, um Pixel-Unsicherheit der Spitzenerkennung in mm umzurechnen.
    public func millimetersPerPixel(at p: ImagePoint) -> Double? {
        guard let a = boardPoint(for: p),
              let bx = boardPoint(for: ImagePoint(x: p.x + 1, y: p.y)),
              let by = boardPoint(for: ImagePoint(x: p.x, y: p.y + 1)) else { return nil }
        return max(a.distance(to: bx), a.distance(to: by))
    }
}

public enum Calibrator {

    public enum CalibrationError: Error, Sendable, Equatable {
        case notEnoughReferencePoints(found: Int)
        case degenerate
    }

    /// Mindest-Konfidenz eines Keypoints, um überhaupt verwendet zu werden.
    public static let minimumKeypointConfidence = 0.35

    /// Berechnet die Kalibrierung. Bei mehr als 4 Punkten wird RANSAC verwendet,
    /// sodass einzelne Fehldetektionen (z. B. verdeckte Drähte) aussortiert werden.
    public static func calibrate(
        points: [DetectedReferencePoint],
        imageSize: ImagePoint,
        geometry: BoardGeometry = .standard
    ) throws -> BoardCalibration {
        // Pro ID nur den sichersten Kandidaten
        var best: [ReferencePointID: DetectedReferencePoint] = [:]
        for p in points where p.confidence >= minimumKeypointConfidence {
            if let existing = best[p.id], existing.confidence >= p.confidence { continue }
            best[p.id] = p
        }
        let candidates = best.values.sorted { $0.id < $1.id }
        guard candidates.count >= 4 else {
            throw CalibrationError.notEnoughReferencePoints(found: candidates.count)
        }

        let src = candidates.map { ($0.image.x, $0.image.y) }
        let dst = candidates.map { c -> (Double, Double) in
            let b = c.id.boardPoint(geometry: geometry)
            return (b.x, b.y)
        }
        do {
            // Schwellwert in mm auf der Scheibe
            let (h, inliers) = try Homography.estimateRobust(src: src, dst: dst, inlierThreshold: 4.0)
            guard let inv = h.inverse else { throw CalibrationError.degenerate }
            return BoardCalibration(
                imageToBoard: h,
                boardToImage: inv,
                imageSize: imageSize,
                usedPoints: inliers.map { candidates[$0] },
                geometry: geometry
            )
        } catch is Homography.EstimationError {
            throw CalibrationError.degenerate
        }
    }
}
