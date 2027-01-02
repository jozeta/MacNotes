# MacNotes

Sticky notes for the Mac that live in the menu bar. Notes stick to the desktop or float above your other windows, and
Markdown is formatted as you type. For quick reminders and small to-do lists. Your notes stay on your Mac: the only
thing MacNotes uses the network for is asking GitHub for a new version, which you can turn off.

**Version:** 0.7.0 · macOS 14 or later

<table>
  <tr>
    <td><img src="docs/themes.png" alt="Twelve notes, showing the eleven themes" width="400"><br>The eleven themes, and Widget once more on a dark Mac</td>
    <td><img src="docs/library.png" alt="The notes library with six notes" width="400"><br>The notes library, with search, pinned and hidden notes, and the trash</td>
  </tr>
  <tr>
    <td><img src="docs/features.png" alt="Notes with ribbons for their labels and alarms, one with a picture and one folded" width="400"><br>Labels and alarms on a ribbon, pictures, and a folded note</td>
    <td><img src="docs/tasks.png" alt="The list of open tasks in the library" width="400"><br>Every open checkbox in one list</td>
  </tr>
  <tr>
    <td><img src="docs/extras.png" alt="A note that offers an alarm for a date, a locked note with a link, and a faded note" width="400"><br>A date that offers an alarm, a locked note with a link to another note, and a note that fades when it is not in use</td>
    <td><img src="docs/groups.png" alt="The Groups settings with three groups" width="400"><br>Your own groups, to show only some notes</td>
  </tr>
  <tr>
    <td><img src="docs/labels.png" alt="The Labels settings with the properties of one label open" width="400"><br>Change the labels, choose what they set and when, or make your own</td>
    <td><img src="docs/shortcuts.png" alt="The Shortcuts settings" width="400"><br>Shortcuts that work in every app</td>
  </tr>
  <tr>
    <td><img src="docs/style.png" alt="The Note Style settings" width="400"><br>Theme, font, shadow, padding and more</td>
    <td><img src="docs/effects.png" alt="The effects in the Note Style settings" width="400"><br>How clear and shiny the paper is, and notes that fade when you do not use them</td>
  </tr>
  <tr>
    <td><img src="docs/help.png" alt="The Markdown Help window" width="400"><br>Markdown Help shows what you can write, and the keys</td>
    <td><img src="docs/general.png" alt="The General settings" width="400"><br>General settings</td>
  </tr>
  <tr>
    <td><img src="docs/update.png" alt="The update window, offering a new version" width="400"><br>MacNotes asks before it installs a new version (example)</td>
  </tr>
</table>

## What's new

### 0.7.0

- **Effects for your notes:** choose how see-through the paper of Mac and Glass is, whether what is behind it is blurred, and how much
  Glass, Realistic and Slate shine
- **Discreet notes:** let all notes fade when you are not using them, now also Extra Strong
- **No late change of look:** without the blur, notes look the same at once when you change desktops
- **Notes keep their settings** when a file is renamed while MacNotes is closed, and for 30 days when it is missing
- **Writing:** formatting a selection that is bold in part, images beside ⌥⌫, and characters that are still being composed when you quit
- **Alarms** follow you to another time zone, and **⌘F** in the library always goes to the search field

### 0.6.1

- **Nothing can keep MacNotes from starting:** very long notes, too many files, huge images and an oversized `library.json` no longer
  stop the app
- **Very long notes:** above 250,000 characters or 10,000 lines a note shows only its beginning, and cannot be changed in MacNotes.
  The file stays whole
- **Safer updates:** an older version never replaces a newer one that is installed already
- **Show in Finder** selects the notes folder instead of opening it

### 0.6.0

- **Seven new themes:** Glass, Window, Widget, List and Page look like parts of the Mac and follow its light or dark appearance. Slate is
  always dark, and Kraft is light packing paper with tape
- **Notes on one desktop:** choose **Show On** in the ⋯ menu to see a note on only one desktop of Mission Control. A setting decides
  where new notes are shown
- **Normal windows** are now on all desktops too, unless you choose one for them
- **Safer saving:** what you write is saved also when another app has made the file of the note too large

### 0.5.1

- **Safer with files and text from elsewhere:** text made to freeze MacNotes no longer does, and another app cannot use a link to lead
  MacNotes out of its notes folder
- **Your own pictures stay:** deleting a note deletes only images that MacNotes saved itself
- **Limits:** a note can be 10 MB and show 100 images
- **Updates:** the window links to what is new on GitHub

### 0.5.0

