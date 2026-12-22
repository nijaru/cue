import CTranscribe
import Foundation

/// Silero v6.2 from handy-computer/silero-vad-v6.2-gguf, revision a9b2d61.
/// Only decide whether to transcribe. Never cut words or pauses out of a take.
enum SpeechDetector {
    private static let weights: URL = {
        let name = "silero-vad-v6.2-F32.gguf"
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Bundle.main.bundleURL.appending(path: "Contents/Resources/\(name)")
        }
        // SwiftPM tests and unbundled development builds.
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Resources/\(name)").standardizedFileURL
    }()

    static func containsSpeech(_ samples: ArraySlice<Float>) throws -> Bool {
        try Task.checkCancellation()
        try GGUFRecognizer.check(GGUFRecognizer.initialize)
        var load = transcribe_model_load_params()
        transcribe_model_load_params_init(&load)
        load.backend = TRANSCRIBE_BACKEND_CPU
        var model: OpaquePointer?
        try GGUFRecognizer.check(transcribe_model_load_file(weights.path, &load, &model))
        defer { transcribe_model_free(model) }
        var session: OpaquePointer?
        try GGUFRecognizer.check(transcribe_vad_session_init(model, nil, &session))
        defer { transcribe_vad_session_free(session) }

        // Stop as soon as two consecutive 32 ms frames indicate speech. A quiet
        // one-word correction can be shorter than Silero's default 250 ms segment.
        var previous = false
        return try samples.withUnsafeBufferPointer { audio in
            let block = 16 * 512
            var start = 0
            while true {
                try Task.checkCancellation()
                let count = min(block, audio.count - start)
                if count == 0 {
                    try GGUFRecognizer.check(transcribe_vad_stream_flush(session))
                } else {
                    let status = transcribe_vad_stream_feed(session, audio.baseAddress! + start, Int32(count))
                    try GGUFRecognizer.check(status)
                    start += count
                }
                var result = transcribe_vad_result()
                transcribe_vad_result_init(&result)
                try GGUFRecognizer.check(transcribe_vad_get_result(session, &result))
                if let scores = transcribe_vad_probs(session) {
                    for i in 0..<Int(result.n_probs) {
                        let speech = scores[i] >= 0.25
                        if previous && speech { return true }
                        previous = speech
                    }
                }
                if count == 0 { return false }
            }
        }
    }
}
