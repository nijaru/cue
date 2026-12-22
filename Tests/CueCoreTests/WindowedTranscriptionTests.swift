import Testing
@testable import CueCore

@Test func boundedWindowsKeepEverySampleAndPreferPauses() async throws {
    let second = 16_000
    var audio = [Float](repeating: 0.1, count: 42 * second)
    audio.replaceSubrange(12 * second..<13 * second, with: repeatElement(0, count: second))
    audio[audio.count - 1] = 0.7
    var lengths = [Int]()
    var received = [Float]()
    let padded = [Float.zero] + audio
    let text = try await Transcription.windowed(padded.dropFirst()) { window in
        lengths.append(window.count)
        received += window
        return ["检查", "日志", "完成"][min(lengths.count - 1, 2)]
    }
    #expect(received == audio)
    #expect(lengths.allSatisfy { $0 <= 15 * second })
    #expect((12 * second..<13 * second).contains(try #require(lengths.first)))
    #expect(text == "检查日志完成")
}

@Test func boundedWindowsDoNotReturnPartialResults() async throws {
    var calls = 0
    await #expect(throws: CueError.truncated) {
        try await Transcription.windowed(Array(repeating: 0.1, count: 16 * 16_000)[...]) { _ in
            calls += 1
            if calls == 2 { throw CueError.truncated }
            return "partial"
        }
    }
}
