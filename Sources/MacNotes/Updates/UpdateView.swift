import AppKit
import MacNotesCore
import SwiftUI

struct UpdateView: View {
    let updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch updater.state {
            case .idle, .checking:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Checking for updates…")
                }
            case .upToDate:
                Text("MacNotes is up to date").font(.headline)
                Text("Version \(updater.current?.description ?? "unknown") is the newest.")
                buttons { closeButton("OK").keyboardShortcut(.defaultAction) }
            case .available(let release):
                Text("MacNotes \(release.version.description) is available").font(.headline)
                Text("You have \(updater.current?.description ?? "an unknown version"). Your notes are saved first, and stay as they are.")
                if !release.notes.isEmpty {
                    ScrollView {
                        Text(verbatim: release.notes).textSelection(.enabled).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 130)
                    .background(.quaternary, in: .rect(cornerRadius: 6))
                }
                buttons {
                    Button("Skip This Version") { updater.skip() }
                    Spacer()
                    closeButton("Later")
                    Button("Install and Restart") { Task { await updater.install() } }.keyboardShortcut(.defaultAction)
                }
            case .installing(let release):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Installing MacNotes \(release.version.description)…")
                }
            case .installed(let release):
                Text("MacNotes \(release.version.description) is installed").font(.headline)
                Text("Restart MacNotes to use it.")
                buttons {
                    closeButton("Later")
                    Button("Restart") { updater.restartNow() }.keyboardShortcut(.defaultAction)
                }
            case .failed(let message, let offersDownload):
                Text("The update did not work").font(.headline)
                Text(message)
                buttons {
                    if offersDownload { Button("Open Download Page") { NSWorkspace.shared.open(Release.page) } }
                    closeButton("Close").keyboardShortcut(.defaultAction)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 420, alignment: .leading)
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack { content() }.frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 4)
    }

    private func closeButton(_ title: String) -> some View { Button(title) { updater.close() } }
}

/// Shows the updater's window while there is something to show.
@MainActor
final class UpdateWindow: NSObject, NSWindowDelegate {
    private let updater: Updater
    private(set) var window: NSWindow?

    init(updater: Updater) {
        self.updater = updater
        super.init()
        updater.onChange = { [weak self] in self?.update() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(ownWindowIsUsed(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
    }

    func checkNow() {
        NSApp.activate()
        Task { await updater.check(byUser: true) }
    }

    private func update() {
        guard updater.state != .idle else { return window?.close() ?? () }
        if window == nil {
            let host = NSHostingController(rootView: UpdateView(updater: updater))
            host.sizingOptions = .preferredContentSize
            let new = NSWindow(contentViewController: host)
            new.title = "Software Update"
            new.styleMask = [.titled, .closable]
            new.isReleasedWhenClosed = false
            new.delegate = self
            // Shown at the start, when another app is used: notes on top must not hide it.
            if !NSApp.isActive { new.level = .floating }
            new.center()
            window = new
        }
        guard window?.isVisible == false else { return }
        // At the start it must not take the keyboard from what the user is doing.
        if NSApp.isActive { window?.makeKeyAndOrderFront(nil) } else { window?.orderFrontRegardless() }
    }

    /// From then on it is a window like the others, and must not cover the one that is used.
    @objc private func ownWindowIsUsed(_ notification: Notification) {
        guard let used = notification.object as? NSWindow, AppController.isMainWindow(used),
              let window, window.level != .normal else { return }
        window.level = .normal
        used.orderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        updater.close()
    }
}
