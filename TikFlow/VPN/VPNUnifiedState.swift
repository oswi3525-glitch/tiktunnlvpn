import Foundation

enum VPNUnifiedState: String, Sendable, Equatable {
    case notConfigured
    case checkingExtension
    case checkingEntitlements
    case requestingPermission
    case authorizationRequired
    case savingConfiguration
    case verifyingConfiguration
    case vpnReady
    case connecting
    case connected
    case disconnecting
    case disconnected
    case configurationFailed
    case extensionMissing
    case signingInvalid
    case entitlementMissing
    case permissionDenied
    case vpnError

    var label: String {
        switch self {
        case .notConfigured: return "Chưa cấu hình"
        case .checkingExtension: return "Đang kiểm tra Extension"
        case .checkingEntitlements: return "Đang kiểm tra Entitlement"
        case .requestingPermission: return "Đang yêu cầu quyền"
        case .authorizationRequired: return "Cần xác nhận"
        case .savingConfiguration: return "Đang lưu cấu hình"
        case .verifyingConfiguration: return "Đang xác minh"
        case .vpnReady: return "VPN sẵn sàng"
        case .connecting: return "Đang kết nối"
        case .connected: return "Đã kết nối"
        case .disconnecting: return "Đang ngắt"
        case .disconnected: return "Đã ngắt"
        case .configurationFailed: return "Lưu cấu hình thất bại"
        case .extensionMissing: return "Thiếu Extension"
        case .signingInvalid: return "Signing không hợp lệ"
        case .entitlementMissing: return "Thiếu entitlement"
        case .permissionDenied: return "Bị từ chối quyền"
        case .vpnError: return "Lỗi VPN"
        }
    }

    init(setup: VPNSetupState, phase: TunnelPhase) {
        if setup.isFailure {
            switch setup {
            case .extensionMissing: self = .extensionMissing
            case .signingInvalid: self = .signingInvalid
            case .entitlementMissing: self = .entitlementMissing
            case .permissionDenied: self = .permissionDenied
            default: self = .configurationFailed
            }
            return
        }
        guard setup.isReady else {
            switch setup {
            case .checkingExtension: self = .checkingExtension
            case .checkingEntitlements: self = .checkingEntitlements
            case .requestingPermission: self = .requestingPermission
            case .authorizationRequired: self = .authorizationRequired
            case .savingConfiguration: self = .savingConfiguration
            case .verifyingConfiguration: self = .verifyingConfiguration
            default: self = .notConfigured
            }
            return
        }
        switch phase {
        case .connected: self = .connected
        case .connecting: self = .connecting
        case .disconnecting: self = .disconnecting
        case .failed: self = .vpnError
        default: self = .disconnected
        }
    }
}
