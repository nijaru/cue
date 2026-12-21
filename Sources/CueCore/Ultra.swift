import FluidAudio
import Foundation

enum Ultra {
    /// Loads only the installed directory. Each 16 kHz mono recording gets its own decoder.
    static func load(from directory: URL, version: AsrModelVersion = .ultra,
                     precision: ParakeetEncoderPrecision = .int8) async throws -> Recognizer {
        try Task.checkCancellation()
        guard directory.isFileURL else { throw URLError(.unsupportedURL) }
        let models = try AsrModels.loadLocal(from: directory, version: version, encoderPrecision: precision)
        try Task.checkCancellation()
        return { samples, _ in
            try Task.checkCancellation()
            guard !samples.isEmpty else { throw CueError.invalidAudio }

            // Cue accepts shorter clips than the Parakeet frontend does.
            let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: ASRConstants.sampleRate)
            var audio = samples
            if audio.count < minimum {
                audio.append(contentsOf: repeatElement(0, count: minimum - audio.count))
            }

            let manager = AsrManager(models: models)
            var state = try TdtDecoderState(decoderLayers: models.version.decoderLayers)
            // The sample-array overload windows and merges recordings longer than 15 seconds.
            let result = try await manager.transcribe(audio, decoderState: &state)
            try Task.checkCancellation()
            return result.text
        }
    }
}
