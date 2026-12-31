import AppKit
import MacNotesCore

enum FocusChoice: Equatable { case all, only(String) }

/// Decides which of the notes on screen are visible at the moment.
@MainActor
final class NoteVisibility {
    /// Out of sight until Show All or the next start.
    var hiddenForNow: Set<String> = []
    /// The ids of those that exist.
    var groups = NoteGroup.standard.map(\.id)
    /// Chosen by hand.
    var group: String?
    /// Set by a Focus, and stronger than the choice by hand.
    var focus: FocusChoice?
    var shownGroup: String? {
        switch focus {
        case nil: group
        case .all: nil
        case .only(let group): group
        }
    }
    /// Opened although they belong to another app or group. They stay until the next change of app.
    private var opened: Set<String> = []
    private(set) var frontApp: String?
    private var onChange: () -> Void = {}

    func start(_ onChange: @escaping () -> Void) {
        self.onChange = onChange
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        if let app = NSWorkspace.shared.frontmostApplication, app != .current { frontApp = app.bundleIdentifier }
    }

    @objc private func activated(_ notification: Notification) {
        // MacNotes itself does not count: its notes must not vanish when the library is opened.
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app != .current else { return }
        cameToFront(app.bundleIdentifier)
    }

    func cameToFront(_ bundleID: String?) {
        frontApp = bundleID
        opened = []
        onChange()
    }

    func open(_ id: String) {
        hiddenForNow.remove(id)
        opened.insert(id)
    }

    func isOpened(_ id: String) -> Bool { opened.contains(id) }
    func close(_ ids: [String]) { opened.subtract(ids) }

    func keepOnly(_ ids: Set<String>) {
        hiddenForNow.formIntersection(ids)
        opened.formIntersection(ids)
    }

    func shows(_ note: Note, isRinging: Bool) -> Bool {
        if hiddenForNow.contains(note.id) { return false }
        if isRinging || opened.contains(note.id) { return true }
        return (note.app == nil || note.app?.bundleID == frontApp) && note.isShown(in: shownGroup, of: groups)
    }

    /// Apps with windows, by name.
    static var runningApps: [FollowedApp] {
        var seen: Set<String> = []
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current }
            .compactMap { app in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return FollowedApp(bundleID: id, name: app.localizedName ?? id)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// The images in notes, read once for as long as their files do not change.
@MainActor
final class NoteImageCache {
    private let store: NoteStore
    private let cache = NSCache<NSString, NSImage>()
    /// Files that hold no image that can be shown.
    private var refused: Set<String> = []
    var decode: (Data) -> CGImage? = NoteImages.decode

    init(store: NoteStore) {
        self.store = store
        cache.totalCostLimit = 200_000_000
    }

    func image(_ path: String) -> NSImage? {
        // By the file and not by its name, which can be written in many ways.
        guard let stamp = store.imageStamp(path), !refused.contains(stamp) else { return nil }
        if let image = cache.object(forKey: stamp as NSString) { return image }
        // One that could not be read is tried again.
        guard let data = store.imageData(path) else { return nil }
        guard let image = decode(data) else {
            refused.insert(stamp)
            return nil
        }
        let result = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        cache.setObject(result, forKey: stamp as NSString, cost: image.width * image.height * 4)
        return result
    }
}
