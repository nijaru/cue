import CTranscribe
import Foundation

/// One transcribe.cpp session owns the model and the result buffer. Copy each
/// result before another request can replace it, including after cancellation.
actor CohereFull {
    static let revision = "c5ee570b152bafdede71a08da15a10526d889209"
    static let base = URL(string: "https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf/resolve/\(revision)/")!
    static let file = ModelFile("cohere-transcribe-2.0-Q4_K_M.gguf", 1_404_711_296,
                                "27ce7f9d9a69bf00353e8d69a17a4a79f070fad993a3e836ab76514589da8890")

    private final class Session {
        let handle: OpaquePointer

        init(file: URL) throws {
            var result: OpaquePointer?
            try check(transcribe_open(file.path, nil, nil, &result))
            guard let result else { throw CueError.unsupportedModel }
            handle = result
            transcribe_set_abort_callback(handle, { _ in Task.isCancelled }, nil)
        }

        deinit { transcribe_session_free(handle) }
    }

    private static let initialize: transcribe_status = {
        transcribe_log_set({ _, _, _ in }, nil)
        return transcribe_init_backends_default()
    }()
    private let session: Session

    private init(directory: URL) throws {
        try Self.check(Self.initialize)
        session = try Session(file: directory.appending(path: Self.file.path))
    }

    static func load(from directory: URL) throws -> Recognizer {
        let engine = try CohereFull(directory: directory)
        return { samples, language in try await engine.run(samples, language: language) }
    }

    private func run(_ samples: [Float], language: String?) throws -> String {
        try Task.checkCancellation()
        guard let count = Int32(exactly: samples.count), count > 0 else { throw CueError.invalidAudio }
        var params = transcribe_run_params()
        transcribe_run_params_init(&params)
        params.transcript_style = TRANSCRIBE_TRANSCRIPT_STYLE_CLEAN
        let handle = session.handle
        let status = (language ?? "").withCString { code in
            params.language = language == nil ? nil : code
            return transcribe_run(handle, samples, count, &params)
        }
        try Task.checkCancellation()
        try Self.check(status)
        guard let text = transcribe_full_text(handle) else { return "" }
        return String(cString: text)
    }

    private static func check(_ status: transcribe_status) throws {
        switch status {
        case TRANSCRIBE_OK: return
        case TRANSCRIBE_ERR_ABORTED: throw CancellationError()
        case TRANSCRIBE_ERR_OUTPUT_TRUNCATED, TRANSCRIBE_ERR_OUTPUT_REPETITION: throw CueError.truncated
        case TRANSCRIBE_ERR_UNSUPPORTED_LANGUAGE: throw CueError.unsupportedLanguage
        default: throw CueError.engine(String(cString: transcribe_status_string(Int32(status.rawValue))))
        }
    }
}
