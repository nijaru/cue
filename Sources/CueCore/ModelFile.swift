import CryptoKit
import Foundation

struct ModelFile {
    let path: String
    let bytes: Int
    let sha256: String

    init(_ path: String, _ bytes: Int, _ sha256: String) {
        self.path = path
        self.bytes = bytes
        self.sha256 = sha256
    }

    func matchesSize(_ url: URL) -> Bool {
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
        return info.isRegularFile == true && info.fileSize == bytes
    }

    func verify(_ url: URL) throws {
        guard matchesSize(url) else { throw CueError.invalidDownload(path) }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == sha256 else { throw CueError.invalidDownload(path) }
    }
}
