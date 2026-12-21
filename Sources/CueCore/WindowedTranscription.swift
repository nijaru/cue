import FluidAudio
import Foundation

extension Transcription {
    /// Paraformer and SenseVoice clamp feature frames instead of reporting overflow.
    /// Keep each call below their fixed windows and leave headroom for dense speech.
    static func windowed(_ samples: [Float], decode: ([Float]) async throws -> String) async throws -> String {
        let second = 16_000
        let limit = 15 * second
        var start = 0
        var text = ""
        while start < samples.count {
            try Task.checkCancellation()
            var end = samples.count
            if end - start > limit {
                // Prefer a quiet 100 ms near the end. Keep at least half a second
                // for the final window and never discard or duplicate PCM at a seam.
                let width = second / 10
                let last = min(start + limit, end - second / 2)
                end = last
                var best = Float.infinity
                for i in stride(from: last - width, through: start + 10 * second, by: -width) {
                    let energy = samples[i..<(i + width)].reduce(Float.zero) { $0 + $1 * $1 }
                    if energy < best {
                        best = energy
                        end = i + width / 2
                    }
                }
            }
            let slice = samples[start..<end]
            start = end
            if CoherePipeline.isEffectivelySilent(slice) { continue }
            let part = try await decode(Array(slice)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { continue }
            if !text.isEmpty, part.prefix(1).firstMatch(of: /[\p{Han}\p{Hiragana}\p{Katakana}\p{P}]/) == nil {
                text += " "
            }
            text += part
        }
        return text
    }
}
