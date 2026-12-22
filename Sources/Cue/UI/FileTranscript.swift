import CueCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct AudioFileSelection: Identifiable {
    let id = UUID()
    let job = FileJob()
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
    let job: FileJob
    private var model: SpeechModel { job.model }
    @State private var copied = false
    @State private var copyFailed = false

    var body: some View {
        Group {
            switch job.phase {
            case .needsModel:
                ContentUnavailableView {
                    Label("Model Unavailable", systemImage: "square.stack.3d.up")
                } description: {
                    if model.imported {
                        Text("Import \(model.name) again in Settings → Models, then retry.")
                    } else {
                        Text("\(model.name) (\(model.size)) is required to transcribe this file.")
                    }
                } actions: {
                    if model.imported {
                        SettingsLink()
                        Button("Try Again") { job.start(.transcribe) }
                    } else {
                        Button("Download & Transcribe") { job.start(.download) }
                            .buttonStyle(.borderedProminent)
                    }
                }

            case .running(.download):
                VStack(spacing: 10) {
                    ProgressView(value: job.progress)
                        .frame(width: 200)
                    Text("Downloading \(model.name)… \(job.progress, format: .percent)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .task {
                    await job.run(.download) { report in
                        try await model.install(progress: report)
                        return .running(.transcribe)
                    }
                }

            case .running(.transcribe):
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Transcribing…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .task {
                    await job.run(.transcribe) { _ in
                        let text = try await Transcription.transcribe(file: file, model: model, language: job.language)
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

            case .failed(let message, let retry):
                ContentUnavailableView {
                    Label("Transcription Failed", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: message)
                        .textSelection(.enabled)
                } actions: {
                    Button("Try Again") { job.start(retry) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(minWidth: 400, maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
        .navigationTitle(file.lastPathComponent)
        .navigationSubtitle(model.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                switch job.phase {
                case .running:
                    Button("Cancel") {
                        job.cancel()
                        dismissWindow()
                    }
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
}
