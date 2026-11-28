import Foundation
import Network
import Security

enum VLESSCommand: UInt8 {
    case tcp = 0x01
    case udp = 0x02
}

enum VLESSDestination {
    case ipv4(Data, UInt16)
    case ipv6(Data, UInt16)
    case domain(String, UInt16)

    var port: UInt16 {
        switch self {
        case .ipv4(_, let p), .ipv6(_, let p), .domain(_, let p): return p
        }
    }
}

enum TransportError: LocalizedError {
    case authFailed(String)
    case closed

    var errorDescription: String? {
        switch self {
        case .authFailed(let m): return "VLESS handshake thất bại: \(m)"
        case .closed: return "Kết nối đã đóng"
        }
    }
}

final class VLESSSession: @unchecked Sendable {
    private let config: TunnelConfiguration
    private let connection: NWConnection
    private let framer: WebSocketFramer?
    private var rawBuffer = Data()
    private var didHandshake = false
    private let queue = DispatchQueue(label: "com.tikflow.vless", qos: .userInitiated)

    init(config: TunnelConfiguration) {
        self.config = config
        let params: NWParameters
        if config.security == .tls {
            params = NWParameters.tls
            let opts = NWProtocolTLS.Options()
            let sni = config.sni ?? config.address
            if let bytes = sni.cString(using: .utf8) {
                sec_protocol_options_set_tls_server_name(opts.securityProtocolOptions, bytes)
            }
            sec_protocol_options_set_min_tls_protocol_version(opts.securityProtocolOptions, tls_protocol_version_t.TLSv12)
            let verifyQueue = DispatchQueue(label: "com.tikflow.tls.verify", qos: .userInitiated)
            sec_protocol_options_set_verify_block(opts.securityProtocolOptions, { _, trustRef, complete in
                let trust = sec_trust_copy_ref(trustRef).takeRetainedValue()
                let expected = PinningStore.shared.hashes()
                SecTrustEvaluateAsyncWithError(trust, verifyQueue) { evaluated, trusted, _ in
                    guard trusted else { complete(false); return }
                    guard !expected.isEmpty else { complete(true); return }
                    guard let certificate = SecTrustGetCertificateAtIndex(evaluated, 0),
                          let fingerprint = PinningStore.fingerprint(certificate: certificate) else {
                        complete(false)
                        return
                    }
                    complete(expected.contains(fingerprint))
                }
            }, verifyQueue)
            params.defaultProtocolStack.applicationProtocols.insert(opts, at: 0)
        } else {
            params = .tcp
        }
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.enableKeepalive = true
        tcpOptions.keepaliveIdle = 30
        tcpOptions.keepaliveCount = 3
        tcpOptions.keepaliveInterval = 10
        tcpOptions.noDelay = true
        params.defaultProtocolStack.internetProtocol = tcpOptions
        params.includePeerToPeer = false
        let host = NWEndpoint.Host(config.address)
        let port = NWEndpoint.Port(rawValue: UInt16(config.port)) ?? 443
        self.connection = NWConnection(host: host, port: port, using: params)
        self.framer = config.network == .ws ? WebSocketFramer() : nil
    }

    func open(command: VLESSCommand, destination: VLESSDestination) async throws {
        try await connection.establish()
        if let framer {
            let key = Data(UUID().uuidString.replacingOccurrences(of: "-", with: "").utf8).base64EncodedString()
            let host = config.host ?? config.address
            let path = config.path ?? "/"
            try await connection.sendAsync(framer.handshake(key: key, host: host, path: path))
            let header = try await readHTTPHeader()
            _ = try framer.validateHandshake(header)
            didHandshake = true
        }
        var header = Data()
        header.append(0x00)
        guard let uuidBytes = UUID(uuidString: config.uuid) else {
            throw TransportError.authFailed("UUID không hợp lệ")
        }
        withUnsafeBytes(of: uuidBytes.uuid) { header.append(contentsOf: $0) }
        var addons = Data()
        if let flow = config.flow, !flow.isEmpty, flow.lowercased() != "none" {
            let bytes = Array(flow.utf8)
            if bytes.count <= 255 {
                addons.append(0x0A)
                addons.append(UInt8(bytes.count))
                addons.append(contentsOf: bytes)
            }
        }
        header.append(UInt8(addons.count))
        header.append(addons)
        header.append(command.rawValue)
        var bePort = destination.port.bigEndian
        withUnsafeBytes(of: &bePort) { header.append(contentsOf: $0) }
        switch destination {
        case .ipv4(let ip, _):
            header.append(0x01)
            header.append(ip)
        case .domain(let domain, _):
            header.append(0x02)
            let bytes = Array(domain.utf8)
            header.append(UInt8(min(bytes.count, 255)))
            header.append(contentsOf: bytes.prefix(255))
        case .ipv6(let ip, _):
            header.append(0x03)
            header.append(ip)
        }
        try await write(header)
        let response = try await readRaw(minimum: 2)
        guard response.count >= 2, response[0] == 0x00 else {
            throw TransportError.authFailed("Server từ chối UUID hoặc phiên bản")
        }
        let addonLen = Int(response[1])
        if addonLen > 0 {
            _ = try await readRaw(minimum: addonLen)
        }
    }

    func write(_ data: Data) async throws {
        let outbound = framer != nil ? framer!.frame(data) : data
        try await connection.sendAsync(outbound)
    }

    func read(max: Int = 65535) async throws -> Data {
        guard let framer else { return try await readRaw(minimum: 1, max: max) }
        while true {
            if let frame = try framer.nextFrame() {
                if !frame.isEmpty { return frame }
                continue
            }
            let chunk = try await readRaw(minimum: 1, max: max)
            try framer.feed(chunk)
        }
    }

    func close() {
        connection.cancel()
    }

    private func readRaw(minimum: Int, max: Int = 65535) async throws -> Data {
        if rawBuffer.count >= minimum {
            let n = min(max, rawBuffer.count)
            let out = rawBuffer.prefix(n)
            rawBuffer.removeSubrange(0..<n)
            return Data(out)
        }
        let chunk = try await connection.receiveAsync(min: minimum, max: max)
        if rawBuffer.isEmpty { return chunk }
        rawBuffer.append(chunk)
        guard rawBuffer.count <= 1 << 20 else { throw TransportError.closed }
        let n = min(max, rawBuffer.count)
        let out = rawBuffer.prefix(n)
        rawBuffer.removeSubrange(0..<n)
        return Data(out)
    }

    private func readHTTPHeader() async throws -> Data {
        let marker = Data("\r\n\r\n".utf8)
        while let range = rawBuffer.range(of: marker) {
            let end = range.lowerBound + marker.count
            let out = rawBuffer.prefix(end)
            rawBuffer.removeSubrange(0..<end)
            return Data(out)
        }
        while true {
            let chunk = try await connection.receiveAsync(min: 1, max: 8192)
            rawBuffer.append(chunk)
            guard rawBuffer.count <= 1 << 16 else { throw WebSocketError.tooLarge }
            if let range = rawBuffer.range(of: marker) {
                let end = range.lowerBound + marker.count
                let out = rawBuffer.prefix(end)
                rawBuffer.removeSubrange(0..<end)
                return Data(out)
            }
        }
    }
}
