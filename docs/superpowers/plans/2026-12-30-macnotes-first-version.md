# MacNotes First Version Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A menu bar sticky notes app with floating, themed notes, Markdown styled while typing, and a library.

**Architecture:** `MacNotesCore` holds everything testable without a screen: the note model, Markdown parsing and editing, theme rules and file storage. `MacNotes` holds the UI: `NSPanel` note windows with an `NSTextView` editor, and SwiftUI for the library and settings. The UI changes notes only through `NoteStore`.

**Tech Stack:** Swift, SwiftPM, SwiftUI, AppKit (TextKit 1 for the editor), XCTest. Carbon hot keys and ServiceManagement from the system.

**Spec:** `docs/superpowers/specs/2026-12-30-macnotes-design.md`

## Global Constraints

- macOS 14 or later. No third-party packages. No network access. English only.
- Logic in `MacNotesCore`, tested with `swift test`; views and windows in `MacNotes`.
- Standard Mac controls, system font and accent colour; menus, library and settings follow light and dark mode.
- Everything works by keyboard; WCAG AA contrast; Reduce Motion and Reduce Transparency respected; 24-hour times.
- A note's text is never lost or silently overwritten.
- Tests and development runs never touch `~/Library/Application Support/MacNotes/`.
- Run `swift test` (and `swiftlint --strict` if installed) before each commit. Build in a worktree; do not push.

## Review Focus

1. **Dead keys, input methods and emoji** (`é`, `👩‍👩‍👧`): composing must not be interrupted by restyling, and ranges stay correct. Tasks 3 and 8.
2. **Ordinary text that looks like Markdown** (`2 * 3 * 4`, `snake_case_name`, unfinished `**bold`): left alone. Task 3.
3. **A file that is not UTF-8, or has Windows line endings:** never overwritten or normalised just by being loaded. Task 5.
4. **The data folder is unreadable or disappears while running:** no entries are dropped, and the next save recreates it. Tasks 5 and 6.
5. **A very large paste:** typing stays responsive. Tasks 3 and 8.

## File Structure

```
Sources/MacNotesCore/
  Note.swift            model, title, excerpt, progress
  Theme.swift           themes, colours, contrast
  MarkdownStyler.swift  text -> spans
  MarkdownEditing.swift checkbox, lists, wrapping
  LinkPolicy.swift      which links may open
  LibraryFile.swift     library.json format
  NoteStore.swift       load, save, state changes, search
  FramePlacement.swift  rescue off-screen frames, place new notes
Sources/MacNotes/
  MacNotesApp.swift, AppController.swift, StatusMenu.swift, FolderWatcher.swift
  Notes/    NotePanel.swift, NoteWindowController.swift, NoteChrome.swift, NoteMenu.swift
  Editor/   NoteTextView.swift, MarkdownLayout.swift
  Themes/   ThemeBackground.swift
  Library/  LibraryView.swift, NoteTile.swift
  Settings/ SettingsView.swift, Preferences.swift, Shortcuts.swift, LoginItem.swift
```

`MacNotesCore.swift`, its greeting test and `DesignSystem/LadaGlass.swift` are deleted (Tasks 2 and 7).

---

### Task 1: Trial of the uncertain parts (throwaway)

**Files:** a scratch Swift package outside the repo. Modify afterwards: the design document.

**Interfaces:** Produces a written answer to each question below, used by Tasks 8 and 9.

- [ ] **Step 1: Desktop note.** Borderless `NSPanel` at `kCGDesktopIconWindowLevel + 1` with `.canJoinAllSpaces, .stationary`. Check: visible above desktop icons and behind windows; can be clicked and typed in; rises to `.floating` on focus and drops back; stays when Show Desktop is used.
- [ ] **Step 2: Hidden symbols.** TextKit 1 `NSTextView` whose `NSLayoutManagerDelegate` gives hidden characters the `.null` glyph property. Check: `**bold**` shows without stars on other lines, symbols show on the cursor's line, copying still gives the full text, and arrow keys do not get stuck.
- [ ] **Step 3: Drawn checkbox.** Draw `- [ ]` as a checkbox through the same delegate. Check: a click toggles it without moving the cursor.
- [ ] **Step 4: Record.** Add a "Trial results" section to the design document with what worked. If desktop clicking fails, use the fallback in the spec. If hiding fails, stop and ask the owner.
- [ ] **Step 5: Commit** the document only: `Record the results of the editor and desktop trial`

