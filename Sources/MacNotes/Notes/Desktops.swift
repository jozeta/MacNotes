import AppKit
import MacNotesCore

/// The desktops of Mission Control. macOS has no official way to tell them apart, so this asks its window server which there are
/// and which is shown, and changes nothing. If a later macOS no longer answers, all notes are on all desktops.
@MainActor
final class Desktops {
    struct Display: Equatable {
        /// Of the display, or of all if they share their desktops.
        let frame: CGRect
        /// nil while an app is in full screen there: its desktop goes away again.
        let current: String?
        /// What is shown, also if it is an app in full screen.
        let space: String?
        /// In the order of Mission Control.
        let desktops: [String]
        /// Of the first one. The numbers go on from one display to the next.
        let firstNumber: Int
    }

    /// So long after a window is shown, macOS knows on which desktop it is.
    static let answerTime: TimeInterval = 0.3

    static var isAvailable: Bool { WindowServer.shared != nil }

    var read: () -> [Display] = { WindowServer.shared?.displays() ?? [] }
    /// The desktop that a window is on.
    var find: (NSWindow) -> String? = { WindowServer.shared?.desktop(of: $0) }
    private(set) var displays: [Display] = []

    func refresh() { displays = read() }

    func exists(_ desktop: String?) -> Bool { desktop.map { id in displays.contains { $0.desktops.contains(id) } } ?? false }
    func isShown(_ desktop: String) -> Bool { displays.contains { $0.current == desktop } }
    func isOnScreen(_ space: String) -> Bool { displays.contains { $0.space == space } }

    func display(at frame: CGRect) -> Display? {
        let middle = CGPoint(x: frame.midX, y: frame.maxY - FramePlacement.stripHeight / 2)
        return displays.first { $0.frame.contains(middle) } ?? displays.first
    }
}

/// Questions to the window server. Its functions are not in the SDK, so they are looked up, and may be missing.
@MainActor
private final class WindowServer {
    static let shared = WindowServer()

    private typealias Connection = @convention(c) () -> Int32
    private typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias SpacesOfWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let connection: Int32
    private let spaces: Spaces
    private let spacesOfWindows: SpacesOfWindows

    private init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let connection = dlsym(library, "SLSMainConnectionID"), let spaces = dlsym(library, "SLSCopyManagedDisplaySpaces"),
              let ofWindows = dlsym(library, "SLSCopySpacesForWindows") else { return nil }
        self.connection = unsafeBitCast(connection, to: Connection.self)()
        self.spaces = unsafeBitCast(spaces, to: Spaces.self)
        spacesOfWindows = unsafeBitCast(ofWindows, to: SpacesOfWindows.self)
    }

    private struct Space {
        let id: String, number: Int, isDesktop: Bool

        init?(_ values: Any?) {
            guard let values = values as? [String: Any], let id = values["uuid"] as? String, let number = values["id64"] as? Int
            else { return nil }
            // The very first desktop of a Mac has no id.
            self.id = id.isEmpty ? "first" : id
            self.number = number
            isDesktop = values["type"] as? Int == 0
        }
    }

    private struct SpacesOfDisplay { let display: String, current: Space?, spaces: [Space] }

    private func all() -> [SpacesOfDisplay] {
        let displays = spaces(connection)?.takeRetainedValue() as? [[String: Any]] ?? []
        return displays.map { display in
            SpacesOfDisplay(
                display: display["Display Identifier"] as? String ?? "", current: Space(display["Current Space"]),
                spaces: (display["Spaces"] as? [Any] ?? []).compactMap(Space.init))
        }
    }

    func displays() -> [Desktops.Display] {
        var number = 1
        return all().map { all in
            let desktops = all.spaces.filter(\.isDesktop).map(\.id)
            defer { number += desktops.count }
            // With one set of desktops for all displays, the name is "Main".
            let frame = NSScreen.screens.first { $0.displayID == all.display }?.frame ?? .infinite
            let shown = all.current.flatMap { $0.isDesktop && desktops.contains($0.id) ? $0.id : nil }
            return Desktops.Display(
                frame: frame, current: shown, space: all.current?.id, desktops: desktops, firstNumber: number)
        }
    }

    func desktop(of window: NSWindow) -> String? {
        let found = spacesOfWindows(connection, 7, [window.windowNumber] as CFArray)?.takeRetainedValue() as? [Int] ?? []
        guard found.count == 1 else { return nil }
        return all().flatMap(\.spaces).first { $0.number == found[0] }?.id
    }
}

