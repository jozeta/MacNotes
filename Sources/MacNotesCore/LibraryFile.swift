import CoreGraphics
import Foundation

/// library.json: everything about the notes except their text.
struct LibraryFile: Codable {
    static let currentVersion = 1

    var version = currentVersion
    var entries: [Entry]

    struct Entry: Codable {
        let id: String
        let created, modified: Date
        let state: NoteState
        let frame: CGRect?
        let position: PositionMode
        let style: NoteStyle

        init(_ note: Note) {
            id = note.id
            created = note.created
            modified = note.modified
            state = note.state
            frame = note.frame
            position = note.position
            style = note.style
        }

        func note(text: String) -> Note {
            Note(id: id, text: text, created: created, modified: modified, state: state, frame: frame, position: position, style: style)
        }
    }

    struct UnknownVersion: Error {}

    init(entries: [Entry]) { self.entries = entries }

    init(data: Data) throws {
        self = try JSONDecoder().decode(LibraryFile.self, from: data)
        guard version == Self.currentVersion else { throw UnknownVersion() }
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
