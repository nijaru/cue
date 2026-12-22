import AppKit

enum ReadySound {
    static let durationMilliseconds = 90
    @MainActor private static let note: NSSound? = {
        let sound = NSSound(data: wave)
        sound?.volume = 0.35
        return sound
    }()

    @MainActor static func play() {
        note?.stop()
        note?.play()
    }

    // Rounded attack and a quiet octave that fades before the fundamental.
    static let wave: Data = {
        let rate = 24000
        let frames = rate * durationMilliseconds / 1000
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
            let phase = 2 * Double.pi * t * 440
            let attack = pow(1 - exp(-520 * t), 2)
            let release = min(1, Double(frames - frame - 1) / 240)
            let tone = sin(phase) + 0.1 * sin(2 * phase) * exp(-55 * t)
            append(Int16(13000 * tone * attack * exp(-34 * t) * release))
        }
        return data
    }()
}
