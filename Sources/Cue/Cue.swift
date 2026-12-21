import SwiftUI

@main
struct Cue: App {
    @NSApplicationDelegateAdaptor(AppPresence.self) private var presence
    @Environment(\.openSettings) private var openSettings
    @StateObject private var setup = Setup()
    @State private var selection: AudioFileSelection?

    var body: some Scene {
        MenuBarExtra("Cue", systemImage: setup.dictation.symbol, isInserted: Binding(
            get: { presence.placement.inMenuBar }, set: { presence.placement.inMenuBar = $0 }
        )) {
            CueMenu(setup: setup, selection: $selection)
            Divider()
            SettingsLink().keyboardShortcut(",")
            Button("Quit Cue") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
        }
        Window("Transcript", id: "transcript") {
            ZStack {
                if let selection {
                    FileTranscript(file: selection.url)
                        .id(selection.id)
                }
            }
            .onAppear { presence.show(.transcript) }
            .onDisappear {
                presence.close(.transcript)
                selection = nil
                setup.refresh()
            }
        }
        .defaultSize(width: 520, height: 340)
        .commandsRemoved()
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        Settings {
            SetupSettings(setup: setup, presence: presence)
                .onAppear {
                    presence.show(.settings)
                    NSApp.activate()
                }
                .onDisappear { presence.close(.settings) }
        }
        .windowResizability(.contentSize)
        .onChange(of: presence.placement, initial: true) {
            presence.reopen = { [openSettings] in openSettings() }
        }
        .commands {
            CommandMenu("Dictation") {
                CueMenu(setup: setup, selection: $selection, appMenu: true)
            }
        }
    }
}

private struct CueMenu: View {
    @ObservedObject var setup: Setup
    @Binding var selection: AudioFileSelection?
    var appMenu = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let dictation = setup.dictation
        switch dictation.session.phase {
        case .idle:
            if setup.status.canRecord {
                Button("Start Dictation") { dictation.send(.toggle) }
            } else {
                Button("Set Up Dictation…") {
                    setup.page = setup.status.microphone ? .models : .dictation
                    openSettings()
                    NSApp.activate()
                }
            }
            if let message = dictation.message { Text(message) }
        case .recording(let id):
            if dictation.ready {
                Button("Stop Dictation") { dictation.stop(id) }
            } else {
                Text("Starting…")
            }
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
            if !appMenu {
                Button("Paste Last") { dictation.pasteLast() }
                    .disabled(!setup.status.accessibility || dictation.session.phase != .idle)
            }
        }
    }
}

enum Activation: String, CaseIterable {
    case tap = "Tap"
    case hold = "Hold"
    case both = "Both"

    var allowsTap: Bool { self != .hold }
}
