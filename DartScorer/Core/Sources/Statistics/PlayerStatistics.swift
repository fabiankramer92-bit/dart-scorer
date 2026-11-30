import Foundation
import DartScoring
import GameEngine

/// Spielerstatistik aus abgeschlossenen Aufnahmen.
public struct PlayerStatistics: Sendable, Hashable, Codable {
    public var dartsThrown = 0
    public var pointsScored = 0
    public var first9Darts = 0
    public var first9Points = 0
    public var visits = 0
    public var busts = 0
    public var scores100Plus = 0
    public var scores140Plus = 0
    public var scores180 = 0
    public var highestVisit = 0
    public var highestCheckout = 0
    public var checkoutsHit = 0
    /// Pfeile, die auf ein Finish-Double geworfen wurden (Rest war mit einem Double checkbar).
    public var checkoutAttempts = 0
    public var legsWon = 0
    public var cricketMarks = 0
    public var cricketRounds = 0
    /// Treffer pro Segmentbeschreibung (z. B. "T20") – Basis für Heatmaps.
    public var segmentHits: [String: Int] = [:]
    public var boardPoints: [BoardPoint] = []

    public init() {}

    /// 3-Dart-Average
    public var threeDartAverage: Double { dartsThrown > 0 ? Double(pointsScored) / Double(dartsThrown) * 3 : 0 }
    public var first9Average: Double { first9Darts > 0 ? Double(first9Points) / Double(first9Darts) * 3 : 0 }
    /// Checkout-Quote in Prozent
    public var checkoutPercentage: Double { checkoutAttempts > 0 ? Double(checkoutsHit) / Double(checkoutAttempts) * 100 : 0 }
    public var marksPerRound: Double { cricketRounds > 0 ? Double(cricketMarks) / Double(cricketRounds) : 0 }
}

public enum StatisticsCalculator {

    /// Berechnet Statistiken für alle Spieler eines Spiels.
    public static func compute(_ state: MatchState) -> [PlayerStatistics] {
        var stats = Array(repeating: PlayerStatistics(), count: state.players.count)
        let outRule: OutRule? = if case .x01(let s) = state.settings.mode { s.outRule } else { nil }

        for v in state.completedVisits {
            var s = stats[v.playerIndex]
            s.visits += 1
            for d in v.darts {
                s.segmentHits[d.segment.description, default: 0] += 1
                if let bp = d.boardPoint { s.boardPoints.append(bp) }
            }
            switch state.settings.mode {
            case .x01:
                s.dartsThrown += v.dartsUsed
                s.pointsScored += v.scored
                if v.visitIndexInLeg < 3 {
                    s.first9Darts += v.dartsUsed
                    s.first9Points += v.scored
                }
                if v.isBust { s.busts += 1 }
                if v.scored >= 100 { s.scores100Plus += 1 }
                if v.scored >= 140 { s.scores140Plus += 1 }
                if v.scored == 180 { s.scores180 += 1 }
                s.highestVisit = max(s.highestVisit, v.scored)
                if v.isCheckout {
                    s.checkoutsHit += 1
                    s.highestCheckout = max(s.highestCheckout, v.scored)
                }
                if outRule == .double || outRule == .master {
                    s.checkoutAttempts += doubleAttempts(in: v)
                }
            case .cricket:
                s.cricketMarks += v.marks
                s.cricketRounds += 1
            }
            stats[v.playerIndex] = s
        }
        for w in state.legWinners { stats[w].legsWon += 1 }
        return stats
    }

    /// Zählt Pfeile, die bei einem checkbaren Rest (≤ 40 gerade oder 50) geworfen wurden.
    static func doubleAttempts(in v: Visit) -> Int {
        var remaining = v.startRemaining
        var attempts = 0
        for d in v.darts {
            if (remaining <= 40 && remaining % 2 == 0) || remaining == 50 { attempts += 1 }
            remaining -= d.points
            if remaining <= 1 { break }
        }
        return attempts
    }
}
