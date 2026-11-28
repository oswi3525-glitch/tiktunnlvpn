import Foundation

struct TCPSegment {
    var srcPort: UInt16
    var dstPort: UInt16
    var seq: UInt32
    var ack: UInt32
    var flags: UInt8
    var window: UInt16
    var payload: Data

    static let fin: UInt8 = 0x01
    static let syn: UInt8 = 0x02
    static let rst: UInt8 = 0x04
    static let psh: UInt8 = 0x08
    static let ack: UInt8 = 0x10

    static func parse(_ data: Data) throws -> TCPSegment {
        guard data.count >= 20 else { throw IPPacketError.tooShort }
        let offset = Int(data[12] >> 4) * 4
        guard offset >= 20, data.count >= offset else { throw IPPacketError.badLength }
        return TCPSegment(
            srcPort: UInt16(data[0]) << 8 | UInt16(data[1]),
            dstPort: UInt16(data[2]) << 8 | UInt16(data[3]),
            seq: read32(data, 4),
            ack: read32(data, 8),
            flags: data[13],
            window: UInt16(data[14]) << 8 | UInt16(data[15]),
            payload: data.subdata(in: offset..<data.count)
        )
    }

    private static func read32(_ d: Data, _ at: Int) -> UInt32 {
        (UInt32(d[at]) << 24) | (UInt32(d[at + 1]) << 16) | (UInt32(d[at + 2]) << 8) | UInt32(d[at + 3])
    }
}

