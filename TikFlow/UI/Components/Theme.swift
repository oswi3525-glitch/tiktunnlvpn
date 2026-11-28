import SwiftUI

enum TFTheme {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x07161C) : Color(hex: 0xF4F7FB)
    }

    static func panel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0D242C) : Color(hex: 0xFFFFFF)
    }

    static func panelLight(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x12313B) : Color(hex: 0xEAF0F7)
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x2FC3C7) : Color(hex: 0x0E8A93)
    }

    static func text(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xE8EEF5) : Color(hex: 0x12212B)
    }
}

extension Color {
    static let tfBackground = Color(hex: 0x07161C)
    static let tfPanel = Color(hex: 0x0D242C)
    static let tfPanelLight = Color(hex: 0x12313B)
    static let tfAccent = Color(hex: 0x2FC3C7)
    static let tfSuccess = Color(hex: 0x3FB950)
    static let tfWarning = Color(hex: 0xD29922)
    static let tfDanger = Color(hex: 0xF85149)
    static let tfText = Color(hex: 0xE8EEF5)
    static let tfMuted = Color(hex: 0x8EA1B5)

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

struct TFPrimaryButton: ButtonStyle {
    @Environment(\.colorScheme) var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background(TFTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct TFFieldStyle: TextFieldStyle {
    @Environment(\.colorScheme) var scheme

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(12)
            .foregroundStyle(TFTheme.text(scheme))
            .background(TFTheme.panelLight(scheme), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(TFTheme.panelLight(scheme), lineWidth: 1))
    }
}

extension TextFieldStyle where Self == TFFieldStyle {
    static var tfStyle: TFFieldStyle { TFFieldStyle() }
}

extension ButtonStyle where Self == TFPrimaryButton {
    static var tfPrimary: TFPrimaryButton { TFPrimaryButton() }
}

extension ShapeStyle where Self == Color {
    static var tfBackground: Color { Color.tfBackground }
    static var tfPanel: Color { Color.tfPanel }
    static var tfPanelLight: Color { Color.tfPanelLight }
    static var tfAccent: Color { Color.tfAccent }
    static var tfSuccess: Color { Color.tfSuccess }
    static var tfWarning: Color { Color.tfWarning }
    static var tfDanger: Color { Color.tfDanger }
    static var tfText: Color { Color.tfText }
    static var tfMuted: Color { Color.tfMuted }
}
