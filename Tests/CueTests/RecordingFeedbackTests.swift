import AppKit
import Testing
@testable import Cue

@MainActor
struct RecordingFeedbackTests {
    private final class Device {
        var level: Float = 0.75
        var readable = true
        var writable = true
        var quantize = false
        var writes: [Float] = []

        var output: RecordingFeedback.Output {
            .init(read: { self.readable ? self.level : nil }, write: { value in
                self.writes.append(value)
                guard self.writable else { return false }
                self.level = self.quantize ? (value * 100).rounded() / 100 : value
                return true
            })
        }
    }

    @MainActor private final class Fixture {
        var settings = RecordingFeedback.Preferences()
        var device = Device()
        var opened: [RecordingFeedback.Mode] = []
        var sounds = 0
        var onTick: () -> Void = {}

        func make() -> RecordingFeedback {
            RecordingFeedback(preferences: { self.settings }, open: { mode in
                self.opened.append(mode)
                return self.device.output
            }, play: { self.sounds += 1 }, pause: { _ in self.onTick() })
        }
    }

    @Test func playsOnlyOnceWhenRecordingBecomesReady() {
        let f = Fixture()
        let feedback = f.make()
        feedback.start()
        feedback.stop()
        #expect(f.sounds == 1)
        f.settings.startSound = false
        feedback.start()
        feedback.stop()
        #expect(f.sounds == 1)
        f.settings.startSound = true
        feedback.start()
        feedback.start()
        feedback.stop()
        feedback.stop()
        #expect(f.sounds == 2)
        #expect(f.opened.isEmpty)
    }

