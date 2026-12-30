import AppKit
import Carbon.HIToolbox
import Observation

/// What a global shortcut can do.
enum ShortcutAction: String, CaseIterable {
    case newNote, hideAll, library

    static let defaults: [ShortcutAction: Shortcut] = [
        .newNote: Shortcut(keyCode: kVK_ANSI_N, modifiers: controlKey | shiftKey),
        .hideAll: Shortcut(keyCode: kVK_ANSI_H, modifiers: controlKey | shiftKey),
        .library: Shortcut(keyCode: kVK_ANSI_L, modifiers: controlKey | shiftKey),
    ]

    var title: String {
        switch self {
        case .newNote: "New note"
        case .hideAll: "Hide or show all notes"
        case .library: "Notes library"
        }
    }
}

/// A key by its place on the keyboard, with modifiers as Carbon counts them.
struct Shortcut: Codable, Hashable {
    var keyCode: Int
    var modifiers: Int

    var hasModifier: Bool { modifiers & (cmdKey | controlKey | optionKey) != 0 }

    var flags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & controlKey != 0 { flags.insert(.control) }
        if modifiers & optionKey != 0 { flags.insert(.option) }
        if modifiers & shiftKey != 0 { flags.insert(.shift) }
        if modifiers & cmdKey != 0 { flags.insert(.command) }
        return flags
    }

    init(keyCode: Int, modifiers: Int) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(keyCode: Int, flags: NSEvent.ModifierFlags) {
        let pairs: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        self.init(keyCode: keyCode, modifiers: pairs.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 })
    }

    var title: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + keyName
    }

    var keyName: String { Self.names[keyCode] ?? character?.uppercased() ?? "Key \(keyCode)" }

    /// What the key types on the current keyboard layout.
    var character: String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &length, &characters)
        }
        let text = String(utf16CodeUnits: characters, count: length)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return status == noErr && !text.isEmpty ? text : nil
    }

    private static let names: [Int: String] = {
        let functionKeys = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14,
            kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        ]
        var names = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖",
            kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        ]
        for (index, key) in functionKeys.enumerated() { names[key] = "F\(index + 1)" }
        return names
    }()

    /// The shortcuts of macOS itself that are turned on.
    static func usedBySystem() -> Set<Shortcut> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(keys.compactMap { key in
            guard key[kHISymbolicHotKeyEnabled] as? Bool == true, let code = key[kHISymbolicHotKeyCode] as? Int,
                  let modifiers = key[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return systemShortcut(keyCode: code, modifiers: modifiers)
        })
    }

    /// nil when it needs the fn key, which cannot be part of a shortcut here. Arrow and function keys always report fn.
    static func systemShortcut(keyCode: Int, modifiers: Int) -> Shortcut? {
        if modifiers & Int(kEventKeyModifierFnMask) != 0, names[keyCode] == nil { return nil }
        return Shortcut(keyCode: keyCode, modifiers: modifiers & (cmdKey | controlKey | optionKey | shiftKey))
    }
}

enum ShortcutProblem: Equatable {
    case usedBy(ShortcutAction), usedBySystem, refused, needsModifier

    var message: String {
        switch self {
        case .usedBy(let action): "Already used for “\(action.title)”."
        case .usedBySystem: "macOS already uses this shortcut."
        case .refused: "macOS did not accept this shortcut. Another app may be using it."
        case .needsModifier: "Hold ⌘, ⌃ or ⌥ while you press the key."
        }
    }
}

/// Shortcuts that work in every app. macOS hands over only these keys, so no permission is needed.
@MainActor @Observable
final class HotKeys {
    @ObservationIgnored var onPress: ((ShortcutAction) -> Void)?
    /// Shortcuts that macOS did not accept.
    private(set) var refused: Set<ShortcutAction> = []
    /// While a new shortcut is recorded, so that the old ones can be pressed too.
    @ObservationIgnored var isPaused = false { didSet { if isPaused != oldValue { register() } } }

    @ObservationIgnored private var shortcuts: [ShortcutAction: Shortcut] = [:]
    @ObservationIgnored private nonisolated(unsafe) var registered: [EventHotKeyRef] = []
    @ObservationIgnored private nonisolated(unsafe) var handler: EventHandlerRef?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id)
            return MainActor.assumeIsolated {
                Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().pressed(id) ? noErr : OSStatus(eventNotHandledErr)
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        for key in registered { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }

    func update(_ shortcuts: [ShortcutAction: Shortcut]) {
        guard shortcuts != self.shortcuts || !refused.isEmpty else { return }
        self.shortcuts = shortcuts
        register()
    }

    func hotKeyID(for action: ShortcutAction) -> EventHotKeyID {
        EventHotKeyID(signature: 0x4D4E_4F54, id: UInt32(ShortcutAction.allCases.firstIndex(of: action) ?? 0))
    }

    private func pressed(_ id: EventHotKeyID) -> Bool {
        guard let action = shortcuts.keys.first(where: { hotKeyID(for: $0).id == id.id }) else { return false }
        onPress?(action)
        return true
    }

    private func register() {
        for key in registered { UnregisterEventHotKey(key) }
        registered = []
        guard !isPaused else { return }
        var refused: Set<ShortcutAction> = []
        for (action, shortcut) in shortcuts {
            var key: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), hotKeyID(for: action), GetApplicationEventTarget(),
                OptionBits(kEventHotKeyExclusive), &key)
            if status == noErr, let key { registered.append(key) } else { refused.insert(action) }
        }
        self.refused = refused
    }
}
