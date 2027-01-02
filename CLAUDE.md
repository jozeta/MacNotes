# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A sticky notes app that lives in the Mac's menu bar: notes on the desktop with eleven themes, a colour per note, labels and alarms, Markdown styled
as you type, and a library for hidden notes. Personal app, macOS 14+, no third-party packages. The only network use is the update check
(`Updates/`), which asks GitHub Releases and installs only archives signed with the key in the owner's keychain.

Approved design (read it before building): `docs/superpowers/specs/2026-12-30-macnotes-design.md`, mockups beside it.
**Status:** 0.3.0 was the first released version. Decisions for it: `docs/superpowers/plans/2026-12-30-macnotes-0.3.md`.

Project type: Swift / macOS app. Created 2026-12-30. **Keep this file up to date** as the project takes shape:
replace the starter sections below with the real commands, architecture and rules once they exist.

## Commands

```sh
./run-app.sh        # starts it from source as local.macnotes.dev, with notes in .build/dev-data (or: claude-update)
./install-app.sh    # release build into /Applications (or another folder as argument); ask before running it
```

Tests:

```sh
swift test
swiftlint           # if installed (brew install swiftlint)
```

## Layout

- `Package.swift`: SwiftPM manifest (macOS 14+)
- `Sources/MacNotes/`: the app (views and windows)
- `make-release.sh`: builds and signs the files of a GitHub release (tag `v` + `VERSION`), publishes nothing;
  sends the app to Apple for notarising (saved login `LadaNotary`), so ask before running it;
  `Sources/ReleaseTool/`: the update signature. Never make a second key: installed copies would refuse all later updates
- `make-app.sh`: builds the `.app` bundle for both `run-app.sh` and `install-app.sh`, with the service, the Focus filter and
  the actions for Shortcuts (`NoteIntents.swift`) only for `local.macnotes`; `Resources/AppIcon.icns`: its icon (made from `AppIcon.svg`)
- `Sources/MacNotesCore/`: logic, kept out of the views so it can be tested
- `Tests/MacNotesCoreTests/`: tests

## Architecture

- SwiftUI for the library, settings and note chrome; AppKit for note windows (`NSPanel`), the editor (`NSTextView`)
  and window levels.
- `MacNotesCore` has no UI: notes, storage, Markdown styling, theme rules. Test it first with `swift test`.
- Storage in `~/Library/Application Support/MacNotes/`: one `.md` per note with only its text, images in `Notes/Images`, and
  `library.json` for the rest (new properties must be optional).
  Development runs use a separate folder, never the real notes.
- `Note.frame` is always the whole note; a folded window derives its own. `NoteVisibility` alone decides which notes are visible.
- Colours of a theme come from `Theme` (paper, card, accent, all with tested contrast), its drawing from `NotePaper` and `PaperDetails`, what
  it does to the text from `NoteTextLook`, and what it adds to the strip from `StripLook`.
- The desktop of a note (`Note.desktop`) is only read from macOS, in `Desktops`: the functions are private, so they may be missing, and then
  all notes are on all desktops.
- The ribbon (`NoteRibbon`) sticks out of the paper: the part outside is drawn by `ShadowPanel`, the rest by `RibbonView`. `NoteTextContainer` leads the text around it.
- Files in the notes folder are only reached through `OpenFolder`, never by path: it follows no links, so other apps cannot lead it elsewhere.
- Labels are given by themselves in `LabelRules.swift` only, for ticked boxes and ringing alarms, never for another label.
  `NoteStore` applies it to every change of text.
- Notes and labels hold only the ids of groups and labels. An id that no longer exists counts as none.
- Limits against files and text made to stop the app: `StoreLimits` (the folder), `LongText` (what a note shows), `ImageBudget` and
  `NoteImageCache.mustWait` (images), `ServiceLimit`. A note that is cut (`isCut`) must never save what it shows.
- `Note.isFromElsewhere`: another app made the file, and the user has not shown or changed the note. Such notes only get half of `StoreLimits`.
- `PaperEffects` (see-through, shine, blur) changes only the drawing of the paper. macOS draws the blur, and is late with it after a
  change of desktop. Without it `NotePaper.worstPaper` keeps the text readable.
- The settings of a note whose file is missing are kept for 30 days (`NoteStore+Missing.swift`), and go to a file with the same text.
- Never search whole texts with `range(of:)` and `.caseInsensitive` or an open-ended regular expression: both can take hours in text made
  for that. Read them once (`mayLink`), or use `withoutEndlessMarks` first.
- Compare texts of notes with `isWritten(like:)`, not `==`, which can take minutes.
- Links hold the title (`NoteLinks.swift`), so files can be read without the app. They follow a new title when the note is left.
- All changes in the editor go through `NoteTextView.apply`, which refuses them in a locked note, except ticking.
- A label's properties are set, and put back to the defaults for new notes, only by `Note.setLabel`, and a followed app's position by `Note.follow`.
- Pasted HTML is read by `HTMLReader`, never with WebKit or `NSAttributedString(html:)`, which load remote images.
- Never lose text: atomic writes, keep both versions on a conflict, hiding is not deleting.

## Design

Own look (`design=own`), not Låda Glass: standard Mac controls, system font and accent colour, light and dark with the
system. Only the notes have themes (`ThemeID`; five of them follow the light or dark appearance of the Mac): one style for all notes, a colour per note. Everything must work by keyboard and with VoiceOver.

## Working agreements

- This repo follows the app standards in `~/Desktop/code/tools/standards/STANDARDS.md` (rule IDs,
  severities). `claude-check --repo .` checks it; decisions and reasoned waivers go in `.claude-standards`.
- Plan before building: agree on goals, scope and tech choices first, then implement in small,
  tested steps (failing test first).
- Never commit secrets. `.env` files are gitignored; commit only `.env.example` with placeholders.
- Untrusted data (network, files, URLs, storage, user input) is rendered with `textContent` or a
  sanitizer, never `innerHTML`; no `eval`; no third-party requests (self-host libraries in `vendor/`).
- Keep CI (`.github/workflows/ci.yml`) green; record user-visible changes under "Unreleased" in
  `CHANGELOG.md`.
- Version 0.7.0 (in `VERSION`). Show it in the app (an About page, `--version` or a footer, read
  from that file). Bump it on every push that changes the app (patch: fixes, minor: features, major:
  breaking changes), and in the same commit move "Unreleased" under the new version and update the
  README's version and "What's new".
- The README stays detailed: what it is, installation, configuration and settings, how-tos, and
  screenshots in a grid with a caption under each.
- Remote: `jozeta/MacNotes` (public). Don't push or publish releases unless asked. A release is `./make-release.sh`, then a
  GitHub release with the tag `v` + `VERSION` and both files; installed copies offer it at their next start.
