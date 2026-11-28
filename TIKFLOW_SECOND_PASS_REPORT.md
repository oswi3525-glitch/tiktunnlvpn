# TIKFLOW_SECOND_PASS_REPORT.md

Ngày: 2026-11-28
Phạm vi: TikFlow app + TikFlowTunnel. Không sửa repository tham chiếu, không sửa TikTunnel, không đổi API contract. `APP_API.md` của repository tham chiếu được tải lại và **không thay đổi** so với lần audit trước.

## 1. Tổng quan

| Hạng mục | Số lượng |
|---|---|
| Lỗi/gap phát hiện trong lần 2 | 15 |
| Đã sửa trong source | 15 |
| Đã build & unit test qua CI | **PASS** (run `46126250732`, 9/9 test) |
| Kiểm chứng trên iPhone | chưa — không có thiết bị/signing |

Nguyên tắc áp dụng: không ép UI báo Connected, không tạo entitlement, không dùng dữ liệu giả, không xóa extension hay tính năng cũ.

## 2. Lỗi phát hiện, nguyên nhân và cách sửa

| ID | Vấn đề | Nguyên nhân gốc | Cách khắc phục | File |
|---|---|---|---|---|
| S1 | Trạng thái "cài đặt VPN" và "kết nối VPN" gộp chung | Chỉ có `TunnelPhase` | Thêm `VPNSetupState` với đúng 10 trạng thái, tách hẳn khỏi `TunnelPhase` | `TikFlow/VPN/VPNSetupState.swift` |
| S2 | Không có màn hình hướng dẫn cấp quyền | Sau login vào thẳng Dashboard, người dùng không biết cần thêm VPN | Thêm `VPNSetupView`; RootView chặn Dashboard khi chưa ready | `TikFlow/UI/VPNSetupView.swift`, `RootView.swift` |
| S3 | Không xác minh cấu hình sau khi lưu thuộc TikFlow | Chỉ kiểm tra `saveToPreferences` không throw | Sau save+load, load lại từ preferences, kiểm tra providerBundleIdentifier, marker, serverAddress, UUID, isEnabled | `VPNManager.verifyInstallation` |
| S4 | Không kiểm tra extension được embed | Giả định archive luôn có appex | Đọc `Bundle.main.builtInPlugInsURL/TikFlowTunnel.appex`, so sánh CFBundleIdentifier thực tế | `VPNManager.inspectEmbeddedExtension` |
| S5 | Không phân biệt "từ chối quyền" và "lưu lỗi khác" | Mọi lỗi save đều `saveFailed` | Map `NEVPNError.configurationReadWriteFailed/Invalid/Stale` → `authorizationRequired`; state tương ứng | `VPNManager` |
| S6 | Có thể gọi `startVPNTunnel` khi chưa lưu xong | `connect()` tạo manager rồi start ngay | `connect()` gọi `installConfiguration` nếu chưa ready; chỉ start sau verify | `VPNManager.connect` |
| S7 | Migration config cũ có thể tạo bản trùng | `installConfiguration` luôn tạo manager mới | Tái dùng manager hiện có; marker `tikflow.installed` phân biệt config của app | `VPNManager`, `Shared/TunnelModels.swift` |
| S8 | Core probe có thể treo vô hạn nếu server không trả lời | `readRaw` không có timeout | `OnceFlag` + timeout 8s quanh `validateCore`, trả lỗi thay vì treo | `PacketTunnelProvider.swift` |
| S9 | Không bằng chứng extension còn sống | Chỉ đọc file metrics trong App Group | Thêm lệnh `ping` trong `handleAppMessage`; `VPNManager.probeProvider()` lưu `providerAlive` | `PacketTunnelProvider.swift`, `VPNManager.swift` |
| S10 | Dashboard báo Connected khi iOS connected nhưng core chưa sẵn sàng | Chỉ dùng `NEVPNStatus` | `displayPhase` = connecting khi `coreReady == false`; chỉ hiện duration khi core thật | `DashboardView.swift` |
| S11 | Không có màn hình Server riêng | Thông tin nằm rời trong Dashboard | Thêm `ServerView` dùng số liệu `/api/vpn/status`, `/api/vpn/metrics` thật, mở từ toolbar | `TikFlow/UI/ServerView.swift` |
| S12 | Reconnect có thể tạo nhiều PacketProcessor | Không có cờ chặn restart trùng | `isRestarting` + cancel task cũ + defer dọn | `PacketTunnelProvider.swift` |
| S13 | Lỗi core cũ tồn tại sau lần connect mới | `startTunnel` không xóa `lastError` | `metrics.set(error: nil)` lúc bắt đầu | `PacketTunnelProvider.swift` |
| S14 | Observer config có thể ghi đè state trong lúc install | `load()` chạy khi đang save | `isInstalling` guard trong `checkConfiguration`/`load` path | `VPNManager.swift` |
| S15 | Không có test cho state machine cài đặt | Chỉ test VLESS/IP/compression | Thêm test tách biệt `VPNSetupState` và marker | `Tests/TikFlowTests.swift`, `project.yml` |

