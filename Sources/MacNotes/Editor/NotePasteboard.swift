import AppKit
import MacNotesCore
import UniformTypeIdentifiers

/// The clipboard, and what is dropped: formatted text becomes Markdown, and the other way round.
@MainActor
enum NotePasteboard {
    /// Marks text copied from a note, which is Markdown already.
    static let markdownType = NSPasteboard.PasteboardType("local.macnotes.markdown")

    // MARK: Reading

    /// The text as Markdown, or as it is when it has no formatting. nil if there is no text.
    static func text(from pasteboard: NSPasteboard) -> String? {
        if let own = pasteboard.string(forType: markdownType) { return own }
        let plain = pasteboard.string(forType: .string)
        let lines = pasteboard.string(forType: .html).flatMap(RichText.lines(html:))
            ?? pasteboard.data(forType: .rtf).flatMap(lines(rtf:))
        guard let lines, RichText.hasFormatting(lines) else { return plain }
        // Each line of a link gets the whole address.
        guard !RichText.repeatsLongLinks(lines) else {
            return plain ?? lines.map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
        }
        return RichText.markdown(lines)
    }

    /// Image files, or an image without text. Apps that copy text often add a picture of it.
    static func images(from pasteboard: NSPasteboard) -> [Data] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        if !files.isEmpty {
            return files.compactMap { file in
                let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize
                // One that is too large is refused by its size alone, with a message.
                return size ?? 0 > NoteImages.maximumInput ? Data(count: NoteImages.maximumInput + 1) : try? Data(contentsOf: file)
            }
        }
        guard pasteboard.string(forType: .string) == nil else { return [] }
        return [NSPasteboard.PasteboardType.png, .tiff].lazy.compactMap { pasteboard.data(forType: $0) }.first.map { [$0] } ?? []
    }

    /// Without loading them, while something is dragged over a note.
    static func hasImages(_ pasteboard: NSPasteboard) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if pasteboard.canReadObject(forClasses: [NSURL.self], options: options) { return true }
        return pasteboard.availableType(from: [.string]) == nil && pasteboard.availableType(from: [.png, .tiff]) != nil
    }

    private static func lines(rtf: Data) -> [RichLine]? {
        guard rtf.count <= 2_000_000, let text = NSAttributedString(rtf: rtf, documentAttributes: nil) else { return nil }
        return lines(text)
    }

    static func lines(_ text: NSAttributedString) -> [RichLine] {
        let string = text.string as NSString
        var lines: [RichLine] = []
        var isCode = true
        var position = 0
        var addresses = 0
        while position < string.length {
            var next = 0, end = 0
            string.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: position, length: 0))
            let style = text.attribute(.paragraphStyle, at: position, effectiveRange: nil) as? NSParagraphStyle
            var line = RichLine(runs: [])
            var range = NSRange(location: position, length: end - position)
            if let list = style?.textLists.last {
                line.style = list.isOrdered ? .numbered : .bullet
                line.level = (style?.textLists.count ?? 1) - 1
                if list.isOrdered { line.number = text.itemNumber(in: list, at: position) }
                // The marker can be part of the text, between tabs.
                let pattern = "^\t([^\\w\\s]|\\(?\\w{1,6}([.)]\\w{1,6})*[.)]?)\t"
                let marker = string.range(of: pattern, options: .regularExpression, range: range)
                if marker.location != NSNotFound { range = NSRange(location: NSMaxRange(marker), length: end - NSMaxRange(marker)) }
            }
            text.enumerateAttributes(in: range) { attributes, part, _ in
                let font = attributes[.font] as? NSFont
                let traits = font?.fontDescriptor.symbolicTraits ?? []
                if !traits.contains(.monoSpace) { isCode = false }
                var look: RichStyle = []
                if traits.contains(.bold) { look.insert(.bold) }
                if traits.contains(.italic) { look.insert(.italic) }
                if attributes[.strikethroughStyle] as? Int ?? 0 != 0 { look.insert(.strikethrough) }
                // Enough to see that they are too long: each is copied here.
                let isTooMuch = addresses > RichText.longestLinks
                let link = isTooMuch ? nil : (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
                addresses += link?.utf8.count ?? 0
                line.runs.append(RichRun(string.substring(with: part), look, link: link))
            }
            lines.append(line)
            position = next
        }
        // Copied from a code editor: its bold words are not meant as formatting.
        return isCode ? [] : lines
    }

    // MARK: Writing

    /// Markdown for notes and plain text, and formatted text for everything else.
    static func write(_ markdown: String, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let lines = RichText.lines(markdown: markdown)
        pasteboard.setString(markdown, forType: .string)
        pasteboard.setString(markdown, forType: markdownType)
        guard RichText.hasFormatting(lines) else { return }
        pasteboard.setString(RichText.html(lines), forType: .html)
        // It repeats the address of a link for each of its parts, which can become gigabytes.
        guard !RichText.repeatsLongLinks(lines) else { return }
        let text = attributed(lines)
        if let rtf = text.rtf(from: NSRange(location: 0, length: text.length), documentAttributes: [:]) {
            pasteboard.setData(rtf, forType: .rtf)
        }
    }

    static func attributed(_ lines: [RichLine]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var numbers = NumberCounter()
        // One for each level; items of the same list share it, or each would be number 1.
        var lists: [NSTextList] = []
        for (index, line) in lines.enumerated() {
            let number = numbers.next(line)
            var size: CGFloat = 13
            var isHeading = false
            if case .heading(let level) = line.style {
                size = [22, 18, 15][min(level, 3) - 1]
                isHeading = true
            }
            let text = NSMutableAttributedString()
            let paragraph = NSMutableParagraphStyle()
            if [.bullet, .numbered, .checkbox].contains(line.style) {
                let format: NSTextList.MarkerFormat = line.style == .numbered ? .decimal : .disc
                lists = Array(lists.prefix(line.level + 1))
                if lists.count == line.level + 1, lists[line.level].markerFormat != format || number == 1 { lists.removeLast() }
                while lists.count <= line.level { lists.append(NSTextList(markerFormat: format, options: 0)) }
                paragraph.textLists = lists
                let indent = CGFloat(line.level + 1) * 24
                paragraph.tabStops = [indent - 14, indent].map { NSTextTab(textAlignment: .left, location: $0) }
                paragraph.headIndent = indent
                let marker = line.style == .numbered ? "\(number)." : "•"
                let box = line.style == .checkbox ? line.isTicked ? "☑ " : "☐ " : ""
                text.append(NSAttributedString(string: "\t\(marker)\t\(box)", attributes: [.font: NSFont.systemFont(ofSize: size)]))
            }
            for run in line.runs { text.append(attributed(run, size: size, isBold: isHeading)) }
            if index < lines.count - 1 { text.append(NSAttributedString(string: "\n")) }
            text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
            result.append(text)
        }
        return result
    }

    private static func attributed(_ run: RichRun, size: CGFloat, isBold: Bool) -> NSAttributedString {
        // Helvetica, because the system font has no name that other apps know.
        var font = NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size)
        if run.style.contains(.code) { font = NSFont(name: "Menlo", size: size - 1) ?? font }
        if isBold || run.style.contains(.bold) { font = .bold(font) }
        if run.style.contains(.italic) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if run.style.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if run.style.contains(.highlight) { attributes[.backgroundColor] = NSColor(srgbRed: 1, green: 0.87, blue: 0.4, alpha: 1) }
        if let url = run.link.flatMap(LinkPolicy.openableURL) { attributes[.link] = url }
        return NSAttributedString(string: run.text, attributes: attributes)
    }
}
