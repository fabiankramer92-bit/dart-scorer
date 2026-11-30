import Foundation
import SwiftData
import GameEngine
import Statistics

/// Aggregiert Spielerstatistiken über alle gespeicherten Spiele.
@MainActor
struct StatisticsService {
    let context: ModelContext

    struct Row: Identifiable {
        let id: UUID
        let name: String
        var stats = PlayerStatistics()
        var matchesPlayed = 0
        var matchesWon = 0
    }

    func overview() throws -> [Row] {
        let matches = try context.fetch(FetchDescriptor<MatchRecord>(sortBy: [SortDescriptor(\.createdAt)]))
        var rows: [UUID: Row] = [:]
        for m in matches {
            guard let engine = try? m.restoreEngine() else { continue }
            let perPlayer = StatisticsCalculator.compute(engine.state)
            for (i, p) in m.players.enumerated() {
                var row = rows[p.id] ?? Row(id: p.id, name: p.name)
                row.stats = Self.merge(row.stats, perPlayer[i])
                row.matchesPlayed += 1
                if m.winnerIndex == i { row.matchesWon += 1 }
                rows[p.id] = row
            }
        }
        return rows.values.sorted { $0.stats.threeDartAverage > $1.stats.threeDartAverage }
    }

    static func merge(_ a: PlayerStatistics, _ b: PlayerStatistics) -> PlayerStatistics {
        var r = a
        r.dartsThrown += b.dartsThrown
        r.pointsScored += b.pointsScored
        r.first9Darts += b.first9Darts
        r.first9Points += b.first9Points
        r.visits += b.visits
        r.busts += b.busts
        r.scores100Plus += b.scores100Plus
        r.scores140Plus += b.scores140Plus
        r.scores180 += b.scores180
        r.highestVisit = max(a.highestVisit, b.highestVisit)
        r.highestCheckout = max(a.highestCheckout, b.highestCheckout)
        r.checkoutsHit += b.checkoutsHit
        r.checkoutAttempts += b.checkoutAttempts
        r.legsWon += b.legsWon
        r.cricketMarks += b.cricketMarks
        r.cricketRounds += b.cricketRounds
        r.segmentHits.merge(b.segmentHits, uniquingKeysWith: +)
        r.boardPoints += b.boardPoints
        return r
    }

    /// Erkennungsqualität im Live-Betrieb: Anteil automatisch gebuchter vs. korrigierter Pfeile.
    func detectionOverview() throws -> (auto: Int, corrected: Int, manual: Int) {
        let throwsAll = try context.fetch(FetchDescriptor<ThrowRecord>())
        return (
            throwsAll.filter { $0.status == "autoConfirmed" }.count,
            throwsAll.filter { $0.status == "corrected" }.count,
            throwsAll.filter { $0.status == "manual" }.count
        )
    }
}