### Task 2: Note model and theme rules

**Files:** Create `Note.swift`, `Theme.swift`; delete `MacNotesCore.swift` and its test. Tests: `NoteTests.swift`, `ThemeTests.swift`

**Interfaces:** Produces:

```swift
enum NoteState: Codable, Equatable, Sendable { case onScreen, hidden, trashed(Date) }
enum PositionMode: String, Codable, CaseIterable, Sendable { case onTop, normal, desktop }
enum ThemeID: String, Codable, CaseIterable, Sendable { case mac, realistic, cartoon, notebook }
enum ShadowStrength: String, Codable, CaseIterable, Sendable { case none, light, medium, strong }
struct RGB: Codable, Equatable, Sendable { var red, green, blue: Double }      // 0...1
struct NoteStyle: Codable, Equatable, Sendable {
    var theme: ThemeID; var color: RGB; var fontName: String?; var fontSize: Double; var shadow: ShadowStrength
    static let standard: NoteStyle      // mac, yellow, nil, 14, medium
}
struct Note: Identifiable, Equatable, Sendable {
    let id: String; var text: String; let created: Date; var modified: Date
    var state: NoteState; var frame: CGRect?; var position: PositionMode; var style: NoteStyle
    var title: String { get }; var excerpt: String { get }; var progress: (done: Int, total: Int)? { get }
}
struct Theme { static func defaultFontName(_ id: ThemeID) -> String? }         // nil = system font
enum NoteColors { static let presets: [(name: String, rgb: RGB)]; static func textIsDark(on: RGB) -> Bool }
```

All are `public`. Presets: yellow `#ffe677`, pink `#ffb3c7`, blue `#a9d8f7`, green `#bfe8a4`, orange `#ffc987`, grey `#e4e4e8`. Fonts: Mac `nil`, Realistic `Bradley Hand`, Cartoon `Chalkboard SE`, Notebook `Noteworthy`.

- [ ] **Step 1: Write failing tests**
  - `title` of `"# Saturday\n- [x] Coffee\n- [ ] Garage"` is `"Saturday"`, `progress` is `(1, 2)`, `excerpt` is `"Coffee Garage"`
  - `title` skips leading blank lines and strips inline symbols; for empty or whitespace text it is `"New note"`; `progress` is `nil` without checkboxes
  - `NoteStyle(fontSize: 5)` clamps to 10 and `99` to 36, also when decoded
  - `textIsDark` is true for all presets, false for `#1b1b1b`; for 1,000 seeded random colours the chosen text (black or white) has a contrast of at least 4.5
- [ ] **Step 2:** `swift test`, expect compile failure
- [ ] **Step 3: Implement**
- [ ] **Step 4:** `swift test`, expect PASS
- [ ] **Step 5: Commit** `Add the note model and theme rules`

### Task 3: Markdown spans

**Files:** Create `MarkdownStyler.swift`, `LinkPolicy.swift`. Tests: `MarkdownStylerTests.swift`, `LinkPolicyTests.swift`

**Interfaces:** Produces:

```swift
struct MarkdownSpan: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case heading(Int), bold, italic, strikethrough, code, link(String)
        case symbol                    // hidden when the cursor is on another line
        case bullet, number            // list markers: always shown, "-" drawn as a bullet
        case checkbox(Bool)            // the whole "- [ ]"
        case doneItem                  // text after a checked box
    }
    let range: NSRange; let kind: Kind // UTF-16 offsets into the whole text
}
enum MarkdownStyler { static func spans(in text: String, range: NSRange? = nil) -> [MarkdownSpan] }
enum LinkPolicy { static func openableURL(_ string: String) -> URL? }
```

