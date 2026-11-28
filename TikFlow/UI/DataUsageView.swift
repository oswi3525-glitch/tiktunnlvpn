import SwiftUI

struct DataUsageView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var refreshing = false

    private var user: FriendUser? { state.metrics.profile?.user }
    private var used: Int64 { state.metrics.usage?.usedBytes ?? 0 }
    private var quota: Int64 { user?.quotaBytes ?? 0 }
    private var remaining: Int64 {
        state.metrics.serverLive?.remainingBytes ?? (quota > 0 ? quota - used : 0)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    summary
                    breakdown
                    history
                }
                .padding(20)
            }
            .background(TFTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("Dung lượng")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button {
                            refreshing = true
                            Task {
                                await state.metrics.refreshQuota()
                                refreshing = false
                            }
                        } label: {
                            if refreshing { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                        }
                        Button("Done") { dismiss() }
                    }
                }
            }
            .task { await state.metrics.refreshQuota() }
        }
    }

    private var summary: some View {
        VStack(spacing: 12) {
            Image("DataChart").resizable().scaledToFit().frame(width: 56, height: 56)
            Text(user?.displayName ?? "Tài khoản").font(.title3.bold())
            HStack(spacing: 24) {
                VStack {
                    Text(bytes(remaining)).font(.system(size: 22, weight: .bold)).foregroundStyle(.tfSuccess)
                    Text("Còn lại").font(.caption2).foregroundStyle(.secondary)
                }
                VStack {
                    Text(bytes(used)).font(.system(size: 22, weight: .bold)).foregroundStyle(TFTheme.accent(scheme))
                    Text("Đã dùng").font(.caption2).foregroundStyle(.secondary)
                }
                VStack {
                    Text(quota > 0 ? bytes(quota) : "∞").font(.system(size: 22, weight: .bold))
                    Text("Tổng gói").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if quota > 0 {
                let pct = min(1, max(0, Double(used) / Double(quota)))
                ProgressView(value: pct).tint(pct > 0.9 ? Color.tfDanger : TFTheme.accent(scheme))
            }
            if let expiry = user?.expiresAt {
                Text("Hết hạn: \(expiry)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 18))
    }

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bảng tính dung lượng").font(.headline)
            row("Download", bytes(user?.usedDownload ?? 0))
            row("Upload", bytes(user?.usedUpload ?? 0))
            row("Tổng máy chủ", bytes(used))
            row("Tunnel nhận", bytes(Int64(state.metrics.metrics.bytesIn)))
            row("Tunnel gửi", bytes(Int64(state.metrics.metrics.bytesOut)))
            row("Gói", quota > 0 ? bytes(quota) : "Không giới hạn")
            if let err = state.metrics.quotaError {
                Text(err).font(.caption2).foregroundStyle(.tfWarning)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TFTheme.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lịch sử đo tốc độ").font(.headline)
            if state.metrics.speedtests.isEmpty {
                Text("Chưa có bài test nào từ tài khoản này.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(state.metrics.speedtests, id: \.ts) { test in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(test.ts).font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text(test.mode).font(.caption2)
                            if test.verified == false {
                                Text("chưa xác minh").font(.caption2).foregroundStyle(.tfWarning)
                            }
                        }
                        HStack {
                            Text(String(format: "%.0f ms", test.pingMs))
                            Text(String(format: "↓ %.1f Mbps", test.downloadMbps)).foregroundStyle(TFTheme.accent(scheme))
                            Text(String(format: "↑ %.1f Mbps", test.uploadMbps)).foregroundStyle(.tfSuccess)
                            Spacer()
                            Text(bytes(Int64(test.bytesUsed))).foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                    .padding(10)
                    .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .font(.footnote)
    }

    private func bytes(_ value: Int64) -> String {
        let d = Double(max(0, value))
        if d >= 1e9 { return String(format: "%.2f GB", d / 1e9) }
        if d >= 1e6 { return String(format: "%.1f MB", d / 1e6) }
        if d >= 1e3 { return String(format: "%.0f KB", d / 1e3) }
        return "\(max(0, value)) B"
    }
}
