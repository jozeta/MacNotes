# MacNotes

Sticky notes for the Mac that live in the menu bar. Notes stick to the desktop or float above your other windows, and
Markdown is formatted as you type. For quick reminders and small to-do lists. Your notes stay on your Mac: the only
thing MacNotes uses the network for is asking GitHub for a new version, which you can turn off.

**Version:** 0.2.0 · macOS 14 or later

<table>
  <tr>
    <td><img src="docs/themes.png" alt="Four notes, one in each theme" width="400"><br>The four themes: Mac, Realistic, Cartoon and Notebook</td>
    <td><img src="docs/library.png" alt="The notes library with six notes" width="400"><br>The notes library, with search, hidden notes and the trash</td>
  </tr>
  <tr>
    <td><img src="docs/style.png" alt="The Note Style settings" width="400"><br>Theme, font, shadow, padding and colour</td>
    <td><img src="docs/help.png" alt="The Markdown Help window" width="400"><br>Markdown Help shows what you can write, and the keys</td>
  </tr>
  <tr>
    <td><img src="docs/general.png" alt="The General settings" width="400"><br>General settings</td>
    <td><img src="docs/update.png" alt="The update window, offering a new version" width="400"><br>MacNotes asks before it installs a new version (example)</td>
  </tr>
</table>

## What's new

### 0.2.0

The first version you can use:

- **Menu bar app** with global shortcuts; opening at login and a Dock icon are optional
- **Position per note:** stuck to the desktop (below all app windows), always on top, or a normal window
- **Alarms** that bring a note to the front
- **Four themes,** with font, size, shadow and padding for all notes, and a colour per note
- **Markdown as you type:** headings, bold, italic, strikethrough, lists, links, code and checkboxes you can click
- **Notes library** with search, hidden notes and a trash you can restore from
- **Updates** that are signed, and installed when you agree
- **Plain files:** each note is a `.md` file on your Mac

Older versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Installation

**Download:** get `MacNotes-<version>.zip` from the
[latest release](https://github.com/jozeta/MacNotes/releases/latest), open it, and move MacNotes to the Applications
folder. MacNotes is not notarised by Apple, so macOS stops it the first time: open System Settings → Privacy & Security,
scroll down and click **Open Anyway**. After that, updates install from within the app.

**From source** (needs Xcode or its command line tools):

```sh
./install-app.sh    # builds MacNotes and installs it in /Applications; run it again to update
./run-app.sh        # for development: starts it from source, with its own separate notes
```

Your notes are in `~/Library/Application Support/MacNotes` and are kept when you update.

## Settings

Open them from the menu bar icon → **Settings…**

| Where | Setting | What it does | Default |
|---|---|---|---|
| General | Open at login | Starts MacNotes when you log in | Off |
| General | Show icon in the Dock | Also shows MacNotes in the Dock and the app switcher | Off |
| General | Check for updates at startup | Asks GitHub for the newest version | On |
| General | Position | Where new notes go: Stuck to Desktop, Always on Top or Normal Window | Stuck to Desktop |
| General | Empty trash after | When notes in the trash are deleted for good | 30 days |
| General | Notes folder | Shows the folder with your notes in Finder | |
| Note Style | Theme | The look of all notes: Mac, Realistic, Cartoon or Notebook | Mac |
| Note Style | Font | The theme's own font, or any font on your Mac | Theme's Font |
| Note Style | Text size | 10 to 36 pt | 14 pt |
| Note Style | Shadow | None, Light, Medium or Strong | Medium |
| Note Style | Padding | The space around the text: Small, Medium, Large or Extra Large | Medium |
| Note Style | Word wrap | Continues long lines on the next line. When off, you scroll sideways | On |
| Note Style | Default colour | The colour of new notes: six to choose from, or any other | Yellow |
| Shortcuts | New note | Works in every app | ⌃⇧N |
| Shortcuts | Hide or show all notes | Works in every app | ⌃⇧H |
| Shortcuts | Notes library | Works in every app | ⌃⇧L |

## How to

- **Make a note:** press ⌃⇧N, or choose **New Note** from the menu bar icon. **New Note from Clipboard** starts with the
  text you copied.
- **Format text:** type Markdown, or select text, right-click and choose **Format**. Choosing the same style again
  removes it. **Markdown Help** in the menu lists everything.
- **Tick a checkbox:** click it, or press ⌘↩ on its line.
- **Open a link:** ⌘-click it.
- **Move and resize:** drag the top of the note, or its bottom right corner.
- **Change one note:** move the pointer over it and click **⋯** (or press ⌥⌘M) for its position, alarm and background.
- **Set an alarm:** **⋯ → Set Alarm**. The note comes to the front with a sound until you click **Dismiss**. An alarm that
  was due while MacNotes was closed rings the next time it starts.
- **Hide a note:** press ⌘W. It stays in the library, where you open it again with a double-click.
- **Hide all notes for a moment:** press ⌃⇧H, and again to bring them back.
- **Find a note:** press ⌘F in a note, or ⌃⇧L anywhere.
- **Get a note back from the trash:** open **Trash** in the library, right-click the note and choose **Restore**.
- **Back up your notes:** copy `~/Library/Application Support/MacNotes`.
- **Update:** MacNotes asks when there is a new version, or choose **Check for Updates…** from the menu.

## Tests

```sh
swift test
swiftlint           # if installed (brew install swiftlint)
```

## License

MIT. See [LICENSE](LICENSE).
