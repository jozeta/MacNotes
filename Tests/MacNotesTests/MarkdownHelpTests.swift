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
}
