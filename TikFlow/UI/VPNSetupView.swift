import SwiftUI
import UIKit

struct VPNSetupView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var setup: VPNManager { state.vpn }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    statusPanel
                    stepsPanel
                    if let error = state.configError ?? setup.setupError {
                        errorPanel(error)
                    }
                    instructionsPanel
                    actions
                }
                .padding(20)
            }
            .background(TFTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("VPN Setup")
            .task { await state.prepareSetup() }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image("ShieldSecure")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
            Text("Thiết lập VPN")
                .font(.title2.bold())
            Text("TikFlow cần được cấp quyền thêm cấu hình VPN vào iPhone để có thể thiết lập kết nối an toàn.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var statusPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trạng thái hiện tại").font(.headline)
            statusRow("Cấu hình VPN", setup.setupState.label, color: setup.setupState.isReady ? .tfSuccess : .tfWarning)
            statusRow("Quyền hệ thống", setup.permissionText, color: setup.setupState.isReady ? .tfSuccess : .tfWarning)
            statusRow("Packet Tunnel Extension", setup.extensionStatusText,
                      color: setup.extensionEmbedded ? .tfSuccess : .tfDanger)
            statusRow("Kết nối", setup.phase.label, color: .tfMuted)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var stepsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Các bước thiết lập").font(.headline)
            step(1, "Đăng nhập tài khoản TikFlow", done: state.auth.isSignedIn)
            step(2, "iOS xác nhận cho phép thêm VPN", done: permissionGranted)
            step(3, "Lưu cấu hình vào hệ thống", done: configurationSaved)
            step(4, "Xác minh cấu hình thuộc TikFlow", done: setup.setupState.isReady)
            step(5, "Sẵn sàng nhấn Connect", done: setup.setupState.isReady)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var instructionsPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nếu iOS không hiển thị hộp thoại").font(.headline)
            Text("1. Mở Settings trên iPhone.")
            Text("2. Chọn General → VPN & Device Management → VPN.")
            Text("3. Kiểm tra mục TikFlow VPN và cho phép ứng dụng thêm cấu hình.")
            Text("4. Quay lại TikFlow và nhấn Check Again.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 14))
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                Task { await state.installVPN() }
            } label: {
                HStack {
                    if setup.setupState.isBusy || state.isLoadingConfig {
                        ProgressView().tint(.white)
                    }
                    Text(setup.setupState.isReady ? "Cấu hình đã sẵn sàng" : "Add VPN Configuration")
                        .bold()
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.tfPrimary)
            .disabled(setup.setupState.isBusy || state.isLoadingConfig || !setup.extensionEmbedded)

            HStack(spacing: 10) {
                Button("Check Again") {
                    Task { await state.recheckSetup() }
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)

                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)
            }
        }
    }

    private func errorPanel(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(error).font(.footnote)
        }
        .foregroundStyle(.tfDanger)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 12))
    }

    private func statusRow(_ title: String, _ value: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.footnote)
    }

    private func step(_ number: Int, _ text: String, done: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(done ? .tfSuccess : .tfMuted)
            Text(text).font(.footnote)
            Spacer()
        }
    }

    private var permissionGranted: Bool {
        switch setup.setupState {
        case .savingConfiguration, .vpnReady: return true
        default: return false
        }
    }

    private var configurationSaved: Bool {
        setup.isConfigurationInstalled && setup.setupState == .vpnReady
    }
}