actor TCPFlow {
    private let config: TunnelConfiguration
    private let clientIP: Data
    private let clientPort: UInt16
    private let targetIP: Data
    private let targetPort: UInt16
    private let version: Int
    private let sendPacket: @Sendable (Data) -> Void
    private let onBytes: @Sendable (Int64, Int64) -> Void

    private let session: VLESSSession
    private var state: State = .idle
    private var clientNext: UInt32 = 0
    private var serverISN: UInt32 = 0
    private var serverNext: UInt32 = 0
    private var serverAcked: UInt32 = 0
    private var unacked: [UnackedSegment] = []

    private struct UnackedSegment {
        var seq: UInt32
        var payload: Data
        var attempts: Int
    }
    private var pending = Data()
    private var isSessionReady = false
    private var queuedWrites: [Data] = []
    private var readTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var lastActivity = Date()
    private var closed = false

    private enum State { case idle, synReceived, established, closing, closed }

    init(config: TunnelConfiguration, parsed: ParsedPacket, segment: TCPSegment,
         sendPacket: @Sendable @escaping (Data) -> Void,
         onBytes: @Sendable @escaping (Int64, Int64) -> Void) {
        self.config = config
        self.clientIP = parsed.sourceIP
        self.clientPort = segment.srcPort
        self.targetIP = parsed.destinationIP
        self.targetPort = segment.dstPort
        self.version = parsed.version
        self.sendPacket = sendPacket
        self.onBytes = onBytes
        self.session = VLESSSession(config: config)
    }

    var key: String { "\(IPPacket.ipString(clientIP)):\(clientPort)->\(IPPacket.ipString(targetIP)):\(targetPort)" }

    var isIdle: Bool { Date().timeIntervalSince(lastActivity) > 120 }

    func handleClient(_ segment: TCPSegment) async {
        guard !closed else { return }
        lastActivity = Date()
        if segment.flags & TCPSegment.rst != 0 {
            await close()
            return
        }
        if segment.flags & TCPSegment.syn != 0 {
            if state != .idle {
                emit(payload: Data(), flags: TCPSegment.syn | TCPSegment.ack, seq: serverISN, ack: clientNext)
                return
            }
            clientNext = segment.seq &+ 1
            serverISN = UInt32.random(in: 1...UInt32.max)
            serverNext = serverISN &+ 1
            serverAcked = serverISN
            state = .synReceived
            emit(payload: Data(), flags: TCPSegment.syn | TCPSegment.ack, seq: serverISN, ack: clientNext)
            do {
                let dest: VLESSDestination
                if targetIP.count == 4 { dest = .ipv4(targetIP, targetPort) }
                else if targetIP.count == 16 { dest = .ipv6(targetIP, targetPort) }
                else { await close(); return }
                try await session.open(command: .tcp, destination: dest)
                isSessionReady = true
                let queued = queuedWrites
                queuedWrites.removeAll()
                for payload in queued {
                    try await session.write(payload)
                    onBytes(Int64(payload.count), 0)
                }
                startReadLoop()
                startRetryLoop()
            } catch {
                emit(payload: Data(), flags: TCPSegment.rst | TCPSegment.ack, seq: serverNext, ack: clientNext)
                await close()
            }
            return
        }
        if segment.flags & TCPSegment.ack != 0 {
            if state == .synReceived { state = .established }
            if segment.ack > serverAcked {
                serverAcked = segment.ack
                unacked.removeAll { $0.seq &+ UInt32($0.payload.count) <= segment.ack }
            }
        }
        if !segment.payload.isEmpty {
            clientNext = clientNext &+ UInt32(segment.payload.count)
            if isSessionReady {
                do {
                    try await session.write(segment.payload)
                    onBytes(Int64(segment.payload.count), 0)
                } catch {
                    await close()
                }
            } else if state != .idle {
                queuedWrites.append(segment.payload)
            }
        }
        if segment.flags & TCPSegment.fin != 0 {
            clientNext = clientNext &+ 1
            state = .closing
            emit(payload: Data(), flags: TCPSegment.fin | TCPSegment.ack, seq: serverNext, ack: clientNext)
            serverNext = serverNext &+ 1
            await close()
        }
    }

    private func startReadLoop() {
        readTask = Task { [weak self] in
            guard let self else { return }
            while true {
                do {
                    let chunk = try await self.session.read()
                    if chunk.isEmpty { break }
                    await self.enqueueFromServer(chunk)
                } catch {
                    break
                }
            }
            await self.close()
        }
    }

    private func startRetryLoop() {
        retryTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await self.retransmit()
            }
        }
    }

    private func enqueueFromServer(_ data: Data) async {
        pending.append(data)
        flushToClient()
        if pending.count > 512 * 1024 {
            await close()
        }
    }

    private func flushToClient() {
        let mss = max(536, config.mtu - 60)
        while !pending.isEmpty {
            let n = min(mss, pending.count)
            let chunk = pending.prefix(n)
            pending.removeSubrange(0..<n)
            emit(payload: Data(chunk), flags: TCPSegment.psh | TCPSegment.ack, seq: serverNext, ack: clientNext)
            unacked.append(UnackedSegment(seq: serverNext, payload: Data(chunk), attempts: 0))
            serverNext = serverNext &+ UInt32(n)
        }
    }

    private func retransmit() {
        guard !unacked.isEmpty else { return }
        var remaining: [UnackedSegment] = []
        for item in unacked where item.attempts < 3 {
            emit(payload: item.payload, flags: TCPSegment.psh | TCPSegment.ack, seq: item.seq, ack: clientNext)
            remaining.append(UnackedSegment(seq: item.seq, payload: item.payload, attempts: item.attempts + 1))
        }
        unacked = remaining
    }

    private func emit(payload: Data, flags: UInt8, seq: UInt32, ack: UInt32) {
        var seg = Data(repeating: 0, count: 20)
        seg[0] = UInt8(targetPort >> 8); seg[1] = UInt8(targetPort & 0xFF)
        seg[2] = UInt8(clientPort >> 8); seg[3] = UInt8(clientPort & 0xFF)
        write32(&seg, 4, seq)
        write32(&seg, 8, ack)
        seg[12] = 0x50
        seg[13] = flags
        seg[14] = 0xFF; seg[15] = 0xFF
        seg.append(payload)
        let pseudoDest = clientIP
        let c = IPPacket.transportChecksum(src: targetIP, dst: pseudoDest, proto: .tcp, segment: seg)
        seg[16] = UInt8(c >> 8); seg[17] = UInt8(c & 0xFF)
        let packet = version == 4
            ? IPPacket.buildIPv4(src: targetIP, dst: pseudoDest, proto: .tcp, payload: seg, id: 0x1234)
            : IPPacket.buildIPv6(src: targetIP, dst: pseudoDest, proto: .tcp, payload: seg)
        sendPacket(packet)
        if !payload.isEmpty { onBytes(0, Int64(payload.count)) }
    }

    private func write32(_ d: inout Data, _ at: Int, _ value: UInt32) {
        d[at] = UInt8(value >> 24)
        d[at + 1] = UInt8((value >> 16) & 0xFF)
        d[at + 2] = UInt8((value >> 8) & 0xFF)
        d[at + 3] = UInt8(value & 0xFF)
    }

    func close() async {
        guard !closed else { return }
        closed = true
        readTask?.cancel()
        retryTask?.cancel()
        session.close()
    }
}
