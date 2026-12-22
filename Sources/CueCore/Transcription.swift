import AVFoundation
import Accelerate
import Foundation

public enum CueError: LocalizedError, Equatable {
    case missingModel, unsupportedModel, invalidAudio, tooLong, truncated
    case invalidDownload(String), unsupportedLanguage, engine(String)

    public var errorDescription: String? {
        switch self {
        case .engine(let reason): "Recognition failed: \(reason)"
        case .unsupportedLanguage: "The selected model doesn’t support that language setting."
        case .missingModel: "The selected speech model is missing or incomplete."
        case .unsupportedModel: "Choose a compatible GGUF speech model."
        case .invalidAudio: "Expected a readable, nonempty audio file."
        case .tooLong: "Audio exceeds the current limit of one hour."
        case .truncated: "Recognition stopped before the end. Try a shorter clip."
        case .invalidDownload(let path): "Failed to download or verify \(path)."
        }
    }
}

public enum Transcription {
    static func decode(_ file: URL) async throws -> [Float] {
        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw CueError.invalidAudio
        }
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { throw CueError.invalidAudio }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: pcmSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw CueError.invalidAudio }
        reader.add(output)
        guard reader.startReading() else { throw CueError.invalidAudio }
        defer { reader.cancelReading() }
        var samples = [Float]()
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard samples.count + buffer.numSamples <= 3600 * 16_000 else { throw CueError.tooLong }
            guard append(buffer, to: &samples) else { throw CueError.invalidAudio }
        }
        guard reader.status == .completed, !samples.isEmpty else { throw CueError.invalidAudio }
        return samples
    }

    public static var pcmSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
        ]
    }

    public static func append(_ buffer: CMSampleBuffer, to samples: inout [Float]) -> Bool {
        let count = buffer.numSamples
        guard count > 0, let format = buffer.formatDescription?.audioStreamBasicDescription,
              format.mSampleRate == 16_000, format.mChannelsPerFrame == 1,
              format.mBytesPerFrame == 4, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              let block = buffer.dataBuffer else { return false }
        let start = samples.count
        samples.append(contentsOf: repeatElement(0, count: count))
        return samples.withUnsafeMutableBytes { bytes in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4,
                                       destination: bytes.baseAddress!.advanced(by: start * 4)) == noErr
        }
    }

    static func silent(_ samples: ArraySlice<Float>) -> Bool {
        samples.isEmpty || vDSP.maximumMagnitude(samples) < 0.001
    }

    public static func prewarm(_ model: SpeechModel = .selected) async throws {
        try await RecognizerPool.shared.withRecognizer(model) { _ in }
    }

    public static func shutdown() async { await RecognizerPool.shared.shutdown() }

    public static func releaseModels() async { await RecognizerPool.shared.release() }

    public static func transcribe(file: URL, model: SpeechModel = .selected,
                                  language: String? = nil) async throws -> String {
        guard model.installed else { throw CueError.missingModel }
        return try await recognize(decode(file)[...], model: model, language: language)
    }

    /// Input is mono, 16 kHz floating-point PCM. Don't trim imported files.
    public static func transcribe(samples: [Float], model: SpeechModel = .selected,
                                  language: String? = nil) async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw CueError.invalidAudio }
        guard samples.count >= 2_400, !silent(samples[...]) else { return "" }
        return try await recognize(samples[...], model: model, language: language, dictation: true)
    }

    /// Cut only sustained near-silence at the edges, retaining 200 ms of context.
    static func trimEdges(_ samples: ArraySlice<Float>) -> ArraySlice<Float> {
        let pad = 3_200
        guard samples.count > pad * 2,
              let first = samples.firstIndex(where: { abs($0) >= 0.001 }),
              let last = samples.lastIndex(where: { abs($0) >= 0.001 }) else { return samples[...] }
        let start = max(samples.startIndex, first - pad)
        let end = min(samples.endIndex, last + pad + 1)
        return samples[start..<end]
    }

    /// One continuous 80 Hz high-pass before windowing, then one gain for the whole take.
    static func prepare(_ input: ArraySlice<Float>) throws -> ArraySlice<Float> {
        try Task.checkCancellation()
        guard var previous = input.first else { return input }
        let k = tan(Float.pi * 80 / 16_000)
        let scale = 1 / (1 + k)
        let pole = (1 - k) * scale
        var output = input
        var filtered: Float = 0
        for i in output.indices {
            if i.isMultiple(of: 65_536) { try Task.checkCancellation() }
            let sample = output[i]
            filtered = scale * (sample - previous) + pole * filtered
            output[i] = filtered
            previous = sample
        }

        // Leave near-silence alone. Boost quiet peaks toward −12 dBFS by at most 6 dB.
        let peak = vDSP.maximumMagnitude(output)
        guard peak >= 0.01 else { return output }
        // Don't compensate for rumble the filter just removed.
        let reference = max(peak, vDSP.maximumMagnitude(input))
        let gain = peak > 1 ? 1 / peak : min(2, max(1, 0.25 / reference))
        if gain != 1 {
            for i in output.indices { output[i] *= gain }
        }
        return output
    }

    /// Look for a sustained rise above this take's noise floor, not a single loud sample.
    /// Use the untrimmed take so quiet speech has its original background for comparison.
    static func hasActivity(_ samples: ArraySlice<Float>) throws -> Bool {
        let frame = 320 // 20 ms at 16 kHz
        var levels: [Float] = []
        for start in stride(from: samples.startIndex, through: samples.endIndex - frame, by: frame) {
            if levels.count.isMultiple(of: 1024) { try Task.checkCancellation() }
            levels.append(vDSP.rootMeanSquare(samples[start..<(start + frame)]))
        }
        guard levels.count >= 3 else { return false }
        // Ignore filter tails in otherwise digital silence. Use the quietest fifth
        // as the baseline so a single dropout doesn't set the threshold.
        let threshold = max(0.0001, levels.sorted()[levels.count / 5] * 1.5)
        var consecutive = 0
        for level in levels {
            consecutive = level > threshold ? consecutive + 1 : 0
            if consecutive == 3 { return true }
        }
        return false
    }

    private static func recognize(_ samples: ArraySlice<Float>, model: SpeechModel, language: String?,
                                  dictation: Bool = false) async throws -> String {
        if let language, !model.languageCodes.contains(language) { throw CueError.unsupportedLanguage }
        let prepared = try prepare(samples)
        guard !silent(prepared) else { return "" }
        if dictation, try !hasActivity(prepared) { return "" }
        let audio = dictation ? trimEdges(prepared) : prepared
        return try await RecognizerPool.shared.withRecognizer(model) { recognize in
            let text = try await recognize(audio, language)
            try Task.checkCancellation()
            return text
        }
    }
}
