import Foundation
import Security

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case dataMissing

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let s): return "Keychain lỗi: \(s)"
        case .dataMissing: return "Không tìm thấy dữ liệu trong Keychain"
        }
    }
}

struct KeychainStore {
    private let service: String

    init(service: String = "com.tikflow.vpn.session") {
        self.service = service
    }

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
    }

    func save(_ data: Data, account: String) throws {
        var query = baseQuery(account: account)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemAdd(query.merging(attrs) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(baseQuery(account: account) as CFDictionary, attrs as CFDictionary)
        }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }

    func load(account: String) throws -> Data {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = item as? Data else { throw KeychainError.dataMissing }
        return data
    }

    func delete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    func deleteAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum SessionKeys {
    static let cookie = "session.cookie"
    static let csrf = "session.csrf"
    static let username = "session.username"
    static let role = "session.role"
    static let expiresAt = "session.expires_at"
}

struct StoredSession: Codable, Sendable {
    var cookie: String
    var csrf: String
    var username: String
    var role: String
    var expiresAt: Double?
    var bearerToken: String?
    var refreshToken: String?

    var isExpired: Bool {
        guard let expiresAt else { return false }
        return Date().timeIntervalSince1970 >= expiresAt
    }

    static let store = KeychainStore()

    func save() throws {
        let data = try JSONEncoder().encode(self)
        try Self.store.save(data, account: SessionKeys.cookie)
    }

    static func load() -> StoredSession? {
        guard let data = try? Self.store.load(account: SessionKeys.cookie) else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    static func clear() {
        Self.store.deleteAll()
    }
}
