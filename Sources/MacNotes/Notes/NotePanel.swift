import AppKit
import MacNotesCore

/// A frameless note window. It takes keyboard input without bringing the whole app to the front, so the app you were
/// in gets the keyboard back when the note is hidden.
final class NotePanel: NSPanel {
    var onClose: (() -> Void)?
    let shadowPanel = ShadowPanel()
    /// Off while the app starts: macOS would otherwise give the keyboard to a restored note, in the middle of your typing.
    static var mayTakeFocus = false

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false // the theme draws its own
        minSize = FramePlacement.minimumSize
        animationBehavior = .none
        shadowPanel.follow(frame)
        addChildWindow(shadowPanel, ordered: .below)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        shadowPanel.follow(frame)
    }

    /// Just above the desktop icons: clicks go to the note rather than to Finder.
    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    /// A raised note is in front of everything, whatever its position: while it is being edited, or rings.
    /// `stepsBack` is for a window of this app that is used now. A note that stays on its desktop is on no other.
    func apply(position: PositionMode, raised: Bool, stepsBack: Bool = false, staysOnDesktop: Bool = false) {
        let level: NSWindow.Level = switch position {
        case .onTop: stepsBack && !raised ? .normal : .floating
        case .normal: raised ? .floating : .normal
        case .desktop: raised ? .floating : Self.desktopLevel
        }
        let behavior = Self.behavior(position: position, raised: raised, staysOnDesktop: staysOnDesktop)
        for window in [self, shadowPanel] {
            if window.level != level { window.level = level }
            if window.collectionBehavior != behavior { window.collectionBehavior = behavior }
        }
    }

    private static func behavior(position: PositionMode, raised: Bool, staysOnDesktop: Bool) -> NSWindow.CollectionBehavior {
        var behavior: NSWindow.CollectionBehavior = position == .desktop ? [.stationary, .ignoresCycle] : []
        // Also in a full-screen app when it is raised. One that stays on its desktop can be opened there for a moment.
        if raised || staysOnDesktop || position == .onTop { behavior.insert(.fullScreenAuxiliary) }
        if !staysOnDesktop { behavior.insert(.canJoinAllSpaces) } else if position != .desktop { behavior.insert(.managed) }
        return behavior
    }

    override func close() {
        removeChildWindow(shadowPanel)
        shadowPanel.close()
        super.close()
    }

    /// Whether macOS may give it the keyboard by itself, such as when another window closes. A note behind other apps must
    /// not get it that way: you would type in a note you cannot see.
    var takesKeyboardUnasked: () -> Bool = { true }

    override var canBecomeKey: Bool {
        Self.mayTakeFocus && (isKeyWindow || takesKeyboardUnasked() || isClick(NSApp.currentEvent))
    }

    func isClick(_ event: NSEvent?) -> Bool {
        guard let event, event.windowNumber == windowNumber else { return false }
        return [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
    }

    /// ⌘W: a frameless window has no close button for the system to press.
    override func performClose(_ sender: Any?) { onClose?() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateUserInterfaceItem(item)
    }
}
