import CueCore
import Foundation
import NaturalLanguage

actor Cleanup {
    static let shared = Cleanup()
    static let asset = ModelAsset(
        url: URL.applicationSupportDirectory.appending(path: "Cue/Cleanup/Emberon-2-Q4_K_M.gguf"),
        bytes: 199_996_928, sha256: "18fead8b8df3808ed47a84cd41a5a0617e3374d1a62dd52e3ba4bfb839810ffd")
    static let download = URL(string: "https://huggingface.co/PromethicLabs/Emberon-2/resolve/d9b5cf07c0cb5d44711011e9d41c072c709d3af2/Emberon-2-Q4_K_M.gguf")!
    private var engine: (id: String, decoder: CleanupDecoder)?
    private var expiry: Task<Void, Never>?
    private(set) var stopping = false

    func prepare(_ model: CleanupModel = .emberon) throws {
        guard !stopping, !Task.isCancelled else { throw CancellationError() }
        if engine?.id != model.id {
            release()
            try model.asset.verify(model.asset.url)
            guard let decoder = CleanupDecoder(file: model.asset.url, imported: model.imported) else {
                throw CueError.engine("Couldn’t load \(model.name).")
            }
            engine = (model.id, decoder)
        }
        expiry?.cancel()
        expiry = Task {
            try? await Task.sleep(for: .seconds(900))
            if !Task.isCancelled { release() }
        }
    }

    func release() {
        expiry?.cancel()
        expiry = nil
        engine = nil
    }

    func shutdown() {
        stopping = true
        release()
    }

    func remove(_ model: CleanupModel) throws {
        if engine?.id == model.id { release() }
        let fm = FileManager.default
        try fm.removeItem(at: model.asset.url)
        if model.imported {
            // Remove only an empty digest directory, never unrelated files.
            _ = model.asset.url.deletingLastPathComponent().withUnsafeFileSystemRepresentation { path in
                path.map { rmdir($0) }
            }
        }
    }

    /// Return promptly even if the GPU or a cold model load outlasts the budget.
    nonisolated func apply(_ text: String, language: String?, model: CleanupModel = .emberon) async -> String {
        guard !Task.isCancelled, !text.isEmpty,
              text.utf8.count < 4096, !text.contains("<|"), !text.contains(where: \.isNewline),
              model.imported || language == "en" || (language == nil && NLLanguageRecognizer.dominantLanguage(for: text) == .english) else { return text }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(600))
        let result = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let work = Task {
            let candidate = await process(text, model: model, deadline: deadline)
            result.continuation.yield(candidate)
            result.continuation.finish()
        }
        let timeout = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            result.continuation.finish()
        }
        defer { work.cancel(); timeout.cancel() }
        var iterator = result.stream.makeAsyncIterator()
        return await iterator.next() ?? text
    }

    private func process(_ text: String, model: CleanupModel, deadline: ContinuousClock.Instant) -> String {
        guard !stopping, !Task.isCancelled, ContinuousClock.now < deadline,
              (try? prepare(model)) != nil, let candidate = engine?.decoder.clean(text, deadline: deadline),
              Self.accepts(candidate, for: text, allowFillers: !model.imported) else { return text }
        return candidate
    }

    /// Cleanup edits punctuation and fillers, not the substance of instructions.
    /// Keep identifiers, command syntax, numbers, negation and word order intact.
    static func accepts(_ candidate: String, for original: String, allowFillers: Bool = true) -> Bool {
        guard !candidate.isEmpty, !candidate.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            return false
        }
        func words(_ text: String) -> [String] {
            text.split(whereSeparator: \.isWhitespace).map { part in
                var word = part
                if let last = word.last, ",.!?;:。！？،؟".contains(last), word.count > 1 { word.removeLast() }
                if word.allSatisfy(\.isLetter), word.dropFirst().allSatisfy(\.isLowercase) { return word.lowercased() }
                return String(word)
            }
        }
        let before = words(original)
        let after = words(candidate)
        var i = 0
        for word in before {
            if i < after.count && word == after[i] { i += 1 }
            else if !allowFillers || !["um", "uh", "umm", "uhh"].contains(word) { return false }
        }
        return i > 0 && i == after.count
    }
}
