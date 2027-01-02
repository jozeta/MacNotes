import XCTest
@testable import MacNotesCore

final class ThemeTests: XCTestCase {
    func testStandardStyle() {
        let style = NoteStyle.standard
        XCTAssertEqual(style.theme, .mac)
        XCTAssertNil(style.fontName)
        XCTAssertEqual(style.fontSize, 14)
        XCTAssertEqual(style.shadow, .medium)
    }

    func testFontSizeIsKeptBetween10And36() {
        XCTAssertEqual(NoteStyle(fontSize: 5).fontSize, 10)
        XCTAssertEqual(NoteStyle(fontSize: 99).fontSize, 36)
        var style = NoteStyle.standard
        style.fontSize = 99
        XCTAssertEqual(style.fontSize, 36)
    }

    func testFontSizeIsKeptInRangeWhenDecoded() throws {
        let json = String(data: try JSONEncoder().encode(NoteStyle.standard), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"fontSize\":14"))
        let huge = json.replacingOccurrences(of: "\"fontSize\":14", with: "\"fontSize\":99")
        XCTAssertEqual(try JSONDecoder().decode(NoteStyle.self, from: Data(huge.utf8)).fontSize, 36)
    }

    func testColourPartsAreKeptBetween0And1() {
        XCTAssertEqual(RGB(red: -1, green: 2, blue: 0.5), RGB(red: 0, green: 1, blue: 0.5))
    }

    private let anyColors = NoteColors.presets.map(\.rgb)
        + [0x000000, 0xFFFFFF, 0x808080, 0xFF0000, 0x00FF00, 0x0000FF, 0x123456].map(RGB.init(hex:))

    /// Headings, boxes and links in the note's colour, on its paper and on the card of a list (WCAG 2.1 AA).
    func testAccentsAreReadableInLightAndDark() {
        for theme in ThemeID.allCases {
            for color in anyColors {
                for isDark in [false, true] {
                    let place = "\(theme) \(color) dark: \(isDark)"
                    for paper in [Theme.paper(theme, color: color, isDark: isDark), Theme.card(isDark: isDark)] {
                        let accent = Theme.accent(color, on: paper)
                        XCTAssertGreaterThanOrEqual(NoteColors.contrast(accent, paper), 4.5, place)
                    }
                    let paper = Theme.paper(theme, color: color, isDark: isDark)
                    XCTAssertGreaterThanOrEqual(NoteColors.textContrast(on: paper, opacity: 1), 4.5, place)
                }
            }
        }
    }

    func testAnAccentKeepsTheHueOfTheNote() {
        let blue = Theme.accent(RGB(hex: 0xA9D8F7), on: RGB(hex: 0xFFFFFF))
        let pink = Theme.accent(RGB(hex: 0xFFB3C7), on: RGB(hex: 0xFFFFFF))
        XCTAssertGreaterThan(blue.blue, blue.red + 0.3)
        XCTAssertGreaterThan(pink.red, pink.green + 0.3)
        let grey = Theme.accent(RGB(hex: 0xE4E4E8), on: RGB(hex: 0xFFFFFF))
        XCTAssertLessThan(abs(grey.red - grey.blue), 0.1, "grey stays grey")
    }

    func testOnlyMacNativeThemesFollowTheSystem() {
        for theme in ThemeID.allCases {
            let light = Theme.paper(theme, color: .yellow), dark = Theme.paper(theme, color: .yellow, isDark: true)
            XCTAssertEqual(light != dark, [.glass, .window, .widget, .list, .page].contains(theme), "\(theme)")
            if light != dark { XCTAssertFalse(NoteColors.textIsDark(on: dark)) }
        }
        XCTAssertFalse(NoteColors.textIsDark(on: Theme.paper(.slate, color: .yellow)))
        XCTAssertGreaterThan(NoteColors.textContrast(on: Theme.paper(.kraft, color: .yellow), opacity: 1), 14, "light paper")
    }

    func testDefaultFonts() {
        XCTAssertEqual(Theme.defaultFontName(.kraft), "Noteworthy")
        for theme in [ThemeID.glass, .window, .widget, .list, .page, .slate] { XCTAssertNil(Theme.defaultFontName(theme)) }
        XCTAssertNil(Theme.defaultFontName(.mac))
        XCTAssertEqual(Theme.defaultFontName(.realistic), "Bradley Hand")
        XCTAssertEqual(Theme.defaultFontName(.cartoon), "Chalkboard SE")
        XCTAssertEqual(Theme.defaultFontName(.notebook), "Noteworthy")
    }

    func testPresets() {
        XCTAssertEqual(NoteColors.presets.map(\.name), ["Yellow", "Pink", "Blue", "Green", "Orange", "Grey"])
        XCTAssertEqual(NoteColors.presets.map(\.rgb), [0xFFF5C9, 0xFFB3C7, 0xA9D8F7, 0xBFE8A4, 0xFFC987, 0xE4E4E8].map(RGB.init(hex:)))
    }

    func testTextIsDarkOnPresetsAndLightOnNearBlack() {
        for preset in NoteColors.presets {
            for theme in ThemeID.allCases where theme != .slate {
                XCTAssertTrue(NoteColors.textIsDark(on: Theme.paper(theme, color: preset.rgb)), preset.name)
            }
        }
        XCTAssertFalse(NoteColors.textIsDark(on: RGB(hex: 0x1B1B1B)))
    }

    func testNotebookPaperIsPaleAndOtherThemesUseTheColourItself() {
        for theme in [ThemeID.mac, .realistic, .cartoon, .glass, .window] {
            XCTAssertEqual(Theme.paper(theme, color: RGB(hex: 0x123456)), RGB(hex: 0x123456))
        }
        XCTAssertTrue(NoteColors.textIsDark(on: Theme.paper(.notebook, color: RGB(red: 0, green: 0, blue: 0))))
    }

    func testYellowIsTheSamePaleYellowInEveryThemeWithColouredPaper() {
        XCTAssertEqual(RGB.yellow, RGB(hex: 0xFFF5C9))
        for theme in [ThemeID.mac, .realistic, .cartoon, .notebook, .glass, .window] {
            XCTAssertEqual(Theme.paper(theme, color: .yellow), .yellow)
        }
    }

    func testEffectsAreKeptInRangeAndMissingInOlderSettings() throws {
        let old = Data(#"{"theme":"glass","fontSize":18,"shadow":"light"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(NoteStyle.self, from: old).effects, PaperEffects())
        let style = NoteStyle(theme: .glass, effects: PaperEffects(seeThrough: 0.8, shine: 0.1, blurs: false))
        XCTAssertEqual(try JSONDecoder().decode(NoteStyle.self, from: JSONEncoder().encode(style)), style)
        let wild = Data(#"{"seeThrough":7,"shine":-3}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PaperEffects.self, from: wild), PaperEffects(seeThrough: 1, shine: 0))
    }

    func testTextWrapsUnlessTurnedOffAlsoInSettingsSavedBeforeTheOption() throws {
        XCTAssertTrue(NoteStyle.standard.wrapsText)
        XCTAssertEqual(NoteStyle.standard.padding, .medium)
        let old = Data(#"{"theme":"cartoon","fontSize":18,"shadow":"light"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(NoteStyle.self, from: old), NoteStyle(theme: .cartoon, fontSize: 18, shadow: .light))
        let off = NoteStyle(wrapsText: false, padding: .large)
        XCTAssertEqual(try JSONDecoder().decode(NoteStyle.self, from: JSONEncoder().encode(off)), off)
    }

    func testTextIsReadableOnAnyColour() {
        // WCAG's formula, written out here so that the test does not lean on the code it checks.
        func luminance(_ color: RGB) -> Double {
            func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
        }
        var seed: UInt32 = 1
        func next() -> Double {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Double(seed >> 8) / Double(1 << 24)
        }
        for _ in 0..<1000 {
            let color = RGB(red: next(), green: next(), blue: next())
            let contrast = NoteColors.textIsDark(on: color) ? (luminance(color) + 0.05) / 0.05 : 1.05 / (luminance(color) + 0.05)
            XCTAssertGreaterThanOrEqual(contrast, 4.5, "\(color)")
        }
    }

    /// Faded text must still be readable: 4.5:1 for text, 3:1 for buttons (WCAG 2.1 AA).
    func testFadedTextIsReadable() {
        let grey = RGB(hex: 0x757575), red = RGB(hex: 0xD02020), night = RGB(hex: 0x1B1B1B)
        for color in NoteColors.presets.map(\.rgb) + [grey, red, night] {
            for minimum in [3, 4.5] {
                let opacity = NoteColors.textOpacity(0.5, on: color, contrast: minimum)
                XCTAssertGreaterThanOrEqual(NoteColors.textContrast(on: color, opacity: opacity), minimum, "\(color)")
                XCTAssertTrue((0.5...1).contains(opacity))
            }
        }
        XCTAssertEqual(NoteColors.textOpacity(0.9, on: .yellow, contrast: 4.5), 0.9, "enough already")
        XCTAssertEqual(NoteColors.textContrast(on: RGB(hex: 0xFFFFFF), opacity: 1), 21, accuracy: 0.01)
    }
}
