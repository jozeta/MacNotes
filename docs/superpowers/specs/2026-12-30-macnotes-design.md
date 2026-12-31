# MacNotes: design of the first version

Date: 2026-12-30. Status: approved 2026-12-30. Changed the same day at the
owner's request: notes stick to the desktop by default, alarms are part of the first
version, and the note style is one setting for all notes instead of one per note.

Points marked **(call)** were proposed while writing this up and approved with the document.

## Intent

A sticky notes app for the Mac that lives in the menu bar. Notes float above other windows, look good, can be
styled one by one, and are written in Markdown that is formatted as you type. The app around the notes looks and
behaves like a standard Mac app.

It is a personal app. The assumed everyday use is quick reminders and small to-do lists (assumed, not confirmed),
so creating a note and typing in it must be instant, and checkboxes must be clickable.

### Goals

- From any app, one shortcut gives a new note with the cursor in it.
- Notes feel like notes: four distinct themes, a choice of font, size and shadow, and a colour per note.
- Nothing gets lost: hiding is not deleting, deleting can be undone, and text is stored as plain files.
- Quiet: no Dock icon by default, note buttons only on hover, no network use but the update check.

### Not in the first version

iCloud or other sync, an iPhone or iPad app, system notifications, images, tables, user-made themes, tags
and folders, notarised distribution, automatic updates.

### It has failed if

- a note's text is ever lost or silently overwritten,
- writing has separate edit and preview modes, or text on other lines jumps while you type,
- it looks like a web page or a design system rather than a Mac app.

## Constraints

- Swift, SwiftPM, macOS 14 or later. No third-party packages **(call)**.
- Logic goes in `MacNotesCore` and is tested with `swift test`; views and windows go in `MacNotes`.
- The owner's app standards apply: keyboard access, WCAG AA contrast, 24-hour times, reduced motion, version shown
  in the app, own icon, empty and error states.
- The look is `design=own`. The vendored `LadaGlass.swift` and its use in the starter screen are removed.
- English only **(call)**.

## Approaches considered

| | What it is | Trade-off |
|---|---|---|
| **A. Live styling (chosen)** | Native text view that styles Markdown while you type | One mode, feels like a real note; the editor is the most work |
| B. Write, then view | Plain text while editing, rendered when you click away | Simpler, and easier for tables and images; the note jumps between two looks |
| C. Web-based editor | A JavaScript editor in a web view per note | Most features soonest; heavy with many notes, less native |

A was picked because a sticky note should have no modes: you click and type.

## Mockups

![The four themes](mockups/note-themes.png)

![Menu, note, library and settings](mockups/app-interface.png)

Where they differ from the text, the text decides: the realistic note is not tilted, the Mac theme has round
checkboxes, and the shortcuts are the ones listed below.

## Structure

SwiftUI for the library, settings and note chrome. AppKit for what SwiftUI does not control well: note windows
(`NSPanel`), the text editor (`NSTextView`), and window levels.

`MacNotesCore` (no UI):

- **Note:** id, text, created and modified dates, state (on screen, hidden, trashed), frame, position mode, style.
- **NoteStore:** loads, saves, searches, hides, trashes, restores and purges.
- **MarkdownStyler:** text in, list of styled ranges out. Also toggles a checkbox and continues a list.
- **Theme:** the four themes as data, and the rules that combine a theme with a note's own choices.

`MacNotes` (UI): the menu bar menu, note windows, editor, library, settings, shortcuts, and login item.

## Notes on screen

- Frameless, resizable, dragged by the top strip. Minimum size 160 × 120, default 260 × 240 **(call)**.
- Buttons in the top strip show on hover, and also while the note has keyboard focus **(call)**: hide (✕)
  and more (⋯: position, alarm, background,
  duplicate, copy as Markdown, hide, move to trash).
- Without a Dock icon there is no menu bar at the top of the screen, so everything in them is also in the note's ⋯
  menu, which a keyboard shortcut opens. ⌘W hides the focused note **(call)**.
- Position, per note:
  - **Always on top:** above other windows, on every Space and over full-screen apps **(call)**.
  - **Normal:** an ordinary window on its own Space.
  - **Stuck to the desktop** (default): behind all windows but above the desktop icons, on every Space, also
    while it is clicked and edited in place (owner, 2026-12-30). A new note, or one opened from the menu or library,
    is in front until it loses focus, because it could be hidden behind other windows **(call)**.
- The frame is remembered. If its display is gone, the note moves to a visible place **(call)**.
- A note that is empty when hidden is discarded **(call)**.
- Quitting and starting again brings back the same notes at the same position and on the same display. Normal notes
  open on the current Space, because macOS gives apps no public way to choose one.

## Alarms

- A note can have one alarm: in 15 minutes, in 1 hour, tomorrow at 09:00, or a chosen date and time. The time shows on
  the ribbon with the note's label (since 0.3.0).
