import Foundation

public enum ThemeID: String, Codable, CaseIterable, Sendable {
    case mac, realistic, cartoon, notebook
}

public enum ShadowStrength: String, Codable, CaseIterable, Sendable {
    case none, light, medium, strong
}

/// An sRGB colour with parts from 0 to 1.
public struct RGB: Codable, Equatable, Sendable {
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

public struct NoteStyle: Codable, Equatable, Sendable {
    public static let fontSizes = 10.0...36.0
    public static let standard = NoteStyle()

    public var theme: ThemeID
    public var color: RGB
    /// nil means the theme's own font.
    public var fontName: String?
    public var fontSize: Double { didSet { fontSize = Self.clamped(fontSize) } }
    public var shadow: ShadowStrength

    public init(
        theme: ThemeID = .mac, color: RGB = NoteColors.presets[0].rgb, fontName: String? = nil,
        fontSize: Double = 14, shadow: ShadowStrength = .medium
    ) {
        self.theme = theme
        self.color = color
        self.fontName = fontName
        self.fontSize = Self.clamped(fontSize)
        self.shadow = shadow
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            theme: try values.decode(ThemeID.self, forKey: .theme),
            color: try values.decode(RGB.self, forKey: .color),
            fontName: try values.decodeIfPresent(String.self, forKey: .fontName),
            fontSize: try values.decode(Double.self, forKey: .fontSize),
            shadow: try values.decode(ShadowStrength.self, forKey: .shadow)
        )
    }

    private static func clamped(_ size: Double) -> Double { min(max(size, fontSizes.lowerBound), fontSizes.upperBound) }
}

public enum Theme {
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
        ("Yellow", RGB(hex: 0xFFE677)), ("Pink", RGB(hex: 0xFFB3C7)), ("Blue", RGB(hex: 0xA9D8F7)),
        ("Green", RGB(hex: 0xBFE8A4)), ("Orange", RGB(hex: 0xFFC987)), ("Grey", RGB(hex: 0xE4E4E8)),
    ]

    /// Whether black text has a better contrast than white on the colour (WCAG 2 relative luminance).
    public static func textIsDark(on color: RGB) -> Bool {
        let luminance = 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
    }

    private static func linear(_ part: Double) -> Double {
        part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }
}