    @Test func startSoundRespectsPreviousChoices() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func enabled() -> Bool { RecordingFeedback.Preferences.saved(defaults).startSound }
        #expect(enabled())
        defaults.set(false, forKey: "recordingSounds")
        #expect(!enabled())
        defaults.set("Wood", forKey: "startSound")
        #expect(enabled())
        defaults.set("None", forKey: "startSound")
        #expect(!enabled())
        defaults.set(true, forKey: "readySoundEnabled")
        #expect(enabled())
        defaults.set(false, forKey: "readySoundEnabled")
        #expect(!enabled())
    }

    @Test func shortReadyNoteDecodesWithoutPlayback() throws {
        let data = ReadySound.wave
        let decoded = try #require(NSSound(data: data))
        #expect(abs(decoded.duration - 0.09) < 0.001)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(samples.first == 0 && samples.last == 0)
        let peak = samples.map { abs(Int($0)) }.max() ?? 0
        #expect(peak > 5000 && peak < 20000)
    }

    @Test func fullVolumeLeavesDeviceAlone() {
        let f = Fixture()
        f.settings.mode = .dim
        f.settings.level = 1
        let feedback = f.make()
        feedback.start()
        feedback.stop()
        #expect(f.opened.isEmpty)
    }

    @Test func relativeRampRestoresOriginalDeviceAtStop() async {
        let f = Fixture()
        f.settings.mode = .dim
        let original = f.device
        let feedback = f.make()
        feedback.start()
        f.device = Device()
        feedback.start()
        await feedback.ramp?.value
        #expect(f.opened == [.dim])
        #expect(original.writes.count > 1)
        #expect(original.writes == original.writes.sorted(by: >))
        #expect(abs(original.level - 0.15) < 0.0001)
        feedback.stop()
        #expect(original.level == 0.75)
        #expect(f.device.writes.isEmpty)
    }

    @Test func roundedStepsDoNotEndRampOrOverrideSmallManualEdit() async {
        let f = Fixture()
        f.settings.mode = .dim
        f.device.level = 0.1
        f.device.quantize = true
        let feedback = f.make()
        feedback.start()
        await feedback.ramp?.value
        #expect(f.device.level == 0.02)
        f.device.level = 0.021
        feedback.stop()
        #expect(f.device.level == 0.021)
    }

    @Test func manualEditDuringRampEndsOwnership() async {
        let f = Fixture()
        f.settings.mode = .dim
        f.onTick = { [device = f.device] in device.level = 0.4 }
        let feedback = f.make()
        feedback.start()
        await feedback.ramp?.value
        f.device.level = f.device.writes.first ?? 0
        feedback.stop()
        #expect(f.device.writes.count == 1)
    }

    @Test func muteLeavesSilenceAndManualUnmuteAlone() async {
        let f = Fixture()
        f.settings.mode = .mute
        let feedback = f.make()
        f.device.level = 0
        feedback.start()
        feedback.stop()
        #expect(f.device.writes.isEmpty)
        f.device.level = 1
        feedback.start()
        await feedback.ramp?.value
        #expect(f.device.level == 0)
        f.device.level = 1
        feedback.stop()
        #expect(f.device.writes == [0])
    }

    @Test func stoppingDuringReadySoundCancelsMute() async {
        let f = Fixture()
        f.settings.mode = .mute
        let feedback = f.make()
        f.onTick = { [weak feedback] in feedback?.stop() }
        feedback.start()
        await feedback.ramp?.value
        #expect(f.sounds == 1)
        #expect(f.device.writes.isEmpty)
    }

    @Test func interruptedRampCannotWriteIntoNextTake() async {
        let f = Fixture()
        f.settings.mode = .dim
        f.settings.startSound = false
        let feedback = f.make()
        f.onTick = { [weak feedback, weak f] in
            feedback?.stop()
            f?.settings.mode = .mute
            feedback?.start()
        }
        feedback.start()
        let interrupted = feedback.ramp
        await interrupted?.value
        await feedback.ramp?.value
        #expect(f.device.writes.count == 3)
        #expect(f.device.level == 0)
        feedback.stop()
        #expect(f.device.level == 0.75)
    }

    @Test func disconnectedOutputDoesNotPreventDimmingAnotherDevice() async {
        let a = Device()
        let b = Device()
        var output = a.output
        let feedback = RecordingFeedback(preferences: { .init(mode: .dim) }, open: { _ in output },
                                         play: {}, pause: { _ in })
        feedback.start()
        await feedback.ramp?.value
        a.readable = false
        feedback.stop()
        output = b.output
        output.id = 1
        feedback.start()
        await feedback.ramp?.value
        #expect(b.level < 0.75)
        a.readable = true
        feedback.stop()
        #expect(a.level == 0.75)
        #expect(b.level == 0.75)
    }

    @Test func rampToleratesLateAcknowledgements() async {
        var level: Float = 1
        var writes: [Float] = []
        let feedback = RecordingFeedback(preferences: { .init(mode: .dim) }, open: { _ in
            .init(read: { level }, write: { value in writes.append(value); return true })
        }, play: {}, pause: { _ in
            if writes.count >= 2 { level = writes[writes.count - 2] }
        })
        feedback.start()
        await feedback.ramp?.value
        #expect(writes.last == 0.2)
        feedback.stop()
        #expect(writes.last == 1)
    }

    @Test func delayedMuteIsFollowedByRestoreEvenBeforeReadback() async {
        var writes: [Float] = []
        let feedback = RecordingFeedback(preferences: { .init(mode: .mute) }, open: { _ in
            .init(read: { 1 }, write: { writes.append($0); return true })
        }, play: {}, pause: { _ in })
        feedback.start()
        await feedback.ramp?.value
        feedback.stop()
        #expect(writes == [0, 1])
    }

    @Test func failedFirstWriteDoesNotClaimAValue() async {
        let f = Fixture()
        f.settings.mode = .mute
        f.device.writable = false
        let feedback = f.make()
        feedback.start()
        await feedback.ramp?.value
        f.device.writable = true
        f.device.level = 0
        feedback.stop()
        #expect(f.device.writes == [0])
    }

    @Test func failedRampAndUnavailableDeviceRetainOnlyLastSuccessfulWrite() async {
        let f = Fixture()
        f.settings.mode = .dim
        f.device.quantize = true
        f.onTick = { [device = f.device] in device.writable = false }
        let feedback = f.make()
        feedback.start()
        await feedback.ramp?.value
        #expect(f.device.level < 0.75)
        f.device.readable = false
        f.device.writable = true
        feedback.stop()
        #expect(f.device.level < 0.75)
        f.device.readable = true
        feedback.stop()
        #expect(f.device.level == 0.75)
    }
}
