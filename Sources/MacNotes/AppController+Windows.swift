import AppKit

/// Notes that are always on top would also cover the settings, the library and the other windows of this app. While one of
/// those is used, they step back behind it.
extension AppController {
    func followOwnWindows() {
        let names = [
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.willCloseNotification,
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
        ]
        for name in names {
            NotificationCenter.default.addObserver(self, selector: #selector(ownWindowsChanged), name: name, object: nil)
        }
    }

    /// Not at once: a window that closes is still visible, and the keyboard may be on its way to the next one.
    @objc private func ownWindowsChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.setNotesStepBack(Self.notesStepBack(isActive: NSApp.isActive, key: NSApp.keyWindow, windows: NSApp.windows))
        }
    }

    static func notesStepBack(isActive: Bool, key: NSWindow?, windows: [NSWindow]) -> Bool {
        isActive && !(key is NotePanel) && windows.contains {
            $0.isVisible && $0.level == .normal && $0.styleMask.contains(.titled) && !($0 is NSPanel)
        }
    }

    func setNotesStepBack(_ stepBack: Bool) {
        guard stepBack != areNotesBack else { return }
        areNotesBack = stepBack
        updateWindows()
        keepUsedWindowInFront()
    }

    /// A window that changes its level, or is shown, comes in front of the others there.
    func keepUsedWindowInFront() {
        guard areNotesBack, let window = NSApp.keyWindow, !(window is NotePanel) else { return }
        window.orderFront(nil)
    }
}
