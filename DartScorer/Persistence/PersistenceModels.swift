import Foundation
import SwiftData
import DartScoring
import GameEngine

/// SwiftData-Schema. Spielstände werden als Ereignisliste (JSON) gespeichert – der Zustand ist
/// daraus jederzeit exakt rekonstruierbar (siehe `MatchEngine(players:settings:events:)`).
/// Zusätzlich wird jeder Pfeil einzeln abgelegt, damit Statistiken/Heatmaps ohne Replay abfragbar sind.

@Model
final class PlayerRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date

    init(id: UUID = UUID(), name: String, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }

    var player: Player { Player(id: id, name: name) }
}

@Model
final class MatchRecord {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var finishedAt: Date?
    var playerIDs: [UUID]
    var playerNames: [String]
    var settingsJSON: Data
    var eventsJSON: Data
    var winnerIndex: Int?
    var modeDescription: String

    @Relationship(deleteRule: .cascade, inverse: \ThrowRecord.match)
    var throwRecords: [ThrowRecord] = []

    init(id: UUID = UUID(), players: [Player], settings: MatchSettings) throws {
        self.id = id
        self.createdAt = .now
        self.playerIDs = players.map(\.id)
        self.playerNames = players.map(\.name)
        self.settingsJSON = try JSONEncoder().encode(settings)
        self.eventsJSON = try JSONEncoder().encode([MatchEvent]())
        self.modeDescription = switch settings.mode {
        case .x01(let s): "\(s.startScore)"
        case .cricket: "Cricket"
        }
    }

    var players: [Player] { zip(playerIDs, playerNames).map { Player(id: $0, name: $1) } }

    func restoreEngine() throws -> MatchEngine {
        let settings = try JSONDecoder().decode(MatchSettings.self, from: settingsJSON)
        let events = try JSONDecoder().decode([MatchEvent].self, from: eventsJSON)
        return MatchEngine(players: players, settings: settings, events: events)
    }
}

/// Ein einzelner Pfeil mit allen Erkennungsdaten (Anforderung: Koordinaten, Segment, Punktzahl,
/// Confidence, Erkennungsstatus).
@Model
final class ThrowRecord {
    @Attribute(.unique) var id: UUID
    var match: MatchRecord?
    var playerIndex: Int
    var segmentCode: String
    var points: Int
    var boardX: Double?
    var boardY: Double?
    var imageX: Double?
    var imageY: Double?
    var confidence: Double?
    /// DetectionStatus.rawValue bzw. "manual"
    var status: String
    var originalSegmentCode: String?
    var timestamp: Date

    init(from t: ConfirmedThrow, playerIndex: Int, imageX: Double? = nil, imageY: Double? = nil) {
        id = t.id
        self.playerIndex = playerIndex
        segmentCode = t.segment.description
        points = t.points
        boardX = t.boardPoint?.x
        boardY = t.boardPoint?.y
        self.imageX = imageX
        self.imageY = imageY
        timestamp = t.timestamp
        switch t.source {
        case .automatic(_, let c):
            confidence = c
            status = "autoConfirmed"
        case .reviewed(_, let original):
            status = "corrected"
            originalSegmentCode = original.description
        case .manual:
            status = "manual"
        }
    }
}

/// Testmodus: ein importiertes Bild mit KI-Ergebnis und manuell markierter Wahrheit.
@Model
final class DetectionSampleRecord {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    @Attribute(.externalStorage) var imageData: Data
    var imageWidth: Double
    var imageHeight: Double
    /// Gruppierungsschlüssel für den Datensatz-Split (Session/Spielsituation/Scheibe) – verhindert,
    /// dass ähnliche Bilder einer Situation in Training UND Test landen.
    var sessionTag: String
    var boardTag: String
    var predictionsJSON: Data       // [DartDetectionResult]
    var truthJSON: Data             // [TruthMark]
    var referencePointsJSON: Data   // [DetectedReferencePoint] (für Keypoint-Labels)
    var notes: String
    var errorCategories: [String]

    init(imageData: Data, imageWidth: Double, imageHeight: Double, sessionTag: String, boardTag: String) {
        id = UUID()
        createdAt = .now
        self.imageData = imageData
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.sessionTag = sessionTag
        self.boardTag = boardTag
        predictionsJSON = Data("[]".utf8)
        truthJSON = Data("[]".utf8)
        referencePointsJSON = Data("[]".utf8)
        notes = ""
        errorCategories = []
    }
}

enum PersistenceController {
    static let schema = Schema([PlayerRecord.self, MatchRecord.self, ThrowRecord.self, DetectionSampleRecord.self])

    /// Rein lokal – keine CloudKit-Synchronisierung (Anforderung: keine Cloud-Abhängigkeit).
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }
}
