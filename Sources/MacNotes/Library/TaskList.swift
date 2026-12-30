import MacNotesCore
import SwiftUI

/// Every checkbox that is not ticked, note by note.
struct TaskList: View {
    let model: LibraryModel

    var body: some View {
        List {
            ForEach(model.notes) { note in
                Section {
                    ForEach(note.openTasks, id: \.location) { task in
                        Toggle(isOn: Binding { false } set: { _ in model.tick(task, in: note) }) {
                            Text(task.text.isEmpty ? "Empty task" : task.text)
                                .foregroundStyle(task.text.isEmpty ? .secondary : .primary)
                        }
                        .toggleStyle(.checkbox)
                    }
                } header: {
                    Button { model.open(note) } label: {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(nsColor: NSColor(note.color)))
                                .strokeBorder(.black.opacity(0.3))
                                .frame(width: 12, height: 12)
                            Text(note.title).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Open the note")
                }
            }
        }
    }
}

/// Narrows the library down by colour, alarm and open checkboxes.
struct ConditionMenu: View {
    @Binding var condition: NoteCondition
    let labels: [NoteLabel]

    var body: some View {
        Menu {
            Toggle("With Alarm", isOn: $condition.hasAlarm)
            Toggle("With Open Checkboxes", isOn: $condition.hasOpenTasks)
            Picker("Label", selection: $condition.label) {
                Text("Any Label").tag(String?.none)
                ForEach(labels) { label in
                    Label { Text(label.title) } icon: { Image(nsImage: NoteMenu.swatch(label.color)) }.tag(String?.some(label.id))
                }
            }
            .pickerStyle(.inline)
            Picker("Colour", selection: $condition.color) {
                Text("Any Colour").tag(RGB?.none)
                ForEach(NoteColors.presets, id: \.name) { preset in
                    Label { Text(preset.name) } icon: { Image(nsImage: NoteMenu.swatch(preset.rgb)) }.tag(RGB?.some(preset.rgb))
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Clear Filter") { condition = NoteCondition() }.disabled(condition.isEmpty)
        } label: {
            Label("Filter", systemImage: condition.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .help("Filter")
    }
}
