import Foundation
import DartScoring

/// Konkreter Hinweis an den Nutzer, wie das Smartphone neu positioniert werden soll.
public enum RepositionHint: String, Sendable, Hashable, Codable, CaseIterable {
    case moveCloser          // Scheibe zu klein im Bild
    case moveFurther         // Scheibe ragt aus dem Bild
    case centerBoard         // Scheibe zu nah am Bildrand
    case reduceViewingAngle  // Blickwinkel zu flach
    case improveLighting     // Keypoints unsicher (Licht/Schärfe)
    case clearView           // zu wenige Referenzpunkte sichtbar (Verdeckung)
    case holdStill           // Kalibrierung schwankt zwischen Frames

    public var message: String {
        switch self {
        case .moveCloser: "Smartphone näher an die Scheibe bringen."
        case .moveFurther: "Smartphone weiter weg stellen – die Scheibe muss vollständig im Bild sein."
        case .centerBoard: "Scheibe mittiger ins Bild bringen."
        case .reduceViewingAngle: "Blickwinkel ist zu flach – Smartphone frontaler zur Scheibe ausrichten."
        case .improveLighting: "Beleuchtung verbessern oder Kamera reinigen – Referenzpunkte sind unscharf."
        case .clearView: "Zu wenige Referenzpunkte sichtbar – freie Sicht auf den Double-Ring herstellen."
        case .holdStill: "Smartphone ruhig und stabil aufstellen."
        }
    }
}

public struct CalibrationQuality: Sendable, Hashable, Codable {
    public enum Verdict: String, Sendable, Hashable, Codable {
        case good          // automatische Buchung erlaubt
        case acceptable    // Buchung erlaubt, aber strengere Confidence-Schwelle
        case insufficient  // keine automatische Buchung; Neupositionierung nötig
    }

    public var verdict: Verdict
    public var hints: [RepositionHint]
    /// RMS-Reprojektionsfehler der verwendeten Referenzpunkte in mm (0 bei genau 4 Punkten).
    public var reprojectionErrorMM: Double
    /// Verhältnis kleine/große Halbachse der abgebildeten Double-Ellipse (1 = frontal).
    public var axisRatio: Double
    /// Durchmesser der Scheibe relativ zur kürzeren Bildseite.
    public var relativeBoardSize: Double
    public var meanKeypointConfidence: Double
    public var pointCount: Int
    /// Geschätzte Auflösung im Double-Ring (mm pro Pixel) – je kleiner, desto genauer.
    public var millimetersPerPixel: Double
}

public struct CalibrationQualityThresholds: Sendable, Hashable, Codable {
    public var minRelativeBoardSize = 0.35
    public var goodRelativeBoardSize = 0.55
    public var minAxisRatio = 0.45
    public var goodAxisRatio = 0.65
    public var minMeanConfidence = 0.55
    public var goodMeanConfidence = 0.75
    public var maxReprojectionErrorMM = 3.0
    public var goodReprojectionErrorMM = 1.5
    public var edgeMarginFraction = 0.02
    public var maxMillimetersPerPixel = 1.5

    public init() {}
    public static let `default` = CalibrationQualityThresholds()
}

public enum CalibrationQualityAssessor {

