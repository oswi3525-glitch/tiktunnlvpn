# Phase 1 — VPS & Repository Audit

Date: 2026-11-28. All findings are from live probes; nothing was guessed from port numbers.

## Repository
- Single commit `712ace1`, only `README.md` ("# tiktunnlvpn").
- No iOS project, entitlements, or deployment target existed to preserve. This is a greenfield client.

## VPS `vn-hn.cldcode.host`
- DNS A record: `117.5.211.146` (also `vn-hn.cloudcode.io.vn`).
- Reachability:
  - TCP/22: closed/filtered — no SSH access from this environment, no SSH keys present.
  - TCP/80: openresty default site.
  - TCP/443: TLS service; rejects client SNI with fatal alert 112 (`unrecognized_name`) for the hostnames probed. Likely requires a configured SNI from the account's VLESS URI.
  - TCP/23952: HTTP control panel + API, **not** a raw VPN socket. No TLS on this port.
  - UDP/23952: no response to probe (inconclusive).
  - UDP/51820 (WireGuard): no service detected.

## Actual VPN protocol (read from server-served `app.js`, not inferred)
- Engine: **sing-box**.
- Public mode: **VLESS over TCP**; UI explicitly states the forwarder blocks WebSocket, so the WS path is not used in the public configuration.
- Experimental branch: VLESS/VMess with WebSocket/TLS/SNI options, disabled by default.
- Client: Shadowrocket via subscription URL or VLESS URI from `/api/friend/import?device=<id>`.
- **WireGuard is not deployed.** No configuration was changed on the VPS.

## Authentication already present
- `POST /api/auth/login` — username/password; sets cookies; response includes `csrf` and `role`.
- `GET /api/auth/me` — validates session, returns fresh CSRF.
- `POST /api/auth/logout`.
- CSRF token in `x-csrf-token` header, read from `tiktunnel_csrf` cookie / login response.
- All `/api/friend/*`, `/api/admin/*`, `/api/monitor/*`, `/api/diagnostics/*` endpoints return `401` without a session.
- Framework: Fastify (from `{"message":"Route GET:/vpn not found","error":"Not Found","statusCode":404}`).
- Plain HTTP on 23952; an ATS exception is required in the iOS app (documented in API.md as a known gap).

## Server-side capabilities (re-audited 2026-11-28 against the referenced backend)
- `/api/auth/refresh`, `/api/vpn/config`, `/api/vpn/status`, `/api/vpn/metrics` **do exist** in the current `oswi3525-glitch/v2ray` repository (`APP_API.md`, `tests/app-api-test.js`) and are now integrated into the client. The earlier note that they were absent described an older deployment.
- Bearer token auth exists; refresh tokens are single-use and rotated. Tokens are stored server-side as SHA-256 hashes.
- No public-key pinning metadata is exposed by the server; the client keeps a user-supplied pin store for VLESS TLS only.
- Server CPU/RAM metrics are admin-only (`/api/monitor/server`), so a normal friend account cannot show them in-app. The dashboard therefore shows session/live data available to the account plus locally measured tunnel metrics.
- The public host is a different deployment/DB from the workspace that generated the credentials (`CONNECTIVITY_AUDIT.md` in the reference repo), so UUID-based VLESS auth cannot be verified from this client workspace.

## Permissions still required for any VPS-side work
- SSH access (currently port 22 filtered, no credentials supplied).
- Root/sudo to inspect firewall, interfaces, running processes, and to add any service.
- A friend account (username/password) to exercise authenticated endpoints end-to-end.
