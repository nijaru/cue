import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import Cue

/// Feed decoded events directly. Never install a system tap or read keyboard state.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ShortcutMonitorTests {
    private let live: LiveDictation
    private let monitor: ShortcutMonitor
    private let started = AsyncStream<Void>.makeStream()
    private final class Key { var down = true }
    private let key = Key()

    init() {
        let ready = started.continuation
        live = LiveDictation(insertion: TextInsertion { nil }, record: { take in
            await take.ready()
            ready.yield()
            for try await _ in take.end.stream {}
            return [0.2]
        }, recognize: { _ in "finished" })
        live.reset(shortcut: Shortcut(activation: .hold))
        monitor = ShortcutMonitor(dictation: live, runLoop: nil, isDown: { [key] in key.down && $0 == .standard })
    }

    @Test func sleepResetDiscardsTheTakeAndAllowsANewRecording() async {
        var events = started.stream.makeAsyncIterator()
        live.send(.toggle)
        _ = await events.next()
        let interrupted = live.work
        monitor.reset() // Same handler as sleep and session deactivation.
        await interrupted?.value
        #expect(live.session.phase == .idle)
        #expect(live.last == nil)
        live.send(.toggle)
        _ = await events.next()
        #expect(live.session.recording)
        live.send(.cancel)
    }

    @Test func combinationOwnsRepeatsAndReleaseWithoutLosingHoldEnd() throws {
        let binding = try #require(ShortcutBinding.combination(key: kVK_Space, flags: [.maskAlternate, .maskShift], characters: " "))
        let monitor = ShortcutMonitor(dictation: live, binding: binding, runLoop: nil)
        #expect(monitor.receive(.keyDown, code: kVK_Space, flags: [.maskAlternate, .maskShift], at: 0))
        #expect(live.session.expectsDown)
        #expect(monitor.receive(.keyDown, code: kVK_Space, flags: [], at: 0.1, repeated: true))
        #expect(monitor.receive(.keyUp, code: kVK_Space, flags: [], at: 0.2))
        #expect(!live.session.expectsDown)
        #expect(!monitor.receive(.keyDown, code: kVK_Space, flags: [], at: 0.3))
    }

    @Test func escapeOwnsOnlyItsPress() {
        #expect(!monitor.receive(.keyDown, code: kVK_Escape, flags: [], at: 0))
        live.send(.toggle)
        #expect(!monitor.receive(.keyDown, code: kVK_Escape, flags: .maskShift, at: 1))
        #expect(!monitor.receive(.keyDown, code: kVK_Escape, flags: [], at: 2, filtering: false))
        #expect(live.session.recording)
        #expect(monitor.receive(.keyDown, code: kVK_Escape, flags: [], at: 3))
        #expect(live.session.phase == .idle)
        #expect(monitor.receive(.keyDown, code: kVK_Escape, flags: [], at: 4, repeated: true))
        #expect(monitor.receive(.keyUp, code: kVK_Escape, flags: .maskCommand, at: 5))
        #expect(!monitor.receive(.keyUp, code: kVK_Escape, flags: [], at: 6))
    }

    @Test func returnFinishesOnceAndNeverSubmits() async {
        live.send(.toggle)
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        #expect(!monitor.receive(.keyDown, code: kVK_Return, flags: .maskShift, at: 1))
        #expect(!monitor.receive(.keyDown, code: kVK_Return, flags: [], at: 2, repeated: true))
        #expect(live.session.recording)
        #expect(monitor.receive(.keyDown, code: kVK_Return, flags: [], at: 3))
        await live.work?.value
        #expect(live.last == "finished")
        #expect(monitor.receive(.keyDown, code: kVK_Return, flags: [], at: 4, repeated: true))
        #expect(monitor.receive(.keyUp, code: kVK_Return, flags: [], at: 5))
        #expect(!monitor.receive(.keyDown, code: kVK_Return, flags: [], at: 6))
    }

    @Test func escapeCancelsProcessingAfterKeypadEnter() async {
        live.send(.toggle)
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        #expect(monitor.receive(.keyDown, code: kVK_ANSI_KeypadEnter, flags: .maskNumericPad, at: 1))
        #expect(!live.session.recording)
        #expect(monitor.receive(.keyDown, code: kVK_Escape, flags: [], at: 2))
        #expect(live.session.phase == .idle)
        #expect(live.last == nil)
    }

    private func press() {
        monitor.receive(.flagsChanged, code: kVK_RightCommand, flags: .maskCommand, at: 0)
        monitor.checkPress(at: 0.24)
        #expect(!live.session.recording)
    }

    @Test func pointerBeforeThresholdInvalidatesGesture() {
        press()
        monitor.receive(.leftMouseDown, code: 0, flags: .maskCommand, at: 0.245)
        monitor.checkPress(at: 0.3)
        #expect(!live.session.expectsDown)
        #expect(live.work == nil)
    }

    @Test func stopWhileHeldSurvivesPointerAndLateRelease() async throws {
        press()
        monitor.checkPress(at: 0.25)
        try #require(live.session.recording)
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        guard case .recording(let id) = live.session.phase else { Issue.record("Not recording"); return }
        monitor.receive(.scrollWheel, code: 0, flags: .maskCommand, at: 0.4)
        monitor.receive(.leftMouseDown, code: 0, flags: .maskCommand, at: 0.5)
        live.stop(id)
        key.down = false
        monitor.checkPress(at: 0.6)
        monitor.checkPress(at: 0.8)
        monitor.receive(.flagsChanged, code: kVK_RightCommand, flags: [], at: 1)
        #expect(live.session.phase == .processing(id))
        await live.work?.value
        #expect(live.last == "finished")
    }

    @Test func missingReleaseDiscardsButTransientMissDoesNot() {
        press()
        monitor.checkPress(at: 0.25)
        key.down = false
        monitor.checkPress(at: 0.4)
        monitor.checkPress(at: 0.45)
        #expect(live.session.recording)
        key.down = true
        monitor.checkPress(at: 0.46)
        key.down = false
        monitor.checkPress(at: 0.6)
        #expect(live.session.recording)
        monitor.checkPress(at: 0.71)
        #expect(live.session.phase == .idle)
        #expect(live.work == nil)
    }

    @Test func releaseDuringStartupCancelsWithoutOpeningInput() {
        press()
        monitor.checkPress(at: 0.25)
        let work = live.work
        monitor.receive(.flagsChanged, code: kVK_RightCommand, flags: [], at: 0.3)
        #expect(work?.isCancelled == true)
        #expect(live.session.phase == .idle)
        #expect(live.message != nil)
    }
}
