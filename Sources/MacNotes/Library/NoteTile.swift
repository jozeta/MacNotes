import MacNotesCore
import SwiftUI

/// A note in the library: its first line, a little of the rest, and where it is.
struct NoteTile: View {
    static let height: CGFloat = 126

    let note: Note
    let isSelected: Bool
    var label: NoteLabel?

    var body: some View {
        let isDark = NoteColors.textIsDark(on: note.color), progress = note.progress
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(note.title).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                if note.isPinned { Image(systemName: "pin.fill").font(.caption).accessibilityLabel("Pinned") }
            }
            if let progress { Text("\(progress.done) of \(progress.total) done").font(.callout) }
            Text(note.excerpt).font(.callout).lineLimit((progress == nil ? 3 : 2) - (label == nil ? 0 : 1))
            Spacer(minLength: 0)
            if let label {
                Text(label.title.uppercased()).font(.caption).fontWeight(.semibold).lineLimit(1)
                    .foregroundStyle(NoteColors.textIsDark(on: label.color) ? Color.black : .white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color(nsColor: NSColor(label.color)), in: .rect(cornerRadius: 3))
                    .accessibilityLabel("Label: \(label.title)")
            }
            ViewThatFits(in: .horizontal) {
                footer(showsPlace: true)
                // With an alarm on another day there is only room for the symbol.
                footer(showsPlace: false)
            }
            .font(.caption)
            .labelStyle(TightLabelStyle())
            .opacity(NoteColors.textOpacity(0.8, on: note.color, contrast: 4.5))
        }
        .foregroundStyle(isDark ? Color.black : .white)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height)
        .background(Color(nsColor: NSColor(note.color)), in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.black.opacity(0.12)) }
        .padding(4)
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.tint, lineWidth: isSelected ? 3 : 0) }
        .contentShape(.rect)
    }

    private func footer(showsPlace: Bool) -> some View {
        HStack(spacing: 4) {
            if showsPlace {
                Label(place.title, systemImage: place.symbol)
            } else {
                Image(systemName: place.symbol).accessibilityLabel(place.title)
            }
            Spacer(minLength: 0)
            if let alarm = note.ringsAt { Label(AlarmText.time(alarm), systemImage: "alarm").monospacedDigit() }
        }
        .lineLimit(1)
    }

    private var place: (title: String, symbol: String) {
        switch note.state {
        case .onScreen: ("On screen", "macwindow")
        case .hidden: ("Hidden", "eye.slash")
        case .trashed: ("In trash", "trash")
        }
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}
