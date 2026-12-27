import CryptoKit
import Foundation

package struct ModelAsset: Sendable {
    package let url: URL
    let downloadBytes: Int
    package let sha256: String
    private var filename: String { url.lastPathComponent }
    package var installed: Bool { matches(url) }
    private var stored: Bool { FileManager.default.fileExists(atPath: url.path) }

    package init(url: URL, bytes: Int, sha256: String) {
        self.url = url
        self.downloadBytes = bytes
        self.sha256 = sha256
    }

    func matches(_ file: URL) -> Bool {
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
        return info.isRegularFile == true && info.fileSize == downloadBytes
    }

    package static func digest(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var hash = SHA256()
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let chunk = 4 * 1024 * 1024
            for start in stride(from: 0, to: bytes.count, by: chunk) {
                try Task.checkCancellation()
                hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: bytes[start..<min(start + chunk, bytes.count)]))
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    package func verify(_ file: URL) throws {
        guard matches(file), try Self.digest(file) == sha256 else { throw CueError.invalidDownload(filename) }
    }

    // Only reuse verification for installed files. Downloads and imports always
    // hash their staged bytes, and deleting the cache just forces a recheck.
    package func verifyForLoad(cache: URL = URL.cachesDirectory.appending(path: "Cue/VerifiedModels")) throws {
        try Task.checkCancellation()
        let record = cache.appending(component: sha256)
        guard let stamp = fileStamp() else { return try verify(url) }
        if (try? Data(contentsOf: record)) == stamp { return }

        try verify(url)
        guard fileStamp() == stamp else { throw CueError.invalidDownload(filename) }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? stamp.write(to: record, options: .atomic)
    }

    // Include inode for replacements and ctime for edits that restore mtime.
    private func fileStamp() -> Data? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size == downloadBytes else { return nil }
        let modified = info.st_mtimespec, changed = info.st_ctimespec
        let identity = "\(info.st_dev):\(info.st_ino):\(info.st_size)"
        return Data("\(identity):\(modified.tv_sec):\(modified.tv_nsec):\(changed.tv_sec):\(changed.tv_nsec)".utf8)
    }

    package func install(from download: URL, progress: @escaping @Sendable (Double) -> Void,
                         commit: @Sendable (URL) async throws -> Void) async throws {
        if (try? verify(url)) != nil { return }
        try Task.checkCancellation()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let observer = DownloadProgress(total: downloadBytes, report: progress)
        let (temp, response) = try await session.download(from: download, delegate: observer)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CueError.invalidDownload(filename) }
        try verify(temp)
        try await commit(temp)
        progress(1)
    }

    package func publish(_ verified: URL) throws {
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
