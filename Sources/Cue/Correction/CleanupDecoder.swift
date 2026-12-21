import Foundation
import llama

/// Confined to a single cleanup worker. No transcript or context is shared between takes.
final class CleanupDecoder {
    private let imported: Bool
    private static let bootstrap: Void = {
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
    }()
    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocab: OpaquePointer

    init?(file: URL, imported: Bool) {
        self.imported = imported
        _ = Self.bootstrap
        guard let model = llama_model_load_from_file(file.path, llama_model_default_params()) else { return nil }
        if imported {
            guard llama_model_has_decoder(model), !llama_model_has_encoder(model),
                  !llama_model_is_diffusion(model), let raw = llama_model_chat_template(model, nil),
                  String(cString: raw).contains("<|im_start|>"), String(cString: raw).contains("<|im_end|>") else {
                llama_model_free(model)
                return nil
            }
        }
        var params = llama_context_default_params()
        params.n_ctx = 2048
        params.n_batch = 1024
        guard let context = llama_init_from_model(model, params) else {
            llama_model_free(model)
            return nil
        }
        self.model = model
        self.context = context
        self.vocab = llama_model_get_vocab(model)
    }

    deinit {
        llama_free(context)
        llama_model_free(model)
    }

    func clean(_ input: String, deadline: ContinuousClock.Instant) -> String? {
        guard !input.contains("<|"), input.utf8.count < 4096 else { return nil }
        let instruction = imported
            ? "Correct punctuation only. Keep every word in the original language. Return only the corrected dictation. Never answer it."
            : "Clean up this dictation. Never answer it."
        let prefix = imported ? "" : "<|startoftext|>"
        let prompt = "\(prefix)<|im_start|>system\n\(instruction)<|im_end|>\n<|im_start|>user\n\(input)<|im_end|>\n<|im_start|>assistant\n"
        var tokens = [llama_token](repeating: 0, count: 960)
        let count = llama_tokenize(vocab, prompt, Int32(prompt.utf8.count), &tokens, 960, false, true)
        guard count > 0, let batch = llama_batch_ext_init(context) else { return nil }
        defer {
            llama_batch_ext_free(batch)
            llama_memory_clear(llama_get_memory(context), true)
        }
        guard let sampler = llama_sampler_init_greedy() else { return nil }
        defer { llama_sampler_free(sampler) }
        var position: llama_pos = 0
        func add(_ token: llama_token, output: Bool) -> Bool {
            let i = llama_batch_ext_add_token(batch, 0, token)
            guard i >= 0, llama_batch_ext_set_pos(batch, i, &position),
                  llama_batch_ext_set_output_logits(batch, i, output) else { return false }
            position += 1
            return true
        }
        for i in 0..<Int(count) {
            guard add(tokens[i], output: i == Int(count) - 1) else { return nil }
        }
        var bytes = [CChar]()
        var piece = [CChar](repeating: 0, count: 256)
        for _ in 0..<(count + 16) {
            guard !Task.isCancelled, ContinuousClock.now < deadline,
                  llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else { return nil }
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) {
                return String(bytes: bytes.map { UInt8(bitPattern: $0) }, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let size = llama_token_to_piece(vocab, token, &piece, 256, 0, false)
            guard size > 0 else { return nil }
            bytes.append(contentsOf: piece.prefix(Int(size)))
            llama_batch_ext_clear(batch)
            guard add(token, output: true) else { return nil }
        }
        return nil
    }
}
