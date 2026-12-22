import CoreAudio
import Synchronization
import Testing
@testable import Cue

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct LiveDictationTests {
    @Test func meterReflectsOnlyRecentAudio() {
        let take = Recording {}
        #expect(take.waveform.allSatisfy { $0 == 0 })
        take.samples.withLock { $0.append(-0.25) }
        #expect(take.waveform.last == 0.5)
        take.samples.withLock { $0.append(contentsOf: repeatElement(0, count: 640)) }
        #expect(take.waveform[18] == 0.5)
        take.samples.withLock { $0.append(contentsOf: repeatElement(0, count: 19 * 640)) }
        #expect(take.waveform.allSatisfy { $0 == 0 })
    }

    @Test func startSoundOnlyAffectsTheMeter() {
        let take = Recording {}
        take.samples.withLock { $0.append(0.1) }
        take.markStartSound()
        let cue = [Float](repeating: 1, count: 16 * (ReadySound.durationMilliseconds + 40))
        take.samples.withLock { $0.append(contentsOf: cue) }
        #expect(take.waveform.allSatisfy { $0 == 0 })
        take.samples.withLock { $0.append(-0.25) }
        #expect(take.waveform.last == 0.5)
        #expect(take.samples.withLock { $0 } == [0.1] + cue + [-0.25])
    }

    @Test func automaticInputAvoidsHeadsets() {
        let bluetooth = Int32(kAudioDeviceTransportTypeBluetooth)
        let le = Int32(kAudioDeviceTransportTypeBluetoothLE)
        let usb = Int32(kAudioDeviceTransportTypeUSB)
        let builtIn = Int32(kAudioDeviceTransportTypeBuiltIn)
        let devices = [bluetooth, usb, builtIn]
        #expect(Microphone.automaticInput(devices, preferred: 0) == 2)
        #expect(Microphone.automaticInput(devices, preferred: 1) == 1)
        #expect(Microphone.automaticInput([le, usb], preferred: 0) == 1)
        #expect(Microphone.automaticInput([bluetooth, le], preferred: 0) == nil)
    }

    @Test func silenceShowsANeutralNotice() async {
        let started = AsyncStream<Void>.makeStream()
        let live = LiveDictation(insertion: .testing { _ in Issue.record("Inserted silence") }, record: { take in
            await take.ready()
            started.continuation.yield()
            for try await _ in take.end.stream {}
            return [0]
        }, recognize: { _ in "" })
        live.send(.toggle)
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        live.send(.toggle)
        await live.work?.value
        #expect(live.notice == .noSpeech)
        #expect(live.statusSymbol == nil)
        live.clearMessage()
        #expect(live.message == nil)
    }

    @Test(arguments: [true, false])
    func menuAndShortcutShareCapture(automaticInsertion: Bool) async throws {
        let started = AsyncStream<Void>.makeStream()
        var edits: [String] = []
        let insertion = TextInsertion.testing { edits.append($0) }
        let live = LiveDictation(insertion: insertion, record: { take in
            take.samples.withLock { $0 = [0.5] }
            await take.ready()
            started.continuation.yield()
            for try await _ in take.end.stream {}
            return [0.5]
        }, recognize: { samples in
            #expect(samples == [0.5])
            return " hello "
        })
        live.automaticInsertion = automaticInsertion
        live.send(.toggle)
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        #expect(live.ready)
        let lastFrame = live.waveform
        live.send(.down, at: 1)
        live.send(.up, at: 1.1)
        #expect(!live.ready)
        #expect(live.finalWaveform == lastFrame)
        await live.work?.value
        #expect(live.session.phase == .idle)
        #expect(live.last == "hello")

        live.send(.toggle)
        _ = await events.next()
        let recording = try #require(live.work)
        live.send(.cancel)
        await recording.value
        #expect(recording.isCancelled)
        #expect(live.last == "hello")
        #expect(live.message == nil)
        #expect(edits == (automaticInsertion ? ["hello"] : []))
    }

    @Test func stopControlOnlyStopsItsOwnTake() async throws {
        let events = AsyncStream<Void>.makeStream()
        let live = LiveDictation(insertion: .testing(), record: { take in
            await take.ready()
            events.continuation.yield()
            for try await _ in take.end.stream {}
            return [0.1]
        }, recognize: { _ in "finished" })
        var started = events.stream.makeAsyncIterator()
        live.send(.toggle)
        _ = await started.next()
        guard case .recording(let id) = live.session.phase else {
            Issue.record("Missing recording")
            return
        }
        live.stop(id)
        live.stop(id)
        await live.work?.value
        #expect(live.session.phase == .idle)
        #expect(live.last == "finished")
        live.send(.toggle)
        _ = await started.next()
        live.stop(id)
        #expect(live.session.recording)
        live.send(.cancel)
    }

    @Test func cancelWhileRecognizingSuppressesResult() async throws {
        let progress = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let insertion = TextInsertion.testing { _ in Issue.record("Inserted a cancelled transcript") }
        let live = LiveDictation(insertion: insertion, record: { take in
            await take.ready()
            progress.continuation.yield()
            for try await _ in take.end.stream {}
            return [0.1]
        }, recognize: { _ in
            progress.continuation.yield()
            for await _ in release.stream {}
            return "stale"
        })
        var events = progress.stream.makeAsyncIterator()
        live.send(.toggle)
        _ = await events.next()
        live.send(.toggle)
        _ = await events.next()
        let processing = try #require(live.work)
        live.send(.cancel)
        release.continuation.finish()
        await processing.value
        #expect(live.last == nil)
        #expect(live.session.phase == .idle)
    }

    @Test func restartWaitsForCancelledCaptureToClose() async throws {
        let events = AsyncStream<Void>.makeStream()
        let active = Mutex(false)
        let live = LiveDictation(insertion: .testing(), record: { take in
            active.withLock { busy in
                #expect(!busy)
                busy = true
            }
            defer { active.withLock { $0 = false } }
            await take.ready()
            events.continuation.yield()
            for try await _ in take.end.stream {}
            // Model a synchronous stop that doesn't immediately obey cancellation.
            await Task.detached { try? await Task.sleep(for: .milliseconds(40)) }.value
            return [0.25]
        }, recognize: { _ in "done" })
        var iterator = events.stream.makeAsyncIterator()
        live.send(.toggle)
        _ = await iterator.next()
        live.send(.cancel)
        live.send(.toggle)
        live.send(.cancel)
        live.send(.toggle)
        _ = await iterator.next()
        live.send(.toggle)
        await live.work?.value
        #expect(live.last == "done")
        #expect(!active.withLock { $0 })
    }

    @Test func bufferedAudioSurvivesDelayedReadyNotification() async {
        let buffered = AsyncStream<Void>.makeStream()
        let live = LiveDictation(insertion: .testing(), record: { take in
            take.samples.withLock { $0.append(0.5) }
            buffered.continuation.yield()
            for try await _ in take.end.stream {}
            await take.ready()
            return take.samples.withLock { $0 }
        }, recognize: { _ in "heard" })
        live.send(.toggle)
        var iterator = buffered.stream.makeAsyncIterator()
        _ = await iterator.next()
        #expect(!live.ready)
        live.send(.toggle)
        await live.work?.value
        #expect(live.last == "heard")
        #expect(!live.ready)
    }

    @Test func interruptedTakeCanRestart() async {
        let live = LiveDictation(insertion: .testing(), record: { take in
            take.interrupt()
            for try await _ in take.end.stream {}
            return []
        }, recognize: { _ in Issue.record("Recognized interrupted audio"); return "" })
        live.send(.toggle)
        await live.work?.value
        #expect(live.session.phase == .idle)
        #expect(live.message != nil)
        live.send(.toggle)
        #expect(live.session.recording)
        live.send(.cancel)
    }
}
