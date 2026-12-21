import CueCore
import SwiftUI
import UniformTypeIdentifiers

struct AudioFileSelection: Identifiable {
    let id = UUID()
    let url: URL
}

struct FileTranscriptionButton: View {
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: AudioFileSelection?

    var body: some View {
        Button("Transcribe Audio File…") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.audio]
            panel.prompt = "Transcribe"
            NSApp.activate()
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                selection = AudioFileSelection(url: url)
                openWindow(id: "transcript")
            }
        }
    }
}

struct FileTranscript: View {
    let file: URL
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var model = SpeechModel.selected
    @State private var phase = Phase.transcribing
    @State private var progress = 0.0
    @State private var copied = false
    @State private var copyFailed = false

    private enum Phase {
        case needsModel, downloading, transcribing, result(String), failed(String)
    }

    var body: some View {
        Group {
            switch phase {
            case .needsModel:
                ContentUnavailableView {
                    Label("Model Not Installed", systemImage: "square.stack.3d.up")
                } description: {
                    Text("\(model.name) (\(model.size)) is required to transcribe this file.")
                } actions: {
                    Button("Download & Transcribe") { phase = .downloading }
                        .buttonStyle(.borderedProminent)
                }

            case .downloading:
                VStack(spacing: 10) {
                    ProgressView(value: progress)
                        .frame(width: 200)
                    Text("Downloading \(model.name)… \(progress, format: .percent)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .task {
                    await run {
                        progress = 0
                        try await model.install { fraction in
                            Task { @MainActor in progress = max(progress, min(1, fraction)) }
                        }
                        return .transcribing
                    }
                }

            case .transcribing:
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Transcribing…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .task {
                    await run {
                        let text = try await Transcription.transcribe(file: file, model: model, language: model.dictationLanguage)
                        return .result(text.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }

            case .result(let text):
                if text.isEmpty {
                    ContentUnavailableView(
                        "No Speech Detected",
                        systemImage: "waveform.slash",
                        description: Text("The audio file didn’t contain recognizable speech.")
                    )
                } else {
                    ScrollView {
                        Text(verbatim: text)
                            .font(.body)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                    }
                }

            case .failed(let message):
                ContentUnavailableView {
                    Label("Transcription Failed", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: message)
                        .textSelection(.enabled)
                } actions: {
                    Button("Try Again") { phase = .transcribing }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(minWidth: 400, maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
        .navigationTitle(file.lastPathComponent)
        .navigationSubtitle(model.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                switch phase {
                case .downloading, .transcribing:
                    Button("Cancel") { dismissWindow() }
                        .keyboardShortcut(.cancelAction)
                case .result(let text) where !text.isEmpty:
                    Button {
                        copy(text)
                    } label: {
                        Label(
                            copyFailed ? "Copy Failed" : (copied ? "Copied" : "Copy"),
                            systemImage: copyFailed ? "exclamationmark.triangle" : (copied ? "checkmark" : "doc.on.doc")
                        )
                    }
                    .help("Copy transcript")
                default:
                    EmptyView()
                }
            }
        }
    }

    private func copy(_ text: String) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        let ok = clipboard.setString(text, forType: .string)
        copyFailed = !ok
        guard ok else { return }
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { copied = false }
        }
    }

    private func run(_ operation: () async throws -> Phase) async {
        let next: Phase
        do {
            next = try await operation()
        } catch CueError.missingModel {
            next = model.imported ? .failed("Import this model again in Settings → Models.") : .needsModel
        } catch {
            next = .failed(error.localizedDescription)
        }
        if !Task.isCancelled { phase = next }
    }
}
