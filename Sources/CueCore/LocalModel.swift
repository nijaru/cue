import CoreML
import FluidAudio
import Foundation

/// Recognize engine contracts by their components, never by the folder name.
enum LocalModel {
    private static let decoders: [CoherePipeline.DecoderVariant] = [.v5Int8, .v5, .v4, .v3, .v2, .v1]
    // Prefer the rebuilt v3 encoder when an export also ships the original.
    private static let encoders: [ParakeetEncoderPrecision] = [.int8V2, .int8, .int4]
    private static let cross = "cohere_cross_kv.mlmodelc"

    static func layout(in folder: URL) throws -> [String] {
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        if let encoder = ["cohere_encoder_v3.mlmodelc", "cohere_encoder_v2.mlmodelc", "cohere_encoder.mlmodelc"]
            .first(where: names.contains), names.contains("vocab.json") {
            for decoder in decoders where names.contains(decoder.compiledFileName) {
                let needsCross = decoder == .v5 || decoder == .v5Int8
                if needsCross && !names.contains(cross) { continue }
                return [encoder, decoder.compiledFileName, "vocab.json"] + (needsCross ? [cross] : [])
            }
        }
        let japanese = ModelNames.TDTJa.requiredModels.union([ModelNames.TDTJa.vocabularyFile])
        if japanese.isSubset(of: names) { return Array(japanese) }
        let common = ["Preprocessor.mlmodelc", "Decoder.mlmodelc", "parakeet_vocab.json"]
        if names.isSuperset(of: common) {
            if names.contains("JointDecisionv3.mlmodelc"),
               let encoder = encoders.map(\.encoderFileName).first(where: names.contains) {
                return common + [encoder, "JointDecisionv3.mlmodelc"]
            }
            if names.contains("JointDecision.mlmodelc") {
                return common + ["JointDecision.mlmodelc"] + (names.contains("Encoder.mlmodelc") ? ["Encoder.mlmodelc"] : [])
            }
        }
        throw CueError.unsupportedModel
    }

    static func load(from folder: URL) async throws -> Recognizer {
        let names = try layout(in: folder)
        if let decoder = decoders.first(where: { names.contains($0.compiledFileName) }) {
            let model = try await checkpoint(folder.appending(path: decoder.compiledFileName))
            return try await Nano.load(from: folder, model: model, decoder: decoder)
        }
        if names.contains(ModelNames.TDTJa.decoderFile) {
            return try await Ultra.load(from: folder, version: .tdtJa)
        }
        if names.contains("JointDecisionv3.mlmodelc"),
           let precision = encoders.first(where: { names.contains($0.encoderFileName) }) {
            return try await Ultra.load(from: folder, version: .v3, precision: precision)
        }
        return try await Ultra.load(from: folder, version: names.contains("Encoder.mlmodelc") ? .v2 : .tdtCtc110m)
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
