import Foundation

public enum ThemeID: String, Codable, CaseIterable, Sendable {
    case mac, glass, window, widget, list, page
    case realistic, cartoon, notebook, slate, kraft

    /// Dark when the Mac is.
    public var followsSystem: Bool { [.glass, .window, .widget, .list, .page].contains(self) }
    /// What is behind the note shines through.
    public var isTranslucent: Bool { self == .mac || self == .glass }
    /// Light falls on its paper or its edge.
    public var shines: Bool { [.glass, .realistic, .slate].contains(self) }
    /// The first line looks like a title, in the note's colour.
    public var hasTitleLine: Bool { [.widget, .list, .slate].contains(self) }
    /// The paper is not in the note's colour, so boxes and links are.
    public var hasAccents: Bool { hasTitleLine || self == .page }
}

public enum ShadowStrength: String, Codable, CaseIterable, Sendable {
    case none, light, medium, strong
}

/// An sRGB colour, with parts from 0 to 1.
public struct RGB: Codable, Hashable, Sendable {
    public static let yellow = RGB(hex: 0xFFF5C9)

    public let red, green, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    public init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            red: try values.decode(Double.self, forKey: .red),
            green: try values.decode(Double.self, forKey: .green),
            blue: try values.decode(Double.self, forKey: .blue)
        )
    }
}

/// The space between a note's text and its edges.
public enum NotePadding: String, Codable, CaseIterable, Sendable {
    case small, medium, large, extraLarge

    public var points: Double {
        switch self {
        case .small: 10
        case .medium: 18
        case .large: 28
        case .extraLarge: 40
        }
    }
}

/// How strong the effects of a theme are. Halfway is how the theme was made.
public struct PaperEffects: Codable, Equatable, Sendable {
    /// From solid paper to paper that is mostly clear. Only for themes that are translucent.
    public var seeThrough: Double { didSet { seeThrough = Self.clamped(seeThrough) } }
    /// From matt to shiny. Only for themes that shine.
    public var shine: Double { didSet { shine = Self.clamped(shine) } }
    /// Blurs what is behind translucent paper.
    public var blurs: Bool

    public init(seeThrough: Double = 0.5, shine: Double = 0.5, blurs: Bool = true) {
        self.seeThrough = Self.clamped(seeThrough)
        self.shine = Self.clamped(shine)
        self.blurs = blurs
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            seeThrough: try values.decodeIfPresent(Double.self, forKey: .seeThrough) ?? 0.5,
            shine: try values.decodeIfPresent(Double.self, forKey: .shine) ?? 0.5,
            blurs: try values.decodeIfPresent(Bool.self, forKey: .blurs) ?? true)
    }

    private static func clamped(_ value: Double) -> Double { min(max(value, 0), 1) }
}

/// How all notes look, apart from their colour.
public struct NoteStyle: Codable, Equatable, Sendable {
    public static let fontSizes = 10.0...36.0
    public static let standard = NoteStyle()

    public var theme: ThemeID
    /// nil means the theme's own font.
    public var fontName: String?
    public var fontSize: Double { didSet { fontSize = Self.clamped(fontSize) } }
    public var shadow: ShadowStrength
    /// Off: long lines stay on one line, and the note scrolls sideways.
    public var wrapsText: Bool
    public var padding: NotePadding
    public var effects: PaperEffects

    public init(
        theme: ThemeID = .mac, fontName: String? = nil, fontSize: Double = 14, shadow: ShadowStrength = .medium,
        wrapsText: Bool = true, padding: NotePadding = .medium, effects: PaperEffects = PaperEffects()
    ) {
        self.theme = theme
        self.fontName = fontName
        self.fontSize = Self.clamped(fontSize)
        self.shadow = shadow
        self.wrapsText = wrapsText
        self.padding = padding
        self.effects = effects
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            theme: try values.decode(ThemeID.self, forKey: .theme),
            fontName: try values.decodeIfPresent(String.self, forKey: .fontName),
            fontSize: try values.decode(Double.self, forKey: .fontSize),
            shadow: try values.decode(ShadowStrength.self, forKey: .shadow),
            wrapsText: try values.decodeIfPresent(Bool.self, forKey: .wrapsText) ?? true,
            padding: try values.decodeIfPresent(NotePadding.self, forKey: .padding) ?? .medium,
            effects: try values.decodeIfPresent(PaperEffects.self, forKey: .effects) ?? PaperEffects()
        )
    }

    private static func clamped(_ size: Double) -> Double { min(max(size, fontSizes.lowerBound), fontSizes.upperBound) }
}

