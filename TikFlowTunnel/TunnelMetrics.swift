import Foundation

final class TunnelMetricsCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var bytesIn: UInt64 = 0
    private var bytesOut: UInt64 = 0
    private var packetsIn: UInt64 = 0
    private var packetsOut: UInt64 = 0
    private var prevIn: UInt64 = 0
    private var prevOut: UInt64 = 0
    private var startedAt: Date
    private var reconnectCount: Int = 0
    private var lastError: String?
    private var phase: String = "connecting"

    init() { startedAt = Date() }

    func record(directionIn: Bool, bytes: Int) {
        lock.lock()
        if directionIn {
            bytesIn &+= UInt64(bytes)
            packetsIn &+= 1
        } else {
            bytesOut &+= UInt64(bytes)
            packetsOut &+= 1
        }
        lock.unlock()
    }

    func set(phase: String) {
        lock.lock(); self.phase = phase; lock.unlock()
        publish()
    }

    func set(error: String?) {
        lock.lock(); lastError = error; lock.unlock()
    }

    func noteReconnect() {
        lock.lock(); reconnectCount &+= 1; lock.unlock()
    }

    func resetSession() {
        lock.lock()
        startedAt = Date()
        bytesIn = 0; bytesOut = 0
        packetsIn = 0; packetsOut = 0
        prevIn = 0; prevOut = 0
        lock.unlock()
    }

    func snapshot() -> TunnelMetrics {
        lock.lock()
        defer { lock.unlock() }
        var m = TunnelMetrics()
        m.bytesIn = bytesIn
        m.bytesOut = bytesOut
        m.packetsIn = packetsIn
        m.packetsOut = packetsOut
        m.reconnectCount = reconnectCount
        m.startedAt = startedAt.timeIntervalSince1970
        m.updatedAt = Date().timeIntervalSince1970
        m.phase = phase
        m.lastError = lastError
        let now = Date().timeIntervalSince1970
        let dt = max(now - lastPublishAt, 0.001)
        m.downSpeedBps = Double(bytesIn &- prevIn) / dt
        m.upSpeedBps = Double(bytesOut &- prevOut) / dt
        return m
    }

    private var lastPublishAt = Date().timeIntervalSince1970

    func publish() {
        lock.lock()
        let now = Date().timeIntervalSince1970
        let dt = max(now - lastPublishAt, 0.001)
        let down = Double(bytesIn &- prevIn) / dt
        let up = Double(bytesOut &- prevOut) / dt
        prevIn = bytesIn
        prevOut = bytesOut
        lastPublishAt = now
        var m = TunnelMetrics()
        m.bytesIn = bytesIn; m.bytesOut = bytesOut
        m.packetsIn = packetsIn; m.packetsOut = packetsOut
        m.reconnectCount = reconnectCount
        m.startedAt = startedAt.timeIntervalSince1970
        m.updatedAt = now
        m.phase = phase
        m.lastError = lastError
        m.downSpeedBps = down; m.upSpeedBps = up
        lock.unlock()
        SharedStore.saveMetrics(m)
    }
}
