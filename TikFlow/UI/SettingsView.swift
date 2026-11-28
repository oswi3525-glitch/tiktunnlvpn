import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var info: String?
    @State private var busy = false

    var body: some View {
        NavigationView {
            List {
                Section("Tài khoản") {
                    HStack { Text("Username"); Spacer(); Text(state.auth.username).foregroundStyle(.secondary) }
                    HStack { Text("Vai trò"); Spacer(); Text(state.auth.role).foregroundStyle(.secondary) }
                    Button("Đăng xuất") {
                        Task {
                            await state.logout()
                            dismiss()
                        }
                    }
                    .foregroundStyle(.tfDanger)
                }
                Section("Kết nối") {
                    HStack { Text("Device ID"); Spacer(); Text(SharedStore.deviceID()).font(.caption2).foregroundStyle(.secondary) }
                    Button {
                        busy = true
                        Task {
                            do {
                                let cfg = try await VPNConfigService().loadConfiguration()
                                info = "Đã tải cấu hình: \(cfg.address):\(cfg.port) · \(cfg.network.rawValue) · \(cfg.security.rawValue)"
                            } catch {
                                info = error.localizedDescription
                            }
                            busy = false
                        }
                    } label: {
                        HStack {
                            Text("Tải lại cấu hình từ server")
                            if busy { Spacer(); ProgressView() }
                        }
                    }
                    if let info { Text(info).font(.caption).foregroundStyle(.secondary) }
                }
                Section("Bảo mật") {
                    Text("Session và token được lưu trong Keychain với thuộc tính WhenUnlockedThisDeviceOnly. Mật khẩu không bao giờ được lưu dưới dạng plaintext.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

extension AuthService {
    var username: String {
        if case .signedIn(_, let u) = state { return u }
        return "—"
    }
    var role: String {
        if case .signedIn(let r, _) = state { return r }
        return "—"
    }
}
