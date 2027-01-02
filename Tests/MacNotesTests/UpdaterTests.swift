import CryptoKit
import MacNotesCore
import XCTest
@testable import MacNotes

private final class FakeServer: UpdateServer, @unchecked Sendable {
    var files: [String: Data] = [:]
    var error: Error?
    private let lock = NSLock()
    private(set) var requests: [String] = []
    /// Runs while the answer is on its way.
    var meanwhile: (@MainActor () async -> Void)?

    func data(from url: URL) async throws -> Data {
        // The app asks for the archive and its signature at the same time.
        let action = lock.withLock {
            requests.append(url.lastPathComponent)
            defer { meanwhile = nil }
            return meanwhile
        }
        await action?()
        if let error { throw error }
        guard let data = files[url.lastPathComponent] else { throw UpdateError.noRelease }
        return data
    }
}

@MainActor
final class UpdaterTests: XCTestCase {
    private let server = FakeServer()
    private let key = Curve25519.Signing.PrivateKey()
    private var folder: URL!
    private var preferences: Preferences!
    private var app: URL { folder.appending(path: "Applications/MacNotes.app") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "macnotes-update-\(UUID().uuidString)")
        let name = "macnotes-test-\(UUID().uuidString)"
        preferences = Preferences(defaults: UserDefaults(suiteName: name)!)
        addTeardownBlock { [folder] in
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder!)
        }
        try makeApp(at: app, version: "0.1.0")
    }

    /// A small signed bundle that stands in for the app.
    private func makeApp(
        at url: URL, version: String, id: String = "local.macnotes", signed: Bool = true, system: String = "14.0",
        oneArchitecture: String? = nil
    ) throws {
        let program = url.appending(path: "Contents/MacOS/MacNotes")
        try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let oneArchitecture {
            try run("/usr/bin/lipo", "/usr/bin/true", "-thin", oneArchitecture, "-output", program.path)
        } else {
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: program)
        }
        let info = [
            "CFBundleIdentifier": id, "CFBundleExecutable": "MacNotes", "CFBundleShortVersionString": version,
            "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": system,
        ]
        try PropertyListEncoder().encode(info).write(to: url.appending(path: "Contents/Info.plist"))
        if signed { try run("/usr/bin/codesign", "--force", "--sign", "-", url.path) }
    }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, tool)
    }

    private func publish(
        _ version: String, contains inner: String? = nil, id: String = "local.macnotes", signed: Bool = true,
        key: Curve25519.Signing.PrivateKey? = nil, system: String = "14.0", oneArchitecture: String? = nil
    ) throws {
        let new = folder.appending(path: "new-\(UUID().uuidString)/MacNotes.app"), zip = folder.appending(path: "update.zip")
        try makeApp(at: new, version: inner ?? version, id: id, signed: signed, system: system, oneArchitecture: oneArchitecture)
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", new.path, zip.path)
        let archive = try Data(contentsOf: zip), name = "MacNotes-\(version).zip"
        let base = "https://github.com/jozeta/MacNotes/releases/download/v\(version)/"
        server.files["latest"] = Data("""
        {"tag_name":"v\(version)","body":"New things","draft":false,"prerelease":false,"assets":[
        {"name":"\(name)","browser_download_url":"\(base)\(name)","size":\(archive.count)},
        {"name":"\(name).sig","browser_download_url":"\(base)\(name).sig","size":64}]}
        """.utf8)
        server.files[name] = archive
        server.files[name + ".sig"] = try UpdateSignature.sign(archive, version: AppVersion(version)!, key: key ?? self.key)
    }

    private func updater(_ restarts: @escaping () -> Void = {}) -> Updater {
        Updater(
            preferences: preferences, server: server, current: AppVersion("0.1.0"), app: app, publicKey: key.publicKey.rawRepresentation,
            restart: restarts)
    }

    private func installedVersion() throws -> String? {
        let data = try Data(contentsOf: app.appending(path: "Contents/Info.plist"))
        return try PropertyListDecoder().decode([String: String].self, from: data)["CFBundleShortVersionString"]
    }

    func testFindingAndInstallingANewVersion() async throws {
        try publish("0.2.0")
        var restarts = 0
        let updater = updater { restarts += 1 }
        await updater.check(byUser: false)
        guard case .available(let release) = updater.state else { return XCTFail("\(updater.state)") }
        XCTAssertEqual(release.version.description, "0.2.0")
        XCTAssertEqual(server.requests, ["latest"], "nothing is downloaded before the user agrees")
        XCTAssertEqual(try installedVersion(), "0.1.0")
        await updater.install()
        XCTAssertEqual(try installedVersion(), "0.2.0")
        XCTAssertEqual(restarts, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path), ["MacNotes.app"])
    }

    func testNothingUnexpectedIsInstalled() async throws {
        let attempts: [(String, () throws -> Void)] = [
            ("another key", { try self.publish("0.2.0", key: Curve25519.Signing.PrivateKey()) }),
            ("changed archive", { try self.publish("0.2.0"); self.server.files["MacNotes-0.2.0.zip"]?.append(0) }),
            ("no signature", { try self.publish("0.2.0"); self.server.files["MacNotes-0.2.0.zip.sig"] = Data() }),
            ("another version inside", { try self.publish("0.2.0", contains: "0.0.9") }),
            ("another app inside", { try self.publish("0.2.0", id: "com.example.other") }),
            ("a newer macOS needed", { try self.publish("0.2.0", system: "99.0") }),
            ("for other Macs", { try self.publish("0.2.0", oneArchitecture: Self.otherArchitecture) }),
            ("broken code signature", { try self.publish("0.2.0", signed: false) }),
        ]
        for (name, prepare) in attempts {
            try prepare()
            var restarts = 0
            let updater = updater { restarts += 1 }
            await updater.check(byUser: true)
            await updater.install()
            guard case .failed(_, let offersDownload) = updater.state else { return XCTFail("\(name): \(updater.state)") }
            XCTAssertFalse(offersDownload, "what was refused here must not be installed by hand instead: \(name)")
            XCTAssertEqual(try installedVersion(), "0.1.0", name)
            XCTAssertEqual(restarts, 0, name)
        }
    }

    #if arch(arm64)
    private static let otherArchitecture = "x86_64"
    #else
    private static let otherArchitecture = "arm64e"
    #endif

    func testTheUserCanRestartLaterIfQuittingWasCancelled() async throws {
        try publish("0.2.0")
        var restarts = 0
        let updater = updater { restarts += 1 }
        await updater.check(byUser: true)
        await updater.install()
        guard case .installed = updater.state else { return XCTFail("\(updater.state)") }
        updater.restartNow()
        XCTAssertEqual(restarts, 2)
        updater.close()
        XCTAssertEqual(updater.state, .idle)
        await updater.check(byUser: false)
        XCTAssertEqual(updater.state, .idle)
        await updater.check(byUser: true)
        guard case .installed = updater.state else { return XCTFail("the old version is still running: \(updater.state)") }
    }

    func testALateAnswerDoesNotUndoWhatTheUserDid() async throws {
        try publish("0.2.0")
        let updater = updater()
        server.meanwhile = { updater.close() }
        await updater.check(byUser: true)
        XCTAssertEqual(updater.state, .idle, "the window was closed")

        server.meanwhile = {
            await updater.check(byUser: true)
            await updater.install()
        }
        await updater.check(byUser: false)
        guard case .installed = updater.state else { return XCTFail("\(updater.state)") }

        updater.close()
        try publish("0.3.0")
        server.meanwhile = {
            self.server.error = URLError(.timedOut)
            await updater.check(byUser: false)
            self.server.error = nil
        }
        await updater.check(byUser: true)
        guard case .available = updater.state else { return XCTFail("\(updater.state)") }
    }

    func testAnOlderOrTheSameVersionIsNotOffered() async throws {
        for version in ["0.1.0", "0.0.9"] {
            try publish(version)
            let updater = updater()
            await updater.check(byUser: false)
            XCTAssertEqual(updater.state, .idle)
            await updater.check(byUser: true)
            XCTAssertEqual(updater.state, .upToDate)
            await updater.install()
            XCTAssertEqual(try installedVersion(), "0.1.0")
        }
    }

    func testASkippedVersionIsOnlyOfferedWhenAsked() async throws {
        try publish("0.2.0")
        let updater = updater()
        await updater.check(byUser: false)
        updater.skip()
        XCTAssertEqual(updater.state, .idle)
        await updater.check(byUser: false)
        XCTAssertEqual(updater.state, .idle)
        await updater.check(byUser: true)
        guard case .available = updater.state else { return XCTFail("\(updater.state)") }
        try publish("0.3.0")
        await updater.check(byUser: false)
        guard case .available(let release) = updater.state else { return XCTFail("\(updater.state)") }
        XCTAssertEqual(release.version.description, "0.3.0")
    }

    func testProblemsAreOnlyShownWhenTheUserAsked() async {
        server.error = URLError(.notConnectedToInternet)
        let updater = updater()
        await updater.check(byUser: false)
        XCTAssertEqual(updater.state, .idle)
        await updater.check(byUser: true)
        guard case .failed(_, let offersDownload) = updater.state else { return XCTFail("\(updater.state)") }
        XCTAssertTrue(offersDownload)
    }

    func testCheckingAtStartIsOnUnlessTurnedOff() async throws {
        XCTAssertTrue(preferences.checksForUpdates)
        try publish("0.2.0")
        let updater = updater()
        preferences.checksForUpdates = false
        await updater.checkAtStart()
        XCTAssertEqual(server.requests, [])
        preferences.checksForUpdates = true
        await updater.checkAtStart()
        XCTAssertEqual(server.requests, ["latest"])
    }

    /// Quitting can be cancelled after an update, and then the running version is older than the installed one.
    func testANewerInstalledVersionIsNotReplaced() async throws {
        try publish("0.3.0")
        let updater = updater()
        await updater.check(byUser: true)
        await updater.install()
        try publish("0.2.0")
        await updater.check(byUser: true)
        guard case .installed(let release) = updater.state else { return XCTFail("\(updater.state)") }
        XCTAssertEqual(release.version.description, "0.3.0", "it still waits for a restart")

        let other = self.updater()
        await other.check(byUser: true)
        await other.install()
        guard case .failed(_, false) = other.state else { return XCTFail("\(other.state)") }
        XCTAssertEqual(try installedVersion(), "0.3.0")
    }

    /// Only a release that was refused has files that are not there.
    func testADownloadThatCouldNotBeCheckedIsNotOffered() async throws {
        for missing in [".sig", ""] {
            try publish("0.2.0")
            server.files["MacNotes-0.2.0.zip" + missing] = nil
            let updater = updater()
            await updater.check(byUser: true)
            await updater.install()
            guard case .failed(_, let offersDownload) = updater.state else { return XCTFail("\(updater.state)") }
            XCTAssertFalse(offersDownload, missing)
        }
        try publish("0.2.0")
        let updater = updater()
        await updater.check(byUser: true)
        server.error = URLError(.networkConnectionLost)
        await updater.install()
        guard case .failed(_, true) = updater.state else { return XCTFail("\(updater.state)") }
    }
}

