import AppKit
import MacNotesCore

/// A frameless note window. It takes keyboard input without bringing the whole app to the front, so the app you were
/// in gets the keyboard back when the note is hidden.
final class NotePanel: NSPanel {
    var onClose: (() -> Void)?
    /// Off while the app starts: macOS would otherwise give the keyboard to a restored note, in the middle of your typing.
    static var mayTakeFocus = false

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        minSize = FramePlacement.minimumSize
        animationBehavior = .none
    }

    /// Just above the desktop icons: clicks go to the note rather than to Finder.
    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    /// A raised note is in front of everything, whatever its position: while it is being edited, or rings.
    func apply(position: PositionMode, raised: Bool) {
        let level: NSWindow.Level = switch position {
        case .onTop: .floating
        case .normal: raised ? .floating : .normal
        case .desktop: raised ? .floating : Self.desktopLevel
        }
        let behavior: NSWindow.CollectionBehavior = switch position {
        case .onTop: [.canJoinAllSpaces, .fullScreenAuxiliary]
        case .normal: []
        case .desktop: [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
        if self.level != level { self.level = level }
        if collectionBehavior != behavior { collectionBehavior = behavior }
    }

    override var canBecomeKey: Bool { Self.mayTakeFocus }

    /// ⌘W: a frameless window has no close button for the system to press.
    override func performClose(_ sender: Any?) { onClose?() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateUserInterfaceItem(item)
    }
}
