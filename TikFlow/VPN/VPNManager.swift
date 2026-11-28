import Foundation
@preconcurrency import NetworkExtension

enum VPNManagerError: LocalizedError {
    case noConfiguration
    case saveFailed(String)
    case authorizationRequired(String)
    case verificationFailed(String)
    case startFailed(String)
    case messageFailed(String)
    case extensionMissing(String)
    case principalClassInvalid(String)
    case signingInvalid(String)
    case entitlementMissing(String)
    case permissionDenied(String)
    case configurationFailed(String)

    var errorDescription: String? {
        switch self {
        case .noConfiguration: return "Chưa có cấu hình VPN. Vui lòng kiểm tra lại thiết lập."
        case .saveFailed(let m): return "VPN configuration save failed: \(m)"
        case .authorizationRequired(let m): return "iOS cần xác nhận thêm cấu hình VPN: \(m)"
        case .verificationFailed(let m): return "Không xác minh được cấu hình VPN: \(m)"
        case .startFailed(let m): return "Không khởi động được tunnel: \(m)"
        case .messageFailed(let m): return "Không đọc được trạng thái tunnel: \(m)"
        case .extensionMissing(let m): return "Packet Tunnel Extension is missing: \(m)"
        case .principalClassInvalid(let m): return "Principal class của extension sai: \(m)"
        case .signingInvalid(let m): return "Signing của app hoặc extension không hợp lệ: \(m)"
        case .entitlementMissing(let m): return "Network Extension entitlement is missing: \(m)"
        case .permissionDenied(let m): return "VPN authorization was denied or iOS refused to save the configuration: \(m)"
        case .configurationFailed(let m): return "VPN configuration is invalid: \(m)"
        }
    }

    var suggestsOpeningSettings: Bool {
        switch self {
        case .authorizationRequired, .permissionDenied: return true
        default: return false
        }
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
    @Published private(set) var principalClassValid = false
    @Published private(set) var entitlementValid = false
    @Published private(set) var signingValid = false
    @Published private(set) var providerAlive: Bool?
    @Published private(set) var diagnostics: [VPNDiagnosticRecord] = []

    private var manager: NETunnelProviderManager?
    private var isInstalling = false
    private let observerBox = ObserverBox()

    var unifiedState: VPNUnifiedState {
        VPNUnifiedState(setup: setupState, phase: phase)
    }

    var permissionText: String {
        switch setupState {
        case .notConfigured: return "Chưa yêu cầu"
        case .checkingExtension, .checkingEntitlements: return "Đang kiểm tra"
        case .requestingPermission: return "Đang chờ iOS xác nhận"
        case .authorizationRequired: return "Cần người dùng xác nhận"
        case .savingConfiguration, .verifyingConfiguration: return "Đã được cấp, đang lưu"
        case .vpnReady: return "Đã được cấp"
        case .configurationFailed, .permissionDenied: return "iOS từ chối hoặc lưu thất bại"
        case .extensionMissing, .signingInvalid, .entitlementMissing: return "Không đủ điều kiện hệ thống"
        }
    }

    var extensionStatusText: String {
        guard extensionEmbedded else { return "Missing — không tìm thấy appex hoặc sai Bundle ID" }
        guard principalClassValid else { return "Bundle ID đúng nhưng Principal Class sai" }
        return extensionBundleID ?? "Đã nhúng"
    }

    var entitlementStatusText: String {
        entitlementValid ? "Hợp lệ" : "Thiếu packet-tunnel-provider hoặc App Group"
    }

    var signingStatusText: String {
        signingValid ? "Có embedded provisioning profile" : "Không có embedded provisioning profile (unsigned)"
    }

    init() {
        refreshDiagnostics()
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
        if let token = observerBox.statusToken { NotificationCenter.default.removeObserver(token) }
        if let token = observerBox.configToken { NotificationCenter.default.removeObserver(token) }
    }

    @discardableResult
    func checkConfiguration() async -> Bool {
        guard !isInstalling else { return setupState.isReady }
        guard await checkEnvironment() else { return false }
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            let matches = managers.filter(Self.isTikFlowManager)
            if matches.count > 1 {
                for extra in matches.dropFirst() {
                    try? await extra.removeFromPreferences()
                }
                record(step: "removed_duplicate_configurations", detail: "found=\(matches.count) removed=\(matches.count - 1)")
            }
            let found = matches.first
            manager = found
            isConfigurationInstalled = found != nil
            setupState = found != nil ? .vpnReady : .notConfigured
            if found != nil { setupError = nil }
            if let m = found { handle(status: m.connection.status) }
            record(step: "load_all_from_preferences", detail: "found=\(matches.count)")
            return found != nil
        } catch {
            _ = fail(error, step: "load_all_from_preferences")
            return false
        }
    }

