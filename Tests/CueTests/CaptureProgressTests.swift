import Synchronization
import Testing
@testable import Cue

@Test(arguments: [0, 3])
func missingBuffersInterruptCapture(after ticks: Int) async throws {
    let take = Recording {}
    let checks = Mutex(0)
    try await take.watchProgress {
        let tick = checks.withLock { $0 += 1; return $0 }
        // A quiet room still produces buffers. Simulate a stalled device only
        // after the specified number of healthy intervals.
        if tick <= ticks { take.samples.withLock { $0.append(0) } }
        try #require(tick <= ticks + 1)
    }
    #expect(checks.withLock { $0 } == ticks + 1)
    take.stop()
    await #expect(throws: CaptureError.interrupted) {
        for try await _ in take.end.stream {}
    }
}

@Test func lateProgressCheckCannotOverrideStop() async throws {
    let take = Recording {}
    take.samples.withLock { $0.append(0.1) }
    take.stop()
    try await take.watchProgress(wait: {})
    for try await _ in take.end.stream {}
}
