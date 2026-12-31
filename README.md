# MacNotes

Sticky notes for the Mac that live in the menu bar. Notes stick to the desktop or float above your other windows, and
Markdown is formatted as you type. For quick reminders and small to-do lists. Your notes stay on your Mac: the only
thing MacNotes uses the network for is asking GitHub for a new version, which you can turn off.

**Version:** 0.4.2 · macOS 14 or later

<table>
  <tr>
    <td><img src="docs/themes.png" alt="Four notes, one in each theme" width="400"><br>The four themes: Mac, Realistic, Cartoon and Notebook</td>
    <td><img src="docs/library.png" alt="The notes library with six notes" width="400"><br>The notes library, with search, pinned and hidden notes, and the trash</td>
  </tr>
  <tr>
    <td><img src="docs/features.png" alt="Notes with ribbons for their labels and alarms, one with a picture and one folded" width="400"><br>Labels and alarms on a ribbon, pictures, and a folded note</td>
    <td><img src="docs/tasks.png" alt="The list of open tasks in the library" width="400"><br>Every open checkbox in one list</td>
  </tr>
  <tr>
    <td><img src="docs/labels.png" alt="The Labels settings with the properties of one label open" width="400"><br>Change the labels, choose what they set, or make your own</td>
    <td><img src="docs/shortcuts.png" alt="The Shortcuts settings" width="400"><br>Shortcuts that work in every app</td>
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

### 0.4.2

- **Safer settings of notes:** one damaged value in `library.json` no longer resets the colours, positions, labels and alarms of all notes
- **Alarms:** a small note grows while its alarm rings, so that its first line is not cut off, and a second alarm sounds for its full time
- **Fixes:** ⌘N no longer crashes MacNotes while it says that your notes could not be read, and very long notes are faster

### 0.4.1

- **Removing a label:** what the label set on a note goes back to your default settings, and its alarm is removed

### 0.4.0

- **Labels with properties:** a label can set the position, colour, group and alarm of a note, and pin or fold it

### 0.3.1

- **Labels take less room:** the text starts at the top and goes around the ribbon, which is now matt
- **Settings and updates in front:** notes that are always on top step behind the windows of MacNotes while you use them

### 0.3.0

- **Labels:** a coloured ribbon across the corner of a note, with five to start with and your own. Alarms show on it too
- **Fold a note** to its title, or **fit it** to its text
- **Pictures** in notes, and **highlighted** text with `==two equals signs==`
- **Copy and paste with formatting,** between notes and other apps
- **New note from selected text** in other apps
- **Snooze** an alarm, or let it **repeat**
- **Show a note only with one app,** or only at work or at home, also with a Focus
- **In the library:** pin notes, filter them, and see all open checkboxes in one list
- **Tidy up** all notes into columns, and undo it

### 0.2.0

The first version you can use (it was never released by itself):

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
| Labels | Colour and name | Changes all notes with that label. Up to 12 labels | Urgent, Important, In Progress, Waiting, Done |
| Labels | Position | Always on Top, Stick to Desktop or Normal Window, for a note that gets the label | Don’t Change |
| Labels | Note colour | One of the six standard colours, for a note that gets the label | Don’t Change |
| Labels | Group | Work or Home, for a note that gets the label | Don’t Change |
| Labels | Alarm | In 15 minutes, in 1 hour or tomorrow at 09:00, for a note without an alarm that gets the label | Don’t Change |
| Labels | Pin in the library, Fold to its title | For a note that gets the label | Off |
| Labels | Add Label, Restore Standard Labels | Makes a new label, or brings back the five standard ones with their names and colours. The properties you chose for them stay | |
| Shortcuts | New note | Works in every app | ⌃⇧N |
| Shortcuts | Hide or show all notes | Works in every app | ⌃⇧H |
| Shortcuts | Notes library | Works in every app | ⌃⇧L |

## How to

- **Make a note:** press ⌃⇧N, or choose **New Note** from the menu bar icon. **New Note from Clipboard** starts with the
  text you copied.
- **Format text:** type Markdown, or select text, right-click and choose **Format**. Choosing the same style again
  removes it. **Markdown Help** in the menu lists everything.
- **Copy and paste:** text from web pages and other apps keeps its formatting. ⇧⌥⌘V pastes only the text. What you copy
  from a note is formatted in other apps too.
- **Add a picture:** paste it, or drag an image file onto the note (up to 20 MB). Backspace removes it. The
  file of a picture that no note uses goes to the Trash of your Mac at a later start.
- **Make a note of selected text** in another app: right-click it and choose **Services → New MacNotes Note**. If it is
  missing, turn it on in System Settings → Keyboard → Keyboard Shortcuts → Services → Text.
- **Tick a checkbox:** click it, or press ⌘↩ on its line.
- **Open a link:** ⌘-click it.
- **Move and resize:** drag the top of the note, or its bottom right corner.
- **Fold a note** to its title: double-click its top, or press ⌥⌘F. The same unfolds it.
- **Fit a note to its text:** double-click its bottom right corner, or press ⌥⌘T.
- **Tidy up:** choose **Tidy Up Notes** from the menu bar icon to put the visible notes in columns. **Undo Tidy Up** is
  there until you move a note.
- **Change one note:** move the pointer over it and click **⋯** (or press ⌥⌘M) for its position, label, alarm, background
  and more.
- **Label a note:** **⋯ → Label**, or click the ribbon to choose another. **Edit Labels…** there opens the settings, where you
  change names and colours and add your own.
- **Let a label do more:** in **Settings → Labels**, click the sliders next to a label. You can let it put a note on top, give it a
  colour, group or alarm, pin it, or fold it. This happens when a note gets the label. When the label is changed or removed,
  what it set goes back to your defaults: the position and colour of new notes from the settings, no group, and not pinned or folded.
  Its alarm goes too. What you changed yourself since stays, unless it is the same as
  what the label sets.
- **Set an alarm:** **⋯ → Label → Set Alarm**. The ribbon shows the time. When it rings, the ribbon turns red and the note
  comes to the front with a sound until you click **Dismiss**, or **Snooze** for ten minutes. Once it is set, the same menu lets it repeat every day, Monday to Friday, or every week. An alarm that was
  due while MacNotes was closed rings the next time it starts.
- **Show a note only with one app:** **⋯ → Show Only with App**, and choose one that is running. The note disappears when you
  go to another app.
- **Keep work and home apart:** give notes a group with **⋯ → Group**, then choose what to show under **Showing** in the menu
  bar menu. Notes without a group are always shown. To let a Focus choose, add the MacNotes filter in System Settings →
  Focus → your Focus → Focus Filters.
- **Hide a note:** press ⌘W. It stays in the library, where you open it again with a double-click.
- **Hide all notes for a moment:** press ⌃⇧H, and again to bring them back.
- **Find a note:** press ⌘F in a note, or ⌃⇧L anywhere.
- **Pin a note** to the top of the library: right-click it there and choose **Pin**. The filter button shows only one colour
  or label, or notes with an alarm or open checkboxes.
- **See everything left to do:** open **Open Tasks** in the library. You can tick the boxes there.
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
