import Foundation
import MacNotesCore
import Security

enum UpdateError: LocalizedError {
    case noRelease, badAnswer(Int), notSigned, wrongContents, cannotUnpack, notForThisMac, notNewer

    var errorDescription: String? {
        switch self {
        case .noRelease: "No published version of MacNotes was found."
        case .badAnswer(let status): "GitHub did not answer as expected (\(status)). Try again later."
        case .notSigned: "The download is not signed by the developer of MacNotes, so it was not installed. Do not install it by hand."
        case .wrongContents: "The download does not contain the expected version of MacNotes, so it was not installed."
        case .notForThisMac: "This version does not work on your Mac or its version of macOS, so it was not installed."
        case .notNewer: "A newer version of MacNotes is installed already. Restart MacNotes to use it."
        case .cannotUnpack: "The download could not be unpacked."
        }
    }
}

enum UpdateInstaller {
    /// Checks the archive and replaces the app with what is in it. The app stays as it is if anything is wrong.
    static func install(_ archive: Data, signature: Data, version: AppVersion, publicKey: Data, over app: URL) throws {
        // Checked in memory, before anything is written or unpacked.
        guard UpdateSignature.isValid(signature, archive: archive, version: version, publicKey: publicKey) else {
            throw UpdateError.notSigned
        }
        let files = FileManager.default
        // On the same disk as the app, so that replacing it is a single step.
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }
        let zip = folder.appending(path: "update.zip"), unpacked = folder.appending(path: "unpacked")
        try archive.write(to: zip)
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, unpacked.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw UpdateError.cannotUnpack }
        let new = unpacked.appending(path: "MacNotes.app", directoryHint: .isDirectory)
        guard isMacNotes(new, version: version) else { throw UpdateError.wrongContents }
        guard runsHere(new) else { throw UpdateError.notForThisMac }
        // The app that asks can be older than the one that is there: it may not have been restarted after an update.
        if let installed = self.version(of: app), installed >= version { throw UpdateError.notNewer }
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    /// Without this check an update could replace a working app with one that does not start.
    private static func runsHere(_ app: URL) -> Bool {
        guard let bundle = Bundle(url: app) else { return false }
        #if arch(arm64)
        let architecture = NSBundleExecutableArchitectureARM64
        #else
        let architecture = NSBundleExecutableArchitectureX86_64
        #endif
        let needed = bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String ?? "0"
        let parts = needed.split(separator: ".").map { Int($0) ?? .max } + [0, 0]
        let system = OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])
        return bundle.executableArchitectures?.contains { $0.intValue == architecture } == true
            && ProcessInfo.processInfo.isOperatingSystemAtLeast(system)
    }

    /// Read from the disk: a bundle keeps what it has read before.
    private static func version(of app: URL) -> AppVersion? {
        let info = (try? Data(contentsOf: app.appending(path: "Contents/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        return (info?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
    }

    private static func isMacNotes(_ app: URL, version: AppVersion) -> Bool {
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "local.macnotes",
              info["CFBundleShortVersionString"] as? String == version.description else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }
}
