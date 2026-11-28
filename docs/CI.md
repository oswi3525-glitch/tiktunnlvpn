# GitHub Actions iOS build

Workflow: `.github/workflows/ios-build.yml`. Runs on `macos-15` with Xcode 16.2.
It is triggered by a push to `main` or manually via `workflow_dispatch`.

Two jobs:
- `compile-check` — always runs, builds with signing disabled so Swift/compile errors surface without any secrets.
- `signed-ipa` — only runs when repository variable `ENABLE_SIGNED_BUILD` equals `true`; produces the IPA.

## Important limitations
- macOS runners are free for public repositories only. For a private repo this consumes GitHub Actions minutes.
- The `packet-tunnel-provider` entitlement is **not granted by default**. Your App ID must have it approved by Apple and both provisioning profiles must contain it. Without that, the archive will fail at codesign no matter what the workflow does.
- This workflow has never been executed. The Swift sources in this repo have not been compiled anywhere; expect compile errors on the first run. The build log is uploaded as an artifact on failure.

## Current state
First run (`46098606975`) failed at "Decode signing assets" with `Missing secret CERT_BASE64`. This is expected: no signing secrets are configured yet. No Swift compilation has happened.

## Required GitHub Secrets (Settings → Secrets and variables → Actions)
| Name | Value |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | Base64 of the `.p12` signing certificate: `base64 -i cert.p12` |
| `P12_PASSWORD` | Password of the `.p12` |
| `KEYCHAIN_PASSWORD` | Any temporary password for the runner keychain |
| `APP_PROVISION_PROFILE_BASE64` | Base64 of the app profile (`com.tikflow.vpn`) |
| `TUNNEL_PROVISION_PROFILE_BASE64` | Base64 of the extension profile (`com.tikflow.vpn.TikFlowTunnel`) |
| `TEAM_ID` | Apple Developer Team ID |

## Required Repository Variables (Settings → Secrets and variables → Actions → Variables)
| Name | Value |
|---|---|
| `APP_PROFILE_NAME` | Provisioning profile name for the app target |
| `TUNNEL_PROFILE_NAME` | Provisioning profile name for the tunnel extension target |
| `SIGNING_IDENTITY` | Optional, defaults to `iPhone Developer`; use `iPhone Distribution` for distribution certs |
| `EXPORT_METHOD` | Optional, defaults to `development`; use `ad-hoc` or `app-store` as appropriate |
| `ENABLE_SIGNED_BUILD` | Set to `true` to enable the signed IPA job; leave unset while fixing compile errors |

## Output
On success the IPA is attached to the workflow run as artifact `TikFlow-IPA`.

## To build after pushing
1. Add the secrets and variables above.
2. Actions → iOS Build → Run workflow (or push to `main`).
3. Download `TikFlow-IPA` from the successful run.
4. Install on iPhone 11 via Apple Configurator / Xcode Devices (development profile must include the device UDID).

## Why credentials are still needed
A successful build does not prove the VPN works. Authenticated login and a real VLESS handshake still require a friend account on `vn-hn.cldcode.host:23952`, plus on-device traffic tests described in `docs/BUILD.md`.
