import Foundation
import Combine

@MainActor
final class MetricsManager: ObservableObject {
    @Published var metrics = SharedStore.loadMetrics()
    @Published var serverLive: FriendLive?
    @Published var rttMs: Double = 0
    @Published var jitterMs: Double = 0
    @Published var serverError: String?
    @Published var downHistory: [Double] = Array(repeating: 0, count: 40)
    @Published var upHistory: [Double] = Array(repeating: 0, count: 40)
    @Published var profile: FriendMe?
    @Published var usage: FriendUsage?
    @Published var speedtests: [SpeedtestRecord] = []
    @Published var quotaError: String?
    @Published var vpnStatus: VPNStatusResponse?
    @Published var vpnMetrics: VPNMetricsResponse?
    @Published var apiReachable: Bool?

    private var timer: AnyCancellable?
    private var tick = 0
    private var generation = 0
    private var rttGeneration = 0
    private let api = APIClient.shared

    var apiStatusText: String {
        guard let apiReachable else { return "Chưa kiểm tra" }
        return apiReachable ? "API sẵn sàng" : "API không phản hồi"
    }

    var coreStatusText: String {
        if let error = metrics.lastError, !error.isEmpty { return "Lỗi core" }
        return metrics.phase.isEmpty ? "Chưa khởi tạo" : metrics.phase
    }

    func start() {
        stop()
        let generation = self.generation
        timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                self.metrics = SharedStore.loadMetrics()
                self.downHistory.append(self.metrics.downSpeedBps / 1_000_000)
                self.upHistory.append(self.metrics.upSpeedBps / 1_000_000)
                if self.downHistory.count > 40 { self.downHistory.removeFirst() }
                if self.upHistory.count > 40 { self.upHistory.removeFirst() }
                self.tick += 1
                let tick = self.tick
                Task {
                    guard self.generation == generation else { return }
                    await self.refreshServer()
                    if tick % 5 == 0 { await self.refreshVPNStatus() }
                    if tick % 10 == 0 {
                        await self.refreshVPNMetrics()
                        await self.refreshQuota()
                        await self.measureRTT()
                    }
                }
            }
        Task {
            guard self.generation == generation else { return }
            await self.refreshServer()
            await self.refreshVPNStatus()
            await self.refreshVPNMetrics()
            await self.refreshQuota()
        }
    }

    func stop() {
        generation += 1
        timer?.cancel()
        timer = nil
    }

    func measureRTT() async {
        rttGeneration += 1
        let generation = rttGeneration
        var samples: [Double] = []
        for i in 0..<5 {
            let start = Date()
            do {
                _ = try await api.rawRequest("/api/net/ping?i=\(i)&t=\(Date().timeIntervalSince1970)",
                                            requiresAuth: false, retryOn401: false)
                samples.append(Date().timeIntervalSince(start) * 1000)
            } catch {
                guard self.rttGeneration == generation else { return }
                serverError = error.localizedDescription
                apiReachable = false
                return
            }
        }
        guard samples.count >= 2 else { return }
        let sorted = samples.sorted()
        var sum: Double = 0
        for i in 1..<sorted.count { sum += abs(sorted[i] - sorted[i - 1]) }
        let jitter = sum / Double(sorted.count - 1)
        guard self.rttGeneration == generation else { return }
        rttMs = sorted[sorted.count / 2]
        jitterMs = jitter
        apiReachable = true
        serverError = nil
    }

    func refreshQuota() async {
        let generation = self.generation
        do {
            let me: FriendMe = try await api.request("/api/friend/me", retryOn401: false)
            let u: FriendUsage = try await api.request("/api/friend/usage", retryOn401: false)
            let h: SpeedtestsResponse = try await api.request("/api/friend/speedtests?limit=10", retryOn401: false)
            guard self.generation == generation else { return }
            profile = me
            usage = u
            speedtests = h.tests
            quotaError = nil
            apiReachable = true
        } catch {
            guard self.generation == generation else { return }
            quotaError = error.localizedDescription
            apiReachable = false
        }
    }

    func refreshVPNStatus() async {
        let generation = self.generation
        do {
            let status: VPNStatusResponse = try await api.request("/api/vpn/status", retryOn401: false)
            guard self.generation == generation else { return }
            vpnStatus = status
            apiReachable = status.ok
        } catch {
            guard self.generation == generation else { return }
            apiReachable = false
        }
    }

    func refreshVPNMetrics() async {
        let generation = self.generation
        do {
            let metrics: VPNMetricsResponse = try await api.request("/api/vpn/metrics", retryOn401: false)
            guard self.generation == generation else { return }
            vpnMetrics = metrics
            apiReachable = metrics.ok
        } catch {
            guard self.generation == generation else { return }
            apiReachable = false
        }
    }

    private func refreshServer() async {
        let generation = self.generation
        do {
            let live: FriendLive = try await api.request("/api/friend/live", retryOn401: false)
            guard self.generation == generation else { return }
            serverLive = live
            serverError = nil
            apiReachable = true
        } catch {
            guard self.generation == generation else { return }
            serverError = error.localizedDescription
            apiReachable = false
        }
    }
}

typealias MetricsStore = MetricsManager
