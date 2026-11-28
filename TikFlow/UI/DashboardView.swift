import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var showSettings = false
    @State private var showDataUsage = false

    private var m: TunnelMetrics { state.metrics.metrics }
    private var phase: TunnelPhase { state.vpn.phase }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    statusHeader
                    connectButton
                    speedSection
                    quotaSection
                    SpeedChart(down: state.metrics.downHistory, up: state.metrics.upHistory)
                        .padding(14)
                        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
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
                await state.metrics.measureRTT()
            }
            .background(TFTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("TikFlow VPN")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showDataUsage) { DataUsageView() }
        }
    }

    private var statusHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(phaseColor)
                    .frame(width: 10, height: 10)
                Text(phase.label).font(.headline)
            }
            if phase == .connected {
                Text(durationText).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var connectButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if phase == .connected || phase == .reconnecting {
                state.disconnect()
            } else {
                Task { await state.connect() }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(phase == .connected ? Color.tfDanger.opacity(0.18) : TFTheme.accent(scheme).opacity(0.18))
                    .frame(width: 150, height: 150)
                Circle()
                    .fill(phase == .connected ? Color.tfDanger : TFTheme.accent(scheme))
                    .frame(width: 122, height: 122)
                VStack(spacing: 4) {
                    Image(systemName: phase == .connected ? "power" : "paperplane.fill")
                        .font(.system(size: 30, weight: .semibold))
                    Text(phase == .connected ? "Ngắt" : "Kết nối")
                        .font(.subheadline.bold())
                }
                .foregroundStyle(.white)
                if state.isLoadingConfig || phase == .connecting {
                    ProgressView().tint(.white).offset(y: 56)
                }
            }
        }
        .disabled(state.isLoadingConfig || phase == .connecting || phase == .disconnecting)
        .frame(maxWidth: .infinity)
    }

    private var speedSection: some View {
        VStack(spacing: 8) {
            HStack {
                Image("SpeedGauge").resizable().frame(width: 22, height: 22)
                Text("Hiệu năng").font(.headline)
                Spacer()
            }
            HStack(spacing: 12) {
                metricCard(title: "Ping", value: state.metrics.rttMs > 0 ? String(format: "%.0f ms", state.metrics.rttMs) : "—",
                           color: state.metrics.rttMs > 0 && state.metrics.rttMs < 150 ? .tfSuccess : .tfWarning)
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

    private var statsGrid: some View {
        let totalUsed: UInt64 = state.metrics.serverLive.map { UInt64(max(0, $0.usedBytes)) } ?? (m.bytesIn + m.bytesOut)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Thống kê kết nối").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                statCell("Tổng đã dùng", formatBytes(totalUsed))
                statCell("Download", formatBytes(m.bytesIn))
                statCell("Upload", formatBytes(m.bytesOut))
                statCell("Thời gian", durationText)
                statCell("Packets", "\(m.packetsIn + m.packetsOut)")
                statCell("Reconnects", "\(m.reconnectCount)")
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
            statRow("Endpoint", state.config?.address ?? "vn-hn.cldcode.host:23952")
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
            statRow("Giao thức", "VLESS / \(state.config?.network.rawValue ?? "tcp")")
            statRow("Bảo mật", state.config?.security.rawValue ?? "tls")
            statRow("Trạng thái VPS", state.metrics.serverLive?.active == true ? "Đang kết nối" : "Không có session")
            statRow("Tunnel", m.phase)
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
                Text("Bảo mật").font(.headline)
            }
            statRow("Session", "Keychain · WhenUnlocked")
            statRow("Mã hóa", "TLS 1.2+ · VLESS UUID")
            statRow("DNS", "1.1.1.1 qua tunnel")
            statRow("Giao thức", "Không MITM HTTPS")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private func metricCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 14))
    }

    private func statCell(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.subheadline.weight(.medium))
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
        switch phase {
        case .connected: return .tfSuccess
        case .connecting, .reconnecting: return .tfWarning
        case .error: return .tfDanger
        default: return .tfMuted
        }
    }

    private var activeError: String? {
        if let e = state.configError, !e.isEmpty { return e }
        if let e = state.vpn.lastError, !e.isEmpty { return e }
        if phase == .connected || phase == .reconnecting,
           let e = m.lastError, !e.isEmpty { return e }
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
