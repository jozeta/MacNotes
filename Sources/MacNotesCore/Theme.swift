import Foundation

public enum ThemeID: String, Codable, CaseIterable, Sendable {
    case mac, realistic, cartoon, notebook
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

    public init(
        theme: ThemeID = .mac, fontName: String? = nil, fontSize: Double = 14, shadow: ShadowStrength = .medium,
        wrapsText: Bool = true, padding: NotePadding = .medium
    ) {
        self.theme = theme
        self.fontName = fontName
        self.fontSize = Self.clamped(fontSize)
        self.shadow = shadow
        self.wrapsText = wrapsText
        self.padding = padding
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            theme: try values.decode(ThemeID.self, forKey: .theme),
            fontName: try values.decodeIfPresent(String.self, forKey: .fontName),
            fontSize: try values.decode(Double.self, forKey: .fontSize),
            shadow: try values.decode(ShadowStrength.self, forKey: .shadow),
            wrapsText: try values.decodeIfPresent(Bool.self, forKey: .wrapsText) ?? true,
            padding: try values.decodeIfPresent(NotePadding.self, forKey: .padding) ?? .medium
        )
    }

    private static func clamped(_ size: Double) -> Double { min(max(size, fontSizes.lowerBound), fontSizes.upperBound) }
}

public enum Theme {
    /// The colour of the paper, which decides the colour of the text. A notebook has pale paper with a touch of the colour.
    /// Yellow is that pale already.
    public static func paper(_ id: ThemeID, color: RGB) -> RGB {
        guard id == .notebook, color != .yellow else { return color }
        func mix(_ part: Double, _ paper: Double) -> Double { part * 0.35 + paper * 0.65 }
        return RGB(red: mix(color.red, 1), green: mix(color.green, 0.99), blue: mix(color.blue, 0.96))
    }

    /// nil means the system font.
    public static func defaultFontName(_ id: ThemeID) -> String? {
        switch id {
        case .mac: nil
        case .realistic: "Bradley Hand"
        case .cartoon: "Chalkboard SE"
        case .notebook: "Noteworthy"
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
        let paper = luminance(color), ink = luminance(RGB(red: mix(color.red), green: mix(color.green), blue: mix(color.blue)))
        return (max(paper, ink) + 0.05) / (min(paper, ink) + 0.05)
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