All Markdown is line-based (no multi-line constructs), so `range` is widened to whole lines and only those are parsed.

- [ ] **Step 1: Write failing tests**, one per rule, asserting exact ranges
  - `# A` to `###### A`; `#A` is plain text
  - `**b**`, `*i*`, `_i_`, `~~s~~`, `` `c` ``, `[t](https://a.se)`, bold inside a heading and a list item, `**a *b* c**`
  - no styling inside code; `\*a\*` stays plain
  - `- a`, `* a`, `+ a`, `12. a`, indented lists; `- [ ] a`, `- [x] a`, `- [X] a`
  - no spans for `2 * 3 * 4`, `snake_case_name`, `**unfinished`, `[t](`, `- [y] a` beyond its bullet
  - `"👩‍👩‍👧 é **b**"` gives UTF-16 ranges that extract exactly `b`; `\r\n` lines give no span containing `\r`
  - parsing one line of a two-line text by `range` equals that line's part of the full result
  - 200,000 characters parse in under 1 second
  - `openableURL` accepts `http`, `https`, `mailto` in any case; returns `nil` for `file:`, `javascript:`, custom schemes, and strings without a scheme
- [ ] **Step 2:** `swift test`, expect compile failure
- [ ] **Step 3: Implement** a hand-written line scanner, not one large regular expression
- [ ] **Step 4:** `swift test`, expect PASS
- [ ] **Step 5: Commit** `Parse Markdown into styled spans`

### Task 4: Markdown editing

**Files:** Create `MarkdownEditing.swift`. Test: `MarkdownEditingTests.swift`

**Interfaces:** Produces:

```swift
struct TextEdit: Equatable, Sendable { let range: NSRange; let replacement: String; let selection: NSRange }
enum MarkdownEditing {
    static func toggleCheckbox(in text: String, at location: Int, selection: NSRange) -> TextEdit?
    static func newline(in text: String, selection: NSRange) -> TextEdit?        // nil: ordinary newline
    static func toggleWrap(in text: String, selection: NSRange, with symbol: String) -> TextEdit
}
```

- [ ] **Step 1: Write failing tests**, each applying the edit and comparing text and selection
  - toggle `- [ ] a` to `- [x] a` and back, selection unchanged; `nil` on a line without a checkbox
  - newline after `- a` adds `- `; after `9. a` adds `10. `; after `- [x] a` adds `- [ ] `; indentation is kept
  - newline on an empty item removes the marker; in plain text it is `nil`; mid-item it splits the item
  - wrap `word` with `**` and unwrap it again; with an empty selection the cursor ends between the symbols
- [ ] **Step 2:** `swift test`, expect compile failure
- [ ] **Step 3: Implement**
- [ ] **Step 4:** `swift test`, expect PASS
- [ ] **Step 5: Commit** `Add checkbox, list and wrapping edits`

### Task 5: Loading and saving

**Files:** Create `LibraryFile.swift`, `NoteStore.swift`. Test: `NoteStoreTests.swift` (each test in its own temporary folder)

**Interfaces:** Consumes Task 2. Produces:

```swift
struct LibraryFile: Codable { static let currentVersion = 1; var version: Int; var entries: [Entry] } // Entry: a Note minus text
enum StoreNotice: Equatable, Sendable { case libraryReset, unreadableFile(String), saveFailed(noteID: String, message: String) }
@MainActor @Observable final class NoteStore {
    init(folder: URL, now: @escaping () -> Date = Date.init)
    private(set) var notes: [Note]; private(set) var notices: [StoreNotice]
    func load() throws
    func create(text: String = "", style: NoteStyle, position: PositionMode, frame: CGRect? = nil) -> Note
    func setText(_ text: String, for id: String)
    func update(_ id: String, _ change: (inout Note) -> Void)    // style, position, frame; not text or state
    func flush()                                                 // writes every unsaved change
    var hasUnsavedChanges: Bool { get }
}
```

