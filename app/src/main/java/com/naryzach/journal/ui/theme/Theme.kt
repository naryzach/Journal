package com.naryzach.journal.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.data.settings.ThemeMode

/** Colours that aren't part of the Material scheme. */
data class ExtraColors(
    /** Index 0 unused; 1 = awful ... 5 = great. */
    val mood: List<Color>,
    val good: Color,
    val warn: Color,
    /** Writing-heat shades for the calendar and heat map: level 0..4. */
    val heat: List<Color>,
)

/** How entry text looks: the family and a multiplier on the sizes. */
data class WritingStyle(val family: FontFamily, val scale: Float)

val LocalExtraColors = staticCompositionLocalOf {
    ExtraColors(
        mood = listOf(Color.Unspecified, Color(0xFFC0574B), Color(0xFFD98A4A), Color(0xFFC4A63E), Color(0xFF6FA35F), Color(0xFF2F9A78)),
        good = Color(0xFF2E9E5B), warn = Color(0xFFD97706),
        heat = listOf(Color(0xFFE6E2D8), Color(0xFFBFD8CD), Color(0xFF8FBFAB), Color(0xFF5A9F86), Color(0xFF2F6F59)),
    )
}
val LocalWritingStyle = staticCompositionLocalOf { WritingStyle(FontFamily.Serif, 1f) }

val MaterialTheme.extra: ExtraColors
    @Composable get() = LocalExtraColors.current

val MaterialTheme.writing: WritingStyle
    @Composable get() = LocalWritingStyle.current

private val LightScheme = lightColorScheme(
    primary = Color(0xFF2F5D50), onPrimary = Color.White,
    primaryContainer = Color(0xFFCFE6DC), onPrimaryContainer = Color(0xFF0B2A21),
    secondary = Color(0xFF6B5B3E), onSecondary = Color.White,
    secondaryContainer = Color(0xFFEFE3C8), onSecondaryContainer = Color(0xFF2A2008),
    tertiary = Color(0xFFB5532E), onTertiary = Color.White,
    tertiaryContainer = Color(0xFFFFDCCD), onTertiaryContainer = Color(0xFF3A1200),
    background = Color(0xFFFAF7F2), onBackground = Color(0xFF1F2420),
    surface = Color(0xFFFAF7F2), onSurface = Color(0xFF1F2420),
    surfaceVariant = Color(0xFFE9E4D8), onSurfaceVariant = Color(0xFF55584F),
    surfaceContainerLowest = Color.White, surfaceContainerLow = Color(0xFFF7F3EC), surfaceContainer = Color(0xFFF1ECE2),
    surfaceContainerHigh = Color(0xFFEBE5D9), surfaceContainerHighest = Color(0xFFE4DDCF),
    outline = Color(0xFF8A8D82), outlineVariant = Color(0xFFD9D3C4),
    error = Color(0xFFBA1A1A), errorContainer = Color(0xFFFFDAD6), onErrorContainer = Color(0xFF410002),
)

private val DarkScheme = darkColorScheme(
    primary = Color(0xFF8CCBB5), onPrimary = Color(0xFF06291F),
    primaryContainer = Color(0xFF1F4A3D), onPrimaryContainer = Color(0xFFCFE6DC),
    secondary = Color(0xFFD8C79F), onSecondary = Color(0xFF2A2008),
    secondaryContainer = Color(0xFF4A3F26), onSecondaryContainer = Color(0xFFEFE3C8),
    tertiary = Color(0xFFFFB596), onTertiary = Color(0xFF3A1200),
    tertiaryContainer = Color(0xFF7A3418), onTertiaryContainer = Color(0xFFFFDCCD),
    background = Color(0xFF111513), onBackground = Color(0xFFE6E6DE),
    surface = Color(0xFF111513), onSurface = Color(0xFFE6E6DE),
    surfaceVariant = Color(0xFF262B27), onSurfaceVariant = Color(0xFFB4B8AD),
    surfaceContainerLowest = Color(0xFF0D100E), surfaceContainerLow = Color(0xFF151A17), surfaceContainer = Color(0xFF1A201C),
    surfaceContainerHigh = Color(0xFF212823), surfaceContainerHighest = Color(0xFF2A322D),
    outline = Color(0xFF7D8278), outlineVariant = Color(0xFF353B35),
    error = Color(0xFFFFB4AB), errorContainer = Color(0xFF93000A), onErrorContainer = Color(0xFFFFDAD6),
)

private val LightExtra = ExtraColors(
    mood = listOf(Color.Unspecified, Color(0xFFC0574B), Color(0xFFD98A4A), Color(0xFFC4A63E), Color(0xFF6FA35F), Color(0xFF2F9A78)),
    good = Color(0xFF2E9E5B), warn = Color(0xFFD97706),
    heat = listOf(Color(0xFFE6E2D8), Color(0xFFC1D9CE), Color(0xFF8FBFAB), Color(0xFF55997F), Color(0xFF2B6753)),
)

private val DarkExtra = ExtraColors(
    mood = listOf(Color.Unspecified, Color(0xFFE5877A), Color(0xFFF0A86E), Color(0xFFE3C95E), Color(0xFF93C884), Color(0xFF58C9A3)),
    good = Color(0xFF55C987), warn = Color(0xFFF2A33C),
    heat = listOf(Color(0xFF262B27), Color(0xFF2B4A3F), Color(0xFF3E7360), Color(0xFF5E9F86), Color(0xFF8CCBB5)),
)

@Composable
fun JournalTheme(settings: AppSettings = AppSettings(), content: @Composable () -> Unit) {
    val dark = when (settings.theme) {
        ThemeMode.SYSTEM -> isSystemInDarkTheme()
        ThemeMode.LIGHT -> false
        ThemeMode.DARK -> true
    }
    val shapes = Shapes(
        extraSmall = RoundedCornerShape(6.dp), small = RoundedCornerShape(10.dp), medium = RoundedCornerShape(14.dp),
        large = RoundedCornerShape(18.dp), extraLarge = RoundedCornerShape(24.dp),
    )
    CompositionLocalProvider(
        LocalExtraColors provides (if (dark) DarkExtra else LightExtra),
        LocalWritingStyle provides WritingStyle(if (settings.serif) FontFamily.Serif else FontFamily.Default, settings.textSize.scale),
    ) {
        MaterialTheme(colorScheme = if (dark) DarkScheme else LightScheme, shapes = shapes, content = content)
    }
}
