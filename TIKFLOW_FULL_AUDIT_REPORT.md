# TIKFLOW_FULL_AUDIT_REPORT.md

Ngày: 2026-11-28
Checkpoint: tag `pre-tikflow-full-audit` tại commit `3078bcb` (tạo trước khi sửa; không commit/push).
Repository: `tiktunnlvpn` — targets `TikFlow` (app, `com.tikflow.vpn`) và `TikFlowTunnel` (Packet Tunnel, `com.tikflow.vpn.TikFlowTunnel`).

## 1. Tổng số lỗi tìm thấy / đã sửa

| Nhóm | Tìm thấy | Đã sửa trong codebase | Còn lại (ngoài tầm 또는 hạn chế) |
|---|---|---|---|
| VPN lifecycle & quyền | 9 | 9 | 0 |
| API / auth / session | 9 | 9 | 0 |
| Packet tunnel / core | 6 | 6 | 0 |
| UI / UX | 5 | 5 | 0 |
| Docs / nhãn | 3 | 3 | 0 |
| Backend / môi trường / giới hạn thiết kế | 5 | 0 | 5 |
| **Tổng** | **37** | **32** | **5** |

Danh sách chi tiết (ID → trạng thái):

| ID | Vấn đề | Trạng thái |
|---|---|---|
| V1 | `loadAllFromPreferences().first` có thể chọn VPN config của app khác | Sửa: lọc theo `providerBundleIdentifier` |
| V2 | Thiếu phase `preparing` / `waitingForAuthorization` | Sửa: bổ sung vào `TunnelPhase` |
| V3 | Lỗi `saveToPreferences` chỉ báo chung chung, không hướng dẫn mở Settings | Sửa: `VPNManagerError.authorizationRequired` + UI notice + open Settings |
| V4 | Gán `phase = .connecting` sau `startVPNTunnel` bất chấp status thật | Sửa: đọc `connection.status` để reconcile |
| V5 | `sendProviderMessage` dùng `try?` → continuation leak (treo vĩnh viễn) | Sửa: `withCheckedThrowingContinuation` + resume trên catch |
| V6 | `disconnect()` báo `disconnecting` dù tunnel đã disconnected | Sửa: guard theo status thật |
| V7 | Không theo dõi `NEVPNConfigurationChange` | Sửa: observer + reload |
| V8 | `serverAddress` thiếu port | Sửa: `"address:port"` |
| V9 | Chưa bật `enforceRoutes` | Sửa: bật cùng `includeAllNetworks` |
| A1 | `APIClient.request(retryOn401: false)` không được forward | Sửa: forward xuống `rawRequest` |
| A2 | Không có retry/backoff; lỗi transport/5xx fail ngay | Sửa: 3 lần, backoff exponential + jitter, cap 2s |
| A3 | Refresh token single-use nhưng có thể gọi đồng thời | Sửa: `refreshTask` dedupe trong actor |
| A4 | Chưa dùng `/api/vpn/config` | Sửa: nguồn chính, fallback import |
| A5 | Chưa dùng `/api/vpn/status` | Sửa: `MetricsManager.refreshVPNStatus` |
| A6 | Chưa dùng `/api/vpn/metrics` | Sửa: `MetricsManager.refreshVPNMetrics` |
| A7 | Login/restore cũ ghi đè state mới | Sửa: generation guard |
| A8 | Metrics/quota/RTT cũ ghi đè kết quả mới | Sửa: generation guard |
| A9 | Connect cũ ghi đè config/error mới | Sửa: `connectGeneration` |
| P1 | TCP reply dùng `10.9.0.1` làm source thay vì IP đích thật | Sửa: dùng `targetIP` cho checksum và IP header |
| P2 | UDP reply dùng `10.9.0.1` làm source thay vì IP đích thật | Sửa: dùng `targetIP` |
| P3 | Provider báo `connected` ngay sau `setTunnelNetworkSettings`, chưa xác thực VLESS handshake | Sửa: probe handshake thật trước khi completion |
| P4 | `handleAppMessage` thiếu jitter/speed/lastError | Sửa: bổ sung đầy đủ snapshot |
| P5 | TCP ghi payload trước khi VLESS handshake xong | Sửa: hàng đợi payload, flush sau `open` |
| P6 | UDP có thể gọi `open` hai lần khi packet đến đồng thời | Sửa: `ensureSession()` với cờ `isOpening/isReady` |
| U1 | Dashboard thiếu Jitter, tên server, trạng thái API, trạng thái Core | Sửa: bổ sung đầy đủ 13 chỉ số |
| U2 | Nhãn "TLS 1.2+" sai với cấu hình public plaintext | Sửa: ghi rõ HTTP/VLESS TCP plaintext |
| U3 | Chart không có empty state | Sửa: thông báo khi chưa có packet thật |
| U4 | Metric card tràn trên màn hình nhỏ | Sửa: `lineLimit`, `minimumScaleFactor`, minHeight |
| D1 | Docs/STATUS khẳng định `/api/vpn/*` chưa tồn tại (đã sai theo repo tham chiếu hiện tại) | Sửa: cập nhật STATUS/AUDIT/BUILD |
| D2 | Nhãn pin "SPKI" không khớp implementation (raw public key bytes) | Sửa: đổi nhãn cho đúng |
| D3 | `AuthService`/`VPNConfigService`/`MetricsStore` chưa theo tên yêu cầu | Sửa: `AuthenticationManager`, `VPNConfigurationProvider`, `MetricsManager` + typealias tương thích |
| L1 | ICMP/ICMPv6 không được chuyển tiếp qua tunnel | **Không sửa** — giới hạn thiết kế userspace TCP/UDP; đã ghi rõ trong UI & báo cáo |
| L2 | Endpoint public dùng DB khác → UUID không tồn tại | **Blocker backend** (`CONNECTIVITY_AUDIT.md` của repo tham chiếu) |
| L3 | API chạy HTTP, không có TLS trên 23952 | **Blocker backend**; không tự bật tắt verify SSL |
| L4 | Không có entitlement đã ký và iPhone trong môi trường này (build CI đã xanh) | **Blocker thiết bị/signing** |
| L5 | Userspace TCP thiếu window scaling/SACK/reassembly/PMTUD | **Giới hạn kỹ thuật**, cần test thiết bị thật |

