import SwiftUI

struct ServerView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summary
                    details
                    limitations
                }
                .padding(20)
            }
            .background(TFTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("Server")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await state.metrics.refreshVPNStatus()
                await state.metrics.refreshVPNMetrics()
            }
        }
    }

    private var summary: some View {
        VStack(spacing: 10) {
            Image("ServerNode").resizable().scaledToFit().frame(width: 52, height: 52)
            Text(state.config?.name ?? "TikFlow Server").font(.title3.bold())
            Text(state.config.map { "\($0.address):\($0.port)" } ?? "—")
                .font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 20) {
                VStack {
                    Text(state.metrics.apiStatusText).font(.footnote.bold())
                    Text("API").font(.caption2).foregroundStyle(.secondary)
                }
                VStack {
                    Text(state.metrics.coreStatusText).font(.footnote.bold())
                    Text("Core").font(.caption2).foregroundStyle(.secondary)
                }
                VStack {
                    Text(state.vpn.setupState.label).font(.footnote.bold())
                    Text("VPN Setup").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Thông số thực").font(.headline)
            row("Giao thức", "VLESS / \(state.config?.network.rawValue.uppercased() ?? "—")")
            row("Bảo mật", state.config?.security == .tls ? "TLS" : "Không mã hóa")
            row("Server sẵn sàng", boolText(state.metrics.vpnStatus?.serverReady))
            row("Tài khoản sẵn sàng", boolText(state.metrics.vpnStatus?.accountReady))
            row("Có lưu lượng (server)", boolText(state.metrics.vpnMetrics?.active))
            row("Chế độ", state.metrics.vpnStatus?.mode ?? "—")
            row("Endpoint công khai", state.metrics.vpnStatus?.publicEndpoint ?? "—")
            row("Đã dùng", formatBytes(state.metrics.vpnMetrics?.usedBytes ?? 0))
            row("Còn lại", formatBytes(state.metrics.vpnMetrics?.remainingBytes ?? 0))
            row("Lần có traffic", state.metrics.vpnMetrics?.lastTrafficAt ?? "—")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var limitations: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Giới hạn đo được").font(.headline)
            Text("Chỉ số server là dữ liệu server quan sát được. Metrics từ thiết bị (byte, packets, tốc độ) lấy từ Packet Tunnel qua App Group.")
            Text("Server không đo được CPU/RAM của iPhone, packet loss của Network Extension hay hóa đơn nhà mạng.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.footnote)
    }

    private func boolText(_ value: Bool?) -> String {
        guard let value else { return "Không có dữ liệu" }
        return value ? "Có" : "Không"
    }

    private func formatBytes(_ value: Int64) -> String {
        let d = Double(max(0, value))
        if d >= 1e9 { return String(format: "%.2f GB", d / 1e9) }
        if d >= 1e6 { return String(format: "%.1f MB", d / 1e6) }
        if d >= 1e3 { return String(format: "%.0f KB", d / 1e3) }
        return "\(max(0, value)) B"
    }
}