- **Labels by themselves:** let a note become Done when every box is ticked, or Urgent when its alarm rings
- **Dates offer an alarm:** write "call Anna tomorrow 14:00", and one click sets the alarm. Dates work in English and in the
  language of your Mac’s region, such as Swedish
- **Lock a note** so that it cannot be changed by mistake. You can still tick its boxes
- **Your own groups,** not only Work and Home. If you use the Focus filter, choose the group there again after this update
- **Actions for the Shortcuts app:** New Note, Add to Note and Show Note
- **Transparent notes,** solid while the pointer is over them or you write in them
- **Links between notes** with `[[Title]]`. They follow when a title changes
- **Checked by Apple:** the download opens without a detour through System Settings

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
folder. It is signed by the developer and checked by Apple (notarised). Updates install from within the app.

**From source** (needs Xcode or its command line tools):

```sh
./install-app.sh    # builds MacNotes and installs it in /Applications; run it again to update
./run-app.sh        # for development: starts it from source, with its own separate notes
```

Your notes are in `~/Library/Application Support/MacNotes` and are kept when you update. The `Notes` folder in it must be a real folder:
MacNotes does not follow a link there.

## Settings

Open them from the menu bar icon → **Settings…**

| Where | Setting | What it does | Default |
|---|---|---|---|
| General | Open at login | Starts MacNotes when you log in | Off |
| General | Show icon in the Dock | Also shows MacNotes in the Dock and the app switcher | Off |
| General | Check for updates at startup | Asks GitHub for the newest version | On |
| General | Position | Where new notes go: Stuck to Desktop, Always on Top or Normal Window | Stuck to Desktop |
| General | Show on | Whether new notes are on All Desktops or only on The Desktop They Are Made On | All Desktops |
| General | Offer an alarm for dates you write | Shows a button at the bottom of the note for a date in the line you are writing | On |
| General | Empty trash after | When notes in the trash are deleted for good | 30 days |
| General | Notes folder | Shows the folder with your notes in Finder | |
| Note Style | Theme | The look of all notes. Mac, Glass, Window, Widget, List and Page look like parts of the Mac; Realistic, Cartoon, Notebook, Slate and Kraft do not. Glass, Window, Widget, List and Page are dark when the Mac is | Mac |
| Note Style | Font | The theme's own font, or any font on your Mac | Theme's Font |
| Note Style | Text size | 10 to 36 pt | 14 pt |
| Note Style | Shadow | None, Light, Medium or Strong | Medium |
| Note Style | Padding | The space around the text: Small, Medium, Large or Extra Large | Medium |
| Note Style | Word wrap | Continues long lines on the next line. When off, you scroll sideways | On |
| Note Style | See-through paper | From solid to clear, for Mac and Glass. Without blur it stays more solid, so that the text is readable | Halfway |
| Note Style | Blur what is behind the paper | For Mac and Glass. Turn it off if notes look solid for a moment when you change desktops | On |
| Note Style | Shine | From matt to shiny, for Glass, Realistic and Slate | Halfway |
| Note Style | Restore Standard Effects | Puts the three settings above back | |
| Note Style | Fade all notes that are not in use | Otherwise you choose it for each note in its ⋯ menu | Off |
| Note Style | How much | How faint faded notes are: Light, Medium, Strong or Extra Strong | Medium |
| Note Style | Default colour | The colour of new notes: six to choose from, or any other | Yellow |
| Groups | Name | Up to 12 groups. Deleting one keeps its notes, which are then always shown | Work, Home |
| Groups | Add Group, Restore Standard Groups | Makes a new group, or brings back Work and Home with the notes that were in them | |
| Labels | Colour and name | Changes all notes with that label. Up to 12 labels | Urgent, Important, In Progress, Waiting, Done |
| Labels | Given by itself | Never, When All Boxes Are Ticked or When the Alarm Rings. Only one label can be given for each | Never |
| Labels | Position | Always on Top, Stick to Desktop or Normal Window, for a note that gets the label | Don’t Change |
| Labels | Note colour | One of the six standard colours, for a note that gets the label | Don’t Change |
| Labels | Group | One of your groups, for a note that gets the label | Don’t Change |
| Labels | Alarm | In 15 minutes, in 1 hour or tomorrow at 09:00, for a note without an alarm that gets the label | Don’t Change |
| Labels | Pin in the library, Fold to its title | For a note that gets the label | Off |
| Labels | Add Label, Restore Standard Labels | Makes a new label, or brings back the five standard ones with their names and colours. The properties you chose for them, and when they are given, stay | |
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
- **Add a picture:** paste it, or drag an image file onto the note (up to 20 MB, and 100 in one note). Backspace removes it. The
  file of a picture that no note uses goes to the Trash of your Mac at a later start. After **Put Back** in Finder, it is in your notes again the next time
  MacNotes starts.
