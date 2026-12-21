import AVFoundation
import Foundation
import Testing
@testable import CueCore

@Test func shortOrSilentTakesSkipRecognition() async throws {
    let click = [Float](repeating: 0.5, count: 1_600)
    let silence = [Float](repeating: 0.0001, count: 32_000)
    #expect(try await Transcription.transcribe(samples: click) == "")
    #expect(try await Transcription.transcribe(samples: silence) == "")
    await #expect(throws: CueError.invalidAudio) { try await Transcription.transcribe(samples: []) }
}

@Test func languageChoicesMatchDecoderControls() async {
    #expect(SpeechModel.nano.languageCodes.contains("en"))
    #expect(SpeechModel.nano.languageCodes.contains("ja"))
    #expect(SpeechModel.ultra.languageCodes.isEmpty)
    await #expect(throws: CueError.unsupportedLanguage) {
        try await Transcription.transcribe(samples: Array(repeating: 0.1, count: 8000),
                                           model: .ultra, language: "en")
    }
}

@Test func resamplesMultiWindowFile() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000)!
    buffer.frameLength = 8000
    for channel in 0..<2 {
        for frame in 0..<8000 {
            buffer.floatChannelData![channel][frame] = sin(Float(frame) * 0.1)
        }
    }
    do {
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let output = try AVAudioFile(forWriting: url, settings: settings)
        for _ in 0..<45 { try output.write(from: buffer) }
    }
    let samples = try await Transcription.decode(url)
    #expect(abs(samples.count - 45 * 16000) < 128)
    #expect(samples.suffix(16000).contains { abs($0) > 0.5 })
}

@Test func rejectsBadFiles() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("not audio".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    await #expect(throws: CueError.invalidAudio) { try await Transcription.decode(url) }
    #expect(!SpeechModel.nano.asset.matches(url))
    #expect(throws: CueError.invalidDownload(SpeechModel.nano.filename)) { try SpeechModel.nano.asset.verify(url) }
}
