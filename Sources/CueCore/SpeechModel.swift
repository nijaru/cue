import Foundation

public enum SpeechModel: String, CaseIterable, Sendable {
    case nano, ultra

    public var name: String {
        switch self {
        case .nano: "Cohere Transcribe 2 Nano"
        case .ultra: "Parakeet Ultra"
        }
    }

    var files: [ModelFile] { self == .nano ? Nano.files : Ultra.files }
    public var downloadBytes: Int { files.reduce(0) { $0 + $1.bytes } }
    public var size: String { "\(downloadBytes / 1_000_000) MB" }

    private static let root = URL.applicationSupportDirectory.appending(path: "Cue/Models", directoryHint: .isDirectory)
    private static let preference = root.appending(path: "selected")
    var directory: URL {
        let path = self == .nano ? "nano-q8/\(Nano.revision)" : "parakeet-ultra/\(Ultra.revision)"
        return Self.root.appending(path: path, directoryHint: .isDirectory)
    }

    public static var selected: Self {
        guard let value = try? String(contentsOf: preference, encoding: .utf8) else { return .nano }
        return Self(rawValue: value) ?? .nano
    }

    public var installed: Bool { matches(directory) }

    func matches(_ folder: URL) -> Bool {
        files.allSatisfy { $0.matchesSize(folder.appending(path: $0.path)) }
    }

    public func select() async throws {
        guard installed else { throw CueError.missingModel }
        try await RecognizerPool.shared.withRecognizer(self) { _ in
            try Task.checkCancellation()
            try rawValue.write(to: Self.preference, atomically: true, encoding: .utf8)
        }
    }

    /// Only import known layouts. Never execute or depend on files outside Cue's store.
    public static func importModel(from folder: URL) async throws -> Self {
        guard folder.isFileURL, let model = allCases.first(where: { model in
            model.files.allSatisfy { $0.matchesSize(folder.appending(path: $0.path).resolvingSymlinksInPath()) }
        }) else { throw CueError.unsupportedModel }
        try await model.install(from: folder)
        return model
    }

    public func install(from source: URL? = nil, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        if source == nil && files.allSatisfy({ (try? $0.verify(directory.appending(path: $0.path))) != nil }) {
            return
        }
        let fm = FileManager.default
        let parent = directory.deletingLastPathComponent()
        let stage = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: stage) }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let base = self == .nano ? Nano.base : Ultra.base
        var completed = 0
        for file in files {
            try Task.checkCancellation()
            let destination = stage.appending(path: file.path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let source {
                // Resolve HF snapshot links before copying. Never install the link itself.
                let original = source.appending(path: file.path).resolvingSymlinksInPath()
                guard file.matchesSize(original) else { throw CueError.invalidDownload(file.path) }
                try fm.copyItem(at: original, to: destination)
            } else {
                let observer = DownloadProgress(offset: completed, total: downloadBytes, report: progress)
                let (temp, response) = try await session.download(from: base.appending(path: file.path),
                                                                  delegate: observer)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw CueError.invalidDownload(file.path)
                }
                try fm.moveItem(at: temp, to: destination)
            }
            try file.verify(destination)
            completed += file.bytes
            progress(Double(completed) / Double(downloadBytes))
        }
        try Task.checkCancellation()
        if fm.fileExists(atPath: directory.path) {
            if files.allSatisfy({ (try? $0.verify(directory.appending(path: $0.path))) != nil }) { return }
            _ = try fm.replaceItemAt(directory, withItemAt: stage)
        } else {
            try fm.moveItem(at: stage, to: directory)
        }
    }
}

// A single encoder can account for almost the entire download.
private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let offset: Int
    let total: Int
    let report: @Sendable (Double) -> Void

    init(offset: Int, total: Int, report: @escaping @Sendable (Double) -> Void) {
        self.offset = offset
        self.total = total
        self.report = report
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let written = Double(offset) + Double(totalBytesWritten)
        // Limit UI updates to whole percentage changes.
        let percent = Double(total) / 100
        if floor(written / percent) > floor((written - Double(bytesWritten)) / percent) {
            report(min(1, written / Double(total)))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
