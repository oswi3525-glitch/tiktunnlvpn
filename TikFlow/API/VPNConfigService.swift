import Foundation

enum ConfigError: LocalizedError {
    case notReady(String)
    case invalidURI(String)
    case missingFields

    var errorDescription: String? {
        switch self {
        case .notReady(let m): return m
        case .invalidURI(let m): return "Cấu hình VPN không hợp lệ: \(m)"
        case .missingFields: return "Máy chủ trả cấu hình VPN thiếu trường bắt buộc"
        }
    }
}

/// Resolves the real VLESS configuration from the app-facing backend contract.
/// `/api/vpn/config` is primary; the older friend-import endpoint is kept as a
/// compatible fallback so an existing account is never locked out.
struct VPNConfigurationProvider {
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
        if let config: VPNConfigResponse = try? await api.request("/api/vpn/config") {
            if let uuid = config.config?.uuid, UUID(uuidString: uuid) != nil { return uuid }
            if let uri = config.uri, let parsed = try? VLESSURI.parse(uri) { return parsed.uuid }
        }
        guard let res: ImportResponse = try? await api.request(legacyImportPath()) else { return nil }
        guard let uri = res.uri else { return nil }
        return try? VLESSURI.parse(uri).uuid
    }

    func loadConfiguration() async throws -> TunnelConfiguration {
        await registerDevice()

        do {
            let res: VPNConfigResponse = try await api.request("/api/vpn/config")
            guard res.isReady else {
                throw ConfigError.notReady(res.error ?? "Server hoặc tài khoản chưa sẵn sàng")
            }
            let config = try Self.configuration(from: res)
            SharedStore.saveConfig(config)
            return config
        } catch APIError.missingEndpoint {
            return try await loadLegacyConfiguration()
        }
    }

    private func loadLegacyConfiguration() async throws -> TunnelConfiguration {
        let res: ImportResponse = try await api.request(legacyImportPath())
        guard res.ok, res.ready == true, let uri = res.uri else {
            throw ConfigError.notReady(res.error ?? "Server hoặc tài khoản chưa sẵn sàng")
        }
        let config = try VLESSURI.parse(uri)
        SharedStore.saveConfig(config)
        return config
    }

    private static func configuration(from res: VPNConfigResponse) throws -> TunnelConfiguration {
        if let uri = res.uri, !uri.isEmpty {
            return try VLESSURI.parse(uri)
        }
        guard let p = res.config,
              let uuid = p.uuid, UUID(uuidString: uuid) != nil,
              let address = p.address, !address.isEmpty,
              let port = p.port, (1...65535).contains(port) else {
            throw ConfigError.missingFields
        }
        let network = VLESSNetwork(rawValue: (p.network ?? "tcp").lowercased()) ?? .tcp
        let security = VLESSSecurity(rawValue: (p.security ?? "none").lowercased()) ?? .none
        return TunnelConfiguration(
            uuid: uuid,
            address: address,
            port: port,
            network: network,
            security: security,
            sni: p.sni,
            host: p.host,
            path: p.path,
            flow: p.flow,
            name: p.name,
            mtu: p.mtu ?? TunnelConfiguration.defaultMTU
        )
    }

    private func legacyImportPath() -> String {
        let id = SharedStore.deviceID()
        return "/api/friend/import?device=\(id)"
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

typealias VPNConfigService = VPNConfigurationProvider
