# V2RAY_INTEGRATION_AUDIT.md

Ngày audit: 2026-11-28
Phạm vi: repository tham chiếu `https://github.com/oswi3525-glitch/v2ray` (branch `main`) và khả năng tích hợp vào `TikFlow` / `TikFlowTunnel`.

## 0. Kết luận ngắn

Repository tham chiếu **không phải V2Ray/Xray core**. Đây là **TikTunnel Control**: Node.js/Fastify + SQLite (`node:sqlite`) + **sing-box** binary, quản lý tài khoản/quota/device và phục vụ VLESS. Không có mã nguồn V2Ray, không có LibXray, không có framework iOS, không có binary arm64 cho Network Extension trong repo này.

Do đó:
- Không copy mã nguồn từ repo tham chiếu (repo cũng **không có file LICENSE** — xem mục 9).
- Không thay thế engine hiện tại của TikFlow bằng "V2Ray core" vì không có artifact nào để tích hợp.
- Đã tích hợp đúng **hợp đồng API** (`APP_API.md`) vào app; giữ nguyên engine VLESS tự triển khai trong `TikFlowTunnel` và sửa các lỗi của nó.

## 1. Backend thực sự cung cấp gì

| Thành phần | Công nghệ | Vai trò |
|---|---|---|
| Control app | Fastify 5.12.8, Node ≥22.5 | Web/admin/friend dashboard + REST API |
| DB | `node:sqlite` | users, sessions, api_tokens, traffic_usage, devices, speed_tests… |
| VPN runtime | **sing-box** (binary tải bởi `scripts/get-singbox.js`) | VLESS inbound, bind `127.0.0.1:23954` (WS local/test) và `127.0.0.1:23955` (TCP) |
| Port mux | `control/port-mux.js` | `0.0.0.0:23952`: HTTP → Fastify, byte VLESS → sing-box; đếm quota thật theo UUID |

Transport public duy nhất: **VLESS over TCP plaintext**, `vn-hn.cldcode.host:23952`, `security=none`, `type=tcp`, `encryption=none`. WebSocket public bị forwarder chặn (`CONNECTIVITY_AUDIT.md`), Cloudflare HTTPS trả 404.

## 2. API dành riêng cho iOS (`APP_API.md`)

| Endpoint | Method | Trạng thái trước audit | Trạng thái sau audit |
|---|---|---|---|
| `/api/tikfl/login` | POST | Đã dùng (`TikFlowConstants.loginPath`) | Giữ nguyên, có fallback `/api/auth/login` |
| `/api/auth/refresh` | POST | Đã có nhưng **gọi sai luồng** (không dedupe, `request(retryOn401:false)` không được chuyển tiếp) | Đã sửa: dedupe Task, forward cờ, rotate đúng response |
| `/api/vpn/config` | GET | **Chưa dùng** (app chỉ gọi `/api/friend/import`) | Đã dùng làm nguồn chính; `uri` là nguồn sự thật, fallback `/api/friend/import` |
| `/api/vpn/status` | GET | **Chưa dùng** | Đã đưa vào `MetricsManager` (poll 5 tick) |
| `/api/vpn/metrics` | GET | **Chưa dùng** | Đã đưa vào `MetricsManager` (poll 10 tick), hiển thị API/VPS/core status |

Các endpoint cũ vẫn hoạt động và được giữ: `/api/auth/me`, `/api/auth/logout`, `/api/friend/me`, `/api/friend/usage`, `/api/friend/live`, `/api/friend/speedtests`, `/api/friend/devices/register`, `/api/net/ping`.

Không có endpoint nào được tạo mới, không đổi method/body/schema/header.

## 3. Xác thực, refresh token, phiên

Theo `APP_API.md`:
- Bearer: `Authorization: Bearer <access_token>`, **không cần CSRF**.
- Refresh token **dùng 1 lần server-side**; access token cũ vẫn có giá trị tới hạn.
- Login trả `token`, `access_token`, `refresh_token`, `expires_in` (giây), `role`, `user`.
- Rate limit: login 10/5p, refresh 60/phút, API 180/phút, ping 120/phút. Lockout 15 phút sau 5 lần sai.

