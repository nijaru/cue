import SwiftUI

@main
struct Cue: App {
    @StateObject private var monitor = ShortcutMonitor()
    @State private var selection: AudioFileSelection?

    var body: some Scene {
        MenuBarExtra("Cue", systemImage: monitor.session.recording ? "stop.circle.fill" : "waveform") {
            FileTranscriptionButton(selection: $selection)
            Divider()
            Button(monitor.enabled ? "Disable Shortcut" : "Enable Shortcut") { monitor.toggle() }
            if monitor.unavailable {
                Text("Allow Input Monitoring for Cue, then reopen it.")
            }
            Divider()
            SettingsLink()
                .keyboardShortcut(",")
            Divider()
            Button("Quit Cue") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        Window("Transcript", id: "transcript") {
            ZStack {
                if let selection {
                    FileTranscript(file: selection.url)
                        .id(selection.id)
                }
            }
            .onDisappear { selection = nil }
        }
        .defaultSize(width: 520, height: 340)
        .commandsRemoved()
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        Settings {
            ShortcutSettings(monitor: monitor)
        }
    }
}

enum Activation: String, CaseIterable {
    case tap = "Tap"
    case hold = "Hold"
    case both = "Both"

    var allowsTap: Bool { self != .hold }
}

struct ShortcutSettings: View {
    let monitor: ShortcutMonitor
    @AppStorage("activation") private var activation = Activation.tap
    @AppStorage("doubleTap") private var doubleTap = true

    var body: some View {
        Form {
            LabeledContent("Shortcut", value: "Right ⌘")
            Picker("Activation", selection: $activation) {
                ForEach(Activation.allCases, id: \.self) { mode in
                    Text(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)
            if activation.allowsTap {
                Toggle("Double-tap", isOn: $doubleTap)
            }
        }
        .onChange(of: activation) { monitor.reset() }
        .onChange(of: doubleTap) { monitor.reset() }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
    }
}
