import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var unlocked = false

    var body: some View {
        Group {
            switch state.auth.state {
            case .signedIn:
                if AppLock.isEnabled && !unlocked {
                    lockedView
                } else if state.vpn.setupState.isReady {
                    DashboardView()
                } else {
                    VPNSetupView()
                }
            case .authenticating:
                ZStack {
                    TFTheme.background(scheme).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Đang xác thực phiên…").foregroundStyle(.secondary)
                    }
                }
            case .signedOut:
                LoginView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: state.auth.state)
        .onChange(of: state.auth.state) { newState in
            guard case .signedIn = newState else {
                unlocked = false
                return
            }
            guard AppLock.isEnabled else {
                unlocked = true
                return
            }
            unlocked = false
            Task {
                let ok = await AppLock.authenticate(reason: "Mở TikFlow VPN")
                unlocked = ok
            }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                Task {
                    await state.onAppear()
                    if state.auth.isSignedIn { state.metrics.start() }
                }
            case .background:
                state.metrics.stop()
            default:
                break
            }
        }
    }

    private var lockedView: some View {
        ZStack {
            TFTheme.background(scheme).ignoresSafeArea()
            VStack(spacing: 22) {
                Image("ShieldSecure").resizable().scaledToFit().frame(width: 72, height: 72)
                Text("Ứng dụng đang khóa").font(.title2.bold())
                Text("Xác thực để tiếp tục").foregroundStyle(.secondary)
                Button("Mở khóa") {
                    Task { unlocked = await AppLock.authenticate(reason: "Mở TikFlow VPN") }
                }
                .buttonStyle(.tfPrimary)
                .padding(.horizontal, 60)
                Button("Đăng xuất") { Task { await state.logout() } }
                    .foregroundStyle(.tfDanger)
            }
        }
    }
}
