import Foundation
@preconcurrency import NetworkExtension

enum VPNManagerError: LocalizedError {
    case noConfiguration
    case saveFailed(String)
    case authorizationRequired(String)
    case verificationFailed(String)
    case startFailed(String)
    case messageFailed(String)
    case extensionMissing

    var errorDescription: String? {
        switch self {
        case .noConfiguration: return "Chưa có cấu hình VPN. Vui lòng tải lại cấu hình từ máy chủ."
        case .saveFailed(let m): return "Không lưu được cấu hình VPN: \(m)"
        case .authorizationRequired(let m): return "iOS chưa cấp quyền thêm cấu hình VPN (\(m)). Hãy mở Settings và cho phép TikFlow thêm VPN."
        case .verificationFailed(let m): return "Không xác minh được cấu hình VPN sau khi lưu: \(m)"
        case .startFailed(let m): return "Không khởi động được tunnel: \(m)"
        case .messageFailed(let m): return "Không đọc được trạng thái tunnel: \(m)"
        case .extensionMissing: return "Packet Tunnel Extension không được nhúng đúng trong ứng dụng."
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
    @Published private(set) var setupState: VPNSetupState = .notConfigured
    @Published private(set) var setupError: String?
    @Published private(set) var phase: TunnelPhase = .disconnected
    @Published private(set) var lastError: String?
    @Published private(set) var isConfigurationInstalled = false
    @Published private(set) var extensionEmbedded = false
    @Published private(set) var extensionBundleID: String?
    @Published private(set) var providerAlive: Bool?

    private var manager: NETunnelProviderManager?
    private var isInstalling = false
    private let observerBox = ObserverBox()

    var permissionText: String {
        switch setupState {
        case .notConfigured: return "Chưa yêu cầu"
        case .requestingPermission: return "Đang chờ iOS xác nhận"
        case .authorizationRequired: return "Cần người dùng xác nhận"
        case .savingConfiguration: return "Đã được cấp, đang lưu"
        case .configurationFailed: return "Không được cấp hoặc lưu thất bại"
        case .vpnReady: return "Đã được cấp"
        }
    }

    var extensionStatusText: String {
        guard extensionEmbedded else { return "Chưa được nhúng hoặc sai Bundle ID" }
        return extensionBundleID ?? "Đã nhúng"
    }

    init() {
        inspectEmbeddedExtension()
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
                await self?.checkConfiguration()
            }
        }
        Task { await checkConfiguration() }
    }

    deinit {
        if let token = observerBox.statusToken {
            NotificationCenter.default.removeObserver(token)
        }
        if let token = observerBox.configToken {
            NotificationCenter.default.removeObserver(token)
        }
    }

