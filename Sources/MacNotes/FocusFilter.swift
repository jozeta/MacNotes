import AppIntents
import AppKit
import MacNotesCore

/// A group to choose for a Focus, or all notes.
struct GroupEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Group"
    static let defaultQuery = GroupQuery()
    /// No group has this id.
    static let all = GroupEntity(id: "*", title: "All Notes")

    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct GroupQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [GroupEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [GroupEntity] {
        [.all] + (try await NoteActions.app()).preferences.groups.map { GroupEntity(id: $0.id, title: $0.title) }
    }
}

/// In System Settings → Focus → Focus Filters: which notes a Focus shows. make-app.sh tells macOS about it.
struct NotesFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Choose Notes"
    static let description: IntentDescription? = "Shows the notes of one group, and those without a group."

    /// None is also what macOS sends when a Focus ends.
    @Parameter(title: "Show")
    var group: GroupEntity?

    var displayRepresentation: DisplayRepresentation {
        guard let group else { return "As chosen in MacNotes" }
        return DisplayRepresentation(title: "\(group.id == GroupEntity.all.id ? group.title : "Only \(group.title)")")
    }

    /// macOS also calls this when the Focus ends, with the default.
    @MainActor
    func perform() async throws -> some IntentResult {
        Self.apply(group)
        return .result()
    }

    static func choice(_ group: GroupEntity?) -> FocusChoice? { group.map { $0.id == GroupEntity.all.id ? .all : .only($0.id) } }

    @MainActor
    private static func apply(_ group: GroupEntity?) {
        (NSApp.delegate as? AppController)?.focusChanged(to: choice(group))
    }

    /// A Focus that was on before MacNotes started.
    @MainActor
    static func readCurrent() async {
        if let filter = try? await current { apply(filter.group) }
    }
}
