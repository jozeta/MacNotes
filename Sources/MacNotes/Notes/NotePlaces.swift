import AppKit
import MacNotesCore

/// Decides which moves of a note count as its new place. When a display is disconnected, macOS and the app move its notes
/// to another one: that is not remembered, so that they can return.
@MainActor
final class NotePlaces {
    /// Called when a note has a new place.
    var onMove: ((String, CGRect) -> Void)?
    /// The usable areas.
    var screens: () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) }
    /// Whole displays: unlike the usable areas, they stay the same when the Dock changes.
    var displays: () -> [CGRect] = { NSScreen.screens.map(\.frame) }
    /// Runs something when macOS is done moving windows around a change of displays.
    var later: (@escaping @MainActor () -> Void) -> Void = { step in
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated(step) }
    }

    private var knownDisplays: [CGRect] = []
    private var knownScreens: [CGRect] = []
    /// The displays that notes were opened on exactly where they were left. They return there too.
    private var openedOn: [String: [CGRect]] = [:]
    private var pendingMoves: [String: (frame: CGRect, step: Int)] = [:]
    private var step = 0
    /// The last change of displays, until macOS is done with it.
    private var change: Int?
    /// While the app itself moves the notes.
    private var isPlacing = false

    /// The connected displays. macOS gives them in any order.
    var current: [CGRect] { displays().sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) } }

    func start() {
        knownDisplays = current
        knownScreens = screens()
    }

    func opened(_ id: String) { openedOn[id] = current }

    func moved(_ id: String, to frame: CGRect, byUser: Bool) {
        guard !isPlacing else { return }
        if byUser {
            pendingMoves[id] = nil
            return remember(id, frame)
        }
        guard current == knownDisplays, change == nil else { return }
        // Not with the mouse: a window manager, or macOS just before it tells that a display is gone. Wait and see.
        step += 1
        pendingMoves[id] = (frame, step)
        later { [weak self, step] in
            guard let self, pendingMoves[id]?.step == step else { return }
            commit([id])
        }
    }

    /// Without waiting any longer, before the app quits.
    func commitMoves() { commit(Array(pendingMoves.keys)) }

    private func commit(_ ids: [String]) {
        // The displays changed, but macOS has not told yet.
        guard current == knownDisplays else { return pendingMoves = [:] }
        for id in ids {
            if let move = pendingMoves.removeValue(forKey: id) { remember(id, move.frame) }
        }
    }

    private func remember(_ id: String, _ frame: CGRect) {
        openedOn[id] = nil
        onMove?(id, frame)
    }

    /// Also called when only the usable areas changed.
    func displaysChanged(place: () -> Void) {
        // If nothing is different, a display was gone for a moment. While macOS is busy, wait again with every news.
        let onlyAreasChanged = current == knownDisplays && screens() != knownScreens
        if !onlyAreasChanged || change != nil {
            pendingMoves = [:]
            step += 1
            change = step
            later { [weak self, step] in
                if self?.change == step { self?.change = nil }
            }
        }
        start()
        isPlacing = true
        place()
        isPlacing = false
    }

    /// Where a note belongs, or nil if its place was made for other displays.
    func frame(for note: Note) -> CGRect? {
        if let move = pendingMoves[note.id] { return move.frame }
        guard let frame = note.frame else { return nil }
        return note.displays == knownDisplays || openedOn[note.id] == knownDisplays ? frame : nil
    }
}
