import AppKit
import MacNotesCore
import SwiftUI

/// What can be written in a note, shown with the editor's own styling.
@MainActor
enum MarkdownHelp {
    struct Example {
        let name: String
        let markdown: String
        /// The style that the example shows.
        let kind: MarkdownSpan.Kind
    }

    static let examples = [
        Example(name: "Large heading", markdown: "# Heading", kind: .heading(1)),
        Example(name: "Medium heading", markdown: "## Heading", kind: .heading(2)),
        Example(name: "Small heading", markdown: "### Heading", kind: .heading(3)),
        Example(name: "Bold", markdown: "**bold**", kind: .bold),
        Example(name: "Italic", markdown: "*italic*", kind: .italic),
        Example(name: "Strikethrough", markdown: "~~done~~", kind: .strikethrough),
        Example(name: "Highlight", markdown: "==important==", kind: .highlight),
        Example(name: "List", markdown: "- Milk", kind: .bullet),
        Example(name: "Numbered list", markdown: "1. First", kind: .number),
        Example(name: "Checkbox", markdown: "- [ ] Call", kind: .checkbox(false)),
        Example(name: "Ticked checkbox", markdown: "- [x] Call", kind: .checkbox(true)),
        Example(name: "Link", markdown: "[Example](https://example.com)", kind: .link("https://example.com")),
        Example(name: "Link to a note", markdown: "[[Shopping]]", kind: .noteLink("Shopping")),
        Example(name: "Code", markdown: "`code`", kind: .code),
    ]

    static let keys = [
        ("⌘B", "Bold"), ("⌘I", "Italic"), ("⌘↩", "Tick or clear the checkbox on the line"), ("⌘-click", "Open a link"),
        ("⌥⌘O", "Open the link at the cursor"),
        ("↩", "Continue a list; press it again to end the list"), ("⌘F", "Search all notes"),
        ("Right-click", "Format the selected text"),
        ("⌘V", "Paste with formatting, or an image"), ("⇧⌥⌘V", "Paste as plain text"),
        ("⌥⌘F", "Fold the note to its title, or unfold it"), ("⌥⌘T", "Fit the note to its text"),
        ("⌥⌘M", "Open the note’s menu"),
        ("⌘W", "Hide the note"),
    ]

    static func makeWindow() -> NSWindow {
        // Not the scroll view of SwiftUI: that one does not scroll with the keyboard.
        let text = NSHostingView(rootView: MarkdownHelpView()), scroll = KeyboardScrollView()
        text.frame.size = text.fittingSize
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        // The window must fit on a small screen.
        let size = NSScrollView.frameSize(
            forContentSize: NSSize(width: text.frame.width, height: min(text.frame.height, 620)), horizontalScrollerClass: nil,
            verticalScrollerClass: NSScroller.self, borderType: .noBorder, controlSize: .regular, scrollerStyle: scroll.scrollerStyle)
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.contentView = scroll
        window.title = "Markdown Help"
        window.isReleasedWhenClosed = false
        window.center()
        window.initialFirstResponder = scroll
        return window
    }
}

private final class KeyboardScrollView: NSScrollView {
    override var acceptsFirstResponder: Bool { true }
    /// The system would pass it on to the text, which does not take it.
    override func becomeFirstResponder() -> Bool { true }

    override func keyDown(with event: NSEvent) {
        let all = documentView?.frame.height ?? 0, page = contentSize.height - verticalPageScroll
        let distances: [NSEvent.SpecialKey: CGFloat] = [
            .downArrow: 40, .upArrow: -40, .pageDown: page, .pageUp: -page, .end: all, .home: -all,
        ]
        guard let distance = event.specialKey.flatMap({ distances[$0] }) else { return super.keyDown(with: event) }
        let top = min(max(0, contentView.bounds.minY + distance), max(0, all - contentSize.height))
        contentView.scroll(to: NSPoint(x: 0, y: top))
        reflectScrolledClipView(contentView)
    }
}

private struct MarkdownHelpView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The symbols are hidden when you move to another line.").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 0) {
                GridRow {
                    Text("Style")
                    Text("You type")
                    Text("You get")
                }
                .font(.headline)
                .padding(.bottom, 6)
                ForEach(MarkdownHelp.examples, id: \.name) { example in
                    GridRow {
                        Text(example.name)
                        Text(example.markdown).font(.body.monospaced()).textSelection(.enabled)
                        Preview(markdown: example.markdown)
                            .frame(width: 130, height: 28)
                            .background(Color(nsColor: NSColor(RGB.yellow)))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            Divider()
            Text("Keys").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 6) {
                ForEach(MarkdownHelp.keys, id: \.0) { key, text in
                    GridRow {
                        Text(key).font(.body.monospaced())
                        Text(text)
                    }
                }
            }
        }
        .padding(20)
        .fixedSize()
    }
}

/// The example as a note shows it.
private struct Preview: NSViewRepresentable {
    let markdown: String

    func makeNSView(context: Context) -> NoteTextView {
        let view = NoteTextView(size: CGSize(width: 130, height: 28))
        view.isEditable = false
        view.isSelectable = false
        view.showsSymbolsAtCursor = false
        view.apply(style: NoteStyle(padding: .small), color: .yellow)
        view.replaceTextFromDisk(markdown)
        return view
    }

    func updateNSView(_ view: NoteTextView, context: Context) {}
}
