import SwiftUI

enum FlashPickColors {
    static let obsidianBlack = Color(hex: 0x090B10)
    static let obsidianSurface = Color(hex: 0x10141D)
    static let obsidianSurfaceContainer = Color(hex: 0x151B27)
    static let obsidianSurfaceElevated = Color(hex: 0x1D2536)
    static let obsidianBorder = Color(hex: 0x283348)

    static let neonVolt = Color(hex: 0xCCFF00)
    static let neonVoltDim = Color(hex: 0x9AC200)
    static let onNeonVolt = Color(hex: 0x0A0D00)
    static let electricCyan = Color(hex: 0x00F0FF)
    static let electricCyanDim = Color(hex: 0x00A8B5)
    static let cyberMagenta = Color(hex: 0xFF2E93)

    static let textPrimary = Color(hex: 0xF4F7FF)
    static let textSecondary = Color(hex: 0x98A6C2)
    static let textMuted = Color(hex: 0x63718E)
    static let errorNeonRed = Color(hex: 0xFF4D6A)
    static let errorContainerDark = Color(hex: 0x3A121D)
}

/// Same typefaces the Android app bundles (`res/font/space_grotesk.ttf`, `res/font/jetbrains_mono.ttf`).
/// They only cover Latin glyphs; Chinese text falls back to the system font on both platforms.
enum FlashPickFont {
    private static let groteskName = "SpaceGroteskLight-Regular"
    private static let monoName = "JetBrainsMono-Regular"

    /// Body / title text (Android `SpaceGroteskFontFamily`).
    static func grotesk(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom(groteskName, size: size).weight(weight)
    }

    /// HUD codes and labels (Android `JetBrainsMonoFontFamily`, used by labelMedium / labelSmall).
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .custom(monoName, size: size).weight(weight)
    }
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
