import SwiftUI

enum FlashPickColors {
    static let obsidianBlack = Color(hex: 0x090B10)
    static let obsidianSurface = Color(hex: 0x10141D)
    static let obsidianSurfaceContainer = Color(hex: 0x151B27)
    static let obsidianSurfaceElevated = Color(hex: 0x1D2536)
    static let obsidianBorder = Color(hex: 0x283348)

    static let neonVolt = Color(hex: 0xCCFF00)
    static let onNeonVolt = Color(hex: 0x0A0D00)
    static let electricCyan = Color(hex: 0x00F0FF)
    static let cyberMagenta = Color(hex: 0xFF2E93)

    static let textPrimary = Color(hex: 0xF4F7FF)
    static let textSecondary = Color(hex: 0x98A6C2)
    static let errorNeonRed = Color(hex: 0xFF4D6A)
    static let errorContainerDark = Color(hex: 0x3A121D)
}

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