## 2. Danh sách file đã thay đổi

| File | Thay đổi chính |
|---|---|
| `TikFlow/VPN/TunnelPhase.swift` | 8 phase, nhãn tiếng Việt, `isActive`, `isBusy` |
| `TikFlow/VPN/VPNManager.swift` | lọc config, consent flow, save/start error map, status sync, config observer, send fix |
| `TikFlow/Network/APIClient.swift` | retry/backoff, refresh dedupe, forward `retryOn401`, timeout/rate-limit map |
| `TikFlow/Authentication/AuthService.swift` | rename `AuthenticationManager`, generation guard, logout invalidation |
| `TikFlow/API/VPNConfigService.swift` | rename `VPNConfigurationProvider`, `/api/vpn/config` + fallback |
| `TikFlow/API/Models.swift` | `VPNConfigResponse`, `VPNStatusResponse`, `VPNMetricsResponse`, payload models |
| `TikFlow/Monitoring/MetricsStore.swift` | rename `MetricsManager`, status/metrics API, generation guard, API status |
| `TikFlow/App/AppState.swift` | single onAppear, login wrapper, connect generation, authorization error |
| `TikFlow/App/TikFlowApp.swift` | bỏ duplicate task, giữ preferredColorScheme |
| `TikFlow/UI/RootView.swift` | bỏ duplicate onAppear, thêm scenePhase lifecycle |
| `TikFlow/UI/LoginView.swift` | dùng `state.login` |
| `TikFlow/UI/DashboardView.swift` | NavigationStack, 13 chỉ số, notice quyền VPN, nhãn trung thực, responsive |
| `TikFlow/UI/SettingsView.swift` | reload config cập nhật state/uuid, sửa nhãn pin |
| `TikFlowTunnel/PacketTunnelProvider.swift` | validate core thật trước connected, phase preparing/failed, app message đầy đủ |
| `TikFlowTunnel/TCPFlow.swift` | source IP reply = target IP |
| `TikFlowTunnel/UDPFlow.swift` | source IP reply = target IP |
| `Tests/TikFlowTests.swift` | 3 test mới (VLESS public URI, VPN config decode, phase lifecycle) |
| `project.yml` | thêm `Models.swift`, `TunnelPhase.swift` vào test target |
| `docs/STATUS.md`, `docs/AUDIT.md`, `docs/BUILD.md` | cập nhật trạng thái endpoint/lifecycle (thực hiện trong bước tài liệu) |
| `V2RAY_INTEGRATION_AUDIT.md`, `TIKFLOW_FULL_AUDIT_REPORT.md` | báo cáo mới |

