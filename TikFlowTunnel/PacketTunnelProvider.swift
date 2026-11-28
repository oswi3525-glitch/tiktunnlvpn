import Foundation
import Network
import NetworkExtension

private final class CompletionBox: @unchecked Sendable {
    let handler: (Error?) -> Void

    init(_ handler: @escaping (Error?) -> Void) {
        self.handler = handler
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var config: TunnelConfiguration?
    private var processor: PacketProcessor?
    private let metrics = TunnelMetricsCollector()
    private var pathMonitor: NWPathMonitor?
    private var watchdogTask: Task<Void, Never>?
    private var lastPath: String = ""
    private var reconnectStartedAt: Date?
    private var restartTask: Task<Void, Never>?
    private var isRestarting = false

    override func startTunnel(options: [String: NSObject]? = nil,
                              completionHandler: @escaping (Error?) -> Void) {
        let proto = protocolConfiguration as? NETunnelProviderProtocol
        do {
            config = try TunnelConfiguration.from(providerConfiguration: proto?.providerConfiguration)
        } catch {
            metrics.set(error: error.localizedDescription)
            metrics.set(phase: "error")
            completionHandler(error)
            return
        }
        guard let cfg = config else {
            completionHandler(TunnelConfigError.invalid("thiếu cấu hình"))
            return
        }
        metrics.set(error: nil)
        metrics.set(phase: "preparing")
        let completion = CompletionBox(completionHandler)
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.validateCore(with: cfg)
            } catch {
                self.metrics.set(error: error.localizedDescription)
                self.metrics.set(phase: "failed")
                completion.handler(error)
                return
            }
            let settings = self.makeSettings(for: cfg)
            self.setTunnelNetworkSettings(settings) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.metrics.set(error: error.localizedDescription)
                    self.metrics.set(phase: "failed")
                    completion.handler(error)
                    return
                }
                self.metrics.resetSession()
                self.metrics.set(phase: "connected")
                self.processor = PacketProcessor(config: cfg, packetFlow: self.packetFlow, metrics: self.metrics)
                self.processor?.start()
                self.startPathMonitor()
                self.startWatchdog()
                completion.handler(nil)
            }
        }
    }

    private func validateCore(with cfg: TunnelConfiguration) async throws {
        let probe = VLESSSession(config: cfg)
        defer { probe.close() }
        guard let ip = IPPacket.ipv4Bytes("1.1.1.1") else { return }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let flag = OnceFlag()
            let task = Task {
                do {
                    try await probe.open(command: .tcp, destination: .ipv4(ip, 443))
                    if flag.claim() { cont.resume() }
                } catch {
                    if flag.claim() { cont.resume(throwing: error) }
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
                task.cancel()
                if flag.claim() {
                    cont.resume(throwing: TunnelConfigError.invalid("Không xác thực được core trong 8 giây"))
                }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        processor?.stop()
        processor = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        restartTask?.cancel()
        restartTask = nil
        reconnectStartedAt = nil
        lastPath = ""
        isRestarting = false
        metrics.set(error: nil)
        metrics.set(phase: "disconnected")
        metrics.publish()
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        let command = (try? JSONSerialization.jsonObject(with: messageData) as? [String: Any])?["cmd"] as? String
        if command == "metrics" {
            let m = metrics.snapshot()
            let dict: [String: Any] = [
                "bytesIn": m.bytesIn, "bytesOut": m.bytesOut,
                "packetsIn": m.packetsIn, "packetsOut": m.packetsOut,
                "rttMs": m.rttMs, "jitterMs": m.jitterMs, "lossPct": m.lossPct,
                "downSpeedBps": m.downSpeedBps, "upSpeedBps": m.upSpeedBps,
                "phase": m.phase, "lastError": m.lastError ?? "",
                "reconnectCount": m.reconnectCount, "startedAt": m.startedAt,
                "updatedAt": m.updatedAt
            ]
            completionHandler?(try? JSONSerialization.data(withJSONObject: dict))
            return
        }
        if command == "ping" {
            let dict: [String: Any] = ["ok": true, "phase": metrics.snapshot().phase]
            completionHandler?(try? JSONSerialization.data(withJSONObject: dict))
            return
        }
        completionHandler?(nil)
    }

    private func makeSettings(for cfg: TunnelConfiguration) -> NEPacketTunnelNetworkSettings {
        let s = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: cfg.address)
        s.mtu = NSNumber(value: cfg.mtu)
        let v4 = NEIPv4Settings(addresses: [IPPacket.tunIPv4], subnetMasks: ["255.255.255.252"])
        v4.includedRoutes = [NEIPv4Route(destinationAddress: "0.0.0.0", subnetMask: "0.0.0.0")]
        s.ipv4Settings = v4

        let v6 = NEIPv6Settings(addresses: [IPPacket.tunIPv6], networkPrefixLengths: [64])
        v6.includedRoutes = [NEIPv6Route(destinationAddress: "::", networkPrefixLength: 0)]
        s.ipv6Settings = v6

        let dns = NEDNSSettings(servers: ["1.1.1.1", "2606:4700:4700::1111"])
        dns.matchDomains = [""]
        s.dnsSettings = dns
        return s
    }

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let statusKey: String
            switch path.status {
            case .satisfied: statusKey = "satisfied"
            case .unsatisfied: statusKey = "unsatisfied"
            case .requiresConnection: statusKey = "requiresConnection"
            @unknown default: statusKey = "unknown"
            }
            let key = "\(statusKey)-\(path.usesInterfaceType(.wifi))-\(path.usesInterfaceType(.cellular))"
            guard let self else { return }
            if self.lastPath.isEmpty { self.lastPath = key; return }
            guard key != self.lastPath else { return }
            self.lastPath = key
            if path.status == .satisfied {
                self.metrics.noteReconnect()
                self.reconnectStartedAt = Date()
                self.metrics.set(phase: "reconnecting")
                self.restartTask?.cancel()
                self.restartTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled, !self.isRestarting else { return }
                    self.isRestarting = true
                    defer {
                        self.isRestarting = false
                        self.restartTask = nil
                    }
                    self.reasserting = true
                    self.processor?.stop()
                    guard let cfg = self.config else {
                        self.reasserting = false
                        return
                    }
                    let p = PacketProcessor(config: cfg, packetFlow: self.packetFlow, metrics: self.metrics)
                    self.processor = p
                    p.start()
                    self.metrics.set(phase: "connected")
                    self.reconnectStartedAt = nil
                    self.reasserting = false
                }
            } else {
                self.restartTask?.cancel()
                self.reconnectStartedAt = self.reconnectStartedAt ?? Date()
                self.metrics.set(phase: "reconnecting")
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.tikflow.pathmonitor"))
    }

    private func startWatchdog() {
        watchdogTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if let started = self.reconnectStartedAt,
                   Date().timeIntervalSince(started) > 30,
                   self.metrics.snapshot().phase == "reconnecting" {
                    self.metrics.set(error: "Không khôi phục được tunnel sau 30s")
                    self.reconnectStartedAt = nil
                }
            }
        }
    }
}

extension PacketTunnelProvider: @unchecked Sendable {}
