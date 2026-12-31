import MacNotesCore
import SwiftUI

/// A small note in the look of a theme.
struct ThemeTile: View {
    let theme: ThemeID
    let color: RGB
    let isSelected: Bool
    let choose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private static let size = CGSize(width: 66, height: 62)

    var body: some View {
        let paper = NotePaper(theme: theme, color: color, isDark: colorScheme == .dark)
        Button(action: choose) {
            VStack(spacing: 4) {
                Image(size: Self.size) { context in
                    context.withCGContext { cgContext in
                        cgContext.translateBy(x: 0, y: Self.size.height)
                        // Smaller than a note, with everything in proportion.
                        cgContext.scaleBy(x: 0.6, y: -0.6)
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: false)
                        draw(paper)
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
                .overlay {
                    Text("Aa")
                        .font(Font(NoteTextView.font(for: NoteStyle(theme: theme, fontSize: 17)) as CTFont))
                        .foregroundStyle(Color(nsColor: theme.hasTitleLine ? paper.accentColor : paper.textColor))
                        .offset(x: theme == .notebook ? 8 : 0, y: theme == .window ? 5 : theme == .list ? -9 : -1)
                }
                Text(theme.title).font(.callout).fontWeight(isSelected ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: isSelected ? 2 : 0) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.title) theme")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func draw(_ paper: NotePaper) {
        let bounds = CGRect(x: 0, y: 0, width: Self.size.width / 0.6, height: Self.size.height / 0.6)
        let rect = CGRect(x: 10, y: 14, width: 90, height: 74)
        paper.drawShadow(.light, around: rect, in: bounds)
        paper.draw(in: rect)
        if theme == .kraft { paper.drawTape(in: rect) }
        guard theme == .list else { return }
        NSColor(Theme.card(isDark: paper.isDark)).setFill()
        NSBezierPath(roundedRect: CGRect(x: rect.minX + 9, y: rect.minY + 10, width: 72, height: 28), xRadius: 7, yRadius: 7).fill()
    }
}

extension ThemeID {
    var title: String {
        switch self {
        case .mac: "Mac"
        case .glass: "Glass"
        case .window: "Window"
        case .widget: "Widget"
        case .list: "List"
        case .page: "Page"
        case .realistic: "Realistic"
        case .cartoon: "Cartoon"
        case .notebook: "Notebook"
        case .slate: "Slate"
        case .kraft: "Kraft"
        }
    }
}
