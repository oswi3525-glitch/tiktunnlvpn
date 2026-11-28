import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var state: AppState
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false

    var body: some View {
        ZStack {
            Color.tfBackground.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(.tfAccent)
                    Text("TikFlow VPN").font(.largeTitle.bold())
                    Text("Đăng nhập để tiếp tục").foregroundStyle(.secondary)
                }

                VStack(spacing: 14) {
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.tfStyle)
                    SecureField("Password", text: $password)
                        .textFieldStyle(.tfStyle)
                    if let err = state.auth.lastError {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.tfDanger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button {
                        busy = true
                        Task {
                            await state.auth.login(username: username, password: password)
                            busy = false
                        }
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? "Đang xác thực…" : "Login").bold()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.tfPrimary)
                    .disabled(busy || username.isEmpty || password.isEmpty)
                }
                .padding(22)
                .background(.tfPanel, in: RoundedRectangle(cornerRadius: 18))

                Text("Phiên được lưu trong Keychain. Mật khẩu không bao giờ được lưu.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(.horizontal, 24)
        }
    }
}
