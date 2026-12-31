import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

extension XCTestCase {
    /// Settings for one test only. Those of the test program are shared by the tests that run beside each other.
    func ownDefaults() -> UserDefaults {
        let name = "macnotes-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }
}

/// An app with notes and settings of its own.
@MainActor
class ExtrasTestCase: XCTestCase {
    var controller: AppController!
    var preferences: Preferences { controller.preferences }

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-extras-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder, defaults: ownDefaults())
        controller.alarmSound = nil
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    func note(_ text: String, _ change: (inout Note) -> Void = { _ in }) throws -> NoteWindowController {
        let frame = CGRect(x: 100, y: 300, width: 260, height: 240)
        let id = controller.store.create(text: text, color: .yellow, position: .desktop, frame: frame).id
        controller.store.update(id, change)
        controller.changed()
        let window = try XCTUnwrap(controller.windows[id])
        // Not as this Mac is set.
        window.reducesTransparency = { false }
        controller.changed()
        return window
    }

    func saved(_ note: NoteWindowController) -> Note { controller.store.notes.first { $0.id == note.id }! }
    func editor(_ note: NoteWindowController) throws -> NoteTextView {
        try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
    }
}

/// For limits of time: the Macs of GitHub are about three times slower.
let slowness = ProcessInfo.processInfo.environment["CI"] == nil ? 1 : 4
