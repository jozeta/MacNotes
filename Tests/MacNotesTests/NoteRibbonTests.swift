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

    /// The top left corner of each line of letters, from the note's top left corner.
    private func lines(_ note: NoteWindowController) throws -> [CGPoint] {
        note.content.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
        let container = try XCTUnwrap(view.textContainer), origin = view.textContainerOrigin
        view.layout.ensureLayout(for: container)
        var result: [CGPoint] = []
        view.layout.enumerateLineFragments(forGlyphRange: view.layout.glyphRange(for: container)) { fragment, _, _, glyphs, _ in
            let letter = view.layout.location(forGlyphAt: glyphs.location)
            let place = view.convert(NSPoint(x: origin.x + fragment.minX + letter.x, y: origin.y + fragment.minY), to: note.content)
            result.append(CGPoint(x: place.x, y: note.content.bounds.height - place.y))
        }
        return result
    }

    private let styles = [
        NoteStyle(theme: .notebook), NoteStyle(theme: .mac), NoteStyle(theme: .cartoon), NoteStyle(theme: .mac, padding: .extraLarge),
        NoteStyle(theme: .realistic, padding: .small),
    ]

    func testTextIsIndentedBesideTheRibbonAndNotPushedDown() throws {
        let text = "one\ntwo\nthree\nfour\nfive\nsix\nseven"
        let note = try note(label: nil)
        controller.setText(text, for: note.id)
        controller.changed()
        for style in styles {
            controller.preferences.noteStyle = style
            controller.change(note.id) { $0.label = nil }
            let plain = try lines(note)
            controller.change(note.id) { $0.label = "progress" }
            let beside = try lines(note), inner = try XCTUnwrap(note.content.ribbon?.inner)
            XCTAssertEqual(beside.map(\.y), plain.map(\.y), "\(style)")
            for (line, old) in zip(beside, plain) {
                XCTAssertGreaterThanOrEqual(line.x + line.y, inner, "\(style)")
                // No further than needed.
                XCTAssertLessThanOrEqual(line.x, max(old.x, inner + 12 - line.y) + 1, "\(style)")
            }
            XCTAssertEqual(beside.last?.x, plain.last?.x)
        }
    }

    func testALongFirstLineAndAPictureStayClearOfTheRibbon() throws {
        let note = try note()
        let view = try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
        view.loadImage = { _ in NSImage(size: NSSize(width: 800, height: 200)) }
        controller.setText("![](Images/a.png)\n" + String(repeating: "word ", count: 30), for: note.id)
        controller.changed()
        let inner = try XCTUnwrap(note.content.ribbon?.inner)
        for line in try lines(note) { XCTAssertGreaterThanOrEqual(line.x + line.y, inner) }
        let image = view.layout.imageRect(at: 0).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        XCTAssertGreaterThan(image.width, 100)
        XCTAssertLessThanOrEqual(image.maxX, view.bounds.width - 5)
    }

    func testALongWordGoesBelowTheRibbonInsteadOfBeingSplit() throws {
        let note = try note(size: CGSize(width: 260, height: 240)), text = "# Tvättstugebokning\nappointments"
        controller.change(note.id) { $0.setAlarm(.now + 90000) }
        controller.setText(text, for: note.id)
        controller.changed()
        for theme in ThemeID.allCases {
            controller.preferences.noteStyle = NoteStyle(theme: theme)
            controller.changed()
            controller.change(note.id) { $0.label = nil }
            let alarm = note.note.alarm
            controller.change(note.id) { $0.setAlarm(nil) }
            XCTAssertEqual(try lines(note).count, 2, "\(theme): it fits on a whole line")
            controller.change(note.id) {
                $0.label = "progress"
                $0.setAlarm(alarm)
            }
            XCTAssertEqual(try lines(note).count, 2, "\(theme)")
            let inner = try XCTUnwrap(note.content.ribbon?.inner)
            for line in try lines(note) { XCTAssertGreaterThanOrEqual(line.x + line.y, inner, "\(theme)") }
        }
    }

    func testAnEmptyLineBesideTheRibbonStaysWhereItIs() throws {
        let text = "Buy\n\nTvättstugebokningarna"
        let note = try note(size: CGSize(width: 200, height: 240), label: nil)
        controller.setText(text, for: note.id)
        controller.changed()
        let plain = try lines(note)
        controller.change(note.id) {
            $0.label = "progress"
            $0.setAlarm(.now + 90000)
        }
        let beside = try lines(note)
        XCTAssertEqual(beside[1].y, plain[1].y)
    }

    func testTheCursorIsNotUnderTheRibbonInAScrolledNote() throws {
        let note = try note(), view = try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
        controller.setText((1...40).map { "line \($0)" }.joined(separator: "\n"), for: note.id)
        controller.changed()
        note.content.layoutSubtreeIfNeeded()
        view.scrollRangeToVisible(NSRange(location: view.length, length: 0))
        let place = (view.string as NSString).range(of: "line 15").location
        view.scrollRangeToVisible(NSRange(location: place, length: 0))
        let line = try lines(note)[14]
        XCTAssertGreaterThanOrEqual(line.x + line.y, try XCTUnwrap(note.content.ribbon?.inner))
        XCTAssertLessThan(line.y, note.content.bounds.height)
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

// MARK: Room for the first line while the alarm rings

extension NoteRibbonTests {
    private func ring(_ note: NoteWindowController, _ rings: Bool = true) {
        controller.store.setAlarm(rings ? .now - 1 : nil, for: note.id)
        controller.changed()
        note.content.layoutSubtreeIfNeeded()
    }

    /// How much of the first line is below the visible part.
    private func hiddenPart(_ note: NoteWindowController) throws -> CGFloat {
        let view = try XCTUnwrap(note.content.scrollView.documentView as? NoteTextView)
        view.layout.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let line = view.layout.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil)
        return view.textContainerOrigin.y + line.maxY - note.content.scrollView.contentView.bounds.maxY
    }

    private func saved(_ note: NoteWindowController) -> CGRect? { controller.store.notes.first { $0.id == note.id }?.frame }

    func testALargeHeadingIsNotCutWhileASmallNoteRings() throws {
        for theme in ThemeID.allCases {
            for (size, padding) in [(14.0, NotePadding.medium), (36, .extraLarge)] {
                controller.preferences.noteStyle = NoteStyle(theme: theme, fontSize: size, padding: padding)
                let note = try note(size: FramePlacement.minimumSize), frame = note.panel.frame
                controller.setText("# Call\nthe garage", for: note.id)
                ring(note)
                XCTAssertLessThanOrEqual(try hiddenPart(note), 0.5, "\(theme) \(size)")
                XCTAssertEqual(note.panel.frame.maxY, frame.maxY, "the top stays")
                XCTAssertEqual(saved(note), frame)
                ring(note, false)
                XCTAssertEqual(note.panel.frame, frame)
                XCTAssertEqual(saved(note), frame)
                controller.hide(note.id)
            }
        }
    }

    func testANoteWithRoomKeepsItsSizeWhileItRings() throws {
        let note = try note(), frame = note.panel.frame
        ring(note)
        XCTAssertEqual(note.panel.frame, frame)
    }

    func testANoteMovedWhileItRingsKeepsItsOwnSize() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let note = try note(size: FramePlacement.minimumSize), frame = note.panel.frame
        ring(note)
        XCTAssertGreaterThan(note.panel.frame.height, frame.height)
        note.panel.setFrame(note.panel.frame.offsetBy(dx: 50, dy: -40), display: false)
        controller.places.commitMoves()
        XCTAssertEqual(saved(note), frame.offsetBy(dx: 50, dy: -40))
        ring(note, false)
        XCTAssertEqual(note.panel.frame, frame.offsetBy(dx: 50, dy: -40))
    }

    func testASizeChosenWhileItRingsStays() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let note = try note(size: FramePlacement.minimumSize)
        ring(note)
        let chosen = CGRect(x: 100, y: 200, width: 300, height: 320)
        note.panel.setFrame(chosen, display: false)
        controller.places.commitMoves()
        ring(note, false)
        XCTAssertEqual(note.panel.frame, chosen)
        XCTAssertEqual(saved(note), chosen)
    }

    func testAFoldedNoteThatRingsShowsItsHeadingAndFoldsAgain() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let note = try note(size: FramePlacement.minimumSize), frame = note.panel.frame
        note.toggleFold()
        ring(note)
        XCTAssertLessThanOrEqual(try hiddenPart(note), 0.5)
        ring(note, false)
        XCTAssertEqual(note.panel.frame, FramePlacement.folded(frame))
        note.toggleFold()
        XCTAssertEqual(note.panel.frame, frame)
        XCTAssertEqual(saved(note), frame)
    }

    func testANoteMadeWiderWhileItRingsKeepsItsOwnHeight() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let note = try note(size: FramePlacement.minimumSize), frame = note.panel.frame
        ring(note)
        var wider = note.panel.frame
        wider.size.width = 300
        note.panel.setFrame(wider, display: false)
        controller.places.commitMoves()
        ring(note, false)
        XCTAssertEqual(note.panel.frame, CGRect(x: frame.minX, y: frame.minY, width: 300, height: frame.height))
        XCTAssertEqual(saved(note), note.panel.frame)
    }

    func testAFoldedNoteOpenedOrMovedWhileItRingsKeepsItsOwnSize() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        for moves in [false, true] {
            let note = try note(size: FramePlacement.minimumSize), frame = note.panel.frame
            note.toggleFold()
            ring(note)
            let expected = moves ? frame.offsetBy(dx: 50, dy: -40) : frame
            if moves {
                note.panel.setFrame(note.panel.frame.offsetBy(dx: 50, dy: -40), display: false)
                controller.places.commitMoves()
            } else {
                note.toggleFold()
            }
            XCTAssertEqual(saved(note), expected)
            ring(note, false)
            XCTAssertEqual(note.panel.frame, moves ? FramePlacement.folded(expected) : expected)
            if moves { note.toggleFold() }
            XCTAssertEqual(note.panel.frame, expected)
        }
    }

    func testAFoldedNotePlacedElsewhereWhileItRingsFoldsThere() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let note = try note(size: FramePlacement.minimumSize), home = note.panel.frame.offsetBy(dx: 400, dy: 100)
        note.toggleFold()
        ring(note)
        note.place(at: home, on: controller.places.screens())
        XCTAssertLessThanOrEqual(try hiddenPart(note), 0.5)
        ring(note, false)
        XCTAssertEqual(note.panel.frame, FramePlacement.folded(home))
    }

    /// There it grows upwards.
    func testANoteAtTheBottomOfTheScreenGoesBackDownAfterItRang() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let note = try note(size: FramePlacement.minimumSize)
        let frame = CGRect(origin: CGPoint(x: 100, y: 0), size: FramePlacement.minimumSize)
        note.place(at: frame, on: controller.places.screens())
        ring(note)
        XCTAssertGreaterThan(note.panel.frame.maxY, frame.maxY)
        var wider = note.panel.frame
        wider.size.width = 300
        note.panel.setFrame(wider, display: false)
        controller.places.commitMoves()
        ring(note, false)
        XCTAssertEqual(note.panel.frame, CGRect(x: 100, y: 0, width: 300, height: frame.height))
        XCTAssertEqual(saved(note), note.panel.frame)
    }

    func testANoteMovedToAHigherDisplayWhileItRingsStaysInSight() throws {
        controller.preferences.noteStyle = NoteStyle(fontSize: 36)
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        controller.places.screens = { [screen] }
        let note = try note(size: FramePlacement.minimumSize)
        note.place(at: CGRect(origin: CGPoint(x: 100, y: 0), size: FramePlacement.minimumSize), on: [screen])
        ring(note)
        // How much it grows depends on the fonts of the Mac. The strip is in sight as it is now, but not at its own size.
        let top = note.panel.frame.maxY - 16
        XCTAssertGreaterThan(top, FramePlacement.minimumSize.height - FramePlacement.stripHeight / 2)
        let screens = [screen, CGRect(x: 1200, y: top, width: 1200, height: 800)]
        controller.places.screens = { screens }
        note.panel.setFrame(note.panel.frame.offsetBy(dx: 1300, dy: 0), display: false)
        controller.places.commitMoves()
        ring(note, false)
        XCTAssertEqual(note.panel.frame.size, FramePlacement.minimumSize)
        XCTAssertEqual(note.panel.frame.minX, 1400, "on the display it was moved to")
        XCTAssertEqual(FramePlacement.visible(note.panel.frame, screens: screens), note.panel.frame)
        XCTAssertEqual(saved(note), note.panel.frame)
    }
}
