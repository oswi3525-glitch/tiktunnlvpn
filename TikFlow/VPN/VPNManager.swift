import Foundation
@preconcurrency import NetworkExtension

enum VPNManagerError: LocalizedError {
    case noConfiguration
    case saveFailed(String)
    case authorizationRequired(String)
    case startFailed(String)
    case messageFailed(String)

    var errorDescription: String? {
        switch self {
        case .noConfiguration: return "Chưa có cấu hình VPN. Vui lòng tải lại cấu hình từ máy chủ."
        case .saveFailed(let m): return "Không lưu được cấu hình VPN: \(m)"
        case .authorizationRequired(let m): return "iOS chưa cấp quyền thêm cấu hình VPN (\(m)). Hãy mở Settings và cho phép TikFlow thêm VPN."
        case .startFailed(let m): return "Không khởi động được tunnel: \(m)"
        case .messageFailed(let m): return "Không đọc được trạng thái tunnel: \(m)"
        }
    }

    var suggestsOpeningSettings: Bool {
        if case .authorizationRequired = self { return true }
        return false
    }
}

private final class ObserverBox: @unchecked Sendable {
    var statusToken: NSObjectProtocol?
    var configToken: NSObjectProtocol?
}

@MainActor
final class VPNManager: ObservableObject {
    @Published private(set) var phase: TunnelPhase = .disconnected
    @Published private(set) var lastError: String?
    @Published private(set) var isConfigurationInstalled = false

    private var manager: NETunnelProviderManager?
    private let observerBox = ObserverBox()

    init() {
        observerBox.statusToken = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] note in
            guard let m = note.object as? NEVPNManager else { return }
            Task { @MainActor in
                self?.handle(status: m.connection.status)
            }
        }
        observerBox.configToken = NotificationCenter.default.addObserver(
            forName: .NEVPNConfigurationChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.load()
            }
        }
        Task { await load() }
    }

    deinit {
        if let token = observerBox.statusToken {
            NotificationCenter.default.removeObserver(token)
        }
        if let token = observerBox.configToken {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func load() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            manager = Self.tikFlowManager(in: managers)
            isConfigurationInstalled = manager != nil
            if let m = manager { handle(status: m.connection.status) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connect(config: TunnelConfiguration) async throws {
        lastError = nil
        phase = .preparing
        let m = try await ensureManager()

        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = TikFlowConstants.tunnelBundleID
        proto.serverAddress = "\(config.address):\(config.port)"
        proto.providerConfiguration = configDictionary(config)
        if #available(iOS 14.0, *) {
            proto.includeAllNetworks = true
            proto.excludeLocalNetworks = true
            proto.enforceRoutes = true
        }
        m.protocolConfiguration = proto
        m.localizedDescription = config.name ?? "TikFlow VPN"
        m.isEnabled = true

        phase = .waitingForAuthorization
        do {
            try await m.saveToPreferences()
            try await m.loadFromPreferences()
        } catch {
            phase = .failed
            lastError = error.localizedDescription
            isConfigurationInstalled = false
            throw Self.saveError(from: error)
        }
        manager = m
        isConfigurationInstalled = true

        do {
            try m.connection.startVPNTunnel()
        } catch {
            phase = .failed
            lastError = error.localizedDescription
            throw Self.saveError(from: error)
        }
        phase = Self.phase(for: m.connection.status, fallback: .connecting)
    }

    func disconnect() {
        guard let manager, manager.connection.status != .disconnected, manager.connection.status != .invalid else {
            phase = .disconnected
            return
        }
        lastError = nil
        manager.connection.stopVPNTunnel()
        phase = .disconnecting
    }

    func send(_ message: [String: Any]) async -> [String: Any]? {
        guard let session = manager?.connection as? NETunnelProviderSession else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return nil }
        do {
            let result: Data? = try await withCheckedThrowingContinuation { cont in
                do {
                    try session.sendProviderMessage(data) { response in
                        cont.resume(returning: response)
                    }
                } catch {
                    cont.resume(throwing: error)
                }
            }
            guard let result else { return nil }
            return try? JSONSerialization.jsonObject(with: result) as? [String: Any]
        } catch {
            lastError = VPNManagerError.messageFailed(error.localizedDescription).localizedDescription
            return nil
        }
    }

    private func ensureManager() async throws -> NETunnelProviderManager {
        if let m = manager { return m }
        let existing = try await NETunnelProviderManager.loadAllFromPreferences()
        if let first = Self.tikFlowManager(in: existing) {
            manager = first
            isConfigurationInstalled = true
            return first
        }
        let fresh = NETunnelProviderManager()
        manager = fresh
        isConfigurationInstalled = false
        return fresh
    }

    private static func tikFlowManager(in managers: [NETunnelProviderManager]) -> NETunnelProviderManager? {
        managers.first { m in
            (m.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == TikFlowConstants.tunnelBundleID
        }
    }

    private static func saveError(from error: Error) -> VPNManagerError {
        let ns = error as NSError
        if ns.domain == NEVPNErrorDomain,
           let code = NEVPNError.Code(rawValue: ns.code),
           code == .configurationReadWriteFailed || code == .configurationInvalid || code == .configurationStale {
            return .authorizationRequired(error.localizedDescription)
        }
        return .saveFailed(error.localizedDescription)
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
        phase = Self.phase(for: status, fallback: phase)
    }

    private static func phase(for status: NEVPNStatus, fallback: TunnelPhase) -> TunnelPhase {
        switch status {
        case .invalid, .disconnected: return .disconnected
        case .connecting: return .connecting
        case .connected: return .connected
        case .reasserting: return .reasserting
        case .disconnecting: return .disconnecting
        @unknown default: return fallback
        }
    }
}
