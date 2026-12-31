import MacNotesCore
import SwiftUI

/// The labels to choose from on a note.
struct LabelSettings: View {
    @Bindable var preferences: Preferences
    let chooseColor: (NoteLabel) -> Void
    /// The label whose properties are shown.
    @State var openLabel: String?

    var body: some View {
        Form {
            Section {
                if preferences.labels.isEmpty { Text("No labels").foregroundStyle(.secondary) }
                ForEach(preferences.labels) { label in
                    row(label)
                    if openLabel == label.id {
                        LabelProperties(label: binding(label), groups: preferences.groups, trigger: trigger(of: label.id))
                    }
                }
            } footer: {
                Text("""
                    Choose a note’s label under Label in its ⋯ menu. A new name or colour changes all notes with that label. \
                    Its properties are set when a note gets the label, and go back to your defaults when it loses it.
                    """)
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
        // Scrolls when it is longer: the window must fit on a small screen.
        .frame(maxHeight: 620)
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
            Button { openLabel = openLabel == label.id ? nil : label.id } label: { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(.borderless)
                .foregroundStyle(label.hasProperties || openLabel == label.id ? Color.accentColor : .secondary)
                .help(openLabel == label.id ? "Hide the properties" : "Show the properties")
                .accessibilityLabel("Properties of \(label.title)")
                .accessibilityValue(openLabel == label.id ? "Shown" : "Hidden")
            Button { preferences.labels.removeAll { $0.id == label.id } } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Delete this label")
                .accessibilityLabel("Delete \(label.title)")
        }
    }

    private func trigger(of id: String) -> Binding<LabelTrigger?> {
        Binding { preferences.label(id)?.trigger } set: { preferences.setTrigger($0, of: id) }
    }

    private func binding(_ label: NoteLabel) -> Binding<NoteLabel> {
        Binding { preferences.labels.first { $0.id == label.id } ?? label } set: { new in
            guard let index = preferences.labels.firstIndex(where: { $0.id == label.id }) else { return }
            preferences.labels[index] = new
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

/// What a note gets together with the label.
private struct LabelProperties: View {
    @Binding var label: NoteLabel
    let groups: [NoteGroup]
    @Binding var trigger: LabelTrigger?

    var body: some View {
        Picker("Given by itself", selection: $trigger) {
            Text("Never").tag(LabelTrigger?.none)
            Text("When All Boxes Are Ticked").tag(LabelTrigger?.some(.allTicked))
            Text("When the Alarm Rings").tag(LabelTrigger?.some(.alarmRings))
        }
        .help("Only one label can be given for each. When a box is cleared again, the note gets its old label back.")
        Picker("Position", selection: $label.traits.position) {
            unchanged(PositionMode?.none)
            Text("Always on Top").tag(PositionMode?.some(.onTop))
            Text("Stick to Desktop").tag(PositionMode?.some(.desktop))
            Text("Normal Window").tag(PositionMode?.some(.normal))
        }
        Picker("Note colour", selection: $label.traits.color) {
            unchanged(RGB?.none)
            ForEach(NoteColors.presets, id: \.name) { name, color in
                Label { Text(name) } icon: { Image(nsImage: NoteMenu.swatch(color)) }.tag(RGB?.some(color))
            }
        }
        Picker("Group", selection: group) {
            unchanged(String?.none)
            ForEach(groups) { Text($0.title).tag(String?.some($0.id)) }
        }
        Picker("Alarm", selection: $label.alarm) {
            unchanged(AlarmPreset?.none)
            ForEach(AlarmPreset.allCases, id: \.self) { Text($0.title).tag(AlarmPreset?.some($0)) }
        }
        .help("Only for a note that has no alarm yet")
        Toggle("Pin in the library", isOn: isSet(\.isPinned))
        Toggle("Fold to its title", isOn: isSet(\.isFolded))
    }

    /// One that was deleted changes nothing.
    private var group: Binding<String?> {
        Binding { groups.first { $0.id == label.traits.group }?.id } set: { label.traits.group = $0 }
    }

    private func unchanged<Value: Hashable>(_ none: Value) -> some View { Text("Don’t Change").tag(none) }

    /// Off leaves the note as it is.
    private func isSet(_ property: WritableKeyPath<NoteTraits, Bool?>) -> Binding<Bool> {
        Binding { label.traits[keyPath: property] == true } set: { label.traits[keyPath: property] = $0 ? true : nil }
    }
}

private extension NoteLabel {
    var hasProperties: Bool { traits != NoteTraits() || alarm != nil || trigger != nil }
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
        .map { label in
            // Their names and colours are restored, but what the user made them do stays.
            var label = label
            if let current = self.label(label.id) {
                (label.traits, label.alarm, label.trigger) = (current.traits, current.alarm, current.trigger)
            }
            return label
        }
        labels = standard + own
    }

    /// As notes get them: a group that was deleted changes nothing, but does again when it is restored.
    var labelsToGive: [NoteLabel] {
        labels.map { label in
            var label = label
            if !groups.contains(where: { $0.id == label.traits.group }) { label.traits.group = nil }
            return label
        }
    }

    /// Taken from the label that had it: a note has only one label.
    func setTrigger(_ trigger: LabelTrigger?, of id: String) {
        labels = labels.map { label in
            var label = label
            if label.id == id { label.trigger = trigger } else if trigger != nil, label.trigger == trigger { label.trigger = nil }
            return label
        }
    }

    func label(_ id: String?) -> NoteLabel? { labels.first { $0.id == id } }

    /// What a note goes back to when it loses its label.
    var noteDefaults: NoteTraits { NoteTraits(position: newNotePosition, color: newNoteColor) }
}
