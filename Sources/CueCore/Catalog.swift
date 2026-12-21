import Foundation

extension SpeechModel {
    static let catalog = [nano, ultra, full]

    public static let nano = builtin(
        "nano", name: "Cohere Transcribe 2 Nano", role: "Balanced", checkpoint: "cohere-transcribe-2.0-nano",
        revision: "e964315c3683c5c767418452ccce0819f455ac11", bytes: 334_728_224,
        sha256: "96685bb54510d43e6cd7c729d02931a232466721cc4de3cec5d5d4f3438bcf81")
    public static let ultra = builtin(
        "ultra", name: "Parakeet Ultra", role: "Fast", checkpoint: "parakeet-ultra",
        revision: "a1539be1b849ea7463b88343e5277b373d0c4ea9", bytes: 486_280_096,
        sha256: "c69b7a5f9071a7afd8a1818ef7ae542c386c4b01ed0cac380c19a99947646bf9")
    public static let full = builtin(
        "full", name: "Cohere Transcribe 2", role: "Quality", checkpoint: "cohere-transcribe-2.0",
        revision: "c5ee570b152bafdede71a08da15a10526d889209", bytes: 1_404_711_296,
        sha256: "27ce7f9d9a69bf00353e8d69a17a4a79f070fad993a3e836ab76514589da8890")

    private static func builtin(_ id: String, name: String, role: String, checkpoint: String,
                                revision: String, bytes: Int, sha256: String) -> Self {
        let filename = "\(checkpoint)-Q4_K_M.gguf"
        let url = URL(string: "https://huggingface.co/handy-computer/\(checkpoint)-gguf/resolve/\(revision)/\(filename)")!
        return Self(rawValue: id, name: name, role: role, filename: filename, downloadBytes: bytes,
                    sha256: sha256, download: url)
    }

    public var languageCodes: [String] {
        guard self == .nano || self == .full else { return [] }
        return ["en", "fr", "de", "es", "it", "pt", "nl", "pl", "el", "ar", "ja", "zh", "vi", "ko"]
    }
}
