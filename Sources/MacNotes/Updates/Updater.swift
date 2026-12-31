import AppKit
import MacNotesCore
import Observation

protocol UpdateServer: Sendable {
    func data(from url: URL) async throws -> Data
}

/// The app's only use of the network. No cookies, no cache, and nothing about the user or their notes is sent.
struct GitHubServer: UpdateServer {
    private final class OnlyHTTPS: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? { request.url?.scheme == "https" ? request : nil }
    }

    func data(from url: URL) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration, delegate: OnlyHTTPS(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw UpdateError.noRelease }
        guard status == 200 else { throw UpdateError.badAnswer(status) }
        return data
    }
}

/// Looks for a new version, and installs it when the user agrees.
@MainActor @Observable
final class Updater {
    enum State: Equatable {
        case idle, checking, upToDate, available(Release), installing(Release), installed(Release)
        /// The page for a download by hand is not offered for something that was refused.
        case failed(String, offersDownload: Bool)
    }

    private(set) var state = State.idle { didSet { if state != oldValue { onChange?() } } }
    /// Of the app on the disk, after an update.
    private(set) var current: AppVersion?
    /// Is on the disk, but this version still runs.
    @ObservationIgnored private var waiting: Release?
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let server: UpdateServer
    @ObservationIgnored private let app: URL
    @ObservationIgnored private let publicKey: Data
    @ObservationIgnored private let restart: () -> Void
    /// Goes up with everything the user does, so that an answer that arrives too late is ignored.
    @ObservationIgnored private var step = 0

    init(preferences: Preferences, server: UpdateServer, current: AppVersion?, app: URL, publicKey: Data, restart: @escaping () -> Void) {
        self.preferences = preferences
        self.server = server
        self.current = current
        self.app = app
        self.publicKey = publicKey
        self.restart = restart
    }

    func checkAtStart() async {
        if preferences.checksForUpdates { await check(byUser: false) }
    }

    /// Without the user asking, only a new version is worth showing.
    func check(byUser: Bool) async {
        if case .installing = state { return }
        if !byUser, state == .checking { return }
        step += 1
        let thisStep = step
        if byUser { state = .checking }
        do {
            let data = try await server.data(from: Release.latest)
            guard step == thisStep else { return }
            let release = try Release(gitHub: data)
            guard let current, release.version > current else {
                return state = byUser ? waiting.map(State.installed) ?? .upToDate : .idle
            }
            let isSkipped = preferences.skippedVersion == release.version.description
            state = isSkipped && !byUser ? .idle : .available(release)
        } catch {
            if step == thisStep { state = byUser ? Self.failure(error) : .idle }
        }
    }

    func install() async {
        guard case .available(let release) = state else { return }
        step += 1
        state = .installing(release)
        do {
            async let archive = server.data(from: release.archive)
            async let signature = server.data(from: release.signature)
            let (data, signatureData) = try await (archive, signature)
            let app = app, publicKey = publicKey
            try await Task.detached {
                try UpdateInstaller.install(data, signature: signatureData, version: release.version, publicKey: publicKey, over: app)
            }.value
            (current, waiting) = (release.version, release)
            state = .installed(release)
            restart()
        } catch {
            state = Self.failure(error, isDownload: true)
        }
    }

    /// Quitting can have been cancelled, for example because a note could not be saved.
    func restartNow() {
        if case .installed = state { restart() }
    }

    func skip() {
        step += 1
        if case .available(let release) = state { preferences.skippedVersion = release.version.description }
        state = .idle
    }

    func close() {
        if case .installing = state { return }
        step += 1
        state = .idle
    }

    /// `isDownload`: of a version that was offered. If GitHub does not have its files, it may have been changed since.
    private static func failure(_ error: Error, isDownload: Bool = false) -> State {
        let isMissing = if case .noRelease? = error as? UpdateError { isDownload } else { false }
        if error is Release.Problem || isMissing {
            return .failed("The newest version on GitHub is not complete. Try again later.", offersDownload: false)
        }
        let isRefused = switch error as? UpdateError {
        case .notSigned, .wrongContents, .notForThisMac, .notNewer: true
        case .badAnswer: isDownload
        default: false
        }
        return .failed(error.localizedDescription, offersDownload: !isRefused)
    }
}

extension Updater {
    /// Only the developer has the private key that belongs to this one.
    private static let publicKey = Data(base64Encoded: "TG7KuiIX4u1DDIx30Ul/yzg7UCpxeJnfde3m28IvW4U=") ?? Data()

    convenience init(preferences: Preferences) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        self.init(
            preferences: preferences, server: GitHubServer(), current: version.flatMap(AppVersion.init), app: Bundle.main.bundleURL,
            publicKey: Self.publicKey, restart: Self.restart)
    }

    /// Quits normally, so that everything is saved, and opens the new version once this one is gone.
    private static func restart() {
        let wait = Process()
        wait.executableURL = URL(filePath: "/bin/sh")
        wait.arguments = [
            "-c", #"for _ in $(seq 300); do kill -0 "$1" 2>/dev/null || exec /usr/bin/open "$2"; sleep 0.2; done"#, "sh",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
        ]
        try? wait.run()
        NSApp.terminate(nil)
        // Still here, so quitting was cancelled.
        if wait.isRunning { wait.terminate() }
    }
}
