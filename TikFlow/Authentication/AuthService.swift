import Foundation

enum AuthState: Sendable, Equatable {
    case signedOut
    case authenticating
    case signedIn(role: String, username: String)
}

private final class AuthObserverBox: @unchecked Sendable {
    var token: NSObjectProtocol?
}

@MainActor
final class AuthService: ObservableObject {
    @Published private(set) var state: AuthState = .signedOut
    @Published private(set) var lastError: String?

    private let api = APIClient.shared
    private let observerBox = AuthObserverBox()

    init() {
        observerBox.token = NotificationCenter.default.addObserver(
            forName: TikFlowConstants.sessionDidExpire, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.state = .signedOut
                self?.lastError = "Phiên đăng nhập hết hạn. Vui lòng đăng nhập lại."
            }
        }
    }

    deinit {
        if let token = observerBox.token {
            NotificationCenter.default.removeObserver(token)
        }
    }

    var isSignedIn: Bool {
        if case .signedIn = state { return true }
        return false
    }

    func login(username: String, password: String) async {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !password.isEmpty else {
            lastError = "Vui lòng nhập username và password"
            return
        }
        state = .authenticating
        lastError = nil
        do {
            let res = try await api.login(username: u, password: password)
            var csrf = ""
            var displayUsername = res.user?.username ?? u
            var role = res.role ?? res.user?.role ?? "friend"
            var token = res.bearerToken
            var expiry = res.expiresIn.map { Date().timeIntervalSince1970 + $0 }
            do {
                let me: MeResponse = try await api.request(TikFlowConstants.mePath, retryOn401: false)
                if me.ok == false { throw APIError.unauthorized }
                csrf = me.csrf ?? ""
                displayUsername = me.username ?? me.user?.username ?? displayUsername
                role = me.role ?? me.user?.role ?? role
                if let t = me.token, !t.isEmpty { token = t }
                if let e = me.expiresIn { expiry = Date().timeIntervalSince1970 + e }
            } catch {
                // /api/auth/me is optional enrichment. A successful login response
                // is sufficient to enter the dashboard.
                csrf = StoredSession.load()?.csrf ?? ""
            }
            var stored = StoredSession.load()
            stored?.csrf = csrf
            stored?.username = displayUsername
            stored?.role = role
            stored?.bearerToken = token
            stored?.expiresAt = expiry
            try? stored?.save()
            state = .signedIn(role: role, username: displayUsername)
        } catch {
            StoredSession.clear()
            state = .signedOut
            lastError = error.localizedDescription
        }
    }

    func restoreSession() async {
        guard var current = StoredSession.load() else {
            state = .signedOut
            return
        }
        state = .authenticating
        if current.isExpired {
            guard await api.refreshSession() else {
                StoredSession.clear()
                state = .signedOut
                lastError = "Phiên đăng nhập đã hết hạn"
                return
            }
            current = StoredSession.load() ?? current
        }
        do {
            var updated = current
            do {
                let me: MeResponse = try await api.request(TikFlowConstants.mePath, retryOn401: false)
                if me.ok == false { throw APIError.unauthorized }
                if let csrf = me.csrf, !csrf.isEmpty { updated.csrf = csrf }
                updated.username = me.username ?? me.user?.username ?? current.username
                updated.role = me.role ?? me.user?.role ?? current.role
                if let token = me.token, !token.isEmpty { updated.bearerToken = token }
                if let e = me.expiresIn { updated.expiresAt = Date().timeIntervalSince1970 + e }
            } catch APIError.unauthorized {
                guard current.bearerToken == nil else {
                    // /me may not accept bearer tokens; the token itself is still valid.
                    try? updated.save()
                    state = .signedIn(role: updated.role, username: updated.username)
                    return
                }
                StoredSession.clear()
                state = .signedOut
                lastError = "Phiên đăng nhập hết hạn"
                return
            } catch {
                // Offline or endpoint missing: keep the stored session and let
                // individual API calls report their own errors.
            }
            try? updated.save()
            state = .signedIn(role: updated.role, username: updated.username)
        } catch {
            StoredSession.clear()
            state = .signedOut
            lastError = error.localizedDescription
        }
    }

    func logout() async {
        try? await api.rawRequest("/api/auth/logout", method: "POST", retryOn401: false)
        StoredSession.clear()
        state = .signedOut
    }
}
