import AppKit
import MacNotesCore

/// The "⋯" menu of a note.
@MainActor
enum NoteMenu {
    static func make(
        for note: Note, target: NoteWindowController?, now: Date, apps: [FollowedApp] = [], labels: [NoteLabel] = NoteLabel.standard
    ) -> NSMenu {
        Builder(note: note, target: target, now: now, labels: labels).menu(apps: apps)
    }

    /// Also opened by a click on the ribbon.
    static func labels(for note: Note, target: NoteWindowController?, now: Date, labels: [NoteLabel]) -> NSMenu {
        Builder(note: note, target: target, now: now, labels: labels).labelMenu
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

@MainActor
private struct Builder {
    let note: Note
    let target: NoteWindowController?
    let now: Date
    let labels: [NoteLabel]
    let result = NSMenu()

    func menu(apps: [FollowedApp]) -> NSMenu {
        let positions: [(String, PositionMode)] = [
            ("Always on Top", .onTop), ("Stick to Desktop", .desktop), ("Normal Window", .normal),
        ]
        for (title, position) in positions {
            add(title, #selector(NoteWindowController.setPosition(_:)), value: position, ticked: note.position == position)
        }
        add(submenu: appMenu(apps), note.app.map { "Only with \($0.name)" } ?? "Show Only with App")
        result.addItem(.separator())
        add(submenu: labelMenu, labels.first { $0.id == note.label }.map { "Label: \($0.title)" } ?? "Label")
        add(submenu: backgroundMenu, "Background")
        add(submenu: groupMenu, note.group.map { "Group: \($0.title)" } ?? "Group")
        result.addItem(.separator())
        add(note.isFolded ? "Unfold Note" : "Fold Note", #selector(NoteWindowController.toggleFold), key: "f", [.command, .option])
        if !note.isFolded { add("Fit to Text", #selector(NoteWindowController.fitToText), key: "t", [.command, .option]) }
        add("Pin in Library", #selector(NoteWindowController.togglePin), ticked: note.isPinned)
        result.addItem(.separator())
        add("Duplicate", #selector(NoteWindowController.duplicate))
        add("Copy as Markdown", #selector(NoteWindowController.copyMarkdown))
        result.addItem(.separator())
        add("Hide Note", #selector(NoteWindowController.hide), key: "w")
        add("Move to Trash", #selector(NoteWindowController.trash))
        return result
    }

    private func appMenu(_ apps: [FollowedApp]) -> NSMenu {
        let menu = NSMenu(), action = #selector(NoteWindowController.setApp(_:))
        add("Any App", action, to: menu, ticked: note.app == nil)
        menu.addItem(.separator())
        // Also the chosen one when it is not running.
        let isRunning = apps.contains { $0.bundleID == note.app?.bundleID }
        for app in (isRunning ? [] : [note.app].compactMap(\.self)) + apps {
            add(app.name, action, to: menu, value: app, ticked: note.app?.bundleID == app.bundleID)
        }
        return menu
    }

    var labelMenu: NSMenu {
        let menu = NSMenu(), action = #selector(NoteWindowController.setLabel(_:))
        add("None", action, to: menu, ticked: !labels.contains { $0.id == note.label })
        for label in labels {
            add(label.title, action, to: menu, value: label, ticked: note.label == label.id)
            menu.items.last?.image = NoteMenu.swatch(label.color)
        }
        menu.addItem(.separator())
        add(submenu: alarmMenu, note.ringsAt.map { "Alarm: \(AlarmText.time($0, now: now))" } ?? "Set Alarm", to: menu)
        menu.addItem(.separator())
        add("Edit Labels…", #selector(NoteWindowController.editLabels), to: menu)
        return menu
    }

    private var alarmMenu: NSMenu {
        let menu = NSMenu()
        for preset in AlarmPreset.allCases {
            add(preset.title, #selector(NoteWindowController.setAlarmPreset(_:)), to: menu, value: preset)
        }
        add("Choose Date and Time…", #selector(NoteWindowController.chooseAlarm), to: menu)
        guard note.alarm != nil else { return menu }
        menu.addItem(.separator())
        add("Once", #selector(NoteWindowController.setRepeat(_:)), to: menu, ticked: note.alarmRepeat == nil)
        for kind in AlarmRepeat.allCases {
            add(kind.title, #selector(NoteWindowController.setRepeat(_:)), to: menu, value: kind, ticked: note.alarmRepeat == kind)
        }
        menu.addItem(.separator())
        add("Remove Alarm", #selector(NoteWindowController.removeAlarm), to: menu)
        return menu
    }

    private var backgroundMenu: NSMenu {
        let menu = NSMenu()
        for (name, color) in NoteColors.presets {
            add(name, #selector(NoteWindowController.setBackground(_:)), to: menu, value: color, ticked: note.color == color)
            menu.items.last?.image = NoteMenu.swatch(color)
        }
        menu.addItem(.separator())
        let isPreset = NoteColors.presets.contains { $0.rgb == note.color }
        add("Other Colour…", #selector(NoteWindowController.chooseBackground), to: menu, ticked: !isPreset)
        return menu
    }

    private var groupMenu: NSMenu {
        let menu = NSMenu()
        add("None", #selector(NoteWindowController.setGroup(_:)), to: menu, ticked: note.group == nil)
        for kind in NoteGroup.allCases {
            add(kind.title, #selector(NoteWindowController.setGroup(_:)), to: menu, value: kind, ticked: note.group == kind)
        }
        return menu
    }

    private func add(
        _ title: String, _ action: Selector, to menu: NSMenu? = nil, value: Any? = nil, ticked: Bool = false,
        key: String = "", _ modifiers: NSEvent.ModifierFlags = .command
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        item.representedObject = value
        item.state = ticked ? .on : .off
        (menu ?? result).addItem(item)
    }

    private func add(submenu: NSMenu, _ title: String, to menu: NSMenu? = nil) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        (menu ?? result).addItem(item)
    }
}
