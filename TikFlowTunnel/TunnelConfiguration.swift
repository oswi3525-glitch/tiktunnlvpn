import Foundation

enum TunnelConfigError: LocalizedError {
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let m): return "Cấu hình tunnel không hợp lệ: \(m)"
        }
    }
}

extension TunnelConfiguration {
    static func from(providerConfiguration: [String: Any]?) throws -> TunnelConfiguration {
        guard let d = providerConfiguration,
              let uuid = d["uuid"] as? String,
              let address = d["address"] as? String,
              let port = d["port"] as? Int else {
            throw TunnelConfigError.invalid("thiếu uuid/address/port")
        }
        let network = VLESSNetwork(rawValue: (d["network"] as? String) ?? "tcp") ?? .tcp
        let security = VLESSSecurity(rawValue: (d["security"] as? String) ?? "tls") ?? .tls
        return TunnelConfiguration(
            uuid: uuid,
            address: address,
            port: port,
            network: network,
            security: security,
            sni: d["sni"] as? String,
            host: d["host"] as? String,
            path: d["path"] as? String,
            flow: d["flow"] as? String,
            name: nil,
            mtu: (d["mtu"] as? Int) ?? TunnelConfiguration.defaultMTU
        )
    }
}