- **Make a note of selected text** in another app: right-click it and choose **Services → New MacNotes Note**. If it is
  missing, turn it on in System Settings → Keyboard → Keyboard Shortcuts → Services → Text.
- **Tick a checkbox:** click it, or press ⌘↩ on its line.
- **Open a link:** ⌘-click it, or put the cursor in it and press ⌥⌘O.
- **Link to another note:** write its title in double square brackets, such as `[[Shopping]]`, or select the title and choose
  **Format → Link to Note**. Opening the link shows the note, also when it is hidden, and makes one if there is none. **⋯ → Linked
  From** lists the notes that link to this one. When you change the title in a note and leave it, the links follow, unless another note has
  the old or the new title.
- **Move and resize:** drag the top of the note, or its bottom right corner.
- **Show a note on one desktop only:** choose **⋯ → Show On** and one of the desktops of Mission Control. If you open it from the menu bar
  or the library while you are on another desktop, or its alarm rings, it comes to you and goes back afterwards. Drag it to another
  desktop to move it there. If its desktop is removed, it is on all desktops. In a full-screen app there is no desktop to choose, so new
  notes made there are on all desktops.
- **Fold a note** to its title: double-click its top, or press ⌥⌘F. The same unfolds it.
- **Fit a note to its text:** double-click its bottom right corner, or press ⌥⌘T.
- **Tidy up:** choose **Tidy Up Notes** from the menu bar icon to put the visible notes in columns. **Undo Tidy Up** is
  there until you move a note. Both are there when you have new notes that are not tidied yet.
- **Change one note:** move the pointer over it and click **⋯** (or press ⌥⌘M) for its position, label, alarm, background
  and more.
- **Label a note:** **⋯ → Label**, or click the ribbon to choose another. **Edit Labels…** there opens the settings, where you
  change names and colours and add your own.
- **Let a label do more:** in **Settings → Labels**, click the sliders next to a label. You can let it put a note on top, give it a
  colour, group or alarm, pin it, or fold it. This happens when a note gets the label. When the label is changed or removed,
  what it set goes back to your defaults: the position and colour of new notes from the settings, no group, and not pinned or folded.
  Its alarm goes too. What you changed yourself since stays, unless it is the same as
  what the label sets.
- **Let a note get a label by itself:** in **Settings → Labels**, click the sliders next to a label and choose when under **Given by
  itself**. If you clear a box again, the note gets the label back that it had before. A label you choose yourself stays.
  An alarm that the note already has stays too, so ticking the last box never costs you a reminder.
  If it rings while all boxes are ticked, the note keeps the label for that.
- **Set an alarm from the text:** write a date, such as "tomorrow 14:00" or "på fredag kl. 9.30", and click **Set Alarm** at the bottom
  of the note. It is also first in **⋯ → Label → Set Alarm**. Without a time it is 09:00. Nothing is set until you click.
- **Set an alarm:** **⋯ → Label → Set Alarm**. The ribbon shows the time. When it rings, the ribbon turns red and the note
  comes to the front with a sound until you click **Dismiss**, or **Snooze** for ten minutes. Once it is set, the same menu lets it repeat every day, Monday to Friday, or every week. An alarm that was
  due while MacNotes was closed rings the next time it starts.
- **Show a note only with one app:** **⋯ → Show Only with App**, and choose one that is running. The note disappears when you
  go to another app.
- **Lock a note:** **⋯ → Lock Note**. You can still tick its boxes, copy, move and colour it. Click the lock at its top to unlock it.
- **Make notes discreet:** **⋯ → Fade When Not in Use**, or all at once in Settings → Note Style. A note is solid while the pointer is over it, while you write in it, while its alarm rings,
  and when macOS is set to reduce transparency.
- **Keep work and home apart:** give notes a group with **⋯ → Group**, then choose what to show under **Showing** in the menu
  bar menu. **Edit Groups…** opens the settings, where you make your own. Notes without a group are always shown. To let a Focus choose, add the MacNotes filter in System Settings →
  Focus → your Focus → Focus Filters.
- **Use the Shortcuts app:** search for MacNotes there to find **New Note**, **Add to Note** and **Show Note**. A locked note cannot be
  added to.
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
