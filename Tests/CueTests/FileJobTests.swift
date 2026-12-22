import CueCore
import Foundation
import Testing
@testable import Cue

@MainActor
struct FileJobTests {
    @Test func downloadFailureRetriesDownloadThenTranscribes() async {
        let job = FileJob(model: .nano)
        job.start(.download)
        await job.run(.download) { _ in throw URLError(.notConnectedToInternet) }
        guard case .failed(_, let retry) = job.phase else {
            Issue.record("Expected download failure")
            return
        }
        #expect(retry == .download)
        job.start(retry)
        await job.run(retry) { _ in .running(.transcribe) }
        await job.run(.transcribe) { _ in .result("complete") }
        #expect(job.phase == .result("complete"))
    }

    @Test func corruptCatalogModelRequiresDownloadConsent() async {
        let job = FileJob(model: .nano)
        job.start(.transcribe)
        await job.run(.transcribe) { _ in throw CueError.invalidDownload("nano.gguf") }
        #expect(job.phase == .needsModel)
    }

    @Test func cancellationDiscardsLateCompletionAndProgress() async {
        let job = FileJob(model: .nano)
        job.start(.download)
        await job.run(.download) { report in
            job.cancel()
            job.start(.download)
            report(0.9)
            await Task.yield()
            return .running(.transcribe)
        }
        #expect(job.phase == .running(.download))
        #expect(job.progress == 0)
    }

    @Test func cancelledTaskCannotPublishAndMissingModelRequiresConsent() async {
        let job = FileJob(model: .nano)
        job.start(.transcribe)
        await Task {
            await job.run(.transcribe) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return .result("late")
            }
        }.value
        #expect(job.phase == .running(.transcribe))
        await job.run(.transcribe) { _ in throw CueError.missingModel }
        #expect(job.phase == .needsModel)
    }
}