Ngoài ra đã rà soát lại và **không tìm thấy** lỗi mới trong: login/refresh/logout, `/api/vpn/config|status|metrics`, VLESS URI parsing, IP checksum, Keychain, pinning store, app lock, chủ đề sáng/tối. Các luồng đó giữ nguyên từ lần 1.

## 3. Quy trình cài đặt/cấp quyền VPN đã triển khai

1. Sau login, `RootView` kiểm tra `vpn.setupState`; nếu chưa ready → `VPNSetupView`.
2. `VPNSetupView.task` gọi `AppState.prepareSetup()`: `checkConfiguration()` → nếu chưa có, tải config thật từ `/api/vpn/config`.
3. Màn hình hiển thị: trạng thái cấu hình, trạng thái quyền, trạng thái Packet Tunnel Extension (kiểm tra bundle ID thật), 5 bước hướng dẫn, lỗi nếu có.
4. Nhấn **Add VPN Configuration** → `installConfiguration`:
   - `.requestingPermission` → tạo/cập nhật `NETunnelProviderManager` + `NETunnelProviderProtocol` (bundle ID extension đúng, marker, providerConfiguration đầy đủ, `includeAllNetworks`, `excludeLocalNetworks`, `enforceRoutes`).
   - `.savingConfiguration` → `saveToPreferences()` → `loadFromPreferences()`.
   - Load lại từ hệ thống và xác minh danh tính + nội dung → `.vpnReady`.
   - Lỗi quyền → `.authorizationRequired`; lỗi khác → `.configurationFailed`; cả hai đều kèm nút Open Settings / Check Again.
5. Chỉ khi `.vpnReady`, RootView chuyển sang Dashboard; nút Connect mới gọi `startVPNTunnel()`.
6. `NEVPNConfigurationChange` được lắng nghe: nếu người dùng xóa config trong Settings, app quay lại màn hình setup.

Lưu ý iOS: `NETunnelProviderManager.saveToPreferences()` là API chính thức duy nhất để thêm cấu hình; iOS tự hiển thị hộp thoại xác nhận khi cần. App **không** giả lập bước xác nhận và **không** tự nhận đã cấp quyền. Không dùng deep link giả định tới trang VPN của Settings; hướng dẫn thủ công `Settings → General → VPN & Device Management → VPN` được hiển thị, nút Open Settings chỉ dùng `UIApplication.openSettingsURLString` (đường dẫn do Apple hỗ trợ).

## 4. Kiểm tra API (đối chiếu `APP_API.md`)

| Endpoint | Trạng thái |
|---|---|
| `POST /api/tikfl/login` | Giữ nguyên, fallback `/api/auth/login` |
| `POST /api/auth/refresh` | Dedupe, xử lý token dùng 1 lần |
| `POST /api/auth/logout` | Revoke token, clear Keychain |
| `GET /api/vpn/config` | Nguồn cấu hình chính; `uri` là truth; `config` fallback |
| `GET /api/vpn/status` | Poll 5 tick; dùng trong `ServerView`/Dashboard |
| `GET /api/vpn/metrics` | Poll 10 tick; số liệu server-observed thật |
| `/api/friend/*`, `/api/net/ping` | Giữ nguyên |

Không có endpoint giả, không đổi method/body/schema/header. Không có crash path mới: mọi decode đều optional/guard, lỗi đi qua `APIError` và generation guard.

## 5. Kiểm tra Packet Tunnel / core

- Cấu hình truyền qua `providerConfiguration` đã có marker và đầy đủ `uuid/address/port/network/security/mtu`; extension parse qua `TunnelConfiguration.from` (bỏ qua key lạ).
- `startTunnel` xóa lỗi cũ, set `preparing`, xác thực VLESS handshake có timeout 8s, rồi mới `setTunnelNetworkSettings` và `completionHandler(nil)`.
- Chỉ một `PacketProcessor` tồn tại tại một thời điểm (`isRestarting` guard, dọn trong `stopTunnel`).
- `stopTunnel` hủy processor, path monitor, watchdog, restart task; reset phase/lastError/marker trạng thái.
- `handleAppMessage` hỗ trợ `metrics` và `ping`; app có thể hỏi extension còn sống.
- Không có hai engine cùng điều khiển tunnel; không thêm V2Ray/Xray dependency (repo tham chiếu là Fastify+sing-box, không có artifact iOS và không có LICENSE).

