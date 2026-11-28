import Foundation

enum TunnelPhase: String, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case disconnecting
    case error

    var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting"
        case .connected: return "Connected"
        case .reconnecting: return "Reconnecting"
        case .disconnecting: return "Disconnecting"
        case .error: return "Error"
        }
    }
}
