import MacNotesCore
import XCTest
@testable import MacNotes

/// Notes made to use up the memory. They can come from a web page, a file or another app.
@MainActor
final class HostileNoteTests: XCTestCase {
    private func images(_ count: Int, of size: CGFloat) -> (shown: Int, loaded: Int) {
        let view = NoteTextView(size: CGSize(width: 300, height: 300))
        var loaded = 0
        view.loadImage = { _, _ in
            loaded += 1
            return NSImage(size: NSSize(width: size, height: size))
        }
        view.replaceTextFromDisk((0..<count).map { "![](Images/a\($0).png)" }.joined(separator: "\n"))
        let first = (0..<count).filter { view.layout.image(at: ("![](Images/a.png)\n".utf16.count + 1) * $0) != nil }.count
        // A change of one line must not start counting again.
        view.setSelectedRange(NSRange(location: view.length, length: 0))
        view.insertText("\n![](Images/more.png)", replacementRange: view.selectedRange())
        XCTAssertEqual(view.layout.image(at: view.length - 3) != nil, first == count)
        return (first, loaded)
    }

    func testANoteShowsALimitedNumberOfImages() {
        // Names of the same length.
        XCTAssertEqual(images(10, of: 10).shown, 10)
        let many = NoteTextView(size: CGSize(width: 300, height: 300))
        var loaded = 0
        many.loadImage = { _, _ in
            loaded += 1
            return nil
        }
        many.replaceTextFromDisk(String(repeating: "![](Images/a.png)\n", count: 5000))
        // The text can be styled a few times.
        XCTAssertLessThanOrEqual(loaded, 3 * ImageBudget.mostImages, "also images that cannot be shown")
    }

    func testANoteShowsALimitedNumberOfPixels() throws {
        // 4 million each.
        let result = images(10, of: 2000)
        XCTAssertEqual(result.shown, 10)
        let view = NoteTextView(size: CGSize(width: 300, height: 300))
        let large = NSImage(size: NSSize(width: 2000, height: 2000))
        view.loadImage = { _, canBeSharp in canBeSharp(4_000_000) ? large : ImageBudget.lessSharp(large) }
        view.replaceTextFromDisk(String(repeating: "![](Images/a.png)\n", count: 60))
        let shown = (0..<60).compactMap { view.layout.image(at: 18 * $0)?.image }
        XCTAssertEqual(shown.count, 60, "the last ones are less sharp, but there")
        XCTAssertEqual(shown.last?.size, NSSize(width: 2000, height: 2000), "and as large on the note")
        // Visiting a line must not change its image.
        view.restyle(NSRange(location: 0, length: 17))
        view.restyle(NSRange(location: 18 * 59, length: 17))
        XCTAssertEqual(view.layout.image(at: 0).map { ImageBudget.pixels(of: $0.image) }, 4_000_000, "the first stays sharp")
        XCTAssertLessThan(try XCTUnwrap(view.layout.image(at: 18 * 59).map { ImageBudget.pixels(of: $0.image) }), 1_000_000)
        XCTAssertLessThanOrEqual(shown.map(ImageBudget.pixels).reduce(0, +), ImageBudget.mostPixels)
    }

    func testAnImageThatCannotBeReadIsTriedOnceUntilItChanges() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-images-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let images = folder.appending(path: "Notes/Images"), file = images.appending(path: "a.png")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try Data("no image".utf8).write(to: file)
        let store = NoteStore(folder: folder), cache = NoteImageCache(store: store)
        var decoded = 0
        cache.decode = {
            decoded += 1
            return NoteImages.decode($0)
        }
        for _ in 0..<5 { XCTAssertNil(cache.image("Images/a.png")) }
        XCTAssertEqual(decoded, 1)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let png = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:])
        try XCTUnwrap(png).write(to: file)
        XCTAssertNotNil(cache.image("Images/a.png"))
        XCTAssertNotNil(cache.image("Images/a.png"))
        XCTAssertEqual(decoded, 2)
        // A note with many is styled again and again.
        let small = cache.image("Images/a.png") { _ in false }
        XCTAssertNotNil(small)
        XCTAssertTrue(cache.image("Images/a.png") { _ in false } === small)
        XCTAssertEqual(ImageBudget.pixels(of: try XCTUnwrap(cache.image("Images/a.png"))), 16, "sharp where there is room")
        XCTAssertEqual(decoded, 2)
        try FileManager.default.removeItem(at: file)
        XCTAssertNil(cache.image("Images/a.png"))
    }

    /// Formatted text repeats the address for each part of a link.
    func testAHugeLinkIsNotCopiedAsFormattedText() {
        let board = NSPasteboard(name: NSPasteboard.Name("macnotes-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let text = "[" + String(repeating: "**x**y", count: 2000) + "](https://a.example/" + String(repeating: "a", count: 5000) + ")"
        NotePasteboard.write(text, to: board)
        XCTAssertEqual(board.string(forType: .string), text)
        XCTAssertNil(board.data(forType: .rtf))
        XCTAssertLessThan(board.string(forType: .html)?.utf8.count ?? 0, 200_000)
        NotePasteboard.write("**a** [b](https://b.example)", to: board)
        XCTAssertNotNil(board.data(forType: .rtf))
    }

    /// Another app that changes files all the time must leave the app time for other things.
    func testReloadsThatTakeLongAreSpreadOut() {
        var pause = ReloadPause()
        XCTAssertNil(pause.wait(at: 100))
        pause.finished(from: 100, to: 100.01)
        XCTAssertNil(pause.wait(at: 100.02), "a short one costs nothing")
        pause.finished(from: 101, to: 102)
        XCTAssertEqual(try XCTUnwrap(pause.wait(at: 103)), 9, accuracy: 0.001)
        XCTAssertNil(pause.wait(at: 112))
    }
}
