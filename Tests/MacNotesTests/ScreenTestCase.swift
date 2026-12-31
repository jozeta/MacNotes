import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

/// An app with displays that the test connects and disconnects.
@MainActor
class ScreenTestCase: XCTestCase {
    let builtIn = CGRect(x: 0, y: 0, width: 1400, height: 800), external = CGRect(x: 1400, y: 0, width: 1900, height: 1000)
    let home = CGRect(x: 2000, y: 500, width: 260, height: 240)

    let chosen = CGRect(x: 100, y: 100, width: 260, height: 240)

    var controller: AppController!
    var folder: URL!
    /// What the app wants to do when the displays have settled.
    var waiting: [() -> Void] = []

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-screens-\(UUID().uuidString)")
        self.folder = folder
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder, defaults: ownDefaults())
        waiting = []
        // The mouse of whoever uses this Mac meanwhile must not count.
        controller.places.isMouseDown = { false }
        controller.places.later = { [unowned self] in waiting.append($0) }
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    func connect(_ displays: CGRect...) {
        controller.places.screens = { displays }
        controller.places.displays = { displays }
    }

    /// The displays when the app starts.
    func start(_ displays: CGRect...) {
        controller.places.screens = { displays }
        controller.places.displays = { displays }
        controller.places.start()
    }

    func settle() {
        let steps = waiting
        waiting = []
        steps.forEach { $0() }
    }

    func note(at frame: CGRect) -> String {
        let id = controller.store.create(text: "a", color: .yellow, position: .desktop, frame: frame).id
        controller.store.update(id) { $0.displays = controller.places.current }
        controller.changed()
        return id
    }

    func stored(_ id: String) -> CGRect? { controller.store.notes.first { $0.id == id }?.frame }
}
