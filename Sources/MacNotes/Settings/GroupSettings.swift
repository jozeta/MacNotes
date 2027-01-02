import MacNotesCore
import SwiftUI

/// The groups to choose from on a note, in the menu bar menu and in a Focus.
struct GroupSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Form {
            Section {
                if preferences.groups.isEmpty { Text("No groups").foregroundStyle(.secondary) }
                ForEach(preferences.groups) { group in
                    HStack(spacing: 10) {
                        TextField("Name", text: name(of: group.id), prompt: Text("Name"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Button { preferences.groups.removeAll { $0.id == group.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("Delete this group")
                            .accessibilityLabel("Delete \(group.title)")
                    }
                }
            } footer: {
                Text("""
                    Choose a note’s group in its ⋯ menu, and which group to show in the menu bar menu or with a Focus. Notes without \
                    a group are always shown. Deleting a group keeps its notes.
                    """)
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Add Group") { preferences.addGroup() }
                        .disabled(preferences.groups.count >= NoteGroup.maximumCount)
                    Spacer()
                    Button("Restore Standard Groups") { preferences.restoreGroups() }
                        .help("Brings back Work and Home, with the notes that were in them. Your own groups are kept.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxHeight: 620)
    }

    /// By id, because a field that is being removed still asks for its text.
    private func name(of id: String) -> Binding<String> {
        Binding { preferences.groups.first { $0.id == id }?.name ?? "" } set: { name in
            guard let index = preferences.groups.firstIndex(where: { $0.id == id }), preferences.groups[index].name != name else { return }
            preferences.groups[index].name = name
        }
    }
}

extension Preferences {
    func addGroup() {
        if groups.count < NoteGroup.maximumCount { groups.append(NoteGroup(name: "New Group")) }
    }

    /// Those that were deleted come back only as far as there is room.
    func restoreGroups() {
        let own = groups.filter { group in !NoteGroup.standard.contains { $0.id == group.id } }
        var room = NoteGroup.maximumCount - groups.count
        let standard = NoteGroup.standard.filter { group in
            if groups.contains(where: { $0.id == group.id }) { return true }
            room -= 1
            return room >= 0
        }
        groups = standard + own
    }
}