- When it rings, the note comes to the front, also if it was hidden, with a sound for up to 10 seconds and a bar with
  Dismiss. It stays in front until it is dismissed. Hiding the note dismisses it too **(call)**.
- MacNotes has to be running. An alarm that came due while it was closed, or while the Mac slept, rings when it is
  back **(call)**.
- Moving a note to the trash removes its alarm, and a duplicate has none **(call)**.

## Markdown

- Headings, bold, italic, strikethrough, bulleted and numbered lists, checkboxes, links, inline code.
- The file always holds exactly what was typed; styling never changes the text.
- Markdown symbols show, dimmed, only on the line with the cursor. On other lines they are hidden, so the note looks
  like the mockups. That line's text shifts a little when the cursor enters or leaves it.
- `- [ ]` is always drawn as a checkbox, also on the cursor's line **(call)**. Clicking it, or ⌘⏎ on its line **(call)**, changes the text to `- [x]` and strikes
  the item through.
- Return continues a list; Return on an empty item ends it.
- ⌘B and ⌘I wrap the selection. Undo covers typing, checkboxes and formatting. Pasting is plain text **(call)**.
- ⌘-click opens a link **(call)**. Only `http`, `https` and `mailto` links open.

## Look

A theme sets paper, edges, shadow style, checkbox style and default font. Theme, font, size and shadow are chosen in
Settings and apply to all notes at once. Each note has its own background colour, which works in every theme. Pictures
as backgrounds are not planned.

| Theme | Look | Default font |
|---|---|---|
| Mac (default) | Tinted translucent material, rounded corners, soft shadow, round checkboxes | System |
| Realistic | Paper shading, lifted corner, soft shadow; not tilted | Bradley Hand |
| Cartoon | Thick dark outline, flat colour, hard offset shadow | Chalkboard SE |
| Notebook | Ruled lines, red margin, punched holes; lines match the text's line height | Noteworthy |

- **Colours:** yellow, pink, blue, green, orange and grey, plus the system colour picker **(call)**.
- **Font:** the theme's, or any installed font, with a size from 10 to 36 pt **(call)**. A missing font falls back to
  the system font.
- **Shadow:** none, light, medium or strong.
- Text is dark or light depending on the note's colour, whichever has the better contrast. With the system's Reduce
  Transparency on, the Mac theme is opaque **(call)**.
- Notes keep their colours in dark mode **(call)**; menus, library and settings follow the system.

## Menu bar and shortcuts

The menu: New Note, New Note from Clipboard, the notes on screen (click brings one forward), Hide All Notes / Show
All Notes, Notes Library, Settings, Markdown Help, About, Quit.

- Global shortcuts: ⌃⇧N new note, ⌃⇧H hide or show all, ⌃⇧L library. They can be changed or
  turned off, and must not need the Accessibility permission. Settings shows an error for a clash within MacNotes,
  with an enabled system shortcut, or when macOS refuses it. A clash with another app cannot always be detected.
- **Hide All** is temporary: the notes still count as on screen, and come back with Show All or at the next start. A
  note created or opened meanwhile appears on its own, and the next press still brings back the rest **(call)**.
- A new note opens near the pointer's screen centre, slightly offset from the last one **(call)**.

## Library

A window with a sidebar (All Notes, On Screen, Hidden, Trash, each with a count), a grid of tiles in each note's
colour, a search field and a + button.

- A tile shows the first line as the title, a short excerpt, checkbox progress, and whether the note is hidden.
- Double-click or Return shows the note on screen and focuses it. The context menu has show or hide, duplicate, and
  move to trash; in Trash, restore and delete permanently, the latter with a confirmation.
- All Notes leaves out the trash. Newest change first. Search covers the full text, ignoring case and accents
  **(call)**.
- Empty states: no notes yet, no search results, empty trash.

## Settings

| Tab | Setting | Default |
|---|---|---|
| General | Open at login | Off |
| General | Show icon in the Dock | Off |
| General | Check for updates at startup | On |
| General | Notes folder (Show in Finder) | - |
| General | Empty trash after (7, 30, 90 days, never) | 30 days |
| General | Position of new notes | Stuck to the desktop |
| Note Style | Theme, font, text size, shadow (all notes) | Mac, theme's font, 14 pt, medium |
| Note Style | Word wrap (all notes); when off, a note scrolls sideways | On |
| Note Style | Padding around the text: small, medium, large or extra large (all notes) | Medium |
| Note Style | Default colour, for new notes: a preset or any other | Yellow |
| Shortcuts | The three global shortcuts | As above |
| About | Version, licence | - |

