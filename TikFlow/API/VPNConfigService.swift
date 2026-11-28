import Foundation

enum ConfigError: LocalizedError {
    case notReady(String)
    case invalidURI(String)

    var errorDescription: String? {
        switch self {
        case .notReady(let m): return m
        case .invalidURI(let m): return "Cấu hình VPN không hợp lệ: \(m)"
        }
    }
}

struct VPNConfigService {
    private let api = APIClient.shared

    func registerDevice() async {
        let id = SharedStore.deviceID()
        let profile = DeviceProfile(
            id: id,
            name: "iPhone · TikFlow",
            platform: "iOS",
            kind: "mobile",
            agentHash: deviceHash(),
            clientVersion: "2.2.0"
        )
        guard let body = await api.encode(profile) else { return }
        try? await api.rawRequest("/api/friend/devices/register", method: "POST", body: body)
    }

    func currentUUID() async -> String? {
        await registerDevice()
        let id = SharedStore.deviceID()
        guard let res: ImportResponse = try? await api.request("/api/friend/import?device=\(id)") else { return nil }
        guard let uri = res.uri else { return nil }
        return try? VLESSURI.parse(uri).uuid
    }

    func loadConfiguration() async throws -> TunnelConfiguration {
        await registerDevice()
        let id = SharedStore.deviceID()
        let res: ImportResponse = try await api.request("/api/friend/import?device=\(id)")
        guard res.ok, res.ready == true, let uri = res.uri else {
            throw ConfigError.notReady(res.error ?? "Server hoặc tài khoản chưa sẵn sàng")
        }
        let config = try VLESSURI.parse(uri)
        SharedStore.saveConfig(config)
        return config
    }

    private func deviceHash() -> String {
        let ua = "TikFlow/iOS"
        var h: UInt32 = 2166136261
        for b in ua.utf8 { h ^= UInt32(b); h = h &* 16777619 }
        let a = String(format: "%08x", h)
        var r: UInt32 = 2166136261
        for b in ua.utf8.reversed() { r ^= UInt32(b); r = r &* 16777619 }
        return a + String(format: "%08x", r)
    }
}
