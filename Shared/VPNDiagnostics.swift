import Foundation

struct VPNDiagnosticRecord: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let timestamp: Date
    let step: String
    let appVersion: String
    let iosVersion: String
    let appBundleID: String
    let extensionBundleID: String?
    let extensionEmbedded: Bool
    let principalClassValid: Bool
    let entitlementValid: Bool
    let signingValid: Bool
    let setupState: String
    let connectionState: String
    let errorDomain: String?
    let errorCode: Int?
    let detail: String?

    init(step: String,
         appBundleID: String,
         extensionBundleID: String?,
         extensionEmbedded: Bool,
         principalClassValid: Bool,
         entitlementValid: Bool,
         signingValid: Bool,
         setupState: String,
         connectionState: String,
         error: Error? = nil,
         detail: String? = nil) {
        self.id = UUID().uuidString
        self.timestamp = Date()
        self.step = step
        self.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        self.iosVersion = ProcessInfo.processInfo.operatingSystemVersionString
        self.appBundleID = appBundleID
        self.extensionBundleID = extensionBundleID
        self.extensionEmbedded = extensionEmbedded
        self.principalClassValid = principalClassValid
        self.entitlementValid = entitlementValid
        self.signingValid = signingValid
        self.setupState = setupState
        self.connectionState = connectionState
        let ns = error as NSError?
        self.errorDomain = ns?.domain
        self.errorCode = ns.map { $0.code }
        self.detail = VPNDiagnosticRecord.sanitize(detail ?? ns?.localizedDescription)
    }

    private static func sanitize(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        var out = String(text.prefix(300))
        let patterns = [
            "[A-Za-z0-9_-]{32,}",
            "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(out.startIndex..., in: out)
                out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "***")
            }
        }
        return out
    }
}

enum VPNDiagnostics {
    private static let key = "tikflow.vpn.diagnostics"
    private static let maxRecords = 40

    static func append(_ record: VPNDiagnosticRecord) {
        var records = all()
        records.append(record)
        if records.count > maxRecords { records = Array(records.suffix(maxRecords)) }
        guard let data = try? JSONEncoder().encode(records) else { return }
        SharedStore.defaults.set(data, forKey: key)
    }

    static func all() -> [VPNDiagnosticRecord] {
        guard let data = SharedStore.defaults.data(forKey: key),
              let records = try? JSONDecoder().decode([VPNDiagnosticRecord].self, from: data) else { return [] }
        return records
    }

    static func clear() {
        SharedStore.defaults.removeObject(forKey: key)
    }
}
