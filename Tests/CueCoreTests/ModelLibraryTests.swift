import Foundation
import Testing
@testable import CueCore

struct ModelLibraryTests {
    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func recognizesEngineLayoutsWithoutCatalogHashes() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for names in [
            ["cohere_encoder.mlmodelc", "cohere_decoder_cache_external_v3.mlmodelc", "vocab.json"],
            ["cohere_encoder_v2.mlmodelc", "cohere_decoder_cache_external_v5.mlmodelc", "cohere_cross_kv.mlmodelc", "vocab.json"],
            ["Preprocessor.mlmodelc", "Decoder.mlmodelc", "JointDecision.mlmodelc", "parakeet_vocab.json"],
            ["Preprocessor.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc", "EncoderInt4.mlmodelc", "parakeet_vocab.json"],
            ["Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoderv2.mlmodelc", "Jointerv2.mlmodelc", "vocab.json"],
            ["parakeet_unified_encoder_int8.mlmodelc", "parakeet_unified_decoder.mlmodelc",
             "parakeet_unified_joint_decision_single_step.mlmodelc", "vocab.json"],
            ["nemotron_unified_encoder.mlmodelc", "nemotron_unified_decoder.mlmodelc",
             "nemotron_unified_joint_decision_single_step.mlmodelc", "vocab.json"],
            ["Preprocessor.mlmodelc", "Projection.mlmodelc", "EncoderInt4.mlmodelc", "DecoderInt4.mlmodelc", "vocab.json"],
            ["SenseVoicePreprocessor.mlmodelc", "SenseVoiceSmall_int8.mlmodelc", "vocab.json"],
            ["ParaformerPreprocessor.mlmodelc", "ParaformerEncoder.mlmodelc", "ParaformerCifAlphas.mlmodelc",
             "ParaformerDecoder.mlmodelc", "vocab.json"],
            ["coreml/lite_encoder_w48.mlmodelc", "coreml/lite_ctc_head_w48.mlmodelc",
             "assets/vocab.json", "assets/mel_window.bin", "assets/mel_filterbank.bin"],
            ["coreml/LFM3-A-C4160-int8b32.mlmodelc", "coreml/LFM3-B-C4160-int8b32.mlmodelc",
             "coreml/LFM3-Head-int8b32.mlmodelc", "coreml/AudioEncoder-fp16.mlmodelc",
             "assets/config.json", "assets/tokenizer.json", "assets/embed_tokens.f16.bin"]
        ] {
            let dir = folder.appending(path: UUID().uuidString)
            for name in names {
                let target = dir.appending(path: name)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: target)
            }
            #expect(try Set(LocalModel.layout(in: dir)) == Set(names))
        }
    }

    @Test func prefersRebuiltParakeetEncoderWhenSeveralArePresent() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let components = ["Preprocessor.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc", "parakeet_vocab.json"]
        for name in components + ["Encoder.mlmodelc", "Encoder_v2.mlmodelc", "EncoderInt4.mlmodelc"] {
            try Data().write(to: folder.appending(path: name))
        }
        #expect(try Set(LocalModel.layout(in: folder)) == Set(components + ["Encoder_v2.mlmodelc"]))
    }

    @Test func formatsModelSizesAndRoles() {
        #expect(SpeechModel.full.role == "Quality")
        #expect(SpeechModel.full.size == "1.4 GB")
        #expect(SpeechModel.full.languageCodes == SpeechModel.nano.languageCodes)
        #expect(SpeechModel.nano.role == "Balanced")
        #expect(SpeechModel.ultra.role == "Fast")
        #expect(SpeechModel.formatBytes(512) == "1 MB")
        #expect(SpeechModel.formatBytes(454_388_632) == "454 MB")
        #expect(SpeechModel.formatBytes(4_260_000_000) == "4.3 GB")
    }

    @Test func invalidGraphNeverPublishes() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = folder.appending(path: "library")
        try await SpeechModel.$root.withValue(library) {
            for file in ["cohere_encoder.mlmodelc", "cohere_decoder_cache_external_v3.mlmodelc", "vocab.json"] {
                try Data("invalid".utf8).write(to: folder.appending(path: file))
            }
            await #expect(throws: (any Error).self) { try await SpeechModel.importModel(from: folder) }
            #expect(SpeechModel.imports.isEmpty)
            #expect(try FileManager.default.contentsOfDirectory(atPath: library.path).isEmpty)
            #expect(SpeechModel.selected == .nano)
        }
    }

    @Test(.timeLimit(.minutes(4)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_ULTRA"] == "1"))
    func failedUltraSwitchPreservesNanoAndAllowsRetry() async throws {
        let fm = FileManager.default
        let library = try temporaryFolder()
        defer { try? fm.removeItem(at: library) }
        let nano = SpeechModel.nano.directory
        let ultra = SpeechModel.ultra.directory
        try await SpeechModel.$root.withValue(library) {
            for (model, source) in [(SpeechModel.nano, nano), (.ultra, ultra)] {
                try #require(model.directory.path.hasPrefix(library.path + "/"))
                try fm.createDirectory(at: model.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: source, to: model.directory)
            }
            try await SpeechModel.nano.select()
            // Preserve file size so the switch reaches integrity verification after eviction.
            let vocab = SpeechModel.ultra.directory.appending(path: "parakeet_vocab.json")
            let original = try Data(contentsOf: vocab)
            var damaged = original
            damaged[0] ^= 1
            try damaged.write(to: vocab, options: .atomic)
            await #expect(throws: CueError.invalidDownload("parakeet_vocab.json")) {
                try await SpeechModel.ultra.select()
            }
            #expect(SpeechModel.selected == .nano)
            try await Transcription.prewarm()
            try original.write(to: vocab, options: .atomic)
            try await SpeechModel.ultra.select()
            #expect(SpeechModel.selected == .ultra)
            try await SpeechModel.nano.select()
            #expect(SpeechModel.selected == .nano)
            await Transcription.releaseModels()
        }
    }

    @Test(.timeLimit(.minutes(4)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_NANO"] == "1"))
    func compatibleNonCatalogImportSelectionAndRemoval() async throws {
        let fm = FileManager.default
        let folder = try temporaryFolder()
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appending(path: "My local recognizer")
        try fm.copyItem(at: SpeechModel.nano.directory, to: source)
        let library = folder.appending(path: "library")
        try await SpeechModel.$root.withValue(library) {
            try #require(SpeechModel.nano.directory.path.hasPrefix(library.path + "/"))
            let builtin = try await SpeechModel.importModel(from: source)
            #expect(builtin == .nano)
            #expect(SpeechModel.selected == builtin)
            // Different byte count and checksum, same decoder vocabulary contract.
            let vocab = source.appending(path: "vocab.json")
            try (Data(contentsOf: vocab) + Data("\n ".utf8)).write(to: vocab, options: .atomic)
            try Data().write(to: source.appending(path: "unrelated.txt"))
            let local = try await SpeechModel.importModel(from: source)
            try #require(local.imported && local.installed)
            #expect(local.name == "My local recognizer")
            #expect(!fm.fileExists(atPath: local.directory.appending(path: "unrelated.txt").path))
            #expect(SpeechModel.selected == builtin)
            #expect(try await SpeechModel.importModel(from: source) == local)
            #expect(SpeechModel.imports == [local])
            try await local.select()
            #expect(SpeechModel.selected == local)
            let speech = Process()
            let sample = folder.appending(path: "sample.aiff")
            speech.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            speech.arguments = ["-v", "Samantha", "-o", sample.path, "Please do not restart the server."]
            try speech.run()
            speech.waitUntilExit()
            try #require(speech.terminationStatus == 0)
            let text = try await Transcription.transcribe(file: sample)
            #expect(text.lowercased().contains("do not restart"))
            try await local.remove()
            #expect(SpeechModel.selected == .nano)
            #expect(SpeechModel.imports.isEmpty)
            try await builtin.remove()
            #expect(!SpeechModel.nano.stored)
            #expect(SpeechModel.available == [.nano, .ultra, .full])
            #expect(fm.fileExists(atPath: vocab.path))
        }
    }
}
