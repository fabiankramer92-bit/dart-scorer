import Foundation
import DartScoring

/// Unterscheidet neue Pfeile von bereits steckenden Pfeilen.
///
/// Ansatz: Die Pfeile der laufenden Aufnahme (max. 3) werden in Scheibenkoordinaten gemerkt.
/// Jede neue stabile Erkennung wird gegen diese Liste gematcht (Greedy nach Abstand).
/// Nicht zuordenbare Spitzen sind neue Pfeile. Dass ein neuer Pfeil einen alten verdecken kann,
/// wird toleriert: Ein fehlender alter Pfeil gilt NICHT als entfernt, solange noch andere sichtbar sind.
/// Erst wenn über mehrere stabile Auswertungen keine Spitze mehr sichtbar ist, gilt die Scheibe als leer.
public struct NewDartResolver: Sendable {

    public enum Event: Sendable, Equatable {
        case newDarts([DartDetectionResult])
        case boardCleared
        case noChange
    }

    public let matchRadiusMM: Double
    public let emptyFramesForClear: Int
    public let maxDartsPerVisit: Int

    public private(set) var knownDarts: [DartDetectionResult] = []
    private var consecutiveEmpty = 0

    public init(matchRadiusMM: Double = 8, emptyFramesForClear: Int = 3, maxDartsPerVisit: Int = 3) {
        self.matchRadiusMM = matchRadiusMM
        self.emptyFramesForClear = emptyFramesForClear
        self.maxDartsPerVisit = maxDartsPerVisit
    }

    /// Verarbeitet die Erkennungen EINES stabilen Frames (nach Bewegungsende).
    public mutating func process(_ detections: [DartDetectionResult]) -> Event {
        if detections.isEmpty {
            guard !knownDarts.isEmpty else { return .noChange }
            consecutiveEmpty += 1
            if consecutiveEmpty >= emptyFramesForClear {
                knownDarts.removeAll()
                consecutiveEmpty = 0
                return .boardCleared
            }
            return .noChange
        }
        consecutiveEmpty = 0

        // Greedy-Matching nach aufsteigendem Abstand
        var pairs: [(det: Int, known: Int, d: Double)] = []
        for (i, det) in detections.enumerated() {
            for (j, k) in knownDarts.enumerated() {
                let d = det.boardPoint.distance(to: k.boardPoint)
                if d <= matchRadiusMM { pairs.append((i, j, d)) }
            }
        }
        pairs.sort { $0.d < $1.d }
        var usedDet = Set<Int>(), usedKnown = Set<Int>()
        for p in pairs where !usedDet.contains(p.det) && !usedKnown.contains(p.known) {
            usedDet.insert(p.det)
            usedKnown.insert(p.known)
        }

        let capacity = max(0, maxDartsPerVisit - knownDarts.count)
        let newOnes = detections.enumerated()
            .filter { !usedDet.contains($0.offset) }
            .map(\.element)
            .sorted { $0.confidence > $1.confidence }
            .prefix(capacity)

        guard !newOnes.isEmpty else { return .noChange }
        knownDarts.append(contentsOf: newOnes)
        return .newDarts(Array(newOnes))
    }

    /// Manuelles Zurücksetzen (z. B. Spielerwechsel per Button, wenn Pfeile nicht gezogen wurden).
    public mutating func reset() {
        knownDarts.removeAll()
        consecutiveEmpty = 0
    }
}
