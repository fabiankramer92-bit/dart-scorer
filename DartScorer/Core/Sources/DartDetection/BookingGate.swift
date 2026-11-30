import Foundation
import DartScoring
import Calibration

/// Entscheidet, ob ein erkannter Pfeil automatisch gebucht wird oder in die Korrekturwarteschlange geht.
public struct BookingGate: Sendable {

    public struct Policy: Sendable, Hashable, Codable {
        /// Mindest-Confidence für Auto-Buchung bei guter Kalibrierung.
        public var thresholdGood: Double = 0.90
        /// Mindest-Confidence bei nur akzeptabler Kalibrierung.
        public var thresholdAcceptable: Double = 0.96
        /// Mindestabstand zum nächsten Draht (mm) – Grenzfälle immer prüfen lassen.
        public var minimumWireDistanceMM: Double = 0.8
        public init() {}
    }

    public enum Decision: Sendable, Equatable {
        case autoConfirm(ConfirmedThrow, DartDetectionResult)
        case review(DartDetectionResult)
    }

    public var policy: Policy

    public init(policy: Policy = Policy()) {
        self.policy = policy
    }

    public func decide(_ detection: DartDetectionResult, calibration verdict: CalibrationQuality.Verdict) -> Decision {
        var d = detection
        let threshold: Double
        switch verdict {
        case .good: threshold = policy.thresholdGood
        case .acceptable: threshold = policy.thresholdAcceptable
        case .insufficient:
            d.status = .needsReview
            return .review(d)
        }
        guard d.confidence >= threshold, d.distanceToNearestWireMM >= policy.minimumWireDistanceMM else {
            d.status = .needsReview
            return .review(d)
        }
        d.status = .autoConfirmed
        let t = ConfirmedThrow(
            segment: d.segment,
            source: .automatic(detectionID: d.id, confidence: d.confidence),
            boardPoint: d.boardPoint,
            timestamp: d.timestamp
        )
        return .autoConfirm(t, d)
    }
}

/// Korrekturwarteschlange für unsichere Würfe.
///
/// Reihenfolge bleibt erhalten: Würfe müssen in Wurfreihenfolge in die Engine gelangen.
/// Deshalb blockiert ein offener Eintrag die Buchung nachfolgender (auch sicherer) Würfe
/// desselben Spielers – diese werden als `heldBack` vorgemerkt und nach der Klärung gebucht.
public struct ReviewQueue: Sendable {

    public enum Entry: Sendable, Equatable, Identifiable {
        case needsReview(DartDetectionResult)
        case heldBack(ConfirmedThrow, DartDetectionResult)

        public var id: UUID {
            switch self {
            case .needsReview(let d): d.id
            case .heldBack(_, let d): d.id
            }
        }
        public var detection: DartDetectionResult {
            switch self {
            case .needsReview(let d): d
            case .heldBack(_, let d): d
            }
        }
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    public var isBlocking: Bool { entries.contains { if case .needsReview = $0 { true } else { false } } }
    public var pendingReviewCount: Int { entries.filter { if case .needsReview = $0 { true } else { false } }.count }

    /// Nimmt eine Gate-Entscheidung entgegen. Gibt die Würfe zurück, die SOFORT gebucht werden dürfen.
    public mutating func submit(_ decision: BookingGate.Decision) -> [ConfirmedThrow] {
        switch decision {
        case .autoConfirm(let t, let d):
            if entries.isEmpty { return [t] }
            entries.append(.heldBack(t, d))
            return []
        case .review(let d):
            entries.append(.needsReview(d))
            return []
        }
    }

    /// Nutzer bestätigt/korrigiert einen Eintrag. Gibt die nun buchbaren Würfe in Reihenfolge zurück.
    public mutating func resolve(id: UUID, segment: Segment) -> [ConfirmedThrow] {
        guard let idx = entries.firstIndex(where: { $0.id == id }),
              case .needsReview(let d) = entries[idx] else { return [] }
        let t = ConfirmedThrow(
            segment: segment,
            source: .reviewed(detectionID: d.id, originalSegment: d.segment),
            boardPoint: d.boardPoint,
            timestamp: d.timestamp
        )
        entries[idx] = .heldBack(t, d)
        return flush()
    }

    /// Nutzer verwirft eine Fehldetektion.
    public mutating func reject(id: UUID) -> [ConfirmedThrow] {
        entries.removeAll { $0.id == id }
        return flush()
    }

    public mutating func clear() { entries.removeAll() }

    /// Gibt alle Würfe vom Anfang der Warteschlange frei, bis zum ersten ungeklärten Eintrag.
    private mutating func flush() -> [ConfirmedThrow] {
        var out: [ConfirmedThrow] = []
        while let first = entries.first, case .heldBack(let t, _) = first {
            out.append(t)
            entries.removeFirst()
        }
        return out
    }
}
