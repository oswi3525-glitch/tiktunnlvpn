import Foundation
import CryptoKit

enum PinningError: LocalizedError {
    case invalidHash

    var errorDescription: String? {
        switch self {
        case .invalidHash: return "Hash pin không hợp lệ (cần 64 ký tự hex)"
        }
    }
}

struct PinningStore {
    static let shared = PinningStore()
    private let keychain = KeychainStore(service: "com.tikflow.vpn.pinning")
    private let account = "spki.sha256"

    func hashes() -> [String] {
        guard let data = try? keychain.load(account: account),
              let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return list
    }

    func add(hash: String) throws {
        let normalized = hash.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count == 64, normalized.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil else {
            throw PinningError.invalidHash
        }
        var current = hashes()
        if !current.contains(normalized) { current.append(normalized) }
        let data = try JSONEncoder().encode(current)
        try keychain.save(data, account: account)
    }

    func remove(hash: String) {
        let filtered = hashes().filter { $0 != hash.lowercased() }
        if let data = try? JSONEncoder().encode(filtered) {
            try? keychain.save(data, account: account)
        }
    }

    func clear() {
        keychain.delete(account: account)
    }

    static func fingerprint(certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate),
              let data = SecKeyCopyExternalRepresentation(key, nil) as Data? else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
