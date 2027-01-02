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
    var group: String? { didSet { groupChanged(from: shownGroup(oldValue, focus)) } }
    /// Set by a Focus, and stronger than the choice by hand.
    var focus: FocusChoice? { didSet { groupChanged(from: shownGroup(group, oldValue)) } }
    var shownGroup: String? { shownGroup(group, focus) }

    private func shownGroup(_ group: String?, _ focus: FocusChoice?) -> String? {
        switch focus {
        case nil: group
        case .all: nil
        case .only(let group): group
        }
    }

    /// Who chooses a group wants to see only that, but not lose the note they are writing in.
    private func groupChanged(from old: String?) {
        if shownGroup != old { opened = opened.filter(isInUse) }
    }

    /// Opened although they belong to another app or group. They stay until the next change of app or group.
    private var opened: Set<String> = []
    /// Whether a note has the keyboard, or one of its windows.
    var isInUse: (String) -> Bool = { _ in false }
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
    /// Of large ones, for a note with many. Kept apart, so that these do not push each other out.
    private let lessSharp = NSCache<NSString, LessSharp>()
    private final class LessSharp {
        let image: NSImage, pixelsBefore: CGFloat

        init(_ image: NSImage, pixelsBefore: CGFloat) { (self.image, self.pixelsBefore) = (image, pixelsBefore) }
    }
    /// Files that hold no image that can be shown.
    private var refused: Set<String> = []
    /// How long images were loaded since other things had their turn.
    private var busy: TimeInterval = 0
    private static let longestTurn: TimeInterval = 0.25
    private let waiting = NSHashTable<NoteTextView>.weakObjects()
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var later: (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> Void = { time, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: work)
    }
    var decode: (Data) -> CGImage? = NoteImages.decode

    init(store: NoteStore) {
        self.store = store
        cache.totalCostLimit = 200_000_000
        lessSharp.totalCostLimit = 250_000_000
    }

    func image(_ path: String, canBeSharp: (CGFloat) -> Bool = { _ in true }) -> NSImage? {
        // By the file and not by its name, which can be written in many ways.
        guard let stamp = store.imageStamp(path), !refused.contains(stamp) else { return nil }
        let key = stamp as NSString
        if let small = lessSharp.object(forKey: key), !canBeSharp(small.pixelsBefore) { return small.image }
        if let image = cache.object(forKey: key) { return canBeSharp(ImageBudget.pixels(of: image)) ? image : makeLessSharp(image, key) }
        let start = clock()
        defer { spent(clock() - start) }
        // One that could not be read is tried again.
        guard let data = store.imageData(path) else { return nil }
        guard let image = decode(data) else {
            refused.insert(stamp)
            return nil
        }
        let result = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        guard canBeSharp(ImageBudget.pixels(of: result)) else { return makeLessSharp(result, key) }
        cache.setObject(result, forKey: key, cost: image.width * image.height * 4)
        return result
    }

    /// Some images take a second to open, and a note can have 100. The view gets its turn later.
    func mustWait(for path: String, canBeSharp: (CGFloat) -> Bool, in view: NoteTextView) -> Bool {
        guard busy > Self.longestTurn else { return false }
        // Not for one that `image` does not have to open again.
        if let key = store.imageStamp(path) as NSString? {
            if cache.object(forKey: key) != nil { return false }
            if let small = lessSharp.object(forKey: key), !canBeSharp(small.pixelsBefore) { return false }
        }
        waiting.add(view)
        return true
    }

    private func spent(_ time: TimeInterval) {
        let isFirst = busy == 0
        busy += max(time, .leastNonzeroMagnitude)
        if isFirst { later(0) { [weak self] in self?.endTurn() } }
    }

    private func endTurn() {
        guard waiting.count > 0 else { return busy = 0 }
        later(2 * busy) { [weak self] in
            guard let self else { return }
            busy = 0
            let views = waiting.allObjects
            waiting.removeAllObjects()
            for view in views { view.loadWaitingImages() }
        }
    }

    private func makeLessSharp(_ image: NSImage, _ key: NSString) -> NSImage? {
        guard let small = ImageBudget.lessSharp(image) else { return nil }
        let cost = Int(ImageBudget.pixels(of: small)) * 4
        lessSharp.setObject(LessSharp(small, pixelsBefore: ImageBudget.pixels(of: image)), forKey: key, cost: cost)
        return small
    }
}
