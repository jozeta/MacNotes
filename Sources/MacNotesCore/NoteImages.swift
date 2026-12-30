import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The images in notes. They are files in Notes/Images, and in the text as `![](Images/name.png)`.
public enum NoteImages {
    static let folderName = "Images"
    public static let maximumSize = 20_000_000
    /// Before it is saved: images on the clipboard are often not compressed.
    public static let maximumInput = 400_000_000
    /// Larger images are shown smaller, so that one cannot use up the memory.
    private static let maximumPixels = 2000
    /// A small file can hold an enormous image, which would take gigabytes to open.
    private static let maximumArea = 100_000_000
    private static let types: [(type: UTType, name: String)] = [
        (.png, "png"), (.jpeg, "jpg"), (.gif, "gif"), (.heic, "heic"),
    ]

    public enum Problem: Error, Equatable { case notAnImage, tooLarge }

    /// Whether a note may show this. Notes can come from other apps, so nothing outside the folder is ever read.
    static func isValid(_ path: String) -> Bool {
        path.range(of: #"\AImages/[A-Za-z0-9][A-Za-z0-9_-]*\.(png|jpg|jpeg|gif|heic)\z"#, options: .regularExpression) != nil
    }

    /// Whether `addImage` could have made it.
    static func isOwn(_ path: String) -> Bool {
        path.range(of: #"\AImages/[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9a-f]{8}\.(png|jpg|gif|heic)\z"#, options: .regularExpression) != nil
    }

    public static func paths(in text: String) -> [String] {
        // Most notes have none, and need not be parsed.
        guard text.contains("](\(folderName)/") else { return [] }
        return MarkdownStyler.spans(in: text).compactMap { if case .image(let path) = $0.kind { path } else { nil } }
    }

    public static func markdown(_ path: String) -> String { "![](\(path))" }

    /// The image, made smaller if it is very large.
    public static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        guard let area = area(source), area <= maximumArea else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// How many pixels an image says it has.
    private static func area(_ source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let (area, isTooLarge) = width.multipliedReportingOverflow(by: height)
        return isTooLarge ? .max : area
    }

    /// What to save: the data itself, or a PNG if notes do not use its type.
    fileprivate static func file(for data: Data) throws -> (data: Data, name: String) {
        guard data.count <= maximumInput else { throw Problem.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let area = area(source) else { throw Problem.notAnImage }
        guard area <= maximumArea else { throw Problem.tooLarge }
        guard let image = decode(data) else { throw Problem.notAnImage }
        let type = CGImageSourceGetType(source) as String?
        if let known = types.first(where: { $0.type.identifier == type }) {
            guard data.count <= maximumSize else { throw Problem.tooLarge }
            return (data, known.name)
        }
        let png = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw Problem.notAnImage
        }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw Problem.notAnImage }
        guard png.length <= maximumSize else { throw Problem.tooLarge }
        return (png as Data, "png")
    }
}

extension NoteStore {
    private var imagesFolder: URL { notesFolder.appending(path: NoteImages.folderName, directoryHint: .isDirectory) }

    /// Another app could have put a link in its place, which leads anywhere.
    private var imagesFolderIsReal: Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: imagesFolder.path)[.type] as? FileAttributeType
        return type == .typeDirectory
    }

    /// Saves an image at once, and returns its path for the text.
    public func addImage(_ data: Data) throws -> String {
        let file = try NoteImages.file(for: data)
        try FileManager.default.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
        guard imagesFolderIsReal else { throw CocoaError(.fileWriteNoPermission) }
        let name = "\(Self.day(currentDate))-\(Self.randomPart()).\(file.name)"
        try file.data.write(to: imagesFolder.appending(path: name), options: .withoutOverwriting)
        return "\(NoteImages.folderName)/\(name)"
    }

    public func imageData(_ path: String) -> Data? {
        guard NoteImages.isValid(path), imagesFolderIsReal else { return nil }
        return try? NoteFile.read(notesFolder.appending(path: path), limit: NoteImages.maximumSize)
    }

    /// Otherwise one that could not be read may use an image that seems to be unused.
    var allNotesAreReadable: Bool {
        unreadableEntries.isEmpty && !notices.contains { if case .unreadableFile = $0 { true } else { false } }
    }

    /// Whether every note there could be was read. Files that are not downloaded yet have names like ".a.md.icloud".
    private var allNotesAreHere: Bool {
        guard notices.isEmpty, unreadableEntries.isEmpty, !filesWereMissing,
              let names = try? FileManager.default.contentsOfDirectory(atPath: notesFolder.path) else { return false }
        return names.filter { $0.contains(".md") }.allSatisfy { name in knownContents[String(name.dropLast(3))] != nil }
    }

    /// Moves the images that were removed from their notes to the Trash. For the start, when nothing can be undone any more. New ones
    /// are kept for a day, and all if a note may be missing. Only files that this app named are its own to delete.
    public func removeUnusedImages() {
        guard allNotesAreHere, imagesFolderIsReal else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: imagesFolder, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            let path = "\(NoteImages.folderName)/\(file.lastPathComponent)"
            // A copied or synced file keeps its old dates, but not the one of when it came into the folder.
            let values = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
            let dates = [values?.addedToDirectoryDate, values?.contentModificationDate].compactMap(\.self)
            guard NoteImages.isOwn(path), let added = dates.max(), currentDate.timeIntervalSince(added) > 86400,
                  !notes.contains(where: { $0.text.contains(path) }) else { continue }
            try? discardFile(file)
        }
    }

    /// Deletes the images of a deleted note that no other note uses.
    func removeImages(onlyIn text: String) {
        let paths = Set(NoteImages.paths(in: text))
        guard !paths.isEmpty, imagesFolderIsReal else { return }
        for path in paths where !notes.contains(where: { $0.text.contains(path) }) {
            try? FileManager.default.removeItem(at: notesFolder.appending(path: path))
        }
    }
}
