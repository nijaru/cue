import CoreML
import FluidAudio
import Foundation

/// Recognize FluidAudio Core ML speech engines by their components, never by the folder name.
enum LocalModel {
    private enum Architecture {
        case cohere(decoder: CoherePipeline.DecoderVariant)
        case parakeetTDT(version: AsrModelVersion, precision: ParakeetEncoderPrecision)
        case unified(family: UnifiedModelFamily, precision: UnifiedEncoderPrecision)
        case canary(precision: CanaryPrecision)
        case senseVoice(precision: SenseVoiceEncoderPrecision)
        case paraformer(precision: ParaformerPrecision)
        case nemotronLite
        case lfm3Audio
    }

    private struct Detected {
        let architecture: Architecture
        let files: [String]
    }

    private static let cohereDecoders: [CoherePipeline.DecoderVariant] = [.v5Int8, .v5, .v4, .v3, .v2, .v1]
    private static let cohereEncoders = ["cohere_encoder_v3.mlmodelc", "cohere_encoder_v2.mlmodelc", "cohere_encoder.mlmodelc"]
    private static let cohereCross = "cohere_cross_kv.mlmodelc"
    // Prefer the rebuilt v3 encoder when an export also ships the original.
    private static let parakeetEncoders: [ParakeetEncoderPrecision] = [.int8V2, .int8, .int4]
    private static let unifiedFamilies: [UnifiedModelFamily] = [.parakeetEnglish, .nemotronMultilingual(.auto)]
    private static let unifiedPrecisions: [UnifiedEncoderPrecision] = [.int8, .fp16]
    private static let canaryPrecisions: [CanaryPrecision] = [.int4, .fp16, .int8]
    private static let senseVoicePrecisions: [(SenseVoiceEncoderPrecision, String)] = [
        (.fp16, ModelNames.SenseVoice.encoderFile),
        (.int8, ModelNames.SenseVoice.encoderInt8File),
        (.fp32, ModelNames.SenseVoice.encoderFp32File),
    ]
    private static let paraformerPrecisions: [(ParaformerPrecision, String, String)] = [
        (.fp16, ModelNames.ParaformerZh.encoderFile, ModelNames.ParaformerZh.decoderFile),
        (.int8, ModelNames.ParaformerZh.encoderInt8File, ModelNames.ParaformerZh.decoderInt8File),
    ]

    static func layout(in folder: URL) throws -> [String] {
        try detect(in: folder).files
    }

    static func load(from folder: URL) async throws -> Recognizer {
        switch try detect(in: folder).architecture {
        case .cohere(let decoder):
            let model = try await checkpoint(folder.appending(path: decoder.compiledFileName))
            return try await Nano.load(from: folder, model: model, decoder: decoder)
        case .parakeetTDT(let version, let precision):
            return try await Ultra.load(from: folder, version: version, precision: precision)
        case .unified(let family, let precision):
            let manager = UnifiedAsrManager(config: UnifiedConfig(family: family), encoderPrecision: precision)
            try await manager.loadModels(from: folder)
            return { samples, _ in
                try Task.checkCancellation()
                return try await manager.transcribe(samples)
            }
        case .canary(let precision):
            let models = try CanaryModels.load(from: folder, precision: precision)
            let manager = CanaryManager(models: models)
            return { samples, _ in
                try Task.checkCancellation()
                return try await manager.transcribe(audio: samples)
            }
        case .senseVoice(let precision):
            let models = try SenseVoiceModels.load(from: folder, precision: precision)
            let manager = SenseVoiceManager(models: models)
            return { samples, _ in
                try Task.checkCancellation()
                return try await manager.transcribe(audio: samples)
            }
        case .paraformer(let precision):
            let models = try ParaformerModels.load(from: folder, precision: precision)
            let manager = ParaformerManager(models: models)
            return { samples, _ in
                try Task.checkCancellation()
                return try await manager.transcribe(audio: samples)
            }
        case .nemotronLite:
            let models = try NemotronTranscribeLiteModels.load(from: folder)
            let manager = NemotronTranscribeLiteManager(models: models)
            return { samples, _ in
                try Task.checkCancellation()
                return try await manager.transcribe(audio: samples).text
            }
        case .lfm3Audio:
            let models = try LFM3AudioModels.load(from: folder, backend: .coreML, includeSpeech: false)
            let manager = try await LFM3AudioManager(models: models)
            return { samples, _ in
                try Task.checkCancellation()
                return try await manager.transcribe(samples).text
            }
        }
    }

