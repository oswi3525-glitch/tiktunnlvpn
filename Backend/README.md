# Backend scope

No backend source is implemented here. Per the client-only decision, the existing
service on `vn-hn.cldcode.host:23952` (Fastify API + sing-box) is consumed as-is and
was not modified. `docs/AUDIT.md` and `docs/API.md` document what is actually running
and which requested endpoints are absent.

The directory layout below is reserved for a future server-side change only if
SSH/root access is granted:

- `Authentication/` — token/session issuance and revocation
- `VPNManagement/` — VLESS config issuance and per-user key lifecycle
- `Metrics/` — session telemetry aggregation
- `Database/` — account/session persistence
- `API/` — Fastify route definitions

Nothing in these folders is wired into the iOS client today.
