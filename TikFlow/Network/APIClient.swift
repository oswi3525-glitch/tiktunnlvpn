import Foundation

enum APIError: LocalizedError, Equatable {
    case unauthorized
    case server(String)
    case transport(String)
    case invalidResponse
    case rateLimited
    case missingEndpoint

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Phiên đăng nhập hết hạn. Vui lòng đăng nhập lại."
        case .server(let m): return APIError.friendly(m)
        case .transport(let m): return "Không kết nối được máy chủ: \(m)"
        case .invalidResponse: return "Phản hồi máy chủ không hợp lệ"
        case .rateLimited: return "Quá nhiều yêu cầu. Vui lòng thử lại sau."
        case .missingEndpoint: return "Endpoint không tồn tại trên máy chủ"
        }
    }

    static func friendly(_ code: String) -> String {
        switch code.lowercased() {
        case "invalid_credentials", "bad_credentials", "wrong_password":
            return "Tên đăng nhập hoặc mật khẩu không đúng"
        case "user_not_found", "unknown_user":
            return "Không tìm thấy tài khoản"
        case "account_disabled", "disabled", "suspended", "account_unavailable":
            return "Tài khoản đã bị khóa hoặc không khả dụng"
        case "exhausted", "quota_exceeded", "expired":
            return "Tài khoản đã hết hạn hoặc hết dung lượng"
        case "invalid_refresh":
            return "Phiên đăng nhập hết hạn. Vui lòng đăng nhập lại."
        case "unauthorized":
            return "Phiên đăng nhập hết hạn. Vui lòng đăng nhập lại."
        case "csrf_failed", "bad_csrf", "csrf_mismatch":
            return "Phiên bảo mật không hợp lệ. Vui lòng đăng nhập lại."
        case "too_many_attempts":
            return "Quá nhiều lần đăng nhập sai. Vui lòng thử lại sau 15 phút."
        default:
            return code
        }
    }
}

