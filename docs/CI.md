# GitHub Actions — unsigned IPA + Release

Workflow: `.github/workflows/ios-build.yml`. Runs on `macos-15` with Xcode 16.4.

Current state: build run `46107254972` succeeded, 5/5 unit tests passed, and an unsigned IPA was published to GitHub Release `v29` (`TikFlow-unsigned.ipa`). App version is `0.1.0`. Login now targets `/api/tikfl/login` with a fallback to `/api/auth/login`. Documentation-only pushes are ignored via `paths-ignore` so they do not trigger rebuilds. Xcode 16.2 was replaced with 16.4 because the runner image no longer ships the iOS 18.2 simulator runtime required by `actool`.
Triggered by a push to `main` or manually via `workflow_dispatch`.

The workflow **does not sign anything**. It builds an unsigned archive, packages the
`.app` into an IPA, uploads it as a workflow artifact, and publishes it as a GitHub
Release asset tagged `v<run_number>`. No Apple Developer secrets are required.

## Why unsigned
The `packet-tunnel-provider` entitlement is not available without Apple approval,
and no signing material was provided. An unsigned IPA lets the build be verified and
re-signed locally with your own certificate and profile.

## Outputs
- Workflow artifact: `TikFlow-unsigned-IPA`
- GitHub Release: `v<run_number>` with `TikFlow-unsigned.ipa`

## Signing locally
After downloading the IPA:
1. Unzip: `unzip TikFlow-unsigned.ipa -d PayloadDir`
2. Sign the extension first, then the app, with your own entitlements/profiles:
   `codesign -f -s "iPhone Developer: ..." --entitlements TikFlowTunnel.entitlements PayloadDir/Payload/TikFlow.app/PlugIns/TikFlowTunnel.appex`
   `codesign -f -s "iPhone Developer: ..." --entitlements TikFlow.entitlements PayloadDir/Payload/TikFlow.app`
3. Rezip: `cd PayloadDir && zip -qry ../TikFlow-signed.ipa Payload`
4. Install via Apple Configurator / Xcode Devices / Sideloadly. Your provisioning
   profile must contain `packet-tunnel-provider` and the device UDID.

## Current state
This workflow has not yet completed a successful build. Compile errors, if any, are
uploaded as the `build-log` artifact on failure.

## Still required for a working VPN
- A real friend account on `vn-hn.cldcode.host:23952` for login/config retrieval.
- On-device tests from `docs/BUILD.md`; a successful build does not prove the tunnel works.
- VLESS config from `/api/friend/import` depends on the live server state.
