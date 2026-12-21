import AudioToolbox
import CoreAudio
import SwiftUI

struct FeedbackSettings: View {
    @AppStorage("recordingOutput") private var mode = RecordingFeedback.Mode.unchanged
    @AppStorage("recordingDimLevel") private var level = 0.2
    @AppStorage("readySoundEnabled") private var startSound = RecordingFeedback.Preferences.saved().startSound

    var body: some View {
        Toggle("Lower volume", isOn: Binding(
            get: { mode != .unchanged },
            set: { mode = $0 ? (level == 0 ? .mute : .dim) : .unchanged }
        ))
        .help("Reduce system volume while recording.")
        if mode != .unchanged {
            LabeledContent("Lower to") {
                HStack(spacing: 8) {
                    Button("Mute", systemImage: "speaker.slash.fill") {
                        mode = .mute
                        level = 0
                    }
                    .labelStyle(.iconOnly).buttonStyle(.plain).help("Mute")
                    Slider(value: Binding(
                        get: { mode == .mute ? 0 : level },
                        set: {
                            level = ($0 * 10).rounded() / 10
                            mode = level == 0 ? .mute : .dim
                        }
                    ), in: 0...1, step: 0.1)
                    .accessibilityLabel("Volume while recording")
                    Text(mode == .mute ? "Mute" : level.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                }
            }
        }
        Toggle("Start sound", isOn: $startSound)
            .help("Play a sound when the microphone is ready.")
            .onChange(of: startSound) {
                if startSound { ReadySound.play() }
            }
    }
}

@MainActor
final class RecordingFeedback {
    enum Mode: String { case unchanged, dim, mute }

    struct Preferences {
        var mode: Mode = .unchanged
        var level: Double = 0.2
        var startSound = true

        static func saved(_ defaults: UserDefaults = .standard) -> Self {
            let sound = defaults.object(forKey: "readySoundEnabled") as? Bool
                ?? defaults.string(forKey: "startSound").map { $0 != "None" }
                ?? (defaults.object(forKey: "recordingSounds") as? Bool)
                ?? true
            let level = defaults.double(forKey: "recordingDimLevel")
            return Self(mode: Mode(rawValue: defaults.string(forKey: "recordingOutput") ?? "") ?? .unchanged,
                        level: level > 0 && level <= 1 ? level : 0.2,
                        startSound: sound)
        }
    }

    /// One control on one device. A mute switch has just two levels: silent and audible.
    struct Output {
        var id: AudioDeviceID = 0
        var read: () -> Float?
        var write: (Float) -> Bool
    }

    private struct Change {
        let output: Output
        let original: Float
        var applied: Float
        var pending: [Float] = []

        // Hardware can acknowledge several ramp steps late. Once an edit is
        // acknowledged, never mistake a manual return to an earlier step for ours.
        mutating func acknowledge(_ value: Float) -> Bool {
            if value == applied { return true }
            guard let index = pending.lastIndex(of: value) else { return false }
            pending.removeFirst(index + 1)
            applied = value
            return true
        }
    }

    private let preferences: () -> Preferences
    private let open: (Mode) -> Output?
    private let play: () -> Void
    private let pause: @MainActor (Duration) async throws -> Void
    private var active = false
    private var changes: [AudioDeviceID: Change] = [:]
    private(set) var ramp: Task<Void, Never>?

    convenience init() {
        self.init(preferences: { Preferences.saved() }, open: Output.system,
                  play: ReadySound.play, pause: { try await Task.sleep(for: $0) })
    }

    init(preferences: @escaping () -> Preferences, open: @escaping (Mode) -> Output?,
         play: @escaping () -> Void, pause: @escaping @MainActor (Duration) async throws -> Void) {
        self.preferences = preferences
        self.open = open
        self.play = play
        self.pause = pause
    }

