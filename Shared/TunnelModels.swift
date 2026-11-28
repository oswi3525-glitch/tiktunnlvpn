import Foundation

enum TikFlowConstants {
    static let appGroup = "group.com.tikflow.vpn"
    static let apiBaseURL = "http://vn-hn.cldcode.host:23952"
    static let apiHost = "vn-hn.cldcode.host"
    static let apiPort = 23952
    static let loginPath = "/api/tikfl/login"
    static let legacyLoginPath = "/api/auth/login"
    static let refreshPath = "/api/auth/refresh"
    static let mePath = "/api/auth/me"
    static let sessionDidExpire = Notification.Name("tikflow.session.didExpire")
    static let sessionCookieName = "tiktunnel_session"
    static let csrfCookieName = "tiktunnel_csrf"

    static let configKey = "tikflow.tunnel.config"
    static let metricsKey = "tikflow.tunnel.metrics"
    static let deviceIDKey = "tikflow.device.id"

    static let tunnelBundleID = "com.tikflow.vpn.TikFlowTunnel"
    static let configMarkerKey = "tikflow.installed"
}

enum VLESSNetwork: String, Codable, Sendable {
    case tcp
    case ws
}

enum VLESSSecurity: String, Codable, Sendable {
    case tls
    case none
}

struct TunnelConfiguration: Codable, Sendable, Equatable {
    var uuid: String
    var address: String
    var port: Int
    var network: VLESSNetwork
    var security: VLESSSecurity
    var sni: String?
    var host: String?
    var path: String?
    var flow: String?
    var name: String?
    var mtu: Int

    static let defaultMTU = 1420

    enum CodingKeys: String, CodingKey {
        case uuid, address, port, network, security, sni, host, path, flow, name, mtu
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try c.decode(String.self, forKey: .uuid)
        address = try c.decode(String.self, forKey: .address)
        port = try c.decode(Int.self, forKey: .port)
        network = (try? c.decode(VLESSNetwork.self, forKey: .network)) ?? .tcp
        security = (try? c.decode(VLESSSecurity.self, forKey: .security)) ?? .tls
        sni = try? c.decode(String.self, forKey: .sni)
        host = try? c.decode(String.self, forKey: .host)
        path = try? c.decode(String.self, forKey: .path)
        flow = try? c.decode(String.self, forKey: .flow)
        name = try? c.decode(String.self, forKey: .name)
        mtu = (try? c.decode(Int.self, forKey: .mtu)) ?? Self.defaultMTU
    }

    init(uuid: String, address: String, port: Int, network: VLESSNetwork = .tcp,
         security: VLESSSecurity = .tls, sni: String? = nil, host: String? = nil,
         path: String? = nil, flow: String? = nil, name: String? = nil,
         mtu: Int = Self.defaultMTU) {
        self.uuid = uuid
        self.address = address
        self.port = port
        self.network = network
        self.security = security
        self.sni = sni
        self.host = host
        self.path = path
        self.flow = flow
        self.name = name
        self.mtu = mtu
    }
}
