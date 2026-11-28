import Foundation
import Darwin
import NetworkExtension

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func withValue<T>(_ body: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }
}

final class PacketProcessor: @unchecked Sendable {
    private let config: TunnelConfiguration
    private let packetFlow: NEPacketTunnelFlow
    private let metrics: TunnelMetricsCollector
    private let tcpBox = LockedBox<[String: TCPFlow]>([:])
    private let udpBox = LockedBox<[String: UDPFlow]>([:])
    private let tasksBox = LockedBox<[Task<Void, Never>]>([])
    private let pendingOut = LockedBox<[Data]>([])

    init(config: TunnelConfiguration, packetFlow: NEPacketTunnelFlow, metrics: TunnelMetricsCollector) {
        self.config = config
        self.packetFlow = packetFlow
        self.metrics = metrics
    }

    func start() {
        let read = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let (packets, _) = await self.readPackets()
                for packet in packets { await self.handle(packet) }
            }
        }
        let publish = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self.metrics.publish()
            }
        }
        let cleanup = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                await self.evictIdle()
            }
        }
        let flush = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000)
                self.flushOut()
            }
        }
        tasksBox.withValue { $0.append(contentsOf: [read, publish, cleanup, flush]) }
    }

    func stop() {
        flushOut()
        let tasks = tasksBox.withValue { $0 }
        for t in tasks { t.cancel() }
        tasksBox.withValue { $0.removeAll() }
        let tcp = tcpBox.withValue { v -> [TCPFlow] in let f = Array(v.values); v.removeAll(); return f }
        let udp = udpBox.withValue { v -> [UDPFlow] in let f = Array(v.values); v.removeAll(); return f }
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
        pendingOut.withValue { $0.append(packet) }
        metrics.record(directionIn: true, bytes: packet.count)
        if pendingOut.withValue({ $0.count }) >= 16 { flushOut() }
    }

    private func flushOut() {
        let batch = pendingOut.withValue { v -> [Data] in
            let result = v
            v.removeAll()
            return result
        }
        guard !batch.isEmpty else { return }
        let protocols: [NSNumber] = batch.map { p in
            NSNumber(value: p.first.map { $0 >> 4 == 6 ? 30 : 2 } ?? 2)
        }
        packetFlow.writePackets(batch, withProtocols: protocols)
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
            if let existing = tcpBox.withValue({ $0[key] }) {
                flow = existing
            } else {
                guard tcpBox.withValue({ $0.count }) < 512 else { return }
                flow = TCPFlow(config: config, parsed: parsed, segment: seg,
                               sendPacket: { [weak self] p in self?.inject(p) },
                               onBytes: { _, _ in })
                tcpBox.withValue { $0[key] = flow }
            }
            await flow.handleClient(seg)
            if seg.flags & TCPSegment.fin != 0 || seg.flags & TCPSegment.rst != 0 {
                _ = tcpBox.withValue { $0.removeValue(forKey: key) }
            }
        case .udp:
            guard let seg = try? UDPSegment.parse(parsed.payload) else { return }
            let key = "udp:\(IPPacket.ipString(parsed.sourceIP)):\(seg.srcPort)->\(IPPacket.ipString(parsed.destinationIP)):\(seg.dstPort)"
            let flow: UDPFlow
            if let existing = udpBox.withValue({ $0[key] }) {
                flow = existing
            } else {
                guard udpBox.withValue({ $0.count }) < 256 else { return }
                flow = UDPFlow(config: config, parsed: parsed, segment: seg,
                               sendPacket: { [weak self] p in self?.inject(p) },
                               onBytes: { _, _ in })
                udpBox.withValue { $0[key] = flow }
            }
            await flow.send(seg)
        default:
            return
        }
    }

    private func evictIdle() async {
        let candidates = udpBox.withValue { Array($0) }
        for (key, flow) in candidates {
            guard await flow.isIdle else { continue }
            await flow.close()
            _ = udpBox.withValue { $0.removeValue(forKey: key) }
        }
        let tcpCandidates = tcpBox.withValue { Array($0) }
        for (key, flow) in tcpCandidates {
            guard await flow.isIdle else { continue }
            await flow.close()
            _ = tcpBox.withValue { $0.removeValue(forKey: key) }
        }
        let overLimit = udpBox.withValue { $0.count > 256 } || tcpBox.withValue { $0.count > 512 }
        if overLimit {
            let extra = udpBox.withValue { Array($0) }
            for (key, flow) in extra {
                await flow.close()
                _ = udpBox.withValue { $0.removeValue(forKey: key) }
            }
            let tcpExtra = tcpBox.withValue { Array($0) }
            for (key, flow) in tcpExtra {
                await flow.close()
                _ = tcpBox.withValue { $0.removeValue(forKey: key) }
            }
        }
    }
}
