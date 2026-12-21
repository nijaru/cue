import Foundation
import Testing
@testable import Cue

@MainActor
struct UpdateCheckTests {
    @Test func developmentBuildDoesNotStartUpdater() {
        let updates = Updates()
        let live = LiveDictation(insertion: TextInsertion { nil })
        updates.start(dictation: live)
        #expect(!updates.enabled)
        #expect(!updates.canCheck)
        #expect(updates.responds(to: NSSelectorFromString("updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:")))
    }

    @Test func postponeRelaunchDuringDictationOnly() {
        let updates = Updates()
        let live = LiveDictation(insertion: TextInsertion { nil }, record: { _ in [] }, recognize: { _ in "" })
        updates.start(dictation: live)
        var resumes = 0
        #expect(!updates.postponeIfBusy { resumes += 1 })
        live.send(.toggle)
        #expect(updates.postponeIfBusy { resumes += 1 })
        updates.resumeIfIdle()
        #expect(resumes == 0)
        live.send(.cancel)
        updates.resumeIfIdle()
        updates.resumeIfIdle()
        #expect(resumes == 1)
    }
}
