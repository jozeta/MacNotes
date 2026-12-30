import AppKit
import MacNotesCore
import XCTest
@testable import MacNotes

@MainActor
final class NoteRibbonTests: XCTestCase {
    private var controller: AppController!
    private var style = NoteStyle.standard

    override func setUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-ribbon-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        controller = AppController(folder: folder)
        controller.alarmSound = nil
        controller.places.screens = { [CGRect(x: 0, y: 0, width: 1200, height: 800)] }
        style = controller.preferences.noteStyle
        try controller.store.load()
    }

    override func tearDown() async throws {
        controller.preferences.noteStyle = style
        controller.store.notes.map(\.id).forEach(controller.store.trash)
        controller.changed()
    }

    private func note(size: CGSize = CGSize(width: 260, height: 240), label: String? = "progress") throws -> NoteWindowController {
        let id = controller.store.create(
            text: "a", color: .yellow, position: .desktop, frame: CGRect(origin: CGPoint(x: 100, y: 300), size: size)).id
        controller.change(id) { $0.label = label }
        let note = try XCTUnwrap(controller.windows[id])
        note.content.layoutSubtreeIfNeeded()
        return note
    }

    func testTheHideButtonStaysWhenTheRibbonGoes() throws {
        let note = try note(), strip = note.content.strip
        for _ in 0..<2 {
            XCTAssertNotNil(strip.hideButton.superview)
            note.content.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(strip.hideButton.convert(NSPoint.zero, to: strip).x, 130)
            controller.change(note.id) { $0.label = nil }
            note.content.layoutSubtreeIfNeeded()
            XCTAssertNotNil(strip.hideButton.superview)
            XCTAssertNotNil(strip.menuButton.superview)
            XCTAssertLessThan(strip.hideButton.convert(NSPoint.zero, to: strip).x, 30)
            controller.change(note.id) { $0.label = "done" }
        }
        note.toggleFold()
        XCTAssertNotNil(strip.hideButton.superview)
    }

    func testTheTextStaysClearWhenTheStyleChanges() throws {
        let note = try note(), textView = try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
        let styles = [NoteStyle(theme: .notebook), NoteStyle(theme: .mac), NoteStyle(theme: .mac, padding: .extraLarge),
                      NoteStyle(theme: .mac, padding: .small)]
        for style in styles {
            controller.preferences.noteStyle = style
            controller.changed()
            note.content.layoutSubtreeIfNeeded()
            let top = note.content.bounds.height - note.content.scrollView.frame.maxY
            let start = textView.textStart
            XCTAssertGreaterThanOrEqual(start.x + start.y + top, note.content.ribbon?.inner ?? .infinity, "\(style)")
        }
    }

    func testASmallRingingNoteStillShowsText() throws {
        for padding in NotePadding.allCases {
            controller.preferences.noteStyle = NoteStyle(padding: padding)
            let note = try note(size: FramePlacement.minimumSize)
            controller.store.setAlarm(.now - 1, for: note.id)
            controller.changed()
            note.content.layoutSubtreeIfNeeded()
            XCTAssertFalse(note.content.ringingBar.isHidden)
            XCTAssertGreaterThanOrEqual(note.content.scrollView.frame.height, 18, "\(padding)")
            let snooze = note.content.ringingBar.snoozeButton
            // What is visible: the frame has empty edges in some versions of macOS.
            let visible = snooze.alignmentRect(forFrame: snooze.frame).insetBy(dx: 1, dy: 1)
            for corner in [NSPoint(x: visible.minX, y: visible.minY), NSPoint(x: visible.minX, y: visible.maxY)] {
                let hit = note.content.hitTest(note.content.convert(corner, from: snooze.superview))
                XCTAssertTrue(hit === snooze, "\(padding): \(String(describing: hit))")
            }
            controller.hide(note.id)
        }
    }

    func testAClickBesideTheRibbonIsForTheText() throws {
        let note = try note()
        controller.store.setAlarm(.now + 3600, for: note.id)
        controller.changed()
        note.content.layoutSubtreeIfNeeded()
        let hit = note.content.hitTest(NSPoint(x: 180, y: note.content.bounds.height - 50))
        XCTAssertTrue(hit === note.content.scrollView.documentView, "\(String(describing: hit))")
        XCTAssertTrue(note.content.hitTest(NSPoint(x: 35, y: note.content.bounds.height - 35)) === note.content.ribbonView)
    }

    func testAFoldedNoteAlwaysHasRoomForItsTitle() {
        let strip = NoteStrip(), label = NoteLabel(name: "Waiting for an answer from them", color: .yellow)
        strip.ribbon = NoteRibbon(label: label, alarm: "Thu 31 Dec 18:30", isRinging: false)
        strip.title = "Shopping"
        let place = (strip.labelText as NSString).range(of: "Shopping").location
        XCTAssertNotEqual(place, NSNotFound)
        XCTAssertLessThanOrEqual(place, 18, strip.labelText)
        XCTAssertTrue(strip.labelText.hasSuffix("⏰ Thu 31 Dec 18:30"), strip.labelText)
    }

    func testNewNoteFromClipboardKeepsTheImagesThatWork() {
        let small = Data([1]), large = Data([2])
        let result = AppController.adding([small, large, small]) { data in
            if data == large { throw NoteImages.Problem.tooLarge }
            return "Images/a.png"
        }
        XCTAssertEqual(result.paths.count, 2)
        XCTAssertEqual(result.problem as? NoteImages.Problem, .tooLarge)
    }
}
