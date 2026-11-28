import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var showSettings = false
    @State private var showDataUsage = false
    @State private var showServer = false

    private var m: TunnelMetrics { state.metrics.metrics }
    private var phase: TunnelPhase { state.vpn.phase }

    private var coreReady: Bool {
        m.phase == "connected" && (m.lastError ?? "").isEmpty
    }

    private var displayPhase: TunnelPhase {
        if phase == .connected && !coreReady { return .connecting }
        return phase
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    statusHeader
                    connectButton
                    if let error = state.vpnAuthorizationError {
                        authorizationNotice(error)
                    }
                    speedSection
                    quotaSection
                    SpeedChart(down: state.metrics.downHistory, up: state.metrics.upHistory)
                        .padding(14)
                        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
                    overlayEmptyChart
                    statsGrid
                    serverSection
                    securitySection
                    if let err = activeError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(err).font(.footnote)
                        }
                        .foregroundStyle(.tfDanger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(20)
            }
            .refreshable {
                await state.metrics.refreshQuota()
                await state.metrics.refreshVPNMetrics()
                await state.metrics.measureRTT()
            }
            .background(TFTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("TikFlow VPN")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button { showServer = true } label: {
                            Image(systemName: "server.rack")
                        }
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showDataUsage) { DataUsageView() }
            .sheet(isPresented: $showServer) { ServerView() }
        }
    }

    private var statusHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(phaseColor)
                    .frame(width: 10, height: 10)
                Text(displayPhase.label).font(.headline)
            }
            if phase == .connected && !coreReady {
                Text("iOS đã kết nối; đang chờ Packet Tunnel xác nhận")
                    .font(.caption2).foregroundStyle(.tfWarning)
            }
            if phase.isActive && coreReady {
                Text(durationText).font(.caption).foregroundStyle(.secondary)
            }
            if phase == .waitingForAuthorization {
                Text("iOS sẽ hỏi xác nhận thêm cấu hình VPN")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var connectButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if phase.isActive {
                state.disconnect()
            } else {
                Task { await state.connect() }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(phase.isActive ? Color.tfDanger.opacity(0.18) : TFTheme.accent(scheme).opacity(0.18))
                    .frame(width: 150, height: 150)
                Circle()
                    .fill(phase.isActive ? Color.tfDanger : TFTheme.accent(scheme))
                    .frame(width: 122, height: 122)
                VStack(spacing: 4) {
                    Image(systemName: phase.isActive ? "power" : "paperplane.fill")
                        .font(.system(size: 30, weight: .semibold))
                    Text(phase.isActive ? "Ngắt" : "Kết nối")
                        .font(.subheadline.bold())
                }
                .foregroundStyle(.white)
                if state.isLoadingConfig || phase.isBusy {
                    ProgressView().tint(.white).offset(y: 56)
                }
            }
        }
        .disabled(state.isLoadingConfig || phase.isBusy)
        .frame(maxWidth: .infinity)
    }

    private func authorizationNotice(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(error).font(.footnote).foregroundStyle(.tfWarning)
            Button {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            } label: {
                Label("Mở Settings để kiểm tra quyền VPN", systemImage: "gear")
                    .font(.footnote)
            }
            Button("Đã cấp quyền, thử lại") { Task { await state.connect() } }
                .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 12))
    }

    private var speedSection: some View {
        VStack(spacing: 8) {
            HStack {
                Image("SpeedGauge").resizable().frame(width: 22, height: 22)
                Text("Hiệu năng").font(.headline)
                Spacer()
            }
            HStack(spacing: 10) {
                metricCard(title: "Ping", value: state.metrics.rttMs > 0 ? String(format: "%.0f ms", state.metrics.rttMs) : "—",
                           color: state.metrics.rttMs > 0 && state.metrics.rttMs < 150 ? .tfSuccess : .tfWarning)
                metricCard(title: "Jitter", value: state.metrics.jitterMs > 0 ? String(format: "%.0f ms", state.metrics.jitterMs) : "—",
                           color: TFTheme.accent(scheme))
                metricCard(title: "Download", value: formatSpeed(m.downSpeedBps), color: TFTheme.accent(scheme))
                metricCard(title: "Upload", value: formatSpeed(m.upSpeedBps), color: .tfSuccess)
            }
        }
    }

    private var quotaSection: some View {
        let quota = state.metrics.profile?.user.quotaBytes ?? 0
        let used = state.metrics.usage?.usedBytes ?? (state.metrics.serverLive?.usedBytes ?? 0)
        let remaining = state.metrics.serverLive?.remainingBytes ?? (quota > 0 ? quota - used : 0)
        let pct = quota > 0 ? min(1, max(0, Double(used) / Double(quota))) : 0
        let expired = state.metrics.profile?.user.exhausted ?? false
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image("DataChart").resizable().frame(width: 22, height: 22)
                Text("Dung lượng tài khoản").font(.headline)
                Spacer()
                Button("Chi tiết") { showDataUsage = true }.font(.footnote)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(formatBytes(UInt64(max(0, remaining)))).font(.title2.bold())
                    .foregroundStyle(remaining <= 0 && quota > 0 ? .tfDanger : .tfSuccess)
                Text("còn lại").font(.caption).foregroundStyle(.secondary)
            }
            if quota > 0 {
                ProgressView(value: pct)
                    .tint(pct > 0.9 ? Color.tfDanger : pct > 0.75 ? Color.tfWarning : TFTheme.accent(scheme))
                HStack {
                    Text("Đã dùng \(formatBytes(UInt64(max(0, used)))) / \(formatBytes(UInt64(quota)))")
                    Spacer()
                    Text(String(format: "%.0f%%", pct * 100))
                }
                .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Gói không giới hạn").font(.caption).foregroundStyle(.secondary)
            }
            if expired {
                Text("Tài khoản đã hết hạn hoặc hết dung lượng").font(.caption).foregroundStyle(.tfDanger)
            }
            if let err = state.metrics.quotaError {
                Text(err).font(.caption2).foregroundStyle(.tfWarning)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private var overlayEmptyChart: some View {
        if m.packetsIn + m.packetsOut == 0 {
            Text("Biểu đồ tốc độ sẽ hiển thị khi có lưu lượng thật đi qua tunnel")
                .font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var statsGrid: some View {
        let totalUsed = m.bytesIn + m.bytesOut
        let serverUsed = UInt64(max(0, state.metrics.vpnMetrics?.usedBytes
                                    ?? state.metrics.serverLive?.usedBytes
                                    ?? 0))
        return VStack(alignment: .leading, spacing: 10) {
            Text("Thống kê kết nối").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                statCell("Tổng đã dùng (server)", formatBytes(serverUsed))
                statCell("Download (device)", formatBytes(m.bytesIn))
                statCell("Upload (device)", formatBytes(m.bytesOut))
                statCell("Tổng device", formatBytes(totalUsed))
                statCell("Thời gian", durationText)
                statCell("Packets", "\(m.packetsIn + m.packetsOut)")
                statCell("Reconnects", "\(m.reconnectCount)")
                statCell("Core", state.metrics.coreStatusText)
            }
        }
        .padding(14)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image("GatewayIllustration")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .cornerRadius(12)
            HStack {
                Image("ServerNode").resizable().frame(width: 22, height: 22)
                Text("Thông tin server").font(.headline)
            }
            statRow("Tên máy chủ", state.config?.name ?? state.metrics.vpnStatus?.mode ?? "—")
            statRow("Endpoint", state.config.map { "\($0.address):\($0.port)" } ?? state.metrics.vpnStatus?.publicEndpoint ?? "—")
            HStack {
                Text("UUID của bạn").foregroundStyle(.secondary)
                Spacer()
                Text(shortUUID).lineLimit(1).minimumScaleFactor(0.7)
                Button {
                    if let uuid = state.uuid { UIPasteboard.general.string = uuid }
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .disabled(state.uuid == nil)
            }
            .font(.footnote)
            statRow("Giao thức", "VLESS / \(state.config?.network.rawValue.uppercased() ?? "—")")
            statRow("Bảo mật", (state.config?.security == .tls ? "TLS" : "Không mã hóa"))
            statRow("Trạng thái API", state.metrics.apiStatusText)
            statRow("Trạng thái VPS", state.metrics.vpnStatus?.serverReady == true ? "Sẵn sàng" : "Không xác minh")
            statRow("VPN Setup", state.vpn.setupState.label)
            statRow("Tunnel", state.metrics.vpnMetrics?.active == true ? "Có lưu lượng" : "Chưa có lưu lượng")
            statRow("Core", state.metrics.coreStatusText)
            statRow("Core phản hồi", state.vpn.providerAlive == true ? "Có" : "Chưa xác minh")
            if let err = state.metrics.serverError {
                Text(err).font(.caption2).foregroundStyle(.tfWarning)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var securitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image("ShieldSecure").resizable().frame(width: 22, height: 22)
                Text("Bảo mật & giới hạn").font(.headline)
            }
            statRow("Session", "Keychain · WhenUnlocked")
            statRow("API", "HTTP (máy chủ chưa có TLS)")
            statRow("VLESS", "UUID riêng · TCP plaintext")
            statRow("DNS", "1.1.1.1 qua tunnel")
            statRow("Giới hạn", "ICMP chưa được chuyển tiếp")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private func metricCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .padding(8)
        .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 12))
    }

    private func statCell(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(v).font(.subheadline.weight(.medium)).lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 10))
    }

    private func statRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.footnote)
    }

    private var phaseColor: Color {
        switch displayPhase {
        case .connected: return .tfSuccess
        case .connecting, .reasserting, .preparing, .waitingForAuthorization: return .tfWarning
        case .failed: return .tfDanger
        default: return .tfMuted
        }
    }

    private var activeError: String? {
        if let e = state.configError, !e.isEmpty { return e }
        if let e = state.vpn.lastError, !e.isEmpty { return e }
        if phase.isActive, let e = m.lastError, !e.isEmpty { return e }
        return nil
    }

    private var shortUUID: String {
        guard let uuid = state.uuid, uuid.count > 12 else { return "—" }
        return String(uuid.prefix(8)) + "…" + String(uuid.suffix(4))
    }

    private var durationText: String {
        guard m.startedAt > 0 else { return "—" }
        let s = max(0, Date().timeIntervalSince1970 - m.startedAt)
        return String(format: "%02d:%02d:%02d", Int(s) / 3600, (Int(s) / 60) % 60, Int(s) % 60)
    }

    private func formatSpeed(_ bps: Double) -> String {
        let mbps = bps / 1_000_000
        return mbps >= 1 ? String(format: "%.1f Mb/s", mbps) : String(format: "%.0f KB/s", bps / 1000)
    }

    private func formatBytes(_ b: UInt64) -> String {
        let d = Double(b)
        if d >= 1e9 { return String(format: "%.2f GB", d / 1e9) }
        if d >= 1e6 { return String(format: "%.1f MB", d / 1e6) }
        if d >= 1e3 { return String(format: "%.0f KB", d / 1e3) }
        return "\(b) B"
    }
}
