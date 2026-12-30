import CryptoKit
import Foundation
import MacNotesCore

// Signs updates with the developer's key, which is kept in the login keychain. Not part of the app.
// Usage: ReleaseTool create-key | ReleaseTool sign <version> <archive>

let service = "MacNotes update key", account = "macnotes"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// Runs macOS's own keychain tool. Secrets go through its input, because arguments are visible to other programs.
func security(_ arguments: [String], input: String? = nil) -> (status: Int32, output: String) {
    let process = Process(), output = Pipe(), inputPipe = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/security")
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.standardInput = inputPipe
    do { try process.run() } catch { fail("The keychain could not be opened: \(error.localizedDescription)") }
    inputPipe.fileHandleForWriting.write(Data((input ?? "").utf8))
    try? inputPipe.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
}

let arguments = CommandLine.arguments.dropFirst()
switch arguments.first {
case "create-key" where arguments.count == 1:
    // A second key would make every installed copy refuse the updates that follow.
    if security(["find-generic-password", "-s", service, "-a", account]).status == 0 { fail("There is already a key in the keychain.") }
    let key = Curve25519.Signing.PrivateKey()
    // -T "": no program may read it without asking the user.
    let secret = key.rawRepresentation.base64EncodedString()
    _ = security(["-i"], input: "add-generic-password -s \"\(service)\" -a \(account) -T \"\" -w \"\(secret)\"\n")
    guard security(["find-generic-password", "-s", service, "-a", account]).status == 0 else { fail("The key could not be saved.") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign" where arguments.count == 3:
    let values = Array(arguments)
    guard let version = AppVersion(values[1]) else { fail("\(values[1]) is not a version like 1.2.3.") }
    let archive = URL(filePath: values[2])
    let answer = security(["find-generic-password", "-s", service, "-a", account, "-w"])
    guard answer.status == 0, let secret = Data(base64Encoded: answer.output),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: secret) else {
        fail("The key could not be read from the keychain.")
    }
    do {
        let data = try Data(contentsOf: archive)
        try UpdateSignature.sign(data, version: version, key: key).write(to: archive.appendingPathExtension("sig"))
        print(key.publicKey.rawRepresentation.base64EncodedString())
    } catch { fail(error.localizedDescription) }
default:
    fail("Usage: ReleaseTool create-key | ReleaseTool sign <version> <archive>")
}
