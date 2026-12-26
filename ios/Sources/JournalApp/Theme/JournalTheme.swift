import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - Color Hex / ARGB Helpers

extension Color {
    /// Creates a Color from an 0xAARRGGBB integer (matching Android Compose `Color(0xFF...)`).
    public init(argb: Int64) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Paper-and-Forest Editorial Palette (Exact Android Theme.kt Parity)

public struct JournalPalette: Equatable, Sendable {
    public let isDark: Bool

    public let primary: Color
    public let onPrimary: Color
    public let primaryContainer: Color
    public let onPrimaryContainer: Color

    public let secondary: Color
    public let onSecondary: Color
    public let secondaryContainer: Color
    public let onSecondaryContainer: Color

    public let tertiary: Color
    public let onTertiary: Color
    public let tertiaryContainer: Color
    public let onTertiaryContainer: Color

    public let background: Color
    public let onBackground: Color
    public let surface: Color
    public let onSurface: Color
    public let surfaceVariant: Color
    public let onSurfaceVariant: Color

    public let surfaceContainerLowest: Color
    public let surfaceContainerLow: Color
    public let surfaceContainer: Color
    public let surfaceContainerHigh: Color
    public let surfaceContainerHighest: Color

    public let outline: Color
    public let outlineVariant: Color

    public let error: Color
    public let errorContainer: Color
    public let onErrorContainer: Color

    // Extra semantic colors
    /// Index 0 unused; 1 = awful ... 5 = great.
    public let moods: [Color]
    public let good: Color
    public let warn: Color
    /// Writing-heat shades for calendar and heatmap: levels 0..4.
    public let heat: [Color]
    /// Calendar habit completion indicator dot (#10B981).
    public let habitDot: Color

    public func moodColor(_ mood: Mood) -> Color {
        moodColor(level: mood.rawValue)
    }

    public func moodColor(level: Int) -> Color {
        let idx = max(1, min(5, level))
        return moods[idx]
    }

    public static let light = JournalPalette(
        isDark: false,
        primary: Color(hex: 0x2F5D50),
        onPrimary: .white,
        primaryContainer: Color(hex: 0xCFE6DC),
        onPrimaryContainer: Color(hex: 0x0B2A21),
        secondary: Color(hex: 0x6B5B3E),
        onSecondary: .white,
        secondaryContainer: Color(hex: 0xEFE3C8),
        onSecondaryContainer: Color(hex: 0x2A2008),
        tertiary: Color(hex: 0xB5532E),
        onTertiary: .white,
        tertiaryContainer: Color(hex: 0xFFDCCD),
        onTertiaryContainer: Color(hex: 0x3A1200),
        background: Color(hex: 0xFAF7F2),
        onBackground: Color(hex: 0x1F2420),
        surface: Color(hex: 0xFAF7F2),
        onSurface: Color(hex: 0x1F2420),
        surfaceVariant: Color(hex: 0xE9E4D8),
        onSurfaceVariant: Color(hex: 0x55584F),
        surfaceContainerLowest: .white,
        surfaceContainerLow: Color(hex: 0xF7F3EC),
        surfaceContainer: Color(hex: 0xF1ECE2),
        surfaceContainerHigh: Color(hex: 0xEBE5D9),
        surfaceContainerHighest: Color(hex: 0xE4DDCF),
        outline: Color(hex: 0x8A8D82),
        outlineVariant: Color(hex: 0xD9D3C4),
        error: Color(hex: 0xBA1A1A),
        errorContainer: Color(hex: 0xFFDAD6),
        onErrorContainer: Color(hex: 0x410002),
        moods: [
            .clear,
            Color(hex: 0xC0574B),
            Color(hex: 0xD98A4A),
            Color(hex: 0xC4A63E),
            Color(hex: 0x6FA35F),
            Color(hex: 0x2F9A78),
        ],
        good: Color(hex: 0x2E9E5B),
        warn: Color(hex: 0xD97706),
        heat: [
            Color(hex: 0xE6E2D8),
            Color(hex: 0xC1D9CE),
            Color(hex: 0x8FBFAB),
            Color(hex: 0x55997F),
            Color(hex: 0x2B6753),
        ],
        habitDot: Color(hex: 0x10B981)
    )

