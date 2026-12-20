import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

extension Shortcut.Input {
    static func modifier(key: Int, flags: CGEventFlags) -> Self {
        guard key == kVK_RightCommand,
              flags.rawValue & UInt64(NX_DEVICELCMDKEYMASK) == 0,
              flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty
        else { return .chord }
        let right = flags.rawValue & UInt64(NX_DEVICERCMDKEYMASK) != 0
        guard right == flags.contains(.maskCommand) else { return .chord }
        return right ? .down : .up
    }
}

@MainActor
final class ShortcutMonitor: NSObject, ObservableObject {
    let session = DictationSession()
    @Published private(set) var enabled = false
    @Published private(set) var unavailable = false
    private var tap: CFMachPort?
    private var timer: Timer?
    private var missingRelease = false

    override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(reset), name: name, object: nil)
        }
    }

    @objc func reset() {
        let defaults = UserDefaults.standard
        session.reset(shortcut: Shortcut(
            activation: defaults.string(forKey: "activation").flatMap(Activation.init) ?? .tap,
            doubleTap: defaults.object(forKey: "doubleTap") as? Bool ?? true
        ))
        timer?.invalidate()
        timer = nil
    }

    func toggle() {
        reset()
        if let tap {
            CFMachPortInvalidate(tap)
            self.tap = nil
            enabled = false
            return
        }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown,
                                    .otherMouseDown, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard CGPreflightListenEventAccess() || CGRequestListenEventAccess(),
              let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                  options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
                      MainActor.assumeIsolated {
                          Unmanaged<ShortcutMonitor>.fromOpaque(context!).takeUnretainedValue()
                              .handle(type, event)
                      }
                      return Unmanaged.passUnretained(event)
                  }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { unavailable = true; return }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        unavailable = false
        enabled = true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        let input: Shortcut.Input
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        case .flagsChanged:
            input = .modifier(key: Int(event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags)
        case .keyDown:
            input = event.getIntegerValueField(.keyboardEventKeycode) == kVK_Escape ? .cancel : .chord
        default: input = .chord
        }
        send(input, at: Double(event.timestamp) / 1e9)
    }

    private func send(_ input: Shortcut.Input, at time: Double) {
        if let take = session.receive(input, at: time) {
            // The indicator prototype has no audio to process yet.
            session.finish(take) {}
        }
        if !session.expectsDown {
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
        let down = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_RightCommand))
        // Give an already queued release one run-loop interval to arrive.
        if down || missingRelease {
            send(down ? .tick : .cancel, at: ProcessInfo.processInfo.systemUptime)
        }
        missingRelease = !down
    }
}
