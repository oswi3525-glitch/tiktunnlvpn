import Foundation
import Darwin
import NetworkExtension

actor PacketProcessor {
    private let config: TunnelConfiguration
    private let packetFlow: NEPacketTunnelFlow
    private let metrics: TunnelMetricsCollector
    private var tcpFlows: [String: TCPFlow] = [:]
    private var udpFlows: [String: UDPFlow] = [:]
    private var readTask: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?
    private var cleanupTask: Task<Void, Never>?

    init(config: TunnelConfiguration, packetFlow: NEPacketTunnelFlow, metrics: TunnelMetricsCollector) {
        self.config = config
        self.packetFlow = packetFlow
        self.metrics = metrics
    }

    func start() {
        readTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let (packets, _) = await self.readPackets()
                for packet in packets { await self.handle(packet) }
            }
        }
        publishTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self.metrics.publish()
            }
        }
        cleanupTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                await self.evictIdle()
            }
        }
    }

    func stop() {
        readTask?.cancel(); publishTask?.cancel(); cleanupTask?.cancel()
        for (_, f) in tcpFlows { Task { await f.close() } }
        for (_, f) in udpFlows { Task { await f.close() } }
        tcpFlows.removeAll(); udpFlows.removeAll()
    }

    private func readPackets() async -> ([Data], [NSNumber]) {
        await withCheckedContinuation { (cont: CheckedContinuation<([Data], [NSNumber]), Never>) in
            packetFlow.readPackets { packets, protocols in
                cont.resume(returning: (packets, protocols))
            }
        }
    }

    private func inject(_ packet: Data) {
        let family = packet.first.map { $0 >> 4 == 6 ? AF_INET6 : AF_INET } ?? AF_INET
        packetFlow.writePackets([packet], withProtocols: [NSNumber(value: family)])
        metrics.record(directionIn: true, bytes: packet.count)
    }

    private func handle(_ packet: Data) async {
        metrics.record(directionIn: false, bytes: packet.count)
        let parsed: ParsedPacket
        do { parsed = try IPPacket.parse(packet) } catch { return }

        switch parsed.proto {
        case .tcp:
            guard let seg = try? TCPSegment.parse(parsed.payload) else { return }
            let key = "\(IPPacket.ipString(parsed.sourceIP)):\(seg.srcPort)->\(IPPacket.ipString(parsed.destinationIP)):\(seg.dstPort)"
            let flow: TCPFlow
            if let existing = tcpFlows[key] {
                flow = existing
            } else {
                flow = TCPFlow(config: config, parsed: parsed, segment: seg,
                               sendPacket: { [weak self] p in self?.inject(p) },
                               onBytes: { _, _ in })
                tcpFlows[key] = flow
            }
            await flow.handleClient(seg)
            if seg.flags & TCPSegment.fin != 0 || seg.flags & TCPSegment.rst != 0 {
                tcpFlows.removeValue(forKey: key)
            }
        case .udp:
            guard let seg = try? UDPSegment.parse(parsed.payload) else { return }
            let key = "udp:\(IPPacket.ipString(parsed.sourceIP)):\(seg.srcPort)->\(IPPacket.ipString(parsed.destinationIP)):\(seg.dstPort)"
            let flow: UDPFlow
            if let existing = udpFlows[key] {
                flow = existing
            } else {
                flow = UDPFlow(config: config, parsed: parsed, segment: seg,
                               sendPacket: { [weak self] p in self?.inject(p) },
                               onBytes: { _, _ in })
                udpFlows[key] = flow
            }
            await flow.send(seg)
        default:
            return
        }
    }

    private func evictIdle() async {
        let idle = udpFlows.filter { $0.value.isIdle }
        for (key, flow) in idle {
            await flow.close()
            udpFlows.removeValue(forKey: key)
        }
        if udpFlows.count > 256 || tcpFlows.count > 512 {
            for (key, flow) in udpFlows where flow.isIdle {
                await flow.close(); udpFlows.removeValue(forKey: key)
            }
        }
    }
}
