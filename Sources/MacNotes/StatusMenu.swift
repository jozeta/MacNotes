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
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item("New Note", #selector(AppController.newNote(_:))))
        menu.addItem(item("New Note from Clipboard", #selector(AppController.newNoteFromClipboard(_:))))
        let shown = controller.store.notes(in: .onScreen)
        if !shown.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: "On Screen"))
            for note in shown { menu.addItem(noteItem(note)) }
        }
        menu.addItem(.separator())
        menu.addItem(item("About MacNotes", #selector(AppController.showAbout(_:))))
        menu.addItem(item("Quit MacNotes", #selector(AppController.quit(_:)), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = controller
        return item
    }

    private func noteItem(_ note: Note) -> NSMenuItem {
        let title = note.title.count > 40 ? note.title.prefix(39) + "…" : note.title[...]
        let item = item(String(title), #selector(AppController.openNoteFromMenu(_:)))
        item.representedObject = note.id
        item.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            NSColor(note.style.color).setFill()
            shape.fill()
            NSColor.black.withAlphaComponent(0.3).setStroke()
            shape.stroke()
            return true
        }
        return item
    }
}

extension NSColor {
    convenience init(_ color: RGB) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}
