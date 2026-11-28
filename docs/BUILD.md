# Build & Install

This repository was produced on Linux. There is **no Swift/Xcode toolchain in the build environment**, so nothing here has been compiled. The steps below are for a Mac with Xcode 16+ and a paid Apple Developer account.

## Prerequisites
- macOS with Xcode 16+ (Swift 6 toolchain)
- XcodeGen: `brew install xcodegen`
- Apple Developer team with the **Packet Tunnel Provider** entitlement approved for bundle id `com.tikflow.vpn.TikFlowTunnel`
- iPhone 11 running a supported iOS (deployment target is iOS 16.0)
- A real friend account on `vn-hn.cldcode.host:23952`

## Generate and configure
1. `xcodegen generate`
2. Open `TikFlow.xcodeproj`.
3. Set `DEVELOPMENT_TEAM` in project settings to your team ID (the placeholder is `YOUR_TEAM_ID`).
4. Confirm both targets have:
   - `com.apple.developer.networking.networkextension = packet-tunnel-provider`
   - App Group `group.com.tikflow.vpn`
5. Confirm the app target ATS exception for `vn-hn.cldcode.host` exists (the API is plain HTTP today).

## Build
- Select the `TikFlow` scheme and a generic iOS device target.
- `xcodebuild -scheme TikFlow -configuration Release -destination generic/platform=iOS archive -archivePath build/TikFlow.xcarchive`
- Export an ad-hoc/development IPA with your provisioning profile:
  `xcodebuild -exportArchive -archivePath build/TikFlow.xcarchive -exportPath build -exportOptionsPlist exportOptions.plist`

## Install on iPhone 11
- Development: connect the device and run from Xcode, or use Apple Configurator / `ios-deploy` with the development IPA.
- The entitlement is not available by default; a signed profile containing `packet-tunnel-provider` is mandatory or the tunnel cannot be installed.

## Verification checklist (must be done on device; not done here)
1. Login with correct credentials; verify session persists after restart (Keychain).
2. Login with wrong credentials; verify exact error text.
3. Force token expiry (server-side session reset); verify 401 → `/api/auth/me` refresh → retry.
4. Tap Connect; verify `Connected` only after `startTunnel` completion and real packets flowing.
5. Disconnect; verify status and that counters stop.
6. Wi-Fi → cellular and cellular → Wi-Fi; verify path monitor logs a reconnect and traffic resumes.
7. Airplane mode mid-tunnel; verify reconnect behaviour.
8. IPv4 and IPv6 connectivity through the tunnel.
9. DNS leak check (e.g. `dnsleaktest.com`) and IPv6 leak check.
10. Real throughput: compare dashboard bytes against the server-side `/api/friend/live` counters.
11. CPU/RAM/energy using Xcode Instruments (Network, Allocations, Energy).
12. Security: confirm no secrets in logs, TLS certificate validation active, no MITM of third-party TLS.

## Known verification gaps
- Local Linux workspace has no Swift toolchain; compile/archive/8 unit tests are verified by GitHub Actions run `46123610898` (`macos-15`, Xcode 16.4), release `v30` (`TikFlow-unsigned.ipa`). No device run and no authenticated API call has been performed. No VPN tunnel has been proven operational.
- The TCP-in-tunnel path uses a compact userspace TCP implementation; it requires on-device validation under real traffic before being considered production-ready. ICMP is not relayed; ping inside the tunnel is unavailable.
- The backend API is plain HTTP on 23952; the ATS exception in `Info.plist` is required. Do not disable TLS verification anywhere — there is simply no TLS endpoint today.
- The public `vn-hn.cldcode.host:23952` deployment uses a different DB from the credential-generating workspace, so a valid UUID must be deployed there before device tests can succeed.
