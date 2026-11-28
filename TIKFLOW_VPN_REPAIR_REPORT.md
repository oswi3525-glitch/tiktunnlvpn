# TIKFLOW_VPN_REPAIR_REPORT.md

Ngày: 2026-11-28
Checkpoint trước sửa: tag `pre-vpn-repair` tại `c3d17ae`.
Phạm vi: TikFlow app + TikFlowTunnel. Không đụng repository tham chiếu, không đụng TikTunnel, không đổi API contract.

## 1. Nguyên nhân gốc

| ID | Nguyên nhân | Bằng chứng | Đã sửa? |
|---|---|---|---|
| R1 | IPA release `v32` **unsigned** — không có `embedded.mobileprovision`, entitlements, `CodeResources` | Giải nén IPA thực tế, liệt kê artifact | Không thể sửa bằng source; cần ký bằng profile có entitlement. Đã thêm diagnostic chặn và báo đúng |
| R2 | `NSExtensionPrincipalClass = PacketTunnelProvider` thiếu module prefix, trong khi binary có symbol `TikFlowTunnel.PacketTunnelProvider` | Info.plist trong IPA + `strings` trên Mach-O | **Đã sửa**: `$(PRODUCT_MODULE_NAME).PacketTunnelProvider` |
| R3 | Mọi lỗi save đều bị gộp thành "permission denied"/"authorizationRequired" | Code `VPNManager` trước sửa | **Đã sửa**: phân loại theo domain/code + trạng thái môi trường |
| R4 | Không có diagnostic log theo từng bước | Không có record nào trước sửa | **Đã sửa**: `VPNDiagnostics` lưu 40 record gần nhất |
| R5 | Có thể tồn tại nhiều VPN config trùng | `loadAllFromPreferences` chỉ lấy `.first` | **Đã sửa**: dọn bản trùng trước khi lưu/xác minh |
| R6 | State machine thiếu các trạng thái extension/entitlement/signing | Chỉ có 13 state | **Đã sửa**: 18 state thống nhất, tách setup/connect |

Kết luận: ảnh lỗi ("Lưu cấu hình thất bại", "Không được cấp hoặc lưu thất bại", "Chưa được nhúng hoặc sai Bundle ID", "permission denied") **không phải đơn giản là người dùng từ chối**. R1+R2 là nguyên nhân có bằng chứng trực tiếp từ artifact.

## 2. File đã chỉnh sửa

| File | Thay đổi |
|---|---|
| `project.yml` | `NSExtensionPrincipalClass: $(PRODUCT_MODULE_NAME).PacketTunnelProvider`; test target thêm `VPNDiagnostics.swift`, `VPNUnifiedState.swift` |
| `Shared/VPNDiagnostics.swift` (mới) | Record chẩn đoán, sanitize secret, lưu App Group tối đa 40 bản ghi |
| `TikFlow/VPN/VPNUnifiedState.swift` (mới) | 18 trạng thái, map từ setup state + connection phase |
| `TikFlow/VPN/VPNSetupState.swift` | Thêm checking/verifying/extensionMissing/signingInvalid/entitlementMissing/permissionDenied |
| `TikFlow/VPN/VPNManager.swift` | checkEnvironment, classify error, duplicate cleanup, diagnostics record, verify sau save/load |
| `TikFlow/UI/VPNSetupView.swift` | Hiện Extension/Entitlement/Signing/Permission/Config/Connection, nút Retry/Check Again/Open Settings/View Diagnostic Details, ẩn Add khi đã ready |
| `Tests/TikFlowTests.swift` | Test unified state tách setup failure khỏi `phase = .connected` |
| `TIKFLOW_VPN_SETUP_DIAGNOSTIC.md` (mới) | Bằng chứng IPA, bảng phân loại lỗi, ý nghĩa record |
| `TIKFLOW_VPN_REPAIR_REPORT.md` (mới) | Báo cáo này |

## 3. Các lỗi đã khắc phục