Files: `Notes/yyyy-MM-dd-<8 hex>.md` and `library.json`. The id is the file name without `.md`. The caller schedules `flush()`.

- [ ] **Step 1: Write failing tests**
  - create, flush and load in a new store gives an equal note; the `.md` holds exactly the typed text
  - only `setText` changes `modified`
  - an unknown `.md` loads as hidden with the standard style; an entry without a file is dropped
  - broken JSON, and a newer `version`, are renamed to `library-unreadable-<date>.json`, notes load as hidden, and `.libraryReset` is reported
  - a Latin-1 file is left byte for byte as it was, is not listed as a note, and reports `.unreadableFile`; a `\r\n` file is unchanged after load and flush
  - ids from `library.json` containing `/` or `..`, and symbolic links in `Notes`, are ignored
  - `load()` throws when `Notes` exists but cannot be read, and `library.json` is then unchanged
  - a failed write (read-only folder) keeps the text and the unsaved mark and reports `.saveFailed`; after the folder is writable, `flush()` succeeds and clears the notice
- [ ] **Step 2:** `swift test`, expect compile failure
- [ ] **Step 3: Implement** with `Data.write(options: .atomic)`; write text files before `library.json`
- [ ] **Step 4:** `swift test`, expect PASS
- [ ] **Step 5: Commit** `Store notes as plain files`

### Task 6: Hiding, trash, outside changes and search

**Files:** Modify `NoteStore.swift`. Tests: `NoteStoreStateTests.swift`, `NoteStoreConflictTests.swift`

**Interfaces:** Produces, on `NoteStore`:

```swift
func show(_ id: String); func hide(_ id: String); func trash(_ id: String); func restore(_ id: String)
func deletePermanently(_ id: String); func purgeTrash(olderThanDays days: Int?)   // nil = never
func duplicate(_ id: String) -> Note?
func reloadChangedFiles()
enum Filter: CaseIterable, Sendable { case all, onScreen, hidden, trash }
func notes(in filter: Filter, matching query: String = "") -> [Note]              // newest change first
```

- [ ] **Step 1: Write failing tests**
  - hiding a note with only whitespace deletes it and its file; otherwise state is `hidden`
  - restore gives `hidden`; `.all` leaves out the trash; permanent deletion works only on trashed notes
  - purge at 30 days removes a note trashed 31 days ago and keeps one from 29 days ago; `nil` removes nothing
  - outside change without unsaved text: the note reloads. With unsaved text: the note keeps its text, and a new hidden note holds the outside version. Also when `flush()` meets the change first
  - a file removed while running: the note stays, and the next edit writes it again, also if the whole folder is gone
  - our own saves do not count as outside changes
  - searching `rapa` finds `Räpa`, and case is ignored
- [ ] **Step 2:** `swift test`, expect FAIL
- [ ] **Step 3: Implement.** Keep the last known disk text per note; before each write, compare it with the file
- [ ] **Step 4:** `swift test`, expect PASS
- [ ] **Step 5: Commit** `Add hiding, trash, search and conflict handling`
- [ ] **Step 6: Review** Tasks 5 and 6 with `/code-review high` before building on them. This is where text could be lost.

### Task 7: Menu bar app and note windows

**Files:** Create `AppController.swift`, `StatusMenu.swift`, `FolderWatcher.swift`, `Notes/NotePanel.swift`, `Notes/NoteWindowController.swift`, `Notes/NoteChrome.swift`, `FramePlacement.swift` (Core). Modify `MacNotesApp.swift`, `run-app.sh`. Delete `LadaGlass.swift`. Test: `FramePlacementTests.swift`

**Interfaces:** Produces:

