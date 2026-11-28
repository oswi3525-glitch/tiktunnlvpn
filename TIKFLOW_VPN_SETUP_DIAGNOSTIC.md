# TIKFLOW_VPN_SETUP_DIAGNOSTIC.md

Ngày: 2026-11-28

## 1. Bằng chứng từ artifact thực tế

Đã tải IPA `v32` từ GitHub Release và mở nội dung:

```
Payload/TikFlow.app/Info.plist
  CFBundleIdentifier = com.tikflow.vpn
  CFBundlePackageType = APPL
  UIRequiredDeviceCapabilities = [arm64]

Payload/TikFlow.app/PlugIns/TikFlowTunnel.appex/Info.plist
  CFBundleIdentifier = com.tikflow.vpn.TikFlowTunnel
  CFBundlePackageType = XPC!
  NSExtensionPointIdentifier = com.apple.networkextension.packet-tunnel
  NSExtensionPrincipalClass = PacketTunnelProvider

Artifacts tìm thấy trong IPA: (không có)
  embedded.mobileprovision — KHÔNG CÓ
  *.xcent / entitlements — KHÔNG CÓ
  CodeResources — KHÔNG CÓ
```

Binary extension chứa symbol Swift `_TtC13TikFlowTunnel20PacketTunnelProvider`, tức class đúng là `TikFlowTunnel.PacketTunnelProvider`.

## 2. Nguyên nhân gốc (có bằng chứng)

| # | Nguyên nhân | Bằng chứng | Tác động |
|---|---|---|---|
| R1 | IPA release do CI tạo ra **unsigned** (`CODE_SIGNING_ALLOWED=NO`) | Không có `embedded.mobileprovision`, không có entitlements, không có `CodeResources` | iOS không có entitlement `packet-tunnel-provider` để cho phép app thêm cấu hình VPN → `saveToPreferences()` trả lỗi. Nếu người dùng re-sign bằng profile không có entitlement, lỗi vẫn giữ nguyên |
| R2 | `NSExtensionPrincipalClass` không có module prefix | Info.plist = `PacketTunnelProvider`; binary = `TikFlowTunnel.PacketTunnelProvider` | Extension có thể không khởi tạo được principal class; UI báo extension không hợp lệ |
| R3 | Mọi lỗi save đều bị gộp thành "permission denied" | Code cũ map `NEVPNErrorConfigurationReadWriteFailed/Invalid` → `authorizationRequired` | Không phân biệt người dùng từ chối / thiếu entitlement / bundle ID sai |
| R4 | Không có log hệ thống cho từng bước | Code cũ chỉ có `@Published error` | Không xác định được bước fail trên thiết bị |

R1 là nguyên nhân chính của thông báo "permission denied" trong ảnh: **không phải mặc định người dùng từ chối**. R2 là nguyên nhân của dòng "Packet Tunnel Extension: Chưa được nhúng hoặc sai Bundle ID" (Bundle ID đúng nhưng principal class sai).

## 3. Các bước đã sửa

1. `project.yml`: `NSExtensionPrincipalClass: $(PRODUCT_MODULE_NAME).PacketTunnelProvider` → khi build sẽ ra `TikFlowTunnel.PacketTunnelProvider`, khớp symbol trong binary.
2. `VPNManager.checkEnvironment()`: kiểm tra extension embed, đọc Bundle ID thật, đọc `NSExtensionPrincipalClass` và so với module prefix; đọc `embedded.mobileprovision`; kiểm tra chuỗi entitlement `packet-tunnel-provider` và App Group; thử ghi/đọc App Group để xác nhận App Group hoạt động.
3. `VPNManager.installConfiguration()`: chạy kiểm tra môi trường trước khi gọi `saveToPreferences`, xóa cấu hình trùng lặp, lưu → tải lại → xác minh marker/bundle/server/UUID.
4. `VPNManager.fail()`: phân loại lỗi theo `NSError.domain/code` và trạng thái môi trường; ghi diagnostic record.
5. `Shared/VPNDiagnostics.swift`: lưu tối đa 40 bản ghi trong App Group, sanitize token/UUID, không lưu password/API key/private key.
6. `VPNSetupView`: thay "permission denied" chung bằng thông báo cụ thể, thêm nút Retry Setup / Check Again / Open Settings / View Diagnostic Details.

## 4. Bản ghi diagnostic được ghi khi nào

| Step (`record.step`) | Ý nghĩa |
|---|---|
| `check_extension` | Đã đọc appex; có embed không, Bundle ID gì, principal class đúng không |
| `check_entitlements_and_signing` | Có embedded profile không; chuỗi entitlement có không; App Group ghi/đọc được không |
| `before_save_to_preferences` | Trạng thái ngay trước khi iOS được yêu cầu thêm VPN |
| `save_to_preferences_success` | iOS chấp nhận lưu (kèm domain/code nếu lỗi) |
| `load_from_preferences_success` | Đọc lại preferences thành công |
| `verify_installation_success` | Cấu hình thuộc TikFlow, marker/server/UUID khớp |
| `removed_duplicate_configurations` | Số config trùng bị dọn |
| `load_all_from_preferences` | Số config TikFlow tìm thấy |
| `start_vpn_tunnel_success` / `stop_vpn_tunnel` | Kết quả lifecycle |

Mỗi bản ghi chứa: timestamp, iOS version, app version, App Bundle ID, Extension Bundle ID, cờ embed/principal/entitlement/signing, setup state, connection state, `error.domain`, `error.code`, detail đã sanitize.

## 5. Cách đọc lỗi trên thiết bị

| `error.domain` / `code` | Diễn giải |
|---|---|
| `NEVPNErrorDomain / 5` | iOS từ chối ghi preferences. Nếu `signingValid = false` → IPA chưa ký đúng; nếu `entitlementValid = false` → thiếu entitlement; nếu cả hai true → có thể người dùng từ chối hoặc MDM chặn |
| `NEVPNErrorDomain / 1` | Cấu hình VPN không hợp lệ (protocol/providerConfiguration sai) |
| `NEVPNErrorDomain / 4` | Cấu hình stale, cần load lại |
| Không có domain, `extensionEmbedded = false` | Extension không được embed hoặc bị tool signing loại bỏ |
| `principalClassValid = false` | Principal class sai module (lỗi R2) |
| `entitlementValid = false` | Profile không có `packet-tunnel-provider` hoặc App Group |
| `signingValid = false` | Không có `embedded.mobileprovision` — build unsigned |

## 6. Giới hạn

- Đã kiểm chứng IPA mới `v35`: `NSExtensionPrincipalClass = TikFlowTunnel.PacketTunnelProvider`, Bundle ID extension đúng.
- IPA v35 vẫn **unsigned** (không có `embedded.mobileprovision`) nên trên thiết bị `signingValid = false`, `entitlementValid = false` — đây là kết quả kỳ vọng của CI build, không phải lỗi source.
- Không có iPhone và không có Apple Developer credentials → chưa thu thập được diagnostic record thật từ thiết bị đã ký.
- Kiểm tra entitlement bằng cách đọc chuỗi trong `embedded.mobileprovision` là phương pháp chẩn đoán thực tế, không thay thế việc kiểm tra entitlements trong Apple Developer Account và `codesign -d --entitlements`.
- Không thể tự cấp entitlement hay tự ký IPA trong môi trường này.
