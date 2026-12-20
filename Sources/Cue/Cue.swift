import SwiftUI

@main
struct Cue: App {
    var body: some Scene {
        MenuBarExtra("Cue", systemImage: "waveform") {
            SettingsLink()
                .keyboardShortcut(",")
            Divider()
            Button("Quit Cue") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        Settings {
            ShortcutSettings()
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
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
    }
}