    @discardableResult
    func checkEnvironment() async -> Bool {
        setupState = .checkingExtension
        inspectEmbeddedExtension()
        record(step: "check_extension")
        guard extensionEmbedded else {
            setupState = .extensionMissing
            setupError = VPNManagerError.extensionMissing(extensionBundleID ?? "unknown").localizedDescription
            return false
        }
        guard principalClassValid else {
            setupState = .extensionMissing
            setupError = VPNManagerError.principalClassInvalid(extensionStatusText).localizedDescription
            return false
        }

        setupState = .checkingEntitlements
        let profile = Self.embeddedProvisioningData()
        signingValid = profile != nil
        entitlementValid = Self.hasRequiredEntitlements(in: profile) && Self.appGroupIsWritable()
        record(step: "check_entitlements_and_signing")
        guard signingValid else {
            setupState = .signingInvalid
            setupError = VPNManagerError.signingInvalid(signingStatusText).localizedDescription
            return false
        }
        guard entitlementValid else {
            setupState = .entitlementMissing
            setupError = VPNManagerError.entitlementMissing(entitlementStatusText).localizedDescription
            return false
        }
        return true
    }

    func installConfiguration(config: TunnelConfiguration) async throws {
        guard await checkEnvironment() else {
            throw currentEnvironmentError()
        }
        isInstalling = true
        defer { isInstalling = false }
        setupError = nil
        setupState = .requestingPermission
        record(step: "before_save_to_preferences")

        let managers = (try? await NETunnelProviderManager.loadAllFromPreferences()) ?? []
        let matches = managers.filter(Self.isTikFlowManager)
        for extra in matches.dropFirst() {
            try? await extra.removeFromPreferences()
        }
        let target = matches.first ?? NETunnelProviderManager()
        target.protocolConfiguration = Self.makeProtocol(config)
        target.localizedDescription = config.name ?? "TikFlow VPN"
        target.isEnabled = true

        setupState = .savingConfiguration
        do {
            try await target.saveToPreferences()
        } catch {
            throw fail(error, step: "save_to_preferences")
        }
        record(step: "save_to_preferences_success")
        do {
            try await target.loadFromPreferences()
        } catch {
            throw fail(error, step: "load_from_preferences")
        }
        record(step: "load_from_preferences_success")

        setupState = .verifyingConfiguration
        do {
            let verified = try await verifyInstallation(expected: config)
            manager = verified
            isConfigurationInstalled = true
            setupState = .vpnReady
            setupError = nil
            handle(status: verified.connection.status)
            record(step: "verify_installation_success")
        } catch {
            throw fail(error, step: "verify_installation")
        }
    }

    func connect(config: TunnelConfiguration) async throws {
        if !setupState.isReady || manager == nil {
            try await installConfiguration(config: config)
        }
        guard setupState.isReady, let m = manager else {
            throw VPNManagerError.noConfiguration
        }
        lastError = nil
        phase = .connecting

        do {
            try m.connection.startVPNTunnel()
        } catch {
            phase = .failed
            lastError = error.localizedDescription
            throw fail(error, step: "start_vpn_tunnel")
        }
        phase = Self.phase(for: m.connection.status, fallback: .connecting)
        record(step: "start_vpn_tunnel_success")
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
        record(step: "stop_vpn_tunnel")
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

    func refreshDiagnostics() {
        diagnostics = VPNDiagnostics.all()
    }

    func clearDiagnostics() {
        VPNDiagnostics.clear()
        refreshDiagnostics()
    }

    private func verifyInstallation(expected: TunnelConfiguration) async throws -> NETunnelProviderManager {
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        guard let found = managers.first(where: Self.isTikFlowManager) else {
            throw VPNManagerError.verificationFailed("không tìm thấy cấu hình sau khi lưu")
        }
        guard let proto = found.protocolConfiguration as? NETunnelProviderProtocol else {
            throw VPNManagerError.verificationFailed("protocolConfiguration sai")
        }
        guard proto.providerBundleIdentifier == TikFlowConstants.tunnelBundleID else {
            throw VPNManagerError.verificationFailed("providerBundleIdentifier mismatch")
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
            extensionBundleID = nil
            principalClassValid = false
            return
        }
        let url = plugins.appendingPathComponent("TikFlowTunnel.appex")
        guard FileManager.default.fileExists(atPath: url.path), let bundle = Bundle(url: url) else {
            extensionEmbedded = false
            extensionBundleID = nil
            principalClassValid = false
            return
        }
        extensionBundleID = bundle.bundleIdentifier
        extensionEmbedded = extensionBundleID == TikFlowConstants.tunnelBundleID
        let ext = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
        let principal = ext?["NSExtensionPrincipalClass"] as? String ?? ""
        principalClassValid = principal.hasSuffix("PacketTunnelProvider") && principal.contains("TikFlowTunnel")
    }

    private static func embeddedProvisioningData() -> Data? {
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url) { return data }
        return nil
    }