```swift
enum FramePlacement {
    static let defaultSize = CGSize(width: 260, height: 240), minimumSize = CGSize(width: 160, height: 120)
    static func visible(_ frame: CGRect, screens: [CGRect]) -> CGRect
    static func newNote(on screen: CGRect, after previous: CGRect?) -> CGRect
}
@MainActor final class AppController {
    let store: NoteStore
    func newNote(text: String = ""); func open(_ id: String); func hide(_ id: String)
    func toggleHideAll(); var allHidden: Bool { get }; func showLibrary(); func showSettings()
}
```

- [ ] **Step 1: Write failing tests:** a frame on a missing screen moves fully onto the first one; a visible frame is unchanged; an oversized frame shrinks to fit; a second new note is offset by 24 points and wraps at the screen edge
- [ ] **Step 2:** `swift test`, expect FAIL; implement `FramePlacement`; expect PASS
- [ ] **Step 3: App shell.** Accessory activation policy; `NSStatusItem` with the menu in the spec's order; a main menu with Edit commands even though it is not visible. Data folder from `MACNOTES_DATA_DIR`, else Application Support. `flush()` 0.5 s after the last change, and on hide, quit, sleep and focus loss. `FolderWatcher` and app activation call `reloadChangedFiles()`. If `load()` throws, show an alert and offer Try Again or Quit, never an empty library
- [ ] **Step 4: Note window.** Borderless resizable `NSPanel` that can become key, a drag strip, and ✕ / pin / style / ⋯ buttons shown on hover or keyboard focus. A plain text view for now. ⌘W hides; a shortcut opens ⋯ (duplicate, copy as Markdown, move to trash). A failed save shows a message on the note
- [ ] **Step 5: `run-app.sh`:** bundle id `local.macnotes.dev`, `LSUIElement`, `LSMultipleInstancesProhibited`, data in `.build/dev-data`
- [ ] **Step 6: Check in the running app:** create, type, move, quit and restart; the note is back with its text and place. Real data folder untouched
- [ ] **Step 7: Commit** `Add the menu bar app and note windows`

### Task 7b: Position, alarm and background in the note menu (added at the owner's request)

Done before Task 8. Brings forward `NotePanel.apply(position:raised:)` from Task 9, and `NoteMenu` with the colours from Task 10. Adds `Note.alarm`, `NoteStore.setAlarm(_:for:)`, `dueAlarms` and `nextAlarm`. New notes stick to the desktop.

### Task 8: Live Markdown editor

**Files:** Create `Editor/NoteTextView.swift`, `Editor/MarkdownLayout.swift`. Modify `NoteWindowController.swift`. Test: `Tests/MacNotesTests/NoteTextViewTests.swift` (new test target on `MacNotes`)

**Interfaces:** Consumes Tasks 1, 3 and 4. Produces:

```swift
@MainActor final class NoteTextView: NSTextView {
    var onTextChange: ((String) -> Void)?
    func apply(style: NoteStyle); func replaceTextFromDisk(_ text: String)
}
```

- [ ] **Step 1: Write failing tests** on a view without a window
  - after typing `**b**\nx`, `string` is exactly that, `b` has a bold font, and the stars are hidden only while the cursor is on line 2
  - clicking the checkbox changes the text once; one undo restores it; ⌘⏎, ⌘B, ⌘I and Return apply the Task 4 edits
  - pasting rich text inserts plain text
  - with marked text (`setMarkedText`), no attributes change until it is committed
  - in a 200,000 character text, one typed character restyles only its own line
- [ ] **Step 2:** `swift test`, expect FAIL
- [ ] **Step 3: Implement** using the approach recorded in Task 1. Every edit goes through `shouldChangeText` and `didChangeText` so that undo works. Turn off smart quotes, dashes and automatic replacement. ⌘-click opens `LinkPolicy.openableURL` only
- [ ] **Step 4:** `swift test`, expect PASS. In the running app, check Swedish characters, dead keys, emoji and VoiceOver reading a checkbox as a checkbox
- [ ] **Step 5: Commit** `Style Markdown while typing`

