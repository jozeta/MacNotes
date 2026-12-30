import Foundation
import MacNotesCore
import Security

enum UpdateError: LocalizedError {
    case noRelease, badAnswer(Int), notSigned, wrongContents, cannotUnpack

    var errorDescription: String? {
        switch self {
        case .noRelease: "No published version of MacNotes was found."
        case .badAnswer(let status): "GitHub did not answer as expected (\(status)). Try again later."
        case .notSigned: "The download is not signed by the developer of MacNotes, so it was not installed."
        case .wrongContents: "The download does not contain the expected version of MacNotes, so it was not installed."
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
        _ = try files.replaceItemAt(app, withItemAt: new)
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
