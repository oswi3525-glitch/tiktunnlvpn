import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Group {
            switch state.auth.state {
            case .signedIn:
                DashboardView()
            case .authenticating:
                ZStack {
                    Color.tfBackground.ignoresSafeArea()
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
    }
}