Đánh giá code cũ → code mới:
- Token/refresh/cookie đã lưu trong Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) — giữ nguyên.
- **Lỗi đã sửa**: `APIClient.request(..., retryOn401: false)` không truyền cờ xuống `rawRequest`, nên vẫn tự refresh dù gọi với cờ tắt.
- **Lỗi đã sửa**: nhiều request 401 đồng thời có thể gọi refresh nhiều lần → refresh token bị vô hiệu do single-use. Đã dedupe bằng `refreshTask` trong actor.
- **Lỗi đã sửa**: retry tuyến tính/thụ động. Đã thêm tối đa 3 lần, backoff `0.25 → 0.5 → (cap 2s) + jitter`, chỉ retry lỗi transport/5xx; 429 trả ngay `rateLimited` để không quá tải server.
- **Lỗi đã sửa**: response cũ ghi đè state mới. Thêm `loginGeneration`, `restoreGeneration`, `connectGeneration`, `rttGeneration`, `generation` trong MetricsManager.
- Không log token/UUID/mật khẩu ở bất kỳ đâu. Không lưu token vào UserDefaults.

## 4. Định dạng cấu hình VPN trả về

`/api/vpn/config` trả:
- `uri`: `vless://<uuid>@vn-hn.cldcode.host:23952?encryption=none&type=tcp&security=none#<name>` — **nguồn sự thật**.
- `config`: bản đã parse (`uuid`, `address`, `port`, `network`, `security`, `sni`, `host`, `path`, `flow`, `name`, `mtu`).
- `ready`, `server_ready`, `account_ready`, `config_ready`, `mode`, `subscription_url`, `full_tunnel` (sing-box profile), `profile_meta`.
- `full_tunnel` **dùng cho desktop/Android/macOS, không nạp vào iOS** (theo `APP_API.md` mục 3).

`TikFlow` dùng `VLESSURI.parse(uri)` → `TunnelConfiguration`, lưu vào App Group `group.com.tikflow.vpn`, truyền qua `NETunnelProviderProtocol.providerConfiguration`. Fallback dùng `config` object chỉ khi server trả object đầy đủ; không tự sinh giá trị.

## 5. Protocol / transport / thông số

| Tham số | Giá trị thực |
|---|---|
| Protocol | VLESS |
| Transport | TCP plaintext (public), WS chỉ local/test |
| Security | `none` (không TLS trên port 23952) |
| Flow | trống trên cấu hình public; code vẫn gửi addon `0x0A` khi server trả `flow` |
| MTU | server trả 1400; mặc định client 1420 |
| TUN IPv4 | `10.9.0.1/30`, default route `0.0.0.0/0` |
| TUN IPv6 | `fd00:fe11:10::1/64`, default route `::/0` |
| DNS | `1.1.1.1`, `2606:4700:4700::1111`, `matchDomains = [""]` |
| App config | `includeAllNetworks = true`, `excludeLocalNetworks = true`, `enforceRoutes = true` |

**Lưu ý trung thực**: ICMP/ICMPv6 không được chuyển tiếp bởi `PacketProcessor` (chỉ TCP/UDP), nên `ping` trong tunnel không hoạt động. Dashboard đã ghi rõ giới hạn này. Không giả mạo reply ICMP.

## 6. Trạng thái kết nối & traffic metrics

- `/api/vpn/status`: `tunnel_active`, `last_traffic_at`, `server_ready`, `account_ready`, `config_ready`, `used_bytes`, `remaining_bytes`, `mode`, `public_endpoint`.
- `/api/vpn/metrics`: `scope = server_observed`, `active` (có traffic trong 60s), `tunnel_open` (WS), `used_upload`, `used_download`, `used_bytes`, `overhead_bytes`, `up_bps`, `down_bps`, `total_bps`, `rate_window_ms = 6000`, `sessions`, `speedtests`, `server.api_latency_ms`, `note`.
- Server **không** đo được CPU/RAM của iOS, packet loss của NetworkExtension, retransmit, hay hóa đơn nhà mạng — `APP_API.md` cấm hiển thị như thể có. App không làm vậy.

Luồng metrics trên device:
- Extension `TunnelMetricsCollector` đếm byte/packet thật từ `NEPacketTunnelFlow`, `publish()` mỗi 1s vào App Group.
- App `MetricsManager` đọc App Group mỗi 1s, vẽ biểu đồ từ `downSpeedBps/upSpeedBps` thật (không random).
- `handleAppMessage(cmd:"metrics")` trả thêm jitter/speeds/lastError để đối chiếu khi cần.
- `rttMs/jitterMs` đo bằng `/api/net/ping` — **RTT tới API, không phải RTT VLESS**. Dashboard ghi nhãn "Ping" nhưng báo cáo nêu rõ giới hạn này.

