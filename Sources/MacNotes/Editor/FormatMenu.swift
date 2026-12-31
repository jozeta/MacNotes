import AppKit
import MacNotesCore

/// Formatting, for the menu at the top of the screen and the one under the right mouse button.
@MainActor
enum FormatMenu {
    static func make() -> NSMenu {
        let menu = NSMenu(title: "Format")
        let text = [
            MainMenu.item("Bold", #selector(NoteTextView.toggleBold(_:)), "b"),
            MainMenu.item("Italic", #selector(NoteTextView.toggleItalic(_:)), "i"),
            MainMenu.item("Strikethrough", #selector(NoteTextView.toggleStrikethrough(_:)), ""),
            MainMenu.item("Highlight", #selector(NoteTextView.toggleHighlight(_:)), "h", [.command, .shift]),
            MainMenu.item("Code", #selector(NoteTextView.toggleCode(_:)), ""),
            MainMenu.item("Link", #selector(NoteTextView.makeLink(_:)), ""),
            MainMenu.item("Link to Note", #selector(NoteTextView.makeNoteLink(_:)), ""),
            MainMenu.item("Open Link", #selector(NoteTextView.openLinkAtCursor(_:)), "o", [.command, .option]),
        ]
        let headings = [
            line("Large Heading", .heading(1)), line("Medium Heading", .heading(2)), line("Small Heading", .heading(3)),
            line("Plain Text", .plain),
        ]
        let lists = [
            line("List", .bullet), line("Numbered List", .numbered), line("Checkbox", .checkbox),
            MainMenu.item("Tick or Clear Checkbox", #selector(NoteTextView.toggleCheckbox(_:)), "\r"),
        ]
        for item in text + [.separator()] + headings + [.separator()] + lists { menu.addItem(item) }
        return menu
    }

    private static func line(_ title: String, _ style: LineStyle) -> NSMenuItem {
        let item = MainMenu.item(title, #selector(NoteTextView.toggleLineStyle(_:)), "")
        item.representedObject = style
        return item
    }
}