    func start() {
        guard !active else { return }
        restore()
        let settings = preferences()
        active = true
        if settings.startSound { play() }
        guard settings.mode != .unchanged, settings.mode == .mute || settings.level < 1,
              let output = open(settings.mode), changes[output.id] == nil,
              let original = output.read(), original > 0, original <= 1 else { return }

        let mute = settings.mode == .mute
        let steps = mute ? 1 : 8
        let target = mute ? 0 : original * Float(settings.level)
        ramp = Task { [weak self, pause] in
            for step in 1...steps {
                // Let the short start cue through before engaging hardware mute.
                if step > 1 || (mute && settings.startSound) {
                    do { try await pause(.milliseconds(step == 1 ? 100 : 16)) } catch { return }
                }
                let t = Float(step) / Float(steps)
                let level = step == steps ? target : original + (target - original) * t * t * (3 - 2 * t)
                guard !Task.isCancelled, let self,
                      self.apply(level, to: output, original: original) else { return }
            }
        }
    }

    private func apply(_ level: Float, to output: Output, original: Float) -> Bool {
        guard let current = output.read() else { return false }
        var change = changes[output.id] ?? Change(output: output, original: original, applied: original)
        guard change.acknowledge(current) else {
            changes[output.id] = nil // A manual edit ends our ownership, even mid-ramp.
            return false
        }
        guard output.write(level) else {
            restore()
            return false
        }
        // An unchanged readback can be a rounded step or a delayed acknowledgement.
        // Accept rounding only at write time; subsequent manual edits must win.
        change.pending.append(level)
        if let actual = output.read(), actual != current {
            if !change.acknowledge(actual), abs(actual - level) <= 0.01 {
                change.applied = actual
                change.pending.removeAll()
            }
        }
        changes[output.id] = change
        return true
    }

    func stop() {
        ramp?.cancel()
        ramp = nil
        restore() // Synchronous: this may be the last call before termination.
        active = false
    }

    private func restore() {
        for (id, var change) in changes {
            guard let current = change.output.read() else { continue }
            // Queue a restore even if a very fast stop beats the mute acknowledgement.
            if change.acknowledge(current), current != change.original || !change.pending.isEmpty,
               !change.output.write(change.original) { continue }
            changes[id] = nil
        }
    }
}

private extension RecordingFeedback.Output {
    static func system(_ mode: RecordingFeedback.Mode) -> Self? {
        guard let device = try? AudioHardwareSystem.shared.defaultOutputDevice,
              let uid = try? device.uid else { return nil }
        let scope = kAudioDevicePropertyScopeOutput
        let mute = PropertyAddress(kAudioDevicePropertyMute, scope: scope)
        let volume = PropertyAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: scope)
        let main = PropertyAddress(kAudioDevicePropertyVolumeScalar, scope: scope)

        func read(_ address: AudioObjectPropertyAddress) -> UInt32? {
            guard (try? device.uid) == uid else { return nil }
            var address = address
            var bits: UInt32 = 0
            var size = UInt32(MemoryLayout.size(ofValue: bits))
            guard AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &bits) == noErr,
                  size == MemoryLayout<UInt32>.size else { return nil }
            return bits
        }

        if device.hasProperty(address: mute), read(mute) != 0 { return nil }
        // Virtual main preserves channel balance on devices with separate L/R controls.
        let candidates = mode == .mute ? [mute, volume, main] : [volume, main]
        guard let control = candidates.first(where: {
            device.hasProperty(address: $0) && (try? device.isPropertySettable(address: $0)) == true
        }) else { return nil }
        return Self(id: device.id, read: {
            guard let bits = read(control) else { return nil }
            return control == mute ? (bits == 0 ? 1 : 0) : Float(bitPattern: bits)
        }, write: { level in
            guard (try? device.uid) == uid else { return false }
            var address = control
            var bits: UInt32 = control == mute ? (level == 0 ? 1 : 0) : level.bitPattern
            let size = UInt32(MemoryLayout.size(ofValue: bits))
            return AudioObjectSetPropertyData(device.id, &address, 0, nil, size, &bits) == noErr
        })
    }
}
