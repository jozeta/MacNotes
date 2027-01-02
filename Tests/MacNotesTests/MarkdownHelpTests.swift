import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class MarkdownHelpTests: XCTestCase {
    /// The help must not promise anything the editor does not do.
    func testEveryExampleIsStyledAsPromised() {
        XCTAssertEqual(Set(MarkdownHelp.examples.map(\.name)).count, MarkdownHelp.examples.count)
        for example in MarkdownHelp.examples {
            let kinds = MarkdownStyler.spans(in: example.markdown).map(\.kind)
            XCTAssertTrue(kinds.contains(example.kind), "\(example.name): \(kinds)")
        }
    }

    func testEverySupportedStyleIsExplained() {
        let kinds = MarkdownHelp.examples.map(\.kind)
        for kind in [
            MarkdownSpan.Kind.heading(1), .heading(2), .heading(3), .bold, .italic, .strikethrough, .highlight, .code, .bullet, .number,
            .checkbox(false), .checkbox(true), .link("https://example.com"), .noteLink("Shopping"),
        ] {
            XCTAssertTrue(kinds.contains(kind), "\(kind)")
        }
    }

    func testTheKeysAreTheOnesInTheMenus() throws {
        func item(_ title: String, in menu: NSMenu) -> NSMenuItem? {
            menu.items.lazy.compactMap { $0.title == title ? $0 : $0.submenu.flatMap { item(title, in: $0) } }.first
        }
        let menu = MainMenu.make()
        for (title, key) in [("Bold", "b"), ("Italic", "i"), ("Tick or Clear Checkbox", "\r"), ("Search Notes", "f"),
                             ("Paste as Plain Text", "v"), ("Fold or Unfold Note", "f"), ("Fit to Text", "t"), ("Highlight", "h")] {
            XCTAssertEqual(try XCTUnwrap(item(title, in: menu)).keyEquivalent, key)
        }
        XCTAssertNotNil(item("Markdown Help", in: menu))
    }

    /// Without a Dock icon the menu at the top is not visible, so the help must tell how to do without the mouse.
    func testKeysForTheNoteItselfAreExplained() {
        XCTAssertTrue(["⌥⌘M", "⌘W"].allSatisfy(MarkdownHelp.keys.map(\.0).contains))
    }

    func testTheHelpFitsOnASmallScreenAndScrollsWithTheKeyboard() throws {
        let window = MarkdownHelp.makeWindow()
        let scroll = try XCTUnwrap(window.contentView as? NSScrollView), content = try XCTUnwrap(scroll.documentView)
        scroll.layoutSubtreeIfNeeded()
        XCTAssertEqual(scroll.contentSize.height, 620)
        XCTAssertEqual(scroll.contentSize.width, content.frame.width, "nothing is cut off at the side")
        XCTAssertGreaterThanOrEqual(content.frame.height, content.fittingSize.height)
        let hidden = content.frame.height - 620
        XCTAssertGreaterThan(hidden, 0)
        XCTAssertTrue(window.makeFirstResponder(window.initialFirstResponder))
        XCTAssertTrue(window.firstResponder === scroll)
        let keys: [(NSEvent.SpecialKey, CGFloat)] = [
            (.downArrow, 40), (.upArrow, 0), (.upArrow, 0), (.end, hidden), (.home, 0), (.pageDown, hidden),
        ]
        for (key, top) in keys {
            let character = String(key.unicodeScalar)
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: 0))
            window.firstResponder?.keyDown(with: event)
            XCTAssertEqual(scroll.contentView.bounds.minY, top, "\(key)")
        }
    }
}
