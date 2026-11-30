import Foundation
import DartScoring

public struct Player: Sendable, Hashable, Codable, Identifiable {
    public let id: UUID
    public var name: String
    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

public enum InRule: String, Sendable, Hashable, Codable, CaseIterable {
    case straight, double, master   // master = Double oder Triple
}

public enum OutRule: String, Sendable, Hashable, Codable, CaseIterable {
    case straight, double, master
}

public struct X01Settings: Sendable, Hashable, Codable {
    public var startScore: Int
    public var inRule: InRule
    public var outRule: OutRule
    public init(startScore: Int = 501, inRule: InRule = .straight, outRule: OutRule = .double) {
        self.startScore = startScore
        self.inRule = inRule
        self.outRule = outRule
    }
}

public enum GameMode: Sendable, Hashable, Codable {
    case x01(X01Settings)
    /// Standard-Cricket (15–20 und Bull).
    case cricket
}

public struct MatchSettings: Sendable, Hashable, Codable {
    public var mode: GameMode
    /// Legs, die zum Gewinn eines Sets nötig sind („first to“).
    public var legsToWinSet: Int
    /// Sets, die zum Matchgewinn nötig sind. 1 = reines Legs-Format.
    public var setsToWinMatch: Int

    public init(mode: GameMode = .x01(X01Settings()), legsToWinSet: Int = 3, setsToWinMatch: Int = 1) {
        self.mode = mode
        self.legsToWinSet = max(1, legsToWinSet)
        self.setsToWinMatch = max(1, setsToWinMatch)
    }
}

/// Ein Ereignis im Spielverlauf. Der Spielstand ist eine reine Funktion der Ereignisliste
/// (Event Sourcing) – dadurch sind Undo, Korrekturen und Persistenz trivial und konsistent.
public enum MatchEvent: Sendable, Hashable, Codable {
    case dart(ConfirmedThrow)
    /// Aufnahme vorzeitig beenden (restliche Pfeile = Miss, z. B. Pfeile außerhalb der Scheibe).
    case endVisit
}

/// Abgeschlossene Aufnahme (bis zu 3 Pfeile).
public struct Visit: Sendable, Hashable, Codable {
    public var playerIndex: Int
    public var setNumber: Int
    public var legNumber: Int
    public var darts: [ConfirmedThrow]
    /// Anzahl gewerteter Pfeile (3, außer beim Checkout / Cricket-Sieg).
    public var dartsUsed: Int
    /// Erzielte Punkte (X01: Abzug vom Rest; 0 bei Bust. Cricket: Punkte + 0).
    public var scored: Int
    /// X01: Rest zu Beginn der Aufnahme.
    public var startRemaining: Int
    public var isBust: Bool
    public var isCheckout: Bool
    /// Cricket: in dieser Aufnahme erzielte Marks.
    public var marks: Int
    /// Dies war die erste Aufnahme(n) der ersten 9 Pfeile eines Legs (Index der Aufnahme im Leg pro Spieler).
    public var visitIndexInLeg: Int
}

public struct PlayerLegState: Sendable, Hashable, Codable {
    public var remaining: Int
    public var hasOpened: Bool
    /// Cricket: Marks pro Zahl (15…20, 25)
    public var marks: [Int: Int]
    public var cricketPoints: Int
    public var visitsThisLeg: Int

    static func initial(for mode: GameMode) -> PlayerLegState {
        switch mode {
        case .x01(let s):
            PlayerLegState(remaining: s.startScore, hasOpened: s.inRule == .straight, marks: [:], cricketPoints: 0, visitsThisLeg: 0)
        case .cricket:
            PlayerLegState(remaining: 0, hasOpened: true, marks: Dictionary(uniqueKeysWithValues: Cricket.targets.map { ($0, 0) }), cricketPoints: 0, visitsThisLeg: 0)
        }
    }
}

public enum Cricket {
    public static let targets: [Int] = [20, 19, 18, 17, 16, 15, 25]
}

public struct MatchState: Sendable, Hashable, Codable {
    public let players: [Player]
    public let settings: MatchSettings

    public internal(set) var legStates: [PlayerLegState]
    public internal(set) var currentPlayer: Int
    public internal(set) var currentVisitDarts: [ConfirmedThrow] = []
    /// Zustand des aktuellen Spielers zu Beginn der Aufnahme (für Bust-Rücksetzung).
    var visitStartState: PlayerLegState
    public internal(set) var legsWonInSet: [Int]
    public internal(set) var setsWon: [Int]
    public internal(set) var legStarter: Int = 0
    public internal(set) var setStarter: Int = 0
    public internal(set) var setNumber: Int = 1
    public internal(set) var legNumber: Int = 1
    public internal(set) var completedVisits: [Visit] = []
    /// Gewinner je abgeschlossenem Leg (Spielerindex).
    public internal(set) var legWinners: [Int] = []
    public internal(set) var winner: Int?

    init(players: [Player], settings: MatchSettings) {
        precondition(!players.isEmpty, "Mindestens ein Spieler erforderlich")
        self.players = players
        self.settings = settings
        let initial = PlayerLegState.initial(for: settings.mode)
        self.legStates = Array(repeating: initial, count: players.count)
        self.visitStartState = initial
        self.currentPlayer = 0
        self.legsWonInSet = Array(repeating: 0, count: players.count)
        self.setsWon = Array(repeating: 0, count: players.count)
    }

    public var isFinished: Bool { winner != nil }
    public var dartsRemainingInVisit: Int { 3 - currentVisitDarts.count }
}
