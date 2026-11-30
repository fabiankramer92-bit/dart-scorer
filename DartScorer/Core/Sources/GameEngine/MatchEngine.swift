import Foundation
import DartScoring

/// Spielverwaltung. Kennt weder Kamera noch Erkennung – nimmt ausschließlich `ConfirmedThrow` an.
public struct MatchEngine: Sendable {

    public enum RecordResult: Sendable, Equatable {
        case accepted
        case bust
        case legWon(player: Int)
        case setWon(player: Int)
        case matchWon(player: Int)
        case visitComplete
        case rejectedMatchFinished
        case rejectedInvalidSegment
    }

    public private(set) var events: [MatchEvent] = []
    public private(set) var state: MatchState

    public init(players: [Player], settings: MatchSettings) {
        state = MatchState(players: players, settings: settings)
    }

    /// Stellt ein Spiel aus gespeicherten Ereignissen wieder her.
    public init(players: [Player], settings: MatchSettings, events: [MatchEvent]) {
        self.init(players: players, settings: settings)
        for e in events { _ = apply(e) }
    }

    @discardableResult
    public mutating func record(_ t: ConfirmedThrow) -> RecordResult {
        guard !state.isFinished else { return .rejectedMatchFinished }
        guard t.segment.isValid else { return .rejectedInvalidSegment }
        return apply(.dart(t))
    }

    /// Beendet die aktuelle Aufnahme vorzeitig (fehlende Pfeile zählen als Miss).
    @discardableResult
    public mutating func endVisit() -> RecordResult {
        guard !state.isFinished else { return .rejectedMatchFinished }
        return apply(.endVisit)
    }

    /// Macht das letzte Ereignis rückgängig (Replay aller übrigen Ereignisse).
    public mutating func undo() {
        guard !events.isEmpty else { return }
        let remaining = events.dropLast()
        self = MatchEngine(players: state.players, settings: state.settings, events: Array(remaining))
    }

    /// Ersetzt einen bereits gebuchten Wurf (nachträgliche Korrektur) und spielt den Verlauf neu ab.
    public mutating func correct(throwID: UUID, to segment: Segment) {
        let newEvents = events.map { e -> MatchEvent in
            if case .dart(let t) = e, t.id == throwID {
                return .dart(ConfirmedThrow(id: t.id, segment: segment, source: t.source, boardPoint: t.boardPoint, timestamp: t.timestamp))
            }
            return e
        }
        self = MatchEngine(players: state.players, settings: state.settings, events: newEvents)
    }

    // MARK: - Kernlogik

    private mutating func apply(_ event: MatchEvent) -> RecordResult {
        events.append(event)
        switch event {
        case .endVisit:
            return finishVisit(bust: false, checkout: false)
        case .dart(let t):
            state.currentVisitDarts.append(t)
            switch state.settings.mode {
            case .x01(let s): return applyX01(t, settings: s)
            case .cricket: return applyCricket(t)
            }
        }
    }

    private mutating func applyX01(_ t: ConfirmedThrow, settings s: X01Settings) -> RecordResult {
        let p = state.currentPlayer
        var ls = state.legStates[p]
        let seg = t.segment

        if !ls.hasOpened {
            let opens: Bool = switch s.inRule {
            case .straight: true
            case .double: seg.isDouble
            case .master: seg.multiplier >= 2
            }
            if opens { ls.hasOpened = true }
        }
        if ls.hasOpened {
            let newRemaining = ls.remaining - seg.points
            let validFinish: Bool = switch s.outRule {
            case .straight: true
            case .double: seg.isDouble
            case .master: seg.multiplier >= 2
            }
            let bust = newRemaining < 0
                || (newRemaining == 0 && !validFinish)
                || (newRemaining == 1 && s.outRule != .straight)
            if bust {
                state.legStates[p] = state.visitStartState
                return finishVisit(bust: true, checkout: false)
            }
            ls.remaining = newRemaining
            state.legStates[p] = ls
            if newRemaining == 0 {
                return finishVisit(bust: false, checkout: true)
            }
        } else {
            state.legStates[p] = ls
        }
        if state.currentVisitDarts.count >= 3 {
            return finishVisit(bust: false, checkout: false)
        }
        return .accepted
    }

