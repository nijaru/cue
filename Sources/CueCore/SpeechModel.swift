import Foundation

public struct SpeechModel: Hashable, Sendable {
    public let rawValue: String
    public let name: String
    let files: [ModelFile]

    public static let nano = Self(rawValue: "nano", name: "Cohere Transcribe 2 Nano", files: Nano.files)
    public static let ultra = Self(rawValue: "ultra", name: "Parakeet Ultra", files: Ultra.files)
    public static let full = Self(rawValue: "full", name: "Cohere Transcribe 2", files: [CohereFull.file])
    static let catalog = [nano, ultra, full]
    public static var available: [Self] { catalog + imports }
    public var imported: Bool { rawValue.hasPrefix("local-") }
    public var role: String {
        if imported { return "Imported" }
        if self == .full { return "Quality" }
        return self == .ultra ? "Fast" : "Balanced"
    }
    public var downloadBytes: Int { files.reduce(0) { $0 + $1.bytes } }
    public var size: String { Self.formatBytes(downloadBytes) }

    static func formatBytes(_ bytes: Int) -> String {
        if bytes >= 1_000_000_000 {
            return String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
        }
        return "\(max(1, (bytes + 500_000) / 1_000_000)) MB"
    }

    @TaskLocal static var root = URL.applicationSupportDirectory.appending(path: "Cue/Models", directoryHint: .isDirectory)
    private static var preference: URL { root.appending(path: "selected") }
    var directory: URL {
        if imported { return Self.root.appending(path: rawValue, directoryHint: .isDirectory) }
        let path: String
        switch self {
        case .full: path = "cohere-full/\(CohereFull.revision)"
        case .ultra: path = "parakeet-ultra/\(Ultra.revision)"
        default: path = "nano-q8/\(Nano.revision)"
        }
        return Self.root.appending(path: path, directoryHint: .isDirectory)
    }

    public static var selected: Self {
        if let value = try? String(contentsOf: preference, encoding: .utf8),
           let model = catalog.first(where: { $0.rawValue == value }) ?? imports.first(where: { $0.rawValue == value }) {
            return model
        }
        return catalog.first(where: \.installed) ?? imports.first(where: \.installed) ?? .nano
    }

    public var installed: Bool { matches(directory) }
    public var stored: Bool { FileManager.default.fileExists(atPath: directory.path) }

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

    public func remove() async throws {
        try await RecognizerPool.shared.modifyLibrary {
            let fm = FileManager.default
            let selected = Self.selected == self
            guard stored else { throw CueError.missingModel }
            try fm.removeItem(at: directory)
            if selected, fm.fileExists(atPath: Self.preference.path) {
                try fm.removeItem(at: Self.preference)
            }
        }
    }

    public func install(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard !imported else { throw CueError.unsupportedModel }
        if files.allSatisfy({ (try? $0.verify(directory.appending(path: $0.path))) != nil }) { return }
        let fm = FileManager.default
        let parent = directory.deletingLastPathComponent()
        let stage = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: stage) }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let base = switch self {
        case .full: CohereFull.base
        case .ultra: Ultra.base
        default: Nano.base
        }
        var completed = 0
        for file in files {
            try Task.checkCancellation()
            let destination = stage.appending(path: file.path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let observer = DownloadProgress(offset: completed, total: downloadBytes, report: progress)
            let (temp, response) = try await session.download(from: base.appending(path: file.path),
                                                              delegate: observer)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CueError.invalidDownload(file.path)
            }
            try fm.moveItem(at: temp, to: destination)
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
