import CryptoKit
import Foundation

/// Every recognizer is one GGUF file. Catalog entries pin a download; imports
/// use the hash of Cue's private copy and never need the original again.
public struct SpeechModel: Hashable, Sendable {
    public let rawValue: String
    public let name: String
    public let role: String
    let filename: String
    let downloadBytes: Int
    let sha256: String
    let download: URL?

    @TaskLocal static var root = URL.applicationSupportDirectory.appending(path: "Cue/Models", directoryHint: .isDirectory)
    private static var preference: URL { root.appending(path: "selected") }
    public static var available: [Self] { catalog + imports }
    public static var selected: Self {
        let id = try? String(contentsOf: preference, encoding: .utf8)
        if let model = catalog.first(where: { $0.rawValue == id }) { return model }
        let local = imports
        return local.first { $0.rawValue == id } ?? catalog.first(where: \.installed) ?? local.first ?? .nano
    }

    public var imported: Bool { download == nil }
    var url: URL { Self.root.appending(path: rawValue).appending(path: filename) }
    public var stored: Bool { FileManager.default.fileExists(atPath: url.path) }
    public var installed: Bool { matches(url) }
    public var size: String { Self.formatBytes(downloadBytes) }

    static func formatBytes(_ bytes: Int) -> String {
        if bytes >= 1_000_000_000 {
            return String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
        }
        return "\(max(1, (bytes + 500_000) / 1_000_000)) MB"
    }

    func matches(_ file: URL) -> Bool {
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
        return info.isRegularFile == true && info.fileSize == downloadBytes
    }

    static func digest(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func verify(_ file: URL) throws {
        guard matches(file), try Self.digest(file) == sha256 else { throw CueError.invalidDownload(filename) }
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
            try fm.removeItem(at: url)
            let folder = url.deletingLastPathComponent()
            if try fm.contentsOfDirectory(atPath: folder.path).isEmpty { try fm.removeItem(at: folder) }
            if selected, fm.fileExists(atPath: Self.preference.path) { try fm.removeItem(at: Self.preference) }
        }
    }

    public func install(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard let download else { throw CueError.unsupportedModel }
        if (try? verify(url)) != nil { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let observer = DownloadProgress(total: downloadBytes, report: progress)
        let (temp, response) = try await session.download(from: download, delegate: observer)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CueError.invalidDownload(filename) }
        try verify(temp)
        try await RecognizerPool.shared.modifyLibrary { try publish(temp) }
        progress(1)
    }

    func publish(_ verified: URL) throws {
        try Task.checkCancellation()
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if stored {
            _ = try fm.replaceItemAt(url, withItemAt: verified)
        } else {
            try fm.moveItem(at: verified, to: url)
        }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let total: Int
    let report: @Sendable (Double) -> Void

    init(total: Int, report: @escaping @Sendable (Double) -> Void) {
        self.total = total
        self.report = report
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let percent = Double(total) / 100
        if floor(Double(totalBytesWritten) / percent) > floor(Double(totalBytesWritten - bytesWritten) / percent) {
            report(min(1, Double(totalBytesWritten) / Double(total)))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
