import Foundation
import Combine

@MainActor
final class MetricsStore: ObservableObject {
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

    private var timer: AnyCancellable?
    private var tick = 0
    private let api = APIClient.shared

    func start() {
        stop()
        timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                self.metrics = SharedStore.loadMetrics()
                self.downHistory.append(self.metrics.downSpeedBps / 1_000_000)
                self.upHistory.append(self.metrics.upSpeedBps / 1_000_000)
                if self.downHistory.count > 40 { self.downHistory.removeFirst() }
                if self.upHistory.count > 40 { self.upHistory.removeFirst() }
                self.tick += 1
                Task {
                    await self.refreshServer()
                    if self.tick % 10 == 0 {
                        await self.refreshQuota()
                        await self.measureRTT()
                    }
                }
            }
        Task {
            await self.refreshServer()
            await self.refreshQuota()
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func measureRTT() async {
        var samples: [Double] = []
        for i in 0..<5 {
            let start = Date()
            do {
                _ = try await api.rawRequest("/api/net/ping?i=\(i)&t=\(Date().timeIntervalSince1970)",
                                            requiresAuth: false, retryOn401: false)
                samples.append(Date().timeIntervalSince(start) * 1000)
            } catch {
                serverError = error.localizedDescription
                return
            }
        }
        guard samples.count >= 2 else { return }
        let sorted = samples.sorted()
        rttMs = sorted[sorted.count / 2]
        var sum: Double = 0
        for j in 1..<sorted.count { sum += abs(sorted[j] - sorted[j - 1]) }
        jitterMs = sum / Double(sorted.count - 1)
    }

    func refreshQuota() async {
        do {
            let me: FriendMe = try await api.request("/api/friend/me", retryOn401: false)
            let u: FriendUsage = try await api.request("/api/friend/usage", retryOn401: false)
            let h: SpeedtestsResponse = try await api.request("/api/friend/speedtests?limit=10", retryOn401: false)
            profile = me
            usage = u
            speedtests = h.tests
            quotaError = nil
        } catch {
            quotaError = error.localizedDescription
        }
    }

    private func refreshServer() async {
        do {
            let live: FriendLive = try await api.request("/api/friend/live", retryOn401: false)
            serverLive = live
            serverError = nil
        } catch {
            serverError = error.localizedDescription
        }
    }
}