public enum Theme {
    /// The colour of the paper, which decides the colour of the text. A notebook has pale paper with a touch of the colour.
    /// Yellow is that pale already.
    public static func paper(_ id: ThemeID, color: RGB, isDark: Bool = false) -> RGB {
        switch id {
        case .mac, .realistic, .cartoon: color
        case .glass, .window: mix(color, isDark ? 0.16 : 1, RGB(hex: 0x1C1F24))
        case .widget, .page: RGB(hex: isDark ? 0x1E1E20 : 0xFFFFFF)
        case .list: mix(color, isDark ? 0.08 : 0.3, RGB(hex: isDark ? 0x111113 : 0xF6F6F9))
        case .notebook: mix(color, color == .yellow ? 1 : 0.35, RGB(red: 1, green: 0.99, blue: 0.96))
        case .slate: RGB(hex: 0x2D3135)
        case .kraft: RGB(hex: 0xEFDFC6)
        }
    }

    /// Behind the lines of a list.
    public static func card(isDark: Bool) -> RGB { isDark ? RGB(hex: 0x323236) : RGB(hex: 0xFFFFFF) }

    /// The note's colour, strong enough to read on the paper.
    public static func accent(_ color: RGB, on paper: RGB) -> RGB {
        let isGrey = max(color.red, color.green, color.blue) - min(color.red, color.green, color.blue) < 0.05
        let end: Double = NoteColors.textIsDark(on: paper) ? 0 : 1
        var accent = isGrey ? color : strong(color), part = 1.0
        while part > 0, NoteColors.contrast(accent, paper) < 4.5 {
            part -= 0.02
            accent = mix(isGrey ? color : strong(color), part, RGB(red: end, green: end, blue: end))
        }
        return accent
    }

    /// The same hue without the white in it. Pale colours would become a muddy grey when they are made darker.
    public static func strong(_ color: RGB) -> RGB {
        let low = min(color.red, color.green, color.blue), high = max(color.red, color.green, color.blue)
        guard high > low else { return color }
        func stretch(_ part: Double) -> Double { ((part - low) / (high - low) * 0.8 + 0.2) * max(high, 0.8) }
        return RGB(red: stretch(color.red), green: stretch(color.green), blue: stretch(color.blue))
    }

    public static func mix(_ color: RGB, _ part: Double, _ other: RGB) -> RGB {
        func mix(_ one: Double, _ two: Double) -> Double { one * part + two * (1 - part) }
        return RGB(red: mix(color.red, other.red), green: mix(color.green, other.green), blue: mix(color.blue, other.blue))
    }

    /// nil means the system font.
    public static func defaultFontName(_ id: ThemeID) -> String? {
        switch id {
        case .mac, .glass, .window, .widget, .list, .page, .slate: nil
        case .realistic: "Bradley Hand"
        case .cartoon: "Chalkboard SE"
        case .notebook, .kraft: "Noteworthy"
        }
    }
}

public enum NoteColors {
    public static let presets: [(name: String, rgb: RGB)] = [
        ("Yellow", .yellow), ("Pink", RGB(hex: 0xFFB3C7)), ("Blue", RGB(hex: 0xA9D8F7)),
        ("Green", RGB(hex: 0xBFE8A4)), ("Orange", RGB(hex: 0xFFC987)), ("Grey", RGB(hex: 0xE4E4E8)),
    ]

    /// Whether black text has a better contrast than white on the colour (WCAG 2 relative luminance).
    public static func textIsDark(on color: RGB) -> Bool {
        let luminance = luminance(color)
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
    }

    /// The contrast between the colour and its black or white text at an opacity.
    public static func textContrast(on color: RGB, opacity: Double) -> Double {
        let text: Double = textIsDark(on: color) ? 0 : 1
        func mix(_ part: Double) -> Double { text * opacity + part * (1 - opacity) }
        return contrast(color, RGB(red: mix(color.red), green: mix(color.green), blue: mix(color.blue)))
    }

    public static func contrast(_ one: RGB, _ other: RGB) -> Double {
        let one = luminance(one), other = luminance(other)
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    /// The wanted opacity, or as much more as the text needs to be readable.
    public static func textOpacity(_ wanted: Double, on color: RGB, contrast: Double) -> Double {
        var opacity = wanted
        while opacity < 1, textContrast(on: color, opacity: opacity) < contrast { opacity = min(opacity + 0.02, 1) }
        return opacity
    }

    private static func luminance(_ color: RGB) -> Double {
        0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    private static func linear(_ part: Double) -> Double {
        part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }
}
