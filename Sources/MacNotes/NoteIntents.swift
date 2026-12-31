import AppIntents
import AppKit
import MacNotesCore

/// What the actions in Apple's Shortcuts app do. make-app.sh tells macOS about them.
@MainActor
enum NoteActions {
    enum Problem: Error, CustomLocalizedStringResourceConvertible {
        case notReady, notFound, locked, tooLong

        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .notReady: "MacNotes has not read your notes. Open MacNotes and try again."
            case .notFound: "The note no longer exists, or is in the trash."
            case .tooLong: "The text is too long for a note."
            case .locked: "The note is locked. Unlock it in its ⋯ menu to add text."
            }
        }
    }

    /// macOS may have started the app for the action, and the notes are read first.
    static func app() async throws -> AppController {
        for _ in 0..<100 {
            if let controller = NSApp.delegate as? AppController, controller.store.isLoaded { return controller }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Problem.notReady
    }

    static func newNote(_ text: String, in controller: AppController) async throws -> String {
        guard ServiceLimit.refusal(of: text) == nil else { throw Problem.tooLong }
        guard let id = controller.newNote(text: text) else { throw Problem.notReady }
        controller.saveNow()
        return id
    }

    static func add(_ text: String, to id: String, in controller: AppController) async throws {
        let note = try note(id, in: controller)
        guard !note.isLocked else { throw Problem.locked }
        // What is being written with an input method must not replace the note afterwards.
        controller.windows[id]?.textView.finishComposing()
        let old = controller.store.notes.first { $0.id == id }?.text ?? note.text
        let new = old.isEmpty || old.hasSuffix("\n") ? old + text : old + "\n" + text
        // It could not be changed in the app any more.
        guard ServiceLimit.refusal(of: new) == nil else { throw Problem.tooLong }
        controller.setText(new, for: id)
        controller.saveNow()
    }

    static func show(_ id: String, in controller: AppController) async throws { controller.open(try note(id, in: controller).id) }

    static func find(_ ids: [String], in controller: AppController) throws -> [Note] {
        controller.store.notes(in: .all).filter { ids.contains($0.id) }
    }

    static func find(matching query: String, in controller: AppController) throws -> [Note] {
        controller.store.notes(in: .all, matching: query)
    }

    private static func note(_ id: String, in controller: AppController) throws -> Note {
        guard let note = try find([id], in: controller).first else { throw Problem.notFound }
        return note
    }
}

struct NoteEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static let defaultQuery = NoteQuery()

    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    init(_ note: Note) { (id, title) = (note.id, note.title) }
}

struct NoteQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [NoteEntity] {
        try NoteActions.find(identifiers, in: try await NoteActions.app()).map(NoteEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [NoteEntity] {
        try NoteActions.find(matching: string, in: try await NoteActions.app()).map(NoteEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [NoteEntity] { try await entities(matching: "") }
}

struct NewNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "New Note"
    static let description: IntentDescription? = "Makes a note with the text, and shows it."

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Make a note with \(\.$text)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<NoteEntity> {
        let controller = try await NoteActions.app()
        let id = try await NoteActions.newNote(text, in: controller)
        guard let note = try NoteActions.find([id], in: controller).first else { throw NoteActions.Problem.notFound }
        return .result(value: NoteEntity(note))
    }
}

struct AddToNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Note"
    static let description: IntentDescription? = "Adds the text to the end of a note, on a line of its own."

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String
    @Parameter(title: "Note")
    var note: NoteEntity

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to \(\.$note)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await NoteActions.add(text, to: note.id, in: try await NoteActions.app())
        return .result()
    }
}

struct ShowNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Note"
    static let description: IntentDescription? = "Shows a note on the desktop, also one that is hidden."

    @Parameter(title: "Note")
    var note: NoteEntity

    static var parameterSummary: some ParameterSummary { Summary("Show \(\.$note)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await NoteActions.show(note.id, in: try await NoteActions.app())
        return .result()
    }
}