    public static let dark = JournalPalette(
        isDark: true,
        primary: Color(hex: 0x8CCBB5),
        onPrimary: Color(hex: 0x06291F),
        primaryContainer: Color(hex: 0x1F4A3D),
        onPrimaryContainer: Color(hex: 0xCFE6DC),
        secondary: Color(hex: 0xD8C79F),
        onSecondary: Color(hex: 0x2A2008),
        secondaryContainer: Color(hex: 0x4A3F26),
        onSecondaryContainer: Color(hex: 0xEFE3C8),
        tertiary: Color(hex: 0xFFB596),
        onTertiary: Color(hex: 0x3A1200),
        tertiaryContainer: Color(hex: 0x7A3418),
        onTertiaryContainer: Color(hex: 0xFFDCCD),
        background: Color(hex: 0x111513),
        onBackground: Color(hex: 0xE6E6DE),
        surface: Color(hex: 0x111513),
        onSurface: Color(hex: 0xE6E6DE),
        surfaceVariant: Color(hex: 0x262B27),
        onSurfaceVariant: Color(hex: 0xB4B8AD),
        surfaceContainerLowest: Color(hex: 0x0D100E),
        surfaceContainerLow: Color(hex: 0x151A17),
        surfaceContainer: Color(hex: 0x1A201C),
        surfaceContainerHigh: Color(hex: 0x212823),
        surfaceContainerHighest: Color(hex: 0x2A322D),
        outline: Color(hex: 0x7D8278),
        outlineVariant: Color(hex: 0x353B35),
        error: Color(hex: 0xFFB4AB),
        errorContainer: Color(hex: 0x93000A),
        onErrorContainer: Color(hex: 0xFFDAD6),
        moods: [
            .clear,
            Color(hex: 0xE5877A),
            Color(hex: 0xF0A86E),
            Color(hex: 0xE3C95E),
            Color(hex: 0x93C884),
            Color(hex: 0x58C9A3),
        ],
        good: Color(hex: 0x55C987),
        warn: Color(hex: 0xF2A33C),
        heat: [
            Color(hex: 0x262B27),
            Color(hex: 0x2B4A3F),
            Color(hex: 0x3E7360),
            Color(hex: 0x5E9F86),
            Color(hex: 0x8CCBB5),
        ],
        habitDot: Color(hex: 0x10B981)
    )
}

// MARK: - Writing Style (Serif / Sans + Scale)

public struct WritingStyle: Equatable, Sendable {
    public let serif: Bool
    public let scale: CGFloat

    public init(serif: Bool = true, scale: CGFloat = 1.0) {
        self.serif = serif
        self.scale = scale
    }

    public var design: Font.Design { serif ? .serif : .default }

    public func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size * scale, weight: weight, design: design)
    }

    public func uiFont(size: CGFloat, bold: Bool = false) -> UIFont {
        let scaled = size * scale
        let base = bold ? UIFont.boldSystemFont(ofSize: scaled) : UIFont.systemFont(ofSize: scaled)
        if serif, let desc = base.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: desc, size: scaled)
        }
        return base
    }
}

// MARK: - SwiftUI Environment Keys

private struct JournalPaletteKey: EnvironmentKey {
    static let defaultValue: JournalPalette = .light
}

private struct WritingStyleKey: EnvironmentKey {
    static let defaultValue: WritingStyle = WritingStyle(serif: true, scale: 1.0)
}

extension EnvironmentValues {
    public var journalPalette: JournalPalette {
        get { self[JournalPaletteKey.self] }
        set { self[JournalPaletteKey.self] = newValue }
    }

    public var writingStyle: WritingStyle {
        get { self[WritingStyleKey.self] }
        set { self[WritingStyleKey.self] = newValue }
    }
}

// MARK: - Theme Container ViewModifier

public struct JournalThemeModifier: ViewModifier {
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let settings: AppSettings

    private var effectiveDark: Bool {
        switch settings.theme {
        case .system: return systemScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    private var preferredScheme: ColorScheme? {
        switch settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public func body(content: Content) -> some View {
        let palette: JournalPalette = effectiveDark ? .dark : .light
        // The size set in the app comes on top of the one set for the whole phone.
        let system = UIFontMetrics(forTextStyle: .body).scaledValue(
            for: 17, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        ) / 17
        let writing = WritingStyle(serif: settings.serif, scale: CGFloat(settings.textSize.scale) * min(max(system, 0.8), 2))
        content
            .environment(\.journalPalette, palette)
            .environment(\.writingStyle, writing)
            .tint(palette.primary)
            .preferredColorScheme(preferredScheme)
    }
}

extension View {
    public func journalTheme(_ settings: AppSettings) -> some View {
        modifier(JournalThemeModifier(settings: settings))
    }
}
