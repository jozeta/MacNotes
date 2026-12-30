import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

/// Listens for the keys of a new shortcut, and says why one cannot be used.
@MainActor @Observable
final class ShortcutRecorder {
    /// The action whose shortcut is being recorded.
    private(set) var action: ShortcutAction?
    private(set) var problem: ShortcutProblem?
    private(set) var problemAction: ShortcutAction?

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let hotKeys: HotKeys
    @ObservationIgnored private let systemShortcuts: () -> Set<Shortcut>
    @ObservationIgnored private var monitor: Any?

    init(preferences: Preferences, hotKeys: HotKeys, systemShortcuts: @escaping () -> Set<Shortcut> = Shortcut.usedBySystem) {
        self.preferences = preferences
        self.hotKeys = hotKeys
        self.systemShortcuts = systemShortcuts
    }

    func start(_ action: ShortcutAction) {
        stop()
        problem = nil
        self.action = action
        hotKeys.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let used = MainActor.assumeIsolated { self?.record(keyCode: Int(event.keyCode), flags: event.modifierFlags) ?? false }
            return used ? nil : event
        }
    }

    func stop() {
        action = nil
        hotKeys.isPaused = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns whether the key was meant for the recorder.
    func record(keyCode: Int, flags: NSEvent.ModifierFlags) -> Bool {
        guard let action else { return false }
        let shortcut = Shortcut(keyCode: keyCode, flags: flags)
        if shortcut.modifiers == 0 {
            switch keyCode {
            case kVK_Escape:
                stop()
                return true
            case kVK_Delete, kVK_ForwardDelete:
                turnOff(action)
                return true
            case kVK_Tab: // goes on to the next control
                stop()
                return false
            default: break
            }
        }
        stop()
        problem = findProblem(with: shortcut, for: action)
        problemAction = action
        if problem == nil { preferences.shortcuts[action] = shortcut }
        return true
    }

    func turnOff(_ action: ShortcutAction) {
        stop()
        problem = nil
        preferences.shortcuts[action] = nil
    }

    func restoreDefaults() {
        stop()
        problem = nil
        preferences.shortcuts = ShortcutAction.defaults
    }

    func message(for action: ShortcutAction) -> String? {
        if problemAction == action, let problem { return problem.message }
        return hotKeys.refused.contains(action) ? ShortcutProblem.refused.message : nil
    }

    private func findProblem(with shortcut: Shortcut, for action: ShortcutAction) -> ShortcutProblem? {
        if !shortcut.hasModifier { return .needsModifier }
        if let other = preferences.shortcuts.first(where: { $0.value == shortcut && $0.key != action }) { return .usedBy(other.key) }
        return systemShortcuts().contains(shortcut) ? .usedBySystem : nil
    }
}

struct ShortcutSettings: View {
    let preferences: Preferences
    let recorder: ShortcutRecorder

    var body: some View {
        Form {
            Section {
                ForEach(ShortcutAction.allCases, id: \.self) { row($0) }
            } footer: {
                HStack(alignment: .firstTextBaseline) {
                    Text("These work in every app. Click a shortcut, then press the new keys. Press Delete to turn it off.")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore Defaults") { recorder.restoreDefaults() }
                        .disabled(preferences.shortcuts == ShortcutAction.defaults)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { recorder.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in recorder.stop() }
    }

    private func row(_ action: ShortcutAction) -> some View {
        let isRecording = recorder.action == action
        let title = preferences.shortcuts[action]?.title ?? "Off"
        return VStack(alignment: .leading, spacing: 4) {
            LabeledContent(action.title) {
                Button { isRecording ? recorder.stop() : recorder.start(action) } label: {
                    Text(isRecording ? "Press keys…" : title).frame(minWidth: 90)
                }
                .tint(isRecording ? .accentColor : nil)
                .accessibilityLabel("Shortcut for \(action.title.lowercased())")
                .accessibilityValue(isRecording ? "Press keys" : title)
            }
            if let message = recorder.message(for: action) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout)
            }
        }
    }
}
