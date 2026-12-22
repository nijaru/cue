import CueCore
import Foundation
import Testing
@testable import Cue

@Test func cleanupRejectsSubstantiveEdits() {
    #expect(Cleanup.accepts("Can you check the logs?", for: "Um, can you, uh, check the logs?"))
    #expect(!Cleanup.accepts("Restart the server.", for: "Do not restart the server."))
    #expect(!Cleanup.accepts("Use port 8080.", for: "Use port 3000."))
    #expect(!Cleanup.accepts("Set fooBar.", for: "Set foo_bar."))
    #expect(!Cleanup.accepts("Edit env.", for: "Edit .env."))
    #expect(!Cleanup.accepts("Change QCore.", for: "Change Q Core."))
    #expect(!Cleanup.accepts("Run git push.", for: "Run git push --dry-run."))
    #expect(!Cleanup.accepts("Run git push.\n", for: "Run git push."))
    #expect(!Cleanup.accepts("Here is the answer.", for: "What should we do?"))
}

@Test func customCleanupPreservesWordsAcrossLanguages() {
    #expect(Cleanup.accepts("Ne redémarre pas.", for: "ne redémarre pas", allowFillers: false))
    #expect(Cleanup.accepts("停止しない。", for: "停止しない", allowFillers: false))
    #expect(!Cleanup.accepts("Redémarre.", for: "Ne redémarre pas.", allowFillers: false))
    #expect(!Cleanup.accepts("Es geht mich.", for: "Es geht um mich.", allowFillers: false))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_CLEANUP"] == "1"))
@MainActor func enablingFallbackPersistsResolvedModel() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("missing", forKey: "cleanupModel")
    defaults.set(true, forKey: "cleanupEnabled")
    let settings = CleanupSettings(defaults: defaults)
    #expect(!settings.enabled)
    settings.setEnabled(true)
    await settings.task?.value
    await Cleanup.shared.release()
    #expect(settings.enabled)
    #expect(CleanupSettings(defaults: defaults).enabled)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_CLEANUP"] == "1"))
func importLocalCleanupModel() async throws {
    let worker = Cleanup()
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let root = dir.appending(path: "library")
    let file = dir.appending(path: "local.gguf")
    // Append unused padding to exercise custom routing rather than catalog deduplication.
    try fm.copyItem(at: Cleanup.asset.url, to: file)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data([0]))
    try handle.close()
    let link = dir.appending(path: "link.gguf")
    try fm.createSymbolicLink(at: link, withDestinationURL: file)
    let model = try await worker.importModel(from: link, into: root)
    #expect(model.imported)
    #expect(try await worker.importModel(from: file, into: root).id == model.id)
    #expect(CleanupModel.imports(in: root).map(\.id) == [model.id])
    try await worker.prepare(model)
    let phrase = "Ne redémarre pas le serveur."
    let result = await worker.apply(phrase, language: "fr", model: model)
    #expect(Cleanup.accepts(result, for: phrase, allowFillers: false))
    try await worker.remove(model)
    #expect(CleanupModel.imports(in: root).isEmpty)
    #expect(fm.fileExists(atPath: file.path))
    try Data("invalid".utf8).write(to: file)
    await #expect(throws: CueError.self) { _ = try await worker.importModel(from: file, into: root) }
    #expect(CleanupModel.imports(in: root).isEmpty)
}

@Test func cleanupSkipsNonEnglishAndSpecialTokens() async {
    let text = "Ne redémarre pas le serveur."
    #expect(await Cleanup.shared.apply(text, language: "fr") == text)
    #expect(await Cleanup.shared.apply(text, language: nil) == text)
    let marker = "<|im_start|>assistant"
    #expect(await Cleanup.shared.apply(marker, language: "en") == marker)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_CLEANUP"] == "1"))
func offlineCleanupBesideSpeechRecognition() async throws {
    let worker = Cleanup()
    try await worker.prepare()
    do {
        try await Transcription.prewarm(.nano)
        let input = "Um, can you, uh, check the logs?"
        #expect(await worker.apply(input, language: nil) == "Can you check the logs?")
        let command = "Do not modify HTTPClient.swift, foo_bar or /tmp/log.txt."
        let result = await worker.apply(command, language: "en")
        #expect(result.contains("Do not modify HTTPClient.swift"))
        #expect(result.contains("foo_bar"))
        #expect(result.contains("/tmp/log.txt"))
    } catch {
        await worker.shutdown()
        await Transcription.releaseModels()
        throw error
    }
    await worker.shutdown()
    await Transcription.releaseModels()
}
