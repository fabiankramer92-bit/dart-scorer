import Foundation

/// Ein bestätigter Wurf – der EINZIGE Typ, den die Spiel-Engine annimmt.
///
/// Damit ist auf Typebene sichergestellt, dass unsichere Erkennungsergebnisse nicht
/// versehentlich verbucht werden: Erkennungen müssen erst durch das Buchungs-Gate
/// (automatisch, bei ausreichender Confidence) oder durch den Nutzer (Korrektur/manuelle Eingabe)
/// in einen `ConfirmedThrow` überführt werden.
public struct ConfirmedThrow: Sendable, Hashable, Codable, Identifiable {
    public enum Source: Sendable, Hashable, Codable {
        /// Automatisch gebucht; enthält die Erkennungs-ID und Confidence.
        case automatic(detectionID: UUID, confidence: Double)
        /// Erkennung aus der Korrekturwarteschlange, vom Nutzer bestätigt oder geändert.
        case reviewed(detectionID: UUID, originalSegment: Segment)
        /// Komplett manuell eingegeben (ohne Kamera).
        case manual
    }

    public let id: UUID
    public let segment: Segment
    public let source: Source
    /// Position auf der Scheibe (mm), falls bekannt – für Heatmaps/Statistik.
    public let boardPoint: BoardPoint?
    public let timestamp: Date

    public init(id: UUID = UUID(), segment: Segment, source: Source, boardPoint: BoardPoint? = nil, timestamp: Date = Date()) {
        self.id = id
        self.segment = segment
        self.source = source
        self.boardPoint = boardPoint
        self.timestamp = timestamp
    }

    public var points: Int { segment.points }

    public static func manual(_ segment: Segment) -> ConfirmedThrow {
        ConfirmedThrow(segment: segment, source: .manual)
    }
}