### Task 9: Position modes and Hide All

**Files:** Modify `NotePanel.swift`, `NoteWindowController.swift`, `AppController.swift`, `StatusMenu.swift`. Test: `Tests/MacNotesTests/NotePanelTests.swift`

**Interfaces:** Uses `NotePanel.apply(position:raised:)` from Task 7b. What is left is Hide All.

- [ ] **Step 1: Write failing tests:** `onTop` gives `.floating` with `canJoinAllSpaces` and `fullScreenAuxiliary`; `normal` gives `.normal` without `canJoinAllSpaces`; `desktop` gives the level from Task 1 unfocused and `.floating` focused; Hide All leaves every note's state as `onScreen`, and a note created meanwhile is shown alone
- [ ] **Step 2:** `swift test`, expect FAIL; implement; expect PASS
- [ ] **Step 3: Check in the running app:** two Spaces, a full-screen app, Show Desktop, and disconnecting a second display if there is one
- [ ] **Step 4: Commit** `Add position modes and Hide All`

### Task 10: Themes and note style

**Changed by the owner:** the style is one setting for all notes (`Preferences.noteStyle`), and `Note` has only `color`. Built together with the settings window from Task 12. Of Task 12, the shortcuts and the About page are left. The paper is drawn with AppKit (`NotePaper`), and the shadow is a click-through window of its own (`ShadowPanel`).

**Files:** Create `Themes/ThemeBackground.swift`, `Notes/NoteMenu.swift`. Modify `NotePanel.swift`, `NoteTextView.swift`. Test: `Tests/MacNotesTests/NoteStyleTests.swift`

**Interfaces:** Consumes `NoteStyle`. Produces `struct ThemeBackground: View { init(style: NoteStyle, lineHeight: CGFloat) }` and `static func NoteTextView.font(for: NoteStyle) -> NSFont`.

- [ ] **Step 1: Write failing tests:** each theme gives its default font; a missing font gives the system font at the same size; a note's own font wins over the theme's
- [ ] **Step 2:** `swift test`, expect FAIL; implement the font rule; expect PASS
- [ ] **Step 3: Draw the four themes** after `mockups/note-themes.png`, untilted. The panel is larger than the paper so shadows are not cut off; clicks in that margin pass through; saved frames are the paper's. Notebook lines follow the text's line height and scroll with it. Reduce Transparency makes the Mac theme opaque
- [ ] **Step 4: Style menu:** theme, six colours plus the colour picker, theme font or any installed font, size 10 to 36, shadow
- [ ] **Step 5: Check with screenshots:** 4 themes × 6 colours, light and dark, one dark custom colour, 10 and 36 pt
- [ ] **Step 6: Commit** `Add the four themes and per-note style`

### Task 11: Library

**Files:** Create `Library/LibraryView.swift`, `Library/NoteTile.swift`. Modify `AppController.swift`

**Interfaces:** Consumes `NoteStore.notes(in:matching:)` and the Task 6 actions.

- [ ] **Step 1: Build the window** after `mockups/app-interface.png`: `NavigationSplitView`, sidebar with counts, tile grid, `.searchable`, + button. Arrow keys move the selection, Return and double-click open the note, Delete moves it to the trash
- [ ] **Step 2: Context menus** as in the spec; permanent deletion asks first and says it cannot be undone
- [ ] **Step 3: Empty states** for no notes, no results (naming the search) and empty trash. Show `libraryReset` and `unreadableFile` notices here in plain words
- [ ] **Step 4: Check in the running app** by mouse, by keyboard only, and with 300 generated notes
- [ ] **Step 5: Commit** `Add the notes library`

### Task 12: Settings and global shortcuts

**Files:** Create `Settings/SettingsView.swift`, `Settings/Preferences.swift`, `Settings/Shortcuts.swift`. Modify `AppController.swift`. Tests: `Tests/MacNotesTests/PreferencesTests.swift`, `ShortcutsTests.swift`

