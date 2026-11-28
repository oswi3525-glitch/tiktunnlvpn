import Foundation

enum IPProtocol: UInt8 {
    case tcp = 6
    case udp = 17
    case icmp = 1
    case icmpv6 = 58
}

struct ParsedPacket {
    var version: Int
    var sourceIP: Data
    var destinationIP: Data
    var proto: IPProtocol
    var payload: Data
    var headerLength: Int
    var identification: UInt16
}

enum IPPacketError: Error {
    case tooShort
    case unsupportedVersion
    case unsupportedProto
    case badLength
}

enum IPPacket {
    static let tunIPv4 = "10.9.0.1"
    static let tunIPv6 = "fd00:fe11:10::1"
    static let mtu = TunnelConfiguration.defaultMTU

    static func parse(_ packet: Data) throws -> ParsedPacket {
        guard packet.count >= 20 else { throw IPPacketError.tooShort }
        let v = packet[0] >> 4
        if v == 4 {
            let ihl = Int(packet[0] & 0x0F) * 4
            guard ihl >= 20, packet.count >= ihl else { throw IPPacketError.badLength }
            let total = Int(packet[2]) << 8 | Int(packet[3])
            guard total >= ihl, total <= packet.count else { throw IPPacketError.badLength }
            guard let proto = IPProtocol(rawValue: packet[9]) else { throw IPPacketError.unsupportedProto }
            let src = packet.subdata(in: 12..<16)
            let dst = packet.subdata(in: 16..<20)
            let id = UInt16(packet[4]) << 8 | UInt16(packet[5])
            return ParsedPacket(version: 4, sourceIP: src, destinationIP: dst, proto: proto,
                                payload: packet.subdata(in: ihl..<total), headerLength: ihl, identification: id)
        } else if v == 6 {
            guard packet.count >= 40 else { throw IPPacketError.tooShort }
            let plen = Int(packet[4]) << 8 | Int(packet[5])
            guard packet.count >= 40 + plen else { throw IPPacketError.badLength }
            var offset = 40
            var next = packet[6]
            while next == 0 || next == 43 || next == 44 || next == 60 {
                guard packet.count >= offset + 2 else { throw IPPacketError.badLength }
                let len = next == 44 ? 8 : (Int(packet[offset + 1]) + 2) * 8
                guard packet.count >= offset + len else { throw IPPacketError.badLength }
                next = packet[offset]
                offset += len
            }
            guard let proto = IPProtocol(rawValue: next) else { throw IPPacketError.unsupportedProto }
            let src = packet.subdata(in: 8..<24)
            let dst = packet.subdata(in: 24..<40)
            return ParsedPacket(version: 6, sourceIP: src, destinationIP: dst, proto: proto,
                                payload: packet.subdata(in: offset..<(40 + plen)), headerLength: offset, identification: 0)
        }
        throw IPPacketError.unsupportedVersion
    }

    static func checksum(_ data: Data) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        let bytes = [UInt8](data)
        while i + 1 < bytes.count {
            sum += UInt32(bytes[i]) << 8 | UInt32(bytes[i + 1])
            i += 2
        }
        if i < bytes.count { sum += UInt32(bytes[i]) << 8 }
        while (sum >> 16) != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return UInt16(~sum & 0xFFFF)
    }

    static func buildIPv4(src: Data, dst: Data, proto: IPProtocol, payload: Data, id: UInt16) -> Data {
        var out = Data(repeating: 0, count: 20)
        out[0] = 0x45
        let total = 20 + payload.count
        out[2] = UInt8(total >> 8)
        out[3] = UInt8(total & 0xFF)
        out[4] = UInt8(id >> 8)
        out[5] = UInt8(id & 0xFF)
        out[6] = 0x40
        out[8] = 64
        out[9] = proto.rawValue
        out.replaceSubrange(12..<16, with: src)
        out.replaceSubrange(16..<20, with: dst)
        let c = checksum(out)
        out[10] = UInt8(c >> 8)
        out[11] = UInt8(c & 0xFF)
        out.append(payload)
        return out
    }

    static func buildIPv6(src: Data, dst: Data, proto: IPProtocol, payload: Data) -> Data {
        var out = Data(repeating: 0, count: 40)
        out[0] = 0x60
        let plen = payload.count
        out[4] = UInt8(plen >> 8)
        out[5] = UInt8(plen & 0xFF)
        out[6] = proto.rawValue
        out[7] = 64
        out.replaceSubrange(8..<24, with: src)
        out.replaceSubrange(24..<40, with: dst)
        out.append(payload)
        return out
    }

    static func transportChecksum(src: Data, dst: Data, proto: IPProtocol, segment: Data) -> UInt16 {
        var pseudo = Data()
        if src.count == 4 {
            pseudo.append(src)
            pseudo.append(dst)
            pseudo.append(0)
            pseudo.append(proto.rawValue)
            var l = UInt16(segment.count).bigEndian
            withUnsafeBytes(of: &l) { pseudo.append(contentsOf: $0) }
        } else {
            pseudo.append(src)
            pseudo.append(dst)
            var l = UInt32(segment.count).bigEndian
            withUnsafeBytes(of: &l) { pseudo.append(contentsOf: $0) }
            pseudo.append(contentsOf: [0, 0, 0, proto.rawValue])
        }
        pseudo.append(segment)
        return checksum(pseudo)
    }

    static func ipString(_ data: Data) -> String {
        if data.count == 4 {
            return data.map(String.init).joined(separator: ".")
        }
        var words = [UInt16]()
        var i = 0
        while i + 1 < data.count {
            words.append(UInt16(data[i]) << 8 | UInt16(data[i + 1]))
            i += 2
        }
        return words.map { String(format: "%x", $0) }.joined(separator: ":")
    }

    static func ipv4Bytes(_ s: String) -> Data? {
        let parts = s.split(separator: ".").compactMap { UInt8($0) }
        return parts.count == 4 ? Data(parts) : nil
    }

    static func ipv6Bytes(_ s: String) -> Data? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard let compressAt = parts.firstIndex(where: { $0.isEmpty }) else {
            guard parts.count == 8 else { return nil }
            return ipv6Groups(parts)
        }
        let left = parts[..<compressAt].filter { !$0.isEmpty }
        let right = parts[(compressAt + 1)...].filter { !$0.isEmpty }
        guard left.count + right.count < 8 else { return nil }
        let zeros = Array(repeating: "0", count: 8 - left.count - right.count)
        return ipv6Groups(Array(left) + zeros + Array(right))
    }

    private static func ipv6Groups(_ groups: [String]) -> Data? {
        guard groups.count == 8 else { return nil }
        var out = [UInt8](repeating: 0, count: 16)
        for (i, g) in groups.enumerated() {
            guard let v = UInt16(g, radix: 16) else { return nil }
            out[i * 2] = UInt8(v >> 8)
            out[i * 2 + 1] = UInt8(v & 0xFF)
        }
        return Data(out)
    }
}
