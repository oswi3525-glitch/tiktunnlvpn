import Foundation

actor UDPFlow {
    private let config: TunnelConfiguration
    private let clientIP: Data
    private let clientPort: UInt16
    private let targetIP: Data
    private let targetPort: UInt16
    private let version: Int
    private let sendPacket: @Sendable (Data) -> Void
    private let onBytes: @Sendable (Int64, Int64) -> Void
    private let session: VLESSSession

    private var readTask: Task<Void, Never>?
    private var lastActivity = Date()
    private var closed = false
    private var isOpening = false
    private var isReady = false

    init(config: TunnelConfiguration, parsed: ParsedPacket, segment: UDPSegment,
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

    var key: String { "udp:\(IPPacket.ipString(clientIP)):\(clientPort)->\(IPPacket.ipString(targetIP)):\(targetPort)" }

    var isIdle: Bool { Date().timeIntervalSince(lastActivity) > 60 }

    func send(_ segment: UDPSegment) async {
        guard !closed else { return }
        lastActivity = Date()
        do {
            try await ensureSession()
        } catch {
            await close()
            return
        }
        var frame = Data()
        var len = UInt16(segment.payload.count).bigEndian
        withUnsafeBytes(of: &len) { frame.append(contentsOf: $0) }
        frame.append(segment.payload)
        do {
            try await session.write(frame)
            onBytes(Int64(segment.payload.count), 0)
        } catch {
            await close()
        }
    }

    private func ensureSession() async throws {
        while isOpening && !isReady {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        guard !isReady else { return }
        isOpening = true
        defer { isOpening = false }
        let dest: VLESSDestination
        if targetIP.count == 4 { dest = .ipv4(targetIP, targetPort) }
        else if targetIP.count == 16 { dest = .ipv6(targetIP, targetPort) }
        else { throw TransportError.authFailed("Địa chỉ đích không hợp lệ") }
        try await session.open(command: .udp, destination: dest)
        isReady = true
        startReadLoop()
    }

    private func startReadLoop() {
        readTask = Task { [weak self] in
            guard let self else { return }
            var remainder = Data()
            while true {
                do {
                    var chunk = try await self.session.read()
                    if chunk.isEmpty { break }
                    remainder.append(chunk)
                    guard remainder.count <= 1 << 20 else { break }
                    while remainder.count >= 2 {
                        let n = Int(remainder[0]) << 8 | Int(remainder[1])
                        guard n > 0 else { remainder.removeSubrange(0..<2); continue }
                        guard remainder.count >= 2 + n else { break }
                        let payload = Data(remainder[2..<(2 + n)])
                        remainder.removeSubrange(0..<(2 + n))
                        await self.deliver(payload)
                    }
                } catch {
                    break
                }
            }
            await self.close()
        }
    }

    private func deliver(_ payload: Data) async {
        var seg = Data(repeating: 0, count: 8)
        seg[0] = UInt8(targetPort >> 8); seg[1] = UInt8(targetPort & 0xFF)
        seg[2] = UInt8(clientPort >> 8); seg[3] = UInt8(clientPort & 0xFF)
        let total = 8 + payload.count
        seg[4] = UInt8(total >> 8); seg[5] = UInt8(total & 0xFF)
        seg.append(payload)
        let c = IPPacket.transportChecksum(src: targetIP, dst: clientIP, proto: .udp, segment: seg)
        seg[6] = UInt8(c >> 8); seg[7] = UInt8(c & 0xFF)
        let packet = version == 4
            ? IPPacket.buildIPv4(src: targetIP, dst: clientIP, proto: .udp, payload: seg, id: 0x5678)
            : IPPacket.buildIPv6(src: targetIP, dst: clientIP, proto: .udp, payload: seg)
        sendPacket(packet)
        onBytes(0, Int64(payload.count))
        lastActivity = Date()
    }

    func close() async {
        guard !closed else { return }
        closed = true
        readTask?.cancel()
        session.close()
    }
}

struct UDPSegment {
    var srcPort: UInt16
    var dstPort: UInt16
    var payload: Data

    static func parse(_ data: Data) throws -> UDPSegment {
        guard data.count >= 8 else { throw IPPacketError.tooShort }
        let len = Int(data[4]) << 8 | Int(data[5])
        guard len >= 8, len <= data.count else { throw IPPacketError.badLength }
        return UDPSegment(
            srcPort: UInt16(data[0]) << 8 | UInt16(data[1]),
            dstPort: UInt16(data[2]) << 8 | UInt16(data[3]),
            payload: data.subdata(in: 8..<len)
        )
    }
}
