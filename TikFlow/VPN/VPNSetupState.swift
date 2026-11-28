import Foundation

enum VPNSetupState: String, Sendable {
    case notConfigured
    case checkingExtension
    case checkingEntitlements
    case requestingPermission
    case authorizationRequired
    case savingConfiguration
    case verifyingConfiguration
    case vpnReady
    case configurationFailed
    case extensionMissing
    case signingInvalid
    case entitlementMissing
    case permissionDenied

    var label: String {
        switch self {
        case .notConfigured: return "Chưa thêm VPN"
        case .checkingExtension: return "Đang kiểm tra Extension"
        case .checkingEntitlements: return "Đang kiểm tra Entitlement/Signing"
        case .requestingPermission: return "Đang yêu cầu quyền"
        case .authorizationRequired: return "Cần xác nhận trong iOS"
        case .savingConfiguration: return "Đang lưu cấu hình"
        case .verifyingConfiguration: return "Đang xác minh cấu hình"
        case .vpnReady: return "VPN sẵn sàng"
        case .configurationFailed: return "Lưu cấu hình thất bại"
        case .extensionMissing: return "Thiếu Packet Tunnel Extension"
        case .signingInvalid: return "Signing không hợp lệ"
        case .entitlementMissing: return "Thiếu Network Extension entitlement"
        case .permissionDenied: return "iOS từ chối quyền hoặc lưu cấu hình"
        }
    }

    var isBusy: Bool {
        switch self {
        case .checkingExtension, .checkingEntitlements, .requestingPermission,
             .savingConfiguration, .verifyingConfiguration: return true
        default: return false
        }
    }

    var isReady: Bool { self == .vpnReady }

    var isFailure: Bool {
        switch self {
        case .configurationFailed, .extensionMissing, .signingInvalid,
             .entitlementMissing, .permissionDenied: return true
        default: return false
        }
    }
}
