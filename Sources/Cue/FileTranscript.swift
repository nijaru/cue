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
    @State private var copyFailed = false

    private enum Phase {
        case needsModel, downloading, transcribing, result(String), failed(String)
    }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            Divider()
            HStack {
                Spacer()
                switch phase {
                case .downloading, .transcribing:
                    Button("Cancel") { dismissWindow() }
                        .keyboardShortcut(.cancelAction)
                case .needsModel:
                    Button("Download & Transcribe") { phase = .downloading }
                case .failed:
                    Button("Try Again") { phase = .transcribing }
                case .result(let text):
                    if copyFailed { Text("Couldn’t copy text.").foregroundStyle(.secondary) }
                    Button("Copy") {
                        let clipboard = NSPasteboard.general
                        clipboard.clearContents()
                        copyFailed = !clipboard.setString(text, forType: .string)
                    }
                    .disabled(text.isEmpty)
                }
            }
            .padding(12)
        }
        .frame(minWidth: 360, minHeight: 200)
        .navigationTitle(file.lastPathComponent)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .needsModel:
            VStack {
                Text(model.name).font(.headline)
                Text(model.size).foregroundStyle(.secondary)
            }
        case .downloading:
            ProgressView("Downloading \(model.name)…")
                .task {
                    await run {
                        try await model.install()
                        return .transcribing
                    }
                }
        case .transcribing:
            ProgressView("Transcribing…")
                .task {
                    await run {
                        let text = try await Transcription.transcribe(file: file, model: model)
                        return .result(text.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
        case .result(let text):
            if text.isEmpty {
                Text("No speech detected.").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    Text(verbatim: text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .failed(let message):
            Text(verbatim: message).textSelection(.enabled)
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
