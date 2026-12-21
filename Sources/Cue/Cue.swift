import SwiftUI

@main
struct Cue: App {
    @StateObject private var setup = Setup()
    @State private var selection: AudioFileSelection?

    var body: some Scene {
        MenuBarExtra("Cue", systemImage: setup.dictation.symbol) {
            CueMenu(setup: setup, selection: $selection)
        }
        Window("Transcript", id: "transcript") {
            ZStack {
                if let selection {
                    FileTranscript(file: selection.url)
                        .id(selection.id)
                }
            }
            .onDisappear {
                selection = nil
                setup.refresh()
            }
        }
        .defaultSize(width: 520, height: 340)
        .commandsRemoved()
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        Settings {
            SetupSettings(setup: setup)
        }
    }
}

private struct CueMenu: View {
    @ObservedObject var setup: Setup
    @Binding var selection: AudioFileSelection?
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let dictation = setup.dictation
        switch dictation.session.phase {
        case .idle:
            if setup.status.needsSetup {
                Button("Finish Setup…", systemImage: "exclamationmark.triangle") { showSettings() }
            }
            if setup.status.canRecord {
                Button("Start Dictation") { dictation.send(.toggle) }
            }
            if let message = dictation.message { Text(message) }
        case .recording:
            Button("Stop Dictation") { dictation.send(.toggle) }
            Button("Discard") { dictation.send(.cancel) }
        case .processing:
            Button("Cancel Transcription") { dictation.send(.cancel) }
        }
        FileTranscriptionButton(selection: $selection)
        if let last = dictation.last {
            Divider()
            Button("Copy Last") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(last, forType: .string)
            }
            Button("Paste Last") { dictation.pasteLast() }
                .disabled(!setup.status.accessibility || dictation.session.phase != .idle)
        }
        Divider()
        Button("Settings…") { showSettings() }.keyboardShortcut(",")
        Button("Quit Cue") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }

    private func showSettings() {
        NSApp.activate()
        openSettings()
    }
}

enum Activation: String, CaseIterable {
    case tap = "Tap"
    case hold = "Hold"
    case both = "Both"

    var allowsTap: Bool { self != .hold }
}
