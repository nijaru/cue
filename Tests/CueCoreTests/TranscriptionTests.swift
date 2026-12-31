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

@Test func speechDetectorRejectsHumClicksAndToneBursts() throws {
    let humRadiansPerSample = 2 * Float.pi * 60 / 16_000
    var room = (0..<32_000).map { 0.005 * sin(Float($0) * humRadiansPerSample) }
    for i in stride(from: 1000, to: room.count, by: 4000) { room[i] += 0.2 }
    #expect(try !SpeechDetector.containsSpeech(Transcription.prepare(room[...])))
    var correction = [Float](repeating: 0, count: 8000)
    correction[2400] = 0.5
    #expect(try !SpeechDetector.containsSpeech(Transcription.prepare(correction[...])))
    for i in 3200..<4800 { correction[i] = 0.002 * sin(Float(i) * 0.1) }
    #expect(try !SpeechDetector.containsSpeech(Transcription.prepare(correction[...])))
}

@Test func steadyOffsetSkipsRecognition() async throws {
    let offset = [Float](repeating: 0.03, count: 16_000)
    #expect(try await Transcription.transcribe(samples: offset) == "")
}

@Test func audioPreparationLimitsRumbleAndGain() throws {
    func peak(_ frequency: Float, _ amplitude: Float) throws -> Float {
        let samples = (0..<16_000).map { amplitude * sin(Float($0) * (2 * .pi * frequency / 16_000)) }
        let result = try Transcription.prepare(samples[100...])
        #expect(result.indices == samples[100...].indices)
        return result.suffix(8000).map(abs).max()!
    }
    #expect(try peak(20, 0.5) < 0.2)
    #expect(try peak(1000, 0.5) > 0.49)
    #expect(try (0.098...0.101).contains(peak(1000, 0.05)))
    #expect(try peak(1000, 0.0008) < 0.001)
    #expect(try peak(1000, 1.2) <= 1)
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
