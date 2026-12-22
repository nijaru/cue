import AppKit
import Carbon.HIToolbox

@MainActor
final class ShortcutMonitor: NSObject {
    private let dictation: LiveDictation
    private var binding: ShortcutBinding?
    private(set) var filtering = false
    private var claimed = Set<Int>()
    var enabled: Bool {
        guard let tap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }
    private var tap: CFMachPort?
    private var timer: Timer?
    private var missingSince: Double?
    private let runLoop: RunLoop?
    private let isDown: (ShortcutBinding) -> Bool

    init(dictation: LiveDictation, binding: ShortcutBinding? = .standard, runLoop: RunLoop? = .main,
         isDown: @escaping (ShortcutBinding) -> Bool = { binding in
        binding.modifierIsDown(CGEventSource.flagsState(.combinedSessionState),
                               hardware: CGEventSource.flagsState(.hidSystemState))
            ?? CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(binding.key))
    }) {
        self.dictation = dictation
        self.binding = binding
        self.runLoop = runLoop
        self.isDown = isDown
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(interruptInsertion),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(reset), name: name, object: nil)
        }
    }

    @objc private func interruptInsertion() { dictation.interruptInsertion() }

    @objc func reset() {
        binding = ShortcutBinding.saved
        let defaults = UserDefaults.standard
        dictation.reset(shortcut: Shortcut(
            activation: defaults.string(forKey: "activation").flatMap(Activation.init) ?? .tap,
            doubleTap: defaults.object(forKey: "doubleTap") as? Bool ?? true
        ))
        stopWatching()
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        missingSince = nil
    }

    func setEnabled(_ requested: Bool, filtering: Bool = false) {
        if requested && enabled && self.filtering == filtering { return }
        if let tap {
            if !requested { reset() }
            CFMachPortInvalidate(tap)
            self.tap = nil
            claimed.removeAll()
        }
        guard requested, dictation.session.phase == .idle else { return }
        reset()
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown,
                                    .otherMouseDown, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        self.filtering = filtering
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                  options: filtering ? .defaultTap : .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
                      let consume = MainActor.assumeIsolated {
                          Unmanaged<ShortcutMonitor>.fromOpaque(context!).takeUnretainedValue()
                              .handle(type, event)
                      }
                      return consume ? nil : Unmanaged.passUnretained(event)
                  }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            if filtering && binding != nil && CGPreflightListenEventAccess() {
                setEnabled(true)
            }
            return
        }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // Cue's own Command-V must not trigger a binding or interrupt spacing.
        if event.getIntegerValueField(.eventSourceUserData) == PasteShortcut.tag { return false }
        return receive(type, code: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                       flags: event.flags, at: ProcessInfo.processInfo.systemUptime,
                       filtering: filtering, repeated: type == .keyDown &&
                           event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
    }

    // A claimed press belongs to Cue through release, even after the take ends.
    @discardableResult
    func receive(_ type: CGEventType, code: Int, flags: CGEventFlags, at time: Double,
                 filtering: Bool = true, repeated: Bool = false) -> Bool {
        let consumedRelease = type == .keyUp && claimed.remove(code) != nil
        // A shortcut release must still reach the gesture state machine.
        if type == .keyDown {
            if repeated { return claimed.contains(code) }
            claimed.remove(code)
            if filtering, flags.intersection(ShortcutBinding.mask.union(.maskSecondaryFn)).isEmpty {
                let session = dictation.session
                if code == kVK_Escape && session.phase != .idle {
                    claimed.insert(code)
                    send(.cancel, at: time)
                    return true
                }
                if (code == kVK_Return || code == kVK_ANSI_KeypadEnter) && session.recording {
                    claimed.insert(code)
                    send(.toggle, at: time)
                    return true
                }
            }
        }
        guard let input = binding?.input(type: type, code: code, flags: flags,
                                         pressed: dictation.session.expectsDown) else { return consumedRelease }
        if (type == .keyDown && input != .down) || (input == .pointer && type != .scrollWheel) {
            interruptInsertion()
        }
        let consume = filtering && type == .keyDown && input == .down
        if consume { claimed.insert(code) }
        send(input, at: time)
        return consume || consumedRelease
    }

    private func send(_ input: Shortcut.Input, at time: Double) {
        dictation.send(input, at: time)
        if !dictation.session.expectsDown {
            stopWatching()
        } else if timer == nil, let runLoop {
            let timer = Timer(timeInterval: 0.025, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                MainActor.assumeIsolated {
                    self.checkPress(at: ProcessInfo.processInfo.systemUptime)
                }
            }
            runLoop.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func checkPress(at time: Double) {
        // A panel or menu action can finish the gesture outside this monitor.
        guard let binding, dictation.session.expectsDown else { stopWatching(); return }
        if isDown(binding) {
            missingSince = nil
            send(.tick, at: time)
        } else if let missingSince {
            // Allow a queued flagsChanged/keyUp to finalize normally.
            if time - missingSince >= 0.1 { send(.cancel, at: time) }
        } else {
            missingSince = time
        }
    }
}
