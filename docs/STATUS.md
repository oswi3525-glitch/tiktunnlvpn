# Status — Completed vs Missing

## Build status
- GitHub Actions run `46123610898` passed with Xcode 16.4 on `macos-15`; 8/8 unit tests passed, unsigned archive/IPA published as release `v30`.
- Unsigned IPA published to GitHub Release `v29` as `TikFlow-unsigned.ipa`.
- Light/dark/system themes are selectable in Settings; VLESS handshake now sends the flow addon when configured.
- App version `0.1.0`; each signed-in account shows its own VLESS UUID on the dashboard.
- Still not installed or run on an iPhone 11; signing, VPN consent and device tests remain with the user.

## Completed (compiled; not device-verified)
- Repository audit and live VPS protocol identification (VLESS/sing-box, not WireGuard).
- iOS client structure per requested layout (`TikFlow/`, `TikFlowTunnel/`, `Shared/`, `Backend/`, `docs/`).
- Auth against the real `/api/auth/login`, `/api/auth/me`, `/api/auth/logout` flow with cookie + CSRF handling and 401 refresh.
- Keychain session storage (`WhenUnlockedThisDeviceOnly`); no password persisted.
- VLESS URI parsing (TCP/WS, TLS/none, SNI/host/path/flow), with strict validation.
- `NEPacketTunnelProvider` with IPv4 + IPv6 default routes, DNS sent through the tunnel, MTU, `includeAllNetworks`, local-network exclusion.
- Native VLESS transport over Network.framework (TLS 1.2+, WebSocket framing when configured).
- Packet path: IPv4/IPv6 parse + checksums, per-flow TCP termination, UDP framing, idle eviction, batching via `readPackets`, async processing.
- Metrics counters (bytes, packets, speeds, duration, reconnects) published to the app through the App Group once per second.
- SwiftUI login + dark dashboard with real values: status, RTT, down/up speed, total/down/up bytes, duration, VPS status, tunnel phase, realtime chart, settings and logout.
- Selective, versioned compression primitive with size/entropy checks, CRC32 verification and decompression-bomb limit (not wired into the VLESS path because the server cannot decompress it).
- Assets regenerated from the supplied gateway illustration: app icon, in-app images, launch image, accent colors and external banner/icon; generator kept in `scripts/generate_assets.py`.
- Account quota display and full data-usage breakdown from `/api/friend/me`, `/api/friend/usage`, `/api/friend/live` and `/api/friend/speedtests`.
- App lock via Face ID/PIN, keychain-backed SPKI SHA-256 pinning with TLS verify block, TCP keepalive/no-delay, and 5 ms packet batching.
- Extension-point protocols for future transports/scheduling/congestion/quality prediction.

## Missing / not done
- **No device test** (Linux environment; IPA built on GitHub Actions but not installed or exercised on iPhone).
- **No authenticated verification**: no account credentials were supplied, so login, config retrieval, and real VLESS handshake are untested.
- **No VPS-side changes** (client-only scope): HTTPS on 23952 and deployment of the correct account/DB to the public endpoint are still pending. `/api/auth/refresh` and `/api/vpn/config|status|metrics` **do exist** in the referenced backend (`APP_API.md`) and are now consumed by the client.
- **TLS trust model**: certificate validation uses system trust; no server public-key pinning is configured because no pin material was provided.
- **TCP userspace stack** is compact and needs real-traffic hardening (window scaling, SACK, out-of-order reassembly, PMTUD). It is not claimed production-ready.
- **RTT/jitter** currently measured to the HTTP control endpoint (`/api/net/ping`), not to the VLESS data path.
- **Packet loss, CPU/memory usage of the tunnel process** are not measured: the APIs requested for them either do not exist or are admin-only.
- All 16 mandatory tests in the specification remain unexecuted.

## Correctness rule applied
Nothing is reported as working. The tunnel state becomes `Connected` only after `setTunnelNetworkSettings` completes successfully in the provider; the UI mirrors `NEVPNStatus` rather than assuming success.
