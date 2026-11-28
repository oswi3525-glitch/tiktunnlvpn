import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var info: String?
    @State private var busy = false

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Tài khoản")) {
                    HStack { Text("Username"); Spacer(); Text(username).foregroundStyle(.secondary) }
                    HStack { Text("Vai trò"); Spacer(); Text(role).foregroundStyle(.secondary) }
                    Button("Đăng xuất") {
                        Task {
                            await state.logout()
                            dismiss()
                        }
                    }
                    .foregroundStyle(.tfDanger)
                }
                Section(header: Text("Kết nối")) {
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
                Section(header: Text("Bảo mật")) {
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

    private var username: String {
        if case .signedIn(_, let u) = state.auth.state { return u }
        return "—"
    }

    private var role: String {
        if case .signedIn(let r, _) = state.auth.state { return r }
        return "—"
    }
}
