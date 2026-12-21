import AVFoundation
import FluidAudio
import Foundation

public enum CueError: LocalizedError, Equatable {
    case missingModel, invalidAudio, tooLong, truncated
    case invalidDownload(String)

    public var errorDescription: String? {
        switch self {
        case .missingModel: "Missing or incomplete Nano model."
        case .invalidAudio: "Expected a readable, nonempty audio file."
        case .tooLong: "Audio exceeds the current limit of one hour."
        case .truncated: "Recognition reached its token limit. Try a shorter clip."
        case .invalidDownload(let path): "Failed to download or verify \(path)."
        }
    }
}

public enum Transcription {
    static func decode(_ file: URL) throws -> [Float] {
        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let audio = try? AVAudioFile(forReading: file), audio.length > 0 else {
            throw CueError.invalidAudio
        }
        // transcribeLong windows recognition but retains the entire PCM input.
        guard Double(audio.length) / audio.processingFormat.sampleRate <= 3600 else {
            throw CueError.tooLong
        }
        let samples = try AudioConverter().resampleAudioFile(file)
        guard !samples.isEmpty else { throw CueError.invalidAudio }
        return samples
    }

    public static func transcribe(file: URL) async throws -> String {
        try requireModel()
        return try await recognize(decode(file))
    }

    /// Input is mono, 16 kHz floating-point PCM, just like decoded files.
    public static func transcribe(samples: [Float]) async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw CueError.invalidAudio }
        // Skip accidental releases and silence before even loading Core ML.
        // Don't impose a minimum duration on imported files.
        guard samples.count >= 2_400, !CoherePipeline.isEffectivelySilent(samples[...]) else { return "" }
        try requireModel()
        return try await recognize(samples)
    }

    public static func requireModel() throws {
        guard Nano.installed(at: Nano.directory) else { throw CueError.missingModel }
    }

    private static func recognize(_ samples: [Float]) async throws -> String {
        try Task.checkCancellation()
        let dir = Nano.directory
        let models = try await CoherePipeline.loadModels(
            encoderDir: dir, decoderDir: dir, vocabDir: dir, model: .transcribe2Nano,
            decoderVariant: .v5Int8, wordTimestamps: false)
        try Task.checkCancellation()
        let result = try await CoherePipeline().transcribeLong(
            audio: samples, models: models, language: .english, transcriptMode: .clean,
            // Overlap matching can collapse repeated instructions across a boundary.
            chunking: .pauseAligned(), skipSilentWindows: true)
        try Task.checkCancellation()
        guard result.cappedWindows == 0 else { throw CueError.truncated }
        return result.text
    }
}