## 7. Timeout, lỗi xác thực, quota, lỗi server

| Tình huống | Xử lý trong client |
|---|---|
| Timeout request | `timeoutIntervalForRequest = 12`, resource 30; retry transport tối đa 3 lần backoff |
| 401 | refresh 1 lần (dedupe) → retry request; nếu vẫn 401 → clear session + `sessionDidExpire` |
| 403 | `APIError.server("forbidden")` → hiển thị "Không có quyền" qua friendly map |
| 404 | `APIError.missingEndpoint`; config fallback sang `/api/friend/import` |
| 429 | `APIError.rateLimited` — không retry ngay |
| 5xx | retry có giới hạn, sau đó `APIError.server` |
| Response rỗng/sai format | `APIError.invalidResponse`; model decode dùng optional + guard thực tế |
| Hết quota | `FriendUser.exhausted` + `VPNConfigResponse` `ready/account_ready` → `ConfigError.notReady` |
| Server offline | giữ session đã lưu, hiển thị `apiReachable = false`, không tự đăng xuất |

## 8. Đánh giá V2Ray/Xray core cho iOS

| Tiêu chí | Kết quả |
|---|---|
| Có V2Ray/Xray source trong repo tham chiếu? | **Không** — chỉ có sing-box binary phía server |
| Có LibXray/Xray framework arm64? | **Không**; repo không có artifact iOS nào |
| Swift interoperability | Không có module map/header/API để đánh giá |
| Chạy trong NEPacketTunnelProvider | Không kiểm chứng được; không thêm dependency không có thật |
| License để copy code | **Không có file LICENSE** trong repo → không copy mã |
| Engine hiện tại | VLESS TCP/WS tự triển khai bằng Network.framework + userspace TCP/UDP trong `TikFlowTunnel` |

**Quyết định**: giữ và sửa engine hiện tại thay vì thay thế. Lý do: (1) không có core iOS nào để tích hợp thật; (2) thêm dependency giả sẽ vi phạm yêu cầu "không chỉ thêm dependency rồi tuyên bố đã tích hợp"; (3) hai engine cùng điều khiển một tunnel là không được phép. Các lỗi của engine hiện tại đã được sửa ở lớp packet (xem báo cáo chính).

Đánh giá thêm: engine hiện tại là userspace TCP tối giản, **chưa production-ready**: thiếu window scaling, SACK, reassembly out-of-order, PMTUD, ICMP. Đây là giới hạn kỹ thuật cần kiểm thử thiết bị thật, không phải lỗi có thể tự khẳng định đã xong.

## 9. License / bản quyền

- `git ls-tree` của repo tham chiếu: **không có `LICENSE`, `LICENCE`, `COPYING`**.
- `package.json`: `"private": true`, không có trường `license`.
- Không có đoạn code nào từ repo tham chiếu được sao chép vào codebase này. Chỉ đọc tài liệu để xác định hợp đồng API.
- sing-box là dependency runtime phía server, không được đóng gói vào app.
- Không thay đổi repository tham chiếu.

## 10. Blockers ngoài tầm kiểm soát của client

1. `CONNECTIVITY_AUDIT.md` của repo tham chiếu nêu rõ: endpoint public `vn-hn.cldcode.host:23952` đang chạy **DB/admin khác** với workspace sinh UUID. UUID/token sinh locally **không tồn tại ở public host** → VLESS handshake bị từ chối. Đây là nguyên nhân trực tiếp khiến không có lưu lượng thật dù app sửa đúng.
2. Không có TLS trên port công khai; ATS exception trong `Info.plist` là cần thiết và đã có. Không "bỏ qua SSL verification" — thực tế không có TLS để verify.
3. Không có Xcode/provisioning profile/packet-tunnel entitlement trong môi trường Linux này → không build/archive/ký/chạy thiết bị được.
4. Không có tài khoản friend thật để chạy end-to-end authenticated test.

Tất cả blockers trên được ghi rõ, không che giấu bằng dữ liệu giả.
