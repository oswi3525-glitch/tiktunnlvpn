import Foundation

struct LoginRequest: Encodable, Sendable {
    let username: String
    let password: String
}

struct LoginResponse: Decodable, Sendable {
    let csrf: String?
    let role: String?
    let ok: Bool?
    let error: String?
    let message: String?
    let token: String?
    let accessToken: String?
    let refreshToken: String?
    let expiresIn: Double?
    let user: AuthUser?

    var bearerToken: String? {
        if let token, !token.isEmpty { return token }
        if let accessToken, !accessToken.isEmpty { return accessToken }
        return nil
    }
}

struct AuthUser: Decodable, Sendable {
    let username: String?
    let displayName: String?
    let role: String?
}

struct RefreshRequest: Encodable, Sendable {
    let refreshToken: String
}

struct RefreshResponse: Decodable, Sendable {
    let ok: Bool?
    let token: String?
    let accessToken: String?
    let refreshToken: String?
    let expiresIn: Double?
    let csrf: String?
    let error: String?

    var bearerToken: String? {
        if let token, !token.isEmpty { return token }
        if let accessToken, !accessToken.isEmpty { return accessToken }
        return nil
    }
}

struct MeResponse: Decodable, Sendable {
    let ok: Bool?
    let role: String?
    let username: String?
    let displayName: String?
    let csrf: String?
    let error: String?
    let token: String?
    let expiresIn: Double?
    let user: AuthUser?
}

struct FriendMe: Decodable, Sendable {
    let user: FriendUser
}

struct FriendUser: Decodable, Sendable {
    let username: String
    let displayName: String
    let enabled: Bool
    let exhausted: Bool
    let quotaBytes: Int64?
    let usedUpload: Int64?
    let usedDownload: Int64?
    let expiresAt: String?
}

struct FriendLive: Decodable, Sendable {
    let active: Bool
    let usedBytes: Int64
    let remainingBytes: Int64?
    let downBps: Double
    let upBps: Double
}

struct FriendUsage: Decodable, Sendable {
    let usedBytes: Int64
}

struct ImportResponse: Decodable, Sendable {
    let ok: Bool
    let ready: Bool?
    let uri: String?
    let remainingBytes: Int64?
    let serverReady: Bool?
    let links: ImportLinks?
    let fallback: ImportFallback?
    let error: String?
}

struct ImportLinks: Decodable, Sendable {
    let subscription: String?
    let node: String?
}

struct ImportFallback: Decodable, Sendable {
    let openUrl: String?
    let fileUrl: String?
}

struct DeviceProfile: Encodable, Sendable {
    let id: String
    let name: String
    let platform: String
    let kind: String
    let agentHash: String
    let clientVersion: String
}

struct SpeedtestRecord: Decodable, Sendable {
    let ts: String
    let mode: String
    let pingMs: Double
    let jitterMs: Double
    let packetLossPct: Double
    let downloadMbps: Double
    let uploadMbps: Double
    let bytesUsed: Int64
    let durationS: Double
    let server: String?
    let verified: Bool?
}

struct SpeedtestsResponse: Decodable, Sendable {
    let tests: [SpeedtestRecord]
}

struct SpeedtestUpload: Encodable, Sendable {
    let mode: String
    let verified: Bool
    let pingMs: Double
    let jitterMs: Double
    let packetLossPct: Double
    let downloadMbps: Double
    let uploadMbps: Double
    let bytesUsed: Int64
    let durationS: Double
    let server: String
}

struct VPNConfigPayload: Decodable, Sendable {
    let uuid: String?
    let address: String?
    let port: Int?
    let network: String?
    let security: String?
    let sni: String?
    let host: String?
    let path: String?
    let flow: String?
    let name: String?
    let mtu: Int?
}

struct VPNConfigResponse: Decodable, Sendable {
    let ok: Bool
    let ready: Bool?
    let serverReady: Bool?
    let accountReady: Bool?
    let configReady: Bool?
    let uri: String?
    let config: VPNConfigPayload?
    let subscriptionURL: String?
    let mode: String?
    let error: String?

    var isReady: Bool {
        ok && ready == true && serverReady != false && accountReady != false && configReady != false
    }
}

struct VPNStatusResponse: Decodable, Sendable {
    let ok: Bool
    let serverReady: Bool?
    let accountReady: Bool?
    let configReady: Bool?
    let tunnelActive: Bool?
    let lastTrafficAt: String?
    let usedBytes: Int64?
    let remainingBytes: Int64?
    let mode: String?
    let publicEndpoint: String?
    let serverTime: String?
    let error: String?
}

struct VPNMetricsServer: Decodable, Sendable {
    let apiLatencyMs: Double?
    let reachable: Bool?
    let mode: String?
}

struct VPNMetricsResponse: Decodable, Sendable {
    let ok: Bool
    let generatedAt: String?
    let scope: String?
    let active: Bool?
    let tunnelOpen: Bool?
    let lastTrafficAt: String?
    let usedUpload: Int64?
    let usedDownload: Int64?
    let usedBytes: Int64?
    let overheadBytes: Int64?
    let quotaBytes: Int64?
    let remainingBytes: Int64?
    let upBps: Double?
    let downBps: Double?
    let totalBps: Double?
    let rateWindowMs: Int?
    let rateSource: String?
    let liveUpBps: Double?
    let liveDownBps: Double?
    let server: VPNMetricsServer?
    let note: String?
}

struct EmptyResponse: Decodable, Sendable {}
