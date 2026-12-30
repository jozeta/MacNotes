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
    /// How long macOS may go on moving windows around a change of displays.
    var settleTime: TimeInterval = 2

    private lazy var knownDisplays = displays()
    /// The displays that were connected when each note got its place.
    private var homes: [String: [CGRect]] = [:]
    private var pendingMoves: [String: CGRect] = [:]
    private var quietUntil = Date.distantPast
    /// While the app itself moves the notes.
    private var isPlacing = false

    /// A note was opened exactly where it was left.
    func opened(_ id: String) {
        if homes[id] == nil { homes[id] = displays() }
    }

    func moved(_ id: String, to frame: CGRect, byUser: Bool) {
        guard !isPlacing else { return }
        if byUser {
            pendingMoves[id] = nil
            return remember(id, frame)
        }
        guard displays() == knownDisplays, Date.now >= quietUntil else { return }
        // Not with the mouse: a window manager, or macOS just before it tells that a display is gone. Wait and see.
        pendingMoves[id] = frame
        DispatchQueue.main.asyncAfter(deadline: .now() + settleTime) { [weak self] in self?.commitMoves() }
    }

    func commitMoves() {
        for (id, frame) in pendingMoves { remember(id, frame) }
        pendingMoves = [:]
    }

    func displaysChanged(place: () -> Void) {
        knownDisplays = displays()
        pendingMoves = [:]
        quietUntil = .now + settleTime
        isPlacing = true
        place()
        isPlacing = false
    }

    /// Coordinates depend on the main display, so stored ones only count with the displays they were made for.
    func isHome(_ id: String, _ stored: CGRect?) -> Bool {
        guard let stored else { return false }
        return homes[id].map { $0 == knownDisplays } ?? (FramePlacement.visible(stored, screens: screens()) == stored)
    }

    private func remember(_ id: String, _ frame: CGRect) {
        homes[id] = displays()
        onMove?(id, frame)
    }
}
