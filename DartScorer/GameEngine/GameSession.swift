import Foundation
import Observation
import SwiftData
import DartScoring
import DartDetection
import GameEngine
import Calibration

/// Verbindet Spiel-Engine, Korrekturwarteschlange, Erkennung und Persistenz für die UI.
///
/// Trennung: Die Erkennung liefert nur `DetectionEvent`s. Ausschließlich `ConfirmedThrow`s
/// (aus dem Buchungs-Gate oder vom Nutzer) erreichen `MatchEngine.record`.
@MainActor
@Observable
final class GameSession {
    private(set) var engine: MatchEngine
    private(set) var reviewQueue = ReviewQueue()
    private(set) var lastResult: MatchEngine.RecordResult?
    private(set) var calibrationStatus: CalibrationStatus?
    private(set) var detectionMessage: String?
    private(set) var lastInferenceMS: Double = 0
    /// Erkennungen der laufenden Aufnahme für das Kamera-Overlay.
    private(set) var visitDetections: [DartDetectionResult] = []

    private let record: MatchRecord
    private let context: ModelContext
    private var pendingEndVisit = false
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored weak var pipeline: DetectionPipeline?

    init(players: [Player], settings: MatchSettings, context: ModelContext) throws {
        self.engine = MatchEngine(players: players, settings: settings)
        self.context = context
        self.record = try MatchRecord(players: players, settings: settings)
        context.insert(record)
        try? context.save()
    }

    var state: MatchState { engine.state }

    var checkoutHint: [Segment]? {
        guard case .x01(let s) = state.settings.mode, !state.isFinished else { return nil }
        let remaining = state.legStates[state.currentPlayer].remaining
        return CheckoutCalculator.suggestion(remaining: remaining, dartsLeft: state.dartsRemainingInVisit, outRule: s.outRule)
    }

    // MARK: Erkennung anbinden

    func attach(_ pipeline: DetectionPipeline) {
        self.pipeline = pipeline
        eventTask?.cancel()
        let stream = pipeline.events
        eventTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                self.handle(event)
            }
        }
    }

    func detach() {
        eventTask?.cancel()
        eventTask = nil
    }

    private func handle(_ event: DetectionEvent) {
        switch event {
        case .calibration(let status):
            calibrationStatus = status
            if let q = status.quality, q.verdict == .insufficient {
                detectionMessage = q.hints.first?.message
            } else if status.calibration == nil {
                detectionMessage = "Scheibe wird gesucht …"
            } else {
                detectionMessage = nil
            }
        case .decisions(let decisions):
            for d in decisions {
                switch d {
                case .autoConfirm(_, let det), .review(let det): visitDetections.append(det)
                }
                book(reviewQueue.submit(d))
            }
        case .boardCleared:
            visitDetections.removeAll()
            // Pfeile außerhalb der Scheibe sieht die Kamera nicht → restliche Pfeile = Miss
            if !state.currentVisitDarts.isEmpty {
                if reviewQueue.isBlocking { pendingEndVisit = true } else { endVisit() }
            }
        case .cameraMoved:
            detectionMessage = "Kamera wurde bewegt – Kalibrierung läuft neu."
        case .unavailable(let msg):
            detectionMessage = msg
        case .performance(let p):
            lastInferenceMS = p.inferenceMilliseconds
        }
    }

    // MARK: Buchung

    private func book(_ throws_: [ConfirmedThrow]) {
        for t in throws_ {
            let player = state.currentPlayer
            lastResult = engine.record(t)
            let det = visitDetections.first { $0.id == detectionID(of: t) }
            let tr = ThrowRecord(from: t, playerIndex: player, imageX: det?.imagePoint.x, imageY: det?.imagePoint.y)
            tr.match = record
            context.insert(tr)
            afterChange()
        }
        if pendingEndVisit && !reviewQueue.isBlocking {
            pendingEndVisit = false
            if !state.currentVisitDarts.isEmpty { endVisit() }
        }
    }

    private func detectionID(of t: ConfirmedThrow) -> UUID? {
        switch t.source {
        case .automatic(let id, _), .reviewed(let id, _): id
        case .manual: nil
        }
    }

    /// Manuelle Eingabe (Ziffernblock / Scheibe antippen).
    func enterManually(_ segment: Segment) {
        book([.manual(segment)])
    }

    func resolveReview(id: UUID, segment: Segment) {
        if let i = visitDetections.firstIndex(where: { $0.id == id }) {
            visitDetections[i].segment = segment
            visitDetections[i].status = .corrected
        }
        book(reviewQueue.resolve(id: id, segment: segment))
    }

    func rejectReview(id: UUID) {
        visitDetections.removeAll { $0.id == id }
        book(reviewQueue.reject(id: id))
    }

    func endVisit() {
        lastResult = engine.endVisit()
        pipeline?.resetVisit()
        afterChange()
    }

    func undo() {
        engine.undo()
        afterChange()
    }

    /// Nachträgliche Korrektur eines bereits gebuchten Pfeils.
    func correct(throwID: UUID, to segment: Segment) {
        engine.correct(throwID: throwID, to: segment)
        afterChange()
    }

    private func afterChange() {
        record.eventsJSON = (try? JSONEncoder().encode(engine.events)) ?? record.eventsJSON
        record.winnerIndex = state.winner
        if state.isFinished, record.finishedAt == nil { record.finishedAt = .now }
        try? context.save()
    }
}
