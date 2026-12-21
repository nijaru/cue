@preconcurrency import ApplicationServices
import AVFoundation
import SwiftUI

@main
struct Cue: App {
    @StateObject private var monitor: ShortcutMonitor
    private let dictation: LiveDictation

    init() {
        let dictation = LiveDictation(insertion: TextInsertion(focused: TextInsertion.systemFocus))
        self.dictation = dictation
        _monitor = StateObject(wrappedValue: ShortcutMonitor(dictation: dictation))
    }
    @State private var selection: AudioFileSelection?

    var body: some Scene {
        MenuBarExtra("Cue", systemImage: dictation.symbol) {
            DictationMenu(dictation: dictation)
            Divider()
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

private struct DictationMenu: View {
    let dictation: LiveDictation
    @State private var authorization = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        Group {
            switch dictation.session.phase {
            case .idle:
                if Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") == nil {
                    Text("Launch Cue.app for microphone access.")
                } else if authorization == .notDetermined {
                    Button("Allow Microphone…") {
                        Task {
                            _ = await AVCaptureDevice.requestAccess(for: .audio)
                            authorization = AVCaptureDevice.authorizationStatus(for: .audio)
                        }
                    }
                } else {
                    Button("Start Dictation") { dictation.send(.toggle) }
                }
                if !AXIsProcessTrusted() {
                    Button("Enable Text Insertion…") {
                        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
                    }
                }
                if let message = dictation.message { Text(message) }
            case .recording:
                Button("Stop Dictation") { dictation.send(.toggle) }
                Button("Discard") { dictation.send(.cancel) }
            case .processing:
                Button("Cancel Transcription") { dictation.send(.cancel) }
            }
        }
        Button("Copy Last") {
            guard let text = dictation.last else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        .disabled(dictation.last == nil)
        Button("Paste Last") { dictation.pasteLast() }
            .disabled(dictation.last == nil || dictation.session.phase != .idle)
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
