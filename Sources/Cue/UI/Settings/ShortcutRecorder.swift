import Carbon.HIToolbox
import SwiftUI

/// Listen only inside Cue, only while the field is active. Pause the global
/// shortcut so recording a replacement can never start a take.
struct ShortcutRecorder: View {
    @Bindable var setup: Setup
    @State private var listener: Any?
    @State private var pending: ShortcutBinding?
    @State private var invalid = false
    @State private var hovering = false

    private var recording: Bool { listener != nil }
    private var disabled: Bool { setup.dictation.session.phase != .idle }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button {
                    if recording { end() } else { begin() }
                } label: {
                    HStack(spacing: 6) {
                        if recording {
                            Circle()
                                .fill(CueColor.cueRed)
                                .frame(width: 6, height: 6)
                        }
                        Text(recording ? "Press keys…" : setup.binding?.label ?? "Record Shortcut")
                            .font(.system(.callout, design: setup.binding != nil && !recording ? .rounded : .default, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(recording ? .primary : (setup.binding == nil ? .secondary : .primary))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .frame(minWidth: 96)
                    .background(keycapBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(keycapBorder, lineWidth: recording ? 1.5 : 0.75)
                    )
                    .shadow(color: .black.opacity(recording ? 0 : 0.08), radius: 1, y: 1)
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help("Press a modifier by itself, a function key, or a key combination.")

                if !recording && setup.binding != nil {
                    Button("Clear shortcut", systemImage: "xmark.circle.fill") {
                        setup.binding = nil
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear shortcut")
                }
            }
        } label: {
            Text("Shortcut")
            if invalid {
                Text("Use a modifier, function key or key combination.")
            } else if recording {
                Text("Esc to cancel")
            }
        }
        .disabled(disabled)
        .onDisappear { end() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in end() }
    }

    private var keycapBackground: Color {
        if recording { return Color.accentColor.opacity(0.12) }
        if hovering && !disabled { return Color.primary.opacity(0.08) }
        return Color.primary.opacity(0.05)
    }

    private var keycapBorder: Color {
        if recording { return Color.accentColor.opacity(0.8) }
        if hovering && !disabled { return Color.primary.opacity(0.24) }
        return Color.primary.opacity(0.15)
    }

    private func begin() {
        setup.editingShortcut = true
        listener = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown]) { event in
            if event.type == .leftMouseDown {
                MainActor.assumeIsolated { end() }
                return nil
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
                } else if let binding = ShortcutBinding.combination(
                    key: key,
                    flags: flags,
                    characters: event.charactersIgnoringModifiers
                ) {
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
