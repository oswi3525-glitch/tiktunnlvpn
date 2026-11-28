import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var unlocked = false

    var body: some View {
        Group {
            switch state.auth.state {
            case .signedIn:
                if AppLock.isEnabled && !unlocked {
                    lockedView
                } else {
                    DashboardView()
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
        .task { await state.onAppear() }
        .onChange(of: state.auth.state) { newState in
            guard case .signedIn = newState else {
                unlocked = false
                return
            }
            state.metrics.start()
            Task {
                await state.metrics.measureRTT()
                await state.loadUUID()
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
