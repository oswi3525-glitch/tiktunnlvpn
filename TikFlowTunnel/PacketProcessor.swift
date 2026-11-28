import Foundation
import NetworkExtension

final class PacketProcessor: @unchecked Sendable {
    private let config: TunnelConfiguration
    private let packetFlow: NEPacketTunnelFlow
    private let metrics: TunnelMetricsCollector
    private let lock = NSLock()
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
        lock.lock()
        let tcp = Array(tcpFlows.values)
        let udp = Array(udpFlows.values)
        tcpFlows.removeAll(); udpFlows.removeAll()
        lock.unlock()
        for f in tcp { Task { await f.close() } }
        for f in udp { Task { await f.close() } }
    }

    private func readPackets() async -> ([Data], [NSNumber]) {
        await withCheckedContinuation { (cont: CheckedContinuation<([Data], [NSNumber]), Never>) in
            packetFlow.readPackets { packets, protocols in
                cont.resume(returning: (packets, protocols))
            }
        }
    }

    private func inject(_ packet: Data) {
        let family: Int32 = packet.first.map { $0 >> 4 == 6 ? 30 : 2 } ?? 2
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
            lock.lock()
            if let existing = tcpFlows[key] {
                flow = existing
            } else {
                flow = TCPFlow(config: config, parsed: parsed, segment: seg,
                               sendPacket: { [weak self] p in self?.inject(p) },
                               onBytes: { _, _ in })
                tcpFlows[key] = flow
            }
            lock.unlock()
            await flow.handleClient(seg)
            if seg.flags & TCPSegment.fin != 0 || seg.flags & TCPSegment.rst != 0 {
                lock.lock(); tcpFlows.removeValue(forKey: key); lock.unlock()
            }
        case .udp:
            guard let seg = try? UDPSegment.parse(parsed.payload) else { return }
            let key = "udp:\(IPPacket.ipString(parsed.sourceIP)):\(seg.srcPort)->\(IPPacket.ipString(parsed.destinationIP)):\(seg.dstPort)"
            let flow: UDPFlow
            lock.lock()
            if let existing = udpFlows[key] {
                flow = existing
            } else {
                flow = UDPFlow(config: config, parsed: parsed, segment: seg,
                               sendPacket: { [weak self] p in self?.inject(p) },
                               onBytes: { _, _ in })
                udpFlows[key] = flow
            }
            lock.unlock()
            await flow.send(seg)
        default:
            return
        }
    }

    private func evictIdle() async {
        lock.lock()
        let candidates = Array(udpFlows)
        lock.unlock()
        for (key, flow) in candidates {
            guard await flow.isIdle else { continue }
            await flow.close()
            lock.lock(); udpFlows.removeValue(forKey: key); lock.unlock()
        }
        lock.lock()
        let overLimit = udpFlows.count > 256 || tcpFlows.count > 512
        let extra = overLimit ? Array(udpFlows) : []
        lock.unlock()
        if overLimit {
            for (key, flow) in extra {
                await flow.close()
                lock.lock(); udpFlows.removeValue(forKey: key); lock.unlock()
            }
        }
    }
}
