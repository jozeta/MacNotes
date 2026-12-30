import AppKit
import MacNotesCore

/// The "⋯" menu of a note.
@MainActor
enum NoteMenu {
    static func make(for note: Note, target: NoteWindowController?, now: Date) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector?, to menu: NSMenu, value: Any? = nil, ticked: Bool = false) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = value
            item.state = ticked ? .on : .off
            menu.addItem(item)
        }
        func addSubmenu(_ title: String, _ submenu: NSMenu) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            menu.addItem(item)
        }

        let positions: [(String, PositionMode)] = [
            ("Always on Top", .onTop), ("Stick to Desktop", .desktop), ("Normal Window", .normal),
        ]
        for (title, position) in positions {
            add(title, #selector(NoteWindowController.setPosition(_:)), to: menu, value: position, ticked: note.position == position)
        }
        menu.addItem(.separator())

        let alarm = NSMenu()
        for preset in AlarmPreset.allCases {
            add(preset.title, #selector(NoteWindowController.setAlarmPreset(_:)), to: alarm, value: preset)
        }
        add("Choose Date and Time…", #selector(NoteWindowController.chooseAlarm), to: alarm)
        if note.alarm != nil {
            alarm.addItem(.separator())
            add("Remove Alarm", #selector(NoteWindowController.removeAlarm), to: alarm)
        }
        addSubmenu(note.alarm.map { "Alarm: \(AlarmText.time($0, now: now))" } ?? "Set Alarm", alarm)

        let background = NSMenu()
        let isPreset = NoteColors.presets.contains { $0.rgb == note.style.color }
        for (name, color) in NoteColors.presets {
            add(name, #selector(NoteWindowController.setBackground(_:)), to: background, value: color, ticked: note.style.color == color)
            background.items.last?.image = swatch(color)
        }
        background.addItem(.separator())
        add("Other Colour…", #selector(NoteWindowController.chooseBackground), to: background, ticked: !isPreset)
        addSubmenu("Background", background)
        menu.addItem(.separator())

        add("Duplicate", #selector(NoteWindowController.duplicate), to: menu)
        add("Copy as Markdown", #selector(NoteWindowController.copyMarkdown), to: menu)
        menu.addItem(.separator())
        add("Hide Note", #selector(NoteWindowController.hide), to: menu)
        menu.items.last?.keyEquivalent = "w"
        add("Move to Trash", #selector(NoteWindowController.trash), to: menu)
        return menu
    }

    static func swatch(_ color: RGB) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            NSColor(color).setFill()
            shape.fill()
            NSColor.black.withAlphaComponent(0.3).setStroke()
            shape.stroke()
            return true
        }
    }
}
