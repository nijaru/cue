import Foundation

extension RecordingFeedback.Sound {
    /// A single damped note, short enough to finish before hardware mute.
    var wave: Data? {
        let frequency, sweep, decay, overtone: Double
        switch self {
        case .none: return nil
        case .soft: (frequency, sweep, decay, overtone) = (440, 0, 32, 0.08)
        case .wood: (frequency, sweep, decay, overtone) = (330, -320, 65, 0.45)
        case .lift: (frequency, sweep, decay, overtone) = (495, 2100, 27, 0.12)
        }
        let rate = 24000
        let frames = rate * 90 / 1000
        // Mono PCM WAV, little endian.
        var data = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(UInt32(36 + frames * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for frame in 0..<frames {
            let t = Double(frame) / Double(rate)
            let phase = 2 * Double.pi * t * (frequency + sweep * t / 2)
            let attack = 1 - exp(-700 * t)
            let release = min(1, Double(frames - frame - 1) / 240)
            let tone = sin(phase) + overtone * sin(2.7 * phase) * exp(-70 * t)
            append(Int16(14000 * tone * attack * exp(-decay * t) * release))
        }
        return data
    }
}
