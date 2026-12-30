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
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { Self.mayTakeFocus }

    /// ⌘W: a frameless window has no close button for the system to press.
    override func performClose(_ sender: Any?) { onClose?() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateUserInterfaceItem(item)
    }
}