private extension NSScreen {
    var displayID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let id = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, id) as String
    }
}

// MARK: Notes on one desktop

/// Where a note is to be seen.
enum NoteShowing { case here, onOtherDesktop, hidden }

extension AppController {
    /// Where a new note belongs. nil for all desktops.
    func desktop(for frame: CGRect) -> String? {
        guard preferences.newNotesStayOnDesktop else { return nil }
        desktops.refresh()
        return desktops.display(at: frame)?.current
    }

    /// Those that were opened here for a moment go back to their own.
    @objc func desktopChanged() {
        visibility.close(store.notes.filter { $0.desktop != nil }.map(\.id))
        updateWindows()
    }

    func showing(_ note: Note, isRinging: Bool) -> NoteShowing {
        guard visibility.shows(note, isRinging: isRinging) else { return .hidden }
        guard let desktop = note.desktop, desktops.exists(desktop), !desktops.isShown(desktop) else { return .here }
        return isRinging || visibility.isOpened(note.id) ? .here : .onOtherDesktop
    }

    /// A note that was moved to another display belongs to the desktop there.
    func desktop(of note: Note, at frame: CGRect) -> String? {
        guard let desktop = note.desktop else { return nil }
        desktops.refresh()
        guard desktops.exists(desktop), let display = desktops.display(at: frame), !display.desktops.contains(desktop) else {
            return desktop
        }
        return display.current ?? desktop
    }
}

extension NoteWindowController {
    var staysOnDesktop: Bool { controller.desktops.exists(note.desktop) }

    /// macOS shows and hides the window with its desktop. It only has to be put there once, when that desktop is shown.
    func show(_ showing: NoteShowing) {
        let desktops = controller.desktops, place = panel.isVisible && staysOnDesktop ? desktops.find(panel) : nil
        if showing == .hidden || !staysOnDesktop { isAtHome = false }
        if let place, showing != .hidden, wasMoved(to: place) { return }
        switch showing {
        case .hidden: setVisible(false)
        case .here:
            // A window that is taken away and shown again comes to what is shown now.
            if let place, !desktops.isOnScreen(place) {
                isAtHome = false
                setVisible(false)
            }
            setVisible(true)
            if staysOnDesktop, !isAtHome { askForHome() }
        case .onOtherDesktop:
            // It was here for a moment, or has just been given another desktop.
            // Between two desktops, while it is dragged, macOS names none.
            guard place != note.desktop, place != nil || !isAtHome else { return }
            isAtHome = false
            setVisible(false)
        }
    }

    /// From its own desktop to another, which is then its own.
    private func wasMoved(to place: String) -> Bool {
        if place == note.desktop { isAtHome = true }
        guard isAtHome, place != note.desktop, controller.desktops.exists(place) else { return false }
        // By the user, unless macOS is moving windows because a display comes or goes.
        if controller.places.isSettled(id) { belong(to: place) }
        return true
    }

    /// The user may drag it before anything else changes, and macOS does not know at once where a new window is.
    func askForHome() {
        isAtHome = false
        DispatchQueue.main.asyncAfter(deadline: .now() + Desktops.answerTime) { [weak self] in self?.noticeHome() }
    }

    private func noticeHome() {
        if panel.isVisible, staysOnDesktop, controller.desktops.find(panel) == note.desktop { isAtHome = true }
    }

    private func belong(to desktop: String) {
        leave(for: desktop)
        controller.store.update(id) { $0.desktop = desktop }
        controller.scheduleSave()
    }

    /// One that was opened by hand would stay here, or come back.
    private func leave(for desktop: String?) {
        controller.desktops.refresh()
        guard let desktop, !controller.desktops.isShown(desktop) else { return }
        controller.visibility.close([id])
    }

    @objc func setDesktop(_ sender: NSMenuItem) {
        let desktop = sender.representedObject as? String
        isAtHome = false
        leave(for: desktop)
        controller.change(id) { $0.desktop = desktop }
    }
}