1. Principal class extension sai module → sửa trong project.yml; build lại sẽ ra Info.plist đúng.
2. Không phân biệt lỗi entitlement/signing/user denial → 6 nhóm lỗi riêng với `NSError.domain/code`.
3. Không có bằng chứng lỗi trên thiết bị → diagnostic record có timestamp/version/bundle id/flags/domain/code.
4. Cấu hình trùng lặp → dọn trong `checkConfiguration` và `installConfiguration`.
5. UI hiển thị "permission denied" chung → thay bằng thông báo cụ thể; dashboard chỉ báo connected khi iOS + core cùng xác nhận.
6. Nút Add lặp khi đã có config → ẩn khi `setupState.isReady`.

## 4. Bundle ID trước và sau

| Thành phần | Trước | Sau |
|---|---|---|
| Main app | `com.tikflow.vpn` | không đổi |
| Extension | `com.tikflow.vpn.TikFlowTunnel` | không đổi |
| `providerBundleIdentifier` | `com.tikflow.vpn.TikFlowTunnel` | không đổi, lấy từ `TikFlowConstants.tunnelBundleID` (nguồn duy nhất) |
| App Group | `group.com.tikflow.vpn` | không đổi |
| Principal class | `PacketTunnelProvider` | `$(PRODUCT_MODULE_NAME).PacketTunnelProvider` → `TikFlowTunnel.PacketTunnelProvider` |

Không hardcode Bundle ID mới; tất cả module dùng `TikFlowConstants`.

## 5. Entitlement & signing validation

| Hạng mục | Trạng thái |
|---|---|
| `com.apple.developer.networking.networkextension = packet-tunnel-provider` (app) | Khai báo trong `project.yml`; **không có trong IPA unsigned** |
| Cùng entitlement (extension) | Khai báo trong `project.yml`; **không có trong IPA unsigned** |
| App Group | Khai báo cả 2 target; runtime kiểm tra ghi/đọc thử |
| Team/Profile | `Config/App.xcconfig` và `Config/Tunnel.xcconfig` dùng biến `TEAM_ID`, `SIGNING_IDENTITY`, `TIKFLOW_PROFILE_NAME`, `TIKTUNNEL_PROFILE_NAME` — CI build với `CODE_SIGNING_ALLOWED=NO` nên không cung cấp giá trị |
| Cần làm trong Apple Developer | Tạo App ID có Network Extension (Packet Tunnel) + App Group; tạo provisioning profile Development/Distribution có entitlement đó cho cả app và extension; dùng profile này khi export IPA |

Không thể verify entitlements thực tế của binary đã ký trong môi trường này (không có `codesign`, không có profile, không có thiết bị). Đã kiểm tra bằng cách giải nén IPA: không có artifact signing nào.

## 6. Trạng thái Packet Tunnel Extension

- Target tồn tại trong `project.yml`, loại `app-extension`, platform iOS, dependency embed/codeSign từ app target.
- IPA `v32` có `Payload/TikFlow.app/PlugIns/TikFlowTunnel.appex/TikFlowTunnel` và Info.plist đúng Bundle ID/point identifier.
- Trước sửa: principal class không module-qualified → có thể không khởi tạo.
- Sau sửa: runtime app đọc `NSExtensionPrincipalClass` từ appex thực tế và so với `TikFlowTunnel.PacketTunnelProvider`; nếu sai → `EXTENSION_MISSING` kèm chi tiết.

## 7. Kết quả build

Vòng lặp AUDIT → FIX → BUILD → LOG → FIX → REBUILD đã chạy đủ:

| Run | Kết quả | Nguyên nhân / sửa |
|---|---|---|
| `46127629629` | FAIL | `UIDevice.current.systemVersion` main-actor-isolated trong struct nonisolated → đổi sang `ProcessInfo.processInfo.operatingSystemVersionString` (`f56144d`) |
| `46127751072` | FAIL | Test target thiếu `SharedStore.swift` → thêm vào `project.yml` (`97739cb`) |
| `46127931656` | **PASS** | 4m47s, Xcode 16.4, `macos-15` |

| Bước | Kết quả |
|---|---|
| XcodeGen / Main App / Extension compile | PASS |
| Unit test | **10/10 PASS, 0 failures** |
| Archive unsigned | PASS — release `v35`, asset `TikFlow-unsigned.ipa` |
| Principal class trong IPA mới | **Đã kiểm tra bằng giải nén**: `TikFlowTunnel.PacketTunnelProvider` (đúng module) |
| Bundle ID extension trong IPA mới | `com.tikflow.vpn.TikFlowTunnel` (khớp `providerBundleIdentifier`) |
| Signing artifacts trong IPA mới | Vẫn không có (`embedded.mobileprovision`/entitlements) — đúng vì CI build unsigned |
| Signing trên thiết bị | Chưa — cần Apple Developer profile |

