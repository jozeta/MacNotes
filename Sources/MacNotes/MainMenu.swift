import AppKit

/// The menu at the top of the screen. Without a Dock icon it is not visible, but its keyboard shortcuts still work.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu("MacNotes", [
            item("About MacNotes", #selector(AppController.showAbout(_:)), ""),
            .separator(),
            item("Settings…", #selector(AppController.showSettings(_:)), ","),
            .separator(),
            item("Quit MacNotes", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(submenu("File", [
            item("New Note", #selector(AppController.newNote(_:)), "n"),
            item("Hide or Show All Notes", #selector(AppController.toggleAllNotes(_:)), ""),
            item("Notes Library…", #selector(AppController.showLibrary(_:)), ""),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Note Menu", #selector(NoteWindowController.showNoteMenu(_:)), "m", [.command, .option]),
        ]))
        main.addItem(submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Search Notes", #selector(AppController.searchNotes(_:)), "f"),
        ]))
        main.addItem(submenu("Format", [
            item("Bold", #selector(NoteTextView.toggleBold(_:)), "b"),
            item("Italic", #selector(NoteTextView.toggleItalic(_:)), "i"),
            item("Tick or Clear Checkbox", #selector(NoteTextView.toggleCheckbox(_:)), "\r"),
        ]))
        main.addItem(submenu("Help", [
            item("Markdown Help", #selector(AppController.showMarkdownHelp(_:)), ""),
        ]))
        return main
    }

    static func item(_ title: String, _ action: Selector?, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}
