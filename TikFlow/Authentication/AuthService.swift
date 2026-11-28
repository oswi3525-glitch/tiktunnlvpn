import Foundation

enum AuthState: Sendable, Equatable {
    case signedOut
    case authenticating
    case signedIn(role: String, username: String)
}

@MainActor
final class AuthService: ObservableObject {
    @Published private(set) var state: AuthState = .signedOut
    @Published private(set) var lastError: String?

    private let api = APIClient.shared

    init() {
        if StoredSession.load() != nil {
            state = .signedOut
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
            let me: MeResponse = try await api.request("/api/auth/me", retryOn401: false)
            if me.ok == false { throw APIError.unauthorized }
            var stored = StoredSession.load()
            let resolvedCSRF = me.csrf ?? stored?.csrf ?? ""
            let resolvedUsername = me.username ?? u
            let resolvedRole = me.role ?? res.role ?? stored?.role ?? "friend"
            stored?.csrf = resolvedCSRF
            stored?.username = resolvedUsername
            stored?.role = resolvedRole
            try? stored?.save()
            state = .signedIn(role: resolvedRole, username: resolvedUsername)
        } catch {
            StoredSession.clear()
            state = .signedOut
            lastError = error.localizedDescription
        }
    }

    func restoreSession() async {
        guard let s = StoredSession.load() else {
            state = .signedOut
            return
        }
        state = .authenticating
        do {
            let me: MeResponse = try await api.request("/api/auth/me", retryOn401: false)
            if me.ok == false { throw APIError.unauthorized }
            var updated = s
            if let csrf = me.csrf, !csrf.isEmpty { updated.csrf = csrf }
            updated.username = me.username ?? s.username
            updated.role = me.role ?? s.role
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
