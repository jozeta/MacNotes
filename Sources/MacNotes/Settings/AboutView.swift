import AppKit
import SwiftUI

struct AboutView: View {
    private static func info(_ key: String) -> String? { Bundle.main.object(forInfoDictionaryKey: key) as? String }

    private let version = info("CFBundleShortVersionString") ?? "unknown"
    private let copyright = info("NSHumanReadableCopyright") ?? ""

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text("MacNotes").font(.title.bold())
            Text("Version \(version)\(DataFolder.isInstalledApp ? "" : " (development)")")
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text("Sticky notes in your menu bar. Your notes stay on this Mac.")
                .padding(.top, 8)
            Text(copyright).font(.callout).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(28)
    }
}
