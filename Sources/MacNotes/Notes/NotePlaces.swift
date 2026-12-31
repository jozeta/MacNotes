import AppKit
import MacNotesCore

/// Decides which moves of a note count as its new place. When a display is disconnected, macOS and the app move its notes
/// to another one: that is not remembered, so that they can return.
@MainActor
final class NotePlaces {
    /// Called when a note has a new place.
    var onMove: ((String, CGRect) -> Void)?
    /// Called when macOS is done moving windows around a change of displays.
    var onSettled: (() -> Void)?
    /// The usable areas.
    var screens: () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) }
    /// Whole displays: unlike the usable areas, they stay the same when the Dock changes.
    var displays: () -> [CGRect] = { NSScreen.screens.map(\.frame) }
    /// A window that moves meanwhile is moved by the user.
    var isMouseDown = { NSEvent.pressedMouseButtons != 0 }
    /// Runs something when macOS is done moving windows around a change of displays.
    var later: (@escaping @MainActor () -> Void) -> Void = { step in
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated(step) }
    }

    private var knownDisplays: [CGRect] = []
    private var knownScreens: [CGRect] = []
    /// The displays that notes were opened on exactly where they were left. They return there too.
    private var openedOn: [String: [[CGRect]]] = [:]
    private struct Move { let frame: CGRect, isToOtherDisplay: Bool, step: Int }
    private var pendingMoves: [String: Move] = [:]
    private var step = 0
    /// The last change of displays, until macOS is done with it.
    private var change: Int?
    /// Where notes were before Tidy Up, until one is moved by hand or the displays change.
    private(set) var beforeTidy: [String: CGRect] = [:]
    /// While the app itself moves the notes.
    private var isPlacing = false

    /// The connected displays. macOS gives them in any order.
    var current: [CGRect] { sorted(displays()) }

    func start() {
        knownDisplays = current
        knownScreens = sorted(screens())
    }

    private func sorted(_ frames: [CGRect]) -> [CGRect] { frames.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) } }

    func opened(_ id: String) { openedOn[id, default: []].append(current) }

    func moved(_ id: String, from old: CGRect?, to frame: CGRect, byUser: Bool) {
        guard !isPlacing else { return }
        if byUser {
            beforeTidy = [:]
            pendingMoves[id] = nil
            return remember(id, frame)
        }
        guard current == knownDisplays, change == nil else { return }
        // Not with the mouse: a window manager, or macOS just before it tells that a display is gone. Wait and see.
        step += 1
        pendingMoves[id] = Move(frame: frame, isToOtherDisplay: old.flatMap(display) != display(of: frame), step: step)
        later { [weak self, step] in
            guard let self, pendingMoves[id]?.step == step else { return }
            commit([id])
        }
    }

    /// If a window is where it is because the user wants it there, as far as is known.
    func isSettled(_ id: String) -> Bool { change == nil && pendingMoves[id] == nil && current == knownDisplays }

    /// All notes at once, by Tidy Up or its undo.
    func tidied(_ frames: [String: CGRect], before: [String: CGRect]) {
        for (id, frame) in frames {
            pendingMoves[id] = nil
            remember(id, frame)
        }
        beforeTidy = before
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
        // If nothing is different, but notes went to another display, theirs was gone for a moment.
        let wasGone = sorted(screens()) == knownScreens && pendingMoves.values.contains(where: \.isToOtherDisplay)
        // While macOS is busy, wait again with every news.
        if current != knownDisplays || wasGone || change != nil {
            beforeTidy = [:]
            pendingMoves = [:]
            step += 1
            change = step
            settle(step)
        }
        start()
        isPlacing = true
        place()
        isPlacing = false
    }

    private func settle(_ step: Int) {
        later { [weak self] in
            guard let self, change == step else { return }
            // A note that is dragged at this moment must not be taken away.
            if isMouseDown() { return settle(step) }
            change = nil
            onSettled?()
        }
    }

    /// The display that most of a note is on.
    private func display(of frame: CGRect) -> CGRect? {
        func area(_ display: CGRect) -> CGFloat {
            let part = display.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        return current.max { area($0) < area($1) }
    }

    /// Where a note belongs, or nil if its place was made for other displays.
    func frame(for note: Note) -> CGRect? {
        if let move = pendingMoves[note.id] { return move.frame }
        guard let frame = note.frame else { return nil }
        let homes = openedOn[note.id] ?? []
        // Saved by a version that did not say for which displays: all we know is whether it can be reached.
        if note.displays == nil, homes.isEmpty { return FramePlacement.visible(frame, screens: screens()) == frame ? frame : nil }
        return note.displays == knownDisplays || homes.contains(knownDisplays) ? frame : nil
    }
}

extension AppController {
    /// Windows that macOS moved meanwhile were not dragged. Which are on their own desktop is asked again.
    func displaysSettled() {
        windows.values.forEach { $0.isAtHome = false }
        updateWindows()
    }

    func windowMoved(to frame: CGRect, for id: String, byUser: Bool) {
        places.moved(id, from: store.notes.first { $0.id == id }?.frame, to: frame, byUser: byUser)
    }

    @objc func screensChanged() {
        places.displaysChanged {
            for note in store.notes { windows[note.id]?.place(at: places.frame(for: note), on: places.screens()) }
        }
    }
}
