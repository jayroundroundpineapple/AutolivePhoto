import SwiftUI

enum Theme {
    static let accent = Color(hex: 0xFFC56B)
    static let accentBright = Color(hex: 0xFFD995)
    static let accentDeep = Color(hex: 0xFF8F5A)
    static let success = Color(hex: 0x7CE0A3)

    static let cardFill = Color(red: 0.055, green: 0.06, blue: 0.095).opacity(0.82)
    static let chipFill = Color.white.opacity(0.085)
    static let hairline = Color.white.opacity(0.12)
    static let secondaryText = Color.white.opacity(0.66)
    static let tertiaryText = Color.white.opacity(0.52)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
