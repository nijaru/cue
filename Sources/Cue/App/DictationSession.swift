import Foundation

/// Gesture recognition ends on release. A take remains cancellable until delivery.
@MainActor
@Observable
final class DictationSession {
    enum Phase: Equatable {
        case idle, recording(UUID), processing(UUID)
    }

    private(set) var phase = Phase.idle
    @ObservationIgnored private var shortcut = Shortcut()

    var expectsDown: Bool { shortcut.expectsDown }
    var recording: Bool {
        if case .recording = phase { return true }
        return false
    }

    func reset(shortcut: Shortcut) {
        self.shortcut = shortcut
        phase = .idle
    }

    /// Returns the take to finalize, if any. Starting again supersedes pending work.
    func receive(_ input: Shortcut.Input, at time: Double) -> UUID? {
        let action = shortcut.receive(input, at: time)
        if input == .cancel || action == .discard {
            phase = .idle
        } else if action == .start {
            phase = .recording(UUID())
        } else if action == .stop, case .recording(let id) = phase {
            phase = .processing(id)
            return id
        }
        return nil
    }

    /// Consume once, on the main actor, with no suspension before the effect.
    func finish(_ id: UUID, deliver: () -> Void) {
        guard phase == .processing(id) else { return }
        phase = .idle
        deliver()
    }
}
