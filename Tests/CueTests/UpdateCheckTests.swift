import Foundation
import Sparkle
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

    @Test func scheduleRespectsManualChecksAndSparkleIntervals() {
        #expect(CheckSchedule(automatic: false, interval: 86400) == .manual)
        #expect(CheckSchedule(automatic: true, interval: 86400) == .daily)
        #expect(CheckSchedule.manual.interval == nil)
        for schedule in [CheckSchedule.hourly, .daily, .weekly] {
            #expect(CheckSchedule(automatic: true, interval: schedule.interval!) == schedule)
        }
    }

    @Test func updateFailuresDistinguishConnectivityFromFeedAndSignatureProblems() {
        func failure(_ code: SUError, underlying: Error? = nil) -> NSError {
            NSError(domain: SUSparkleErrorDomain, code: Int(code.rawValue),
                    userInfo: underlying.map { [NSUnderlyingErrorKey: $0] })
        }
        let offline = failure(.downloadError, underlying: URLError(.notConnectedToInternet))
        #expect(UpdateIssue(failure(.downloadError, underlying: offline)) == .offline)
        #expect(UpdateIssue(failure(.downloadError)) == .unavailable)
        #expect(UpdateIssue(failure(.signatureError)) == .verification)
        #expect(UpdateIssue(failure(.noUpdateError)) == nil)
        #expect(UpdateIssue(failure(.installationCanceledError)) == nil)
        #expect(UpdateIssue(nil) == nil)
    }

    @Test func sparkleCanDeliverGentleReminders() {
        let updates = Updates()
        #expect(updates.supportsGentleScheduledUpdateReminders)
        for selector in [
            "updater:didFinishUpdateCycleForUpdateCheck:error:",
            "standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:",
            "standardUserDriverWillHandleShowingUpdate:forUpdate:state:",
            "standardUserDriverWillFinishUpdateSession",
        ] {
            #expect(updates.responds(to: NSSelectorFromString(selector)))
        }
        #expect(updates.availableVersion == nil)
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
