import Foundation

enum VPNSetupState: String, Sendable {
    case notConfigured
    case requestingPermission
    case authorizationRequired
    case savingConfiguration
    case configurationFailed
    case vpnReady

    var label: String {
        switch self {
        case .notConfigured: return "Chưa thêm VPN"
        case .requestingPermission: return "Đang yêu cầu quyền"
        case .authorizationRequired: return "Cần xác nhận trong iOS"
        case .savingConfiguration: return "Đang lưu cấu hình"
        case .configurationFailed: return "Lưu cấu hình thất bại"
        case .vpnReady: return "VPN sẵn sàng"
        }
    }

    var isBusy: Bool {
        switch self {
        case .requestingPermission, .savingConfiguration: return true
        default: return false
        }
    }

    var isReady: Bool { self == .vpnReady }
}
