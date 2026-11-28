import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var auth = AuthService()
    @Published var vpn = VPNManager()
    @Published var metrics = MetricsStore()
    @Published var config: TunnelConfiguration?
    @Published var configError: String?
    @Published var isLoadingConfig = false

    func onAppear() async {
        await auth.restoreSession()
        if auth.isSignedIn {
            metrics.start()
            await metrics.measureRTT()
        }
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
