import XCTest

final class TikFlowTests: XCTestCase {
    func testVLESSURIParsing() throws {
        let uri = "vless://123e4567-e89b-12d3-a456-426614174000@vn-hn.cldcode.host:443?encryption=none&type=tcp&security=tls&sni=example.com#TikFlow"
        let cfg = try VLESSURI.parse(uri)
        XCTAssertEqual(cfg.uuid, "123e4567-e89b-12d3-a456-426614174000")
        XCTAssertEqual(cfg.address, "vn-hn.cldcode.host")
        XCTAssertEqual(cfg.port, 443)
        XCTAssertEqual(cfg.network, .tcp)
        XCTAssertEqual(cfg.security, .tls)
        XCTAssertEqual(cfg.sni, "example.com")
        XCTAssertEqual(cfg.name, "TikFlow")
    }

    func testVLESSURIRejectsBadInput() {
        XCTAssertThrowsError(try VLESSURI.parse("vmess://bad"))
        XCTAssertThrowsError(try VLESSURI.parse("vless://not-a-uuid@host:443"))
    }

    func testIPv4ChecksumAndRoundTrip() {
        let src = Data([10, 9, 0, 1])
        let dst = Data([1, 1, 1, 1])
        let payload = Data([0x01, 0x02, 0x03, 0x04])
        let packet = IPPacket.buildIPv4(src: src, dst: dst, proto: .udp, payload: payload, id: 7)
        XCTAssertEqual(IPPacket.checksum(Data(packet.prefix(20))), 0)
        let parsed = try? IPPacket.parse(packet)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.sourceIP, src)
        XCTAssertEqual(parsed?.destinationIP, dst)
        XCTAssertEqual(parsed?.payload, payload)
    }

    func testIPv6RoundTrip() throws {
        let src = IPPacket.ipv6Bytes("fd00:fe11:10::1")!
        let dst = IPPacket.ipv6Bytes("2606:4700:4700::1111")!
        let payload = Data([0x08, 0x00, 0x00, 0x00])
        let packet = IPPacket.buildIPv6(src: src, dst: dst, proto: .udp, payload: payload)
        let parsed = try IPPacket.parse(packet)
        XCTAssertEqual(parsed.version, 6)
        XCTAssertEqual(parsed.sourceIP, src)
        XCTAssertEqual(parsed.destinationIP, dst)
        XCTAssertEqual(parsed.payload, payload)
    }

    func testPublicTCPURIUsesPlaintextTransport() throws {
        let uri = "vless://123e4567-e89b-12d3-a456-426614174000@vn-hn.cldcode.host:23952?encryption=none&type=tcp&security=none#Friend%201"
        let cfg = try VLESSURI.parse(uri)
        XCTAssertEqual(cfg.port, 23952)
        XCTAssertEqual(cfg.network, .tcp)
        XCTAssertEqual(cfg.security, .none)
        XCTAssertEqual(cfg.name, "Friend 1")
        XCTAssertNil(cfg.sni)
    }

    func testVPNConfigResponseDecoding() throws {
        let json = """
        {"ok":true,"ready":true,"server_ready":true,"account_ready":true,"config_ready":true,
         "uri":"vless://123e4567-e89b-12d3-a456-426614174000@vn-hn.cldcode.host:23952?encryption=none&type=tcp&security=none#Friend",
         "config":{"uuid":"123e4567-e89b-12d3-a456-426614174000","address":"vn-hn.cldcode.host",
         "port":23952,"network":"tcp","security":"none"},"mode":"tcp"}
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let res = try decoder.decode(VPNConfigResponse.self, from: json)
        XCTAssertTrue(res.isReady)
        XCTAssertEqual(res.config?.port, 23952)
        XCTAssertEqual(res.config?.security, "none")
        XCTAssertTrue(String(res.uri ?? "").hasPrefix("vless://"))
    }

    func testTunnelPhaseCoversAuthorizationLifecycle() {
        XCTAssertEqual(TunnelPhase.waitingForAuthorization.label, "Chờ cấp quyền VPN")
        XCTAssertFalse(TunnelPhase.waitingForAuthorization.isActive)
        XCTAssertTrue(TunnelPhase.preparing.isBusy)
        XCTAssertTrue(TunnelPhase.connected.isActive)
        XCTAssertTrue(TunnelPhase.failed.rawValue == "failed")
    }

    func testVPNSetupStatesAreSeparateFromConnectionPhases() {
        XCTAssertNotEqual(VPNSetupState.vpnReady.rawValue, TunnelPhase.connected.rawValue)
        XCTAssertEqual(VPNSetupState.requestingPermission.label, "Đang yêu cầu quyền")
        XCTAssertTrue(VPNSetupState.savingConfiguration.isBusy)
        XCTAssertFalse(VPNSetupState.authorizationRequired.isReady)
        XCTAssertEqual(TikFlowConstants.configMarkerKey, "tikflow.installed")
    }

    func testUnifiedStateSeparatesSetupFailureFromConnectedPhase() {
        XCTAssertEqual(VPNUnifiedState(setup: .entitlementMissing, phase: .connected), .entitlementMissing)
        XCTAssertEqual(VPNUnifiedState(setup: .extensionMissing, phase: .connected), .extensionMissing)
        XCTAssertEqual(VPNUnifiedState(setup: .vpnReady, phase: .connected), .connected)
        XCTAssertEqual(VPNUnifiedState(setup: .notConfigured, phase: .connected), .notConfigured)
    }

    func testCompressionRoundTripAndVersionGuard() throws {
        let compressor = SelectiveCompressor()
        let data = Data(repeating: 0x41, count: 2048)
        guard let packed = compressor.compress(data) else {
            XCTFail("expected compressed payload")
            return
        }
        XCTAssertLessThan(packed.count, data.count)
        XCTAssertEqual(try compressor.decompress(packed), data)
        var corrupted = packed
        corrupted[3] = 9
        XCTAssertThrowsError(try compressor.decompress(corrupted))
    }
}
