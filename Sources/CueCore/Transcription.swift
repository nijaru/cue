import AVFoundation
import FluidAudio
import Foundation

public enum CueError: LocalizedError, Equatable {
    case missingModel, unsupportedModel, invalidAudio, tooLong, truncated
    case invalidDownload(String), unsupportedLanguage, engine(String)

    public var errorDescription: String? {
        switch self {
        case .engine(let reason): "Recognition failed: \(reason)"
        case .unsupportedLanguage: "The selected model doesn’t support that language setting."
        case .missingModel: "The selected speech model is missing or incomplete."
        case .unsupportedModel: "Folder doesn’t contain a supported FluidAudio Core ML speech model."
        case .invalidAudio: "Expected a readable, nonempty audio file."
        case .tooLong: "Audio exceeds the current limit of one hour."
        case .truncated: "Recognition stopped before the end. Try a shorter clip."
        case .invalidDownload(let path): "Failed to download or verify \(path)."
        }
    }
}

extension SpeechModel {
    /// Ultra detects speech automatically; its script filter isn't a language selector.
    public var languageCodes: [String] {
        self == .nano || self == .full ? CohereAsrConfig.Language.allCases.map(\.rawValue) : []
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

    public static func prewarm(_ model: SpeechModel = .selected) async throws {
        try await RecognizerPool.shared.withRecognizer(model) { _ in }
    }

    public static func shutdown() async { await RecognizerPool.shared.shutdown() }

    public static func releaseModels() async { await RecognizerPool.shared.release() }

    public static func transcribe(file: URL, model: SpeechModel = .selected,
                                  language: String? = nil) async throws -> String {
        guard model.installed else { throw CueError.missingModel }
        return try await recognize(decode(file), model: model, language: language)
    }

    /// Input is mono, 16 kHz floating-point PCM. Don't trim imported files.
    public static func transcribe(samples: [Float], model: SpeechModel = .selected,
                                  language: String? = nil) async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw CueError.invalidAudio }
        guard samples.count >= 2_400, !CoherePipeline.isEffectivelySilent(samples[...]) else { return "" }
        return try await recognize(trimEdges(samples), model: model, language: language)
    }

    /// Cut only sustained near-silence at the edges, retaining 200 ms of context.
    static func trimEdges(_ samples: [Float]) -> [Float] {
        let pad = 3_200
        guard samples.count > pad * 2,
              let first = samples.firstIndex(where: { abs($0) >= 0.001 }),
              let last = samples.lastIndex(where: { abs($0) >= 0.001 }) else { return samples }
        let start = max(0, first - pad)
        let end = min(samples.count, last + pad + 1)
        guard start > 0 || end < samples.count else { return samples }
        return Array(samples[start..<end])
    }

    private static func recognize(_ samples: [Float], model: SpeechModel, language: String?) async throws -> String {
        if let language, !model.languageCodes.contains(language) { throw CueError.unsupportedLanguage }
        return try await RecognizerPool.shared.withRecognizer(model) { recognize in
            let text = try await recognize(samples, language)
            try Task.checkCancellation()
            return text
        }
    }
}

extension Nano {
    static func load(from dir: URL, model: CohereAsrConfig.Model = .transcribe2Nano,
                     decoder: CoherePipeline.DecoderVariant = .v5Int8) async throws -> Recognizer {
        let models = try await CoherePipeline.loadModels(
            encoderDir: dir, decoderDir: dir, vocabDir: dir, model: model,
            decoderVariant: decoder, wordTimestamps: false)
        guard (0..<CohereAsrConfig.vocabSize).allSatisfy({ models.vocabulary[$0] != nil }) else {
            throw CueError.unsupportedModel
        }
        return { samples, code in
            let language = code.flatMap(CohereAsrConfig.Language.init(rawValue:))
            let result = try await CoherePipeline().transcribeLong(
                audio: samples, models: models, language: model.detectsLanguage ? language : .english, transcriptMode: .clean,
                // Overlap matching can collapse repeated instructions across a boundary.
                chunking: .pauseAligned(), skipSilentWindows: true)
            guard result.cappedWindows == 0 else { throw CueError.truncated }
            return result.text
        }
    }
}
