import AppKit

/// Notes that are always on top would also cover the settings, the library and the other windows of this app. While one of
/// those is used, they step back behind it.
extension AppController {
    func followOwnWindows() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        let names = [
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.willCloseNotification,
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
        ]
        for name in names {
            NotificationCenter.default.addObserver(self, selector: #selector(ownWindowsChanged), name: name, object: nil)
        }
    }

    /// Transparent notes are solid while macOS reduces transparency.
    @objc private func displayOptionsChanged() { updateWindows() }

    /// Not at once: a window that closes is still visible, and the keyboard may be on its way to the next one.
    @objc private func ownWindowsChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let colorsNote = colorNoteID.map { self.windows[$0] != nil } ?? false
            setNotesStepBack(Self.notesStepBack(
                isActive: NSApp.isActive, key: NSApp.keyWindow, windows: NSApp.windows, colorsNote: colorsNote))
        }
    }

    /// `colorsNote` is whether the colour panel is open for a note.
    static func notesStepBack(isActive: Bool, key: NSWindow?, windows: [NSWindow], colorsNote: Bool) -> Bool {
        // Its popovers and alerts belong to it.
        let isOfNote = key is NotePanel || key?.parent is NotePanel || key?.sheetParent is NotePanel
        let isNoteUsed = isOfNote || (colorsNote && key is NSColorPanel)
        return isActive && !isNoteUsed && windows.contains { isMainWindow($0) && $0.isVisible && $0.level == .normal }
    }

    /// The settings, the library, the help and the update window, but no panel or popover.
    static func isMainWindow(_ window: NSWindow) -> Bool { window.styleMask.contains(.titled) && !(window is NSPanel) }

    func setNotesStepBack(_ stepBack: Bool) {
        guard stepBack != areNotesBack else { return }
        areNotesBack = stepBack
        updateWindows()
        keepUsedWindowInFront()
    }

    /// A window that changes its level, or is shown, comes in front of the others there.
    func keepUsedWindowInFront() {
        if areNotesBack {
            // The keyboard may be in the colour panel, which was opened from the settings.
            NSApp.orderedWindows.first { Self.isMainWindow($0) && $0.isVisible && $0.level == .normal }?.orderFront(nil)
        }
        // Also when the notes come forward again: the colour panel of a note floats like they do.
        if let window = NSApp.keyWindow, !(window is NotePanel) { window.orderFront(nil) }
    }
}