    public static func assess(
        _ cal: BoardCalibration,
        thresholds t: CalibrationQualityThresholds = .default
    ) -> CalibrationQuality {
        var hints: [RepositionHint] = []
        var insufficient = false
        var acceptableOnly = false

        // 1) Reprojektionsfehler
        let errors = cal.usedPoints.compactMap { p -> Double? in
            guard let b = cal.boardPoint(for: p.image) else { return nil }
            return b.distance(to: p.id.boardPoint(geometry: cal.geometry))
        }
        let rms = errors.isEmpty ? .infinity : (errors.map { $0 * $0 }.reduce(0, +) / Double(errors.count)).squareRoot()
        if rms > t.maxReprojectionErrorMM { insufficient = true; hints.append(.holdStill) }
        else if rms > t.goodReprojectionErrorMM { acceptableOnly = true }

        // 2) Keypoint-Konfidenz
        let meanConf = cal.usedPoints.isEmpty ? 0 : cal.usedPoints.map(\.confidence).reduce(0, +) / Double(cal.usedPoints.count)
        if meanConf < t.minMeanConfidence { insufficient = true; hints.append(.improveLighting) }
        else if meanConf < t.goodMeanConfidence { acceptableOnly = true }

        // 3) Abdeckung: Punkte sollten mindestens 3 Quadranten abdecken
        let quadrants = Set(cal.usedPoints.map { Int(BoardGeometry.wireAngles[$0.id.rawValue].rounded(.down) + 9) / 90 })
        if quadrants.count < 3 { insufficient = true; hints.append(.clearView) }

        // 4) Abgebildeter Double-Ring: Größe, Lage, Achsverhältnis
        let ring = stride(from: 0.0, to: 360.0, by: 5.0).compactMap {
            cal.imagePoint(for: .polar(radius: cal.geometry.doubleOuterRadius, clockwiseAngleFromTop: $0))
        }
        let w = cal.imageSize.x, h = cal.imageSize.y
        var axisRatio = 0.0
        var relSize = 0.0
        if ring.count == 72 {
            let minX = ring.map(\.x).min()!, maxX = ring.map(\.x).max()!
            let minY = ring.map(\.y).min()!, maxY = ring.map(\.y).max()!
            // Durchmesser über gegenüberliegende Punkte (robuster als Abstand zum projizierten Zentrum,
            // weil das Zentrum perspektivisch nicht in der Ellipsenmitte liegt)
            let half = ring.count / 2
            let diameters = (0..<half).map { ring[$0].distance(to: ring[$0 + half]) }
            let major = diameters.max() ?? 0
            let minor = diameters.min() ?? 0
            axisRatio = major > 0 ? minor / major : 0
            relSize = major / min(w, h)

            let margin = t.edgeMarginFraction * min(w, h)
            let outOfFrame = minX < margin || minY < margin || maxX > w - margin || maxY > h - margin
            if outOfFrame { insufficient = true; hints.append(.moveFurther) }
            else {
                let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
                if abs(cx - w / 2) > 0.25 * w || abs(cy - h / 2) > 0.25 * h { acceptableOnly = true; hints.append(.centerBoard) }
            }
        } else {
            // Teile des Rings liegen hinter der Kamera-Fernlinie → extrem flacher Winkel
            insufficient = true
            hints.append(.reduceViewingAngle)
        }

        if relSize < t.minRelativeBoardSize { insufficient = true; hints.append(.moveCloser) }
        else if relSize < t.goodRelativeBoardSize { acceptableOnly = true }

        if axisRatio < t.minAxisRatio { insufficient = true; hints.append(.reduceViewingAngle) }
        else if axisRatio < t.goodAxisRatio { acceptableOnly = true }

        // 5) Auflösung am Double-Ring (ungünstigste Stelle)
        let mmPerPx = ring.compactMap { cal.millimetersPerPixel(at: $0) }.max() ?? .infinity
        if mmPerPx > t.maxMillimetersPerPixel { insufficient = true; if !hints.contains(.moveCloser) { hints.append(.moveCloser) } }

        let verdict: CalibrationQuality.Verdict = insufficient ? .insufficient : (acceptableOnly ? .acceptable : .good)
        var unique: [RepositionHint] = []
        for hint in hints where !unique.contains(hint) { unique.append(hint) }

        return CalibrationQuality(
            verdict: verdict,
            hints: unique,
            reprojectionErrorMM: rms.isFinite ? rms : 999,
            axisRatio: axisRatio,
            relativeBoardSize: relSize,
            meanKeypointConfidence: meanConf,
            pointCount: cal.usedPoints.count,
            millimetersPerPixel: mmPerPx.isFinite ? mmPerPx : 999
        )
    }
}

/// Glättet die Kalibrierung über mehrere Frames und erkennt, ob sich die Kamera bewegt hat.
public struct CalibrationStabilizer: Sendable {
    public private(set) var stable: BoardCalibration?
    private var recent: [BoardCalibration] = []
    public let window: Int
    /// Maximale Abweichung (Pixel) der abgebildeten Referenzpunkte, um als „gleich“ zu gelten.
    public let tolerancePixels: Double

    public init(window: Int = 5, tolerancePixels: Double = 3.0) {
        self.window = window
        self.tolerancePixels = tolerancePixels
    }

    /// Liefert true, wenn eine (neue) stabile Kalibrierung vorliegt.
    @discardableResult
    public mutating func add(_ cal: BoardCalibration) -> Bool {
        recent.append(cal)
        if recent.count > window { recent.removeFirst() }
        guard recent.count == window else { return false }
        let reference = recent[0]
        let consistent = recent.allSatisfy { Self.maxDeviation(reference, $0) <= tolerancePixels }
        if consistent {
            if let s = stable, Self.maxDeviation(s, cal) <= tolerancePixels { return false }
            stable = cal
            return true
        }
        return false
    }

    /// Prüft, ob die Kamera gegenüber der stabilen Kalibrierung bewegt wurde.
    public func cameraMoved(_ cal: BoardCalibration) -> Bool {
        guard let s = stable else { return false }
        return Self.maxDeviation(s, cal) > tolerancePixels * 3
    }

    public mutating func reset() {
        stable = nil
        recent.removeAll()
    }

    static func maxDeviation(_ a: BoardCalibration, _ b: BoardCalibration) -> Double {
        let probes = (0..<8).map { BoardPoint.polar(radius: 170, clockwiseAngleFromTop: Double($0) * 45) } + [BoardPoint(x: 0, y: 0)]
        return probes.compactMap { p -> Double? in
            guard let pa = a.imagePoint(for: p), let pb = b.imagePoint(for: p) else { return nil }
            return pa.distance(to: pb)
        }.max() ?? .infinity
    }
}
