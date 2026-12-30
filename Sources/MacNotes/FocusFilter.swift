import AppIntents
import AppKit
import MacNotesCore

/// In System Settings → Focus → Focus Filters: which notes a Focus shows. make-app.sh tells macOS about it.
struct NotesFocusFilter: SetFocusFilterIntent {
    enum Choice: String, AppEnum {
        case all, work, home

        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Notes"
        static let caseDisplayRepresentations: [Choice: DisplayRepresentation] = [
            .all: "All notes", .work: "Only Work", .home: "Only Home",
        ]
    }

    static let title: LocalizedStringResource = "Choose Notes"
    static let description: IntentDescription? = "Shows the notes of one group, and those without a group."

    @Parameter(title: "Show", default: .all)
    var choice: Choice

    var displayRepresentation: DisplayRepresentation {
        switch choice {
        case .all: "All notes"
        case .work: "Only Work"
        case .home: "Only Home"
        }
    }

    /// macOS also calls this when the Focus ends, with the default.
    @MainActor
    func perform() async throws -> some IntentResult {
        Self.apply(choice)
        return .result()
    }

    @MainActor
    private static func apply(_ choice: Choice) {
        (NSApp.delegate as? AppController)?.focusChanged(to: NoteGroup(rawValue: choice.rawValue))
    }

    /// A Focus that was on before MacNotes started.
    @MainActor
    static func readCurrent() async {
        if let filter = try? await current { apply(filter.choice) }
    }
}
