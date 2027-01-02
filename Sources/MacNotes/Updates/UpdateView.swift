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
                // Its description is not signed, so it is not shown here as if it came from MacNotes.
                Button("See What’s New on GitHub") { NSWorkspace.shared.open(Release.page) }.buttonStyle(.link)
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
    /// When the user asks for it.
    var bringToFront: (NSWindow) -> Void = { window in
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    init(updater: Updater) {
        self.updater = updater
        super.init()
        updater.onChange = { [weak self] in self?.update() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(ownWindowIsUsed(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
    }

    /// Also when nothing changes, because an update is being installed: its window may be closed, or behind another.
    func checkNow() {
        bringToFront(window ?? makeWindow())
        Task { await updater.check(byUser: true) }
    }

    private func update() {
        guard updater.state != .idle else { return window?.close() ?? () }
        if window == nil {
            let new = makeWindow()
            // Shown at the start, when another app is used: notes on top must not hide it.
            if !NSApp.isActive { new.level = .floating }
        }
        guard window?.isVisible == false else { return }
        // At the start it must not take the keyboard from what the user is doing.
        if NSApp.isActive { window?.makeKeyAndOrderFront(nil) } else { window?.orderFrontRegardless() }
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: UpdateView(updater: updater))
        host.sizingOptions = .preferredContentSize
        let new = NSWindow(contentViewController: host)
        new.title = "Software Update"
        new.styleMask = [.titled, .closable]
        new.isReleasedWhenClosed = false
        new.delegate = self
        new.center()
        window = new
        return new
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
