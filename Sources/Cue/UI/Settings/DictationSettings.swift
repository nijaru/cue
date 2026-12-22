import AVFoundation
import CueCore
import FloatingPermissions
import SwiftUI

extension SpeechModel {
    var dictationLanguage: String? {
        guard let code = UserDefaults.standard.string(forKey: "dictationLanguage"),
              languageCodes.contains(code) else { return nil }
        return code
    }
}

struct DictationSettings: View {
    @AppStorage("dictationLanguage") private var language = "auto"
    @Bindable var setup: Setup
    @State private var guide: FloatingPermissionsController?
    @State private var showingPermissions = false
    @State private var requestedAccessibility = false
    @AppStorage("automaticInsertion") private var automaticInsertion = true
    @AppStorage("activation") private var activation = Activation.tap
    @AppStorage("doubleTap") private var doubleTap = true

    var body: some View {
        Form {
            if !setup.status.modelInstalled {
                modelSetup
            }
            if showingPermissions || setup.status.needsPermissions {
                Section {
                    permissionRow("Microphone", purpose: "Record dictation",
                                  granted: setup.status.microphone,
                                  settings: AVCaptureDevice.authorizationStatus(for: .audio) != .notDetermined,
                                  action: requestMicrophone)
                    permissionRow("Accessibility", purpose: "Use shortcuts, insert text and handle Return and Escape",
                                  granted: setup.status.accessibility, settings: requestedAccessibility) {
                        if requestedAccessibility {
                            openGuide()
                        } else {
                            requestedAccessibility = true
                            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                            _ = AXIsProcessTrustedWithOptions(options)
                            setup.refresh()
                        }
                    }
                } header: {
                    Text("Permissions")
                }
                .onAppear { showingPermissions = true }
            }

            Section("Shortcut") {
                ShortcutRecorder(setup: setup)

                if setup.status.controlsUnavailable && !setup.editingShortcut {
                    Label("Return and Escape go to the active app. Use the waveform controls or reopen Cue.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if setup.status.shouldTryShortcut && !setup.status.shortcutActive {
                    Label("Reopen Cue to activate the shortcut.", systemImage: "arrow.clockwise")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if setup.binding != nil {
                    Picker("Activation", selection: $activation) {
                        ForEach(Activation.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(setup.dictation.session.phase != .idle)

                    if activation.allowsTap {
                        Toggle("Double-tap", isOn: $doubleTap)
                            .disabled(setup.dictation.session.phase != .idle)
                    }
                }
            }

            let codes = setup.status.model.languageCodes
            if !codes.isEmpty {
                Section {
                    Picker("Language", selection: Binding(
                        get: { codes.contains(language) ? language : "auto" },
                        set: { language = $0 }
                    )) {
                        Text("Automatic").tag("auto")
                        ForEach(codes, id: \.self) { code in
                            Text(Locale.current.localizedString(forLanguageCode: code) ?? code).tag(code)
                        }
                    }
                } footer: {
                    Text("Available languages depend on the selected model.")
                }
            }

            CleanupToggle(settings: setup.cleanup)
                .disabled(setup.dictation.session.phase != .idle)

            if setup.status.accessibility {
                Section {
                    Toggle("Insert at Cursor", isOn: $automaticInsertion)
                        .disabled(setup.dictation.session.phase != .idle)
                } footer: {
                    Text("Copies the transcript to the clipboard when off.")
                }
            }

            Section("Recording") {
                if setup.status.microphone {
                    MicrophonePicker(devices: setup.microphones)
                        .help("Automatic avoids Bluetooth microphones to preserve headphone audio quality.")
                    MicrophoneModeRow(recording: setup.dictation.ready)
                }
                FeedbackSettings(recording: setup.dictation.ready)
            }
        }
        .formStyle(.grouped)
        .onChange(of: automaticInsertion) { setup.refresh() }
        .onChange(of: activation) { setup.monitor.reset() }
        .onChange(of: doubleTap) { setup.monitor.reset() }
        .onChange(of: setup.status.accessibility) { _, granted in
            if granted { requestedAccessibility = false }
        }
        .onDisappear {
            guide?.closePanel()
            guide = nil
        }
    }

    private func openGuide() {
        let controller = guide ?? FloatingPermissionsController()
        guide = controller
        controller.authorize(pane: .accessibility)
    }

    private var modelSetup: some View {
        let model = setup.status.model
        let operation = setup.modelOperation
        return Section {
            LabeledContent {
                if operation.pending == model {
                    ProgressView(value: operation.progress)
                        .frame(width: 70)
                    Button("Cancel") { operation.task?.cancel() }
                } else {
                    if !model.imported {
                        Button("Download") { setup.download(model) }
                            .buttonStyle(.borderedProminent)
                            .disabled(operation.task != nil)
                    }
                    Button("Choose Model…") { setup.page = .models }
                }
            } label: {
                Text(model.name)
                Text("\(model.role) · \(model.size)")
            }
            .controlSize(.small)
        } header: {
            Text("Speech Model")
        } footer: {
            if let failure = operation.failure {
                Text(failure).foregroundStyle(.secondary)
            } else {
                Text("Download once to transcribe on this Mac.")
            }
        }
    }

    private func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else { return }
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                setup.refresh()
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    private func permissionRow(_ name: String, purpose: String, granted: Bool, settings: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(purpose)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary, .green)
            } else {
                Button(settings ? "Open Settings…" : "Allow…", action: action)
                    .fixedSize()
                    .accessibilityLabel(settings ? "Open \(name) settings" : "Allow \(name)")
            }
        }
    }
}

private struct MicrophoneModeRow: View {
    let recording: Bool

