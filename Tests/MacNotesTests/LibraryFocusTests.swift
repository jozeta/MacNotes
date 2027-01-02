import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// Where the keyboard goes in the library, in a window that is never shown.
@MainActor
final class LibraryFocusTests: ExtrasTestCase {
    private func library(_ filter: NoteStore.Filter = .all) async throws -> (model: LibraryModel, window: NSWindow) {
        for index in 0..<3 { controller.store.create(text: "- [ ] note \(index)", color: .yellow, position: .desktop) }
        let model = LibraryModel(store: controller.store, actions: controller)
        model.filter = filter
        let window = LibraryWindow.make(model: model)
        try await settle(window)
        return (model, window)
    }

    /// SwiftUI moves the keyboard a little later.
    private func settle(_ window: NSWindow) async throws {
        for _ in 0..<5 * slowness {
            try await Task.sleep(for: .milliseconds(60))
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    /// The list of open tasks is such a view too, so the one on the left.
    private func sidebar(of window: NSWindow) throws -> NSOutlineView {
        func all(_ view: NSView) -> [NSOutlineView] { (view as? NSOutlineView).map { [$0] } ?? view.subviews.flatMap(all) }
        let lists = window.contentView.map(all) ?? []
        return try XCTUnwrap(lists.min { $0.convert(NSPoint.zero, to: nil).x < $1.convert(NSPoint.zero, to: nil).x })
    }

    func testSearchingAgainGoesBackToTheSearchField() async throws {
        let (model, window) = try await library()
        model.startSearching()
        try await settle(window)
        XCTAssertTrue(window.firstResponder is NSText, "\(String(describing: window.firstResponder))")
        model.query = "note 1"
        window.makeFirstResponder(try sidebar(of: window))
        try await settle(window)
        XCTAssertFalse(window.firstResponder is NSText)
        model.startSearching()
        try await settle(window)
        XCTAssertTrue(window.firstResponder is NSText, "\(String(describing: window.firstResponder))")
        XCTAssertEqual(model.query, "note 1")
        XCTAssertTrue(model.isSearching)
    }

    func testTheNotesGetTheKeyboardOnlyWhenTheLibraryOpens() async throws {
        for first in [NoteStore.Filter.all, .tasks, .trash] {
            let (model, window) = try await library(first)
            let sidebar = try sidebar(of: window)
            if first == .all { XCTAssertFalse(window.firstResponder === sidebar || window.firstResponder === window, "the grid has it") }
            window.makeFirstResponder(sidebar)
            for filter in [NoteStore.Filter.tasks, .onScreen, .hidden, .all] {
                model.filter = filter
                try await settle(window)
                XCTAssertTrue(window.firstResponder === sidebar, "\(first), \(filter): \(String(describing: window.firstResponder))")
            }
        }
    }

    func testTheNotesGetTheKeyboardBackAfterAnEmptyList() async throws {
        let (model, window) = try await library()
        let sidebar = try sidebar(of: window)
        for hasSidebar in [false, true] {
            if hasSidebar { window.makeFirstResponder(sidebar) }
            try await settle(window)
            model.condition.hasAlarm = true
            try await settle(window)
            XCTAssertNotNil(model.emptyState)
            model.condition.hasAlarm = false
            try await settle(window)
            let first = window.firstResponder
            XCTAssertEqual(first === sidebar, hasSidebar, "\(String(describing: first))")
            XCTAssertFalse(first === window, "nothing has the keyboard")
        }
    }
}
