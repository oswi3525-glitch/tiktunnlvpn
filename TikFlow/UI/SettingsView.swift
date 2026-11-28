import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("tikflow.theme") private var theme = "dark"
    @State private var info: String?
    @State private var busy = false
    @State private var showPinInput = false
    @State private var pinInput = ""
    @State private var pinError: String?

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Giao diện")) {
                    Picker("Chủ đề", selection: $theme) {
                        Text("Tối").tag("dark")
                        Text("Sáng").tag("light")
                        Text("Hệ thống").tag("system")
                    }
                    .pickerStyle(.segmented)
                }
                Section(header: Text("Tài khoản")) {
                    HStack { Text("Username"); Spacer(); Text(username).foregroundStyle(.secondary) }
                    HStack { Text("Vai trò"); Spacer(); Text(role).foregroundStyle(.secondary) }
                    HStack { Text("Phiên bản"); Spacer(); Text(appVersion).foregroundStyle(.secondary) }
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
                                let cfg = try await VPNConfigurationProvider().loadConfiguration()
                                await MainActor.run {
                                    state.config = cfg
                                    state.uuid = cfg.uuid
                                }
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
                    Toggle("Khóa app bằng Face ID / PIN", isOn: Binding(
                        get: { AppLock.isEnabled },
                        set: { AppLock.setEnabled($0) }
                    ))
                    Text("Session và token được lưu trong Keychain với thuộc tính WhenUnlockedThisDeviceOnly. Mật khẩu không bao giờ được lưu dưới dạng plaintext.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(header: Text("Certificate pinning")) {
                    let pins = PinningStore.shared.hashes()
                    if pins.isEmpty {
                        Text("Chưa có pin. TLS vẫn xác thực bằng hệ thống.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(pins, id: \.self) { hash in
                            HStack {
                                Text(hash.prefix(16) + "…").font(.caption2)
                                Spacer()
                                Button("Xóa") { PinningStore.shared.remove(hash: hash) }
                            }
                        }
                    }
                    Button("Thêm SHA-256 public key") { showPinInput = true }
                    if let pinError { Text(pinError).font(.caption2).foregroundStyle(.tfDanger) }
                    Text("Pin là SHA-256 của public key lấy từ certificate. Khi có pin, handshake VLESS TLS chỉ thành công nếu khớp. API hiện dùng HTTP nên pin không áp dụng cho API.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Thêm pin", isPresented: $showPinInput) {
                TextField("SHA-256 hex (64 ký tự)", text: $pinInput)
                Button("Hủy", role: .cancel) { pinInput = "" }
                Button("Lưu") {
                    do {
                        try PinningStore.shared.add(hash: pinInput)
                        pinInput = ""
                        pinError = nil
                    } catch {
                        pinError = error.localizedDescription
                    }
                }
            } message: {
                Text("Dán hash SHA-256 của public key certificate server.")
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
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
