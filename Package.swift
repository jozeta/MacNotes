// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MacNotes",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MacNotesCore"),
        .executableTarget(name: "MacNotes", dependencies: ["MacNotesCore"]),
        .executableTarget(name: "ReleaseTool", dependencies: ["MacNotesCore"]),
        .testTarget(name: "MacNotesCoreTests", dependencies: ["MacNotesCore"]),
        .testTarget(name: "MacNotesTests", dependencies: ["MacNotes", "MacNotesCore"]),
    ]
)
