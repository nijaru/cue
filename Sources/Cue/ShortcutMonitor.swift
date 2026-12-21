import AppKit
import Carbon.HIToolbox

@MainActor
final class ShortcutMonitor: NSObject {
    private let dictation: LiveDictation
    private var binding = ShortcutBinding.standard
    var enabled: Bool { tap != nil }
    private var tap: CFMachPort?
    private var timer: Timer?
    private var missingRelease = false

    init(dictation: LiveDictation) {
        self.dictation = dictation
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(reset), name: name, object: nil)
        }
    }

    @objc func reset() {
        binding = ShortcutBinding.saved ?? .standard
        let defaults = UserDefaults.standard
        dictation.reset(shortcut: Shortcut(
            activation: defaults.string(forKey: "activation").flatMap(Activation.init) ?? .tap,
            doubleTap: defaults.object(forKey: "doubleTap") as? Bool ?? true
        ))
        timer?.invalidate()
        timer = nil
    }

    func setEnabled(_ requested: Bool) {
        guard requested != enabled else { return }
        if let tap {
            reset()
            CFMachPortInvalidate(tap)
            self.tap = nil
            return
        }
        guard dictation.session.phase == .idle else { return }
        reset()
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown,
                                    .otherMouseDown, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                  options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
                      MainActor.assumeIsolated {
                          Unmanaged<ShortcutMonitor>.fromOpaque(context!).takeUnretainedValue()
                              .handle(type, event)
                      }
                      return Unmanaged.passUnretained(event)
                  }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        guard let input = binding.input(type: type, code: key, flags: event.flags,
                                        pressed: dictation.session.expectsDown) else { return }
        send(input, at: ProcessInfo.processInfo.systemUptime)
    }

    private func send(_ input: Shortcut.Input, at time: Double) {
        dictation.send(input, at: time)
        if !dictation.session.expectsDown {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            missingRelease = false
            let timer = Timer(timeInterval: 0.025, target: self, selector: #selector(checkPress),
                              userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    @objc private func checkPress() {
        let down = binding.modifierIsDown(CGEventSource.flagsState(.combinedSessionState))
            ?? CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(binding.key))
        // Give an already queued release one run-loop interval to arrive.
        if down || missingRelease {
            send(down ? .tick : .cancel, at: ProcessInfo.processInfo.systemUptime)
        }
        missingRelease = !down
    }
}