## 6. Checklist chức năng (trạng thái code)

| Chức năng | Trạng thái |
|---|---|
| Đăng nhập / đăng xuất / refresh | Code có sẵn, không đổi lần này |
| Kiểm tra cấu hình VPN | Đã có (`checkConfiguration`) |
| Thêm cấu hình VPN vào iPhone | Đã có luồng + verify; chưa chạy trên thiết bị |
| Xử lý xác nhận cấp quyền | Có state + UI hướng dẫn; iOS tự hiển thị dialog |
| Lưu cấu hình / tải lại / xác minh | Có (`saveToPreferences`, `loadFromPreferences`, verify) |
| Kết nối / ngắt | Có; connect bị chặn tới khi ready |
| Khởi động lại app / khôi phục trạng thái | `checkConfiguration` chạy khi app active/init |
| Mất mạng / reconnect | Path monitor + watchdog + isRestarting guard |
| Ping / tốc độ / data usage / duration | Có, nguồn thật (`/api/net/ping`, App Group counters, API metrics) |
| Hiển thị lỗi server/config/quyền | Có trên Setup, Dashboard, Server |
| Background/foreground không crash | `MetricsManager.stop/start` theo scenePhase |

## 7. Kết quả build và test

Cập nhật sau khi push (xem mục 7 sau khi push).

## 8. Sáu kết quả phải phân biệt

| # | Kết quả | Trạng thái hiện tại |
|---|---|---|
| 1 | App build thành công | **PASS** (CI run `46126250732`) |
| 2 | Extension build thành công | **PASS** (archive chứa TikFlowTunnel, embed/codeSign khai báo trong `project.yml`) |
| 3 | IPA ký thành công | **Không** — release `v32` là IPA unsigned; cần profile `packet-tunnel-provider` |
| 4 | VPN configuration thêm thành công trên iPhone | **Chưa kiểm chứng** — cần thiết bị, code đã sẵn sàng |
| 5 | VPN tunnel kết nối thành công | **Chưa kiểm chứng** |
| 6 | Traffic thật đi qua VPN | **Chưa kiểm chứng**; blocker UUID/DBpublic từ repo tham chiếu vẫn còn |

## 9. Lỗi còn tồn tại / giới hạn

1. Không có iPhone + provisioning profile có entitlement → không verify dialog cấp quyền, không verify tunnel.
2. Endpoint public `vn-hn.cldcode.host:23952` dùng DB khác → UUID không tồn tại → handshake thật có thể thất bại (nguồn: `CONNECTIVITY_AUDIT.md` repo tham chiếu).
3. API/VLESS public dùng plaintext HTTP/TCP; không có TLS để verify (không tắt verification).
4. ICMP không đi qua tunnel; ping nội bộ tunnel không có reply.
5. Userspace TCP thiếu window scaling/SACK/reassembly/PMTUD.
6. Không đo được CPU/RAM/packet loss của extension; không hiển thị số giả.

## 10. Các bước cần làm trên iPhone (khi có signing)

1. Cài IPA đã ký bằng profile chứa `com.apple.developer.networking.networkextension = packet-tunnel-provider` và App Group `group.com.tikflow.vpn`.
2. Đăng nhập bằng tài khoản friend thật.
3. Tại VPN Setup, nhấn Add VPN Configuration → xác nhận hộp thoại iOS nếu hiện.
4. Kiểm tra `Settings → General → VPN & Device Management → VPN` có "TikFlow VPN"; nếu không thấy, nhấn Check Again/Open Settings.
5. Quay lại app, xác minh hiển thị "VPN sẵn sàng", nhấn Connect.
6. Xác minh trạng thái iOS = Connected **và** Core phản hồi = Có; thử `https://www.apple.com`, `dnsleaktest.com`, IPv4/IPv6.
7. Đối chiếu byte trên Dashboard với `/api/vpn/metrics` (server-observed) và dùng Instruments để đo CPU/RAM/energy.
8. Restart app, disconnect/reconnect, chuyển Wi-Fi ↔ cellular, airplane mode; kiểm tra không có tunnel trùng.
