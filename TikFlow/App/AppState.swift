import Foundation
import SwiftUI

private final class AppStateObserverBox: @unchecked Sendable {
    var token: NSObjectProtocol?
}

@MainActor
final class AppState: ObservableObject {
    @Published var auth = AuthService()
    @Published var vpn = VPNManager()
    @Published var metrics = MetricsManager()
    @Published var config: TunnelConfiguration?
    @Published var setupConfig: TunnelConfiguration?
    @Published var configError: String?
    @Published var isLoadingConfig = false
    @Published var uuid: String?
    @Published var vpnAuthorizationError: String?

    private let observerBox = AppStateObserverBox()
    private var connectGeneration = 0
    private var setupGeneration = 0
    private var didStartSession = false

    init() {
        observerBox.token = NotificationCenter.default.addObserver(
            forName: TikFlowConstants.sessionDidExpire, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.vpn.disconnect()
                self?.metrics.stop()
                self?.didStartSession = false
                self?.uuid = nil
                self?.config = nil
                self?.setupConfig = nil
            }
        }
    }

    deinit {
        if let token = observerBox.token {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func onAppear() async {
        await vpn.checkConfiguration()
        guard !didStartSession else { return }
        await auth.restoreSession()
        if auth.isSignedIn {
            startSessionServices()
        }
    }

    func login(username: String, password: String) async {
        await auth.login(username: username, password: password)
        if auth.isSignedIn {
            startSessionServices()
        }
    }

    private func startSessionServices() {
        didStartSession = true
        metrics.start()
        Task {
            await metrics.measureRTT()
            await loadUUID()
        }
    }

    func loadUUID() async {
        uuid = await VPNConfigurationProvider().currentUUID()
    }

    func prepareSetup() async {
        setupGeneration += 1
        let generation = setupGeneration
        await vpn.checkConfiguration()
        guard !vpn.setupState.isReady else { return }
        await loadSetupConfiguration(generation: generation)
    }

    func recheckSetup() async {
        setupGeneration += 1
        let generation = setupGeneration
        await vpn.checkConfiguration()
        guard !vpn.setupState.isReady else { return }
        await loadSetupConfiguration(generation: generation)
    }

    private func loadSetupConfiguration(generation: Int) async {
        isLoadingConfig = true
        configError = nil
        defer {
            if generation == setupGeneration { isLoadingConfig = false }
        }
        do {
            let cfg = try await VPNConfigurationProvider().loadConfiguration()
            guard generation == setupGeneration else { return }
            setupConfig = cfg
        } catch {
            guard generation == setupGeneration else { return }
            configError = error.localizedDescription
        }
    }

    func installVPN() async {
        setupGeneration += 1
        let generation = setupGeneration
        configError = nil
        do {
            let cfg: TunnelConfiguration
            if let cached = setupConfig {
                cfg = cached
            } else {
                cfg = try await VPNConfigurationProvider().loadConfiguration()
            }
            guard generation == setupGeneration else { return }
            setupConfig = cfg
            try await vpn.installConfiguration(config: cfg)
        } catch {
            guard generation == setupGeneration else { return }
            configError = error.localizedDescription
        }
    }

    func connect() async {
        connectGeneration += 1
        let generation = connectGeneration
        isLoadingConfig = true
        configError = nil
        vpnAuthorizationError = nil
        defer {
            if generation == connectGeneration { isLoadingConfig = false }
        }
        do {
            let cfg = try await VPNConfigurationProvider().loadConfiguration()
            guard generation == connectGeneration else { return }
            config = cfg
            setupConfig = cfg
            do {
                try await vpn.connect(config: cfg)
                if vpn.phase == .connected {
                    await vpn.probeProvider()
                }
            } catch let error as VPNManagerError where error.suggestsOpeningSettings {
                vpnAuthorizationError = error.localizedDescription
                configError = nil
            }
        } catch {
            guard generation == connectGeneration else { return }
            configError = error.localizedDescription
        }
    }

    func disconnect() {
        vpn.disconnect()
    }

    func logout() async {
        connectGeneration += 1
        setupGeneration += 1
        vpn.disconnect()
        metrics.stop()
        didStartSession = false
        await auth.logout()
        config = nil
        setupConfig = nil
        uuid = nil
        vpnAuthorizationError = nil
    }
}
