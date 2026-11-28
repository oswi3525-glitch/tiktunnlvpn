# Final Report — Full Bug Fix & Build Recovery

Checkpoint before work: `d045b16` (tag `checkpoint-pre-bugfix`). Final commit: `86b3593`.
Working tree clean. No `TikTunnel` directory or VPS service was modified.

## 1–3. Errors found, fixed, and files changed
Approximately **65 compiler/configuration errors** across 13 build iterations, plus **6 logic bugs** found by source audit.

Changed files:
- `.github/workflows/ios-build.yml`
- `Tests/TikFlowTests.swift` (new)
- `TikFlow/Network/APIClient.swift`
- `TikFlow/Authentication/AuthService.swift`
- `TikFlow/Monitoring/MetricsStore.swift`
- `TikFlow/UI/DashboardView.swift`
- `TikFlowTunnel/TransportAdapter.swift`
- `TikFlowTunnel/UDPFlow.swift`
- `TikFlowTunnel/IPPacket.swift`
- `TikFlowTunnel/PacketProcessor.swift`
- `TikFlowTunnel/PacketTunnelProvider.swift`
- `TikFlowTunnel/TCPFlow.swift`
- `TikFlowTunnel/WebSocketFramer.swift`
- `project.yml`

Earlier iterations (before this checkpoint) also fixed concurrency, NetworkExtension API misuse, TLS verify-block conversions, asset catalog issues and app-side compile errors; those are recorded in git history.

## 4. Architectural issues fixed
- Extension bundle ID changed to `com.tikflow.vpn.TikFlowTunnel` so it is a proper child of app `com.tikflow.vpn`; this fixes simulator install/test and matches `TikFlowConstants.tunnelBundleID` and the export plist.
- `PinningStore`/`KeychainStore` previously lived only in the app target; both are in `Shared/` so the tunnel target can verify TLS pins.
- Test target added with correct XcodeGen type `bundle.unit-test`, plus a CI step that creates a simulator device before running tests.

## 5. VPN core fixes
- TCP flows now have a 120 s idle timeout and are evicted; duplicate SYN retransmissions no longer create a second VLESS session (resource/memory leak fixed).
- IPv6 extension-header length corrected from `(len + 2) * 8` to `(len + 1) * 8`.
- WebSocket close frame (0x8) now throws instead of returning empty data, preventing a read loop that never terminated.
- Watchdog no longer flags an idle connected tunnel as an error; it now detect a reconnect that stays stuck for 30 s.

## 6. Dependencies
No SPM/CocoaPods/binary dependencies exist or were added. Only Apple frameworks are used. XcodeGen generates the project from `project.yml`.

## 7. Build configuration adjusted
- Xcode 16.4 on `macos-15` (16.2 lacks the matching simulator runtime for `actool`).
- Explicit `PRODUCT_BUNDLE_IDENTIFIER` for app, extension and tests.
- Test target and simulator preparation added to the workflow.

Additional fixes after the first report: login now validates the session with `/api/auth/me` before entering the dashboard; server error codes are mapped to readable Vietnamese messages; `URLSession` no longer stores cookies itself; RTT is re-measured every 10 s; TCP/UDP flow tables are capped (512/256) with idle eviction; TCP pending data, VLESS raw buffer, WebSocket frame buffer and UDP reassembly buffer are all bounded.

## 8. Target results (run `46103601613`)
| Target/step | Result |
|---|---|
| Generate Xcode project | success |
| Prepare simulator | success |
| Unit tests | success — 5/5 passed |
| Build unsigned archive (app + extension) | success |
| Package unsigned IPA | success |
| Upload artifact | success |
| Create GitHub Release | success |

## 9. Test results
`TikFlowTests`: 5 tests, 0 failures (VLESS URI parse, invalid URI rejection, IPv4 checksum/round trip, IPv6 round trip, compression round trip/version guard).
On-device tests (login, tunnel, Wi-Fi/cellular handover, DNS leak, IPv6 leak, memory/CPU) remain **NOT VERIFIED** — no iPhone and no account credentials in this environment.

## 10. Remaining issues / classifications
- FIXED: all items in sections 4–7 above.
- BUILD VERIFIED: app target, extension target, archive, IPA packaging, release upload.
- TEST VERIFIED: 5 unit tests on simulator.
- BLOCKED: code signing and installation on iPhone (no certificate/profile provided; user will sign manually).
- NOT VERIFIED: authenticated login against the live VPS, real VLESS handshake, tunnel throughput, on-device stability, memory/energy profiling.
- No severe crash or leak was detected by static audit; dynamic leak testing remains unverified.

## 11. Installation
1. Download `TikFlow-unsigned.ipa` from Release `v21`.
2. Sign with your own certificate and a provisioning profile containing `packet-tunnel-provider` and the device UDID; sign the extension first, then the app.
3. Install via Apple Configurator / Xcode Devices / Sideloadly.

## 12. IPA location
- Release: `https://github.com/oswi3525-glitch/tiktunnlvpn/releases/tag/v28`
- Asset: `TikFlow-unsigned.ipa` (~503 KB)
- Workflow artifact name: `TikFlow-unsigned-IPA`
- Runner-side path at build time: `$RUNNER_TEMP/TikFlow-unsigned.ipa`
