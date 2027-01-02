import AppKit
import MacNotesCore
import SwiftUI

@MainActor
enum LibraryWindow {
    static func make(model: LibraryModel) -> NSWindow {
        let host = NSHostingController(rootView: LibraryView(model: model))
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.title = model.filter.title // the bridged title only follows later changes
        window.setContentSize(NSSize(width: 820, height: 540))
        window.center()
        return window
    }
}

/// All notes: a sidebar with places, and a grid of tiles.
struct LibraryView: View {
    @Bindable var model: LibraryModel
    /// The place whose notes get the keyboard: where the library opens, or where they had it before the list was empty.
    @State private var placeWithKeyboard: NoteStore.Filter?

    init(model: LibraryModel) {
        self.model = model
        // When the library opens.
        _placeWithKeyboard = State(initialValue: model.filter)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding { model.filter } set: { model.filter = $0 ?? .all }) {
                ForEach(NoteStore.Filter.allCases, id: \.self) { filter in
                    Label(filter.title, systemImage: filter.symbol).badge(Text("\(model.count(of: filter))"))
                }
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 180, max: 260)
        } detail: {
            VStack(spacing: 0) {
                ForEach(model.messages, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.quaternary)
                }
                if let empty = model.emptyState {
                    ContentUnavailableView(empty.title, systemImage: empty.symbol, description: Text(empty.text))
                        .frame(maxHeight: .infinity)
                } else if model.filter == .tasks {
                    TaskList(model: model)
                } else {
                    NoteGrid(model: model, placeWithKeyboard: $placeWithKeyboard)
                }
            }
            .navigationTitle(model.filter.title)
            .toolbar {
                ConditionMenu(condition: $model.condition, labels: model.labels)
                Button("New Note", systemImage: "plus") { model.newNote() }.help("New Note")
            }
        }
        .searchable(text: $model.query, isPresented: $model.isSearching, prompt: "Search")
        .onSubmit(of: .search) { model.selectFirst() }
        .frame(minWidth: 520, minHeight: 320)
        .onChange(of: model.filter) { old, _ in if placeWithKeyboard == old { placeWithKeyboard = nil } }
        .confirmationDialog(
            "Delete “\(model.noteToDelete?.title ?? "")” permanently?",
            isPresented: Binding { model.noteToDelete != nil } set: { if !$0 { model.noteToDelete = nil } }
        ) {
            Button("Delete", role: .destructive) { model.confirmDeletion() }
        } message: {
            Text("This cannot be undone.")
        }
    }
}

private struct NoteGrid: View {
    let model: LibraryModel
    /// The grid is made anew for other places, while the user goes through the sidebar, and then it must not take the keyboard.
    @Binding var placeWithKeyboard: NoteStore.Filter?
    @FocusState private var isFocused: Bool

    private static let spacing: CGFloat = 8, padding: CGFloat = 12, tileWidth: CGFloat = 170

    var body: some View {
        GeometryReader { geometry in
            let columns = max(1, Int((geometry.size.width - 2 * Self.padding + Self.spacing) / (Self.tileWidth + Self.spacing)))
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(spacing: Self.spacing), count: columns), spacing: Self.spacing) {
                        ForEach(model.notes) { tile($0) }
                    }
                    .padding(Self.padding)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($isFocused)
                .onMoveCommand { direction in
                    model.move(direction)
                    if let id = model.selection { scroll.scrollTo(id) }
                }
                .onKeyPress(.return) {
                    model.openSelected()
                    return .handled
                }
                .onDeleteCommand { model.deleteSelected() }
            }
            .onChange(of: columns, initial: true) { model.columns = columns }
        }
        .onAppear { if placeWithKeyboard == model.filter { isFocused = !model.isSearching } }
        .onDisappear { placeWithKeyboard = isFocused ? model.filter : nil }
    }

    private func tile(_ note: Note) -> some View {
        NoteTile(note: note, isSelected: model.selection == note.id, label: model.labels.first { $0.id == note.label })
            .onTapGesture(count: 2) { model.open(note) }
            .simultaneousGesture(TapGesture().onEnded {
                model.selection = note.id
                isFocused = true
            })
            .contextMenu { menu(for: note) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(model.selection == note.id ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.open(note) }
    }

    @ViewBuilder
    private func menu(for note: Note) -> some View {
        if note.isTrashed {
            Button("Restore") { model.restore(note) }
            Divider()
            Button("Delete Permanently…", role: .destructive) { model.noteToDelete = note }
        } else {
            Button(note.state == .hidden ? "Show Note" : "Bring to Front") { model.open(note) }
            if note.state == .onScreen { Button("Hide Note") { model.hide(note) } }
            Button(note.isPinned ? "Unpin" : "Pin") { model.togglePin(note) }
            Button("Duplicate") { model.duplicate(note) }
            Divider()
            Button("Move to Trash") { model.trash(note) }
        }
    }
}
