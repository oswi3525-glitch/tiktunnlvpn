import Foundation
import Network
import NetworkExtension

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var config: TunnelConfiguration?
    private var processor: PacketProcessor?
    private let metrics = TunnelMetricsCollector()
    private var pathMonitor: NWPathMonitor?
    private var watchdogTask: Task<Void, Never>?
    private var lastPath: String = ""
    private var reconnectStartedAt: Date?
    private var restartTask: Task<Void, Never>?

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
        let settings = makeSettings(for: cfg)
        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else { return }
            if let error {
                self.metrics.set(error: error.localizedDescription)
                self.metrics.set(phase: "error")
                completionHandler(error)
                return
            }
            self.metrics.resetSession()
            self.metrics.set(phase: "connected")
            self.processor = PacketProcessor(config: cfg, packetFlow: self.packetFlow, metrics: self.metrics)
            self.processor?.start()
            self.startPathMonitor()
            self.startWatchdog()
            completionHandler(nil)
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
                "rttMs": m.rttMs, "phase": m.phase,
                "reconnectCount": m.reconnectCount, "startedAt": m.startedAt
            ]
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
                    guard !Task.isCancelled else { return }
                    self.reasserting = true
                    self.processor?.stop()
                    guard let cfg = self.config else { return }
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
