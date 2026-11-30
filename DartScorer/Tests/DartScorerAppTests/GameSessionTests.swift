import XCTest
import SwiftData
@testable import DartScorer
import DartScoring
import GameEngine

/// Integrationstests der App-Schicht (laufen im iOS-Simulator, ohne Kamera/Modelle).
@MainActor
final class GameSessionTests: XCTestCase {

    func makeSession(start: Int = 501) throws -> (GameSession, ModelContext) {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let session = try GameSession(
            players: [Player(name: "A"), Player(name: "B")],
            settings: MatchSettings(mode: .x01(X01Settings(startScore: start)), legsToWinSet: 1),
            context: context
        )
        return (session, context)
    }

    func testManualEntryIsPersistedAsThrowRecords() throws {
        let (session, context) = try makeSession()
        session.enterManually(.triple(20))
        session.enterManually(.triple(19))
        XCTAssertEqual(session.state.legStates[0].remaining, 501 - 117)

        let throwsSaved = try context.fetch(FetchDescriptor<ThrowRecord>())
        XCTAssertEqual(throwsSaved.count, 2)
        XCTAssertTrue(throwsSaved.allSatisfy { $0.status == "manual" })
    }

    func testMatchCanBeRestoredFromStoredEvents() throws {
        let (session, context) = try makeSession(start: 101)
        for s: Segment in [.triple(20), .single(1), .double(20)] { session.enterManually(s) }
        let match = try XCTUnwrap(context.fetch(FetchDescriptor<MatchRecord>()).first)
        let restored = try match.restoreEngine()
        XCTAssertEqual(restored.state.winner, 0)
        XCTAssertNotNil(match.finishedAt)
    }

    func testUndoUpdatesStoredEvents() throws {
        let (session, context) = try makeSession()
        session.enterManually(.triple(20))
        session.undo()
        let match = try XCTUnwrap(context.fetch(FetchDescriptor<MatchRecord>()).first)
        XCTAssertEqual(try match.restoreEngine().events.count, 0)
    }
}
