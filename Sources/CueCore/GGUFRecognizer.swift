import CTranscribe
import Foundation

/// One transcribe.cpp session owns the model and the result buffer. Copy each
/// result before another request can replace it, including after cancellation.
actor GGUFRecognizer {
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

    static let initialize: transcribe_status = {
        transcribe_log_set({ _, _, _ in }, nil)
        return transcribe_init_backends_default()
    }()
    private let session: Session

    private let supportsClean: Bool

    private init(file: URL) throws {
        try Self.check(Self.initialize)
        let session = try Session(file: file)
        self.session = session
        supportsClean = transcribe_model_supports(transcribe_get_model(session.handle), TRANSCRIBE_FEATURE_TRANSCRIPT_STYLE)
    }

    static func load(file: URL, model: SpeechModel) throws -> Recognizer {
        let engine = try GGUFRecognizer(file: file)
        return { samples, language in
            // Ultra's internal long-form split can repeat words at the 30 s seam.
            if model == .ultra && samples.count > 30 * 16_000 {
                return try await Transcription.windowed(samples) { chunk in
                    try await engine.run(chunk, language: language)
                }
            }
            return try await engine.run(samples, language: language)
        }
    }

    private func run(_ samples: ArraySlice<Float>, language: String?) throws -> String {
        try Task.checkCancellation()
        guard let count = Int32(exactly: samples.count), count > 0 else { throw CueError.invalidAudio }
        var params = transcribe_run_params()
        transcribe_run_params_init(&params)
        params.timestamps = TRANSCRIBE_TIMESTAMPS_NONE
        if supportsClean { params.transcript_style = TRANSCRIBE_TRANSCRIPT_STYLE_CLEAN }
        let handle = session.handle
        let status = (language ?? "").withCString { code in
            params.language = language == nil ? nil : code
            return samples.withUnsafeBufferPointer { transcribe_run(handle, $0.baseAddress, count, &params) }
        }
        try Task.checkCancellation()
        try Self.check(status)
        guard let text = transcribe_full_text(handle) else { return "" }
        return String(cString: text)
    }

    static func check(_ status: transcribe_status) throws {
        switch status {
        case TRANSCRIBE_OK: return
        case TRANSCRIBE_ERR_ABORTED: throw CancellationError()
        case TRANSCRIBE_ERR_OUTPUT_TRUNCATED, TRANSCRIBE_ERR_OUTPUT_REPETITION: throw CueError.truncated
        case TRANSCRIBE_ERR_UNSUPPORTED_LANGUAGE: throw CueError.unsupportedLanguage
        default: throw CueError.engine(String(cString: transcribe_status_string(Int32(status.rawValue))))
        }
    }
}
