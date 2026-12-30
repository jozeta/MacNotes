import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MacNotesCore

@MainActor
final class NoteImagesTests: XCTestCase {
    private func image(_ type: UTType = .png, side: Int = 4) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let data = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return data as Data
    }

    /// A valid black PNG of 12000 × 12000 pixels in a few kilobytes.
    private func enormousImage() throws -> Data {
        func bytes(_ number: Int) -> Data { withUnsafeBytes(of: UInt32(number).bigEndian) { Data($0) } }
        func chunk(_ name: String, _ content: Data) -> Data {
            let body = Data(name.utf8) + content
            var crc: UInt32 = 0xffff_ffff
            for byte in body {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
            }
            return bytes(content.count) + body + bytes(Int(~crc))
        }
        let side = 12_000, rows = Data(count: side * (1 + side / 8))
        // The checksum of zeros is simple: 1, and their number.
        let pixels = Data([0x78, 0x9c]) + (try (rows as NSData).compressed(using: .zlib) as Data) + bytes((rows.count % 65_521) << 16 | 1)
        return Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
            + chunk("IHDR", bytes(side) + bytes(side) + Data([1, 0, 0, 0, 0])) + chunk("IDAT", pixels) + chunk("IEND", Data())
    }

    func testOnlyImagesOfTheAppAreShown() {
        func kinds(_ text: String) -> [MarkdownSpan.Kind] { MarkdownStyler.spans(in: text).map(\.kind) }
        XCTAssertEqual(MarkdownStyler.spans(in: "a ![](Images/a-1.png)"), [
            MarkdownSpan(range: NSRange(location: 2, length: 19), kind: .image("Images/a-1.png")),
        ])
        XCTAssertEqual(kinds("![a cat](Images/a.jpg) **b**"), [.image("Images/a.jpg"), .bold, .symbol, .symbol])
        for path in [
            "https://e.org/a.png", "../a.png", "Images/../a.png", "Images/a/b.png", "/etc/a.png", "Images/.a.png",
            "Images/a.svg", "Images/a.png\n",
        ] {
            XCTAssertEqual(NoteImages.paths(in: "![](\(path))"), [], path)
        }
    }

    func testANoteWithOnlyAnImageHasATitle() {
        XCTAssertEqual(Note(id: "a", text: "![](Images/a.png)", created: .now, modified: .now).title, "Image")
        XCTAssertEqual(Note(id: "a", text: "", created: .now, modified: .now).title, "New note")
    }

    func testAnImageIsSavedAndReadBack() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), png = try image()
        let path = try store.addImage(png)
        XCTAssertTrue(NoteImages.isValid(path) && path.hasSuffix(".png"), path)
        XCTAssertEqual(store.imageData(path), png)
        XCTAssertTrue(try store.addImage(image(.tiff)).hasSuffix(".png"))
        XCTAssertTrue(try store.addImage(image(.jpeg)).hasSuffix(".jpg"))
        XCTAssertThrowsError(try store.addImage(Data("text".utf8))) { XCTAssertEqual($0 as? NoteImages.Problem, .notAnImage) }
        XCTAssertThrowsError(try store.addImage(Data(count: NoteImages.maximumInput + 1))) {
            XCTAssertEqual($0 as? NoteImages.Problem, .tooLarge)
        }
        XCTAssertEqual(NoteImages.decode(try image(side: 3000))?.width, 2000)
        let enormous = try enormousImage()
        XCTAssertLessThan(enormous.count, 100_000)
        XCTAssertNil(NoteImages.decode(enormous))
        XCTAssertThrowsError(try store.addImage(enormous)) { XCTAssertEqual($0 as? NoteImages.Problem, .tooLarge) }
        // Another app may only add files to the folder: a link must not lead out of it.
        let link = fixture.files.appending(path: "Images/link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixture.files.appending(path: path))
        XCTAssertNil(store.imageData("Images/link.png"))
    }

    func testAnImagesFolderThatIsALinkIsNotUsed() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let elsewhere = fixture.folder.appending(path: "elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fixture.files, withIntermediateDirectories: true)
        try image().write(to: elsewhere.appending(path: "a.png"))
        try FileManager.default.createSymbolicLink(at: fixture.files.appending(path: "Images"), withDestinationURL: elsewhere)
        XCTAssertNil(store.imageData("Images/a.png"))
        XCTAssertThrowsError(try store.addImage(image()))
        let id = store.create(text: "![](Images/a.png)", color: .yellow, position: .desktop).id
        store.trash(id)
        store.deletePermanently(id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: elsewhere.appending(path: "a.png").path))
    }

    func testAnImageIsDeletedWithTheLastNoteThatUsesIt() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore(), path = try store.addImage(image())
        let id = store.create(text: "![](\(path))", color: .yellow, position: .desktop).id
        let copy = try XCTUnwrap(store.duplicate(id)).id
        store.trash(id)
        store.deletePermanently(id)
        XCTAssertNotNil(store.imageData(path))
        store.trash(copy)
        XCTAssertNotNil(store.imageData(path), "it can still be restored")
        store.deletePermanently(copy)
        XCTAssertNil(store.imageData(path))
    }

    func testUnusedImagesAreDeletedAtTheStart() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        let used = try store.addImage(image()), unused = try store.addImage(image())
        store.create(text: "![](\(used))", color: .yellow, position: .desktop)
        store.removeUnusedImages()
        XCTAssertNotNil(store.imageData(unused), "it may belong to a note that another Mac is still sending")
        fixture.now = .now + 2 * 86400
        store.removeUnusedImages()
        XCTAssertNil(store.imageData(unused))
        XCTAssertNotNil(store.imageData(used))
        let other = fixture.files.appending(path: "Images/my own notes.txt")
        try Data("a".utf8).write(to: other)
        store.removeUnusedImages()
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path), "only what the app could have made")
    }

    func testUnusedImagesAreKeptWhenANoteMayBeMissing() throws {
        let fixture = StoreFixture(self), first = try fixture.loadedStore()
        let path = try first.addImage(image())
        let note = first.create(text: "![](\(path))", color: .yellow, position: .desktop)
        first.flush()
        fixture.now = .now + 2 * 86400
        let file = fixture.files.appending(path: note.id + ".md"), away = fixture.files.appending(path: "away")
        try FileManager.default.moveItem(at: file, to: away)

        let second = try fixture.loadedStore()
        second.removeUnusedImages()
        XCTAssertNotNil(second.imageData(path), "the library knows a note whose file is not there")

        try FileManager.default.removeItem(at: fixture.folder.appending(path: "library.json"))
        let placeholder = fixture.files.appending(path: ".\(note.id).md.icloud")
        try Data().write(to: placeholder)
        let third = try fixture.loadedStore()
        third.removeUnusedImages()
        XCTAssertNotNil(third.imageData(path), "a file that is not downloaded yet")

        try FileManager.default.removeItem(at: placeholder)
        let own = fixture.files.appending(path: "Images/holiday.png")
        try image().write(to: own)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: own.path)
        let fourth = try fixture.loadedStore()
        fourth.removeUnusedImages()
        XCTAssertNil(fourth.imageData(path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: own.path), "the user put it there")
    }

    func testAnOldImageThatJustArrivedIsKept() throws {
        let fixture = StoreFixture(self), store = try fixture.loadedStore()
        fixture.now = .now
        let path = try store.addImage(image())
        let old = [FileAttributeKey.modificationDate: Date(timeIntervalSince1970: 0), .creationDate: Date(timeIntervalSince1970: 0)]
        try FileManager.default.setAttributes(old, ofItemAtPath: fixture.files.appending(path: path).path)
        store.removeUnusedImages()
        XCTAssertNotNil(store.imageData(path))
    }

    func testAnImageThatIsTooLargeAfterConversionIsRefused() throws {
        let side = 2000, bytes = side * side * 8
        var noise = Data(count: bytes)
        noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, bytes) }
        let provider = try XCTUnwrap(CGDataProvider(data: noise as CFData))
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        let picture = try XCTUnwrap(CGImage(
            width: side, height: side, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: side * 8, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let tiff = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(tiff, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, picture, nil)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        let store = try StoreFixture(self).loadedStore()
        do {
            let path = try store.addImage(tiff as Data)
            XCTAssertNotNil(store.imageData(path), "what is saved can be shown")
        } catch { XCTAssertEqual(error as? NoteImages.Problem, .tooLarge) }
    }

    func testALargeUncompressedImageIsSavedSmaller() throws {
        let store = try StoreFixture(self).loadedStore(), tiff = try image(.tiff, side: 2600)
        XCTAssertGreaterThan(tiff.count, NoteImages.maximumSize)
        XCTAssertTrue(try store.addImage(tiff).hasSuffix(".png"))
    }

    func testAnImageIsKeptWhileANoteCannotBeRead() throws {
        let fixture = StoreFixture(self), path = try fixture.loadedStore().addImage(image())
        try fixture.write(Data([0xff, 0xfe, 0xff]), "broken")
        let store = try fixture.loadedStore()
        let id = store.create(text: "![](\(path))", color: .yellow, position: .desktop).id
        store.trash(id)
        store.deletePermanently(id)
        XCTAssertNotNil(store.imageData(path))
    }
}