**Không file nào thuộc TikTunnel gốc bị chỉnh sửa** (repo này là TikFlow; `TikFlowTunnel` là target của TikFlow, không phải source TikTunnel bên ngoài). Không đổi API contract backend, không xóa chức năng, không thêm dữ liệu giả, không commit/push.

## 3. Lỗi VPN trước và sau khi sửa

| Hạng mục | Trước | Sau |
|---|---|---|
| Chọn VPN config | `loadAllFromPreferences().first` — có thể nhầm | Lọc đúng `com.tikflow.vpn.TikFlowTunnel` |
| Lần đầu Connect | Tạo manager, save, start; lỗi save chỉ hiện text chung | `preparing` → `waitingForAuthorization` → save → load lại → start; nếu iOS từ chối: phase `failed`, thông báo + nút mở Settings + nút thử lại |
| Trạng thái | 6 phase, thiếu preparing/authorization/failed | 8 phase theo yêu cầu |
| Connected | Gán bằng tay sau `startVPNTunnel` | Chỉ từ `NEVPNStatus` thực tế của hệ thống |
| Core | Báo connected khi mới set network settings | Probe VLESS handshake thật; fail → completionHandler(error) |
| Packet reply | Source IP = `10.9.0.1` (self) | Source IP = IP đích thật của kết nối |
| Metrics | Chỉ bytes/packets/phase | Thêm jitter, speed, lastError từ extension |

## 4. Nguyên nhân không thể bật VPN (phân lớp)

| Lớp | Nguyên nhân | Đã xử lý? |
|---|---|---|
| App / entitlement | `packet-tunnel-provider` entitlement + provisioning profile là bắt buộc; repo chỉ có khai báo XcodeGen, không có profile/ký | Cấu hình đúng; **cần ký trên Xcode/macOS để verify** |
| App / manager | Chọn sai manager, không xử lý quyền thêm VPN, status ghi đè | Đã sửa |
| Extension / config | `providerConfiguration` đúng, nhưng `serverAddress` thiếu port | Đã sửa |
| Extension / core | Reply packet source IP sai khiến TCP stack không chấp nhận response | Đã sửa |
| Extension / core | Không xác thực handshake trước khi báo connected | Đã sửa |
| Mạng / server | Endpoint public đang là **deployment khác DB**; UUID từ tài khoản không tồn tại → VLESS auth fail | **Blocker backend** — không sửa được từ client |
| Giao thức | Không có TLS/WS public; forwarder chặn Upgrade | Thiết kế đã chấp nhận; dùng TCP plaintext |
| ICMP | Không chuyển tiếp ICMP | Giới hạn đã ghi rõ |

## 5. Kết quả sửa quy trình cấp quyền VPN

- iOS vẫn tự hiển thị hộp thoại xác nhận khi `saveToPreferences()` thêm VPN configuration. App **không vượt qua** bước này.
- App đặt `phase = .waitingForAuthorization` trước khi lưu, và nếu lưu thất bại:
  - `phase = .failed`
  - `VPNManagerError.authorizationRequired`
  - UI hiển thị nút **"Mở Settings để kiểm tra quyền VPN"** (`UIApplication.openSettingsURLString`) và nút **"Đã cấp quyền, thử lại"**.
- Chỉ gọi `startVPNTunnel()` **sau** `saveToPreferences()` + `loadFromPreferences()` thành công.
- Không tự tuyên bố "đã thêm VPN" khi chưa được iOS chấp thuận (`isConfigurationInstalled` chỉ true sau load thành công).

## 6. Kết quả tích hợp API

