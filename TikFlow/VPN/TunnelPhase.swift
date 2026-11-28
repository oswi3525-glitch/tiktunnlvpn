import Foundation

enum TunnelPhase: String, Sendable {
    case disconnected
    case preparing
    case waitingForAuthorization
    case connecting
    case connected
    case reasserting
    case disconnecting
    case failed

    var label: String {
        switch self {
        case .disconnected: return "Đã ngắt"
        case .preparing: return "Đang chuẩn bị"
        case .waitingForAuthorization: return "Chờ cấp quyền VPN"
        case .connecting: return "Đang kết nối"
        case .connected: return "Đã kết nối"
        case .reasserting: return "Đang kết nối lại"
        case .disconnecting: return "Đang ngắt"
        case .failed: return "Lỗi"
        }
    }

    var isActive: Bool {
        switch self {
        case .connected, .reasserting: return true
        default: return false
        }
    }

    var isBusy: Bool {
        switch self {
        case .preparing, .waitingForAuthorization, .connecting, .disconnecting: return true
        default: return false
        }
    }
}