Không có lỗi compile nào còn lại.

## 8. Kết quả kiểm thử

| Hạng mục | Kết quả |
|---|---|
| Static audit (braces, endpoints, secrets) | PASS |
| Giải nén IPA v32 và đọc Info.plist | PASS — tìm ra R1/R2 |
| Unit tests | Chưa có kết quả lần này (CI sẽ chạy sau push) |
| API authenticated test | Không chạy (không có credential thật) |
| Thiết bị thật | Không có |

## 9. Các bước đã xác minh trên thiết bị thật

**Không có bước nào.** Môi trường là Linux, không có Xcode/simulator/iPhone/profile. Mọi kết quả build trước đó đều từ GitHub Actions; build thành công ≠ cài được VPN ≠ tunnel chạy.

## 10. Vấn đề còn tồn tại

1. IPA vẫn unsigned từ CI; cần re-sign bằng profile có `packet-tunnel-provider` trước khi cài.
2. Chưa verify iOS hiển thị hộp thoại thêm VPN, chưa verify config lưu thành công, chưa verify tunnel/traffic.
3. Endpoint public `vn-hn.cldcode.host:23952` dùng DB khác (theo repo tham chiếu) → UUID có thể không tồn tại → handshake thất bại ngay cả khi setup đúng.
4. ICMP không qua tunnel; userspace TCP thiếu window scaling/SACK/reassembly/PMTUD.
5. Kiểm tra entitlement runtime bằng chuỗi trong profile là heuristic; cần đối chiếu bằng `codesign -d --entitlements` trên macOS.

## 11. Hướng xử lý khi có Apple Developer Account / signing

1. Trong Apple Developer: Identifiers → App ID với App Groups + Network Extension (Packet Tunnel Provider) entitlement; tạo 2 profile (app + extension) hoặc profile đúng bundle ID.
2. Đặt `TEAM_ID`, `SIGNING_IDENTITY`, `TIKFLOW_PROFILE_NAME`, `TIKTUNNEL_PROFILE_NAME` trong xcconfig/CI secrets.
3. Trên macOS:
   ```
   xcodegen generate --spec project.yml
   xcodebuild -project TikFlow.xcodeproj -scheme TikFlow -configuration Release \
     -destination generic/platform=iOS -archivePath build/TikFlow.xcarchive clean archive
   xcodebuild -exportArchive -archivePath build/TikFlow.xcarchive -exportPath build \
     -exportOptionsPlist exportOptions.plist
   codesign -d --entitlements :- build/TikFlow.app
   codesign -d --entitlements :- build/TikFlow.app/PlugIns/TikFlowTunnel.appex
   plutil -p build/TikFlow.app/PlugIns/TikFlowTunnel.appex/Info.plist
   ```
4. Cài trên iPhone bằng profile development kèm device UDID; mở app → VPN Setup → View Diagnostic Details sau mỗi lần thử.
5. Nếu `signingValid = false` hoặc `entitlementValid = false` trong diagnostic → dùng IPA/profile mới, không sửa UI.
6. Nếu `error.domain = NEVPNErrorDomain, code = 5` mà flags đều true → kiểm tra MDM/Screen Time hoặc policy thiết bị hoặc người dùng từ chối; không tự retry vô hạn.

## 12. Bảy cấp độ nghiệm thu (phân biệt rõ)

| Cấp độ | Trạng thái |
|---|---|
| Source compiled | **PASS** (run `46127931656`) |
| App built | **PASS** |
| Extension embedded | **PASS** — IPA v35 có appex, principal class đã đúng module, Bundle ID khớp |
| IPA archived/exported | **Unsigned** archive/IPA v35; signed export chưa có |
| VPN configuration installed | **Chưa** — cần thiết bị |
| VPN tunnel connected | **Chưa** |
| Traffic routed through VPN | **Chưa** |
