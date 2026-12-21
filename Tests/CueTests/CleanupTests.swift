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
