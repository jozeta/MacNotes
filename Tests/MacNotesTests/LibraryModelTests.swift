import AppKit
import MacNotesCore
import SwiftUI
import XCTest
@testable import MacNotes

/// Does what the app does to the store, without windows.
@MainActor
private final class Actions: LibraryActions {
    let store: NoteStore
    var opened: [String] = []
    init(store: NoteStore) { self.store = store }
    func open(_ id: String) { opened.append(id); store.show(id) }
    func hide(_ id: String) { store.hide(id) }
    func trash(_ id: String) { store.trash(id) }
    func restore(_ id: String) { store.restore(id) }
    func duplicate(_ id: String) { store.duplicate(id) }
    func deletePermanently(_ id: String) { store.deletePermanently(id) }
    func newNote() { store.create(color: .yellow, position: .desktop) }
    func setPinned(_ isPinned: Bool, _ id: String) { store.update(id) { $0.isPinned = isPinned } }
    func tick(_ task: NoteTask, in id: String) { store.tick(task, in: id) }
}

@MainActor
final class LibraryModelTests: XCTestCase {
    private var store: NoteStore!
    private var actions: Actions!
    private var model: LibraryModel!
    /// Newest first, the order they are shown in.
    private var ids: [String] = []

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-library-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        store = NoteStore(folder: folder) { time += 1; return time }
        try store.load()
        ids = (1...7).map { store.create(text: "Note \($0)", color: .yellow, position: .desktop).id }.reversed()
        actions = Actions(store: store)
        model = LibraryModel(store: store, actions: actions)
        model.columns = 3
    }

    func testArrowKeysMoveThroughTheGrid() {
        model.move(.right)
        XCTAssertEqual(model.selection, ids[0])
        for (direction, expected) in [
            (MoveCommandDirection.left, 0), (.right, 1), (.down, 4), (.down, 6), (.down, 6), (.right, 6), (.up, 3), (.left, 2), (.up, 2),
        ] {
            model.move(direction)
            XCTAssertEqual(model.selection, ids[expected], "\(direction)")
        }
    }

    func testOpeningShowsTheNoteUnlessItIsInTheTrash() {
        store.hide(ids[1])
        model.selection = ids[1]
        model.openSelected()
        XCTAssertEqual(store.notes(in: .onScreen).count, 7)
        store.trash(ids[1])
        model.filter = .trash
        model.selection = ids[1]
        model.openSelected()
        XCTAssertEqual(actions.opened, [ids[1]])
    }

    func testDeleteMovesToTheTrashAndSelectsTheNextNote() {
        model.selection = ids[2]
        model.deleteSelected()
        XCTAssertEqual(store.notes(in: .trash).map(\.id), [ids[2]])
        XCTAssertEqual(model.selection, ids[3])
        model.selection = ids[6]
        model.deleteSelected()
        XCTAssertEqual(model.selection, ids[5])
    }

    func testDeletingInTheTrashAsksFirst() {
        store.trash(ids[0])
        model.filter = .trash
        model.selection = ids[0]
        model.deleteSelected()
        XCTAssertEqual(store.notes.count, 7)
        XCTAssertEqual(model.noteToDelete?.id, ids[0])
        model.confirmDeletion()
        XCTAssertEqual(store.notes.count, 6)
        XCTAssertNil(model.noteToDelete)
    }

    func testANoteThatIsNotShownIsNotSelected() {
        model.selection = ids[0]
        model.query = "note 3"
        XCTAssertEqual(model.notes.map(\.id), [ids[4]])
        model.deleteSelected()
        model.openSelected()
        XCTAssertTrue(store.notes(in: .trash).isEmpty)
        XCTAssertEqual(actions.opened, [])
        model.selectFirst()
        XCTAssertEqual(model.selection, ids[4])
    }

    func testEmptyStates() {
        XCTAssertNil(model.emptyState)
        model.query = "zebra"
        XCTAssertEqual(model.emptyState?.title, "No Results for “zebra”")
        model.query = ""
        model.filter = .trash
        XCTAssertEqual(model.emptyState?.title, "Trash Is Empty")
        model.filter = .hidden
        XCTAssertEqual(model.emptyState?.title, "No Hidden Notes")
        ids.forEach(store.trash)
        model.filter = .all
        XCTAssertEqual(model.emptyState?.title, "No Notes Yet")
    }

    func testNoticesInPlainWords() {
        XCTAssertNil(LibraryModel.message(for: .saveFailed(noteID: "a", message: "x"))) // shown on the note itself
        XCTAssertEqual(
            LibraryModel.message(for: .unreadableFile("a.md")),
            "“a.md” could not be read as text or is larger than 10 MB, so it is not shown here. It has not been changed.")
        XCTAssertNotNil(LibraryModel.message(for: .libraryReset))
        XCTAssertNotNil(LibraryModel.message(for: .notesFolderMissing))
    }

    func testTheKeyboardWorksInTheWindow() async throws {
        let window = LibraryWindow.make(model: model)
        window.setFrame(CGRect(x: 100, y: 100, width: 820, height: 560), display: true)
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        func press(_ code: UInt16, _ characters: String) async throws {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                window.sendEvent(NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
            }
            try await Task.sleep(for: .milliseconds(80))
        }
        XCTAssertEqual(window.title, "All Notes")
        try await press(124, "\u{F703}")
        XCTAssertEqual(model.selection, ids[0])
        try await press(124, "\u{F703}")
        XCTAssertEqual(model.selection, ids[1])
        try await press(36, "\r")
        XCTAssertEqual(actions.opened, [ids[1]])
        try await press(51, "\u{7F}")
        XCTAssertEqual(store.notes(in: .trash).map(\.id), [ids[1]])
    }

    func testPinningAndFiltering() {
        model.togglePin(store.notes[0])
        XCTAssertEqual(model.notes.first?.id, ids.last)
        model.condition.hasAlarm = true
        XCTAssertEqual(model.emptyState?.title, "No Matching Notes")
        model.condition = NoteCondition()
        XCTAssertEqual(model.notes.count, 7)
    }

    func testADeletedLabelNoLongerFilters() {
        var labels = [NoteLabel(id: "own", name: "Own", color: .yellow)]
        model = LibraryModel(store: store, actions: actions) { labels }
        store.update(ids[0]) { $0.label = "own" }
        model.condition.label = "own"
        XCTAssertEqual(model.notes.map(\.id), [ids[0]])
        labels = []
        XCTAssertEqual(model.notes.count, 7)
        XCTAssertTrue(model.condition.isEmpty)
    }

    func testOpenTasks() throws {
        model.filter = .tasks
        XCTAssertEqual(model.emptyState?.title, "No Open Tasks")
        store.setText("- [ ] a\n- [ ] b", for: ids[2])
        XCTAssertEqual(model.count(of: .tasks), 2)
        let note = try XCTUnwrap(model.notes.first)
        model.tick(note.openTasks[0], in: note)
        XCTAssertEqual(model.count(of: .tasks), 1)
    }

    func testManyUnreadableFilesAreOneMessage() {
        let few = (0..<3).map { StoreNotice.unreadableFile("\($0).md") }, many = (0..<4).map { StoreNotice.unreadableFile("\($0).md") }
        XCTAssertEqual(LibraryModel.messages(for: [.libraryReset] + few).count, 4)
        XCTAssertEqual(LibraryModel.messages(for: many + [.notesFolderMissing]), [
            "4 files could not be read as text or are larger than 10 MB, so they are not shown here. They have not been changed.",
            LibraryModel.message(for: .notesFolderMissing)
        ])
        let most = (0..<1000).map { StoreNotice.unreadableFile("\($0).md") }
        XCTAssertTrue(LibraryModel.messages(for: most)[0].hasPrefix("At least 1000 files"))
    }
}
