import Foundation
import Testing
@testable import Cue

@MainActor
struct DictationSessionTests {
    let session = DictationSession()
    let single = Shortcut(doubleTap: false)

    init() { session.reset(shortcut: single) }

    private func tap(_ time: Double) -> UUID? {
        _ = session.receive(.down, at: time)
        return session.receive(.up, at: time + 0.1)
    }

    @Test func escapeAfterStop() throws {
        _ = tap(0)
        let id = try #require(tap(1))
        #expect(session.phase == .processing(id))
        _ = session.receive(.cancel, at: 2)
        session.finish(id) { Issue.record("Delivered after Escape") }
        #expect(session.phase == .idle)
    }

    @Test func supersededAndDuplicateResults() throws {
        _ = tap(0)
        let old = try #require(tap(1))
        _ = tap(2)
        session.finish(old) { Issue.record("Interrupted a new recording") }
        #expect(session.recording)
        let current = try #require(tap(3))
        var count = 0
        session.finish(old) { Issue.record("Delivered stale text") }
        session.finish(current) { count += 1 }
        session.finish(current) { count += 1 }
        #expect(count == 1)
        #expect(session.phase == .idle)
    }

    @Test func resetInvalidatesWork() throws {
        _ = tap(0)
        let id = try #require(tap(1))
        session.reset(shortcut: single)
        session.finish(id) { Issue.record("Delivered after reset") }
        _ = tap(2)
        #expect(session.recording)
    }
}