// MARK: The window

extension UpdaterTests {
    func testTheUpdateWindowIsInFrontOnlyUntilAnotherWindowIsUsed() async throws {
        try XCTSkipIf(NSApp?.isActive ?? false)
        try publish("0.2.0")
        let updater = updater(), shown = UpdateWindow(updater: updater)
        await updater.check(byUser: false)
        let window = try XCTUnwrap(shown.window)
        defer { window.close() }
        XCTAssertEqual(window.level, .floating)
        let settings = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        settings.isReleasedWhenClosed = false
        defer { settings.close() }
        let popover = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        popover.isReleasedWhenClosed = false
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: popover)
        XCTAssertEqual(window.level, .floating, "the alarm of a note is chosen")
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: settings)
        XCTAssertEqual(window.level, .normal)
    }

    func testTheWindowComesToTheFrontWheneverTheUserAsks() async throws {
        try publish("0.2.0")
        let updater = updater()
        await updater.check(byUser: true)
        let isDownloading = expectation(description: "the download started")
        var finish: CheckedContinuation<Void, Never>?
        server.meanwhile = {
            await withCheckedContinuation { finish = $0; isDownloading.fulfill() }
        }
        let installing = Task { await updater.install() }
        await fulfillment(of: [isDownloading], timeout: 5)
        // The progress was closed, and the user wants to see it again.
        let shown = UpdateWindow(updater: updater)
        var inFront: [NSWindow] = []
        shown.bringToFront = { inFront.append($0) }
        XCTAssertNil(shown.window)
        shown.checkNow()
        let window = try XCTUnwrap(shown.window)
        XCTAssertEqual(inFront, [window])
        XCTAssertEqual(window.level, .normal, "only the one at the start stays above other apps")
        shown.checkNow()
        XCTAssertEqual(inFront, [window, window], "it can be behind another window")
        guard case .installing = updater.state else { return XCTFail("\(updater.state)") }
        updater.onChange = nil // so that no window is shown by the test
        finish?.resume()
        await installing.value
    }
}
