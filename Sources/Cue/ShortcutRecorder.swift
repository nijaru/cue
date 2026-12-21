import Carbon.HIToolbox
import SwiftUI

/// Listen only inside Cue, only while the field is active. Pause the global
/// shortcut so recording a replacement can never start a take.
struct ShortcutRecorder: View {
    @ObservedObject var setup: Setup
    @State private var listener: Any?
    @State private var pending: ShortcutBinding?
    @State private var invalid = false

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button(listener == nil ? setup.binding?.label ?? "Record Shortcut" : "Press keys…") {
                    if listener == nil { begin() } else { end() }
                }
                .monospacedDigit()
                .help("Press a modifier by itself, a function key, or a key combination.")
                if listener == nil && setup.binding != nil {
                    Button("Clear shortcut", systemImage: "xmark.circle.fill") { setup.binding = nil }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
        } label: {
            Text("Dictation shortcut")
            if invalid { Text("Use a modifier, function key or key combination.") }
            else if listener != nil { Text("Esc to cancel") }
        }
        .disabled(setup.dictation.session.phase != .idle)
        .onDisappear { end() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in end() }
    }

    private func begin() {
        setup.editingShortcut = true
        listener = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown]) { event in
            if event.type == .leftMouseDown {
                MainActor.assumeIsolated { end() }
                return event
            }
            MainActor.assumeIsolated {
                let key = Int(event.keyCode)
                let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                if event.type == .flagsChanged {
                    // Wait for release so a modifier can still become part of a chord.
                    if flags.intersection(ShortcutBinding.mask).isEmpty {
                        if let pending, pending.key == key { save(pending) }
                    } else {
                        pending = flags.intersection(ShortcutBinding.mask).rawValue.nonzeroBitCount == 1
                            ? ShortcutBinding.modifier(key) : nil
                    }
                } else if key == kVK_Escape {
                    end()
                } else if key == kVK_Delete && flags.intersection(ShortcutBinding.mask).isEmpty {
                    save(nil)
                } else if let binding = ShortcutBinding.combination(key: key, flags: flags,
                                                                      characters: event.charactersIgnoringModifiers) {
                    save(binding)
                } else {
                    pending = nil
                    invalid = true
                }
            }
            return nil
        }
    }

    private func save(_ binding: ShortcutBinding?) {
        setup.binding = binding
        end()
    }

    private func end() {
        guard let listener else { return }
        NSEvent.removeMonitor(listener)
        self.listener = nil
        pending = nil
        invalid = false
        setup.editingShortcut = false
    }
}
