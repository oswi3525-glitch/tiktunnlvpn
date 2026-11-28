import Foundation
import SwiftUI

private final class AppStateObserverBox: @unchecked Sendable {
    var token: NSObjectProtocol?
}

@MainActor
final class AppState: ObservableObject {
    @Published var auth = AuthService()
    @Published var vpn = VPNManager()
    @Published var metrics = MetricsStore()
    @Published var config: TunnelConfiguration?
    @Published var configError: String?
    @Published var isLoadingConfig = false
    @Published var uuid: String?

    private let observerBox = AppStateObserverBox()

    init() {
        observerBox.token = NotificationCenter.default.addObserver(
            forName: TikFlowConstants.sessionDidExpire, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.vpn.disconnect()
                self?.metrics.stop()
                self?.uuid = nil
                self?.config = nil
            }
        }
    }

    deinit {
        if let token = observerBox.token {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func onAppear() async {
        await auth.restoreSession()
        if auth.isSignedIn {
            metrics.start()
            await metrics.measureRTT()
            await loadUUID()
        }
    }

    func loadUUID() async {
        uuid = await VPNConfigService().currentUUID()
    }

    func connect() async {
        isLoadingConfig = true
        configError = nil
        defer { isLoadingConfig = false }
        do {
            let cfg = try await VPNConfigService().loadConfiguration()
            config = cfg
            try await vpn.connect(config: cfg)
        } catch {
            configError = error.localizedDescription
        }
    }

    func disconnect() {
        vpn.disconnect()
    }

    func logout() async {
        vpn.disconnect()
        metrics.stop()
        await auth.logout()
        config = nil
    }
}