    private static func hasRequiredEntitlements(in profile: Data?) -> Bool {
        guard let profile, let text = String(data: profile, encoding: .isoLatin1) else { return false }
        return text.contains("com.apple.developer.networking.networkextension")
            && text.contains("packet-tunnel-provider")
            && text.contains("com.apple.security.application-groups")
            && text.contains(TikFlowConstants.appGroup)
    }

    private static func appGroupIsWritable() -> Bool {
        let key = "tikflow.diag.group.write"
        SharedStore.defaults.set(true, forKey: key)
        defer { SharedStore.defaults.removeObject(forKey: key) }
        return SharedStore.defaults.bool(forKey: key)
    }

    private static func isTikFlowManager(_ m: NETunnelProviderManager) -> Bool {
        guard let proto = m.protocolConfiguration as? NETunnelProviderProtocol,
              proto.providerBundleIdentifier == TikFlowConstants.tunnelBundleID else { return false }
        if let marker = proto.providerConfiguration?[TikFlowConstants.configMarkerKey] as? Bool {
            return marker
        }
        return true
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

    private func currentEnvironmentError() -> VPNManagerError {
        switch setupState {
        case .extensionMissing:
            if principalClassValid {
                return .extensionMissing(extensionBundleID ?? "unknown")
            }
            return .principalClassInvalid(extensionStatusText)
        case .signingInvalid: return .signingInvalid(signingStatusText)
        case .entitlementMissing: return .entitlementMissing(entitlementStatusText)
        default: return .configurationFailed(setupError ?? "unknown")
        }
    }

    private func fail(_ error: Error, step: String) -> VPNManagerError {
        let mapped: VPNManagerError
        if !extensionEmbedded {
            setupState = .extensionMissing
            mapped = .extensionMissing(extensionBundleID ?? "unknown")
        } else if !principalClassValid {
            setupState = .extensionMissing
            mapped = .principalClassInvalid(extensionStatusText)
        } else if !signingValid {
            setupState = .signingInvalid
            mapped = .signingInvalid(signingStatusText)
        } else if !entitlementValid {
            setupState = .entitlementMissing
            mapped = .entitlementMissing(entitlementStatusText)
        } else {
            let ns = error as NSError
            if ns.domain == NEVPNErrorDomain, ns.code == 5 || ns.code == 1 {
                setupState = .permissionDenied
                mapped = .permissionDenied("domain=\(ns.domain) code=\(ns.code) \(error.localizedDescription)")
            } else {
                setupState = .configurationFailed
                mapped = ns.domain == NEVPNErrorDomain
                    ? .configurationFailed("domain=\(ns.domain) code=\(ns.code) \(error.localizedDescription)")
                    : .saveFailed(error.localizedDescription)
            }
        }
        setupError = mapped.localizedDescription
        lastError = setupError
        record(step: step, error: error, detail: "state=\(setupState.rawValue)")
        refreshDiagnostics()
        return mapped
    }

    private func record(step: String, error: Error? = nil, detail: String? = nil) {
        let entry = VPNDiagnosticRecord(
            step: step,
            appBundleID: Bundle.main.bundleIdentifier ?? "unknown",
            extensionBundleID: extensionBundleID,
            extensionEmbedded: extensionEmbedded,
            principalClassValid: principalClassValid,
            entitlementValid: entitlementValid,
            signingValid: signingValid,
            setupState: setupState.rawValue,
            connectionState: phase.rawValue,
            error: error,
            detail: detail
        )
        VPNDiagnostics.append(entry)
        refreshDiagnostics()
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
