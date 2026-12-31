import CoreServices
import Foundation

/// Leaves time for other things when files change all the time and reading them takes long.
struct ReloadPause {
    private var end: TimeInterval = 0

    /// How long to wait first, or nil.
    func wait(at now: TimeInterval) -> TimeInterval? { now < end ? end - now : nil }

    mutating func finished(from start: TimeInterval, to now: TimeInterval) { end = now - start > 0.1 ? now + 10 * (now - start) : 0 }
}

/// Calls back on the main thread when a file in the folder changes, also when it is edited in place.
/// The folder does not have to exist yet.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: @MainActor () -> Void
    @MainActor private var pause = ReloadPause()
    @MainActor private var isWaiting = false

    init(folder: URL, onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.changed() }
        }
        stream = FSEventStreamCreate(
            nil, callback, &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    @MainActor private func changed() {
        guard !isWaiting else { return }
        let start = ProcessInfo.processInfo.systemUptime
        if let wait = pause.wait(at: start) {
            isWaiting = true
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                self?.isWaiting = false
                self?.changed()
            }
            return
        }
        onChange()
        pause.finished(from: start, to: ProcessInfo.processInfo.systemUptime)
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
