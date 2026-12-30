import AppKit
import Carbon.HIToolbox
import XCTest
@testable import MacNotes

@MainActor
final class ShortcutsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var preferences: Preferences!
    private var recorder: ShortcutRecorder!
    private let system = Shortcut(keyCode: kVK_Space, modifiers: controlKey)

    override func setUp() async throws {
        let name = "macnotes-test-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        defaults = UserDefaults(suiteName: name)
        preferences = Preferences(defaults: defaults)
        recorder = ShortcutRecorder(preferences: preferences, hotKeys: HotKeys(), systemShortcuts: { [system] in [system] })
    }

    func testDefaults() {
        XCTAssertEqual(preferences.shortcuts, [
            .newNote: Shortcut(keyCode: kVK_ANSI_N, modifiers: controlKey | shiftKey),
            .hideAll: Shortcut(keyCode: kVK_ANSI_H, modifiers: controlKey | shiftKey),
            .library: Shortcut(keyCode: kVK_ANSI_L, modifiers: controlKey | shiftKey),
        ])
    }

    func testAChangedAndATurnedOffShortcutSurviveARestart() {
        let changed = Shortcut(keyCode: kVK_F5, modifiers: cmdKey)
        preferences.shortcuts[.newNote] = changed
        preferences.shortcuts[.library] = nil
        let again = Preferences(defaults: defaults)
        XCTAssertEqual(again.shortcuts[.newNote], changed)
        XCTAssertNil(again.shortcuts[.library])
        XCTAssertNotNil(again.shortcuts[.hideAll])
    }

    func testInvalidStoredShortcutsGiveTheDefaults() {
        defaults.set(Data(#"{"newNote":{"keyCode":45,"modifiers":0}}"#.utf8), forKey: "shortcuts")
        XCTAssertEqual(Preferences(defaults: defaults).shortcuts, ShortcutAction.defaults)
        defaults.set(Data("nonsense".utf8), forKey: "shortcuts")
        XCTAssertEqual(Preferences(defaults: defaults).shortcuts, ShortcutAction.defaults)
    }

    func testRecording() {
        recorder.start(.newNote)
        XCTAssertTrue(recorder.record(keyCode: kVK_ANSI_J, flags: [.control, .option, .capsLock]))
        XCTAssertEqual(preferences.shortcuts[.newNote], Shortcut(keyCode: kVK_ANSI_J, modifiers: controlKey | optionKey))
        XCTAssertNil(recorder.action)
        XCTAssertNil(recorder.problem)
        XCTAssertFalse(recorder.record(keyCode: kVK_ANSI_K, flags: .control), "keys are left alone when nothing is recorded")
    }

    func testAShortcutThatCannotBeUsedIsNotSaved() {
        for (code, flags, problem) in [
            (kVK_ANSI_J, NSEvent.ModifierFlags.shift, ShortcutProblem.needsModifier),
            (kVK_ANSI_H, [.control, .shift], .usedBy(.hideAll)), (kVK_Space, .control, .usedBySystem),
        ] {
            recorder.start(.newNote)
            XCTAssertTrue(recorder.record(keyCode: code, flags: flags))
            XCTAssertEqual(recorder.problem, problem)
            XCTAssertEqual(recorder.problemAction, .newNote)
            XCTAssertEqual(preferences.shortcuts, ShortcutAction.defaults)
        }
    }

    func testEscapeCancelsAndDeleteTurnsOff() {
        recorder.start(.library)
        XCTAssertTrue(recorder.record(keyCode: kVK_Escape, flags: []))
        XCTAssertNil(recorder.action)
        XCTAssertEqual(preferences.shortcuts, ShortcutAction.defaults)
        recorder.start(.library)
        XCTAssertTrue(recorder.record(keyCode: kVK_Delete, flags: []))
        XCTAssertNil(preferences.shortcuts[.library])
        recorder.restoreDefaults()
        XCTAssertEqual(preferences.shortcuts, ShortcutAction.defaults)
    }

    func testSystemShortcutsWithTheFnKeyDoNotCount() {
        let withFn = Int(kEventKeyModifierFnMask)
        XCTAssertNil(Shortcut.systemShortcut(keyCode: kVK_ANSI_C, modifiers: controlKey | withFn))
        XCTAssertEqual(
            Shortcut.systemShortcut(keyCode: kVK_LeftArrow, modifiers: controlKey | withFn),
            Shortcut(keyCode: kVK_LeftArrow, modifiers: controlKey),
            "arrow keys always have it")
        XCTAssertEqual(Shortcut.systemShortcut(keyCode: kVK_Space, modifiers: cmdKey), Shortcut(keyCode: kVK_Space, modifiers: cmdKey))
    }

    func testNames() {
        XCTAssertEqual(Shortcut(keyCode: kVK_F5, modifiers: cmdKey | shiftKey | optionKey | controlKey).title, "⌃⌥⇧⌘F5")
        XCTAssertEqual(Shortcut(keyCode: kVK_Space, modifiers: controlKey).title, "⌃Space")
        XCTAssertEqual(Shortcut(keyCode: kVK_LeftArrow, modifiers: cmdKey).title, "⌘←")
        XCTAssertEqual(Shortcut(keyCode: kVK_ANSI_N, modifiers: controlKey | shiftKey).title, "⌃⇧N")
    }

    // Keys that nobody uses, because they are taken from every app while the test runs.
    private let rare = Shortcut(keyCode: kVK_F19, modifiers: cmdKey | shiftKey | optionKey | controlKey)

    func testAPressedHotKeyRunsItsAction() throws {
        let keys = HotKeys()
        var pressed: [ShortcutAction] = []
        keys.onPress = { pressed.append($0) }
        keys.update([.library: rare])
        XCTAssertEqual(keys.refused, [])
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        var id = keys.hotKeyID(for: .library)
        SetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetApplicationEventTarget())
        XCTAssertEqual(pressed, [.library])
    }

    func testAHotKeyMacOSRefusesIsReported() {
        let first = HotKeys(), second = HotKeys()
        first.update([.newNote: rare])
        second.update([.library: rare])
        XCTAssertEqual(second.refused, [.library])
        first.isPaused = true
        second.update([.library: rare])
        XCTAssertEqual(second.refused, [])
    }
}
