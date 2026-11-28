import Foundation

/// Extension points reserved for future transports (QUIC, custom transport, multi-path).
/// No implementation is provided here on purpose: nothing is wired into the live
/// VLESS tunnel until a matching server-side capability exists.
protocol TunnelTransport: Sendable {
    var name: String { get }
    func open(command: UInt8, host: String, port: UInt16) async throws
    func write(_ data: Data) async throws
    func read(max: Int) async throws -> Data
    func close()
}

protocol PacketScheduling: Sendable {
    func priority(for packet: Data) -> UInt8
}

protocol NetworkQualityPredicting: Sendable {
    func predict(rtt: Double, jitter: Double, loss: Double) -> Double
}

protocol CongestionControlling: Sendable {
    func sendWindow(bytesInFlight: Int, rtt: Double, loss: Double) -> Int
}