actor APIClient {
    static let shared = APIClient()

    private static let maxAttempts = 3

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var refreshTask: Task<Bool, Never>?

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.httpCookieStorage = nil
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 30
            config.urlCache = nil
            config.httpMaximumConnectionsPerHost = 4
            self.session = URLSession(configuration: config)
        }
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        self.decoder = d
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        self.encoder = e
    }

    func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil,
                               requiresAuth: Bool = true, retryOn401: Bool = true) async throws -> T {
        let data = try await rawRequest(path, method: method, body: body,
                                        requiresAuth: requiresAuth, retryOn401: retryOn401)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.invalidResponse
        }
    }

    func rawRequest(_ path: String, method: String = "GET", body: Data? = nil,
                    requiresAuth: Bool = true, retryOn401: Bool = true,
                    attempt: Int = 0) async throws -> Data {
        guard let url = URL(string: TikFlowConstants.apiBaseURL + path) else {
            throw APIError.transport("URL không hợp lệ")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 12
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.httpBody = body

        if requiresAuth, let s = StoredSession.load() {
            if !s.cookie.isEmpty { req.setValue(s.cookie, forHTTPHeaderField: "Cookie") }
            if !s.csrf.isEmpty { req.setValue(s.csrf, forHTTPHeaderField: "x-csrf-token") }
            if let token = s.bearerToken, !token.isEmpty {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
        }

        let (data, response) = try await performWithRetry(req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let errText = errorText(from: data)

        if status == 404 { throw APIError.missingEndpoint }

        if status == 401 && retryOn401 && requiresAuth {
            let canRefreshToken = StoredSession.load()?.refreshToken != nil
            let refreshed = canRefreshToken ? await refreshSession() : await refreshCSRF()
            if refreshed {
                return try await rawRequest(path, method: method, body: body,
                                            requiresAuth: requiresAuth, retryOn401: false,
                                            attempt: attempt)
            }
            StoredSession.clear()
            NotificationCenter.default.post(name: TikFlowConstants.sessionDidExpire, object: nil)
            throw APIError.unauthorized
        }
        if status == 429 { throw APIError.rateLimited }
        if status >= 500 && attempt < Self.maxAttempts - 1 {
            await Self.backoff(attempt)
            return try await rawRequest(path, method: method, body: body,
                                        requiresAuth: requiresAuth, retryOn401: retryOn401,
                                        attempt: attempt + 1)
        }
        guard (200..<300).contains(status) else {
            throw APIError.server(errText.isEmpty ? "HTTP \(status)" : errText)
        }
        return data
    }

    private func performWithRetry(_ req: URLRequest) async throws -> (Data, URLResponse) {
        var lastError: APIError = .transport("Không xác định")
        for attempt in 0..<Self.maxAttempts {
            do {
                return try await perform(req)
            } catch let error as APIError {
                lastError = error
                guard case .transport = error, attempt < Self.maxAttempts - 1 else { throw error }
            } catch {
                lastError = .transport(error.localizedDescription)
            }
            await Self.backoff(attempt)
        }
        throw lastError
    }

    private static func backoff(_ attempt: Int) async {
        let base = min(2.0, 0.25 * pow(2, Double(attempt)))
        let delay = base + Double.random(in: 0...0.08)
        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
    }

    private func perform(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: req)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }

    private func refreshCSRF() async -> Bool {
        guard var s = StoredSession.load() else { return false }
        guard let url = URL(string: TikFlowConstants.apiBaseURL + TikFlowConstants.mePath) else { return false }
        var req = URLRequest(url: url)
        req.setValue(s.cookie, forHTTPHeaderField: "Cookie")
        do {
            let (data, resp) = try await perform(req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return false }
            let me = try decoder.decode(MeResponse.self, from: data)
            guard let csrf = me.csrf, !csrf.isEmpty else { return false }
            s.csrf = csrf
            try? s.save()
            return true
        } catch {
            return false
        }
    }

    func refreshSession() async -> Bool {
        if let task = refreshTask { return await task.value }
        let session = self.session
        let task = Task { () -> Bool in
            guard var s = StoredSession.load(), let refreshToken = s.refreshToken else { return false }
            guard let url = URL(string: TikFlowConstants.apiBaseURL + TikFlowConstants.refreshPath) else { return false }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 12
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            req.httpBody = try? encoder.encode(RefreshRequest(refreshToken: refreshToken))
            do {
                let (data, resp) = try await session.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return false }
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                let decoded = try decoder.decode(RefreshResponse.self, from: data)
                guard decoded.ok != false, let token = decoded.bearerToken else { return false }
                s.bearerToken = token
                s.expiresAt = decoded.expiresIn.map { Date().timeIntervalSince1970 + $0 }
                if let next = decoded.refreshToken, !next.isEmpty { s.refreshToken = next }
                if let csrf = decoded.csrf, !csrf.isEmpty { s.csrf = csrf }
                try s.save()
                return true
            } catch {
                return false
            }
        }
        refreshTask = task
        let value = await task.value
        refreshTask = nil
        return value
    }

    private func errorText(from data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data.prefix(200), encoding: .utf8) ?? ""
        }
        return (obj["error"] as? String) ?? (obj["message"] as? String) ?? ""
    }

    func encode<T: Encodable>(_ value: T) -> Data? {
        try? encoder.encode(value)
    }

    func login(username: String, password: String) async throws -> LoginResponse {
        if let result = try await attemptLogin(TikFlowConstants.loginPath, username: username, password: password) {
            return result
        }
        guard let fallback = try await attemptLogin(TikFlowConstants.legacyLoginPath,
                                                    username: username, password: password) else {
            throw APIError.missingEndpoint
        }
        return fallback
    }

    private func attemptLogin(_ path: String, username: String, password: String) async throws -> LoginResponse? {
        guard let url = URL(string: TikFlowConstants.apiBaseURL + path) else {
            throw APIError.transport("URL không hợp lệ")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 12
        req.httpBody = try? JSONEncoder().encode(LoginRequest(username: username, password: password))

        let (data, response) = try await performWithRetry(req)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if status == 404 { return nil }
        let text = String(data: data.prefix(300), encoding: .utf8) ?? ""
        guard (200..<300).contains(status) else {
            if status == 429 { throw APIError.rateLimited }
            let msg = errorText(from: data)
            throw APIError.server(msg.isEmpty ? text : msg)
        }
        let decoded = try decoder.decode(LoginResponse.self, from: data)
        guard decoded.ok != false else {
            throw APIError.server(decoded.error ?? decoded.message ?? "Đăng nhập thất bại")
        }
        let headerValue = http?.value(forHTTPHeaderField: "Set-Cookie") ?? ""
        let cookies = Self.cookiePairs(from: headerValue)
        let sessionCookie = cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        let csrf = decoded.csrf ?? cookies[TikFlowConstants.csrfCookieName] ?? ""
        let token = decoded.bearerToken
        guard !sessionCookie.isEmpty || token != nil else { throw APIError.invalidResponse }
        let stored = StoredSession(
            cookie: sessionCookie,
            csrf: csrf,
            username: decoded.user?.username ?? username,
            role: decoded.role ?? decoded.user?.role ?? "friend",
            expiresAt: decoded.expiresIn.map { Date().timeIntervalSince1970 + $0 },
            bearerToken: token,
            refreshToken: decoded.refreshToken
        )
        try stored.save()
        return decoded
    }

    private static func cookiePairs(from header: String) -> [String: String] {
        var out: [String: String] = [:]
        let ns = header as NSString
        let pattern = ",(?=[^;,=]+=[^;,]*)"
        var pieces: [String] = []
        var start = 0
        if let regex = try? NSRegularExpression(pattern: pattern) {
            for match in regex.matches(in: header, range: NSRange(location: 0, length: ns.length)) {
                pieces.append(ns.substring(with: NSRange(location: start, length: match.range.location - start)))
                start = match.range.location + match.range.length
            }
        }
        pieces.append(ns.substring(from: start))
        for piece in pieces {
            let first = piece.split(separator: ";", maxSplits: 1).first ?? ""
            let kv = first.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespaces)
            let value = kv[1].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !value.isEmpty else { continue }
            out[key] = value
        }
        return out
    }
}
