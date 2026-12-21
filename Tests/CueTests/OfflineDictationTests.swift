import AVFoundation
import Carbon.HIToolbox
import CueCore
import Testing
@testable import Cue

/// Real sample buffers and Nano, without a microphone, event tap, or desktop editor.
@Test(.timeLimit(.minutes(2)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_NANO"] == "1"))
@MainActor
func offlineDictation() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let speech = Process()
    speech.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    speech.arguments = ["-v", "Samantha", "-o", url.path, "Please open the settings and do not restart the server."]
    try speech.run()
    speech.waitUntilExit()
    try #require(speech.terminationStatus == 0)

    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .audio)
    let output = AVAssetReaderTrackOutput(track: try #require(tracks.first), outputSettings: Microphone.audioSettings)
    let reader = try AVAssetReader(asset: asset)
    reader.add(output)
    try #require(reader.startReading())
    let sink = SampleSink(take: Recording {})
    while let buffer = output.copyNextSampleBuffer() { sink.append(buffer) }
    try #require(reader.status == .completed)
    let samples = sink.take.samples.withLock { $0 }
    try #require(!samples.isEmpty)

    // Exercise both clients of the app's resident recognizer without changing selection.
    try await Transcription.prewarm(.nano)
    let fileText = try await Transcription.transcribe(file: url, model: .nano, language: "en")
    #expect(fileText.lowercased().contains("do not restart"))

    var edits: [String] = []
    let started = AsyncStream<Void>.makeStream()
    let live = LiveDictation(insertion: TextInsertion {
        TextInsertion.Editor(pid: 1, identity: "test") { edits.append($0); return .inserted }
    }, record: { take in
        await take.ready()
        started.continuation.yield()
        for try await _ in take.end.stream {}
        return samples
    }, recognize: { try await Transcription.transcribe(samples: $0, model: .nano) })
    // Exercise the production run-loop timer, but never install a tap or poll real keys.
    live.reset(shortcut: Shortcut(activation: .hold))
    let monitor = ShortcutMonitor(dictation: live, isDown: { $0 == .standard })
    monitor.receive(.flagsChanged, code: kVK_RightCommand, flags: .maskCommand,
                    at: ProcessInfo.processInfo.systemUptime)
    for _ in 0..<100 where !live.session.recording {
        try await Task.sleep(for: .milliseconds(20))
    }
    try #require(live.session.recording)
    var events = started.stream.makeAsyncIterator()
    _ = await events.next()
    monitor.receive(.flagsChanged, code: kVK_RightCommand, flags: [],
                    at: ProcessInfo.processInfo.systemUptime)
    try #require(!live.session.recording)
    await live.work?.value
    #expect(live.message == nil)
    let result = try #require(live.last)
    #expect(result.lowercased().contains("do not restart"))
    #expect(edits == [result])
    await Transcription.releaseModels()
}
