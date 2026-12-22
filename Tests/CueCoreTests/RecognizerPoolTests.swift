import Foundation
import Synchronization
import Testing
@testable import CueCore

@Suite(.timeLimit(.minutes(1)))
struct RecognizerPoolTests {
    private final class Loader: Sendable {
        let models = Mutex<[SpeechModel]>([])
        var loads: [SpeechModel] { models.withLock { $0 } }
        func load(_ model: SpeechModel) async throws -> Recognizer {
            models.withLock { $0.append(model) }
            await Task.yield()
            return { _, _ in model.rawValue }
        }
    }

    @Test func sharedWarmupAndSwitch() async throws {
        let loader = Loader()
        let pool = RecognizerPool(load: loader.load)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask {
                    try await pool.withRecognizer(.nano) { recognize in
                        let text = try await recognize([], nil)
                        #expect(text == "nano")
                    }
                }
            }
            try await group.waitForAll()
        }
        try await pool.withRecognizer(.ultra) { recognize in
            let text = try await recognize([], nil)
            #expect(text == "ultra")
        }
        try await pool.withRecognizer(.nano) { _ in }
        #expect(loader.loads == [.nano, .ultra, .nano])
    }

    @Test func cancellingQueuedSwitchDoesNotWaitForRunningInference() async throws {
        let loader = Loader()
        let pool = RecognizerPool(load: loader.load)
        let started = AsyncStream<Void>.makeStream()
        let unblock = AsyncStream<Void>.makeStream()
        let running = Task {
            try await pool.withRecognizer(.nano) { _ in
                started.continuation.yield()
                for await _ in unblock.stream {}
            }
        }
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        let queued = Task {
            try await pool.withRecognizer(.ultra) { _ in Issue.record("Loaded cancelled model") }
        }
        try await Task.sleep(for: .milliseconds(20))
        queued.cancel()
        await #expect(throws: CancellationError.self) { try await queued.value }
        unblock.continuation.finish()
        try await running.value
        #expect(loader.loads == [.nano])
    }

    @Test func shutdownRejectsNewWorkAfterFinishingActiveInference() async throws {
        let loader = Loader()
        let pool = RecognizerPool(load: loader.load)
        let started = AsyncStream<Void>.makeStream()
        let unblock = AsyncStream<Void>.makeStream()
        let running = Task {
            try await pool.withRecognizer(.nano) { recognize in
                started.continuation.yield()
                for await _ in unblock.stream {}
                return try await recognize([], nil)
            }
        }
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        let pending = Task { try await pool.withRecognizer(.full) { _ in } }
        while await pool.queuedCount == 0 { await Task.yield() }
        let shutdown = Task { await pool.shutdown() }
        await #expect(throws: CancellationError.self) { try await pending.value }
        unblock.continuation.finish()
        #expect(try await running.value == "nano")
        await shutdown.value
        await #expect(throws: CancellationError.self) { try await pool.withRecognizer(.nano) { _ in } }
        #expect(loader.loads == [.nano])
    }

    @Test func unrelatedLibraryChangesKeepTheResidentModel() async throws {
        let loader = Loader()
        let pool = RecognizerPool(load: loader.load)
        try await pool.withRecognizer(.nano) { _ in }
        try await pool.modifyLibrary(changing: SpeechModel.full.url) {}
        try await pool.withRecognizer(.nano) { _ in }
        #expect(loader.loads == [.nano])
        try await pool.modifyLibrary(changing: SpeechModel.nano.url) {}
        try await pool.withRecognizer(.nano) { _ in }
        #expect(loader.loads == [.nano, .nano])
    }

    @Test func pressureDuringInferenceWaitsForRelease() async throws {
        let loader = Loader()
        let pool = RecognizerPool(load: loader.load)
        try await pool.withRecognizer(.nano) { recognize in
            await pool.release()
            let text = try await recognize([], nil)
            #expect(text == "nano")
        }
        try await pool.withRecognizer(.nano) { _ in }
        #expect(loader.loads == [.nano, .nano])
    }

    @Test func expiresAfterIdle() async throws {
        let loader = Loader()
        let pool = RecognizerPool(idle: .milliseconds(10), load: loader.load)
        try await pool.withRecognizer(.nano) { _ in }
        try await Task.sleep(for: .milliseconds(100))
        try await pool.withRecognizer(.nano) { _ in }
        #expect(loader.loads == [.nano, .nano])
    }

    @Test func failedSwitchCanReloadPriorSelection() async throws {
        let loader = Loader()
        let pool = RecognizerPool { model in
            if model == .ultra { throw CueError.missingModel }
            return try await loader.load(model)
        }
        try await pool.withRecognizer(.nano) { _ in }
        await #expect(throws: CueError.missingModel) {
            try await pool.withRecognizer(.ultra) { _ in }
        }
        try await pool.withRecognizer(.nano) { recognize in
            let text = try await recognize([], nil)
            #expect(text == "nano")
        }
    }

    @Test func trimRetainsContextAndInternalPauses() {
        let quiet = [Float](repeating: 0.0002, count: 16_000)
        let speech: [Float] = [-0.002] + quiet + [0.001]
        let result = Transcription.trimEdges((quiet + speech + quiet)[...])
        #expect(Array(result) == Array(quiet.prefix(3200)) + speech + Array(quiet.prefix(3200)))
        #expect(Transcription.trimEdges(speech[...]) == speech[...])
        #expect(Transcription.trimEdges([]).isEmpty)
    }
}
