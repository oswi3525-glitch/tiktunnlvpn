import Foundation

enum WebSocketError: LocalizedError {
    case badResponse(String)
    case unexpectedFrame
    case tooLarge
    case closed

    var errorDescription: String? {
        switch self {
        case .badResponse(let m): return "WebSocket handshake thất bại: \(m)"
        case .unexpectedFrame: return "Frame WebSocket không hợp lệ"
        case .tooLarge: return "Frame WebSocket quá lớn"
        case .closed: return "Server đã đóng WebSocket"
        }
    }
}

final class WebSocketFramer {
    private var readBuffer = Data()
    private let maxFrame: Int

    init(maxFrame: Int = 1 << 20) {
        self.maxFrame = maxFrame
    }

    func handshake(key: String, host: String, path: String) -> Data {
        let p = path.hasPrefix("/") ? path : "/" + path
        let s = "GET \(p) HTTP/1.1\r\n" +
            "Host: \(host)\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Key: \(key)\r\n" +
            "Sec-WebSocket-Version: 13\r\n\r\n"
        return Data(s.utf8)
    }

    func validateHandshake(_ data: Data) throws -> Int {
        guard let s = String(data: data, encoding: .utf8),
              s.hasPrefix("HTTP/1.1 101") || s.hasPrefix("HTTP/1.0 101") else {
            throw WebSocketError.badResponse(String(data: data.prefix(120), encoding: .utf8) ?? "")
        }
        return data.count
    }

    func frame(_ payload: Data) -> Data {
        var out = Data()
        let mask = Data((0..<4).map { _ in UInt8.random(in: 1...255) })
        let n = payload.count
        out.append(0x82)
        if n < 126 {
            out.append(0x80 | UInt8(n))
        } else if n <= 0xFFFF {
            out.append(0x80 | 126)
            var be = UInt16(n).bigEndian
            out.append(Data(bytes: &be, count: 2))
        } else {
            out.append(0x80 | 127)
            var be = UInt64(n).bigEndian
            out.append(Data(bytes: &be, count: 8))
        }
        out.append(mask)
        var masked = Data(capacity: n)
        for (i, b) in payload.enumerated() { masked.append(b ^ mask[i % 4]) }
        out.append(masked)
        return out
    }

    func feed(_ data: Data) throws {
        readBuffer.append(data)
        guard readBuffer.count <= 1 << 20 else { throw WebSocketError.tooLarge }
    }

    func nextFrame() throws -> Data? {
        guard readBuffer.count >= 2 else { return nil }
        let b0 = readBuffer[0]
        let b1 = readBuffer[1]
        let opcode = b0 & 0x0F
        let masked = (b1 & 0x80) != 0
        var len = Int(b1 & 0x7F)
        var offset = 2
        if len == 126 {
            guard readBuffer.count >= offset + 2 else { return nil }
            len = Int(readBuffer[offset]) << 8 | Int(readBuffer[offset + 1])
            offset += 2
        } else if len == 127 {
            guard readBuffer.count >= offset + 8 else { return nil }
            var v: UInt64 = 0
            for i in 0..<8 { v = (v << 8) | UInt64(readBuffer[offset + i]) }
            len = Int(v)
            offset += 8
        }
        guard len <= maxFrame else { throw WebSocketError.tooLarge }
        var mask: Data?
        if masked {
            guard readBuffer.count >= offset + 4 else { return nil }
            mask = readBuffer.subdata(in: offset..<(offset + 4))
            offset += 4
        }
        guard readBuffer.count >= offset + len else { return nil }
        var payload = readBuffer.subdata(in: offset..<(offset + len))
        readBuffer.removeSubrange(0..<(offset + len))
        if let m = mask {
            for i in 0..<payload.count { payload[i] ^= m[i % 4] }
        }
        switch opcode {
        case 0x1, 0x2:
            return payload
        case 0x0:
            throw WebSocketError.unexpectedFrame
        case 0x9:
            return Data()
        case 0x8:
            throw WebSocketError.closed
        case 0xA:
            return Data()
        default:
            throw WebSocketError.unexpectedFrame
        }
    }
}
