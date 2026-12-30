import CryptoKit
import Foundation

/// Three numbers, as in "1.2.3".
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    private let numbers: [Int]

    /// Accepts "1.2.3" and "v1.2.3", and nothing else.
    public init?(_ text: String) {
        let parts = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil }
        guard parts.count == 3, numbers.count == 3 else { return nil }
        self.numbers = numbers
    }

    public var description: String { numbers.map(String.init).joined(separator: ".") }

    public static func < (one: AppVersion, other: AppVersion) -> Bool { one.numbers.lexicographicallyPrecedes(other.numbers) }
}

/// A published version of MacNotes. Everything in it comes from the network, and is checked here.
public struct Release: Equatable, Sendable {
    public enum Problem: Error { case unreadable, incomplete }

    public static let latest = URL(string: "https://api.github.com/repos/jozeta/MacNotes/releases/latest")!
    public static let page = URL(string: "https://github.com/jozeta/MacNotes/releases/latest")!
    private static let downloads = "https://github.com/jozeta/MacNotes/releases/download/"
    private static let largestArchive = 100_000_000

    public let version: AppVersion
    public let notes: String
    public let archive: URL
    public let signature: URL

    public static func archiveName(_ version: AppVersion) -> String { "MacNotes-\(version).zip" }

    /// Reads GitHub's description of a release.
    public init(gitHub data: Data) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let answer = try? decoder.decode(GitHubAnswer.self, from: data), let version = AppVersion(answer.tagName),
              !answer.draft, !answer.prerelease else { throw Problem.unreadable }
        func file(_ name: String) throws -> URL {
            // The address is built here, and GitHub's has to be the same.
            let address = "\(Self.downloads)v\(version)/\(name)"
            guard let asset = answer.assets.first(where: { $0.name == name }), asset.browserDownloadUrl == address,
                  asset.size <= Self.largestArchive, let url = URL(string: address) else { throw Problem.incomplete }
            return url
        }
        self.version = version
        notes = String((answer.body ?? "").prefix(5000))
        archive = try file(Self.archiveName(version))
        signature = try file(Self.archiveName(version) + ".sig")
    }
}

private struct GitHubAnswer: Decodable {
    let tagName: String, body: String?, draft: Bool, prerelease: Bool, assets: [GitHubAsset]
}

private struct GitHubAsset: Decodable {
    let name: String, browserDownloadUrl: String, size: Int
}

/// Updates are signed with a key that only the developer has, so that access to the GitHub account is not enough to
/// publish one. The version is part of what is signed: an old archive cannot be passed off as a new version.
public enum UpdateSignature {
    private static func message(_ archive: Data, _ version: AppVersion) -> Data {
        Data("MacNotes update \(version)\n".utf8) + Data(SHA256.hash(data: archive))
    }

    public static func sign(_ archive: Data, version: AppVersion, key: Curve25519.Signing.PrivateKey) throws -> Data {
        try key.signature(for: message(archive, version))
    }

    public static func isValid(_ signature: Data, archive: Data, version: AppVersion, publicKey: Data) -> Bool {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else { return false }
        return key.isValidSignature(signature, for: message(archive, version))
    }
}
