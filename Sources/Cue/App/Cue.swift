import AVFoundation
import CueCore
import SwiftUI

@main
struct Cue: App {
    @NSApplicationDelegateAdaptor(AppPresence.self) private var presence
    @Environment(\.openSettings) private var openSettings
    @State private var setup = Setup()
    @State private var selection: AudioFileSelection?

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { presence.placement.inMenuBar },
            set: {
                if presence.placement.inMenuBar != $0 {
                    presence.placement.inMenuBar = $0
                }
            }
        )) {
            CueMenu(setup: setup, selection: $selection)
            Divider()
            UpdateButton(updates: setup.updates)
            SettingsLink().keyboardShortcut(",")
            Button("Quit Cue") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
        } label: {
            if let symbol = setup.dictation.statusSymbol {
                Image(systemName: symbol).accessibilityLabel("Cue")
            } else {
                IdleMenuIcon(updates: setup.updates)
            }
        }

        Window("Transcript", id: "transcript") {
            ZStack {
                if let selection {
                    FileTranscript(file: selection.url, job: selection.job)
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
        .defaultSize(width: 540, height: 360)
        .commandsRemoved()
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView(setup: setup, presence: presence)
                .onAppear {
                    presence.show(.settings)
                    Task { @MainActor in NSApp.activate() }
                }
                .onDisappear { presence.close(.settings) }
        }
        .windowResizability(.contentSize)
        .onChange(of: presence.placement, initial: true) {
            guard presence.reopen == nil else { return }
            presence.reopen = { [openSettings] in openSettings() }
            presence.prepareToQuit = setup.terminate
            setup.updates.start(dictation: setup.dictation)
            let defaults = UserDefaults.standard
            let offerSetup = setup.status.shouldOfferSetup(hasLaunched: defaults.bool(forKey: "hasLaunched"))
            defaults.set(true, forKey: "hasLaunched")
            if offerSetup {
                Task { @MainActor in
                    setup.page = .dictation
                    openSettings()
                }
            }
        }
        .commands {
            CommandMenu("Dictation") {
                CueMenu(setup: setup, selection: $selection, appMenu: true)
            }
        }
    }
}

private struct IdleMenuIcon: View {
    @ObservedObject var updates: Updates

    var body: some View {
        let available = updates.availableVersion != nil
        Image(nsImage: available ? CueAppIcon.menuBarWithUpdate : CueAppIcon.menuBar)
            .accessibilityLabel(available ? "Cue, update available" : "Cue")
    }
}

struct UpdateButton: View {
    @ObservedObject var updates: Updates

    var body: some View {
        if updates.enabled {
            Button(updates.availableVersion == nil ? "Check for Updates…" : "View Update…", action: updates.check)
                .disabled(!updates.canCheck)
        } else {
            Button("View Releases…") {
                NSWorkspace.shared.open(URL(string: "https://github.com/nijaru/cue/releases")!)
            }
        }
    }
}

private struct CueMenu: View {
    let setup: Setup
    @Binding var selection: AudioFileSelection?
    var appMenu = false
    @Environment(\.openSettings) private var openSettings
    @AppStorage("microphoneUID") private var microphoneUID = ""
    @AppStorage("automaticInsertion") private var automaticInsertion = true

    private var installedModels: [SpeechModel] {
        setup.installedModels
    }

    private var activeMicrophoneName: String {
        guard !microphoneUID.isEmpty else { return "Automatic" }
        return setup.microphones.first { $0.uniqueID == microphoneUID }?.localizedName ?? "Unavailable"
    }

    private var startLabel: String {
        if setup.status.shortcutActive, let label = setup.binding?.label {
            return "Start Dictation (\(label))"
        }
        return "Start Dictation"
    }

    var body: some View {
        let dictation = setup.dictation
        switch dictation.session.phase {
        case .idle:
            if setup.status.canRecord {
                Button(startLabel) { dictation.send(.toggle) }
            } else {
                Button("Set Up Dictation…") {
                    setup.page = .dictation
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

        if !appMenu {
            Divider()
            Menu("Model: \(setup.status.model.name)") {
                ForEach(installedModels, id: \.rawValue) { model in
                    Button {
                        setup.selectModel(model)
                    } label: {
                        if model == setup.status.model {
                            Label(model.name, systemImage: "checkmark")
                        } else {
                            Text(model.name)
                        }
                    }
                    .disabled(model == setup.status.model || setup.modelOperation.task != nil
                              || dictation.session.phase != .idle)
                }
                if !installedModels.isEmpty { Divider() }
                Button("Manage Models…") {
                    setup.page = .models
                    openSettings()
                    NSApp.activate()
                }
            }
            if setup.status.microphone && (setup.microphones.count > 1 || !microphoneUID.isEmpty) {
                let devices = setup.microphones
                Menu("Microphone: \(activeMicrophoneName)") {
                    Button {
                        microphoneUID = ""
                    } label: {
                        if microphoneUID.isEmpty {
                            Label("Automatic", systemImage: "checkmark")
                        } else {
                            Text("Automatic")
                        }
                    }
                    if !devices.isEmpty { Divider() }
                    ForEach(devices, id: \.uniqueID) { device in
                        Button {
                            microphoneUID = device.uniqueID
                        } label: {
                            if microphoneUID == device.uniqueID {
                                Label(device.localizedName, systemImage: "checkmark")
                            } else {
                                Text(device.localizedName)
                            }
                        }
                    }
                }
            }
            if setup.status.accessibility {
                Toggle("Insert at Cursor", isOn: $automaticInsertion)
                    .disabled(dictation.session.phase != .idle)
                    .onChange(of: automaticInsertion) { setup.refresh() }
            }
        }
    }
}

enum Activation: String, CaseIterable {
    case tap = "Tap"
    case hold = "Hold"
    case both = "Both"

    // Raw values are persisted in user defaults.
    var title: String {
        switch self {
        case .tap: "Toggle"
        case .hold: "Push-to-Talk"
        case .both: "Both"
        }
    }

    var allowsTap: Bool { self != .hold }
}
