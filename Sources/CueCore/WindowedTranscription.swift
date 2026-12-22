import Accelerate
import Foundation

extension Transcription {
    /// Decode long speech in disjoint windows without overlap-based text merging.
    static func windowed(_ samples: ArraySlice<Float>, decode: (ArraySlice<Float>) async throws -> String) async throws -> String {
        let second = 16_000
        let limit = 15 * second
        var start = samples.startIndex
        var text = ""
        while start < samples.endIndex {
            try Task.checkCancellation()
            var end = samples.endIndex
            if end - start > limit {
                // Prefer a quiet 100 ms near the end. Keep at least half a second
                // for the final window and never discard or duplicate PCM at a seam.
                let width = second / 10
                let last = min(start + limit, end - second / 2)
                end = last
                var best = Float.infinity
                for i in stride(from: last - width, through: start + 10 * second, by: -width) {
                    let energy = vDSP.sumOfSquares(samples[i..<(i + width)])
                    if energy < best {
                        best = energy
                        end = i + width / 2
                    }
                }
            }
            let slice = samples[start..<end]
            start = end
            if silent(slice) { continue }
            let part = try await decode(slice).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { continue }
            if !text.isEmpty, part.prefix(1).firstMatch(of: /[\p{Han}\p{Hiragana}\p{Katakana}\p{P}]/) == nil {
                text += " "
            }
            text += part
        }
        return text
    }
}
