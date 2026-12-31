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

    /// The address would be written on every line of the link.
    func testAHugeLinkOverManyLinesIsPastedAsPlainText() throws {
        let address = "https://a.example/" + String(repeating: "a", count: 50_000)
        let html = "<a href=\"\(address)\">" + String(repeating: "a<br>", count: 1000) + "</a>"
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(html, forType: .html)
        XCTAssertLessThan(try XCTUnwrap(NotePasteboard.text(from: board)).utf8.count, 10_000, "without a plain text beside it")
        board.setString("plain", forType: .string)
        XCTAssertEqual(NotePasteboard.text(from: board), "plain")

        let link = try XCTUnwrap(URL(string: address)), text = String(repeating: "a\n", count: 1000)
        let rich = NSMutableAttributedString(string: text, attributes: [.link: link])
        rich.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 12), range: NSRange(location: 0, length: 1))
        XCTAssertTrue(RichText.repeatsLongLinks(NotePasteboard.lines(rich)))
        board.clearContents()
        board.setString("<b>a</b> <a href=\"https://b.example\">b</a>", forType: .html)
        XCTAssertEqual(NotePasteboard.text(from: board), "**a** [b](https://b.example)")
    }

    /// Images are small when they are shown, but can take a second each to open.
    func testImagesThatTakeLongLeaveTheAppTimeForOtherThings() throws {
        let view = NoteTextView(size: CGSize(width: 300, height: 300))
        var loaded: [String] = [], mayLoad = 3
        view.loadImage = { path, _ in
            (loaded, mayLoad) = (loaded + [path], mayLoad - 1)
            return NSImage(size: NSSize(width: 10, height: 10))
        }
        view.imagesMustWait = { _, _ in mayLoad <= 0 }
        let image = "![](Images/a.png)"
        view.replaceTextFromDisk(String(repeating: image, count: 5) + "\n" + String(repeating: image + "\n", count: 200))
        XCTAssertEqual(loaded.count, 3)
        XCTAssertNil(view.layout.image(at: 3 * 17))
        var turns = 0
        while view.hasWaitingImages, turns < 500 {
            (mayLoad, turns) = (3, turns + 1)
            view.loadWaitingImages()
        }
        // The line with the cursor is styled first, and then all of them.
        XCTAssertEqual(loaded.count, 3 + ImageBudget.mostImages, "each once, and no more than a note may show")
        XCTAssertNotNil(view.layout.image(at: 3 * 17))
        XCTAssertFalse(view.layout.image(at: 3 * 17) === view.layout.image(at: 4 * 17), "two images side by side stay two")
    }

    func testTheCacheSpreadsSlowImagesOut() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-images-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let images = folder.appending(path: "Notes/Images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        for name in ["a", "b"] { try Data(name.utf8).write(to: images.appending(path: name + ".png")) }
        let cache = NoteImageCache(store: NoteStore(folder: folder)), view = NoteTextView(size: CGSize(width: 300, height: 300))
        var now = 0.0, later: [(TimeInterval, @MainActor @Sendable () -> Void)] = []
        cache.clock = { now }
        cache.later = { later.append(($0, $1)) }
        cache.decode = { _ in
            now += 1
            return nil
        }
        view.loadImage = { [unowned cache] in cache.image($0, canBeSharp: $1) }
        view.imagesMustWait = { [unowned cache, unowned view] in cache.mustWait(for: $0, canBeSharp: $1, in: view) }
        view.replaceTextFromDisk("![](Images/a.png)\n![](Images/b.png)")
        XCTAssertEqual(now, 1, "one image, and then the rest of the app")
        XCTAssertTrue(view.hasWaitingImages)
        let first = later.removeFirst()
        first.1()
        XCTAssertEqual(later.first?.0 ?? 0, 2, accuracy: 0.01, "twice as long as it took")
        later.removeFirst().1()
        XCTAssertEqual(now, 2)
        XCTAssertFalse(view.hasWaitingImages)
        XCTAssertTrue(cache.mustWait(for: "Images/c.png", canBeSharp: { _ in true }, in: view))
    }

    /// Each blink of the cursor draws again.
    func testOnlyTheRuledLinesThatShowAreDrawn() {
        let view = NoteTextView(size: CGSize(width: 300, height: 300))
        var style = NoteStyle.standard
        style.theme = .notebook
        view.apply(style: style, color: .yellow)
        view.setFrameSize(NSSize(width: 300, height: 10_000_000))
        let all = view.ruledLines(in: NSRect(x: 0, y: 0, width: 300, height: 5000))
        XCTAssertEqual(all.first, view.textContainerOrigin.y + view.lineHeight - 1)
        XCTAssertEqual(all[1] - all[0], view.lineHeight)
        let part = NSRect(x: 0, y: 1000.5, width: 300, height: 100)
        XCTAssertEqual(view.ruledLines(in: part), all.filter { $0 + 1 > part.minY && $0 < part.maxY })
        XCTAssertLessThan(view.ruledLines(in: NSRect(x: 0, y: 9_000_000, width: 1, height: 20)).count, 3)
        XCTAssertTrue(view.ruledLines(in: NSRect(x: 0, y: 10_000_100, width: 1, height: 20)).isEmpty)
    }

    func testAWaitingImageIsRemovedAsAWhole() {
        let view = NoteTextView(size: CGSize(width: 300, height: 300))
        view.imagesMustWait = { _, _ in true }
        view.replaceTextFromDisk("a![](Images/a.png)")
        view.setSelectedRange(NSRange(location: view.length, length: 0))
        view.deleteBackward(nil)
        XCTAssertEqual(view.string, "a")
    }
}
