import Foundation
import Testing
@testable import CueCore

/// Exercises the live PCM path with installed models, without opening an audio device.
@Test(.timeLimit(.minutes(2)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_NANO"] == "1"))
func nanoPreservesInstructionsAcrossPauses() async throws {
    try await checkFidelity(.nano)
}

@Test(.timeLimit(.minutes(4)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_FULL"] == "1"))
func fullPreservesInstructionsAcrossPauses() async throws {
    try await checkFidelity(.full)
}

@Test(.timeLimit(.minutes(4)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_ULTRA"] == "1"))
func ultraPreservesInstructionsAcrossPauses() async throws {
    try await checkFidelity(.ultra)
}

private func checkFidelity(_ model: SpeechModel) async throws {
    do {
        try await exercise(model)
    } catch {
        await Transcription.releaseModels()
        throw error
    }
    await Transcription.releaseModels()
}

private func exercise(_ model: SpeechModel) async throws {
    func speak(_ phrase: String, voice: String = "Samantha") async throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).aiff")
        defer { try? FileManager.default.removeItem(at: url) }
        let speech = Process()
        speech.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        speech.arguments = ["-v", voice, "-r", "145", "-o", url.path, phrase]
        try speech.run()
        speech.waitUntilExit()
        try #require(speech.terminationStatus == 0)
        return try await Transcription.decode(url)
    }

    func words(_ samples: [Float]) async throws -> [Substring] {
        let text = try await Transcription.transcribe(samples: samples, model: model)
        return text.lowercased().split { !$0.isLetter && !$0.isNumber }
    }

    // Reproducible noise above the near-silence gate, not a recording of a room.
    var seed: UInt32 = 423
    let noise: [Float] = (0..<64_000).map { _ in
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(Int32(bitPattern: seed)) / Float(Int32.max) * 0.005
    }
    #expect(try !SpeechDetector.containsSpeech(Transcription.prepare(noise[...])))
    for word in ["Okay.", "Oh.", "Ooh."] {
        let spoken = try await speak(word)
        #expect(try SpeechDetector.containsSpeech(Transcription.prepare(spoken[...])), "Missed \(word)")
    }
    // A speech detector can miss an entire short, quiet correction.
    let correction = try await speak("No.").map { $0 * 0.015 }
    #expect(try await words(correction) == ["no"])

    // Six seconds of mains hum and short, decaying key-like clicks.
    var background = (0..<96_000).map { Float(sin(Double($0) * 2 * .pi * 60 / 16_000)) * 0.02 }
    for start in stride(from: 5_000, to: 95_000, by: 4_371) {
        for j in 0..<300 {
            background[start + j] += Float(sin(Double(j) * 1.3) * exp(-Double(j) / 55) * 0.14)
        }
    }
    #expect(try await words(background).isEmpty)
    let phrase = try await speak("Do not restart the server. Check the logs first.")
    let expected = "do not restart the server check the logs first".split(separator: " ")
    #expect(try await words(noise).isEmpty)
    #expect(try await words(noise + phrase) == expected)
    let quiet = phrase.map { $0 * 0.015 }
    #expect(try await words(quiet + noise + phrase) == expected + expected)
    let pause = Array(repeating: noise, count: 9).flatMap { $0 }
    #expect(try await words(phrase + pause + phrase) == expected + expected)

    // Request language changes must not require reloading the resident recognizer.
    if ProcessInfo.processInfo.environment["CUE_TEST_FRENCH"] == "1" {
        let french = try await speak("Ne redémarre pas le serveur. Vérifie les journaux avant de continuer.", voice: "Thomas")
        for code: String? in model.languageCodes.isEmpty ? [nil] : ["fr", nil] {
            let text = try await Transcription.transcribe(samples: french, model: model, language: code)
            #expect(text.lowercased().contains("ne redémarre pas le serveur"))
        }
    }

    // Nearly identical steps previously collapsed at overlapping window boundaries.
    let steps = (1...10).map {
        "Step \($0). Check the server logs before changing the configuration on the production server."
    }
    let sequence = try await speak(steps.joined(separator: " ") + " Do not deploy the changes.")
    try #require(sequence.count > 35 * 16_000)
    let result = try await words(sequence)
    #expect(result.compactMap { Int($0) } == Array(1...10))
    #expect(result.suffix(5) == ["do", "not", "deploy", "the", "changes"])
}