**Interfaces:** Produces:

```swift
@MainActor @Observable final class Preferences {
    init(defaults: UserDefaults)
    var showDockIcon: Bool; var trashDays: Int?; var newNoteStyle: NoteStyle; var newNotePosition: PositionMode
    var shortcuts: [ShortcutAction: Shortcut]       // a missing action is turned off
}
enum ShortcutAction: String, Codable, CaseIterable { case newNote, hideAll, library }
struct Shortcut: Codable, Hashable { var keyCode: UInt32; var modifiers: UInt32 }
enum ShortcutProblem: Equatable { case usedBy(ShortcutAction), usedBySystem, refused, needsModifier }
```

- [ ] **Step 1: Write failing tests:** defaults are Dock icon off, 30 days, `NoteStyle.standard`, `desktop`, and ⌃⇧N, ⌃⇧H, ⌃⇧L; values survive a new instance; invalid stored values give the default; turning a shortcut off survives a restart; duplicates give `.usedBy`; a key without ⌘, ⌃ or ⌥ gives `.needsModifier`
- [ ] **Step 2:** `swift test`, expect FAIL; implement; expect PASS
- [ ] **Step 3: Hot keys** with `RegisterEventHotKey`; system clashes from `CopySymbolicHotKeys`. No Accessibility permission
- [ ] **Step 4: Settings window** with General, New Notes, Shortcuts and About (version from the bundle, MIT licence). The Dock setting switches the activation policy at once. Purge the trash at start and once a day
- [ ] **Step 5: Check in the running app:** each shortcut from another app, and typing in a note with the Dock icon on and off
- [ ] **Step 6: Commit** `Add settings and global shortcuts`

### Task 13: Login item and installer

**Files:** Create `Settings/LoginItem.swift`, `install-app.sh`. Modify `SettingsView.swift`, `run-app.sh`, `.github/workflows/ci.yml`

- [ ] **Step 1: `install-app.sh`:** release build, bundle id `local.macnotes`, version from `VERSION`, ad hoc signature, checked with `codesign --verify`. Asks a running MacNotes to quit normally so it saves, then replaces `/Applications/MacNotes.app`; it stops if the app does not quit. Share the bundle steps with `run-app.sh`
- [ ] **Step 2: Login item** with `SMAppService.mainApp`. The switch shows the real `status`; `.requiresApproval` shows a sentence and a button to System Settings. In a development build it is disabled with an explanation
- [ ] **Step 3: Check:** run ShellCheck on both scripts. Ask the owner before installing in `/Applications`; then turn the setting on, and ask them to confirm after their next login
- [ ] **Step 4: Commit** `Add the installer and open at login`

### Task 14: Accessibility, documents and version 0.2.0

**Files:** Modify `README.md`, `CLAUDE.md`, `CHANGELOG.md`, `SECURITY.md`, `VERSION`; add `docs/*.png`

- [ ] **Step 1: Accessibility pass** with `design:accessibility-review`: VoiceOver labels, full keyboard use, contrast, Reduce Motion. Fix what it finds
- [ ] **Step 2: Wording pass** with `design:ux-copy` on menus, settings, errors and empty states
- [ ] **Step 3: Documents:** README with every setting and default, how-tos and real screenshots in the grid instead of the mockups; CLAUDE.md with the real commands and layout; threat model in SECURITY.md (untrusted files, clipboard, links)
- [ ] **Step 4: Version 0.2.0** (minor: new features) in `VERSION`, README and CHANGELOG
- [ ] **Step 5: Verify:** `swift test`, `swiftlint --strict` if installed, `claude-check --repo .` without failures, every spec section against the running app
- [ ] **Step 6: Commit**, then `/code-review high` and `/security-review` on the whole branch, fix what is real, and finish with `superpowers:finishing-a-development-branch`
