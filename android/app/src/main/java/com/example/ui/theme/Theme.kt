package com.example.ui.theme

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp

private val FlashPickDarkColorScheme = darkColorScheme(
    primary = NeonVolt,
    onPrimary = OnNeonVolt,
    primaryContainer = NeonVoltDim,
    onPrimaryContainer = OnNeonVolt,
    secondary = ElectricCyan,
    onSecondary = OnElectricCyan,
    secondaryContainer = ObsidianSurfaceElevated,
    onSecondaryContainer = ElectricCyan,
    tertiary = CyberMagenta,
    onTertiary = OnCyberMagenta,
    background = ObsidianBlack,
    onBackground = TextPrimary,
    surface = ObsidianSurface,
    onSurface = TextPrimary,
    surfaceVariant = ObsidianSurfaceContainer,
    onSurfaceVariant = TextSecondary,
    surfaceContainerLowest = ObsidianBlack,
    surfaceContainerLow = ObsidianSurface,
    surfaceContainer = ObsidianSurfaceContainer,
    surfaceContainerHigh = ObsidianSurfaceElevated,
    outline = ObsidianBorder,
    outlineVariant = ObsidianSurfaceElevated,
    error = ErrorNeonRed,
    onError = TextPrimary,
    errorContainer = ErrorContainerDark,
    onErrorContainer = ErrorNeonRed
)

val FlashPickShapes = Shapes(
    extraSmall = RoundedCornerShape(8.dp),
    small = RoundedCornerShape(12.dp),
    medium = RoundedCornerShape(18.dp),
    large = RoundedCornerShape(24.dp),
    extraLarge = RoundedCornerShape(32.dp)
)

@Composable
fun FlashPickTheme(
    content: @Composable () -> Unit
) {
    MaterialTheme(
        colorScheme = FlashPickDarkColorScheme,
        typography = Typography,
        shapes = FlashPickShapes,
        content = content
    )
}
