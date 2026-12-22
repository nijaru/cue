import CueCore
import Foundation
import Observation

/// One file window owns one job. SwiftUI owns the lifetime of each step's task.
@MainActor @Observable
final class FileJob {
    enum Step: Equatable { case download, transcribe }
    enum Phase: Equatable {
        case needsModel, running(Step), result(String), failed(String, retry: Step)
    }

    private(set) var model: SpeechModel
    let language: String?
    private(set) var phase: Phase
    private(set) var progress = 0.0
    private var attempt = 0

    init(model: SpeechModel = .selected) {
        self.model = model
        language = model.dictationLanguage
        phase = model.installed ? .running(.transcribe) : .needsModel
    }

    func start(_ step: Step) {
        attempt += 1
        progress = 0
        if step == .transcribe, model.imported {
            guard let restored = SpeechModel.available.first(where: { $0.rawValue == model.rawValue }),
                  restored.installed else { phase = .needsModel; return }
            model = restored
        }
        phase = .running(step)
    }

    func cancel() { attempt += 1 }

    func run(_ step: Step, operation: (@escaping @Sendable (Double) -> Void) async throws -> Phase) async {
        guard phase == .running(step), !Task.isCancelled else { return }
        let id = attempt
        let next: Phase
        do {
            next = try await operation { [weak self] fraction in
                Task { @MainActor in
                    guard let self, self.attempt == id, self.phase == .running(.download) else { return }
                    self.progress = max(self.progress, min(1, fraction))
                }
            }
        } catch CueError.missingModel where step == .transcribe,
                CueError.invalidDownload where step == .transcribe {
            next = .needsModel
        } catch {
            next = .failed(error.localizedDescription, retry: step)
        }
        guard !Task.isCancelled, attempt == id else { return }
        phase = next
    }
}
