# MacNotes

Sticky notes for the Mac that live in the menu bar. Notes float above your other windows, each with its own look,
and Markdown is formatted as you type. For quick reminders and small to-do lists. Your notes stay on your Mac: the only
thing MacNotes uses the network for is asking GitHub for a new version, which you can turn off.

**Version:** 0.1.0 · **Status:** early development. Started 2026-12-30.

## What's new

### 0.1.0

- Project created. Older versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Planned for the first version

Nothing below is built yet; the app is still a starter window. The full design is in
[docs/superpowers/specs](docs/superpowers/specs/2026-12-30-macnotes-design.md).

- **Menu bar app** with global shortcuts; open at login and the Dock icon are optional
- **Position per note:** stuck to the desktop, always on top, or normal
- **Alarms** that bring a note to the front
- **Four themes:** Mac, Realistic, Cartoon and Notebook, with font and shadow for all notes, and a colour per note
- **Markdown as you type:** headings, bold, italic, strikethrough, lists, links, code and clickable checkboxes
- **Notes library** with search, hidden notes and a trash you can restore from
- **Plain files:** each note is a `.md` file on your Mac

Not planned for the first version: sync, an iPhone app, reminders, images, tables and user-made themes.

<table>
  <tr>
    <td><img src="docs/superpowers/specs/mockups/note-themes.png" alt="The four note themes" width="400"><br>Mockup: the four themes</td>
    <td><img src="docs/superpowers/specs/mockups/app-interface.png" alt="Menu, note, library and settings" width="400"><br>Mockup: menu, note, library and settings (the shortcuts are now ⌃⇧)</td>
  </tr>
</table>

## Screenshots

<!-- Once the UI exists, show the screenshots in a grid with a caption under each (claude-shots
     --write MacNotes refreshes the images), e.g.:
<table>
  <tr>
    <td><img src="docs/main.png" alt="Main screen" width="400"><br>The main screen</td>
    <td><img src="docs/settings.png" alt="Settings" width="400"><br>Settings</td>
  </tr>
</table>
-->

## Installation

```sh
./install-app.sh    # builds MacNotes and installs it in /Applications; run it again to update
./run-app.sh        # for development: starts it from source, with its own separate notes (or: claude-update)
```

Your notes are in `~/Library/Application Support/MacNotes` and are kept when you update.

## Configuration

(Every setting, what it does and its default, once there are any.)

## How to

(A short how-to for each main task, once the app does something.)

## Tests

```sh
swift test
swiftlint           # if installed (brew install swiftlint)
```

## License

MIT. See [LICENSE](LICENSE).