    private static func detect(in folder: URL) throws -> Detected {
        let fm = FileManager.default
        let names = Set(try fm.contentsOfDirectory(atPath: folder.path))
        let hasAll: (any Collection<String>) -> Bool = { paths in
            paths.allSatisfy { path in
                path.contains("/")
                    ? fm.fileExists(atPath: folder.appending(path: path).path)
                    : names.contains(path)
            }
        }

        if let encoder = cohereEncoders.first(where: names.contains), names.contains("vocab.json") {
            for decoder in cohereDecoders where names.contains(decoder.compiledFileName) {
                let needsCross = decoder == .v5 || decoder == .v5Int8
                if needsCross && !names.contains(cohereCross) { continue }
                let files = [encoder, decoder.compiledFileName, "vocab.json"] + (needsCross ? [cohereCross] : [])
                return Detected(architecture: .cohere(decoder: decoder), files: files)
            }
        }

        for family in unifiedFamilies {
            for precision in unifiedPrecisions {
                let files = [family.offlineEncoderFile(precision: precision), family.decoderFile,
                             family.jointDecisionFile, family.vocab]
                if hasAll(files) {
                    return Detected(architecture: .unified(family: family, precision: precision), files: files)
                }
            }
        }

        for precision in canaryPrecisions {
            let files = Array(ModelNames.Canary.requiredModels(precision: precision))
            if hasAll(files) {
                return Detected(architecture: .canary(precision: precision), files: files)
            }
        }

        for (precision, encoder) in senseVoicePrecisions {
            let files = [ModelNames.SenseVoice.preprocessorFile, encoder, ModelNames.SenseVoice.vocabularyFile]
            if hasAll(files) {
                return Detected(architecture: .senseVoice(precision: precision), files: files)
            }
        }

        for (precision, encoder, decoder) in paraformerPrecisions {
            let files = [ModelNames.ParaformerZh.preprocessorFile, encoder, ModelNames.ParaformerZh.cifAlphasFile,
                         decoder, ModelNames.ParaformerZh.vocabularyFile]
            if hasAll(files) {
                return Detected(architecture: .paraformer(precision: precision), files: files)
            }
        }

        let nemotronLite = Array(ModelNames.NemotronTranscribeLite.requiredModels)
        if hasAll(nemotronLite) {
            return Detected(architecture: .nemotronLite, files: nemotronLite)
        }

        let lfm3 = Array(ModelNames.LFM3Audio.recognitionModels)
        if hasAll(lfm3) {
            return Detected(architecture: .lfm3Audio, files: lfm3)
        }

        let japanese = Array(ModelNames.TDTJa.requiredModels.union([ModelNames.TDTJa.vocabularyFile]))
        if hasAll(japanese) {
            return Detected(architecture: .parakeetTDT(version: .tdtJa, precision: .int8), files: japanese)
        }

        let parakeetCommon = ["Preprocessor.mlmodelc", "Decoder.mlmodelc", "parakeet_vocab.json"]
        if hasAll(parakeetCommon) {
            if names.contains("JointDecisionv3.mlmodelc"),
               let precision = parakeetEncoders.first(where: { names.contains($0.encoderFileName) }) {
                let files = parakeetCommon + [precision.encoderFileName, "JointDecisionv3.mlmodelc"]
                return Detected(architecture: .parakeetTDT(version: .v3, precision: precision), files: files)
            }
            if names.contains("JointDecision.mlmodelc") {
                let hasEncoder = names.contains("Encoder.mlmodelc")
                let files = parakeetCommon + ["JointDecision.mlmodelc"] + (hasEncoder ? ["Encoder.mlmodelc"] : [])
                return Detected(architecture: .parakeetTDT(version: hasEncoder ? .v2 : .tdtCtc110m, precision: .int8), files: files)
            }
        }

        throw CueError.unsupportedModel
    }

    // Exports share filenames but require different decoder prompts. FluidAudio
    // identifies each checkpoint by its cache layer count and KV head count.
    private static func checkpoint(_ url: URL) async throws -> CohereAsrConfig.Model {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let decoder = try await MLModel.load(contentsOf: url, configuration: config)
        let inputs = decoder.modelDescription.inputDescriptionsByName
        let layers = inputs.keys.filter { $0.hasPrefix("k_cache_") && inputs["v" + $0.dropFirst()] != nil }.count
        guard let shape = inputs["k_cache_0"]?.multiArrayConstraint?.shape, shape.count == 4,
              let model = CohereAsrConfig.Model.matching(decoderLayers: layers, kvHeads: shape[1].intValue)
        else { throw CueError.unsupportedModel }
        return model
    }
}
