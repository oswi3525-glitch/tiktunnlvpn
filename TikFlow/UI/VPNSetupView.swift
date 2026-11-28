import SwiftUI
import UIKit

struct VPNSetupView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var showDiagnostics = false

    private var setup: VPNManager { state.vpn }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    statusPanel
                    stepsPanel
                    if let error = setup.setupError ?? state.configError {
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
            .sheet(isPresented: $showDiagnostics) { diagnosticsSheet }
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
            Text("Trạng thái thực tế").font(.headline)
            statusRow("Tổng hợp", setup.unifiedState.label, color: .tfAccent)
            statusRow("Extension", setup.extensionStatusText, color: setup.extensionEmbedded && setup.principalClassValid ? .tfSuccess : .tfDanger)
            statusRow("Entitlement", setup.entitlementStatusText, color: setup.entitlementValid ? .tfSuccess : .tfDanger)
            statusRow("Signing", setup.signingStatusText, color: setup.signingValid ? .tfSuccess : .tfDanger)
            statusRow("Quyền VPN", setup.permissionText, color: setup.setupState.isReady ? .tfSuccess : .tfWarning)
            statusRow("Cấu hình", setup.setupState.label, color: setup.setupState.isReady ? .tfSuccess : .tfWarning)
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
            step(2, "Extension và Principal Class hợp lệ", done: setup.extensionEmbedded && setup.principalClassValid)
            step(3, "Entitlement và Signing hợp lệ", done: setup.entitlementValid && setup.signingValid)
            step(4, "iOS xác nhận cho phép thêm VPN", done: setup.setupState.isReady)
            step(5, "Lưu và xác minh cấu hình TikFlow", done: setup.setupState.isReady)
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
            Text("Lưu ý: IPA phải được ký bằng profile có packet-tunnel-provider. IPA unsigned sẽ bị iOS từ chối với lỗi permission denied.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            if !setup.setupState.isReady {
                Button {
                    Task { await state.installVPN() }
                } label: {
                    HStack {
                        if setup.setupState.isBusy || state.isLoadingConfig {
                            ProgressView().tint(.white)
                        }
                        Text("Add VPN Configuration").bold()
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.tfPrimary)
                .disabled(setup.setupState.isBusy || state.isLoadingConfig)
            }

            HStack(spacing: 10) {
                Button("Retry Setup") {
                    Task { await state.installVPN() }
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)

                Button("Check Again") {
                    Task { await state.recheckSetup() }
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)

                Button("View Diagnostic Details") {
                    setup.refreshDiagnostics()
                    showDiagnostics = true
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
            Text(value).lineLimit(2).minimumScaleFactor(0.7)
                .multilineTextAlignment(.trailing)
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

    private var diagnosticsSheet: some View {
        NavigationStack {
            List {
                if setup.diagnostics.isEmpty {
                    Text("Chưa có bản ghi chẩn đoán.").foregroundStyle(.secondary)
                } else {
                    ForEach(setup.diagnostics) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(record.step).font(.caption.bold())
                                Spacer()
                                Text(record.timestamp, style: .time).font(.caption2)
                            }
                            Text("state=\(record.setupState) connection=\(record.connectionState)")
                                .font(.caption2).foregroundStyle(.secondary)
                            Text("app=\(record.appBundleID) ext=\(record.extensionBundleID ?? "—")")
                                .font(.caption2).foregroundStyle(.secondary)
                            Text("embedded=\(record.extensionEmbedded) principal=\(record.principalClassValid) entitlement=\(record.entitlementValid) signing=\(record.signingValid)")
                                .font(.caption2).foregroundStyle(.secondary)
                            if let domain = record.errorDomain {
                                Text("error domain=\(domain) code=\(record.errorCode ?? -1)")
                                    .font(.caption2).foregroundStyle(.tfDanger)
                            }
                            if let detail = record.detail {
                                Text(detail).font(.caption2).foregroundStyle(.tfWarning)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button("Xóa bản ghi") { setup.clearDiagnostics() }
                        .foregroundStyle(.tfDanger)
                }
            }
            .navigationTitle("Diagnostic Details")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showDiagnostics = false }
                }
            }
        }
    }
}