    private mutating func applyCricket(_ t: ConfirmedThrow) -> RecordResult {
        let p = state.currentPlayer
        let number = t.segment.number
        if Cricket.targets.contains(number) {
            var ls = state.legStates[p]
            let hits = t.segment.multiplier   // outerBull = 1, bull = 2
            let before = ls.marks[number, default: 0]
            let after = before + hits
            ls.marks[number] = min(3, after)
            let surplus = max(0, after - max(3, before))
            if surplus > 0 {
                let opponentsOpen = state.legStates.indices.contains { $0 != p && state.legStates[$0].marks[number, default: 0] < 3 }
                if opponentsOpen { ls.cricketPoints += surplus * number }
            }
            state.legStates[p] = ls
            let allClosed = Cricket.targets.allSatisfy { ls.marks[$0, default: 0] >= 3 }
            let leadsOrTies = state.legStates.indices.allSatisfy { $0 == p || ls.cricketPoints >= state.legStates[$0].cricketPoints }
            if allClosed && leadsOrTies {
                return finishVisit(bust: false, checkout: true)
            }
        }
        if state.currentVisitDarts.count >= 3 {
            return finishVisit(bust: false, checkout: false)
        }
        return .accepted
    }

    private mutating func finishVisit(bust: Bool, checkout: Bool) -> RecordResult {
        let p = state.currentPlayer
        let start = state.visitStartState
        let end = state.legStates[p]
        let scored: Int
        let marks: Int
        switch state.settings.mode {
        case .x01:
            scored = bust ? 0 : start.remaining - end.remaining
            marks = 0
        case .cricket:
            scored = end.cricketPoints - start.cricketPoints
            // Für „Marks per Round“ zählen alle Treffer auf Cricket-Zahlen, auch über 3 hinaus.
            marks = state.currentVisitDarts
                .filter { Cricket.targets.contains($0.segment.number) }
                .reduce(0) { $0 + $1.segment.multiplier }
        }
        state.completedVisits.append(Visit(
            playerIndex: p,
            setNumber: state.setNumber,
            legNumber: state.legNumber,
            darts: state.currentVisitDarts,
            dartsUsed: checkout ? state.currentVisitDarts.count : 3,
            scored: scored,
            startRemaining: start.remaining,
            isBust: bust,
            isCheckout: checkout,
            marks: marks,
            visitIndexInLeg: start.visitsThisLeg
        ))
        state.legStates[p].visitsThisLeg += 1
        state.currentVisitDarts.removeAll()

        if checkout { return winLeg(player: p) }

        state.currentPlayer = (p + 1) % state.players.count
        state.visitStartState = state.legStates[state.currentPlayer]
        return bust ? .bust : .visitComplete
    }

    private mutating func winLeg(player p: Int) -> RecordResult {
        state.legWinners.append(p)
        state.legsWonInSet[p] += 1
        var result: RecordResult = .legWon(player: p)

        if state.legsWonInSet[p] >= state.settings.legsToWinSet {
            state.setsWon[p] += 1
            result = .setWon(player: p)
            if state.setsWon[p] >= state.settings.setsToWinMatch {
                state.winner = p
                return .matchWon(player: p)
            }
            state.legsWonInSet = Array(repeating: 0, count: state.players.count)
            state.setNumber += 1
            state.setStarter = (state.setStarter + 1) % state.players.count
            state.legStarter = state.setStarter
        } else {
            state.legStarter = (state.legStarter + 1) % state.players.count
        }
        state.legNumber += 1
        let initial = PlayerLegState.initial(for: state.settings.mode)
        state.legStates = Array(repeating: initial, count: state.players.count)
        state.currentPlayer = state.legStarter
        state.visitStartState = initial
        return result
    }
}
