import AppIntents
import AppKit
import MacNotesCore

/// In System Settings → Focus → Focus Filters: which notes a Focus shows. make-app.sh tells macOS about it.
struct NotesFocusFilter: SetFocusFilterIntent {
    enum Choice: String, AppEnum {
        /// Also what macOS sends when a Focus ends.
        case unchanged, all, work, home

        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Notes"
        static let caseDisplayRepresentations: [Choice: DisplayRepresentation] = [
            .unchanged: "As chosen in MacNotes", .all: "All notes", .work: "Only Work", .home: "Only Home",
        ]
    }

    static let title: LocalizedStringResource = "Choose Notes"
    static let description: IntentDescription? = "Shows the notes of one group, and those without a group."

    @Parameter(title: "Show", default: .unchanged)
    var choice: Choice

    var displayRepresentation: DisplayRepresentation {
        switch choice {
        case .unchanged: "As chosen in MacNotes"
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
        let focus: FocusChoice? = switch choice {
        case .unchanged: nil
        case .all: .all
        case .work: .only(.work)
        case .home: .only(.home)
        }
        (NSApp.delegate as? AppController)?.focusChanged(to: focus)
    }

    /// A Focus that was on before MacNotes started.
    @MainActor
    static func readCurrent() async {
        if let filter = try? await current { apply(filter.choice) }
    }
}
