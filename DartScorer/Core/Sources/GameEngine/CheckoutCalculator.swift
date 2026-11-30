import Foundation
import DartScoring

/// Berechnet Checkout-Vorschläge für X01.
public enum CheckoutCalculator {

    /// Bevorzugte Finish-Doubles (gängige Profi-Reihenfolge).
    static let doublePreference: [Segment] = [
        .double(20), .double(16), .double(8), .double(18), .double(12), .double(10), .double(4),
        .double(14), .double(6), .double(2), .double(1), .bull, .double(19), .double(17), .double(15),
        .double(13), .double(11), .double(9), .double(7), .double(5), .double(3),
    ]

    /// Liefert den besten Weg, `remaining` mit höchstens `dartsLeft` Pfeilen zu checken, oder nil.
    public static func suggestion(remaining: Int, dartsLeft: Int = 3, outRule: OutRule = .double) -> [Segment]? {
        guard remaining > 0, dartsLeft > 0 else { return nil }
        let scoring = Segment.all.filter { $0 != .miss }
        let finishers: [Segment] = switch outRule {
        case .straight: scoring.sorted { $0.points > $1.points }
        case .double: doublePreference
        case .master: doublePreference + (1...20).reversed().map { Segment.triple($0) }
        }
        // Setup-Pfeile: Triples vor Singles vor Bull, jeweils absteigend
        let setup = scoring.sorted { setupRank($0) < setupRank($1) }

        for n in 1...min(3, dartsLeft) {
            if let route = search(remaining: remaining, darts: n, setup: setup, finishers: finishers) {
                return route
            }
        }
        return nil
    }

    private static func setupRank(_ s: Segment) -> Int {
        // kleinere Zahl = bevorzugt
        switch s {
        case .triple(let n): 100 - n
        case .single(let n): 200 - n
        case .outerBull: 300
        case .bull: 301
        case .double(let n): 400 - n
        case .miss: 1000
        }
    }

    private static func search(remaining: Int, darts: Int, setup: [Segment], finishers: [Segment]) -> [Segment]? {
        if darts == 1 {
            return finishers.first { $0.points == remaining }.map { [$0] }
        }
        for s in setup where s.points < remaining {
            if let rest = search(remaining: remaining - s.points, darts: darts - 1, setup: setup, finishers: finishers) {
                return [s] + rest
            }
        }
        return nil
    }
}
