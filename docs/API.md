# API Documentation

Base URL: `http://vn-hn.cldcode.host:23952` (plain HTTP — see Security gaps).

## Observed (live, verified from server-served client code and HTTP probes)

| Method | Path | Auth | Purpose |
|---|---|---|---|
| POST | `/api/auth/login` | no | `{username, password}` → `{csrf, role, ok?}`, sets session cookies |
| GET | `/api/auth/me` | cookie | Validate session, return fresh `csrf`, role, display name |
| POST | `/api/auth/logout` | cookie + CSRF | End session |
| GET | `/api/friend/me` | cookie | User profile, quota, expiry, used upload/download |
| GET | `/api/friend/live` | cookie | Active session, used bytes, down/up bps |
| GET | `/api/friend/usage` | cookie | Usage totals |
| GET | `/api/friend/devices?device=<id>` | cookie | Device activity |
| POST | `/api/friend/devices/register` | cookie + CSRF | Register `{id, name, platform, kind, agent_hash, client_version}` |
| PATCH | `/api/friend/devices/<id>` | cookie + CSRF | Rename device |
| GET | `/api/friend/import?device=<id>` | cookie | `{ok, ready, uri, server_ready, links, fallback, remaining_bytes}` |
| GET | `/api/friend/import/experimental` | cookie | Experimental VLESS/WS config |
| GET | `/api/friend/speedtests?limit=10` | cookie | Speed test history |
| POST | `/api/friend/speedtest` | cookie + CSRF | Save test result |
| POST | `/api/friend/password` | cookie + CSRF | Change password |
| GET | `/api/net/ping?i=&t=` | probe | Latency sample used by the web speed test |
| GET | `/api/net/download?bytes=&i=&t=` | probe | Download payload with `x-payload-bytes` header |
| POST | `/api/net/upload?i=&t=` | probe | Upload payload |
| GET/POST | `/api/diagnostics/run` | cookie | Server-side diagnostic checks |
| GET | `/api/monitor/server`, `/api/monitor/network`, `/api/monitor/latency`, `/api/monitor/performance` | admin cookie | Server/network telemetry |
| GET | `/api/admin/overview` | admin cookie | Overview incl. `sing_box`, `public_endpoint` |
| GET | `/api/admin/users` | admin cookie | User management |

Requests with a body send `Content-Type: application/json` and `x-csrf-token`.
On `401 {"ok":false,"error":"unauthorized"}`, the existing web client calls `/api/auth/me` to refresh CSRF and retries once. `TikFlow` mirrors this behaviour.

## Not present on the server (requested by the specification, not fabricated)
- `POST /api/auth/refresh`
- `GET /api/vpn/config`, `GET /api/vpn/status`, `GET /api/vpn/metrics`

The iOS client obtains the VLESS URI from `/api/friend/import` instead, and derives status/metrics locally from the real packet flow plus `/api/friend/live`.

## Security gaps (server-side, out of client-only scope)
- Control API is plain HTTP on 23952; credentials and CSRF tokens traverse the network unencrypted. Recommended: terminate TLS on 23952 or place an HTTPS reverse proxy in front, then remove the ATS exception.
- Session is cookie-based without an explicit expiry field exposed to the client; token revocation is via `logout` only.
- Rate limiting exists on login (429 observed in code paths) but was not load-tested.