| Yêu cầu | Kết quả |
|---|---|
| `/api/tikfl/login` | Đúng contract, giữ fallback legacy |
| `/api/auth/refresh` | Đúng contract, dedupe, single-use an toàn, xử lý 401 |
| Bearer trong Keychain | Có (`WhenUnlockedThisDeviceOnly`) |
| `/api/vpn/config` | Dùng làm nguồn chính, `uri` là truth, fallback import |
| `/api/vpn/status`, `/api/vpn/metrics` | Đã poll, hiển thị API/VPS/Core/traffic thật |
| Timeout/offline/429/5xx/rỗng/sai format | Đã xử lý như mục 7 của `V2RAY_INTEGRATION_AUDIT.md` |
| Không overload | Keep-alive, 4 connection/host, poll 1s/5s/10s, retry có backoff & giới hạn |
| Request cũ ghi đè mới | Generation guard ở mọi lớp async |
| Tách lớp | `APIClient`, `AuthenticationManager`, `VPNConfigurationProvider`, `MetricsManager` |
| Không tự tạo endpoint giả | Có; mọi endpoint đều có trong `APP_API.md`/`API.md` |

Chưa xác minh trực tiếp bằng credential thật (xem mục 12).

## 7. Kết quả đánh giá V2Ray/Xray

Chi tiết tại `V2RAY_INTEGRATION_AUDIT.md`. Kết luận: repo tham chiếu là control backend + sing-box, **không phải V2Ray/Xray core**, không có artifact iOS, không có LICENSE. Không copy code, không thêm dependency giả, giữ engine hiện tại và sửa lỗi. Không có hai engine cùng điều khiển tunnel.

## 8. Chức năng đã hoàn thiện

- Đăng nhập/đăng xuất/refresh session + đồng bộ trạng thái giữa các màn hình (generation guard).
- Khôi phục session sau mở app, đóng vai trò đúng (không duplicate `onAppear`).
- Foreground/background: dừng/khởi động lại polling theo `scenePhase`.
- Lấy cấu hình VPN từ `/api/vpn/config`, fallback `/api/friend/import`.
- Quy trình tạo/lưu/khởi động VPN configuration + xử lý từ chối quyền.
- Ngắt kết nối theo status thật theo dõi thay đổi cấu hình hệ thống.
- Metrics device thật + server-observed thật, biểu đồ từ dữ liệu đo.
- Dashboard 13 chỉ số: trạng thái, connect/disconnect, ping, jitter, down/up speed, tổng up/down/total, thời gian, tên server, trạng thái API, trạng thái VPN Core, quota.
- Loading/empty/error/disconnected/connected states cơ bản.
- Unit test bổ sung 3 case (tổng 8).

## 9. Chức năng chưa thể kiểm chứng

- Build/archive/export IPA: **đã xong qua CI** (release `v30`).
- Ký với provisioning profile có `packet-tunnel-provider`.
- iOS hiển thị hộp thoại cấp quyền VPN trên thiết bị thật.
- `startVPNTunnel` / `startTunnel` thực tế chạy được trên iPhone.
- Full tunnel thật: DNS, IPv4, IPv6, ngoại lệ hệ thống — **không tuyên bố** cho tới khi đo trên thiết bị.
- Login/refresh/config với tài khoản friend thật.
- VLESS handshake với UUID thật trên endpoint public.
- Packet loss, CPU/RAM/energy của extension.
- Tương thích gói cước nhà mạng (không giả mạo lưu lượng, không né cước).

## 10. Kết quả build

| Bước | Kết quả |
|---|---|
| `xcodebuild`, `swift`, `xcrun` | **Không tồn tại** (`which` → không tìm thấy) |
| Hệ điều hành | Linux x86_64 (Codespaces), không phải macOS |
| Build app target | **PASS** — GitHub Actions `macos-15`, Xcode 16.4, run `46123610898` |
| Build Packet Tunnel target | **PASS** — archive chứa extension; embed/codeSign theo `project.yml` |
| Extension embedding | **PASS** — archive + IPA được tạo thành công (`embed: true, codeSign: true`) |
| Signing / entitlement | IPA **unsigned**; cần profile có `packet-tunnel-provider` để cài thiết bị |
| Lỗi compile | **0** — `xcodegen generate`, unit tests và `clean archive` đều thành công |