- The position and default colour for new notes apply only to notes made afterwards. Note Style changes all notes.
- Changing when the trash is emptied never deletes anything at once: that happens at the start and once a day.
- The Dock setting takes effect at once. With the Dock icon hidden, Edit commands and shortcuts still work in notes.
- Open at login uses the system's own login item service and shows its real state, including when macOS needs the
  user to approve it.

## Storage

In `~/Library/Application Support/MacNotes/` **(call)**; the folder is not configurable in this version:

- `Notes/<created date>-<short id>.md`: one file per note, only the text. Names do not change **(call)**.
- `library.json`: everything else about each note, with a format version.

Rules:

- Text is saved within a second of the last keystroke, and at hide and quit. Writes are atomic.
- If a write fails, the note stays open with its text and says so; it retries at the next change.
- Editing the files in another app is supported **(call)**. The app watches the folder and reloads a changed note. If
  that note also has unsaved changes, both versions are kept: the outside one becomes a separate note.
- A `.md` file without an entry in `library.json` becomes a hidden note. If `library.json` is unreadable, it is set
  aside, not deleted, and rebuilt from the files; the user is told that styles and positions were reset. If only some values in it are
  unreadable, a copy is set aside the same way and only those values are reset.
- An entry whose file is missing is dropped.
- Trashed notes stay in place, marked as trashed with a date, until purged.

## Installing

`install-app.sh` **(call)** builds a release version, signs it for this Mac only, and puts it in `/Applications`, so
that open at login has a stable program to start. `run-app.sh` stays for development and uses a separate data folder,
so tests never touch real notes **(call)**. The app starts without a Dock icon (`LSUIElement`).

## Privacy and security

No analytics. The only network use is the update check: at startup (can be turned off) or from the menu, it asks GitHub
for the latest release of `jozeta/MacNotes`. When the user agrees, it downloads the archive, checks an Ed25519 signature
over the version and the contents, then the bundle id, version and code signature, replaces the app and restarts it.
Older versions are never offered. The private key is only in the owner's keychain. Note text is untrusted when it comes from files or the clipboard: it is
only styled, never run, and links are limited as above. The threat model goes in `SECURITY.md`.

## Testing

- **Unit tests, written first:** the Markdown styler, checkbox toggling, list continuation, saving and loading, every
  storage rule above, search, trash purging, style rules and text contrast.
- **By hand, with screenshots:** four themes in light and dark, position modes with several Spaces, a full-screen app
  and a second display, login item after installing, and VoiceOver and keyboard use.

## Order of work

1. A throwaway trial of the uncertain parts: a note stuck to the desktop that can still be edited, and hidden
   symbols and drawn checkboxes in the text view.
2. Core: notes, storage, Markdown.
3. Note windows and the editor with the Mac theme, and the menu bar menu. Usable from here.
4. The other themes and per-note style.
5. Library and trash.
6. Settings, shortcuts, Dock icon, login item, installer.
7. Accessibility pass, README with screenshots, version 0.2.0.

## Trial results (2026-12-30, macOS 27.2)

Neither fallback is needed.

- **Desktop note:** a borderless non-activating `NSPanel` one level above `desktopIconWindow`, with `canJoinAllSpaces`
  and `stationary`, sits above the desktop icons and behind windows. macOS routes clicks there to the note rather than
  to Finder. It keeps that level when it is clicked; opened from elsewhere it is at `floating` until it resigns key, and stays put in Show Desktop.
  Checked by window order and hit testing; a real mouse click, also during Show Desktop, is still to be tried by hand.
- **Hidden symbols:** TextKit 1 with an `NSLayoutManagerDelegate` that marks hidden characters as `.null` glyphs. The
  text itself is untouched, copying gives the full Markdown, and the arrow keys never get stuck.
- **Checkbox:** the first character of `- [ ]` becomes a control glyph with a fixed width where the box is drawn, and
  the rest is hidden. The arrow keys step over it as one unit. A click toggles it without moving the cursor, and one
  undo restores it, although undo moves the cursor to the checkbox.
- **Watch out:** a panel shown at launch may become key by itself, and the text colour must be set explicitly because
  the default is white in dark mode.

## Left to the builder

Text system details (TextKit version, how checkboxes are drawn), exact spacing and colour values within the agreed
mockups, animation, how shortcuts are recorded, and file names in the source.

## Since 0.6

- **Themes:** seven more, chosen by the owner from mockups: Glass, Window, Widget, List, Page, Slate and Kraft (with lighter paper than in the
  mockup, and not tilted). The first five follow the appearance of the Mac. Strip, Blueprint and Receipt were not chosen.
- **Desktops:** a note is on all desktops of Mission Control or on one, chosen per note, with a setting for new notes. A normal window is no
  longer on a Space of its own by itself. macOS has no public way to name a Space, so the app asks the window server and does without if it
  gets no answer. A note is only put on its desktop while that is shown; the app never switches desktops or moves windows between them.