    @discardableResult
    func checkConfiguration() async -> Bool {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            guard !isInstalling else { return setupState.isReady }
            let found = Self.tikFlowManager(in: managers)
            manager = found
            isConfigurationInstalled = found != nil
            setupState = found != nil ? .vpnReady : .notConfigured
            if found != nil { setupError = nil }
            if let m = found { handle(status: m.connection.status) }
            return found != nil
        } catch {
            setupError = error.localizedDescription
            if !isInstalling { setupState = .configurationFailed }
            return false
        }
    }

    func installConfiguration(config: TunnelConfiguration) async throws {
        guard extensionEmbedded else {
            setupState = .configurationFailed
            setupError = VPNManagerError.extensionMissing.localizedDescription
            throw VPNManagerError.extensionMissing
        }
        isInstalling = true
        defer { isInstalling = false }
        setupError = nil
        setupState = .requestingPermission

        let target = manager ?? NETunnelProviderManager()
        target.protocolConfiguration = Self.makeProtocol(config)
        target.localizedDescription = config.name ?? "TikFlow VPN"
        target.isEnabled = true

        setupState = .savingConfiguration
        do {
            try await target.saveToPreferences()
            try await target.loadFromPreferences()
        } catch {
            setupState = Self.permissionError(from: error) == nil ? .configurationFailed : .authorizationRequired
            setupError = error.localizedDescription
            throw Self.permissionError(from: error) ?? .saveFailed(error.localizedDescription)
        }

        let verified = try await verifyInstallation(expected: config)
        manager = verified
        isConfigurationInstalled = true
        setupError = nil
        setupState = .vpnReady
        handle(status: verified.connection.status)
    }

    func connect(config: TunnelConfiguration) async throws {
        if !setupState.isReady || manager == nil {
            try await installConfiguration(config: config)
        }
        guard setupState.isReady, let m = manager else {
            throw VPNManagerError.noConfiguration
        }
        lastError = nil
        phase = .preparing

        do {
            try m.connection.startVPNTunnel()
        } catch {
            phase = .failed
            lastError = error.localizedDescription
            throw Self.permissionError(from: error) ?? .startFailed(error.localizedDescription)
        }
        phase = Self.phase(for: m.connection.status, fallback: .connecting)
    }

    func disconnect() {
        guard let manager, manager.connection.status != .disconnected, manager.connection.status != .invalid else {
            phase = .disconnected
            providerAlive = nil
            return
        }
        lastError = nil
        manager.connection.stopVPNTunnel()
        phase = .disconnecting
        providerAlive = nil
    }

    func probeProvider() async {
        let reply = await send(["cmd": "ping"])
        providerAlive = reply?["ok"] as? Bool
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

    private func verifyInstallation(expected: TunnelConfiguration) async throws -> NETunnelProviderManager {
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        guard let found = Self.tikFlowManager(in: managers) else {
            throw VPNManagerError.verificationFailed("không tìm thấy cấu hình sau khi lưu")
        }
        guard let proto = found.protocolConfiguration as? NETunnelProviderProtocol else {
            throw VPNManagerError.verificationFailed("protocolConfiguration sai")
        }
        guard proto.providerBundleIdentifier == TikFlowConstants.tunnelBundleID else {
            throw VPNManagerError.verificationFailed("providerBundleIdentifier sai")
        }
        guard proto.serverAddress == "\(expected.address):\(expected.port)" else {
            throw VPNManagerError.verificationFailed("serverAddress không khớp")
        }
        guard found.isEnabled else {
            throw VPNManagerError.verificationFailed("cấu hình bị vô hiệu")
        }
        guard let config = proto.providerConfiguration,
              config[TikFlowConstants.configMarkerKey] as? Bool == true,
              config["uuid"] as? String == expected.uuid else {
            throw VPNManagerError.verificationFailed("providerConfiguration sai hoặc cũ")
        }
        return found
    }

    private func inspectEmbeddedExtension() {
        guard let plugins = Bundle.main.builtInPlugInsURL else {
            extensionEmbedded = false
            return
        }
        let url = plugins.appendingPathComponent("TikFlowTunnel.appex")
        guard FileManager.default.fileExists(atPath: url.path), let bundle = Bundle(url: url) else {
            extensionEmbedded = false
            return
        }
        extensionBundleID = bundle.bundleIdentifier
        extensionEmbedded = bundle.bundleIdentifier == TikFlowConstants.tunnelBundleID
    }

    private static func makeProtocol(_ c: TunnelConfiguration) -> NETunnelProviderProtocol {
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = TikFlowConstants.tunnelBundleID
        proto.serverAddress = "\(c.address):\(c.port)"
        var providerConfig = configDictionary(c)
        providerConfig[TikFlowConstants.configMarkerKey] = true
        proto.providerConfiguration = providerConfig
        if #available(iOS 14.0, *) {
            proto.includeAllNetworks = true
            proto.excludeLocalNetworks = true
            proto.enforceRoutes = true
        }
        return proto
    }

    private static func tikFlowManager(in managers: [NETunnelProviderManager]) -> NETunnelProviderManager? {
        managers.first { m in
            guard let proto = m.protocolConfiguration as? NETunnelProviderProtocol,
                  proto.providerBundleIdentifier == TikFlowConstants.tunnelBundleID else { return false }
            if let marker = proto.providerConfiguration?[TikFlowConstants.configMarkerKey] as? Bool {
                return marker
            }
            return true
        }
    }

    private static func permissionError(from error: Error) -> VPNManagerError? {
        let ns = error as NSError
        guard ns.domain == NEVPNErrorDomain,
              let code = NEVPNError.Code(rawValue: ns.code),
              code == .configurationReadWriteFailed || code == .configurationInvalid || code == .configurationStale else {
            return nil
        }
        return .authorizationRequired(error.localizedDescription)
    }

    private static func configDictionary(_ c: TunnelConfiguration) -> [String: Any] {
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
