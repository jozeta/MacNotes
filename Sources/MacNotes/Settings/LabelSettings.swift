import MacNotesCore
import SwiftUI

/// The labels to choose from on a note.
struct LabelSettings: View {
    @Bindable var preferences: Preferences
    let chooseColor: (NoteLabel) -> Void

    var body: some View {
        Form {
            Section {
                if preferences.labels.isEmpty { Text("No labels").foregroundStyle(.secondary) }
                ForEach(preferences.labels) { label in row(label) }
            } footer: {
                Text("Choose a note’s label under Label in its ⋯ menu. A change here changes all notes with that label.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Add Label") { preferences.addLabel() }
                        .disabled(preferences.labels.count >= NoteLabel.maximumCount)
                    Spacer()
                    Button("Restore Standard Labels") { preferences.restoreLabels() }
                        .help("Brings back the standard labels as they were. Your own are kept, up to \(NoteLabel.maximumCount) in all.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ label: NoteLabel) -> some View {
        HStack(spacing: 10) {
            Button { chooseColor(label) } label: {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: NSColor(label.color)))
                    .strokeBorder(.black.opacity(0.25))
                    .frame(width: 34, height: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Choose a colour")
            .accessibilityLabel("Colour of \(label.title)")
            TextField("Name", text: name(of: label.id), prompt: Text("Name"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
            Button { preferences.labels.removeAll { $0.id == label.id } } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Delete this label")
                .accessibilityLabel("Delete \(label.title)")
        }
    }

    /// By id, because a field that is being removed still asks for its text.
    private func name(of id: String) -> Binding<String> {
        Binding { preferences.labels.first { $0.id == id }?.name ?? "" } set: { name in
            guard let index = preferences.labels.firstIndex(where: { $0.id == id }), preferences.labels[index].name != name else { return }
            preferences.labels[index].name = name
        }
    }
}

extension Preferences {
    func addLabel() {
        guard labels.count < NoteLabel.maximumCount else { return }
        // A colour that is not used yet, if there is one.
        let colors = [0x0B6E7A, 0xB0327A, 0x6B4A2B, 0x4A5560].map { RGB(hex: $0) } + NoteLabel.standard.map(\.color)
        let color = colors.first { color in !labels.contains { $0.color == color } } ?? colors[0]
        labels.append(NoteLabel(name: "New Label", color: color))
    }

    func restoreLabels() {
        let own = labels.filter { label in !NoteLabel.standard.contains { $0.id == label.id } }
        // Those that were deleted come back only as far as there is room.
        let present = Set(labels.map(\.id))
        var room = NoteLabel.maximumCount - labels.count
        let standard = NoteLabel.standard.filter { label in
            if present.contains(label.id) { return true }
            room -= 1
            return room >= 0
        }
        labels = standard + own
    }

    func label(_ id: String?) -> NoteLabel? { labels.first { $0.id == id } }
}
