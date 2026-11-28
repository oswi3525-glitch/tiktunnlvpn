import Foundation
@preconcurrency import NetworkExtension

enum VPNManagerError: LocalizedError {
    case noConfiguration
    case saveFailed(String)
    case startFailed(String)

    var errorDescription: String? {
        switch self {
        case .noConfiguration: return "Chưa có cấu hình VPN. Vui lòng tải lại cấu hình từ máy chủ."
        case .saveFailed(let m): return "Không lưu được cấu hình VPN: \(m)"
        case .startFailed(let m): return "Không khởi động được tunnel: \(m)"
        }
    }
}

private final class ObserverBox: @unchecked Sendable {
    var token: NSObjectProtocol?
}

@MainActor
final class VPNManager: ObservableObject {
    @Published private(set) var phase: TunnelPhase = .disconnected
    @Published private(set) var lastError: String?

    private var manager: NETunnelProviderManager?
    private let observerBox = ObserverBox()

    init() {
        observerBox.token = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let m = note.object as? NEVPNManager else { return }
            Task { @MainActor in
                self?.handle(status: m.connection.status)
            }
        }
        Task { await load() }
    }

    deinit {
        if let token = observerBox.token {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func load() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            manager = managers.first
            if let m = manager { handle(status: m.connection.status) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connect(config: TunnelConfiguration) async throws {
        let m = try await ensureManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = TikFlowConstants.tunnelBundleID
        proto.serverAddress = config.address
        proto.providerConfiguration = configDictionary(config)
        if #available(iOS 14.0, *) {
            proto.includeAllNetworks = true
            proto.excludeLocalNetworks = true
        }
        m.protocolConfiguration = proto
        m.localizedDescription = config.name ?? "TikFlow VPN"
        m.isEnabled = true
        do {
            try await m.saveToPreferences()
            try await m.loadFromPreferences()
        } catch {
            throw VPNManagerError.saveFailed(error.localizedDescription)
        }
        manager = m
        do {
            try m.connection.startVPNTunnel()
        } catch {
            phase = .error
            lastError = error.localizedDescription
            throw VPNManagerError.startFailed(error.localizedDescription)
        }
        phase = .connecting
    }

    func disconnect() {
        manager?.connection.stopVPNTunnel()
        phase = .disconnecting
    }

    func send(_ message: [String: Any]) async -> [String: Any]? {
        guard let session = manager?.connection as? NETunnelProviderSession else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return nil }
        let result: Data? = await withCheckedContinuation { cont in
            try? session.sendProviderMessage(data) { response in
                cont.resume(returning: response)
            }
        }
        guard let result else { return nil }
        return try? JSONSerialization.jsonObject(with: result) as? [String: Any]
    }

    private func ensureManager() async throws -> NETunnelProviderManager {
        if let m = manager { return m }
        let existing = try await NETunnelProviderManager.loadAllFromPreferences()
        if let first = existing.first { manager = first; return first }
        let fresh = NETunnelProviderManager()
        manager = fresh
        return fresh
    }

    private func configDictionary(_ c: TunnelConfiguration) -> [String: Any] {
        var d: [String: Any] = [
            "uuid": c.uuid,
            "address": c.address,
            "port": c.port,
            "network": c.network.rawValue,
            "security": c.security.rawValue,
            "mtu": c.mtu
        ]
        d["sni"] = c.sni
        d["host"] = c.host
        d["path"] = c.path
        d["flow"] = c.flow
        return d
    }

    private func handle(status: NEVPNStatus) {
        switch status {
        case .invalid, .disconnected: phase = .disconnected
        case .connecting: phase = .connecting
        case .connected: phase = .connected
        case .reasserting: phase = .reconnecting
        case .disconnecting: phase = .disconnecting
        @unknown default: phase = .error
        }
    }
}
