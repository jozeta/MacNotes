import CryptoKit
import XCTest
@testable import MacNotesCore

final class UpdateTests: XCTestCase {
    func testVersions() {
        XCTAssertLessThan(AppVersion("0.9.1")!, AppVersion("v0.10.0")!)
        XCTAssertLessThan(AppVersion("1.2.3")!, AppVersion("1.2.4")!)
        XCTAssertEqual(AppVersion("v1.2.3")!.description, "1.2.3")
        for text in ["", "1.2", "1.2.3.4", "1.2.x", "1.2.3-beta", "1.-2.3", "../1.2.3", "1.2.99999999999999999999", "+1.2.3"] {
            XCTAssertNil(AppVersion(text), text)
        }
    }

    private func json(
        tag: String = "v0.2.0", prerelease: Bool = false, names: [String] = ["MacNotes-0.2.0.zip", "MacNotes-0.2.0.zip.sig"],
        base: String = "https://github.com/jozeta/MacNotes/releases/download/v0.2.0/", size: Int = 1000
    ) -> Data {
        let assets = names.map { #"{"name":"\#($0)","browser_download_url":"\#(base)\#($0)","size":\#(size)}"# }.joined(separator: ",")
        return Data(#"{"tag_name":"\#(tag)","body":"New things","draft":false,"prerelease":\#(prerelease),"assets":[\#(assets)]}"#.utf8)
    }

    func testReadingARelease() throws {
        let release = try Release(gitHub: json())
        XCTAssertEqual(release.version, AppVersion("0.2.0"))
        XCTAssertEqual(release.notes, "New things")
        XCTAssertEqual(release.archive.absoluteString, "https://github.com/jozeta/MacNotes/releases/download/v0.2.0/MacNotes-0.2.0.zip")
        XCTAssertEqual(release.signature.lastPathComponent, "MacNotes-0.2.0.zip.sig")
    }

    func testReleasesThatCannotBeUsed() {
        XCTAssertThrowsError(try Release(gitHub: Data("<html>".utf8)))
        XCTAssertThrowsError(try Release(gitHub: json(tag: "nightly")))
        XCTAssertThrowsError(try Release(gitHub: json(prerelease: true)))
        XCTAssertThrowsError(try Release(gitHub: json(names: ["MacNotes-0.2.0.zip"])))
        XCTAssertThrowsError(try Release(gitHub: json(names: ["MacNotes-0.1.0.zip", "MacNotes-0.1.0.zip.sig"])))
        XCTAssertThrowsError(try Release(gitHub: json(size: 500_000_000)))
        for base in [
            "http://github.com/jozeta/MacNotes/releases/download/v0.2.0/",
            "https://github.com.evil.example/jozeta/MacNotes/releases/download/",
            "https://github.com/other/MacNotes/releases/download/v0.2.0/", "file:///tmp/",
            "https://github.com/jozeta/MacNotes/releases/download/../../../../other/",
        ] { XCTAssertThrowsError(try Release(gitHub: json(base: base)), base) }
    }

    func testOnlyAnUntouchedArchiveOfThatVersionIsAccepted() throws {
        let key = Curve25519.Signing.PrivateKey(), archive = Data("archive".utf8), version = AppVersion("0.2.0")!
        let signature = try UpdateSignature.sign(archive, version: version, key: key)
        let publicKey = key.publicKey.rawRepresentation
        XCTAssertTrue(UpdateSignature.isValid(signature, archive: archive, version: version, publicKey: publicKey))
        XCTAssertFalse(UpdateSignature.isValid(signature, archive: Data("archivf".utf8), version: version, publicKey: publicKey))
        XCTAssertFalse(UpdateSignature.isValid(signature, archive: archive, version: AppVersion("0.3.0")!, publicKey: publicKey))
        XCTAssertFalse(UpdateSignature.isValid(Data(), archive: archive, version: version, publicKey: publicKey))
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        XCTAssertFalse(UpdateSignature.isValid(signature, archive: archive, version: version, publicKey: other))
        XCTAssertFalse(UpdateSignature.isValid(signature, archive: archive, version: version, publicKey: Data()))
    }
}
