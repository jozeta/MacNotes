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
    static func isOwn(_ path: String) -> Bool { path.range(of: #"\A"# + ownPath + #"\z"#, options: .regularExpression) != nil }
    static let ownPath = #"Images/[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9a-f]{8}\.(png|jpg|gif|heic)"#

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

    /// Saves an image at once, and returns its path for the text.
    public func addImage(_ data: Data) throws -> String {
        let file = try NoteImages.file(for: data)
        let name = "\(Self.day(currentDate))-\(Self.randomPart()).\(file.name)"
        try openNotes(create: true).folder(NoteImages.folderName, create: true).add(file.data, as: name)
        return "\(NoteImages.folderName)/\(name)"
    }

    /// The folder and the name of an image that a note may show.
    private func place(of path: String) -> (folder: OpenFolder, name: String)? {
        guard NoteImages.isValid(path), let folder = try? openNotes().folder(NoteImages.folderName) else { return nil }
        return (folder, (path as NSString).lastPathComponent)
    }

    public func imageData(_ path: String) -> Data? {
        place(of: path).flatMap { try? $0.folder.read($0.name, limit: NoteImages.maximumSize) }
    }

    /// The same for as long as the file is the same, and for every way to write its name. nil if there is no such file.
    public func imageStamp(_ path: String) -> String? {
        place(of: path).flatMap { try? $0.folder.stamp($0.name) }?.text
    }

    /// Whether every note there could be was read, or one that is missing may use an image that seems to be unused. Files that are
    /// not downloaded yet have names like ".a.md.icloud".
    var allNotesAreHere: Bool {
        guard notices.isEmpty, unreadableEntries.isEmpty, !filesWereMissing, let names = try? openNotes().names() else { return false }
        return names.filter { $0.contains(".md") }.allSatisfy { name in knownHashes[String(name.dropLast(3))] != nil }
    }

    /// The images of the app that notes mention, in small letters: most disks do not tell capital letters apart.
    private func usedImages() -> Set<String> {
        guard let paths = try? NSRegularExpression(pattern: NoteImages.ownPath, options: .caseInsensitive) else { return [] }
        var used: Set<String> = []
        for text in notes.map(\.text) {
            for match in paths.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)) {
                used.insert((text as NSString).substring(with: match.range).lowercased())
            }
        }
        return used
    }

    /// Moves the images that were removed from their notes to the Trash. For the start, when nothing can be undone any more. New ones
    /// are kept for a day, and all if a note may be missing. Only files that this app named are its own to delete.
    public func removeUnusedImages() {
        returnImages()
        guard allNotesAreHere, let folder = try? openNotes().folder(NoteImages.folderName), let names = try? folder.names() else { return }
        let used = usedImages()
        var unused: [String] = []
        for name in names {
            let path = "\(NoteImages.folderName)/\(name)", file = imagesFolder.appending(path: name)
            // A copied or synced file keeps its old dates, but not the one of when it came into the folder.
            let values = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
            let dates = [values?.addedToDirectoryDate, values?.contentModificationDate].compactMap(\.self)
            guard NoteImages.isOwn(path), let added = dates.max(), currentDate.timeIntervalSince(added) > 86400,
                  !used.contains(path.lowercased()), folder.isStill(at: imagesFolder) else { continue }
            unused.append(name)
        }
        trash(unused, from: folder)
    }

    /// Between the notes and the Trash, which only takes a path: in the notes folder another app could change where that leads. Finder
    /// also puts images back here.
    private var unusedImages: URL { folder.appending(path: "Unused Images", directoryHint: .isDirectory) }

    private func trash(_ images: [String], from folder: OpenFolder) {
        guard !images.isEmpty else { return }
        mkdir(unusedImages.path, 0o700)
        guard let unused = try? OpenFolder(unusedImages) else { return }
        for name in images {
            guard (try? folder.move(name, to: name, in: unused)) != nil else { continue }
            // Without a Trash it stays with the notes.
            do { try discardFile(unusedImages.appending(path: name)) } catch { try? unused.move(name, to: name, in: folder) }
        }
    }

    /// What was put back, and what is still there because the app was ended.
    private func returnImages() {
        guard let unused = try? OpenFolder(unusedImages), let names = try? unused.names() else { return }
        let images = names.filter { NoteImages.isOwn("\(NoteImages.folderName)/\($0)") }
        guard !images.isEmpty, let folder = try? openNotes(create: true).folder(NoteImages.folderName, create: true) else { return }
        for name in images { try? unused.move(name, to: name, in: folder) }
    }

    /// Deletes the images of a deleted note that no other note uses. The user's own images stay.
    func removeImages(onlyIn text: String) {
        let paths = Set(NoteImages.paths(in: text)).filter(NoteImages.isOwn)
        guard !paths.isEmpty, let folder = try? openNotes().folder(NoteImages.folderName) else { return }
        let used = usedImages()
        for path in paths where !used.contains(path.lowercased()) { try? folder.remove((path as NSString).lastPathComponent) }
    }
}
