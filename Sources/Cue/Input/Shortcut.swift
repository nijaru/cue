struct Shortcut {
    enum Input { case down, up, pointer, chord, cancel, tick, toggle }
    enum Action { case start, stop, discard }
    private enum State {
        case idle, waiting(Double), pressed(Double), held, latched, stopping(Double)
    }

    let activation: Activation
    let doubleTap: Bool
    private var state = State.idle
    private var secondTap = false

    init(activation: Activation = .tap, doubleTap: Bool = true) {
        self.activation = activation
        self.doubleTap = doubleTap
    }

    var expectsDown: Bool {
        switch state {
        case .pressed, .held, .stopping: true
        default: false
        }
    }

    // Monotonic seconds. Provisional thresholds for the interaction test.
    mutating func receive(_ input: Input, at time: Double) -> Action? {
        switch input {
        case .toggle:
            switch state {
            case .held, .latched, .stopping:
                state = .idle
                return .stop
            default:
                state = .latched
                return .start
            }
        case .pointer:
            // A click invalidates a pending gesture, but the panel and menu
            // must remain usable once a hold has started.
            if case .held = state { return nil }
            return receive(.chord, at: time)
        case .cancel, .chord:
            let previous = state
            state = .idle
            switch previous {
            case .held: return .discard
            case .latched, .stopping:
                if input == .cancel { return .discard }
                state = .latched
                return nil
            default: return nil
            }
        case .down:
            switch state {
            case .latched: state = .stopping(time)
            case .waiting(let end):
                secondTap = time >= end && time - end <= 0.35
                state = .pressed(time)
            case .idle:
                secondTap = false
                state = .pressed(time)
            default: return receive(.cancel, at: time)
            }
            return nil
        case .tick:
            if case .pressed(let start) = state, activation != .tap, time - start >= 0.25 {
                state = .held
                return .start
            }
            return nil
        case .up:
            switch state {
            case .held:
                state = .idle
                return .stop
            case .stopping(let start):
                guard (0..<0.25).contains(time - start) else { state = .latched; return nil }
                state = .idle
                return .stop
            case .pressed(let start):
                guard activation.allowsTap, (0..<0.25).contains(time - start) else {
                    state = .idle
                    return nil
                }
                if doubleTap && !secondTap { state = .waiting(time); return nil }
                state = .latched
                return .start
            case .waiting: state = .idle
            default: break
            }
            return nil
        }
    }
}
