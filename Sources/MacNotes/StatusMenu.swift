import AppKit
import MacNotesCore

/// The icon in the menu bar and its menu, built anew each time it opens.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private unowned let controller: AppController

    init(controller: AppController) {
        self.controller = controller
        super.init()
        let image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "MacNotes")
        image?.isTemplate = true
        statusItem.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item("New Note", #selector(AppController.newNote(_:)), shortcut: .newNote))
        menu.addItem(item("New Note from Clipboard", #selector(AppController.newNoteFromClipboard(_:))))
        let shown = controller.store.notes(in: .onScreen)
        if !shown.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "On Screen"))
            for note in shown { menu.addItem(noteItem(note)) }
        }
        menu.addItem(.separator())
        let toggle = item(
            controller.allNotesAreHidden ? "Show All Notes" : "Hide All Notes", #selector(AppController.toggleAllNotes(_:)),
            shortcut: .hideAll)
        toggle.isEnabled = !shown.isEmpty
        menu.addItem(toggle)
        if let groups = groupsItem() { menu.addItem(groups) }
        Self.tidyItems(for: controller).forEach(menu.addItem)
        menu.addItem(item("Notes Library…", #selector(AppController.showLibrary(_:)), shortcut: .library))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(AppController.showSettings(_:)), key: ","))
        menu.addItem(item("Markdown Help", #selector(AppController.showMarkdownHelp(_:))))
        menu.addItem(item("About MacNotes", #selector(AppController.showAbout(_:))))
        let updates = item("Check for Updates…", #selector(AppController.checkForUpdates(_:)))
        updates.isEnabled = DataFolder.isInstalledApp
        menu.addItem(updates)
        menu.addItem(item("Quit MacNotes", #selector(AppController.quit(_:)), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = controller
        return item
    }

    /// Both when notes were made or shown since.
    static func tidyItems(for controller: AppController) -> [NSMenuItem] {
        let tidy = NSMenuItem(title: "Tidy Up Notes", action: #selector(AppController.tidyNotes(_:)), keyEquivalent: "")
        let undo = NSMenuItem(title: "Undo Tidy Up", action: #selector(AppController.undoTidy(_:)), keyEquivalent: "")
        for item in [tidy, undo] { item.target = controller }
        tidy.isEnabled = controller.canTidy
        if controller.places.beforeTidy.isEmpty { return [tidy] }
        return controller.canTidy ? [tidy, undo] : [undo]
    }

    /// Shows the global shortcut beside the item.
    private func item(_ title: String, _ action: Selector, shortcut: ShortcutAction) -> NSMenuItem {
        let item = item(title, action)
        if let shortcut = controller.preferences.shortcuts[shortcut], let key = shortcut.character {
            item.keyEquivalent = key.lowercased()
            item.keyEquivalentModifierMask = shortcut.flags
        }
        return item
    }

    /// Which notes to show. Only when it makes a difference.
    private func groupsItem() -> NSMenuItem? {
        let focus = controller.visibility.focus, chosen = controller.preferences.shownGroup, groups = controller.preferences.groups
        let isUsed = controller.store.notes.contains { note in groups.contains { $0.id == note.group } }
        guard focus != nil || chosen != nil || isUsed else { return nil }
        let active = groups.first { $0.id == controller.visibility.shownGroup }
        let menu = NSMenu()
        menu.autoenablesItems = false
        if focus != nil { menu.addItem(.sectionHeader(title: "Set by your Focus")) }
        for group in [nil] + groups.map(Optional.some) {
            let item = item(group.map { "Only \($0.title)" } ?? "All Notes", #selector(AppController.showGroup(_:)))
            item.representedObject = group?.id
            item.state = group == active ? .on : .off
            item.isEnabled = focus == nil
            menu.addItem(item)
        }
        let item = NSMenuItem(title: active.map { "Showing: \($0.title)" } ?? "Showing: All Notes", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private func noteItem(_ note: Note) -> NSMenuItem {
        let item = item(NoteMenu.short(note.title), #selector(AppController.openNoteFromMenu(_:)))
        item.representedObject = note.id
        item.image = NoteMenu.swatch(note.color)
        return item
    }
}

extension NSColor {
    convenience init(_ color: RGB) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}