    var body: some View {
        LabeledContent {
            // Control Center owns the preference. The current input may not honor it.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let preferred = AVCaptureDevice.preferredMicrophoneMode
                let current = recording ? AVCaptureDevice.activeMicrophoneMode : preferred
                VStack(alignment: .trailing) {
                    Text(name(current))
                    if current != preferred {
                        Text("Preferred: \(name(preferred))")
                            .font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
            }
            Button("Control Center…") {
                AVCaptureDevice.showSystemUserInterface(.microphoneModes)
            }
            .disabled(!recording)
        } label: {
            Text("Mic Mode")
        }
        .help("Start recording to choose a mic mode in Control Center. Available modes depend on the microphone.")
    }

    private func name(_ mode: AVCaptureDevice.MicrophoneMode) -> String {
        switch mode {
        case .standard: "Standard"
        case .voiceIsolation: "Voice Isolation"
        case .wideSpectrum: "Wide Spectrum"
        @unknown default: "Unknown"
        }
    }
}

private struct MicrophonePicker: View {
    let devices: [AVCaptureDevice]
    @AppStorage("microphoneUID") private var selection = ""

    var body: some View {
        Picker("Microphone", selection: $selection) {
            Text("Automatic").tag("")
            Divider()
            ForEach(devices, id: \.uniqueID) { device in
                Text(device.localizedName).tag(device.uniqueID)
            }
            if !selection.isEmpty && !devices.contains(where: { $0.uniqueID == selection }) {
                Text("Unavailable").tag(selection)
            }
        }
    }
}

private struct FeedbackSettings: View {
    let recording: Bool
    @AppStorage("recordingOutput") private var mode = RecordingFeedback.Mode.unchanged
    @AppStorage("recordingDimLevel") private var level = 0.2
    @AppStorage("readySoundEnabled") private var startSound = RecordingFeedback.Preferences.saved().startSound

    var body: some View {
        Toggle("Lower volume", isOn: Binding(
            get: { mode != .unchanged },
            set: { mode = $0 ? (level == 0 ? .mute : .dim) : .unchanged }
        ))
        .help("Reduce system volume while recording.")

        LabeledContent("Lower to") {
            HStack(spacing: 8) {
                Button("Mute", systemImage: mode == .mute ? "speaker.slash.fill" : "speaker.slash") {
                    mode = .mute
                    level = 0
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(mode == .mute ? Color.accentColor : .secondary)
                .help("Mute")

                Slider(value: Binding(
                    get: { mode == .mute ? 0 : level },
                    set: {
                        level = ($0 * 10).rounded() / 10
                        mode = level == 0 ? .mute : .dim
                    }
                ), in: 0...1, step: 0.1)
                .frame(maxWidth: 160)
                .accessibilityLabel("Volume while recording")

                Text(mode == .mute || level == 0 ? "Mute" : level.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }
        }
        .disabled(mode == .unchanged)

        Toggle("Start sound", isOn: $startSound)
            .help("Play a sound when the microphone is ready.")
            .onChange(of: startSound) {
                if startSound && !recording { ReadySound.play() }
            }
    }
}
