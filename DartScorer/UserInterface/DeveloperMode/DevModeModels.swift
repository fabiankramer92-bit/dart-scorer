#if INTERNAL_TOOLS
import Foundation
import DartScoring
import Calibration
import DartDetection
import Statistics

/// Manuell markierte tatsächliche Pfeilspitze.
struct TruthMark: Codable, Hashable, Identifiable {
    var id = UUID()
    var image: ImagePoint
    var board: BoardPoint?
    var segment: Segment
}

/// Kategorien zur Dokumentation von Erkennungsfehlern.
enum ErrorCategory: String, CaseIterable, Codable, Identifiable {
    case missedDart = "Pfeil nicht erkannt"
    case falsePositive = "Fehldetektion"
    case wrongSegmentBoundary = "Falsches Feld (Grenzfall)"
    case wrongSegmentClear = "Falsches Feld (eindeutig)"
    case occlusion = "Verdeckung durch anderen Pfeil"
    case calibrationFailed = "Kalibrierung fehlgeschlagen"
    case lighting = "Licht/Schatten"
    case motionBlur = "Bewegungsunschärfe"
    var id: String { rawValue }
}

extension DetectionSampleRecord {
    var predictions: [DartDetectionResult] {
        get { (try? JSONDecoder().decode([DartDetectionResult].self, from: predictionsJSON)) ?? [] }
        set { predictionsJSON = (try? JSONEncoder().encode(newValue)) ?? predictionsJSON }
    }
    var truth: [TruthMark] {
        get { (try? JSONDecoder().decode([TruthMark].self, from: truthJSON)) ?? [] }
        set { truthJSON = (try? JSONEncoder().encode(newValue)) ?? truthJSON }
    }
    var referencePoints: [DetectedReferencePoint] {
        get { (try? JSONDecoder().decode([DetectedReferencePoint].self, from: referencePointsJSON)) ?? [] }
        set { referencePointsJSON = (try? JSONEncoder().encode(newValue)) ?? referencePointsJSON }
    }

    /// Ordnet Vorhersagen den markierten Spitzen zu (Greedy, max. 12 mm bzw. 25 px).
    func comparisons() -> (comparisons: [DetectionComparison], falsePositives: Int) {
        let preds = predictions
        let marks = truth
        var pairs: [(p: Int, t: Int, d: Double)] = []
        for (i, p) in preds.enumerated() {
            for (j, t) in marks.enumerated() {
                if let tb = t.board {
                    let d = p.boardPoint.distance(to: tb)
                    if d <= 12 { pairs.append((i, j, d)) }
                } else {
                    let d = p.imagePoint.distance(to: t.image)
                    if d <= 25 { pairs.append((i, j, d)) }
                }
            }
        }
        pairs.sort { $0.d < $1.d }
        var usedP = Set<Int>(), usedT = Set<Int>()
        var matched: [Int: Int] = [:]   // truth → pred
        for pr in pairs where !usedP.contains(pr.p) && !usedT.contains(pr.t) {
            usedP.insert(pr.p); usedT.insert(pr.t); matched[pr.t] = pr.p
        }
        let comps = marks.enumerated().map { j, t in
            DetectionComparison(predicted: matched[j].map { preds[$0] }, truthPoint: t.board, truthSegment: t.segment,
                                errorNote: notes.isEmpty ? nil : notes)
        }
        return (comps, preds.count - usedP.count)
    }
}
#endif
