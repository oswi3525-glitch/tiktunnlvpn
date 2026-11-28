import Foundation

enum VLESSURIError: LocalizedError {
    case invalidScheme
    case missingUUID
    case missingHost
    case invalidPort
    case badPercentEncoding
    case unsupportedNetwork(String)
    case unsupportedSecurity(String)

    var errorDescription: String? {
        switch self {
        case .invalidScheme: return "Không phải URI VLESS"
        case .missingUUID: return "Thiếu UUID"
        case .missingHost: return "Thiếu địa chỉ server"
        case .invalidPort: return "Port không hợp lệ"
        case .badPercentEncoding: return "Mã hóa URI không hợp lệ"
        case .unsupportedNetwork(let v): return "Network không được hỗ trợ: \(v)"
        case .unsupportedSecurity(let v): return "Security không được hỗ trợ: \(v)"
        }
    }
}

enum VLESSURI {
    static let supportedNetworks: Set<String> = ["tcp", "ws", "raw"]
    static let supportedSecurity: Set<String> = ["tls", "none"]

    static func parse(_ raw: String) throws -> TunnelConfiguration {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("vless://") else { throw VLESSURIError.invalidScheme }

        let afterScheme = String(trimmed.dropFirst("vless://".count))
        let fragmentParts = afterScheme.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let main = String(fragmentParts[0])
        let rawName = fragmentParts.count > 1 ? String(fragmentParts[1]) : ""
        let name = (try? percentDecode(rawName)) ?? rawName

        guard let queryMark = main.firstIndex(of: "?") else { throw VLESSURIError.missingHost }
        let authority = String(main[..<queryMark])
        let query = String(main[main.index(after: queryMark)...])
        let params = parseQuery(query)

        guard let at = authority.lastIndex(of: "@") else { throw VLESSURIError.missingUUID }
        let uuid = String(authority[..<at])
        guard UUID(uuidString: uuid) != nil else { throw VLESSURIError.missingUUID }

        let hostPort = String(authority[authority.index(after: at)...])
        let (host, port) = try splitHostPort(hostPort)

        let networkRaw = (params["type"] ?? "tcp").lowercased()
        guard supportedNetworks.contains(networkRaw) else { throw VLESSURIError.unsupportedNetwork(networkRaw) }
        let network: VLESSNetwork = networkRaw == "tcp" || networkRaw == "raw" ? .tcp : .ws

        let securityRaw = (params["security"] ?? params["scy"] ?? "tls").lowercased()
        guard supportedSecurity.contains(securityRaw) else { throw VLESSURIError.unsupportedSecurity(securityRaw) }
        let security: VLESSSecurity = securityRaw == "tls" ? .tls : .none

        return TunnelConfiguration(
            uuid: uuid,
            address: host,
            port: port,
            network: network,
            security: security,
            sni: nonEmpty(params["sni"]),
            host: nonEmpty(params["host"]),
            path: nonEmpty(params["path"]),
            flow: nonEmpty(params["flow"]),
            name: nonEmpty(name),
            mtu: TunnelConfiguration.defaultMTU
        )
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        return s
    }

    private static func splitHostPort(_ s: String) throws -> (String, Int) {
        if s.hasPrefix("["), let close = s.firstIndex(of: "]") {
            let host = String(s[s.index(after: s.startIndex)..<close])
            let rest = String(s[s.index(after: close)...])
            guard rest.hasPrefix(":"), let p = Int(rest.dropFirst()) else { throw VLESSURIError.invalidPort }
            return (host, p)
        }
        if let colon = s.lastIndex(of: ":"), let p = Int(s[s.index(after: colon)...]) {
            return (String(s[..<colon]), p)
        }
        throw VLESSURIError.invalidPort
    }

    private static func parseQuery(_ q: String) -> [String: String] {
        var out: [String: String] = [:]
        for pair in q.split(separator: "&", omittingEmptySubsequences: true) {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let k = String(kv[0])
            let v = kv.count > 1 ? String(kv[1]) : ""
            out[k] = (try? percentDecode(v)) ?? v
        }
        return out
    }

    private static func percentDecode(_ s: String) throws -> String {
        guard s.contains("%") else { return s }
        var bytes = [UInt8]()
        let chars = Array(s.utf8)
        var i = 0
        while i < chars.count {
            if chars[i] == 0x25, i + 2 < chars.count,
               let hi = hex(chars[i + 1]), let lo = hex(chars[i + 2]) {
                bytes.append(hi << 4 | lo)
                i += 3
            } else {
                bytes.append(chars[i])
                i += 1
            }
        }
        guard let str = String(bytes: bytes, encoding: .utf8) else { throw VLESSURIError.badPercentEncoding }
        return str
    }

    private static func hex(_ b: UInt8) -> UInt8? {
        switch b {
        case 0x30...0x39: return b - 0x30
        case 0x41...0x46: return b - 0x41 + 10
        case 0x61...0x66: return b - 0x61 + 10
        default: return nil
        }
    }
}
