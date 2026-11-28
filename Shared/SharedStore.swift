import Foundation

struct TunnelMetrics: Codable, Sendable, Equatable {
    var bytesIn: UInt64 = 0
    var bytesOut: UInt64 = 0
    var packetsIn: UInt64 = 0
    var packetsOut: UInt64 = 0
    var rttMs: Double = 0
    var jitterMs: Double = 0
    var lossPct: Double = 0
    var reconnectCount: Int = 0
    var startedAt: Double = 0
    var updatedAt: Double = 0
    var phase: String = "disconnected"
    var lastError: String?

    var downSpeedBps: Double = 0
    var upSpeedBps: Double = 0

    enum CodingKeys: String, CodingKey {
        case bytesIn, bytesOut, packetsIn, packetsOut, rttMs, jitterMs, lossPct
        case reconnectCount, startedAt, updatedAt, phase, lastError, downSpeedBps, upSpeedBps
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bytesIn = (try? c.decode(UInt64.self, forKey: .bytesIn)) ?? 0
        bytesOut = (try? c.decode(UInt64.self, forKey: .bytesOut)) ?? 0
        packetsIn = (try? c.decode(UInt64.self, forKey: .packetsIn)) ?? 0
        packetsOut = (try? c.decode(UInt64.self, forKey: .packetsOut)) ?? 0
        rttMs = (try? c.decode(Double.self, forKey: .rttMs)) ?? 0
        jitterMs = (try? c.decode(Double.self, forKey: .jitterMs)) ?? 0
        lossPct = (try? c.decode(Double.self, forKey: .lossPct)) ?? 0
        reconnectCount = (try? c.decode(Int.self, forKey: .reconnectCount)) ?? 0
        startedAt = (try? c.decode(Double.self, forKey: .startedAt)) ?? 0
        updatedAt = (try? c.decode(Double.self, forKey: .updatedAt)) ?? 0
        phase = (try? c.decode(String.self, forKey: .phase)) ?? "disconnected"
        lastError = try? c.decode(String.self, forKey: .lastError)
        downSpeedBps = (try? c.decode(Double.self, forKey: .downSpeedBps)) ?? 0
        upSpeedBps = (try? c.decode(Double.self, forKey: .upSpeedBps)) ?? 0
    }
}

private final class UserDefaultsBox: @unchecked Sendable {
    let value: UserDefaults
    init(_ value: UserDefaults) { self.value = value }
}

enum SharedStore {
    private static let box = UserDefaultsBox(UserDefaults(suiteName: TikFlowConstants.appGroup) ?? .standard)
    static var defaults: UserDefaults { box.value }

    static func saveConfig(_ config: TunnelConfiguration) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: TikFlowConstants.configKey)
    }

    static func loadConfig() -> TunnelConfiguration? {
        guard let data = defaults.data(forKey: TikFlowConstants.configKey) else { return nil }
        return try? JSONDecoder().decode(TunnelConfiguration.self, from: data)
    }

    static func saveMetrics(_ metrics: TunnelMetrics) {
        guard let data = try? JSONEncoder().encode(metrics) else { return }
        defaults.set(data, forKey: TikFlowConstants.metricsKey)
    }

    static func loadMetrics() -> TunnelMetrics {
        guard let data = defaults.data(forKey: TikFlowConstants.metricsKey),
              let m = try? JSONDecoder().decode(TunnelMetrics.self, from: data) else { return TunnelMetrics() }
        return m
    }

    static func deviceID() -> String {
        if let id = defaults.string(forKey: TikFlowConstants.deviceIDKey),
           id.count >= 8, id.range(of: #"^[A-Za-z0-9_-]{8,64}$"#, options: .regularExpression) != nil {
            return id
        }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.prefix(16)
        defaults.set(id, forKey: TikFlowConstants.deviceIDKey)
        return id
    }
}