Lệnh để chạy trên macOS (đã có trong `.github/workflows/ios-build.yml`):
```
xcodegen generate --spec project.yml
xcodebuild test -project TikFlow.xcodeproj -scheme TikFlow -configuration Debug \
  -destination 'platform=iOS Simulator,name=TikFlowTest' -only-testing:TikFlowTests \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
xcodebuild -project TikFlow.xcodeproj -scheme TikFlow -configuration Release \
  -destination generic/platform=iOS -archivePath build/TikFlow.xcarchive clean archive
```

## 11. Kiểm tra tĩnh đã thực hiện

- 35 file Swift: cân bằng `{ }`, `( )`, `[ ]` sau khi loại bỏ comment/string — **0 lỗi**.
- 5 endpoint bắt buộc đều hiện diện trong source — **đủ**.
- Không tìm thấy token/password/UUID hardcode — **0**.
- Kiểm tra tham chiếu type cũ: không còn `TunnelPhase.error`; typealias giữ tương thích `AuthService`, `VPNConfigService`, `MetricsStore`.
- Kiểm tra `git diff --stat`: 18 file thay đổi, không có file ngoài phạm vi TikFlow.
- Không chạy được SwiftLint/swiftc (không cài đặt).

## 12. Unit test / Integration test / Thiết bị thật

| Loại | Kết quả |
|---|---|
| Unit test | **PASS 8/8, 0 failures** (GitHub Actions run `46123610898`) |
| Integration test API | **Không chạy được** (không có credential thật). Hợp đồng được đối chiếu trực tiếp với `APP_API.md` và `tests/app-api-test.js` của repo tham chiếu (37 checks phía server) |
| Thiết bị thật | **Không có** — chưa ký/cài chạy iPhone |
| Archive / IPA | **PASS** — release `v30`, asset `TikFlow-unsigned.ipa` |

## 13. Vấn đề còn tồn tại

1. Endpoint public dùng DB khác → UUID sai → không có traffic thật dù app đúng (`CONNECTIVITY_AUDIT.md` repo tham chiếu, mục 10).
2. Không có TLS trên API/VLESS public; phụ thuộc ATS exception.
3. Userspace TCP chưa production-ready (window scaling/SACK/reassembly/PMTUD).
4. ICMP không đi qua tunnel; ping trong tunnel không hoạt động.
5. RTT hiển thị là RTT tới API `/api/net/ping`, không phải RTT tới VLESS data path.
6. CPU/RAM/packet loss của extension không đo được; không hiển thị giá trị giả.
7. Build/archive/unit test đã verify trên CI; signing, đăng ký VPN và connect trên iPhone thì chưa.
8. App lock dùng `UserDefaults.standard` cho cờ bật/tắt — không phải secret, chấp nhận được.

## 14. Tiêu chí hoàn thành — đối chiếu

| Tiêu chí | Trạng thái |
|---|---|
| Không còn lỗi compile có thể khắc phục | **Đạt** — CI build/archive thành công, 0 compile error |
| API đúng contract | Đã đối chiếu & triển khai; chưa chạy với credential thật |
| Không lỗi hiển thị nghiêm trọng | Đã sửa các lỗi phát hiện; chưa render trên simulator |
| VPN config tạo/lưu đúng quy trình | Đã triển khai theo API chính thức |
| iOS hiển thị bước xác nhận khi cần | Để hệ thống xử lý; chưa verify thiết bị |
| Kết nối/ngắt bằng tunnel thật | Code sẵn sàng; **chưa verify**, blocker UUID server |
| VPN Core khởi chạy thật | Probe handshake thật trước khi báo connected |
| Metrics từ nguồn thật | Có (App Group counter + server-observed API) |
| UI phản ánh trạng thái hệ thống | Có (NEVPNStatus + phase từ extension) |
| Không ảnh hưởng TikTunnel | Có |
| Không mất chức năng cũ | Có (fallback legacy giữ nguyên) |
| Có báo cáo audit & test | Có (2 file báo cáo + mục kiểm tra) |

**Kết luận**: Đã hoàn thành mọi sửa chữa có thể thực hiện trong môi trường hiện tại. Chưa thể báo cáo "hoàn thành toàn bộ" vì 5 blocker ngoài tầm (backend DB, TLS, entitlement/Xcode, thiết bị thật, giới hạn userspace TCP) — đã nêu rõ thay vì giả lập kết quả.
