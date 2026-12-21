import FluidAudio
import Foundation
import Testing
@testable import CueCore

@Test func ultraManifestCoversCompiledModelsAndVocabulary() {
    let components = ["Decoder", "Encoder", "JointDecisionv3", "Preprocessor"]
    let parts = ["analytics/coremldata.bin", "coremldata.bin", "model.mil", "weights/weight.bin"]
    let paths = components.flatMap { name in parts.map { "\(name).mlmodelc/\($0)" } }
        + ["Preprocessor.mlmodelc/metadata.json", "parakeet_vocab.json"]
    #expect(Ultra.files.map(\.path).sorted() == paths.sorted())
    #expect(Ultra.files.reduce(0) { $0 + $1.bytes } == 632_162_964)
    #expect(Ultra.revision.wholeMatch(of: /[0-9a-f]{40}/) != nil)
    #expect(Ultra.base.absoluteString == "https://huggingface.co/FluidInference/parakeet-ultra-coreml/resolve/\(Ultra.revision)/")
    for file in Ultra.files {
        #expect(file.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil)
    }
}

@Test func ultraFailsInTheExactMissingDirectory() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    do {
        _ = try await Ultra.load(from: directory)
        Issue.record("Loaded Ultra without a local model")
    } catch AsrModelsError.modelNotFound(let name, let url) {
        #expect(name == "parakeet_vocab.json")
        #expect(url == directory.appending(path: name))
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path))
}

@Test func ultraRejectsRemoteDirectories() async {
    await #expect(throws: URLError(.unsupportedURL)) {
        _ = try await Ultra.load(from: Ultra.base)
    }
}
